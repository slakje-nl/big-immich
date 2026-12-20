import ImmichAPI
import Sentry
import SwiftUI

struct AlbumsView: View {
    let initialAlbumID: AlbumID?
    let onSelectAlbum: (AlbumID, AlbumName) -> Void
    let immichClient: ImmichClientProtocol

    @FocusState private var focusedAlbumID: AlbumID?
    @State private var focusRestored = false
    /// The album the focus was last on while it was in the grid; `nil` once the viewer has
    /// moved the focus out of the grid. Lets a refresh that removes that album hand the focus
    /// to a neighbour instead of leaving nothing focused.
    @State private var gridFocusAlbumID: AlbumID?
    @State private var model: AlbumsViewModel
    @State private var thumbnailErrors: [String] = []

    /// The client and cache are injectable so tests can run the view against fakes and a
    /// private store instead of the real server and the shared on-disk cache.
    init(
        initialAlbumID: AlbumID?,
        onSelectAlbum: @escaping (AlbumID, AlbumName) -> Void,
        immichClient: ImmichClientProtocol = ImmichClient.shared,
        albumsCache: AlbumsListCache = .shared
    ) {
        self.initialAlbumID = initialAlbumID
        self.onSelectAlbum = onSelectAlbum
        self.immichClient = immichClient
        _model = State(
            initialValue: AlbumsViewModel(immichClient: immichClient, albumsCache: albumsCache)
        )
    }

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 16),
        count: 5
    )

    var body: some View {
        VStack {
            ForEach(thumbnailErrors, id: \.self) { error in
                Text(error).foregroundColor(.red)
            }

            if model.notYetSetUp {
                welcome
            } else {
                switch model.state {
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
            await model.load()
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
            // One section for the focus engine: Down from the menu lands in the grid even
            // when its only album sits far to the left of the menu.
            .focusSection()
            .onChange(of: focusedAlbumID) { _, focused in
                if let focused {
                    gridFocusAlbumID = focused
                } else if let last = gridFocusAlbumID, shownAlbumIDs.contains(last) {
                    // The album is still there, so the viewer moved the focus away.
                    gridFocusAlbumID = nil
                }
            }
            .onChange(of: albums.map(\.id)) { old, new in
                guard let lost = gridFocusAlbumID, !new.contains(lost),
                      let successor = FocusAfterRefresh.successor(of: lost, in: old, remaining: new)
                else { return }
                gridFocusAlbumID = successor
                scrollProxy.scrollTo(successor, anchor: .center)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    focusedAlbumID = successor
                    focusRestored = true
                }
            }
        }
    }

    /// The albums on screen right now, read from the model rather than captured by a closure.
    private var shownAlbumIDs: [AlbumID] {
        if case let .loaded(albums) = model.state {
            return albums.map(\.id)
        }
        return []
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
}
