@testable import BigImmich
import Foundation
import ImmichAPI
import SwiftUI
import Testing

/// Starting, loading and stopping the slideshow, the metadata shown for the current asset, and
/// the messages it puts on screen.
@MainActor
struct SlideshowViewModelTests {
    // MARK: - Start and stop

    @Test func startKeepsScreenAwakeAndStopRestoresIt() async {
        let slideshow = SlideshowHarness(assets: AlbumAsset.photos(1))

        await slideshow.viewModel.start()
        #expect(slideshow.idleTimerDisabledValues == [true])

        slideshow.viewModel.stop()
        #expect(slideshow.idleTimerDisabledValues == [true, false])
    }

    @Test func startShowsTheFirstAssetOfTheAlbum() async {
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(assets: photos)
        let viewModel = slideshow.viewModel

        await viewModel.start()

        #expect(slideshow.currentAssetID == photos[0].id)
        #expect(slideshow.currentAlbumID == slideshow.albums[0].id)
        #expect(viewModel.userAssetIndex == 1)
        #expect(viewModel.userAssetsCount == 3)
        #expect(viewModel.currentImage != nil)
        #expect(viewModel.currentPlayer == nil)
        #expect(viewModel.slideshowIsRunning)
        #expect(viewModel.errors.isEmpty)
        #expect(viewModel.informations.isEmpty)
    }

    @Test func startOpensOnTheRequestedAsset() async {
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(assets: photos, startAt: photos[1].id)

        await slideshow.viewModel.start()

        #expect(slideshow.currentAssetID == photos[1].id)
        #expect(slideshow.viewModel.userAssetIndex == 2)
        #expect(slideshow.viewModel.userAssetsCount == 3)
    }

    @Test func startFallsBackToTheFirstAssetWhenTheRequestedOneIsNotInTheAlbum() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(assets: photos, startAt: AssetID(rawValue: uniqueID("removed")))

        await slideshow.viewModel.start()

        #expect(slideshow.currentAssetID == photos[0].id)
    }

    @Test func anAlbumWithoutAssetsSaysItIsEmpty() async {
        let slideshow = SlideshowHarness(assets: [])
        let viewModel = slideshow.viewModel

        await viewModel.start()

        #expect(viewModel.slideshowAsset == nil)
        #expect(viewModel.currentImage == nil)
        #expect(!viewModel.isLoading)
        #expect(viewModel.errors.isEmpty)
        #expect(viewModel.informations == ["this album is empty"])
    }

    @Test func settingsAreMirroredForTheOptionsOverlayOnStart() async {
        var settings = FakeSettings.slideshow(interval: 7)
        settings.slideshowVideoEngine = .hls
        settings.slideshowVideoQuality = .hd720
        settings.slideshowShowVideoStats = true
        let viewModel = SlideshowHarness(assets: AlbumAsset.photos(1), settings: settings).viewModel

        await viewModel.start()

        #expect(viewModel.displayInterval == 7)
        #expect(viewModel.displayVideoEngine == .hls)
        #expect(viewModel.activeVideoEngine == .hls)
        #expect(viewModel.displayVideoQuality == .hd720)
        #expect(viewModel.showVideoStats)
    }

    // MARK: - Loading

    @Test func loadingLastsUntilTheFirstAssetIsOnScreen() async {
        let slideshow = SlideshowHarness(assets: AlbumAsset.photos(1))
        let viewModel = slideshow.viewModel
        slideshow.client.albumsReleased = false
        #expect(!viewModel.isLoading)

        let start = Task { await viewModel.start() }
        #expect(await waitUntil { viewModel.isLoading })
        #expect(viewModel.slideshowAsset == nil)

        slideshow.client.albumsReleased = true
        await start.value

        #expect(!viewModel.isLoading)
        #expect(viewModel.currentImage != nil)
    }

    @Test func failingToLoadTheAlbumsShowsTheErrorAndEndsLoading() async {
        let slideshow = SlideshowHarness(assets: AlbumAsset.photos(1))
        let viewModel = slideshow.viewModel
        slideshow.client.albumsError = TestError()

        await viewModel.start()

        #expect(viewModel.errors == ["test error"])
        #expect(!viewModel.isLoading)
        #expect(viewModel.slideshowAsset == nil)
    }

    @Test func stoppingWhileLoadingEndsLoadingAndShowsNothingAfterwards() async {
        let slideshow = SlideshowHarness(assets: AlbumAsset.photos(2))
        let viewModel = slideshow.viewModel
        slideshow.client.albumsReleased = false
        let start = Task { await viewModel.start() }
        #expect(await waitUntil { viewModel.isLoading })

        viewModel.stop()
        #expect(!viewModel.isLoading)

        slideshow.client.albumsReleased = true
        await start.value

        #expect(viewModel.slideshowAsset == nil)
        #expect(viewModel.currentImage == nil)
        #expect(slideshow.client.thumbnailRequests.isEmpty)
    }

    @Test func nothingMovesAfterTheSlideshowIsStopped() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(assets: photos)
        await slideshow.viewModel.start()

        slideshow.viewModel.stop()
        await slideshow.viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == photos[0].id)
    }

    // MARK: - Metadata of the current asset

    @Test func captureDateAndPlaceComeFromTheAsset() async {
        let photo = AlbumAsset.photo(
            exifInfo: ExifInfo(
                dateTimeOriginal: "2024-05-17T10:30:00.000Z",
                city: "Kraków",
                state: "",
                country: "Poland"
            )
        )
        let slideshow = SlideshowHarness(assets: [photo])

        await slideshow.viewModel.start()

        #expect(slideshow.viewModel.userLocation == "Kraków, Poland")
        #expect(!slideshow.viewModel.userDateTime.isEmpty)
        #expect(slideshow.viewModel.userDateTime == formattedCaptureDate(photo))
        // The album already carried the metadata, so there is nothing more to fetch.
        #expect(slideshow.client.detailRequests.isEmpty)
        #expect(slideshow.viewModel.detailedAsset == nil)
    }

    @Test func metadataMissingFromTheAlbumIsFetchedForTheAssetOnScreen() async {
        let photo = AlbumAsset.photo()
        let slideshow = SlideshowHarness(assets: [photo])
        let viewModel = slideshow.viewModel
        slideshow.client.detailedAssets[photo.id] = AlbumAsset(
            id: photo.id,
            type: "IMAGE",
            durationMilliseconds: nil,
            exifInfo: ExifInfo(
                dateTimeOriginal: "2024-05-17T10:30:00.000Z",
                city: "Paris",
                state: nil,
                country: "France"
            )
        )

        await viewModel.start()

        #expect(await waitUntil { viewModel.detailedAsset != nil })
        #expect(viewModel.userLocation == "Paris, France")
        #expect(!viewModel.userDateTime.isEmpty)
        #expect(slideshow.client.detailRequests == [photo.id])
    }

    @Test func fullMetadataIsFetchedWhileTheStatsOverlayIsOn() async {
        var settings = FakeSettings.slideshow()
        settings.slideshowShowVideoStats = true
        let photos = AlbumAsset.photos(1)
        let slideshow = SlideshowHarness(assets: photos, settings: settings)

        await slideshow.viewModel.start()

        #expect(await waitUntil { slideshow.viewModel.detailedAsset != nil })
        #expect(slideshow.client.detailRequests == [photos[0].id])
    }

    @Test func fullMetadataIsFetchedOnlyOnceWhenAskedForAgain() async {
        let slideshow = SlideshowHarness(assets: AlbumAsset.photos(1))
        let viewModel = slideshow.viewModel
        await viewModel.start()

        viewModel.loadDetailedAssetIfNeeded()
        #expect(await waitUntil { viewModel.detailedAsset != nil })
        viewModel.loadDetailedAssetIfNeeded()

        #expect(slideshow.client.detailRequests.count == 1)
    }

    @Test func metadataOfThePreviousAssetIsDroppedWhenMovingOn() async {
        let photos = [AlbumAsset.photo(), AlbumAsset.photo(exifInfo: .empty)]
        let slideshow = SlideshowHarness(assets: photos)
        let viewModel = slideshow.viewModel
        await viewModel.start()
        #expect(await waitUntil { viewModel.detailedAsset != nil })

        await viewModel.handleMoveCommand(.left)

        #expect(viewModel.detailedAsset == nil)
    }

    // MARK: - Messages

    @Test func errorsAreListedInTheOrderTheyHappened() {
        let viewModel = SlideshowHarness(assets: []).viewModel

        viewModel.showError("first")
        viewModel.showError("second")

        #expect(viewModel.errors == ["first", "second"])
        #expect(viewModel.informations.isEmpty)
    }

    @Test func noticesAreListedInTheOrderTheyWereShown() {
        let viewModel = SlideshowHarness(assets: []).viewModel

        viewModel.showInformation("first")
        viewModel.showInformation("second")

        #expect(viewModel.informations == ["first", "second"])
        #expect(viewModel.errors.isEmpty)
    }

    @Test func aNoticeRepeatedTooOftenCollapsesIntoAnEasterEgg() {
        let viewModel = SlideshowHarness(assets: []).viewModel

        for _ in 1 ... 5 {
            viewModel.showInformation("the end!")
        }
        #expect(viewModel.informations == Array(repeating: "the end!", count: 5))

        viewModel.showInformation("the end!")
        #expect(viewModel.informations == ["=^..^=", "the end!"])
    }

    @Test func noticesAreClearedWhenAnotherAssetIsShownButErrorsStay() async {
        let slideshow = SlideshowHarness(assets: AlbumAsset.photos(2))
        let viewModel = slideshow.viewModel
        await viewModel.start()
        viewModel.showInformation("a notice")
        viewModel.showError("an error")

        await viewModel.handleMoveCommand(.left)

        #expect(viewModel.informations.isEmpty)
        #expect(viewModel.errors == ["an error"])
    }
}
