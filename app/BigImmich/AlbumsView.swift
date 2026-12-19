import ImmichAPI
import Sentry
import SwiftUI

struct AlbumsView: View {
    let initialAlbumID: AlbumID?
    let onSelectAlbum: (AlbumID, AlbumName) -> Void
    var immichClient: ImmichClientProtocol = ImmichClient.shared
    /// Injectable so tests get a private store instead of the shared on-disk cache.
    var albumsCache: AlbumsListCache = .shared

    @FocusState private var focusedAlbumID: AlbumID?
    @State private var focusRestored = false
    @State private var state: LoadingState<[AlbumSummary]> = .idle
    @State private var notYetSetUp = false
    @State private var thumbnailErrors: [String] = []

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 16),
        count: 5
    )

    var body: some View {
        VStack {
            ForEach(thumbnailErrors, id: \.self) { error in
                Text(error).foregroundColor(.red)
            }

            if notYetSetUp {
                welcome
            } else {
                switch state {
                case .idle, .loading:
                    ProgressView("Loading albums...")
                        .scaleEffect(1.5)
                        .padding(.top, 50)
                case let .failed(message):
                    Text(message).foregroundColor(.red)
                case let .loaded(albums):
                    grid(albums: albums)
                }
            }
        }
        .task {
            await loadAlbums()
        }
    }

    private var welcome: some View {
        VStack {
            Text("Welcome to Big Immich!").scaleEffect(2)

            Text("It looks like you haven't configured this app yet.")
                .padding(.top, 50)
            Text(
                "In order to do that, go to the Settings page and fill in Immich credentials."
            ).padding(.top, 5)

            Text("Little pro tip:").padding(.top, 50)
            Text(
                "Create a new user just for this app and share selected albums with it."
            ).padding(.top, 5)
            Text(
                "This way, you will be able to control what is accessible on your tv."
            ).padding(.top, 5)
        }
    }

    private func grid(albums: [AlbumSummary]) -> some View {
        ScrollViewReader { scrollProxy in
            ScrollView(.vertical) {
                LazyVGrid(columns: columns, spacing: 16) {
                    // Cells are identified by album, not by position: the list is painted
                    // from the cache and then refreshed, and a cell must not carry one
                    // album's state (its loaded thumbnail, focus) over to another.
                    ForEach(albums) { album in
                        VStack(spacing: 4) {
                            ThumbnailView(
                                assetID: album.albumThumbnailAssetId,
                                isVideo: false,
                                isHighlighted: focusRestored && focusedAlbumID == album.id,
                                onLoaded: {},
                                onError: { error in
                                    if !(error is CancellationError) {
                                        thumbnailErrors.append(
                                            "Asset \(album.id): \(error.localizedDescription)"
                                        )
                                    }
                                },
                                immichClient: immichClient
                            )
                            .aspectRatio(20 / 9, contentMode: .fill)
                            .focused($focusedAlbumID, equals: album.id)
                            .onTapGesture {
                                onSelectAlbum(album.id, album.albumName)
                            }
                            .id(album.id)

                            Text(album.albumName.string)
                                .foregroundColor(.white)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 30)
                .onAppear {
                    focusInitialAlbum(albums: albums, scrollProxy: scrollProxy)
                }
            }
        }
    }

    private func focusInitialAlbum(
        albums: [AlbumSummary],
        scrollProxy: ScrollViewProxy
    ) {
        let target = initialAlbumID
            .flatMap { id in albums.first(where: { $0.id == id }) } ?? albums.first
        guard let targetID = target?.id else { return }
        // The target cell may not be materialized yet in the lazy grid, so scroll to it
        // first and set focus a beat later. Until that restore lands we suppress the
        // custom highlight (focusRestored) so the grid doesn't briefly light up the first
        // cell that the focus engine parks on in the meantime. Reset the flag every time
        // this runs — on back-navigation the @State is preserved and would otherwise stay
        // true, letting the transient item-0 focus show through.
        focusRestored = false
        scrollProxy.scrollTo(targetID, anchor: .center)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            focusedAlbumID = targetID
            focusRestored = true
        }
    }

    /// Whether two lists render the same grid. `AlbumSummary` equality is by id only, so it
    /// would miss a renamed album or a changed cover; compare what a cell actually shows.
    private static func showsSame(_ lhs: [AlbumSummary], _ rhs: [AlbumSummary]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { old, new in
            old.id == new.id
                && old.albumName == new.albumName
                && old.albumThumbnailAssetId == new.albumThumbnailAssetId
        }
    }

    private func loadAlbums() async {
        let order: AlbumsOrder = .fromNewest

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
}
