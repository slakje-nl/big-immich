import Foundation
import ImmichAPI
import Observation

/// Loads an album's asset grid: paints the list cached by the previous visit first, then
/// refreshes it from the server in the background.
@Observable
final class AlbumAssetsViewModel {
    private(set) var state: LoadingState<[AlbumAsset]> = .idle

    private let albumID: AlbumID
    private let immichClient: ImmichClientProtocol
    private let assetsCache: AlbumAssetsCache

    init(
        albumID: AlbumID,
        immichClient: ImmichClientProtocol = ImmichClient.shared,
        assetsCache: AlbumAssetsCache = .shared
    ) {
        self.albumID = albumID
        self.immichClient = immichClient
        self.assetsCache = assetsCache
    }

    func load() async {
        // Paint instantly from the previous visit's cache; only spin when we have nothing.
        if let cached = assetsCache.cached(albumID: albumID) {
            state = .loaded(cached)
        } else {
            state = .loading
        }

        do {
            let assets = try await immichClient.getAlbumAssets(albumID: albumID)
            assetsCache.set(albumID: albumID, assets: assets)
            // Skip the re-render (and focus/scroll reset) when the asset set is unchanged.
            if case let .loaded(current) = state, current.map(\.id) == assets.map(\.id) {
                return
            }
            state = .loaded(assets)
        } catch {
            // Keep the cached grid on a refresh failure; only fail hard with nothing to show.
            if case .loaded = state {
                logError(error)
            } else {
                state = .failed(error.localizedDescription)
                logError(error)
            }
        }
    }
}
