@testable import BigImmich
import Foundation
import ImmichAPI
import Testing
import UIKit

/// The app's root view: the router's state turned into screens.
@MainActor
struct ContentViewTests {
    private let router = AppRouter()
    private let client: RecordingImmichClient = {
        let client = RecordingImmichClient(albumSummaries: [], albumAssets: [:])
        // Every request fails, so the screens under test never write to the shared caches.
        client.refreshError = TestError()
        return client
    }()

    @Test func aTopShelfLinkReplacesTheAlbumDetailsAlreadyOnScreen() async throws {
        let shown = AlbumID(rawValue: uniqueID("shown"))
        let linked = AlbumID(rawValue: uniqueID("linked"))
        router.selectAlbum(shown, AlbumName(rawValue: "Shown"))

        let window = show(ContentView(router: router, immichClient: client))
        defer { window.isHidden = true }

        #expect(await waitUntil { client.requestedAlbums == [shown] })

        // The app is sitting on one album's details when another is opened from the Top Shelf.
        let url = try #require(
            URL(string: "bigimmich://album/details?albumID=\(linked.string)&albumName=Linked")
        )
        router.openTopShelfLink(url)

        #expect(
            await waitUntil { client.requestedAlbums == [shown, linked] },
            "the details screen kept showing the album it was opened with"
        )
    }
}
