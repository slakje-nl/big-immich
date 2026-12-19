import Foundation
import ImmichAPI
import Observation

/// Loads the albums grid: paints the list cached by the previous launch first, then refreshes
/// it from the server in the background.
@Observable
final class AlbumsViewModel {
    private(set) var state: LoadingState<[AlbumSummary]> = .idle
    /// The app has no Immich credentials yet; the view shows the welcome text instead.
    private(set) var notYetSetUp = false

    private let immichClient: ImmichClientProtocol
    private let albumsCache: AlbumsListCache
    private let order: AlbumsOrder = .fromNewest

    init(
        immichClient: ImmichClientProtocol = ImmichClient.shared,
        albumsCache: AlbumsListCache = .shared
    ) {
        self.immichClient = immichClient
        self.albumsCache = albumsCache
    }

    func load() async {
        // Paint instantly from the previous launch's cache, if any; only show the spinner
        // when we have nothing to show yet. Then refresh in the background below.
        if let cached = albumsCache.cached(order: order) {
            state = .loaded(cached)
        } else {
            state = .loading
        }

        do {
            let albums = try await immichClient.findAlbums(order: order)
            albumsCache.set(order: order, albums: albums)
            // Avoid a needless state churn (and focus/scroll reset) when nothing changed.
            if case let .loaded(current) = state, Self.showsSame(current, albums) {
                return
            }
            state = .loaded(albums)
        } catch ImmichAPIError.missingConfig {
            notYetSetUp = true
        } catch {
            // Keep showing the cached list on a refresh failure; only fail hard with nothing.
            if case .loaded = state {
                logError(error)
            } else {
                state = .failed(error.localizedDescription)
                logError(error)
            }
        }
    }

    /// Whether two lists render the same grid. `AlbumSummary` equality is by id only, so it
    /// would miss a renamed album or a changed cover; compare what a cell actually shows.
    static func showsSame(_ lhs: [AlbumSummary], _ rhs: [AlbumSummary]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { old, new in
            old.id == new.id
                && old.albumName == new.albumName
                && old.albumThumbnailAssetId == new.albumThumbnailAssetId
        }
    }
}
