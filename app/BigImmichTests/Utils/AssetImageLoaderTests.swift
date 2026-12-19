@testable import BigImmich
import Foundation
import ImmichAPI
import Testing

/// The loader is given a private disk cache and a private defaults suite (holding the two
/// "cache images" settings), so nothing here reads or changes what the app itself uses.
@MainActor
final class AssetImageLoaderTests {
    private let suiteName = "test-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let diskCache = ImageDiskCache(directoryName: "test-\(UUID().uuidString)")
    private let client = RecordingImmichClient(albumSummaries: [], albumAssets: [:])
    private let asset = AssetID(rawValue: "asset")

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    deinit {
        diskCache.clear()
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makeLoader(
        client: ImmichClientProtocol? = nil,
        memoryCache: Bool = false
    ) -> AssetImageLoader {
        AssetImageLoader(
            immichClient: client ?? self.client,
            cacheCountLimit: memoryCache ? 10 : nil,
            diskCache: diskCache,
            defaults: defaults
        )
    }

    private func turnOffDiskCaching() {
        defaults.set(false, forKey: "cacheThumbnails")
        defaults.set(false, forKey: "cacheFullSizeImages")
    }

    // MARK: - Memory cache

    @Test func anImageInTheMemoryCacheIsNotRequestedAgain() async throws {
        turnOffDiskCaching()
        let loader = makeLoader(memoryCache: true)

        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)
        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)

        #expect(client.requestedThumbnails == [asset])
    }

    @Test func withoutAnyCacheEveryLoadIsARequest() async throws {
        turnOffDiskCaching()
        let loader = makeLoader()

        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)
        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)

        #expect(client.requestedThumbnails == [asset, asset])
    }

    @Test func clearingTheLoaderForgetsItsMemoryCache() async throws {
        turnOffDiskCaching()
        let loader = makeLoader(memoryCache: true)
        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)

        loader.clear()
        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)

        #expect(client.requestedThumbnails == [asset, asset])
    }

    @Test func theMemoryCacheKeepsEachAssetApart() async throws {
        turnOffDiskCaching()
        let loader = makeLoader(memoryCache: true)
        let other = AssetID(rawValue: "other")

        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)
        try await loader.load(assetID: other, size: .thumbnail, retries: 0)

        #expect(client.requestedThumbnails == [asset, other])
    }

    // MARK: - Failures

    @Test func bytesThatAreNotAnImageThrowADecodingError() async {
        // The base fake answers with empty data.
        let undecodable = FakeImmichClient(albumSummaries: [], albumAssets: [:])
        let loader = makeLoader(client: undecodable, memoryCache: true)

        let error = await #expect(throws: URLError.self) {
            try await loader.load(assetID: self.asset, size: .thumbnail, retries: 0)
        }

        #expect(error?.code == .cannotDecodeContentData)
        #expect(diskCache.totalSizeBytes() == 0)
    }

    @Test func aNetworkErrorIsPassedOn() async {
        client.thumbnailError = URLError(.notConnectedToInternet)
        let loader = makeLoader(memoryCache: true)

        let error = await #expect(throws: URLError.self) {
            try await loader.load(assetID: self.asset, size: .thumbnail, retries: 0)
        }

        #expect(error?.code == .notConnectedToInternet)
    }

    @Test func aFailedLoadIsTriedAgainNextTime() async throws {
        let loader = makeLoader(memoryCache: true)
        client.thumbnailError = TestError()
        await #expect(throws: TestError.self) {
            try await loader.load(assetID: self.asset, size: .thumbnail, retries: 0)
        }

        client.thumbnailError = nil
        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)

        #expect(client.requestedThumbnails == [asset, asset])
    }

    // MARK: - Disk cache

    @Test func browsingRenditionsAreCachedOnDiskUnlessTurnedOff() async throws {
        for size in [ThumbnailSize.thumbnail, .preview] {
            try await makeLoader().load(assetID: asset, size: size, retries: 0)
        }
        #expect(client.requestedThumbnails.count == 2)
        #expect(diskCache.totalSizeBytes() > 0)

        // A new loader, as every thumbnail view creates: served from disk, no request.
        for size in [ThumbnailSize.thumbnail, .preview] {
            try await makeLoader().load(assetID: asset, size: size, retries: 0)
        }
        #expect(client.requestedThumbnails.count == 2)
    }

    @Test func browsingRenditionsAreNotCachedOnDiskWhenTurnedOff() async throws {
        defaults.set(false, forKey: "cacheThumbnails")
        defaults.set(true, forKey: "cacheFullSizeImages")

        for size in [ThumbnailSize.thumbnail, .preview] {
            try await makeLoader().load(assetID: asset, size: size, retries: 0)
            try await makeLoader().load(assetID: asset, size: size, retries: 0)
        }

        #expect(client.requestedThumbnails.count == 4)
        #expect(diskCache.totalSizeBytes() == 0)
    }

    @Test func slideshowRenditionsAreNotCachedOnDiskUnlessTurnedOn() async throws {
        for size in [ThumbnailSize.fullsize, .original] {
            try await makeLoader().load(assetID: asset, size: size, retries: 0)
            try await makeLoader().load(assetID: asset, size: size, retries: 0)
        }

        #expect(client.requestedThumbnails.count == 4)
        #expect(diskCache.totalSizeBytes() == 0)
    }

    @Test func slideshowRenditionsAreCachedOnDiskWhenTurnedOn() async throws {
        defaults.set(false, forKey: "cacheThumbnails")
        defaults.set(true, forKey: "cacheFullSizeImages")

        for size in [ThumbnailSize.fullsize, .original] {
            try await makeLoader().load(assetID: asset, size: size, retries: 0)
            try await makeLoader().load(assetID: asset, size: size, retries: 0)
        }

        #expect(client.requestedThumbnails.count == 2)
        #expect(diskCache.totalSizeBytes() > 0)
    }

    @Test func aSettingTurnedOffStopsReadingWhatIsAlreadyOnDisk() async throws {
        try await makeLoader().load(assetID: asset, size: .thumbnail, retries: 0)
        defaults.set(false, forKey: "cacheThumbnails")

        try await makeLoader().load(assetID: asset, size: .thumbnail, retries: 0)

        #expect(client.requestedThumbnails == [asset, asset])
    }

    @Test func eachRenditionOfAnAssetHasItsOwnDiskEntry() async throws {
        try await makeLoader().load(assetID: asset, size: .thumbnail, retries: 0)

        try await makeLoader().load(assetID: asset, size: .preview, retries: 0)

        #expect(client.requestedThumbnails == [asset, asset])
    }

    @Test func anImageReadFromDiskIsKeptInTheMemoryCache() async throws {
        try await makeLoader().load(assetID: asset, size: .thumbnail, retries: 0)
        let loader = makeLoader(memoryCache: true)
        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)

        diskCache.clear()
        try await loader.load(assetID: asset, size: .thumbnail, retries: 0)

        #expect(client.requestedThumbnails == [asset])
    }

    @Test func unreadableBytesOnDiskAreReplacedByAFreshDownload() async throws {
        diskCache.store(Data("not an image".utf8), forKey: "asset_thumbnail")

        try await makeLoader().load(assetID: asset, size: .thumbnail, retries: 0)
        #expect(client.requestedThumbnails == [asset])

        try await makeLoader().load(assetID: asset, size: .thumbnail, retries: 0)
        #expect(client.requestedThumbnails == [asset])
    }
}
