@testable import BigImmich
import Foundation
import ImmichAPI
import Testing

/// Every test works on private caches: `AppCaches.clear()` without arguments would wipe the
/// caches shared by the whole test process.
struct AppCachesTests {
    private let images = ImageDiskCache(directoryName: "test-\(UUID().uuidString)")
    private let albums = AlbumsListCache(store: freshStore())
    private let details = AlbumDetailCache(store: freshStore())
    private let assets = AlbumAssetsCache(store: freshStore())

    private var caches: [DiskCacheReporting] {
        [images, albums, details, assets]
    }

    private func fillEveryCache() {
        images.store(Data("image bytes".utf8), forKey: "asset_thumbnail")
        albums.set(order: .fromNewest, albums: [AlbumSummary.dummy(id: "album")])
        details.set(Album.dummy(id: "album"))
        assets.set(albumID: AlbumID(rawValue: "album"), assets: [AlbumAsset.dummy(id: "asset")])
    }

    @Test func emptyCachesTakeNoSpace() {
        #expect(AppCaches.totalSizeBytes(of: caches) == 0)
    }

    @Test func noCachesTakeNoSpace() {
        #expect(AppCaches.totalSizeBytes(of: []) == 0)
    }

    @Test func theTotalSizeIsTheSumOfEveryCache() {
        fillEveryCache()
        defer { AppCaches.clear(caches) }

        let sizes = caches.map { $0.totalSizeBytes() }

        #expect(sizes.allSatisfy { $0 > 0 })
        #expect(AppCaches.totalSizeBytes(of: caches) == sizes.reduce(0, +))
    }

    @Test func clearEmptiesEveryCache() {
        fillEveryCache()

        AppCaches.clear(caches)

        #expect(caches.map { $0.totalSizeBytes() } == [0, 0, 0, 0])
        #expect(images.data(forKey: "asset_thumbnail") == nil)
        #expect(albums.cached(order: .fromNewest) == nil)
        #expect(details.cached(albumID: AlbumID(rawValue: "album")) == nil)
        #expect(assets.cached(albumID: AlbumID(rawValue: "album")) == nil)
    }

    @Test func clearingSomeCachesLeavesTheOthersAlone() {
        fillEveryCache()
        defer { AppCaches.clear(caches) }

        AppCaches.clear([images])

        #expect(images.totalSizeBytes() == 0)
        #expect(albums.cached(order: .fromNewest) != nil)
    }

    /// The Settings "Cache size" and "Clear" controls must cover every cache the app keeps.
    @Test func theAppWideListHoldsEverySharedCache() {
        let all = AppCaches.all.map { $0 as AnyObject }

        #expect(all.count == 4)
        #expect(all.contains { $0 === ImageDiskCache.shared })
        #expect(all.contains { $0 === AlbumDetailCache.shared })
        #expect(all.contains { $0 === AlbumsListCache.shared })
        #expect(all.contains { $0 === AlbumAssetsCache.shared })
    }
}
