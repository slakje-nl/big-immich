//
//  BrowsingUITests.swift
//  BigImmichUITests
//
//  Browsing with the remote, against the local mock Immich server (test/mock-immich):
//  albums grid -> album details -> asset grid and back, with the focus engine doing the
//  moving. Every browsing view paints what it cached and then refreshes from the server,
//  so each flow is also run across two launches with the server changed in between: the
//  cached view must come up first and then turn into what the server has now, with
//  every cell showing its own image.
//
//  Needs the mock server (`just e2e`). The tests share its state, so they must not run
//  in parallel.
//

import XCTest

final class BrowsingUITests: XCTestCase {
    private let remote = XCUIRemote.shared
    private let vacation = MockImmich.vacation
    private let family = MockImmich.family

    override func setUpWithError() throws {
        continueAfterFailure = false
        try MockImmich.reset()
    }

    override func tearDownWithError() throws {
        // Never leave the mock held or changed for whoever uses it next.
        try? MockImmich.reset()
    }

    // MARK: - Albums grid

    @MainActor
    func testAlbumsGridShowsEveryAlbumWithItsOwnCover() {
        let app = AppLauncher.launchConfigured(caches: .empty)

        // Newest first.
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)
    }

    @MainActor
    func testRemoteMovesFocusAcrossTheGrid() throws {
        // Five more albums fill the first row of five and push the default two to the second.
        let added = try (1 ... 5).map { try MockImmich.addAlbum(named: "Trip \($0)") }
        let firstRow = Array(added.reversed())
        let app = AppLauncher.launchConfigured(caches: .empty)

        expectAlbums(firstRow + [vacation, family], in: app)
        expectFocus(onAlbum: firstRow[0], in: app)

        remote.press(.right)
        expectFocus(onAlbum: firstRow[1], in: app)
        remote.press(.right)
        expectFocus(onAlbum: firstRow[2], in: app)
        remote.press(.left)
        expectFocus(onAlbum: firstRow[1], in: app)
        remote.press(.down)
        expectFocus(onAlbum: family, in: app)
        remote.press(.left)
        expectFocus(onAlbum: vacation, in: app)
        remote.press(.up)
        expectFocus(onAlbum: firstRow[0], in: app)
    }

    // MARK: - Album details

    @MainActor
    func testSelectOpensAlbumDetailsAndMenuReturnsToThatAlbum() {
        let app = AppLauncher.launchConfigured(caches: .empty)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)

        remote.press(.right)
        expectFocus(onAlbum: family, in: app)
        remote.press(.select)

        expectDetails(of: "Family", items: "2 images", in: app)
        XCTAssertTrue(
            app.buttons["startSlideshowButton"].waitForFocus(),
            "details should open with the slideshow button focused"
        )

        remote.press(.menu)

        // Back on the grid, on the album we came from rather than on the first one.
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: family, in: app)
    }

    // MARK: - Asset grid

    @MainActor
    func testViewAssetsThenMenuStepsBackThroughDetailsToTheGrid() {
        let app = AppLauncher.launchConfigured(caches: .empty)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)

        remote.press(.select)
        expectDetails(of: "Vacation", items: "3 images", in: app)
        XCTAssertTrue(
            app.buttons["startSlideshowButton"].waitForFocus(),
            "details should open with the slideshow button focused"
        )
        openAssetGrid(in: app)

        expectAssets(vacation.assets, in: app)
        expectFocus(onAsset: vacation.assets[0], in: app)
        remote.press(.right)
        expectFocus(onAsset: vacation.assets[1], in: app)

        remote.press(.menu)
        expectDetails(of: "Vacation", items: "3 images", in: app)
        XCTAssertTrue(
            app.buttons["viewAssetsButton"].waitForFocus(),
            "coming back from the asset grid should focus the button that led there"
        )

        remote.press(.menu)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)
    }

    // MARK: - Albums grid: cached, then refreshed

    @MainActor
    func testAlbumAddedOnServerAppearsFirstInCachedGrid() throws {
        let app = launchOnceToCacheTheAlbumsGrid()
        let added = try MockImmich.addAlbum(named: "Newcomer")

        relaunchShowingCachedAlbums(in: app)
        try MockImmich.release()

        // The new album takes the first cell and pushes the others along; each cell must
        // show its own album's cover, not the cover of the album that was there before.
        expectAlbums([added, vacation, family], in: app)

        moveFocus(.left, untilOnAlbum: added, in: app)
        remote.press(.select)
        expectDetails(of: "Newcomer", items: "2 images", in: app)
    }

    @MainActor
    func testAlbumRemovedOnServerDisappearsFromCachedGrid() throws {
        // A third album in front, so the one removed sits in the middle of the grid.
        let newest = try MockImmich.addAlbum(named: "Newest")
        let app = launchOnceToCacheTheAlbumsGrid(of: [newest, vacation, family])
        try MockImmich.removeAlbum(vacation)

        relaunchShowingCachedAlbums([newest, vacation, family], in: app)
        try MockImmich.release()

        // Family moves into the cell Vacation had and must not keep Vacation's cover.
        expectAlbums([newest, family], in: app)
        XCTAssertFalse(app.staticTexts["Vacation"].exists)

        moveFocus(.right, untilOnAlbum: family, in: app)
        remote.press(.select)
        expectDetails(of: "Family", items: "2 images", in: app)
    }

    @MainActor
    func testAlbumRenamedOnServerShowsItsNewNameInCachedGrid() throws {
        let app = launchOnceToCacheTheAlbumsGrid()
        try MockImmich.renameAlbum(family, to: "Relatives")

        relaunchShowingCachedAlbums(in: app)
        try MockImmich.release()

        let renamed = album(family, named: "Relatives")
        expectAlbums([vacation, renamed], in: app)
        XCTAssertFalse(app.staticTexts["Family"].exists)

        moveFocus(.right, untilOnAlbum: renamed, in: app)
        remote.press(.select)
        expectDetails(of: "Relatives", items: "2 images", in: app)
    }

    @MainActor
    func testAlbumCoverChangedOnServerShowsTheNewCoverInCachedGrid() throws {
        let app = launchOnceToCacheTheAlbumsGrid()
        try MockImmich.setCover(of: vacation, to: vacation.assets[2])

        relaunchShowingCachedAlbums(in: app)
        try MockImmich.release()

        expectAlbums([album(vacation, cover: vacation.assets[2]), family], in: app)
    }

    @MainActor
    func testCachedGridStaysWhenTheServerIsUnreachable() {
        let app = launchOnceToCacheTheAlbumsGrid()

        app.terminate()
        // Nothing listens on this port, so the refresh fails.
        AppLauncher.launchConfigured(caches: .kept, serverURL: "http://127.0.0.1:9")

        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)
    }

    // MARK: - Album details: cached, then refreshed

    @MainActor
    func testAlbumDetailsRefreshAfterShowingTheCachedAlbum() throws {
        // First launch: visit the details so they get cached.
        var app = AppLauncher.launchConfigured(caches: .empty)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)
        remote.press(.select)
        expectDetails(of: "Vacation", items: "3 images", in: app)

        // Meanwhile on the server: renamed, and one photo fewer.
        app.terminate()
        try MockImmich.renameAlbum(vacation, to: "Holiday")
        try MockImmich.setAssets(of: vacation, to: Array(vacation.assets.prefix(2)))

        app = AppLauncher.relaunchKeepingCaches(app)
        let renamed = album(vacation, named: "Holiday")
        expectAlbums([renamed, family], in: app)
        expectFocus(onAlbum: renamed, in: app)

        // With the server held back the details can only come from the cache.
        try MockImmich.hold()
        remote.press(.select)
        expectDetails(of: "Vacation", items: "3 images", in: app)

        try MockImmich.release()
        expectDetails(of: "Holiday", items: "2 images", in: app)
        XCTAssertFalse(app.staticTexts["Vacation"].exists)
        XCTAssertTrue(app.buttons["startSlideshowButton"].waitForFocus())
    }

    // MARK: - Back from the Home Screen

    @MainActor
    func testAlbumAddedWhileTheAppWasInTheBackgroundAppearsOnReturn() throws {
        let app = AppLauncher.launchConfigured(caches: .empty)
        expectAlbums([vacation, family], in: app)

        // To the Home Screen without quitting: tvOS suspends the app, it does not end it.
        remote.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackgroundSuspended, timeout: 20)
            || app.state == .runningBackground)
        let newest = try MockImmich.addAlbum(named: "Newest")

        app.activate()
        expectAlbums([newest, vacation, family], in: app)
    }

    // MARK: - Focus

    @MainActor
    func testFocusMovesToTheNextAlbumWhenARefreshRemovesTheFocusedOne() throws {
        let newest = try MockImmich.addAlbum(named: "Newest")
        let app = launchOnceToCacheTheAlbumsGrid(of: [newest, vacation, family])
        try MockImmich.removeAlbum(newest)

        relaunchShowingCachedAlbums([newest, vacation, family], in: app)
        expectFocus(onAlbum: newest, in: app)
        try MockImmich.release()

        // Vacation takes the cell Newest had, and with it the focus.
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)
    }

    @MainActor
    func testFocusMovesToTheOnlyAlbumLeftWhenARefreshRemovesTheFocusedOne() throws {
        let app = launchOnceToCacheTheAlbumsGrid()
        try MockImmich.removeAlbum(vacation)

        relaunchShowingCachedAlbums(in: app)
        expectFocus(onAlbum: vacation, in: app)
        try MockImmich.release()

        expectAlbums([family], in: app)
        expectFocus(onAlbum: family, in: app)
        remote.press(.select)
        expectDetails(of: "Family", items: "2 images", in: app)
    }

    @MainActor
    func testFocusMovesToTheNextAssetWhenARefreshRemovesTheFocusedOne() throws {
        // First launch: visit the asset grid so it gets cached.
        var app = AppLauncher.launchConfigured(caches: .empty)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)
        remote.press(.select)
        expectDetails(of: "Vacation", items: "3 images", in: app)
        openAssetGrid(in: app)
        expectAssets(vacation.assets, in: app)

        // Meanwhile on the server: the first photo is gone.
        app.terminate()
        let assetsNow = Array(vacation.assets.dropFirst())
        try MockImmich.setAssets(of: vacation, to: assetsNow)

        app = AppLauncher.relaunchKeepingCaches(app)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)
        try MockImmich.hold()
        remote.press(.select)
        expectDetails(of: "Vacation", items: "3 images", in: app)
        openAssetGrid(in: app)
        expectAssets(vacation.assets, in: app)
        expectFocus(onAsset: vacation.assets[0], in: app)

        try MockImmich.release()
        expectAssets(assetsNow, in: app)
        expectFocus(onAsset: assetsNow[0], in: app)
    }

    @MainActor
    func testTheOnlyAlbumCanBeReachedAgainFromTheMenu() throws {
        try MockImmich.removeAlbum(family)
        let app = AppLauncher.launchConfigured(caches: .empty)
        expectAlbums([vacation], in: app)
        expectFocus(onAlbum: vacation, in: app)

        remote.press(.up)
        XCTAssertTrue(waitUntil { focusedCell(in: app) == nil }, "Up should leave the grid for the menu")
        remote.press(.down)
        expectFocus(onAlbum: vacation, in: app)
    }

    @MainActor
    func testCachedAlbumDetailsFocusTheSlideshowButtonBeforeTheServerAnswers() throws {
        // First launch: visit the details so they get cached.
        var app = AppLauncher.launchConfigured(caches: .empty)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)
        remote.press(.select)
        expectDetails(of: "Vacation", items: "3 images", in: app)

        app.terminate()
        app = AppLauncher.relaunchKeepingCaches(app)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)

        try MockImmich.hold()
        remote.press(.select)
        expectDetails(of: "Vacation", items: "3 images", in: app)
        XCTAssertTrue(
            app.buttons["startSlideshowButton"].waitForFocus(timeout: 5),
            "the Slideshow button should be focused while the server has not answered yet"
        )
    }

    // MARK: - Asset grid: cached, then refreshed

    @MainActor
    func testAssetGridRefreshAfterShowingTheCachedAssets() throws {
        // First launch: visit the asset grid so it gets cached.
        var app = AppLauncher.launchConfigured(caches: .empty)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)
        remote.press(.select)
        expectDetails(of: "Vacation", items: "3 images", in: app)
        openAssetGrid(in: app)
        expectAssets(vacation.assets, in: app)

        // Meanwhile on the server: a new photo in front, the first and the last one gone.
        app.terminate()
        let newAsset = "20000000-0000-4000-8000-000000000099"
        let assetsNow = [newAsset, vacation.assets[1]]
        try MockImmich.setAssets(of: vacation, to: assetsNow)

        app = AppLauncher.relaunchKeepingCaches(app)
        expectAlbums([vacation, family], in: app)
        expectFocus(onAlbum: vacation, in: app)

        // With the server held back, the details and the grid can only come from the cache.
        try MockImmich.hold()
        remote.press(.select)
        expectDetails(of: "Vacation", items: "3 images", in: app)
        openAssetGrid(in: app)
        expectAssets(vacation.assets, in: app)

        // Every cell must end up with its own asset's image: the first cell had another
        // asset's image a moment ago.
        try MockImmich.release()
        expectAssets(assetsNow, in: app)
    }

    // MARK: - Steps

    /// Cold launch that waits for the whole albums grid, covers included, so the list and
    /// the images are in the caches; then quits the app.
    @MainActor
    private func launchOnceToCacheTheAlbumsGrid(
        of albums: [MockImmich.Album] = [MockImmich.vacation, MockImmich.family]
    ) -> XCUIApplication {
        let app = AppLauncher.launchConfigured(caches: .empty)
        expectAlbums(albums, in: app)
        app.terminate()
        return app
    }

    /// Launches again with the caches kept and the mock held back, and checks the grid of
    /// the previous launch is on screen: with no answer from the server it can only come
    /// from the cache. The caller releases the mock to let the refresh land.
    @MainActor
    private func relaunchShowingCachedAlbums(
        _ albums: [MockImmich.Album] = [MockImmich.vacation, MockImmich.family],
        in app: XCUIApplication
    ) {
        do {
            try MockImmich.hold()
        } catch {
            XCTFail("could not hold the mock server: \(error)")
        }
        AppLauncher.launchConfigured(caches: .kept)
        expectAlbums(albums, in: app)
    }

    /// From the album details, moves down to View assets and selects it.
    @MainActor
    private func openAssetGrid(in app: XCUIApplication) {
        let viewAssets = app.buttons["viewAssetsButton"]
        for _ in 0 ..< 3 where !viewAssets.hasFocus {
            remote.press(.down)
            _ = viewAssets.waitForFocus(timeout: 2)
        }
        XCTAssertTrue(viewAssets.hasFocus, "could not move focus to View assets")
        remote.press(.select)
        XCTAssertTrue(viewAssets.waitForDisappearance(), "the asset grid did not open")
    }

    /// Presses `direction` until the album's cell has focus (at most a row's worth).
    @MainActor
    private func moveFocus(
        _ direction: XCUIRemote.Button,
        untilOnAlbum album: MockImmich.Album,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // Let the grid settle on its initial focus first, or the presses go nowhere.
        _ = waitUntil(timeout: 5) { app.gridCells().contains(where: \.isFocused) }
        for _ in 0 ..< 5 where focusedCell(in: app)?.title != album.albumName {
            remote.press(direction)
            _ = waitUntil(timeout: 2) { focusedCell(in: app)?.title == album.albumName }
        }
        expectFocus(onAlbum: album, in: app, file: file, line: line)
    }

    // MARK: - Expectations

    /// The albums grid shows exactly these albums, in this order, each cell with its own
    /// album's name and its own album's cover.
    @MainActor
    private func expectAlbums(
        _ albums: [MockImmich.Album],
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let expected = albums.map { "\($0.albumName) [\($0.thumbnail)]" }
        var shown: [String] = []
        let matched = waitUntil(timeout: 20) {
            shown = app.gridCells().map { "\($0.title ?? "-") [\($0.shownAssetID)]" }
            return shown == expected
        }
        if !matched {
            attachScreenshot(of: app, named: "albums-grid-mismatch")
        }
        XCTAssertTrue(
            matched,
            "albums grid (name [asset shown]) is \(shown), expected \(expected)",
            file: file,
            line: line
        )
    }

    /// The asset grid shows exactly these assets, in this order, each cell with its own image.
    @MainActor
    private func expectAssets(
        _ assetIDs: [String],
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var shown: [String] = []
        let matched = waitUntil(timeout: 20) {
            shown = app.gridCells().map(\.shownAssetID)
            return shown == assetIDs && !app.buttons["viewAssetsButton"].exists
        }
        if !matched {
            attachScreenshot(of: app, named: "asset-grid-mismatch")
        }
        XCTAssertTrue(
            matched,
            "asset grid shows \(shown), expected \(assetIDs)",
            file: file,
            line: line
        )
    }

    @MainActor
    private func expectFocus(
        onAlbum album: MockImmich.Album,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let focused = waitUntil { focusedCell(in: app)?.title == album.albumName }
        XCTAssertTrue(
            focused,
            "expected focus on \(album.albumName), grid is \(app.gridCells())",
            file: file,
            line: line
        )
    }

    @MainActor
    private func expectFocus(
        onAsset assetID: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let focused = waitUntil { focusedCell(in: app)?.shownAssetID == assetID }
        XCTAssertTrue(
            focused,
            "expected focus on asset \(assetID), grid is \(app.gridCells())",
            file: file,
            line: line
        )
    }

    /// The album details screen is up, for the album with this name and item count.
    @MainActor
    private func expectDetails(
        of albumName: String,
        items: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            app.buttons["startSlideshowButton"].waitForExistence(timeout: 20),
            "the album details did not open",
            file: file,
            line: line
        )
        XCTAssertTrue(
            app.staticTexts[albumName].waitForExistence(timeout: 20),
            "album details should be titled \(albumName)",
            file: file,
            line: line
        )
        XCTAssertTrue(
            app.staticTexts["Items: \(items)"].waitForExistence(timeout: 20),
            "album details should say Items: \(items)",
            file: file,
            line: line
        )
    }

    @MainActor
    private func focusedCell(in app: XCUIApplication) -> GridCell? {
        app.gridCells().first(where: \.isFocused)
    }

    // MARK: - Fixtures

    /// `album` as the server has it after a rename and/or a change of cover.
    private func album(
        _ album: MockImmich.Album,
        named name: String? = nil,
        cover: String? = nil
    ) -> MockImmich.Album {
        MockImmich.Album(
            id: album.id,
            albumName: name ?? album.albumName,
            thumbnail: cover ?? album.thumbnail,
            assets: album.assets
        )
    }
}
