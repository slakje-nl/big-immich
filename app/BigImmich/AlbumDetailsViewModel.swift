import ImmichAPI
import Observation
import SwiftUI

/// Loads the album details screen: paints the header and item counts cached by the previous
/// visit first, then refreshes both (and the hero image) from the server in the background.
@Observable
final class AlbumDetailsViewModel {
    private(set) var album: Album?
    private(set) var assets: [AlbumAsset]?
    private(set) var thumbnailImage: Image?
    private(set) var isLoading = true
    private(set) var errors: [String] = []

    private let albumID: AlbumID
    private let immichClient: ImmichClientProtocol
    private let albumCache: AlbumDetailCache
    private let assetsCache: AlbumAssetsCache

    init(
        albumID: AlbumID,
        immichClient: ImmichClientProtocol = ImmichClient.shared,
        albumCache: AlbumDetailCache = .shared,
        assetsCache: AlbumAssetsCache = .shared
    ) {
        self.albumID = albumID
        self.immichClient = immichClient
        self.albumCache = albumCache
        self.assetsCache = assetsCache
    }

    private var imageCount: Int {
        assets?.count(where: { $0.assetType == .image }) ?? 0
    }

    private var videoCount: Int {
        assets?.count(where: { $0.assetType == .video }) ?? 0
    }

    private var videoDurationMs: Int {
        (assets ?? [])
            .filter { $0.assetType == .video }
            .reduce(0) { $0 + ($1.durationMilliseconds ?? 0) }
    }

    var itemsCountText: String {
        let images = imageCount
        let videos = videoCount

        var imagesLabel = ""
        if images > 1 {
            imagesLabel = "\(images) images"
        } else if images == 1 {
            imagesLabel = "\(images) image"
        }

        var videosLabel = ""
        if videos > 1 {
            videosLabel = "\(videos) videos"
        } else if videos == 1 {
            videosLabel = "\(videos) video"
        }

        if !imagesLabel.isEmpty, !videosLabel.isEmpty {
            return "\(imagesLabel) and \(videosLabel)"
        } else if !imagesLabel.isEmpty {
            return imagesLabel
        } else if !videosLabel.isEmpty {
            return videosLabel
        }

        return "no items"
    }

    func slideshowDurationText(imageInterval: Int) -> String {
        guard assets != nil else { return "" }

        let duration = slideshowDurationMinutes(
            imageCount: imageCount,
            videoDurationMilliseconds: videoDurationMs,
            imageInterval: imageInterval
        )
        if duration == 1 {
            return "\(duration) minute"
        }

        return "\(duration) minutes"
    }

    func load() async {
        isLoading = true

        // Paint instantly from the previous visit's disk caches, if any, then refresh below.
        // Albums change rarely, so the cached header and asset list are almost always still
        // correct; a brand-new album shows the spinner until its list loads.
        if let cachedAlbum = albumCache.cached(albumID: albumID) {
            album = cachedAlbum
        }
        if let cachedAssets = assetsCache.cached(albumID: albumID) {
            assets = cachedAssets
        }
        if album != nil, assets != nil {
            isLoading = false
        }

        do {
            // The album header and its asset list are independent — fetch concurrently. The
            // item counts and duration are derived from the full asset list, which the
            // slideshow and asset grid cache too, so this visit warms them all at once.
            async let albumTask = immichClient.getAlbum(albumID: albumID)
            async let assetsTask = immichClient.getAlbumAssets(albumID: albumID)

            let loadedAlbum = try await albumTask
            album = loadedAlbum
            albumCache.set(loadedAlbum)

            async let thumbnailTask = fetchThumbnail(for: loadedAlbum)

            let loadedAssets = try await assetsTask
            assets = loadedAssets
            assetsCache.set(albumID: albumID, assets: loadedAssets)

            thumbnailImage = try await thumbnailTask
        } catch {
            // Only surface the error if we had nothing cached to fall back on.
            if assets == nil {
                errors.append(error.localizedDescription)
            }
            logError(error)
        }
        isLoading = false
    }

    private func fetchThumbnail(for album: Album) async throws -> Image? {
        guard let thumbnailAssetId = album.albumThumbnailAssetId else { return nil }
        return try await AssetImageLoader(immichClient: immichClient)
            .load(assetID: thumbnailAssetId, size: .preview, retries: 3)
    }
}
