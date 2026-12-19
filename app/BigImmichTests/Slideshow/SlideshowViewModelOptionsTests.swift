@testable import BigImmich
import Foundation
import ImmichAPI
import SwiftUI
import Testing

/// The options overlay opened with the up button over a photo. The rows a video adds are
/// covered with the other video behaviour.
@MainActor
struct SlideshowViewModelOptionsTests {
    private func openOptions(
        over photos: [AlbumAsset] = AlbumAsset.photos(2),
        settings: FakeSettings = .slideshow()
    ) async -> SlideshowHarness {
        let slideshow = SlideshowHarness(assets: photos, settings: settings)
        await slideshow.viewModel.start()
        await slideshow.viewModel.handleMoveCommand(.up)
        return slideshow
    }

    @Test func upOpensTheOptionsOverAPhotoAndPausesTheSlideshow() async {
        let viewModel = await openOptions().viewModel

        #expect(viewModel.showOptionsMenu)
        #expect(!viewModel.slideshowIsRunning)
        #expect(viewModel.optionsMenuItems == [.interval, .toggleStats])
        #expect(viewModel.optionsMenuIndex == 0)
    }

    @Test func theOptionsCannotBeOpenedBeforeAnythingIsOnScreen() async {
        let viewModel = SlideshowHarness(assets: AlbumAsset.photos(1)).viewModel

        await viewModel.handleMoveCommand(.up)
        viewModel.openOptionsMenu()

        #expect(!viewModel.showOptionsMenu)
        #expect(viewModel.slideshowIsRunning)
        #expect(viewModel.optionsMenuItems.isEmpty)
    }

    @Test func thePausedSlideshowDoesNotAdvanceWhileTheOptionsAreOpen() async throws {
        let viewModel = await openOptions().viewModel

        let frozen = viewModel.assetProgress
        // Several ticks of the progress timer, had it still been running.
        try await Task.sleep(for: .milliseconds(200))

        #expect(viewModel.assetProgress == frozen)
    }

    @Test func leftAndRightChangeTheIntervalInsteadOfTheAsset() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = await openOptions(over: photos, settings: .slideshow(interval: 5))
        let viewModel = slideshow.viewModel

        await viewModel.handleMoveCommand(.right)
        #expect(viewModel.displayInterval == 6)
        #expect(viewModel.settings.slideshowInterval == 6)

        await viewModel.handleMoveCommand(.left)
        await viewModel.handleMoveCommand(.left)
        #expect(viewModel.displayInterval == 4)
        #expect(viewModel.settings.slideshowInterval == 4)

        #expect(slideshow.currentAssetID == photos[0].id)
        #expect(viewModel.showOptionsMenu)
    }

    @Test func theIntervalStopsAtOneSecond() async {
        let viewModel = await openOptions(settings: .slideshow(interval: 1)).viewModel

        await viewModel.handleMoveCommand(.left)

        #expect(viewModel.displayInterval == 1)
        #expect(viewModel.settings.slideshowInterval == 1)
    }

    @Test func theIntervalStopsAtSixtySeconds() async {
        let viewModel = await openOptions(settings: .slideshow(interval: 60)).viewModel

        await viewModel.handleMoveCommand(.right)

        #expect(viewModel.displayInterval == 60)
        #expect(viewModel.settings.slideshowInterval == 60)
    }

    @Test func upAndDownMoveTheHighlightAndStopAtTheFirstAndLastRow() async {
        let viewModel = await openOptions().viewModel

        await viewModel.handleMoveCommand(.down)
        #expect(viewModel.optionsMenuIndex == 1)
        await viewModel.handleMoveCommand(.down)
        #expect(viewModel.optionsMenuIndex == 1)

        await viewModel.handleMoveCommand(.up)
        #expect(viewModel.optionsMenuIndex == 0)
        await viewModel.handleMoveCommand(.up)
        #expect(viewModel.optionsMenuIndex == 0)
        #expect(viewModel.showOptionsMenu)
    }

    @Test func theStatsRowFlipsWithLeftRightAndSelectAndIsRemembered() async {
        let viewModel = await openOptions().viewModel
        await viewModel.handleMoveCommand(.down)

        await viewModel.handleMoveCommand(.right)
        #expect(viewModel.showVideoStats)
        #expect(viewModel.settings.slideshowShowVideoStats)

        await viewModel.handleMoveCommand(.left)
        #expect(!viewModel.showVideoStats)
        #expect(!viewModel.settings.slideshowShowVideoStats)

        viewModel.handleSelect()
        #expect(viewModel.showVideoStats)
        #expect(viewModel.settings.slideshowShowVideoStats)
        // The interval row was not touched.
        #expect(viewModel.displayInterval == 60)
    }

    @Test func turningTheStatsOnFetchesTheFullMetadataOfTheCurrentAsset() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = await openOptions(over: photos)
        let viewModel = slideshow.viewModel
        #expect(slideshow.client.detailRequests.isEmpty)
        await viewModel.handleMoveCommand(.down)

        viewModel.handleSelect()

        #expect(await waitUntil { viewModel.detailedAsset != nil })
        #expect(slideshow.client.detailRequests == [photos[0].id])
    }

    @Test func selectDoesNothingOnTheIntervalRow() async {
        let viewModel = await openOptions(settings: .slideshow(interval: 5)).viewModel

        viewModel.handleSelect()

        #expect(viewModel.displayInterval == 5)
        #expect(!viewModel.showVideoStats)
        #expect(viewModel.showOptionsMenu)
    }

    @Test func selectDoesNothingWhileTheOptionsAreClosed() async {
        let viewModel = SlideshowHarness(assets: AlbumAsset.photos(1)).viewModel
        await viewModel.start()

        viewModel.handleSelect()

        #expect(!viewModel.showVideoStats)
        #expect(!viewModel.showOptionsMenu)
        #expect(viewModel.slideshowIsRunning)
    }

    @Test func closingTheOptionsResumesTheSlideshowFromAFreshInterval() async {
        let viewModel = await openOptions().viewModel

        viewModel.closeOptionsMenu()

        #expect(!viewModel.showOptionsMenu)
        #expect(viewModel.slideshowIsRunning)
        #expect(viewModel.assetProgress == 0)
        #expect(await waitUntil { viewModel.assetProgress > 0 })
    }

    @Test func closingTheOptionsResumesASlideshowThatWasAlreadyPaused() async {
        let viewModel = SlideshowHarness(assets: AlbumAsset.photos(1)).viewModel
        await viewModel.start()
        viewModel.togglePause()

        await viewModel.handleMoveCommand(.up)
        #expect(viewModel.showOptionsMenu)
        viewModel.closeOptionsMenu()

        #expect(viewModel.slideshowIsRunning)
    }

    @Test func theRemoteChangesAssetsAgainOnceTheOptionsAreClosed() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = await openOptions(over: photos)
        slideshow.viewModel.closeOptionsMenu()

        await slideshow.viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == photos[1].id)
    }
}
