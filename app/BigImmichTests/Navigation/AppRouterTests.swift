@testable import BigImmich
import Foundation
import ImmichAPI
import Testing

@MainActor
struct AppRouterTests {
    private let router = AppRouter()
    private let albumID = AlbumID(rawValue: "album")
    private let albumName = AlbumName(rawValue: "Trip")
    private let assetID = AssetID(rawValue: "asset")

    @Test func startsOnTheAlbumsGridWithNothingSelected() {
        #expect(router.selectedTab == .albums)
        #expect(router.albumID == nil)
        #expect(router.albumName == nil)
        #expect(router.assetID == nil)
        #expect(!router.isShowingSlideshow)
    }

    // MARK: - going forward

    @Test func selectingAnAlbumOpensItsDetailsFocusedOnSlideshow() {
        router.assetID = assetID
        router.albumDetailsInitialFocus = .viewAssets

        router.selectAlbum(albumID, albumName)

        #expect(router.selectedTab == .albumDetails)
        #expect(router.albumID == albumID)
        #expect(router.albumName == albumName)
        #expect(router.assetID == nil)
        #expect(router.albumDetailsInitialFocus == .slideshow)
    }

    @Test func viewingAssetsOpensTheGridFromItsStart() {
        router.selectAlbum(albumID, albumName)
        router.assetID = assetID

        router.viewAssets()

        #expect(router.selectedTab == .albumAssets)
        #expect(router.assetID == nil)
        #expect(router.albumID == albumID)
    }

    @Test func startingTheSlideshowRemembersWhereItStarts() {
        router.selectAlbum(albumID, albumName)

        router.startSlideshow(assetID: assetID)

        #expect(router.isShowingSlideshow)
        #expect(router.assetID == assetID)
    }

    @Test func startingTheSlideshowFromTheDetailsStartsAtTheBeginning() {
        router.selectAlbum(albumID, albumName)

        router.startSlideshow(assetID: nil)

        #expect(router.isShowingSlideshow)
        #expect(router.assetID == nil)
    }

    // MARK: - going back

    @Test func leavingTheSlideshowLandsOnTheGridAtTheLastShownAsset() {
        router.selectAlbum(albumID, albumName)
        router.startSlideshow(assetID: nil)
        // The slideshow may have moved on to another album by the time it is left.
        let otherAlbum = AlbumID(rawValue: "other")
        let otherName = AlbumName(rawValue: "Other")

        router.exitSlideshow(albumID: otherAlbum, albumName: otherName, assetID: assetID)

        #expect(!router.isShowingSlideshow)
        #expect(router.selectedTab == .albumAssets)
        #expect(router.albumID == otherAlbum)
        #expect(router.albumName == otherName)
        #expect(router.assetID == assetID)
    }

    @Test func leavingTheAssetGridReturnsToTheDetailsFocusedOnViewAssets() {
        router.selectAlbum(albumID, albumName)
        router.viewAssets()

        router.exitAlbumAssets()

        #expect(router.selectedTab == .albumDetails)
        #expect(router.albumDetailsInitialFocus == .viewAssets)
        #expect(router.albumID == albumID)
    }

    @Test func leavingTheDetailsReturnsToTheAlbumsKeepingTheAlbumForFocus() {
        router.selectAlbum(albumID, albumName)

        router.exitAlbumDetails()

        #expect(router.selectedTab == .albums)
        #expect(router.albumID == albumID)
    }

    @Test func leavingSettingsReturnsToTheAlbumsWithNothingSelected() {
        router.selectAlbum(albumID, albumName)
        router.selectedTab = .settings

        router.exitSettings()

        #expect(router.selectedTab == .albums)
        #expect(router.albumID == nil)
        #expect(router.albumName == nil)
        #expect(router.assetID == nil)
    }

    // MARK: - the back button on the top menu

    @Test func backButtonStepsFromAssetsToDetailsToAlbums() {
        router.selectAlbum(albumID, albumName)
        router.viewAssets()

        router.handleExitCommand()
        #expect(router.selectedTab == .albumDetails)

        router.handleExitCommand()
        #expect(router.selectedTab == .albums)
        #expect(router.albumID == albumID)
    }

    @Test func backButtonOnTheAlbumsClearsTheSelection() {
        router.selectAlbum(albumID, albumName)
        router.exitAlbumDetails()

        router.handleExitCommand()

        #expect(router.selectedTab == .albums)
        #expect(router.albumID == nil)
        #expect(router.albumName == nil)
    }

    // MARK: - the top menu

    @Test func switchingToSettingsClearsTheSelection() {
        router.selectAlbum(albumID, albumName)
        router.selectedTab = .settings

        router.handleTabChange()

        #expect(router.albumID == nil)
        #expect(router.albumName == nil)
    }

    @Test func switchingToAnotherTabKeepsTheSelection() {
        router.selectAlbum(albumID, albumName)
        router.selectedTab = .albums

        router.handleTabChange()

        #expect(router.albumID == albumID)
    }

    // MARK: - Top Shelf links

    @Test func aTopShelfLinkOpensThatAlbumsDetails() throws {
        router.selectedTab = .settings
        router.assetID = assetID
        let url = try #require(URL(string: "bigimmich://album/details?albumID=abc&albumName=Summer%20Trip"))

        router.openTopShelfLink(url)

        #expect(router.selectedTab == .albumDetails)
        #expect(router.albumID == AlbumID(rawValue: "abc"))
        #expect(router.albumName == AlbumName(rawValue: "Summer Trip"))
        #expect(router.assetID == nil)
        #expect(router.albumDetailsInitialFocus == .slideshow)
    }

    @Test func aTopShelfPlayLinkStartsThatAlbumsSlideshow() throws {
        let url = try #require(URL(string: "bigimmich://album/slideshow?albumID=abc&albumName=Trip"))

        router.openTopShelfLink(url)

        #expect(router.isShowingSlideshow)
        #expect(router.albumID == AlbumID(rawValue: "abc"))
        #expect(router.albumName == AlbumName(rawValue: "Trip"))
        #expect(router.assetID == nil)
        // The details are underneath for when the slideshow is left another way.
        #expect(router.selectedTab == .albumDetails)
    }

    @Test func aTopShelfDetailsLinkLeavesARunningSlideshow() throws {
        router.selectAlbum(albumID, albumName)
        router.startSlideshow(assetID: assetID)
        let url = try #require(URL(string: "bigimmich://album/details?albumID=abc&albumName=Trip"))

        router.openTopShelfLink(url)

        #expect(!router.isShowingSlideshow)
        #expect(router.selectedTab == .albumDetails)
        #expect(router.albumID == AlbumID(rawValue: "abc"))
    }

    @Test func anUnknownLinkChangesNothing() throws {
        router.selectAlbum(albumID, albumName)
        let url = try #require(URL(string: "bigimmich://asset/details?albumID=abc&albumName=x"))

        router.openTopShelfLink(url)

        #expect(router.selectedTab == .albumDetails)
        #expect(router.albumID == albumID)
    }
}
