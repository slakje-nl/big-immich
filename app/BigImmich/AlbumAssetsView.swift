import ImmichAPI
import Sentry
import SwiftUI

struct AlbumAssetsView: View {
    let albumID: AlbumID
    let initialAssetID: AssetID?
    let startSlideshow: (AssetID) -> Void
    let onExit: () -> Void
    let immichClient: ImmichClientProtocol

    @FocusState private var focusedAssetID: AssetID?
    @State private var focusRestored = false
    @State private var model: AlbumAssetsViewModel
    @State private var thumbnailErrors: [String] = []

    /// The client and cache are injectable so tests can run the view against fakes and a
    /// private store instead of the real server and the shared on-disk cache.
    init(
        albumID: AlbumID,
        initialAssetID: AssetID?,
        startSlideshow: @escaping (AssetID) -> Void,
        onExit: @escaping () -> Void,
        immichClient: ImmichClientProtocol = ImmichClient.shared,
        assetsCache: AlbumAssetsCache = .shared
    ) {
        self.albumID = albumID
        self.initialAssetID = initialAssetID
        self.startSlideshow = startSlideshow
        self.onExit = onExit
        self.immichClient = immichClient
        _model = State(initialValue: AlbumAssetsViewModel(
            albumID: albumID,
            immichClient: immichClient,
            assetsCache: assetsCache
        ))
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

            switch model.state {
            case .idle, .loading:
                EmptyView()
            case let .failed(message):
                Text(message).foregroundColor(.red)
            case let .loaded(assets):
                grid(assets: assets)
            }
        }
        .task {
            await model.load()
        }
        .onExitCommand(perform: onExit)
    }

    private func grid(assets: [AlbumAsset]) -> some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    // Cells are identified by asset, not by position: the grid is painted
                    // from the cache and then refreshed, and a cell must not carry one
                    // asset's state (its loaded thumbnail, focus) over to another.
                    ForEach(assets) { asset in
                        ThumbnailView(
                            assetID: asset.id,
                            isVideo: asset.assetType == .video,
                            isHighlighted: focusRestored && focusedAssetID == asset.id,
                            onLoaded: {},
                            onError: { error in
                                thumbnailErrors.append(
                                    "Asset \(asset.id): \(error.localizedDescription)"
                                )
                                logError(error)
                            },
                            immichClient: immichClient
                        )
                        .aspectRatio(20 / 9, contentMode: .fit)
                        .focused($focusedAssetID, equals: asset.id)
                        .onTapGesture {
                            startSlideshow(asset.id)
                        }
                        .id(asset.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 20)
                .onAppear {
                    focusInitialAsset(assets: assets, scrollProxy: scrollProxy)
                }
            }
        }
    }

    private func focusInitialAsset(
        assets: [AlbumAsset],
        scrollProxy: ScrollViewProxy
    ) {
        let target = initialAssetID
            .flatMap { id in assets.first(where: { $0.id == id }) } ?? assets.first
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
            focusedAssetID = targetID
            focusRestored = true
        }
    }
}
