@testable import BigImmich
import Foundation
import ImmichAPI
import SwiftUI
import Testing

/// Moving through the album: with the remote, on the interval timer, past the end of the album,
/// over assets that fail to load, and what gets preloaded along the way.
///
/// Unless a test says otherwise the slideshow runs newest to oldest, which is the order the
/// server lists an album in, so the assets are shown in the order the test declares them.
@MainActor
struct SlideshowViewModelNavigationTests {
    private static let firstAssetNotice = "can't go back, this is the first image / video"
    private static let endNotice = "the end!"

    // MARK: - Remote

    @Test func leftGoesToTheNextAssetAndRightToThePreviousOneByDefault() async {
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(assets: photos)
        let viewModel = slideshow.viewModel
        await viewModel.start()

        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAssetID == photos[1].id)
        #expect(viewModel.userAssetIndex == 2)
        #expect(viewModel.currentImage != nil)

        await viewModel.handleMoveCommand(.right)
        #expect(slideshow.currentAssetID == photos[0].id)
        #expect(viewModel.userAssetIndex == 1)
    }

    @Test func leftAndRightFollowTheActionsChosenInSettings() async {
        var settings = FakeSettings.slideshow()
        settings.slideshowLeftAction = .goToPrevious
        settings.slideshowRightAction = .goToNext
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(assets: photos, startAt: photos[1].id, settings: settings)
        await slideshow.viewModel.start()

        await slideshow.viewModel.handleMoveCommand(.right)
        #expect(slideshow.currentAssetID == photos[2].id)

        await slideshow.viewModel.handleMoveCommand(.left)
        await slideshow.viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAssetID == photos[0].id)
    }

    @Test func downDoesNothingOverAPhoto() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(assets: photos)
        await slideshow.viewModel.start()

        await slideshow.viewModel.handleMoveCommand(.down)

        #expect(slideshow.currentAssetID == photos[0].id)
        #expect(!slideshow.viewModel.scrubberPeek)
        #expect(!slideshow.viewModel.showVideoScrubber)
        #expect(slideshow.viewModel.slideshowIsRunning)
    }

    // MARK: - The end of the album

    @Test func goingPastTheLastAssetSaysItIsTheEndAndStaysThere() async {
        // Oldest to newest reverses the server's order: the album is listed newest first.
        let photos = AlbumAsset.photos(2)
        let (newest, oldest) = (photos[0], photos[1])
        let slideshow = SlideshowHarness(assets: photos, settings: .slideshow(direction: .oldestToNewest))
        let viewModel = slideshow.viewModel
        await viewModel.start()
        #expect(slideshow.currentAssetID == oldest.id)

        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAssetID == newest.id)
        #expect(viewModel.informations.isEmpty)

        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAssetID == newest.id)
        #expect(viewModel.currentImage != nil)
        #expect(viewModel.informations == [Self.endNotice])
        #expect(viewModel.assetProgress == 0)
    }

    @Test func goingBackFromTheFirstAssetSaysItIsTheFirst() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(assets: photos, settings: .slideshow(direction: .oldestToNewest))
        await slideshow.viewModel.start()

        await slideshow.viewModel.handleMoveCommand(.right)

        #expect(slideshow.currentAssetID == photos[1].id)
        #expect(slideshow.viewModel.informations == [Self.firstAssetNotice])
    }

    @Test func newestToOldestSwapsTheTwoNotices() async {
        // Here the slideshow starts on the newest asset and ends on the album's first one.
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(assets: photos, settings: .slideshow(direction: .newestToOldest))
        let viewModel = slideshow.viewModel
        await viewModel.start()

        await viewModel.handleMoveCommand(.right)
        #expect(slideshow.currentAssetID == photos[0].id)
        #expect(viewModel.informations == [Self.endNotice])

        await viewModel.handleMoveCommand(.left)
        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAssetID == photos[1].id)
        #expect(viewModel.informations == [Self.firstAssetNotice])
    }

    @Test func pressingOnAtTheEndRepeatsTheNoticeUntilItCollapsesIntoAnEasterEgg() async {
        let slideshow = SlideshowHarness(
            assets: AlbumAsset.photos(1),
            settings: .slideshow(direction: .oldestToNewest)
        )
        let viewModel = slideshow.viewModel
        await viewModel.start()

        for _ in 1 ... 5 {
            await viewModel.handleMoveCommand(.left)
        }
        #expect(viewModel.informations == Array(repeating: Self.endNotice, count: 5))

        await viewModel.handleMoveCommand(.left)
        #expect(viewModel.informations == ["=^..^=", Self.endNotice])
    }

    @Test func anAlbumSetToStartAgainWrapsAroundInBothDirections() async {
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(assets: photos, settings: .slideshow(onceEnded: .startAgain))
        let viewModel = slideshow.viewModel
        await viewModel.start()

        await viewModel.handleMoveCommand(.right)
        #expect(slideshow.currentAssetID == photos[2].id)
        #expect(viewModel.userAssetIndex == 3)

        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAssetID == photos[0].id)
        #expect(viewModel.userAssetIndex == 1)
        #expect(viewModel.informations.isEmpty)
    }

    @Test func stoppingAtTheEndDoesNotMoveOnToAnotherAlbum() async {
        let first = AlbumAsset.photos(1)
        let slideshow = SlideshowHarness(
            albums: [first, AlbumAsset.photos(1)],
            settings: .slideshow(onceEnded: .stopAndNotify)
        )
        await slideshow.viewModel.start()

        await slideshow.viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == first[0].id)
        #expect(slideshow.currentAlbumID == slideshow.albums[0].id)
        #expect(slideshow.viewModel.informations == [Self.firstAssetNotice])
    }

    // MARK: - Another album

    @Test func theNextAlbumStartsWhenTheCurrentOneEnds() async {
        let first = AlbumAsset.photos(2)
        let second = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(
            albums: [first, second],
            settings: .slideshow(onceEnded: .loadAnotherAlbum)
        )
        let viewModel = slideshow.viewModel
        await viewModel.start()

        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAlbumID == slideshow.albums[0].id)
        #expect(viewModel.informations.isEmpty)

        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAlbumID == slideshow.albums[1].id)
        #expect(slideshow.currentAssetID == second[0].id)
        #expect(viewModel.userAssetIndex == 1)
        #expect(viewModel.userAssetsCount == 3)
        #expect(viewModel.informations == ["switched to a new album: album 2"])

        // The notice belongs to the switch, not to the rest of the new album.
        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAssetID == second[1].id)
        #expect(viewModel.informations.isEmpty)
    }

    @Test func goingBackFromAnAlbumsFirstAssetShowsTheLastAssetOfThePreviousAlbum() async {
        let first = AlbumAsset.photos(2)
        let second = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(
            albums: [first, second],
            settings: .slideshow(onceEnded: .loadAnotherAlbum)
        )
        let viewModel = slideshow.viewModel
        await viewModel.start()

        // The albums go round in a loop, so the album before the first is the last one.
        await viewModel.handleMoveCommand(.right)

        #expect(slideshow.currentAlbumID == slideshow.albums[1].id)
        #expect(slideshow.currentAssetID == second[2].id)
        #expect(viewModel.userAssetIndex == 3)
        #expect(viewModel.informations == ["switched to a new album: album 2"])
    }

    @Test func afterTheLastAlbumTheFirstOneStartsAgain() async {
        let first = AlbumAsset.photos(1)
        let second = AlbumAsset.photos(1)
        let slideshow = SlideshowHarness(
            albums: [first, second],
            settings: .slideshow(onceEnded: .loadAnotherAlbum)
        )
        let viewModel = slideshow.viewModel
        await viewModel.start()

        await viewModel.handleMoveCommand(.left)
        await viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAlbumID == slideshow.albums[0].id)
        #expect(slideshow.currentAssetID == first[0].id)
        #expect(viewModel.informations == ["switched to a new album: album 1"])
    }

    @Test func albumsWithoutAssetsAreSkippedWhenMovingOn() async {
        let first = AlbumAsset.photos(1)
        let third = AlbumAsset.photos(1)
        let slideshow = SlideshowHarness(
            albums: [first, [], third],
            settings: .slideshow(onceEnded: .loadAnotherAlbum)
        )
        await slideshow.viewModel.start()

        await slideshow.viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAlbumID == slideshow.albums[2].id)
        #expect(slideshow.currentAssetID == third[0].id)
    }

    @Test func anAlbumThatCannotBeFetchedLeavesTheCurrentAssetOnScreenWithAnError() async {
        let first = AlbumAsset.photos(1)
        let slideshow = SlideshowHarness(
            albums: [first, AlbumAsset.photos(1)],
            settings: .slideshow(onceEnded: .loadAnotherAlbum)
        )
        let viewModel = slideshow.viewModel
        slideshow.client.failingAlbums = [slideshow.albums[1].id]
        await viewModel.start()
        #expect(viewModel.errors.isEmpty)

        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAssetID == first[0].id)
        #expect(viewModel.currentImage != nil)
        #expect(viewModel.errors.count == 1)
        #expect(viewModel.errors.first?.hasPrefix("couldn't fetch the next asset") == true)

        await viewModel.handleMoveCommand(.right)
        #expect(slideshow.currentAssetID == first[0].id)
        #expect(viewModel.errors.count == 2)
        #expect(viewModel.errors.last?.hasPrefix("couldn't fetch the previous asset") == true)
    }

    // MARK: - Assets that fail to load

    @Test func anImageThatFailsToLoadIsSkippedWithAnError() async {
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(assets: photos)
        let viewModel = slideshow.viewModel
        slideshow.client.failingThumbnails = [photos[1].id]
        await viewModel.start()

        await viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == photos[2].id)
        #expect(viewModel.currentImage != nil)
        #expect(viewModel.errors.count == 1)
        #expect(viewModel.errors.first?.hasPrefix("loading image failed") == true)
        #expect(viewModel.errors.first?.contains(photos[1].id.string) == true)
    }

    @Test func aFirstImageThatFailsToLoadIsSkippedToo() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(assets: photos)
        slideshow.client.failingThumbnails = [photos[0].id]

        await slideshow.viewModel.start()

        #expect(slideshow.currentAssetID == photos[1].id)
        #expect(slideshow.viewModel.currentImage != nil)
        #expect(slideshow.viewModel.errors.count == 1)
        #expect(!slideshow.viewModel.isLoading)
    }

    @Test func whenEveryRemainingImageFailsTheSlideshowGivesUpAtTheEndOfTheAlbum() async {
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(assets: photos)
        let viewModel = slideshow.viewModel
        slideshow.client.failingThumbnails = [photos[1].id, photos[2].id]
        await viewModel.start()

        await viewModel.handleMoveCommand(.left)

        #expect(viewModel.errors.count == 2)
        #expect(viewModel.currentImage == nil)
        #expect(viewModel.informations == [Self.firstAssetNotice])
    }

    // MARK: - Assets that are neither a photo nor a video

    private static func unsupported(_ name: String) -> AlbumAsset {
        AlbumAsset(
            id: AssetID(rawValue: uniqueID(name)),
            type: "AUDIO",
            durationMilliseconds: nil,
            exifInfo: .empty
        )
    }

    @Test func anAssetThatIsNeitherPhotoNorVideoIsSkippedAndLogged() async {
        let photos = AlbumAsset.photos(2)
        let recording = Self.unsupported("recording")
        let slideshow = SlideshowHarness(assets: [photos[0], recording, photos[1]])
        let viewModel = slideshow.viewModel
        await viewModel.start()

        await viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == photos[1].id)
        #expect(viewModel.currentImage != nil)
        // Nothing on screen about it: it is not an error the viewer can do anything about.
        #expect(viewModel.errors.isEmpty)
        let logged = await waitUntil {
            AppLog.shared.entries.contains { $0.message.contains(recording.id.string) && $0.level == .info }
        }
        #expect(logged)
    }

    @Test func goingBackSkipsSuchAnAssetBackwards() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(
            assets: [photos[0], Self.unsupported("recording"), photos[1]],
            startAt: photos[1].id
        )
        await slideshow.viewModel.start()

        await slideshow.viewModel.handleMoveCommand(.right)

        #expect(slideshow.currentAssetID == photos[0].id)
    }

    @Test func aFirstAssetThatIsNeitherPhotoNorVideoIsSkippedToo() async {
        let photo = AlbumAsset.photo("photo", exifInfo: .empty)
        let slideshow = SlideshowHarness(assets: [Self.unsupported("recording"), photo])

        await slideshow.viewModel.start()

        #expect(slideshow.currentAssetID == photo.id)
        #expect(!slideshow.viewModel.isLoading)
    }

    @Test func anAlbumWithNothingThatCanBeShownSaysSoInsteadOfSkippingForever() async {
        let slideshow = SlideshowHarness(
            assets: [Self.unsupported("one"), Self.unsupported("two")],
            settings: .slideshow(onceEnded: .startAgain)
        )
        let viewModel = slideshow.viewModel

        await viewModel.start()

        #expect(viewModel.currentImage == nil)
        #expect(!viewModel.isLoading)
        #expect(viewModel.informations == ["nothing in this album can be shown"])
    }

    // MARK: - Interval timer

    @Test func assetsAdvanceOnTheirOwnUntilTheEndOfTheAlbum() async {
        // An interval of zero makes every timer fire at once, so the test does not wait on a
        // real interval; the shortest one the app itself allows is a second.
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(
            assets: photos,
            settings: .slideshow(direction: .oldestToNewest, interval: 0)
        )
        let viewModel = slideshow.viewModel

        await viewModel.start()

        #expect(await waitUntil { viewModel.informations == [Self.endNotice] })
        #expect(slideshow.currentAssetID == photos[0].id)
        #expect(viewModel.userAssetIndex == 3)
        #expect(viewModel.assetProgress == 0)
        for photo in photos {
            #expect(slideshow.client.thumbnailRequestCount(for: photo.id) >= 1)
        }
    }

    @Test func theProgressBarFillsWhileAPhotoIsOnScreen() async {
        let viewModel = SlideshowHarness(assets: AlbumAsset.photos(1)).viewModel

        await viewModel.start()

        #expect(await waitUntil { viewModel.assetProgress > 0 })
        #expect(viewModel.assetProgress < 1)
    }

    @Test func pausingFreezesTheProgressBarAndResumingStartsTheIntervalAgain() async throws {
        let viewModel = SlideshowHarness(assets: AlbumAsset.photos(2)).viewModel
        await viewModel.start()
        #expect(await waitUntil { viewModel.assetProgress > 0 })

        viewModel.togglePause()
        #expect(!viewModel.slideshowIsRunning)
        #expect(viewModel.showAssetDetails)
        let frozen = viewModel.assetProgress
        // Several ticks of the progress timer, had it still been running.
        try await Task.sleep(for: .milliseconds(200))
        #expect(viewModel.assetProgress == frozen)

        viewModel.togglePause()
        #expect(viewModel.slideshowIsRunning)
        #expect(viewModel.assetProgress == 0)
        #expect(await waitUntil { viewModel.assetProgress > 0 })
    }

    @Test func aPausedSlideshowDoesNotAdvanceUntilItIsResumed() async throws {
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(
            assets: photos,
            settings: .slideshow(direction: .oldestToNewest, interval: 0)
        )
        let viewModel = slideshow.viewModel
        viewModel.togglePause()

        await viewModel.start()
        // Ample time for a zero interval to have fired.
        try await Task.sleep(for: .milliseconds(200))
        #expect(slideshow.currentAssetID == photos[1].id)
        #expect(viewModel.currentImage != nil)

        viewModel.togglePause()
        #expect(await waitUntil { viewModel.informations == [Self.endNotice] })
        #expect(slideshow.currentAssetID == photos[0].id)
    }

    @Test func anAssetReachedWithTheRemoteWhilePausedStaysPaused() async throws {
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(
            assets: photos,
            settings: .slideshow(direction: .oldestToNewest, interval: 0)
        )
        let viewModel = slideshow.viewModel
        viewModel.togglePause()
        await viewModel.start()

        await viewModel.handleMoveCommand(.left)
        try await Task.sleep(for: .milliseconds(200))

        #expect(slideshow.currentAssetID == photos[1].id)
        #expect(!viewModel.slideshowIsRunning)
        #expect(viewModel.assetProgress == 0)
    }

    // MARK: - Preloading

    @Test func theTwoAssetsEitherSideOfTheCurrentOneArePreloaded() async {
        let photos = AlbumAsset.photos(6)
        let slideshow = SlideshowHarness(assets: photos, startAt: photos[2].id)

        await slideshow.viewModel.start()

        let requests = slideshow.client.thumbnailRequests
        #expect(requests.first == .init(assetID: photos[2].id, retries: 3))
        #expect(requests.count == 5)
        for neighbour in [photos[0], photos[1], photos[3], photos[4]] {
            #expect(requests.contains(.init(assetID: neighbour.id, retries: 2)))
        }
        #expect(slideshow.client.thumbnailRequestCount(for: photos[5].id) == 0)
    }

    @Test func aPreloadedImageIsNotRequestedAgainWhenItIsShown() async {
        let photos = AlbumAsset.photos(3)
        let slideshow = SlideshowHarness(assets: photos)
        await slideshow.viewModel.start()

        await slideshow.viewModel.handleMoveCommand(.left)
        await slideshow.viewModel.handleMoveCommand(.right)

        for photo in photos {
            #expect(slideshow.client.thumbnailRequestCount(for: photo.id) == 1)
        }
    }

    @Test func clearingTheImageCacheMakesTheNextAssetLoadAgain() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(assets: photos)
        await slideshow.viewModel.start()
        #expect(slideshow.client.thumbnailRequestCount(for: photos[1].id) == 1)

        slideshow.viewModel.clearImageCache()
        await slideshow.viewModel.handleMoveCommand(.left)

        #expect(slideshow.client.thumbnailRequestCount(for: photos[1].id) == 2)
    }

    @Test func stoppingDropsTheImagesHeldInMemory() async {
        let photos = AlbumAsset.photos(1)
        let slideshow = SlideshowHarness(assets: photos)
        await slideshow.viewModel.start()

        slideshow.viewModel.stop()
        await slideshow.viewModel.start()

        #expect(slideshow.viewModel.currentImage != nil)
        #expect(slideshow.client.thumbnailRequestCount(for: photos[0].id) == 2)
    }

    @Test func anImageThatFailsToPreloadIsNotReportedUntilItIsShown() async {
        let photos = AlbumAsset.photos(2)
        let slideshow = SlideshowHarness(assets: photos)
        slideshow.client.failingThumbnails = [photos[1].id]

        await slideshow.viewModel.start()

        #expect(slideshow.client.thumbnailRequestCount(for: photos[1].id) == 1)
        #expect(slideshow.viewModel.errors.isEmpty)
        #expect(slideshow.currentAssetID == photos[0].id)
    }
}
