import ImmichAPI
import SwiftUI

struct ContentView: View {
    @StateObject private var router: AppRouter
    private let immichClient: ImmichClientProtocol

    /// The router and client are injectable so tests can drive the navigation against a fake.
    init(
        router: @autoclosure @escaping () -> AppRouter = AppRouter(),
        immichClient: ImmichClientProtocol = ImmichClient.shared
    ) {
        _router = StateObject(wrappedValue: router())
        self.immichClient = immichClient
    }

    var body: some View {
        ZStack {
            if router.isShowingSlideshow, let albumID = router.albumID,
               let albumName = router.albumName
            {
                SlideshowView(
                    initialAlbumID: albumID,
                    initialAlbumName: albumName,
                    initialAssetID: router.assetID,
                    onExit: { exitAlbumID, exitAlbumName, exitAssetID in
                        router.exitSlideshow(
                            albumID: exitAlbumID,
                            albumName: exitAlbumName,
                            assetID: exitAssetID
                        )
                    }
                )
                .zIndex(50)
            } else if router.selectedTab == .settings {
                // Settings is its own full-page destination — no top menu. It handles its own
                // back button (two-stage: detail → sidebar, sidebar → exit).
                SettingsView(onExit: router.exitSettings)
            } else {
                VStack {
                    Picker("Menu", selection: $router.selectedTab) {
                        Text("Albums").tag(Tab.albums)
                        if router.selectedTab == .albumAssets,
                           let albumName = router.albumName
                        {
                            Text(albumName.string).tag(Tab.albumAssets)
                        }
                        if router.selectedTab == .albumDetails,
                           let albumName = router.albumName
                        {
                            Text(albumName.string).tag(Tab.albumDetails)
                        }
                        Text("Settings").tag(Tab.settings)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 1200)
                    .padding(.top, 40)
                    .onChange(of: router.selectedTab) {
                        router.handleTabChange()
                    }
                    .onExitCommand(perform: router.handleExitCommand)

                    Spacer()

                    tabContent

                    Spacer()
                }
            }
        }.onOpenURL { url in
            router.openTopShelfLink(url)
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch router.selectedTab {
        case .albums:
            AlbumsView(
                initialAlbumID: router.albumID,
                onSelectAlbum: { selectedAlbumID, selectedAlbumName in
                    router.selectAlbum(selectedAlbumID, selectedAlbumName)
                },
                immichClient: immichClient
            )
        case .albumDetails:
            if let albumID = router.albumID {
                AlbumDetailsView(
                    albumID: albumID,
                    initialyFocusedButton: router.albumDetailsInitialFocus,
                    startSlideshow: {
                        router.startSlideshow(assetID: nil)
                    },
                    viewAssets: {
                        router.viewAssets()
                    },
                    onExit: {
                        router.exitAlbumDetails()
                    },
                    immichClient: immichClient
                )
                // The screen loads its album once. Tie it to the album, so opening another
                // one while it is on screen (a Top Shelf link) shows that album instead.
                .id(albumID)
            }
        case .albumAssets:
            if let albumID = router.albumID {
                AlbumAssetsView(
                    albumID: albumID,
                    initialAssetID: router.assetID,
                    startSlideshow: { exitAssetID in
                        router.startSlideshow(assetID: exitAssetID)
                    },
                    onExit: {
                        router.exitAlbumAssets()
                    },
                    immichClient: immichClient
                )
            }
        case .settings:
            // Rendered full-page above, outside the tab chrome.
            EmptyView()
        }
    }
}
