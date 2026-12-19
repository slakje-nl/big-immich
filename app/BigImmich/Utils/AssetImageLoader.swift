import ImmichAPI
import SwiftUI

/// Single decode/cache path for asset thumbnails shared by the grid thumbnails, the album
/// detail hero image and the slideshow (current + preloaded assets).
///
/// Fetches thumbnail bytes through an injected `ImmichClientProtocol`, decodes them into a
/// SwiftUI `Image` and — when a cache is configured — stores the result keyed by asset id.
final class AssetImageLoader {
    private let immichClient: ImmichClientProtocol
    private let cache: MemoryCache<AssetID, Image>?
    private let diskCache: ImageDiskCache
    private let defaults: UserDefaults

    /// `diskCache` and `defaults` (which holds the two "cache images" settings) default to the
    /// app-wide ones.
    init(
        immichClient: ImmichClientProtocol = ImmichClient.shared,
        cacheCountLimit: Int? = nil,
        diskCache: ImageDiskCache = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.immichClient = immichClient
        self.diskCache = diskCache
        self.defaults = defaults
        cache = cacheCountLimit.map { MemoryCache(countLimit: $0, megaBytesLimit: nil) }
    }

    func clear() {
        cache?.clear()
    }

    /// Fetches, decodes and (when a cache is configured) stores the image for `assetID`.
    /// Returns a cached image immediately when present, so callers can use `load` both to
    /// display and to warm the cache. Throws `URLError(.cannotDecodeContentData)` on decode
    /// failure and rethrows any network error.
    @discardableResult
    func load(
        assetID: AssetID,
        size: ThumbnailSize,
        retries: Int
    ) async throws -> Image {
        if let cached = cache?.get(assetID) {
            return cached
        }

        let diskKey = Self.diskCacheKey(assetID: assetID, size: size)
        let diskCacheEnabled = isDiskCacheEnabled(for: size)
        if diskCacheEnabled,
           let data = diskCache.data(forKey: diskKey),
           let uiImage = UIImage(data: data)
        {
            let image = Image(uiImage: uiImage)
            cache?.set(assetID, value: image)
            return image
        }

        let data = try await immichClient.loadThumbnail(
            assetID: assetID,
            size: size,
            retries: retries
        )
        guard let uiImage = UIImage(data: data) else {
            throw URLError(.cannotDecodeContentData)
        }

        if diskCacheEnabled {
            diskCache.store(data, forKey: diskKey)
        }

        let image = Image(uiImage: uiImage)
        cache?.set(assetID, value: image)
        return image
    }

    /// Whether the on-disk cache is active for this rendition. Browsing renditions
    /// (thumbnail/preview) follow the "cache images" setting; the heavy full-size
    /// slideshow rendition follows the separate, opt-in "cache slideshow images" setting.
    private func isDiskCacheEnabled(for size: ThumbnailSize) -> Bool {
        switch size {
        case .thumbnail, .preview: ImageDiskCache.isThumbnailsEnabled(in: defaults)
        case .fullsize, .original: ImageDiskCache.isFullSizeImagesEnabled(in: defaults)
        }
    }

    /// Disk-cache key for an asset rendition. Includes the size so the different
    /// renditions of one asset (thumbnail / preview / fullsize) don't collide.
    private static func diskCacheKey(assetID: AssetID, size: ThumbnailSize) -> String {
        let sizeKey = switch size {
        case .thumbnail: "thumbnail"
        case .preview: "preview"
        case .fullsize: "fullsize"
        case .original: "original"
        }
        return "\(assetID.string)_\(sizeKey)"
    }
}
