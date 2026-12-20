import Foundation
@testable import ImmichAPI
import Testing

struct ModelDecodingTests {
    private func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    @Test func decodesAlbumSummaryIgnoringUnknownKeys() throws {
        let summary = try decode(
            AlbumSummary.self,
            from: """
            {
                "id": "album-1",
                "albumName": "Holidays",
                "albumThumbnailAssetId": "asset-9",
                "createdAt": "2025-11-19T19:52:35.661517+00:00",
                "updatedAt": "2025-11-19T19:52:39.064032+00:00",
                "startDate": "2025-11-06T00:00:00.000Z",
                "lastModifiedAssetTimestamp": "2025-11-19T21:07:02.749Z",
                "ownerId": "ignored-unknown-key"
            }
            """
        )

        #expect(summary.id.string == "album-1")
        #expect(summary.albumName.string == "Holidays")
        #expect(summary.albumThumbnailAssetId?.string == "asset-9")
        #expect(summary.startDate == "2025-11-06T00:00:00.000Z")
    }

    @Test func decodesSearchResponseAssets() throws {
        let response = try decode(
            SearchResponse.self,
            from: """
            {
                "assets": {
                    "count": 2,
                    "nextPage": "2",
                    "items": [
                        {
                            "id": "asset-1",
                            "type": "IMAGE",
                            "duration": null,
                            "exifInfo": {
                                "dateTimeOriginal": "2025-11-06T10:15:00.000+00:00",
                                "city": "Amsterdam",
                                "state": "North Holland",
                                "country": "Netherlands"
                            }
                        },
                        {
                            "id": "asset-2",
                            "type": "VIDEO",
                            "duration": 12500
                        }
                    ]
                }
            }
            """
        )

        #expect(response.assets.items.count == 2)
        #expect(response.assets.items[0].exifInfo?.city == "Amsterdam")
        #expect(response.assets.items[0].durationMilliseconds == nil)
        #expect(response.assets.items[1].exifInfo == nil)
        #expect(response.assets.items[1].durationMilliseconds == 12500)
        #expect(response.assets.nextPage == "2")
    }

    @Test func decodesAssetWithPartialExif() throws {
        let asset = try decode(
            AlbumAsset.self,
            from: """
            {
                "id": "asset-3",
                "type": "IMAGE",
                "duration": null,
                "exifInfo": { "dateTimeOriginal": null, "city": "Berlin" }
            }
            """
        )

        #expect(asset.exifInfo?.city == "Berlin")
        #expect(asset.exifInfo?.state == nil)
        #expect(asset.exifInfo?.dateTimeOriginal == nil)
    }

    @Test func decodesAlbumMetadataWithoutAssets() throws {
        let album = try decode(
            Album.self,
            from: """
            {
                "id": "album-1",
                "albumName": "Holidays",
                "albumThumbnailAssetId": "asset-9",
                "createdAt": "2025-11-19T19:52:35.661517+00:00",
                "updatedAt": "2025-11-19T19:52:39.064032+00:00",
                "startDate": "2025-11-06T00:00:00.000Z",
                "lastModifiedAssetTimestamp": "2025-11-19T21:07:02.749Z",
                "assetCount": 5
            }
            """
        )

        #expect(album.id.string == "album-1")
        #expect(album.albumName.string == "Holidays")
    }

    @Test func customStringIdRoundTrips() throws {
        let original = AssetID(rawValue: "abc-123")
        let data = try JSONEncoder().encode(original)

        #expect(String(data: data, encoding: .utf8) == "\"abc-123\"")
        #expect(try JSONDecoder().decode(AssetID.self, from: data) == original)
    }

    @Test func lossyArraySkipsInvalidElements() throws {
        let summaries = try decode(
            LossyArray<AlbumSummary>.self,
            from: """
            [
                {
                    "id": "album-1",
                    "albumName": "Ok",
                    "albumThumbnailAssetId": "asset-9",
                    "createdAt": "2025-11-19T19:52:35.661517+00:00",
                    "updatedAt": "2025-11-19T19:52:39.064032+00:00",
                    "startDate": "2025-11-06T00:00:00.000Z",
                    "lastModifiedAssetTimestamp": "2025-11-19T21:07:02.749Z"
                },
                { "id": "album-2" }
            ]
            """
        ).elements

        #expect(summaries.count == 1)
        #expect(summaries[0].id.string == "album-1")
    }

    @Test func lossyArrayHandlesEmptyAndAllInvalid() throws {
        let empty = try decode(LossyArray<AlbumSummary>.self, from: "[]").elements
        #expect(empty.isEmpty)

        let allInvalid = try decode(
            LossyArray<AlbumSummary>.self,
            from: "[{ \"id\": \"x\" }, { \"nope\": true }]"
        ).elements
        #expect(allInvalid.isEmpty)
    }

    @Test func lossyArraySkipsNullsAndValuesOfOtherShapes() throws {
        let summaries = try decode(
            LossyArray<AlbumSummary>.self,
            from: """
            [null, 7, "text", [1, 2], { "id": "album-1", "albumName": "Ok" }, true]
            """
        ).elements

        #expect(summaries.map(\.id.string) == ["album-1"])
    }

    @Test func lossyArrayRejectsAResponseThatIsNotAnArray() {
        #expect(throws: DecodingError.self) {
            try decode(LossyArray<AlbumSummary>.self, from: #"{ "id": "album-1", "albumName": "Ok" }"#)
        }
    }

    @Test func decodesAlbumSummaryWithOnlyTheRequiredKeys() throws {
        let summary = try decode(AlbumSummary.self, from: #"{ "id": "album-1", "albumName": "Bare" }"#)

        #expect(summary.albumThumbnailAssetId == nil)
        #expect(summary.startDate == nil)
        #expect(summary.assetCount == nil)
    }

    @Test func decodesAlbumChangeMarkers() throws {
        let album = try decode(
            Album.self,
            from: """
            {
                "id": "album-1",
                "albumName": "Holidays",
                "albumThumbnailAssetId": null,
                "lastModifiedAssetTimestamp": "2025-11-19T21:07:02.749Z",
                "assetCount": 5
            }
            """
        )

        #expect(album.albumThumbnailAssetId == nil)
        #expect(album.assetCount == 5)
        #expect(album.lastModifiedAssetTimestamp == "2025-11-19T21:07:02.749Z")
    }

    @Test func decodesAssetFileNameAndExifDimensions() throws {
        let asset = try decode(
            AlbumAsset.self,
            from: """
            {
                "id": "asset-4",
                "type": "VIDEO",
                "duration": 12500,
                "originalFileName": "clip.mov",
                "exifInfo": { "exifImageWidth": 3840, "exifImageHeight": 2160, "fileSizeInByte": 1048576 }
            }
            """
        )

        #expect(asset.originalFileName == "clip.mov")
        #expect(asset.durationMilliseconds == 12500)
        #expect(asset.exifInfo?.exifImageWidth == 3840)
        #expect(asset.exifInfo?.exifImageHeight == 2160)
        #expect(asset.exifInfo?.fileSizeInByte == 1_048_576)
    }

    @Test func rejectsAnAssetWithoutAType() {
        #expect(throws: DecodingError.self) {
            try decode(AlbumAsset.self, from: #"{ "id": "asset-5" }"#)
        }
    }

    @Test func rejectsAnIDThatIsNotAString() {
        #expect(throws: DecodingError.self) {
            try decode(AssetID.self, from: "42")
        }
    }

    @Test func albumsAreIdentifiedByTheirIDAlone() {
        let original = AlbumSummary(
            id: AlbumID(rawValue: "album-1"),
            albumName: AlbumName(rawValue: "Before"),
            albumThumbnailAssetId: AssetID(rawValue: "asset-1"),
            startDate: "2025-01-01",
            assetCount: 1
        )
        let renamed = AlbumSummary(
            id: AlbumID(rawValue: "album-1"),
            albumName: AlbumName(rawValue: "After"),
            albumThumbnailAssetId: AssetID(rawValue: "asset-2"),
            startDate: "2025-02-01",
            assetCount: 2
        )

        #expect(original == renamed)
        #expect(Set([original, renamed]).count == 1)
        #expect(
            Album(id: original.id, albumName: original.albumName, albumThumbnailAssetId: nil)
                == Album(id: original.id, albumName: renamed.albumName, albumThumbnailAssetId: renamed.albumThumbnailAssetId)
        )
    }
}
