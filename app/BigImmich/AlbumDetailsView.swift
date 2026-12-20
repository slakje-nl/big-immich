import ImmichAPI
import Sentry
import SwiftUI

enum ButtonFocus: Hashable {
    case slideshow
    case viewAssets
}

struct AlbumDetailsView: View {
    let albumID: AlbumID
    let initialyFocusedButton: ButtonFocus
    let startSlideshow: () -> Void
    let viewAssets: () -> Void
    let onExit: () -> Void

    @FocusState private var focusedButton: ButtonFocus?
    @State private var model: AlbumDetailsViewModel

    @AppStorage("slideshowInterval") private var slideshowInterval: Int = 5

    /// The client and caches are injectable so tests can run the view against fakes and
    /// private stores instead of the real server and the shared on-disk caches.
    init(
        albumID: AlbumID,
        initialyFocusedButton: ButtonFocus,
        startSlideshow: @escaping () -> Void,
        viewAssets: @escaping () -> Void,
        onExit: @escaping () -> Void,
        immichClient: ImmichClientProtocol = ImmichClient.shared,
        albumCache: AlbumDetailCache = .shared,
        assetsCache: AlbumAssetsCache = .shared
    ) {
        self.albumID = albumID
        self.initialyFocusedButton = initialyFocusedButton
        self.startSlideshow = startSlideshow
        self.viewAssets = viewAssets
        self.onExit = onExit
        _model = State(initialValue: AlbumDetailsViewModel(
            albumID: albumID,
            immichClient: immichClient,
            albumCache: albumCache,
            assetsCache: assetsCache
        ))
    }

    var body: some View {
        GeometryReader { geo in
            VStack {
                if !model.errors.isEmpty {
                    ForEach(model.errors, id: \.self) { error in
                        Text(error)
                            .foregroundColor(.red)
                    }
                }

                if model.isLoading {
                    ProgressView("Loading album...")
                        .scaleEffect(1.5)
                        .padding(.top, 50)
                } else {
                    if let album = model.album {
                        Spacer()

                        HStack(alignment: .top, spacing: 20) {
                            // left side: album thumbnail
                            if let thumbnailImage = model.thumbnailImage {
                                thumbnailImage
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: geo.size.width * 0.8 * 0.4)
                                    .cornerRadius(12)
                                    .shadow(radius: 5)
                            } else {
                                Rectangle()
                                    .fill(Color.gray.opacity(0.3))
                                    .frame(
                                        width: geo.size.width * 0.8 * 0.4,
                                        height: geo.size.width * 0.8 * 0.4
                                    )
                                    .cornerRadius(12)
                                    .overlay(ProgressView())
                            }

                            Spacer()

                            // right side: album details, buttons
                            VStack(alignment: .leading, spacing: 12) {
                                VStack(alignment: .leading, spacing: 20) {
                                    Text(album.albumName.string)
                                        .font(.title2)
                                        .fontWeight(.bold)

                                    Text("Items: \(model.itemsCountText)")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                        .padding(.bottom, 30)

                                    Button(action: startSlideshow) {
                                        Label(
                                            "Slideshow (\(model.slideshowDurationText(imageInterval: slideshowInterval)))",
                                            systemImage: "play.circle"
                                        )
                                        .padding(20)
                                        .frame(maxWidth: .infinity)
                                        .background(Color.blue)
                                        .foregroundColor(.white)
                                        .cornerRadius(8)
                                    }.focused(
                                        $focusedButton,
                                        equals: .slideshow
                                    )
                                    .accessibilityIdentifier("startSlideshowButton")

                                    Button(action: viewAssets) {
                                        Label(
                                            "View assets",
                                            systemImage: "photo.on.rectangle"
                                        )
                                        .padding(20)
                                        .frame(maxWidth: .infinity)
                                        .background(Color.green)
                                        .foregroundColor(.white)
                                        .cornerRadius(8)
                                    }.focused(
                                        $focusedButton,
                                        equals: .viewAssets
                                    )
                                    .accessibilityIdentifier("viewAssetsButton")
                                }
                            }
                            .frame(
                                maxWidth: geo.size.width * 0.8 * 0.6,
                                alignment: .top
                            )
                            .padding()
                            // Focus a button as soon as the buttons are there: with a cached
                            // album that is at once, long before a slow server answers. A beat
                            // later, because a view cannot take the focus while it appears.
                            .onAppear {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                    focusedButton = initialyFocusedButton
                                }
                            }
                        }
                        .frame(width: geo.size.width * 0.8, alignment: .top)
                        .padding()

                        Spacer()
                    }
                }
            }
            .frame(
                width: geo.size.width,
                height: geo.size.height,
                alignment: .top
            )
        }
        .task {
            await model.load()
        }
        .onExitCommand(perform: onExit)
    }
}
