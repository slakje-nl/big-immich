import AVFoundation
@testable import BigImmich
import Foundation
import ImmichAPI
import SwiftUI
import Testing

/// Videos in the slideshow. They play from local, silent audio clips, which the player treats
/// like any video, so nothing here touches a network.
@MainActor
struct SlideshowViewModelVideoTests {
    private let video = AlbumAsset.video()
    private let photo = AlbumAsset.photo(exifInfo: .empty)

    private func isClose(_ value: Double, to expected: Double) -> Bool {
        abs(value - expected) < 0.02
    }

    // MARK: - Playing

    @Test func aVideoIsPlayedInsteadOfShowingAnImage() async throws {
        let slideshow = try SlideshowHarness.playingClips([video])
        let viewModel = slideshow.viewModel

        await viewModel.start()
        defer { viewModel.stop() }

        #expect(viewModel.currentPlayer != nil)
        #expect(viewModel.currentImage == nil)
        #expect(!viewModel.isLoading)
        #expect(viewModel.activeVideoEngine == .classic)
        #expect(slideshow.playingURL == slideshow.client.videoURLs[video.id])
        #expect(await waitUntil { viewModel.videoState == .playing })
        #expect(abs(viewModel.videoDurationSeconds - 30) < 0.2)
        #expect(slideshow.client.thumbnailRequests.isEmpty)
    }

    @Test func theSlideshowMovesOnWhenAVideoEnds() async throws {
        let slideshow = try SlideshowHarness.playingClips([video, photo], clipSeconds: 0.3)
        let viewModel = slideshow.viewModel

        await viewModel.start()
        defer { viewModel.stop() }

        #expect(await waitUntil { slideshow.currentAssetID == photo.id && viewModel.currentImage != nil })
        #expect(viewModel.currentPlayer == nil)
        #expect(viewModel.errors.isEmpty)
    }

    @Test func leavingAVideoForAPhotoRemovesThePlayer() async throws {
        let slideshow = try SlideshowHarness.playingClips([video, photo])
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }

        // The progress bar is hidden while playing, so left changes the asset.
        await viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == photo.id)
        #expect(viewModel.currentPlayer == nil)
        #expect(viewModel.currentImage != nil)
        #expect(viewModel.videoDurationSeconds == 0)
    }

    @Test func stoppingTheSlideshowRemovesThePlayer() async throws {
        let viewModel = try SlideshowHarness.playingClips([video]).viewModel
        await viewModel.start()
        #expect(viewModel.currentPlayer != nil)

        viewModel.stop()

        #expect(viewModel.currentPlayer == nil)
        #expect(viewModel.videoDurationSeconds == 0)
    }

    // MARK: - Videos that cannot be played

    @Test func aVideoWhosePlaybackURLCannotBeResolvedIsSkippedWithAnError() async {
        let photos = AlbumAsset.photos(2)
        // No playback URL is registered for the video.
        let slideshow = SlideshowHarness(assets: [photos[0], video, photos[1]])
        let viewModel = slideshow.viewModel
        await viewModel.start()

        await viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == photos[1].id)
        #expect(viewModel.currentImage != nil)
        #expect(viewModel.currentPlayer == nil)
        #expect(viewModel.errors == ["loading video failed: failed to construct playback URL"])
    }

    @Test func aFirstVideoWhosePlaybackURLCannotBeResolvedIsSkippedToo() async {
        let slideshow = SlideshowHarness(assets: [video, photo])

        await slideshow.viewModel.start()

        #expect(slideshow.currentAssetID == photo.id)
        #expect(slideshow.viewModel.currentImage != nil)
        #expect(!slideshow.viewModel.isLoading)
        #expect(slideshow.viewModel.errors.count == 1)
    }

    @Test func aVideoThatFailsToPlayIsSkippedWithAnError() async {
        let slideshow = SlideshowHarness(assets: [video, photo])
        let viewModel = slideshow.viewModel
        slideshow.client.videoURLs[video.id] = TestMedia.unplayableURL()

        await viewModel.start()
        defer { viewModel.stop() }

        #expect(await waitUntil { slideshow.currentAssetID == photo.id && viewModel.currentImage != nil })
        #expect(viewModel.currentPlayer == nil)
        #expect(viewModel.errors.count == 1)
    }

    // MARK: - Pausing and the progress bar

    @Test func pausingPausesTheVideoAndShowsItsProgressBar() async throws {
        let viewModel = try SlideshowHarness.playingClips([video]).viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        #expect(await waitUntil { viewModel.videoState == .playing })
        #expect(!viewModel.showVideoScrubber)

        viewModel.togglePause()
        #expect(await waitUntil { viewModel.videoState == .paused })
        #expect(viewModel.showVideoScrubber)

        viewModel.togglePause()
        #expect(await waitUntil { viewModel.videoState == .playing })
        #expect(!viewModel.showVideoScrubber)
    }

    @Test func aVideoReachedWhilePausedDoesNotStartPlaying() async throws {
        let slideshow = try SlideshowHarness.playingClips([photo, video])
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        viewModel.togglePause()

        await viewModel.handleMoveCommand(.left)

        #expect(viewModel.currentPlayer != nil)
        #expect(viewModel.showVideoScrubber)
        #expect(await waitUntil { viewModel.videoDurationSeconds > 0 })
        #expect(viewModel.videoState == .paused)
        #expect(viewModel.videoCurrentSeconds == 0)
    }

    @Test func downPeeksAtTheProgressBarOfAPlayingVideo() async throws {
        let slideshow = try SlideshowHarness.playingClips([video, photo])
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }

        await viewModel.handleMoveCommand(.down)

        #expect(viewModel.scrubberPeek)
        #expect(viewModel.showVideoScrubber)
        #expect(viewModel.slideshowIsRunning)
        #expect(slideshow.currentAssetID == video.id)
    }

    @Test func pausingEndsThePeekBecauseTheBarThenStaysUp() async throws {
        let viewModel = try SlideshowHarness.playingClips([video]).viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        await viewModel.handleMoveCommand(.down)

        viewModel.togglePause()
        #expect(!viewModel.scrubberPeek)
        #expect(viewModel.showVideoScrubber)

        // Down is ignored while paused: the bar is already up.
        await viewModel.handleMoveCommand(.down)
        #expect(!viewModel.scrubberPeek)
    }

    // MARK: - Scrubbing

    @Test func leftAndRightScrubAPausedVideoInsteadOfChangingTheAsset() async throws {
        let slideshow = try SlideshowHarness.playingClips([video, photo])
        let viewModel = slideshow.viewModel
        // Paused before it loads, so the video sits exactly at its start.
        viewModel.togglePause()
        await viewModel.start()
        defer { viewModel.stop() }
        #expect(await waitUntil { viewModel.videoDurationSeconds > 0 && viewModel.videoState == .paused })
        // A thirty-second clip is scrubbed in five-second steps.
        #expect(viewModel.videoScrubStepSeconds == 5)
        #expect(viewModel.videoAtStart)

        await viewModel.handleMoveCommand(.right)
        #expect(isClose(viewModel.assetProgress, to: 5.0 / 30))
        #expect(abs(viewModel.videoDisplaySeconds - 5) < 0.5)
        #expect(!viewModel.videoAtStart)
        #expect(await waitUntil { abs(viewModel.videoCurrentSeconds - 5) < 0.2 })

        await viewModel.handleMoveCommand(.right)
        #expect(isClose(viewModel.assetProgress, to: 10.0 / 30))
        #expect(await waitUntil { abs(viewModel.videoCurrentSeconds - 10) < 0.2 })

        await viewModel.handleMoveCommand(.left)
        #expect(isClose(viewModel.assetProgress, to: 5.0 / 30))
        #expect(await waitUntil { abs(viewModel.videoCurrentSeconds - 5) < 0.2 })

        #expect(slideshow.currentAssetID == video.id)
        #expect(!viewModel.slideshowIsRunning)
    }

    @Test func aPressAtTheVeryStartOfAPausedVideoChangesTheAsset() async throws {
        let slideshow = try SlideshowHarness.playingClips([video, photo])
        let viewModel = slideshow.viewModel
        // Paused before it loads, so the video sits exactly at its start.
        viewModel.togglePause()
        await viewModel.start()
        defer { viewModel.stop() }
        #expect(await waitUntil { viewModel.videoDurationSeconds > 0 && viewModel.videoState == .paused })
        #expect(viewModel.videoAtStart)

        // Left scrubs backwards, there is nothing before the start, so it acts on the asset:
        // by default left goes to the next one.
        await viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == photo.id)
    }

    @Test func aPressRightAfterScrubbingBackToTheStartIsAbsorbed() async throws {
        let slideshow = try SlideshowHarness.playingClips([video, photo])
        let viewModel = slideshow.viewModel
        // Paused before it loads, so the video sits exactly at its start.
        viewModel.togglePause()
        await viewModel.start()
        defer { viewModel.stop() }
        #expect(await waitUntil { viewModel.videoDurationSeconds > 0 && viewModel.videoState == .paused })

        await viewModel.handleMoveCommand(.right)
        #expect(await waitUntil { abs(viewModel.videoCurrentSeconds - 5) < 0.2 })
        await viewModel.handleMoveCommand(.left)
        #expect(viewModel.videoAtStart)

        // Overshooting: still pressing left when the start is reached must not skip the video.
        await viewModel.handleMoveCommand(.left)
        await viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == video.id)
        #expect(viewModel.currentPlayer != nil)
    }

    @Test func aPeekLetsLeftAndRightScrubAPlayingVideo() async throws {
        let slideshow = try SlideshowHarness.playingClips([video, photo])
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        #expect(await waitUntil { viewModel.videoDurationSeconds > 0 })

        await viewModel.handleMoveCommand(.down)
        await viewModel.handleMoveCommand(.right)

        #expect(slideshow.currentAssetID == video.id)
        #expect(viewModel.assetProgress >= 5.0 / 30)
        #expect(viewModel.scrubberPeek)
        #expect(viewModel.slideshowIsRunning)
    }

    // MARK: - Warming up the next video

    @Test func theNextVideoIsWarmedUpAheadOfTimeAndReusedWhenReached() async throws {
        let slideshow = try SlideshowHarness.playingClips([photo, video])
        let viewModel = slideshow.viewModel

        await viewModel.start()
        defer { viewModel.stop() }
        #expect(slideshow.client.videoURLRequests == [video.id])

        await viewModel.handleMoveCommand(.left)
        #expect(viewModel.currentPlayer != nil)
        #expect(viewModel.activeVideoEngine == .classic)
        #expect(slideshow.client.videoURLRequests == [video.id])
        // A video is never preloaded as an image.
        #expect(slideshow.client.thumbnailRequestCount(for: video.id) == 0)
    }

    @Test func onlyTheVideoDirectlyAfterTheCurrentAssetIsWarmedUp() async throws {
        let slideshow = try SlideshowHarness.playingClips([photo, AlbumAsset.photo(exifInfo: .empty), video])

        await slideshow.viewModel.start()

        #expect(slideshow.client.videoURLRequests.isEmpty)
    }

    @Test func videosAreNotWarmedUpWhenPreloadingIsSwitchedOff() async throws {
        var settings = FakeSettings.slideshow()
        settings.slideshowPreloadVideos = false
        let slideshow = try SlideshowHarness.playingClips([photo, video], settings: settings)
        let viewModel = slideshow.viewModel

        await viewModel.start()
        defer { viewModel.stop() }
        #expect(slideshow.client.videoURLRequests.isEmpty)

        await viewModel.handleMoveCommand(.left)
        #expect(viewModel.currentPlayer != nil)
        #expect(slideshow.client.videoURLRequests == [video.id])
    }

    // MARK: - Options over a video

    @Test func theOptionsOverAClassicVideoOnlyOfferTheStatsAndPauseIt() async throws {
        let viewModel = try SlideshowHarness.playingClips([video]).viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        #expect(await waitUntil { viewModel.videoState == .playing })

        await viewModel.handleMoveCommand(.up)
        #expect(viewModel.showOptionsMenu)
        #expect(viewModel.optionsMenuItems == [.toggleStats])
        #expect(await waitUntil { viewModel.videoState == .paused })
        // The progress bar stays hidden under the overlay.
        #expect(!viewModel.showVideoScrubber)

        viewModel.closeOptionsMenu()
        #expect(await waitUntil { viewModel.videoState == .playing })
    }
}
