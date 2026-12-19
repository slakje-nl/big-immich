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
        // Keyed by the asset: a cell that is handed a different asset (the list behind it
        // was refreshed) must reload instead of keeping the previous asset's image.
        .task(id: assetID) {
            await loadThumbnail()
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .focusable(true)
        // Not spoken by VoiceOver and not visible: lets UI tests tell which asset's image a
        // cell is showing right now (empty until one is on screen).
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
        // Drop an image that belongs to another asset; keep it when the same asset is
        // merely loaded again (the cell scrolled back into view), to avoid a flash.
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
        // A cancelled load was superseded by one for another asset (or the cell is gone);
        // the loading state now belongs to that newer load.
        guard !Task.isCancelled else { return }
        isLoading = false
        onLoaded()
    }
}
