import AVFoundation
@testable import BigImmich
import Foundation
import Testing

/// These run a real `AVPlayer` over a local, silent audio clip, which loads, plays, seeks and
/// finishes like a video without needing a network.
@MainActor
struct VideoPlaybackControllerTests {
    private let controller = VideoPlaybackController()

    private func clip(seconds: Double = 30) throws -> AVURLAsset {
        try AVURLAsset(url: TestMedia.silentClip(seconds: seconds))
    }

    private func isClose(_ value: Double, to expected: Double) -> Bool {
        abs(value - expected) < 0.2
    }

    @Test func nothingIsLoadedBeforeAVideoStarts() {
        #expect(controller.player == nil)
        #expect(controller.state == .loading)
        #expect(controller.durationSeconds == 0)
        #expect(controller.currentSeconds == 0)
    }

    @Test func controlsAreIgnoredBeforeAVideoStarts() {
        var states: [VideoState] = []
        controller.onStateChange = { states.append($0) }

        controller.play()
        controller.pause()
        controller.seek(seconds: 5)
        controller.seek(toFraction: 0.5)

        #expect(controller.player == nil)
        #expect(states.isEmpty)
    }

    @Test func aVideoStartedWithAutoplayPlays() async throws {
        var states: [VideoState] = []
        controller.onStateChange = { states.append($0) }

        try controller.start(asset: clip(), autoplay: true, onEnded: {})
        defer { controller.stop() }

        #expect(controller.player != nil)
        #expect(await waitUntil { controller.state == .playing })
        #expect(states.last == .playing)
    }

    @Test func aVideoStartedWithoutAutoplayStaysPaused() async throws {
        var states: [VideoState] = []
        controller.onStateChange = { states.append($0) }

        try controller.start(asset: clip(), autoplay: false, onEnded: {})
        defer { controller.stop() }

        #expect(controller.state == .paused)
        #expect(states == [.paused])
        #expect(await waitUntil { controller.durationSeconds > 0 })
        #expect(controller.state == .paused)
        #expect(controller.currentSeconds == 0)
    }

    @Test func durationIsKnownOnceTheVideoHasLoaded() async throws {
        try controller.start(asset: clip(seconds: 30), autoplay: false, onEnded: {})
        defer { controller.stop() }

        #expect(await waitUntil { controller.durationSeconds > 0 })
        #expect(isClose(controller.durationSeconds, to: 30))
    }

    @Test func pauseAndPlayToggleThePlayingState() async throws {
        try controller.start(asset: clip(), autoplay: true, onEnded: {})
        defer { controller.stop() }
        #expect(await waitUntil { controller.state == .playing })

        controller.pause()
        #expect(await waitUntil { controller.state == .paused })

        controller.play()
        #expect(await waitUntil { controller.state == .playing })
    }

    @Test func progressIsReportedAsAFractionWhilePlaying() async throws {
        var progress: [Double] = []
        controller.onProgress = { progress.append($0) }

        try controller.start(asset: clip(seconds: 2), autoplay: true, onEnded: {})
        defer { controller.stop() }

        #expect(await waitUntil { (progress.last ?? 0) > 0.05 })
        #expect(progress.allSatisfy { $0 >= 0 && $0 <= 1 })
    }

    @Test func reachingTheEndCallsTheEndedHandler() async throws {
        var ended = 0

        try controller.start(asset: clip(seconds: 0.3), autoplay: true, onEnded: { ended += 1 })
        defer { controller.stop() }

        #expect(await waitUntil { ended == 1 })
    }

    @Test func aVideoThatCannotBeOpenedFails() async {
        var states: [VideoState] = []
        controller.onStateChange = { states.append($0) }

        controller.start(asset: AVURLAsset(url: TestMedia.unplayableURL()), autoplay: true, onEnded: {})
        defer { controller.stop() }

        #expect(await waitUntil {
            if case .failed = controller.state {
                true
            } else {
                false
            }
        })
        guard case let .failed(message) = states.last else {
            Issue.record("the failure was not reported: \(states)")
            return
        }
        #expect(!message.isEmpty)
    }

    @Test func stopUnloadsTheVideo() async throws {
        var ended = 0
        try controller.start(asset: clip(seconds: 0.3), autoplay: true, onEnded: { ended += 1 })
        #expect(await waitUntil { controller.state == .playing })

        controller.stop()

        #expect(controller.player == nil)
        #expect(controller.state == .loading)
        #expect(controller.durationSeconds == 0)
        #expect(controller.currentSeconds == 0)
        // Long enough for the clip to have finished, had it kept playing.
        try await Task.sleep(for: .milliseconds(500))
        #expect(ended == 0)
    }

    @Test func startingAnotherVideoReplacesTheCurrentOne() async throws {
        var firstEnded = 0
        try controller.start(asset: clip(seconds: 0.3), autoplay: true, onEnded: { firstEnded += 1 })
        let firstPlayer = controller.player

        var secondEnded = 0
        try controller.start(asset: clip(seconds: 0.3), autoplay: true, onEnded: { secondEnded += 1 })
        defer { controller.stop() }

        #expect(controller.player !== firstPlayer)
        #expect(await waitUntil { secondEnded == 1 })
        #expect(firstEnded == 0)
    }

    @Test func seekingMovesByTheRequestedNumberOfSeconds() async throws {
        try controller.start(asset: clip(seconds: 30), autoplay: false, onEnded: {})
        defer { controller.stop() }
        #expect(await waitUntil { controller.durationSeconds > 0 })

        controller.seek(seconds: 10)
        #expect(await waitUntil { isClose(controller.currentSeconds, to: 10) })

        controller.seek(seconds: -4)
        #expect(await waitUntil { isClose(controller.currentSeconds, to: 6) })
    }

    @Test func seekingStopsAtTheStartAndTheEnd() async throws {
        try controller.start(asset: clip(seconds: 30), autoplay: false, onEnded: {})
        defer { controller.stop() }
        #expect(await waitUntil { controller.durationSeconds > 0 })

        controller.seek(seconds: 1000)
        #expect(await waitUntil { isClose(controller.currentSeconds, to: 30) })

        controller.seek(seconds: -1000)
        #expect(await waitUntil { isClose(controller.currentSeconds, to: 0) })
    }

    @Test func seekingToAFractionMovesToThatShareOfTheDuration() async throws {
        try controller.start(asset: clip(seconds: 30), autoplay: false, onEnded: {})
        defer { controller.stop() }
        #expect(await waitUntil { controller.durationSeconds > 0 })

        controller.seek(toFraction: 0.5)
        #expect(await waitUntil { isClose(controller.currentSeconds, to: 15) })

        controller.seek(toFraction: 7)
        #expect(await waitUntil { isClose(controller.currentSeconds, to: 30) })

        controller.seek(toFraction: -1)
        #expect(await waitUntil { isClose(controller.currentSeconds, to: 0) })
    }

    @Test func aVideoCanStartPartWayThrough() async throws {
        try controller.start(asset: clip(seconds: 30), autoplay: false, startAtSeconds: 12, onEnded: {})
        defer { controller.stop() }

        #expect(await waitUntil { isClose(controller.currentSeconds, to: 12) })
        #expect(controller.state == .paused)
    }

    /// Statistics are sampled once a second, so this test takes that long.
    @Test func statisticsCarryTheQualityLabelAndTheBufferedLead() async throws {
        var stats: [VideoStats] = []
        controller.onStatsChange = { stats.append($0) }

        try controller.start(asset: clip(seconds: 30), autoplay: false, variantLabel: "720p", onEnded: {})
        defer { controller.stop() }

        #expect(await waitUntil { !stats.isEmpty })
        let first = try #require(stats.first)
        #expect(first.variant == "720p")
        #expect(first.bufferedAhead > 0)
        #expect(first.stalls == 0)
        // The clip has no video track, so there is nothing to say about the picture.
        #expect(first.codec.isEmpty)
        #expect(first.frameRate == 0)
        #expect(first.colorSpace.isEmpty)
        #expect(first.resolution == .zero)
    }

    @Test func statisticsDescribeThePictureOfARealVideo() async throws {
        var stats: [VideoStats] = []
        controller.onStatsChange = { stats.append($0) }

        try await controller.start(
            asset: AVURLAsset(url: TestMedia.tinyMovie()),
            autoplay: false,
            onEnded: {}
        )
        defer { controller.stop() }

        #expect(await waitUntil { !stats.isEmpty })
        let first = try #require(stats.first)
        #expect(first.codec == "H.264")
        #expect(first.frameRate == 10)
        #expect(first.colorSpace == "BT.709")
        #expect(first.resolution == CGSize(width: 64, height: 64))
        #expect(first.variant == nil)
    }
}
