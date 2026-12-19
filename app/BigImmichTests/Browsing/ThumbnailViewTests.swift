@testable import BigImmich
import Combine
import ImmichAPI
import SwiftUI
import Testing
import UIKit

private final class Probe: ObservableObject {
    @Published var assetID: AssetID?
    var loadedCount = 0
    var errors: [Error] = []

    init(assetID: AssetID?) {
        self.assetID = assetID
    }
}

/// Hosts a `ThumbnailView` whose asset the test can swap, the way a grid cell is handed a
/// different asset when the list behind it is refreshed.
private struct ThumbnailHost: View {
    @ObservedObject var probe: Probe
    let immichClient: ImmichClientProtocol

    var body: some View {
        ThumbnailView(
            assetID: probe.assetID,
            isVideo: false,
            isHighlighted: false,
            onLoaded: { probe.loadedCount += 1 },
            onError: { probe.errors.append($0) },
            immichClient: immichClient
        )
    }
}

@MainActor
struct ThumbnailViewTests {
    private let client = RecordingImmichClient(albumSummaries: [], albumAssets: [:])

    @Test func loadsItsAsset() async {
        let asset = AssetID(rawValue: uniqueID("asset"))
        let probe = Probe(assetID: asset)

        let window = show(ThumbnailHost(probe: probe, immichClient: client))
        defer { window.isHidden = true }

        #expect(await waitUntil { probe.loadedCount == 1 })
        #expect(client.requestedThumbnails == [asset])
        #expect(probe.errors.isEmpty)
    }

    @Test func reloadsWhenItsAssetChanges() async {
        let first = AssetID(rawValue: uniqueID("first"))
        let second = AssetID(rawValue: uniqueID("second"))
        let probe = Probe(assetID: first)

        let window = show(ThumbnailHost(probe: probe, immichClient: client))
        defer { window.isHidden = true }

        #expect(await waitUntil { client.requestedThumbnails.contains(first) })

        probe.assetID = second

        #expect(
            await waitUntil { client.requestedThumbnails.contains(second) },
            "the thumbnail kept the previous asset's image instead of loading the new one"
        )
    }

    @Test func requestsNothingWithoutAnAsset() async {
        let probe = Probe(assetID: nil)

        let window = show(ThumbnailHost(probe: probe, immichClient: client))
        defer { window.isHidden = true }

        #expect(await waitUntil { probe.loadedCount == 1 })
        #expect(client.requestedThumbnails.isEmpty)
        #expect(probe.errors.isEmpty)
    }

    @Test func reportsALoadFailure() async {
        client.thumbnailError = TestError()
        let probe = Probe(assetID: AssetID(rawValue: uniqueID("asset")))

        let window = show(ThumbnailHost(probe: probe, immichClient: client))
        defer { window.isHidden = true }

        #expect(await waitUntil { probe.errors.count == 1 })
        #expect(probe.errors.first is TestError)
    }
}
