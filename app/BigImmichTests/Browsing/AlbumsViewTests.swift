@testable import BigImmich
import ImmichAPI
import Testing
import UIKit

/// The albums grid on screen. What the list contains is covered by `AlbumsViewModelTests`;
/// these cover what only the rendered grid decides: that each cell ends up with the cover of
/// the album it shows once a refresh changes the list it was painted with from the cache.
@MainActor
struct AlbumsViewTests {
    private let cache = AlbumsListCache(store: freshStore())

    @Test func loadsTheCoverOfAnAlbumAddedByTheRefresh() async {
        let coverA = AssetID(rawValue: uniqueID("cover-a"))
        let coverB = AssetID(rawValue: uniqueID("cover-b"))
        let coverNew = AssetID(rawValue: uniqueID("cover-new"))
        let albumA = AlbumSummary.named("a", cover: coverA)
        let albumB = AlbumSummary.named("b", cover: coverB)

        // The cache knows two albums; the server has since gained a newer one, listed first,
        // which shifts every cached album one cell along.
        cache.set(order: .fromNewest, albums: [albumA, albumB])
        let client = RecordingImmichClient(
            albumSummaries: [.named("new", cover: coverNew), albumA, albumB],
            albumAssets: [:]
        )
        client.refreshReleased = false

        let window = show(AlbumsView(
            initialAlbumID: nil,
            onSelectAlbum: { _, _ in },
            immichClient: client,
            albumsCache: cache
        ))
        defer { window.isHidden = true }

        #expect(await waitUntil {
            client.requestedThumbnails.contains(coverA) && client.requestedThumbnails.contains(coverB)
        })
        #expect(!client.requestedThumbnails.contains(coverNew))

        client.refreshReleased = true

        #expect(
            await waitUntil { client.requestedThumbnails.contains(coverNew) },
            "the new album's cell kept showing the cover of the album it displaced"
        )
    }

    @Test func reloadsACoverChangedByTheRefresh() async {
        let oldCover = AssetID(rawValue: uniqueID("old-cover"))
        let newCover = AssetID(rawValue: uniqueID("new-cover"))

        // Same album, same position — only its cover differs from the cached copy.
        cache.set(order: .fromNewest, albums: [.named("a", cover: oldCover)])
        let client = RecordingImmichClient(
            albumSummaries: [.named("a", cover: newCover)],
            albumAssets: [:]
        )
        client.refreshReleased = false

        let window = show(AlbumsView(
            initialAlbumID: nil,
            onSelectAlbum: { _, _ in },
            immichClient: client,
            albumsCache: cache
        ))
        defer { window.isHidden = true }

        #expect(await waitUntil { client.requestedThumbnails.contains(oldCover) })

        client.refreshReleased = true

        #expect(
            await waitUntil { client.requestedThumbnails.contains(newCover) },
            "the album kept showing its cached cover after the refresh changed it"
        )
    }

    @Test func fetchesTheAlbumsAgainWhenTheAppComesBackFromTheBackground() async {
        let coverA = AssetID(rawValue: uniqueID("cover-a"))
        let coverNew = AssetID(rawValue: uniqueID("cover-new"))
        let albumA = AlbumSummary.named("a", cover: coverA)
        let client = RecordingImmichClient(albumSummaries: [albumA], albumAssets: [:])
        let appPhase = AppPhase()

        let window = show(
            AlbumsView(
                initialAlbumID: nil,
                onSelectAlbum: { _, _ in },
                immichClient: client,
                albumsCache: cache
            ),
            appPhase: appPhase
        )
        defer { window.isHidden = true }
        #expect(await waitUntil { client.requestedThumbnails.contains(coverA) })

        // An album is added on the server while the app sits in the background.
        client.albumSummariesNow = [.named("new", cover: coverNew), albumA]
        await appPhase.leaveAndComeBack()

        #expect(
            await waitUntil { client.requestedThumbnails.contains(coverNew) },
            "the grid kept the list it had before the app went to the background"
        )
    }
}
