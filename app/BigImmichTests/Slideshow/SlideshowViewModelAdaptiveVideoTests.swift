import AVFoundation
@testable import BigImmich
import Foundation
import ImmichAPI
import SwiftUI
import Testing

/// Videos on the adaptive (HLS) engine: which rendition plays, the session it holds on the
/// server, falling back to the classic engine, and the quality row of the options overlay.
/// The playlists are local, silent audio clips, so nothing here touches a network.
@MainActor
struct SlideshowViewModelAdaptiveVideoTests {
    private static let fallbackNotice = "Adaptive (HLS) unavailable — using Classic. See Settings → Debug logs."

    private let video = AlbumAsset.video()
    private let photo = AlbumAsset.photo(exifInfo: .empty)

    private static func adaptiveSettings(quality: SlideshowVideoQuality) -> FakeSettings {
        var settings = FakeSettings.slideshow()
        settings.slideshowVideoEngine = .hls
        settings.slideshowVideoQuality = quality
        return settings
    }

    /// An adaptive stream whose master playlist and two renditions are separate local clips.
    private func adaptiveStream(master: URL? = nil) throws -> HLSStream {
        try HLSStream(
            sessionID: "session-1",
            masterURL: master ?? TestMedia.silentClip(seconds: 30),
            authHeaders: ["x-api-key": "secret"],
            variants: [1080, 720].enumerated().map { index, height in
                try HLSVariant(
                    index: index,
                    widthPixels: height * 16 / 9,
                    heightPixels: height,
                    bandwidth: height * 1000,
                    playlistURL: TestMedia.silentClip(seconds: 30)
                )
            }
        )
    }

    // MARK: - Playing

    @Test func anAdaptiveVideoSetToAutoPlaysTheMasterPlaylist() async throws {
        let stream = try adaptiveStream()
        let slideshow = SlideshowHarness(assets: [video], settings: Self.adaptiveSettings(quality: .auto))
        slideshow.client.hlsStreams[video.id] = stream
        let viewModel = slideshow.viewModel

        await viewModel.start()
        defer { viewModel.stop() }

        #expect(slideshow.playingURL == stream.masterURL)
        #expect(viewModel.activeVideoEngine == .hls)
        #expect(slideshow.client.hlsRequests == [video.id])
        #expect(slideshow.client.videoURLRequests.isEmpty)
        #expect(viewModel.informations.isEmpty)
    }

    @Test func anAdaptiveVideoPlaysTheRenditionPinnedInSettings() async throws {
        let stream = try adaptiveStream()
        let slideshow = SlideshowHarness(assets: [video], settings: Self.adaptiveSettings(quality: .hd720))
        slideshow.client.hlsStreams[video.id] = stream
        let viewModel = slideshow.viewModel

        await viewModel.start()
        defer { viewModel.stop() }

        #expect(slideshow.playingURL == stream.variants[1].playlistURL)
        #expect(viewModel.activeVideoEngine == .hls)
    }

    @Test func leavingAnAdaptiveVideoEndsItsSessionOnTheServer() async throws {
        let slideshow = SlideshowHarness(
            assets: [video, photo],
            settings: Self.adaptiveSettings(quality: .auto)
        )
        slideshow.client.hlsStreams[video.id] = try adaptiveStream()
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        #expect(slideshow.client.endedHLSSessions.isEmpty)

        await viewModel.handleMoveCommand(.left)

        #expect(slideshow.currentAssetID == photo.id)
        #expect(await waitUntil { slideshow.client.endedHLSSessions == ["session-1"] })
    }

    @Test func stoppingTheSlideshowEndsTheAdaptiveSessionOnTheServer() async throws {
        let slideshow = SlideshowHarness(assets: [video], settings: Self.adaptiveSettings(quality: .auto))
        slideshow.client.hlsStreams[video.id] = try adaptiveStream()
        await slideshow.viewModel.start()

        slideshow.viewModel.stop()

        #expect(await waitUntil { slideshow.client.endedHLSSessions == ["session-1"] })
    }

    @Test func whenTheServerHasNoAdaptiveStreamClassicIsUsedAndTheUserIsToldOnce() async throws {
        let second = AlbumAsset.video()
        // No adaptive stream is registered for either video.
        let slideshow = try SlideshowHarness.playingClips([video, second], settings: Self.adaptiveSettings(quality: .auto))
        let viewModel = slideshow.viewModel

        await viewModel.start()
        defer { viewModel.stop() }
        #expect(viewModel.currentPlayer != nil)
        #expect(viewModel.activeVideoEngine == .classic)
        #expect(viewModel.displayVideoEngine == .hls)
        #expect(viewModel.informations == [Self.fallbackNotice])
        #expect(viewModel.errors.isEmpty)

        await viewModel.handleMoveCommand(.left)
        #expect(slideshow.currentAssetID == second.id)
        #expect(viewModel.activeVideoEngine == .classic)
        #expect(viewModel.informations.isEmpty)
        #expect(slideshow.client.hlsRequests == [video.id, second.id])
    }

    @Test func anAdaptiveVideoThatFailsToPlayIsRetriedOnClassic() async throws {
        let slideshow = try SlideshowHarness.playingClips([video, photo], settings: Self.adaptiveSettings(quality: .auto))
        slideshow.client.hlsStreams[video.id] = try adaptiveStream(master: TestMedia.unplayableURL())
        let viewModel = slideshow.viewModel

        await viewModel.start()
        defer { viewModel.stop() }

        #expect(await waitUntil { viewModel.activeVideoEngine == .classic })
        #expect(await waitUntil { viewModel.videoState == .playing })
        #expect(slideshow.currentAssetID == video.id)
        #expect(slideshow.playingURL == slideshow.client.videoURLs[video.id])
        #expect(viewModel.informations == [Self.fallbackNotice])
        #expect(viewModel.errors.isEmpty)
        #expect(await waitUntil { slideshow.client.endedHLSSessions == ["session-1"] })
    }

    @Test func anAdaptiveVideoThatFailsAndHasNoClassicStreamIsSkippedWithAnError() async throws {
        let slideshow = SlideshowHarness(
            assets: [video, photo],
            settings: Self.adaptiveSettings(quality: .auto)
        )
        slideshow.client.hlsStreams[video.id] = try adaptiveStream(master: TestMedia.unplayableURL())
        let viewModel = slideshow.viewModel

        await viewModel.start()
        defer { viewModel.stop() }

        #expect(await waitUntil { slideshow.currentAssetID == photo.id && viewModel.currentImage != nil })
        #expect(viewModel.errors.count == 1)
    }

    // MARK: - Quality row

    @Test func changingTheQualitySwitchesTheRenditionWithoutAskingTheServerAgain() async throws {
        let stream = try adaptiveStream()
        let slideshow = SlideshowHarness(assets: [video], settings: Self.adaptiveSettings(quality: .fhd1080))
        slideshow.client.hlsStreams[video.id] = stream
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        #expect(slideshow.playingURL == stream.variants[0].playlistURL)
        await viewModel.handleMoveCommand(.up)

        await viewModel.handleMoveCommand(.right)

        #expect(viewModel.displayVideoQuality == .hd720)
        #expect(viewModel.settings.slideshowVideoQuality == .hd720)
        #expect(slideshow.playingURL == stream.variants[1].playlistURL)
        #expect(viewModel.activeVideoEngine == .hls)
        #expect(slideshow.client.hlsRequests == [video.id])
        #expect(slideshow.client.endedHLSSessions.isEmpty)
        // The options stay open, so the new rendition is loaded paused.
        #expect(viewModel.showOptionsMenu)
        #expect(viewModel.videoState != .playing)
    }

    @Test func leftAndRightStopAtTheEndsOfTheQualityList() async throws {
        let stream = try adaptiveStream()
        let slideshow = SlideshowHarness(assets: [video], settings: Self.adaptiveSettings(quality: .auto))
        slideshow.client.hlsStreams[video.id] = stream
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        await viewModel.handleMoveCommand(.up)

        await viewModel.handleMoveCommand(.left)
        #expect(viewModel.displayVideoQuality == .auto)
        #expect(slideshow.playingURL == stream.masterURL)

        for _ in viewModel.qualityChoices {
            await viewModel.handleMoveCommand(.right)
        }
        #expect(viewModel.displayVideoQuality == .sd480)
        #expect(viewModel.settings.slideshowVideoQuality == .sd480)
    }

    @Test func selectStepsTheQualityAndWrapsPastTheLastOne() async throws {
        let stream = try adaptiveStream()
        let slideshow = SlideshowHarness(assets: [video], settings: Self.adaptiveSettings(quality: .sd480))
        slideshow.client.hlsStreams[video.id] = stream
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        // Nothing as low as 480p is on offer, so the lowest rendition plays.
        #expect(slideshow.playingURL == stream.variants[1].playlistURL)
        await viewModel.handleMoveCommand(.up)

        viewModel.handleSelect()

        #expect(viewModel.displayVideoQuality == .auto)
        #expect(viewModel.settings.slideshowVideoQuality == .auto)
        #expect(slideshow.playingURL == stream.masterURL)

        viewModel.handleSelect()
        #expect(viewModel.displayVideoQuality == .uhd2160)
        #expect(slideshow.playingURL == stream.variants[0].playlistURL)
    }

    @Test func aQualityChosenOverAClassicFallbackIsOnlyRemembered() async throws {
        // Adaptive is selected, so the row is offered, but this video plays on Classic.
        let slideshow = try SlideshowHarness.playingClips([video], settings: Self.adaptiveSettings(quality: .auto))
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }
        let classicURL = slideshow.playingURL
        await viewModel.handleMoveCommand(.up)
        #expect(viewModel.optionsMenuItems == [.quality, .toggleStats])

        await viewModel.handleMoveCommand(.right)

        #expect(viewModel.settings.slideshowVideoQuality == .uhd2160)
        #expect(slideshow.playingURL == classicURL)
        #expect(viewModel.activeVideoEngine == .classic)
    }

    // MARK: - Warming up and options

    @Test func adaptiveVideosAreNotWarmedUp() async throws {
        let slideshow = SlideshowHarness(
            assets: [photo, video],
            settings: Self.adaptiveSettings(quality: .auto)
        )
        slideshow.client.hlsStreams[video.id] = try adaptiveStream()

        await slideshow.viewModel.start()

        #expect(slideshow.client.videoURLRequests.isEmpty)
        #expect(slideshow.client.hlsRequests.isEmpty)
    }

    @Test func theOptionsOverAnAdaptiveVideoAlsoOfferTheQuality() async throws {
        let slideshow = SlideshowHarness(assets: [video], settings: Self.adaptiveSettings(quality: .auto))
        slideshow.client.hlsStreams[video.id] = try adaptiveStream()
        let viewModel = slideshow.viewModel
        await viewModel.start()
        defer { viewModel.stop() }

        await viewModel.handleMoveCommand(.up)

        #expect(viewModel.optionsMenuItems == [.quality, .toggleStats])
    }
}
