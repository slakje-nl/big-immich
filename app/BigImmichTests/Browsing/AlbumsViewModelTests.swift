@testable import BigImmich
import ImmichAPI
import Testing

@MainActor
struct AlbumsViewModelTests {
    private let cache = AlbumsListCache(store: freshStore())

    private func makeModel(
        cached: [AlbumSummary]?,
        server: [AlbumSummary]
    ) -> (AlbumsViewModel, RecordingImmichClient) {
        if let cached {
            cache.set(order: .fromNewest, albums: cached)
        }
        let client = RecordingImmichClient(albumSummaries: server, albumAssets: [:])
        return (AlbumsViewModel(immichClient: client, albumsCache: cache), client)
    }

    private func names(_ model: AlbumsViewModel) -> [String]? {
        model.state.loadedValue?.map(\.albumName.string)
    }

    // MARK: - nothing cached

    @Test func showsSpinnerUntilTheFirstLoadFinishes() async {
        let (model, client) = makeModel(cached: nil, server: [.named("a")])
        client.refreshReleased = false

        let load = Task { await model.load() }
        #expect(await waitUntil { model.state.isLoading })

        client.refreshReleased = true
        await load.value

        #expect(names(model) == ["a"])
        #expect(client.lastAlbumsOrder == .fromNewest)
    }

    @Test func failsWhenTheFirstLoadFails() async {
        let (model, client) = makeModel(cached: nil, server: [])
        client.refreshError = TestError()

        await model.load()

        #expect(model.state.failureMessage == "test error")
        #expect(!model.notYetSetUp)
    }

    @Test func asksForSetUpWhenTheAppIsNotConfigured() async {
        let (model, client) = makeModel(cached: nil, server: [])
        client.refreshError = ImmichAPIError.missingConfig

        await model.load()

        #expect(model.notYetSetUp)
        #expect(model.state.failureMessage == nil)
    }

    // MARK: - served from the cache, then refreshed

    @Test func showsTheCachedListBeforeTheRefreshLands() async {
        let (model, client) = makeModel(cached: [.named("a"), .named("b")], server: [.named("a")])
        client.refreshReleased = false

        let load = Task { await model.load() }
        #expect(await waitUntil { names(model) == ["a", "b"] })

        client.refreshReleased = true
        await load.value
    }

    @Test func showsANewAlbumAfterTheRefresh() async {
        let (model, _) = makeModel(
            cached: [.named("a"), .named("b")],
            server: [.named("new"), .named("a"), .named("b")]
        )

        await model.load()

        #expect(names(model) == ["new", "a", "b"])
    }

    @Test func dropsARemovedAlbumAfterTheRefresh() async {
        let (model, _) = makeModel(
            cached: [.named("a"), .named("b"), .named("c")],
            server: [.named("a"), .named("c")]
        )

        await model.load()

        #expect(names(model) == ["a", "c"])
    }

    @Test func showsARenamedAlbumAfterTheRefresh() async {
        let (model, _) = makeModel(
            cached: [.named("old name", id: "a")],
            server: [.named("new name", id: "a")]
        )

        await model.load()

        #expect(names(model) == ["new name"])
    }

    @Test func showsAChangedCoverAfterTheRefresh() async {
        let newCover = AssetID(rawValue: "new-cover")
        let (model, _) = makeModel(
            cached: [.named("a", cover: AssetID(rawValue: "old-cover"))],
            server: [.named("a", cover: newCover)]
        )

        await model.load()

        #expect(model.state.loadedValue?.map(\.albumThumbnailAssetId) == [newCover])
    }

    @Test func keepsTheCachedListWhenTheRefreshFails() async {
        let (model, client) = makeModel(cached: [.named("a")], server: [])
        client.refreshError = TestError()

        await model.load()

        #expect(names(model) == ["a"])
    }

    @Test func storesTheRefreshedListForTheNextLaunch() async {
        let (model, _) = makeModel(cached: [.named("a")], server: [.named("new"), .named("a")])

        await model.load()

        #expect(cache.cached(order: .fromNewest)?.map(\.albumName.string) == ["new", "a"])
    }

    // MARK: - change detection

    @Test func listsShowTheSameGridOnlyWhenIdNameAndCoverMatch() {
        let cover = AssetID(rawValue: "cover")
        let album = AlbumSummary.named("a", cover: cover)

        #expect(AlbumsViewModel.showsSame([album], [.named("a", cover: cover)]))
        #expect(!AlbumsViewModel.showsSame([album], [.named("renamed", id: "a", cover: cover)]))
        #expect(!AlbumsViewModel.showsSame([album], [.named("a", cover: AssetID(rawValue: "other"))]))
        #expect(!AlbumsViewModel.showsSame([album], [.named("a", id: "b", cover: cover)]))
        #expect(!AlbumsViewModel.showsSame([album], [album, .named("b")]))
        #expect(!AlbumsViewModel.showsSame([album, .named("b")], [.named("b"), album]))
    }
}
