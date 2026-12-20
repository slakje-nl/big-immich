@testable import BigImmich
import Foundation
import ImmichAPI
import UIKit

/// Records which thumbnails get requested: a view that keeps showing what it showed before
/// a refresh never asks for the thumbnail it is now supposed to show.
final class RecordingImmichClient: FakeImmichClient {
    private(set) var requestedThumbnails: [AssetID] = []
    private(set) var requestedAlbums: [AlbumID] = []
    /// While `false`, album and asset requests wait, which keeps the cached content on screen.
    var refreshReleased = true
    var refreshError: Error?
    var thumbnailError: Error?
    var album: Album?
    var albumSummariesNow: [AlbumSummary]?
    var albumAssetsNow: [AlbumID: [AlbumAsset]]?

    private func waitForRelease() async throws {
        while !refreshReleased {
            try await Task.sleep(for: .milliseconds(10))
        }
        if let refreshError {
            throw refreshError
        }
    }

    override func findAlbums(order: AlbumsOrder) async throws -> [AlbumSummary] {
        try await waitForRelease()
        if let albumSummariesNow {
            return albumSummariesNow
        }
        return try await super.findAlbums(order: order)
    }

    override func getAlbum(albumID: AlbumID) async throws -> Album {
        requestedAlbums.append(albumID)
        try await waitForRelease()
        if let album {
            return album
        }
        return try await super.getAlbum(albumID: albumID)
    }

    override func getAlbumAssets(albumID: AlbumID) async throws -> [AlbumAsset] {
        try await waitForRelease()
        if let assets = albumAssetsNow?[albumID] {
            return assets
        }
        return try await super.getAlbumAssets(albumID: albumID)
    }

    override func loadThumbnail(
        assetID: AssetID,
        size _: ThumbnailSize,
        retries _: Int
    ) async throws -> Data {
        requestedThumbnails.append(assetID)
        if let thumbnailError {
            throw thumbnailError
        }
        // A real, decodable image, so the caller takes its normal "loaded" path.
        return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).pngData { context in
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }
}

struct TestError: Error, LocalizedError {
    var errorDescription: String? {
        "test error"
    }
}
