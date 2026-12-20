//
//  PlaylistTests.swift
//  BigImmich
//
//  Created by Maciej Płoński on 18/01/2026.
//

@testable import BigImmich
import ImmichAPI
import Testing
import XCTest

/// A private, empty asset cache per test. The getter reads album assets through the cache first,
/// and every test here reuses the same album ids, so sharing `AlbumAssetsCache.shared` across
/// tests (which run in parallel, in random order) would let one test's assets leak into another.
private func freshAssetsCache() -> AlbumAssetsCache {
    AlbumAssetsCache(store: CodableDiskCache(name: "test-\(UUID().uuidString)"))
}

@MainActor
struct PlaylistGetterAlbumsTests {
    @Test func getSingleAlbumStopAtTheEnd() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .stopAndNotify,
            slideshowOnceEndedAnotherAlbumSelection: .random,
            slideshowDirection: .oldestToNewest
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [
                AlbumSummary.dummy(id: "album.1"),
                AlbumSummary.dummy(id: "album.2"),
                AlbumSummary.dummy(id: "album.3")
            ],
            albumAssets: [
                AlbumID(rawValue: "album.2"): [
                    AlbumAsset.dummy(id: "asset.1"),
                    AlbumAsset.dummy(id: "asset.2"),
                    AlbumAsset.dummy(id: "asset.3")
                ]
            ]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let albums = try await playlistGetter.getAlbumsPlaylist(
            initialAlbumID: AlbumID(rawValue: "album.2")
        )

        XCTAssertEqual(albums.looped, false)
        XCTAssertEqual(albums.elements.count, 1)
        XCTAssertEqual(albums.elements[0].id.string, "album.2")
    }

    @Test func getSingleAlbumLooped() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .startAgain,
            slideshowOnceEndedAnotherAlbumSelection: .random,
            slideshowDirection: .oldestToNewest
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [
                AlbumSummary.dummy(id: "album.1"),
                AlbumSummary.dummy(id: "album.2"),
                AlbumSummary.dummy(id: "album.3")
            ],
            albumAssets: [
                AlbumID(rawValue: "album.2"): [
                    AlbumAsset.dummy(id: "asset.1"),
                    AlbumAsset.dummy(id: "asset.2"),
                    AlbumAsset.dummy(id: "asset.3")
                ]
            ]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let albums = try await playlistGetter.getAlbumsPlaylist(
            initialAlbumID: AlbumID(rawValue: "album.2")
        )

        XCTAssertEqual(albums.looped, true)
        XCTAssertEqual(albums.elements.count, 1)
        XCTAssertEqual(albums.elements[0].id.string, "album.2")
    }

    @Test func getMultipleAlbumsNextOlder() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .loadAnotherAlbum,
            slideshowOnceEndedAnotherAlbumSelection: .older,
            slideshowDirection: .oldestToNewest
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [
                AlbumSummary.dummy(id: "album.1"),
                AlbumSummary.dummy(id: "album.2")
            ],
            albumAssets: [
                AlbumID(rawValue: "album.1"): [
                    AlbumAsset.dummy(id: "asset.1"),
                    AlbumAsset.dummy(id: "asset.2")
                ],
                AlbumID(rawValue: "album.2"): [
                    AlbumAsset.dummy(id: "asset.3"),
                    AlbumAsset.dummy(id: "asset.4")
                ]
            ]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let albums = try await playlistGetter.getAlbumsPlaylist(
            initialAlbumID: AlbumID(rawValue: "album.2")
        )

        XCTAssertEqual(albums.looped, true)
        XCTAssertEqual(albums.elements.count, 2)
        XCTAssertEqual(albums.elements[0].id.string, "album.1")
        XCTAssertEqual(albums.elements[1].id.string, "album.2")
        XCTAssertEqual(fakeClient.lastAlbumsOrder, .fromNewest)
    }

    @Test func getMultipleAlbumsNextNewer() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .loadAnotherAlbum,
            slideshowOnceEndedAnotherAlbumSelection: .newer,
            slideshowDirection: .oldestToNewest
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [
                AlbumSummary.dummy(id: "album.1"),
                AlbumSummary.dummy(id: "album.2")
            ],
            albumAssets: [
                AlbumID(rawValue: "album.1"): [
                    AlbumAsset.dummy(id: "asset.1"),
                    AlbumAsset.dummy(id: "asset.2")
                ],
                AlbumID(rawValue: "album.2"): [
                    AlbumAsset.dummy(id: "asset.3"),
                    AlbumAsset.dummy(id: "asset.4")
                ]
            ]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let albums = try await playlistGetter.getAlbumsPlaylist(
            initialAlbumID: AlbumID(rawValue: "album.2")
        )

        XCTAssertEqual(albums.looped, true)
        XCTAssertEqual(albums.elements.count, 2)
        XCTAssertEqual(albums.elements[0].id.string, "album.1")
        XCTAssertEqual(albums.elements[1].id.string, "album.2")
        XCTAssertEqual(fakeClient.lastAlbumsOrder, .fromOldest)
    }

    @Test func getMultipleAlbumsRandom() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .loadAnotherAlbum,
            slideshowOnceEndedAnotherAlbumSelection: .random,
            slideshowDirection: .oldestToNewest
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [
                AlbumSummary.dummy(id: "album.1"),
                AlbumSummary.dummy(id: "album.2"),
                AlbumSummary.dummy(id: "album.3")
            ],
            albumAssets: [:]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let albums = try await playlistGetter.getAlbumsPlaylist(
            initialAlbumID: AlbumID(rawValue: "album.1")
        )

        #expect(albums.looped)
        #expect(albums.elements.count == 3)
        #expect(
            Set(albums.elements.map(\.id.string)) == ["album.1", "album.2", "album.3"]
        )
        #expect(fakeClient.lastAlbumsOrder == .fromNewest)
    }
}

@MainActor
struct PlaylistGetterAssetsTests {
    @Test func stopAndNotifyFromOldest() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .stopAndNotify,
            slideshowOnceEndedAnotherAlbumSelection: .random,
            slideshowDirection: .oldestToNewest
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [
                AlbumSummary.dummy(id: "album.1"),
                AlbumSummary.dummy(id: "album.2"),
                AlbumSummary.dummy(id: "album.3")
            ],
            albumAssets: [
                AlbumID(rawValue: "album.2"): [
                    AlbumAsset.dummy(id: "asset.1"),
                    AlbumAsset.dummy(id: "asset.2"),
                    AlbumAsset.dummy(id: "asset.3")
                ]
            ]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let assets = try await playlistGetter.getAssetsPlaylist(
            albumID: AlbumID(rawValue: "album.2")
        )

        XCTAssertEqual(assets.looped, false)
        XCTAssertEqual(assets.elements.count, 3)
        XCTAssertEqual(assets.elements[0].id.string, "asset.3")
        XCTAssertEqual(assets.elements[1].id.string, "asset.2")
        XCTAssertEqual(assets.elements[2].id.string, "asset.1")
    }

    @Test func stopAndNotifyFromNewest() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .stopAndNotify,
            slideshowOnceEndedAnotherAlbumSelection: .random,
            slideshowDirection: .newestToOldest
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [
                AlbumSummary.dummy(id: "album.1"),
                AlbumSummary.dummy(id: "album.2"),
                AlbumSummary.dummy(id: "album.3")
            ],
            albumAssets: [
                AlbumID(rawValue: "album.2"): [
                    AlbumAsset.dummy(id: "asset.1"),
                    AlbumAsset.dummy(id: "asset.2"),
                    AlbumAsset.dummy(id: "asset.3")
                ]
            ]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let assets = try await playlistGetter.getAssetsPlaylist(
            albumID: AlbumID(rawValue: "album.2")
        )

        XCTAssertEqual(assets.looped, false)
        XCTAssertEqual(assets.elements.count, 3)
        XCTAssertEqual(assets.elements[0].id.string, "asset.1")
        XCTAssertEqual(assets.elements[1].id.string, "asset.2")
        XCTAssertEqual(assets.elements[2].id.string, "asset.3")
    }

    @Test func multipleAlbums() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .loadAnotherAlbum,
            slideshowOnceEndedAnotherAlbumSelection: .random,
            slideshowDirection: .newestToOldest
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [
                AlbumSummary.dummy(id: "album.1"),
                AlbumSummary.dummy(id: "album.2"),
                AlbumSummary.dummy(id: "album.3")
            ],
            albumAssets: [
                AlbumID(rawValue: "album.2"): [
                    AlbumAsset.dummy(id: "asset.1"),
                    AlbumAsset.dummy(id: "asset.2"),
                    AlbumAsset.dummy(id: "asset.3")
                ]
            ]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let assets = try await playlistGetter.getAssetsPlaylist(
            albumID: AlbumID(rawValue: "album.2")
        )

        XCTAssertEqual(assets.looped, false)
    }

    @Test func repeatAlbum() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .startAgain,
            slideshowOnceEndedAnotherAlbumSelection: .random,
            slideshowDirection: .newestToOldest
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [
                AlbumSummary.dummy(id: "album.1"),
                AlbumSummary.dummy(id: "album.2"),
                AlbumSummary.dummy(id: "album.3")
            ],
            albumAssets: [
                AlbumID(rawValue: "album.2"): [
                    AlbumAsset.dummy(id: "asset.1"),
                    AlbumAsset.dummy(id: "asset.2"),
                    AlbumAsset.dummy(id: "asset.3")
                ]
            ]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let assets = try await playlistGetter.getAssetsPlaylist(
            albumID: AlbumID(rawValue: "album.2")
        )

        XCTAssertEqual(assets.looped, true)
    }

    @Test func randomizedDirectionKeepsSameAssets() async throws {
        let settings = FakeSettings(
            slideshowOnceEndedAction: .stopAndNotify,
            slideshowOnceEndedAnotherAlbumSelection: .random,
            slideshowDirection: .randomized
        )

        let fakeClient = FakeImmichClient(
            albumSummaries: [AlbumSummary.dummy(id: "album.1")],
            albumAssets: [
                AlbumID(rawValue: "album.1"): [
                    AlbumAsset.dummy(id: "asset.1"),
                    AlbumAsset.dummy(id: "asset.2"),
                    AlbumAsset.dummy(id: "asset.3")
                ]
            ]
        )

        let playlistGetter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: fakeClient,
            assetsCache: freshAssetsCache()
        )

        let assets = try await playlistGetter.getAssetsPlaylist(
            albumID: AlbumID(rawValue: "album.1")
        )

        #expect(assets.elements.count == 3)
        #expect(
            Set(assets.elements.map(\.id.string)) == ["asset.1", "asset.2", "asset.3"]
        )
    }
}

@MainActor
struct PlaylistGetterSingleAlbumFallbackTests {
    private let settings = FakeSettings(
        slideshowOnceEndedAction: .stopAndNotify,
        slideshowOnceEndedAnotherAlbumSelection: .random,
        slideshowDirection: .oldestToNewest
    )

    @Test func anAlbumThatIsNoLongerOnTheServerFallsBackToTheFirstOne() async throws {
        let client = FakeImmichClient(
            albumSummaries: [AlbumSummary.dummy(id: "album.1"), AlbumSummary.dummy(id: "album.2")],
            albumAssets: [:]
        )
        let getter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: client,
            assetsCache: freshAssetsCache()
        )

        let albums = try await getter.getAlbumsPlaylist(initialAlbumID: AlbumID(rawValue: "removed"))

        #expect(albums.elements.map(\.id.string) == ["album.1"])
        #expect(!albums.looped)
    }

    @Test func aServerWithoutAlbumsGivesAnEmptyPlaylist() async throws {
        let getter = SlideshowPlaylistGetter(
            settings: settings,
            immichClient: FakeImmichClient(albumSummaries: [], albumAssets: [:]),
            assetsCache: freshAssetsCache()
        )

        let albums = try await getter.getAlbumsPlaylist(initialAlbumID: AlbumID(rawValue: "album.1"))

        #expect(albums.elements.isEmpty)
        #expect(!albums.looped)
    }
}

/// The album's assets come from the on-disk cache when it has them, so a slideshow starts
/// without waiting for the server; the server's list then replaces the cached one for next time.
@MainActor
struct PlaylistGetterAssetsCacheTests {
    private let albumID = AlbumID(rawValue: "album.1")
    private let cache = freshAssetsCache()
    private let client = SlideshowFakeClient(
        albumSummaries: [AlbumSummary.dummy(id: "album.1")],
        albumAssets: [
            AlbumID(rawValue: "album.1"): [AlbumAsset.dummy(id: "fresh.1"), AlbumAsset.dummy(id: "fresh.2")]
        ]
    )

    private var getter: SlideshowPlaylistGetter {
        SlideshowPlaylistGetter(
            settings: FakeSettings(
                slideshowOnceEndedAction: .stopAndNotify,
                slideshowOnceEndedAnotherAlbumSelection: .random,
                slideshowDirection: .newestToOldest
            ),
            immichClient: client,
            assetsCache: cache
        )
    }

    private func cachedIDs() -> [String]? {
        cache.cached(albumID: albumID)?.map(\.id.string)
    }

    @Test func assetsThatAreNotCachedAreFetchedAndCached() async throws {
        let assets = try await getter.getAssetsPlaylist(albumID: albumID)

        #expect(assets.elements.map(\.id.string) == ["fresh.1", "fresh.2"])
        #expect(cachedIDs() == ["fresh.1", "fresh.2"])
        #expect(client.albumAssetsRequests == [albumID])
    }

    @Test func cachedAssetsAreReturnedAndThenRefreshedFromTheServer() async throws {
        cache.set(albumID: albumID, assets: [AlbumAsset.dummy(id: "stale.1")])

        let assets = try await getter.getAssetsPlaylist(albumID: albumID)

        #expect(assets.elements.map(\.id.string) == ["stale.1"])
        #expect(await waitUntil { cachedIDs() == ["fresh.1", "fresh.2"] })
        #expect(client.albumAssetsRequests == [albumID])
    }

    @Test func aFailedRefreshKeepsTheCachedAssets() async throws {
        cache.set(albumID: albumID, assets: [AlbumAsset.dummy(id: "stale.1")])
        client.failingAlbums = [albumID]

        let assets = try await getter.getAssetsPlaylist(albumID: albumID)

        #expect(assets.elements.map(\.id.string) == ["stale.1"])
        #expect(await waitUntil { client.albumAssetsRequests == [albumID] })
        #expect(cachedIDs() == ["stale.1"])
    }

    @Test func aFetchThatFailsWithNothingCachedThrowsAndCachesNothing() async {
        client.failingAlbums = [albumID]

        await #expect(throws: TestError.self) {
            try await getter.getAssetsPlaylist(albumID: albumID)
        }
        #expect(cachedIDs() == nil)
    }
}
