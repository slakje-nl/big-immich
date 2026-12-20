import ImmichAPI
import Sentry
import SwiftUI

struct ThumbnailView: View {
    let assetID: AssetID?
    let isVideo: Bool
    let isHighlighted: Bool
    let onLoaded: () -> Void
    let onError: (Error) -> Void
    var immichClient: ImmichClientProtocol = ImmichClient.shared

    @State private var image: Image?
    @State private var loadedAssetID: AssetID?
    @State private var isLoading = true

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image {
                image
                    .resizable()
                    .scaledToFill()
                    .frame(height: 150)
                    .clipped()
                    .cornerRadius(8)
            } else if isLoading {
                ProgressView()
                    .frame(height: 150)
            } else {
                Color.gray
                    .frame(height: 150)
            }

            if isVideo {
                Image(systemName: "video.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .padding(6)
                    .background(.black.opacity(0.5))
                    .clipShape(Circle())
                    .padding(8)
            }
        }
        // Keyed by the asset, so a cell handed another asset by a refresh reloads.
        .task(id: assetID) {
            await loadThumbnail()
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .focusable(true)
        // For UI tests: which asset's image the cell is showing.
        .accessibilityIdentifier("thumbnail:\(loadedAssetID?.string ?? "")")
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isHighlighted ? Color.white : Color.clear, lineWidth: 6)
        )
        .shadow(color: isHighlighted ? .white.opacity(0.8) : .clear, radius: 8)
        .scaleEffect(isHighlighted ? 1.05 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: isHighlighted)
    }

    private func loadThumbnail() async {
        // Keep the image when the same asset is loaded again (scrolled back), to avoid a flash.
        if loadedAssetID != assetID {
            image = nil
            loadedAssetID = nil
        }
        guard let assetID else {
            isLoading = false
            onLoaded()
            return
        }
        isLoading = true
        do {
            let loaded = try await AssetImageLoader(immichClient: immichClient)
                .load(assetID: assetID, size: .thumbnail, retries: 3)
            try Task.checkCancellation()
            image = loaded
            loadedAssetID = assetID
        } catch {
            if !(error is CancellationError) {
                onError(error)
                logError(error)
            }
        }
        // A cancelled load was superseded; the loading state belongs to the newer one.
        guard !Task.isCancelled else { return }
        isLoading = false
        onLoaded()
    }
}
