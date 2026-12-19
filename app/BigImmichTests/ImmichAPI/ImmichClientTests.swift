import Foundation
@testable import ImmichAPI
import Testing

private func albumJSON(_ id: String, startDate: String, assetCount: Int = 1) -> String {
    #"{"id":"\#(id)","albumName":"Album \#(id)","startDate":"\#(startDate)","assetCount":\#(assetCount)}"#
}

private func searchPageJSON(assetIDs: [String], nextPage: String?) -> String {
    let items = assetIDs.map { #"{"id":"\#($0)","type":"IMAGE","duration":null}"# }.joined(separator: ",")
    let next = nextPage.map { "\"\($0)\"" } ?? "null"
    return #"{"assets":{"count":\#(assetIDs.count),"items":[\#(items)],"nextPage":\#(next)}}"#
}

private let hlsPlaylist = """
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=10800000,RESOLUTION=1920x1080
sess-abc/8/playlist.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=6750000,RESOLUTION=1280x720
sess-abc/5/playlist.m3u8
"""

/// `ImmichClient` over a stubbed network, authenticated with an API key. No test here answers
/// 401: that resets the session shared with `ImmichAPISessionTests`.
struct ImmichClientTests {
    private let albumID = AlbumID(rawValue: "album-1")
    private let assetID = AssetID(rawValue: "asset-1")

    private func client(_ stub: StubRequestExecutor) -> ImmichClient {
        ImmichClient(api: ImmichAPI(
            executor: stub,
            configProvider: { ImmichAPIConfig(baseURL: "http://immich.test", auth: .apiKey("secret")) }
        ))
    }

    /// Answers the two album listings `findAlbums` requests concurrently.
    private func albumsStub(own: StubReply, shared: StubReply) -> StubRequestExecutor {
        StubRequestExecutor { request in
            request.sentQuery["shared"] == "true" ? shared : own
        }
    }

    // MARK: albums

    @Test func findAlbumsMergesOwnAndSharedAlbums() async throws {
        let stub = albumsStub(
            own: .json("[\(albumJSON("mine", startDate: "2025-01-01")),\(albumJSON("both", startDate: "2025-02-01"))]"),
            shared: .json(
                "[\(albumJSON("both", startDate: "2025-02-01")),\(albumJSON("theirs", startDate: "2025-03-01"))]"
            )
        )

        let albums = try await client(stub).findAlbums(order: .fromOldest)

        #expect(albums.map(\.id.string) == ["mine", "both", "theirs"])
        #expect(albums.first?.albumName.string == "Album mine")
    }

    @Test func findAlbumsRequestsOwnAndSharedListings() async throws {
        let stub = albumsStub(own: .json("[]"), shared: .json("[]"))

        let albums = try await client(stub).findAlbums(order: .fromNewest)

        #expect(albums.isEmpty)
        #expect(stub.requests.count == 2)
        #expect(stub.requests.allSatisfy { $0.httpMethod == "GET" && $0.url?.path == "/api/albums" })
        #expect(stub.requests.allSatisfy { $0.value(forHTTPHeaderField: "x-api-key") == "secret" })
        #expect(Set(stub.requests.map(\.url?.query)) == [nil, "shared=true"])
    }

    @Test func findAlbumsOrdersByStartDateAndHidesEmptyAlbums() async throws {
        let stub = albumsStub(
            own: .json("[\(albumJSON("new", startDate: "2025-06-01")),\(albumJSON("old", startDate: "2024-06-01"))]"),
            shared: .json(
                "[\(albumJSON("empty", startDate: "2025-01-01", assetCount: 0)),\(albumJSON("mid", startDate: "2025-01-01"))]"
            )
        )

        let newestFirst = try await client(stub).findAlbums(order: .fromNewest)
        let oldestFirst = try await client(stub).findAlbums(order: .fromOldest)

        #expect(newestFirst.map(\.id.string) == ["new", "mid", "old"])
        #expect(oldestFirst.map(\.id.string) == ["old", "mid", "new"])
    }

    @Test func findAlbumsSkipsAlbumsItCannotDecode() async throws {
        let stub = albumsStub(
            own: .json("[{\"id\":\"broken\"},\(albumJSON("fine", startDate: "2025-01-01"))]"),
            shared: .json("[]")
        )

        let albums = try await client(stub).findAlbums(order: .fromOldest)

        #expect(albums.map(\.id.string) == ["fine"])
    }

    @Test func findAlbumsFailsWhenTheSharedListingFails() async {
        let stub = albumsStub(own: .json("[\(albumJSON("mine", startDate: "2025-01-01"))]"), shared: .status(500))

        do {
            _ = try await client(stub).findAlbums(order: .fromOldest)
            Issue.record("expected the shared listing's error")
        } catch let ImmichAPIError.httpErrorCode(statusCode) {
            #expect(statusCode == 500)
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test func getAlbumLoadsTheAlbumByID() async throws {
        let stub = StubRequestExecutor([.json(
            #"{"id":"album-1","albumName":"Holidays","albumThumbnailAssetId":"asset-9","assetCount":5,"#
                + #""lastModifiedAssetTimestamp":"2025-11-19T21:07:02.749Z"}"#
        )])

        let album = try await client(stub).getAlbum(albumID: albumID)

        #expect(album.id == albumID)
        #expect(album.albumName.string == "Holidays")
        #expect(album.albumThumbnailAssetId?.string == "asset-9")
        #expect(album.assetCount == 5)
        #expect(album.lastModifiedAssetTimestamp == "2025-11-19T21:07:02.749Z")
        #expect(stub.requests.count == 1)
        #expect(stub.requests.first?.httpMethod == "GET")
        #expect(stub.requests.first?.url?.absoluteString == "http://immich.test/api/albums/album-1")
    }

    // MARK: album assets

    @Test func getAlbumAssetsSearchesTheAlbumFromTheFirstPage() async throws {
        let stub = StubRequestExecutor([.json(searchPageJSON(assetIDs: ["a", "b"], nextPage: nil))])

        let assets = try await client(stub).getAlbumAssets(albumID: albumID)

        #expect(assets.map(\.id.string) == ["a", "b"])
        try #require(stub.requests.count == 1)
        let request = stub.requests[0]
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "http://immich.test/api/search/metadata")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "secret")
        #expect(request.sentJSON?["albumIds"] as? [String] == ["album-1"])
        #expect(request.sentJSON?["page"] as? Int == 1)
        #expect(request.sentJSON?["size"] as? Int == 1000)
        #expect(request.sentJSON?.count == 3)
    }

    @Test func getAlbumAssetsFollowsNextPageUntilThereIsNone() async throws {
        let stub = StubRequestExecutor([
            .json(searchPageJSON(assetIDs: ["a", "b"], nextPage: "2")),
            .json(searchPageJSON(assetIDs: ["c"], nextPage: "3")),
            .json(searchPageJSON(assetIDs: ["d", "e"], nextPage: nil)),
            .json(searchPageJSON(assetIDs: ["never"], nextPage: nil))
        ])

        let assets = try await client(stub).getAlbumAssets(albumID: albumID)

        #expect(assets.map(\.id.string) == ["a", "b", "c", "d", "e"])
        #expect(stub.requests.map { $0.sentJSON?["page"] as? Int } == [1, 2, 3])
        #expect(stub.requests.allSatisfy { $0.sentJSON?["albumIds"] as? [String] == ["album-1"] })
    }

    @Test func getAlbumAssetsRequestsThePageTheServerNames() async throws {
        let stub = StubRequestExecutor([
            .json(searchPageJSON(assetIDs: ["a"], nextPage: "7")),
            .json(searchPageJSON(assetIDs: ["b"], nextPage: nil))
        ])

        _ = try await client(stub).getAlbumAssets(albumID: albumID)

        #expect(stub.requests.map { $0.sentJSON?["page"] as? Int } == [1, 7])
    }

    @Test func getAlbumAssetsStopsAtANextPageThatIsNotANumber() async throws {
        let stub = StubRequestExecutor([
            .json(searchPageJSON(assetIDs: ["a"], nextPage: "soon")),
            .json(searchPageJSON(assetIDs: ["never"], nextPage: nil))
        ])

        let assets = try await client(stub).getAlbumAssets(albumID: albumID)

        #expect(assets.map(\.id.string) == ["a"])
        #expect(stub.requests.count == 1)
    }

    @Test func getAlbumAssetsStopsWhenTheServerRepeatsAPage() async throws {
        // A server that keeps naming the page it has just returned must not be followed forever.
        let stub = StubRequestExecutor([
            .json(searchPageJSON(assetIDs: ["a"], nextPage: "2")),
            .json(searchPageJSON(assetIDs: ["b"], nextPage: "2")),
            .json(searchPageJSON(assetIDs: ["never"], nextPage: nil))
        ])

        let assets = try await client(stub).getAlbumAssets(albumID: albumID)

        #expect(assets.map(\.id.string) == ["a", "b"])
        #expect(stub.requests.map { $0.sentJSON?["page"] as? Int } == [1, 2])
    }

    @Test func getAlbumAssetsStopsWhenTheServerNamesAnEarlierPage() async throws {
        let stub = StubRequestExecutor([
            .json(searchPageJSON(assetIDs: ["a"], nextPage: "2")),
            .json(searchPageJSON(assetIDs: ["b"], nextPage: "1")),
            .json(searchPageJSON(assetIDs: ["never"], nextPage: nil))
        ])

        let assets = try await client(stub).getAlbumAssets(albumID: albumID)

        #expect(assets.map(\.id.string) == ["a", "b"])
        #expect(stub.requests.count == 2)
    }

    @Test func getAlbumAssetsOfAnEmptyAlbumIsEmpty() async throws {
        let stub = StubRequestExecutor([.json(searchPageJSON(assetIDs: [], nextPage: nil))])

        #expect(try await client(stub).getAlbumAssets(albumID: albumID).isEmpty)
    }

    @Test func getAlbumAssetsFailsWhenALaterPageFails() async {
        let stub = StubRequestExecutor([
            .json(searchPageJSON(assetIDs: ["a"], nextPage: "2")),
            .status(503)
        ])

        do {
            _ = try await client(stub).getAlbumAssets(albumID: albumID)
            Issue.record("expected the second page's error")
        } catch let ImmichAPIError.httpErrorCode(statusCode) {
            #expect(statusCode == 503)
        } catch {
            Issue.record("unexpected error \(error)")
        }
        #expect(stub.requests.count == 2)
    }

    // MARK: single resources

    @Test func getAssetLoadsTheAssetByID() async throws {
        let stub = StubRequestExecutor([.json(
            #"{"id":"asset-1","type":"VIDEO","duration":12500,"originalFileName":"clip.mov","#
                + #""exifInfo":{"city":"Amsterdam"}}"#
        )])

        let asset = try await client(stub).getAsset(assetID: assetID)

        #expect(asset.id == assetID)
        #expect(asset.assetType == .video)
        #expect(asset.durationMilliseconds == 12500)
        #expect(asset.originalFileName == "clip.mov")
        #expect(asset.exifInfo?.city == "Amsterdam")
        #expect(stub.requests.first?.httpMethod == "GET")
        #expect(stub.requests.first?.url?.absoluteString == "http://immich.test/api/assets/asset-1")
    }

    @Test func getServerVersionLoadsTheVersion() async throws {
        let stub = StubRequestExecutor([.json(#"{"major":2,"minor":4,"patch":1}"#)])

        let version = try await client(stub).getServerVersion()

        #expect(version == ServerVersion(major: 2, minor: 4, patch: 1))
        #expect(stub.requests.first?.httpMethod == "GET")
        #expect(stub.requests.first?.url?.absoluteString == "http://immich.test/api/server/version")
    }

    // MARK: thumbnails and playback urls

    private let sizes: [(size: ThumbnailSize, query: String?)] = [
        (.thumbnail, nil),
        (.preview, "size=preview"),
        (.fullsize, "size=fullsize"),
        (.original, "size=original")
    ]

    @Test func loadThumbnailRequestsTheSize() async throws {
        for (size, query) in sizes {
            let bytes = Data((query ?? "thumbnail").utf8)
            let stub = StubRequestExecutor([.body(bytes)])

            let data = try await client(stub).loadThumbnail(assetID: assetID, size: size, retries: 3)

            let request = try #require(stub.requests.first)
            #expect(data == bytes)
            #expect(stub.requests.count == 1)
            #expect(request.httpMethod == "GET")
            #expect(request.url?.path == "/api/assets/asset-1/thumbnail")
            #expect(request.url?.query == query)
            #expect(request.value(forHTTPHeaderField: "x-api-key") == "secret")
        }
    }

    @Test func loadThumbnailRetriesUpToTheGivenAttempts() async throws {
        let recovering = StubRequestExecutor([.status(500), .body(Data([1]))])
        let failing = StubRequestExecutor([.status(500), .status(502), .body(Data([1]))])

        let data = try await client(recovering).loadThumbnail(assetID: assetID, size: .preview, retries: 2)
        await #expect(throws: ImmichAPIError.self) {
            _ = try await client(failing).loadThumbnail(assetID: assetID, size: .preview, retries: 2)
        }

        #expect(data == Data([1]))
        #expect(recovering.requests.count == 2)
        #expect(failing.requests.count == 2)
    }

    @Test func thumbnailURLCarriesTheSizeAndQueryAuth() async throws {
        let stub = StubRequestExecutor()

        for (size, query) in sizes {
            let url = try await client(stub).thumbnailURL(assetID: assetID, size: size)

            #expect(url.scheme == "http")
            #expect(url.host == "immich.test")
            #expect(url.path == "/api/assets/asset-1/thumbnail")
            #expect(Set((url.query ?? "").split(separator: "&").map(String.init))
                == Set(["apiKey=secret", query].compactMap(\.self)))
        }
        #expect(stub.requests.isEmpty)
    }

    @Test func videoPlaybackURLCarriesQueryAuth() async throws {
        let stub = StubRequestExecutor()

        let url = try await client(stub).videoPlaybackURL(assetID: assetID)

        #expect(url.absoluteString == "http://immich.test/api/assets/asset-1/video/playback?apiKey=secret")
        #expect(stub.requests.isEmpty)
    }

    // MARK: hls

    @Test func hlsStreamResolvesTheSessionFromThePlaylist() async throws {
        let stub = StubRequestExecutor([.body(Data(hlsPlaylist.utf8))])

        let stream = try await client(stub).hlsStream(assetID: assetID)

        let playlistURL = "http://immich.test/api/assets/asset-1/video/stream/main.m3u8"
        #expect(stream.sessionID == "sess-abc")
        // no auth in the url: the player sends the headers on every sub-request instead
        #expect(stream.masterURL.absoluteString == playlistURL)
        #expect(stream.authHeaders == ["x-api-key": "secret"])
        #expect(stream.variants.map(\.heightPixels) == [1080, 720])
        #expect(stream.variants.map(\.index) == [8, 5])
        #expect(
            stream.variants.first?.playlistURL.absoluteString
                == "http://immich.test/api/assets/asset-1/video/stream/sess-abc/8/playlist.m3u8"
        )

        try #require(stub.requests.count == 1)
        #expect(stub.requests[0].httpMethod == "GET")
        #expect(stub.requests[0].url?.absoluteString == playlistURL)
        #expect(stub.requests[0].value(forHTTPHeaderField: "x-api-key") == "secret")
    }

    @Test func hlsStreamRejectsAPlaylistWithoutVariants() async {
        let stub = StubRequestExecutor([.body(Data("#EXTM3U\n#EXT-X-VERSION:7\n".utf8))])

        do {
            _ = try await client(stub).hlsStream(assetID: assetID)
            Issue.record("expected a bad response")
        } catch ImmichAPIError.badResponse {
            // expected
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test(arguments: ["playlist.m3u8", "8/playlist.m3u8"])
    func hlsStreamRejectsAVariantWithoutASession(variantURI: String) async {
        let playlist = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=10800000,RESOLUTION=1920x1080\n\(variantURI)\n"
        let stub = StubRequestExecutor([.body(Data(playlist.utf8))])

        do {
            let stream = try await client(stub).hlsStream(assetID: assetID)
            Issue.record("expected a bad response, got session \(stream.sessionID)")
        } catch ImmichAPIError.badResponse {
            // expected
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test func hlsStreamFailsWhenTheServerHasNoStream() async {
        let stub = StubRequestExecutor([.status(404)])

        do {
            _ = try await client(stub).hlsStream(assetID: assetID)
            Issue.record("expected the server's error")
        } catch let ImmichAPIError.httpErrorCode(statusCode) {
            #expect(statusCode == 404)
        } catch {
            Issue.record("unexpected error \(error)")
        }
        #expect(stub.requests.count == 1)
    }

    @Test func endHLSSessionDeletesTheSession() async throws {
        let stub = StubRequestExecutor([.status(204)])

        await client(stub).endHLSSession(assetID: assetID, sessionID: "sess-abc")

        try #require(stub.requests.count == 1)
        #expect(stub.requests[0].httpMethod == "DELETE")
        #expect(
            stub.requests[0].url?.absoluteString
                == "http://immich.test/api/assets/asset-1/video/stream/sess-abc"
        )
        #expect(stub.requests[0].value(forHTTPHeaderField: "x-api-key") == "secret")
    }

    @Test func endHLSSessionIgnoresFailures() async {
        let rejecting = StubRequestExecutor([.status(500)])
        let offline = StubRequestExecutor([.failure(URLError(.notConnectedToInternet))])

        await client(rejecting).endHLSSession(assetID: assetID, sessionID: "sess-abc")
        await client(offline).endHLSSession(assetID: assetID, sessionID: "sess-abc")

        #expect(rejecting.requests.count == 1)
        #expect(offline.requests.count == 1)
    }
}
