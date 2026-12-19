@testable import BigImmich
import Foundation
import ImmichAPI
import Testing

/// The raw values are what ends up in `UserDefaults`: renaming a case silently resets that
/// setting for everyone who already chose it, so each one is pinned here.
@MainActor
struct SlideshowSettingEnumTests {
    @Test func directionRawValuesAreStable() {
        #expect(SlideshowDirection.allCases.map(\.rawValue) == ["oldestToNewest", "newestToOldest", "randomized"])
    }

    @Test func remoteActionRawValuesAreStable() {
        #expect(SlideshowAction.allCases.map(\.rawValue) == ["goToNext", "goToPrevious"])
    }

    @Test func onceEndedActionRawValuesAreStable() {
        #expect(
            SlideshowOnceEndedAction.allCases.map(\.rawValue) == ["stopAndNotify", "startAgain", "loadAnotherAlbum"]
        )
    }

    @Test func anotherAlbumSelectionRawValuesAreStable() {
        #expect(SlideshowOnceEndedAnotherAlbumSelection.allCases.map(\.rawValue) == ["older", "newer", "random"])
    }

    @Test func progressBarRawValuesAreStable() {
        #expect(SlideshowShowProgressBar.allCases.map(\.rawValue) == ["always", "never"])
    }

    @Test func videoEngineRawValuesAreStable() {
        #expect(SlideshowVideoEngine.allCases.map(\.rawValue) == ["classic", "hls"])
    }

    @Test func videoQualityRawValuesAreStable() {
        #expect(
            SlideshowVideoQuality.allCases.map(\.rawValue)
                == ["auto", "uhd2160", "qhd1440", "fhd1080", "hd720", "sd480"]
        )
    }

    @Test func imageQualityRawValuesAreStable() {
        #expect(SlideshowImageQuality.allCases.map(\.rawValue) == ["thumbnail", "preview", "fullsize", "original"])
    }

    @Test func everyCaseIsIdentifiedByItsRawValue() {
        #expect(SlideshowDirection.allCases.allSatisfy { $0.id == $0.rawValue })
        #expect(SlideshowAction.allCases.allSatisfy { $0.id == $0.rawValue })
        #expect(SlideshowOnceEndedAction.allCases.allSatisfy { $0.id == $0.rawValue })
        #expect(SlideshowOnceEndedAnotherAlbumSelection.allCases.allSatisfy { $0.id == $0.rawValue })
        #expect(SlideshowShowProgressBar.allCases.allSatisfy { $0.id == $0.rawValue })
        #expect(SlideshowVideoEngine.allCases.allSatisfy { $0.id == $0.rawValue })
        #expect(SlideshowVideoQuality.allCases.allSatisfy { $0.id == $0.rawValue })
        #expect(SlideshowImageQuality.allCases.allSatisfy { $0.id == $0.rawValue })
    }

    @Test func videoEngineLabels() {
        #expect(SlideshowVideoEngine.classic.label == "Classic (progressive)")
        #expect(SlideshowVideoEngine.hls.label == "Adaptive (HLS)")
    }

    @Test func videoQualityLabels() {
        #expect(
            SlideshowVideoQuality.allCases.map(\.label)
                == ["Auto (adaptive)", "2160p (4K)", "1440p", "1080p", "720p", "480p"]
        )
    }

    @Test func videoQualityShortLabels() {
        #expect(
            SlideshowVideoQuality.allCases.map(\.shortLabel)
                == ["Auto", "2160p", "1440p", "1080p", "720p", "480p"]
        )
    }

    @Test func autoVideoQualityDoesNotCapTheHeight() {
        #expect(SlideshowVideoQuality.auto.maxHeight == nil)
    }

    @Test func pinnedVideoQualityCapsTheHeightAtItsResolution() {
        #expect(SlideshowVideoQuality.uhd2160.maxHeight == 2160)
        #expect(SlideshowVideoQuality.qhd1440.maxHeight == 1440)
        #expect(SlideshowVideoQuality.fhd1080.maxHeight == 1080)
        #expect(SlideshowVideoQuality.hd720.maxHeight == 720)
        #expect(SlideshowVideoQuality.sd480.maxHeight == 480)
    }

    @Test func videoQualitiesAreListedFromHighestToLowest() {
        let heights = SlideshowVideoQuality.allCases.compactMap(\.maxHeight)
        #expect(heights == heights.sorted(by: >))
    }

    @Test func imageQualityMapsToTheSameNamedRendition() {
        #expect(SlideshowImageQuality.thumbnail.thumbnailSize == .thumbnail)
        #expect(SlideshowImageQuality.preview.thumbnailSize == .preview)
        #expect(SlideshowImageQuality.fullsize.thumbnailSize == .fullsize)
        #expect(SlideshowImageQuality.original.thumbnailSize == .original)
    }
}

@MainActor
struct SlideshowSettingsTests {
    /// A private defaults suite per test, removed again by `forget`.
    private let suiteName = "test-\(UUID().uuidString)"

    private func makeStore() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: suiteName))
    }

    private func forget(_ store: UserDefaults) {
        store.removePersistentDomain(forName: suiteName)
    }

    @Test func aFreshInstallUsesTheDefaults() throws {
        let store = try makeStore()
        defer { forget(store) }
        let settings = SlideshowSettings(store: store)

        #expect(settings.slideshowInterval == 5)
        #expect(settings.slideshowDirection == .oldestToNewest)
        #expect(settings.slideshowLeftAction == .goToNext)
        #expect(settings.slideshowRightAction == .goToPrevious)
        #expect(settings.slideshowOnceEndedAction == .stopAndNotify)
        #expect(settings.slideshowOnceEndedAnotherAlbumSelection == .random)
        #expect(settings.slideshowShowProgressBar == .always)
        #expect(settings.slideshowImageQuality == .fullsize)
        #expect(settings.slideshowPreloadVideos)
        #expect(settings.slideshowVideoEngine == .classic)
        #expect(settings.slideshowVideoQuality == .fhd1080)
        #expect(!settings.slideshowShowVideoStats)
    }

    /// The keys and the stored representation are shared with the `@AppStorage` properties of
    /// the settings screen, and with what earlier versions of the app wrote.
    @Test func readsWhatIsStoredUnderEachKey() throws {
        let store = try makeStore()
        defer { forget(store) }
        store.set(20, forKey: "slideshowInterval")
        store.set("randomized", forKey: "slideshowDirection")
        store.set("goToPrevious", forKey: "slideshowLeftAction")
        store.set("goToNext", forKey: "slideshowRightAction")
        store.set("loadAnotherAlbum", forKey: "slideshowOnceEndedAction")
        store.set("older", forKey: "slideshowOnceEndedAnotherAlbum")
        store.set("never", forKey: "slideshowShowProgressBar")
        store.set("preview", forKey: "slideshowImageQuality")
        store.set(false, forKey: "slideshowPreloadVideos")
        store.set("hls", forKey: "slideshowVideoEngine")
        store.set("hd720", forKey: "slideshowVideoQuality")
        store.set(true, forKey: "slideshowShowVideoStats")

        let settings = SlideshowSettings(store: store)

        #expect(settings.slideshowInterval == 20)
        #expect(settings.slideshowDirection == .randomized)
        #expect(settings.slideshowLeftAction == .goToPrevious)
        #expect(settings.slideshowRightAction == .goToNext)
        #expect(settings.slideshowOnceEndedAction == .loadAnotherAlbum)
        #expect(settings.slideshowOnceEndedAnotherAlbumSelection == .older)
        #expect(settings.slideshowShowProgressBar == .never)
        #expect(settings.slideshowImageQuality == .preview)
        #expect(!settings.slideshowPreloadVideos)
        #expect(settings.slideshowVideoEngine == .hls)
        #expect(settings.slideshowVideoQuality == .hd720)
        #expect(settings.slideshowShowVideoStats)
    }

    @Test func writesEachSettingUnderItsKey() throws {
        let store = try makeStore()
        defer { forget(store) }
        let settings = SlideshowSettings(store: store)

        settings.slideshowInterval = 45
        settings.slideshowDirection = .newestToOldest
        settings.slideshowLeftAction = .goToPrevious
        settings.slideshowRightAction = .goToNext
        settings.slideshowOnceEndedAction = .startAgain
        settings.slideshowOnceEndedAnotherAlbumSelection = .newer
        settings.slideshowShowProgressBar = .never
        settings.slideshowImageQuality = .original
        settings.slideshowPreloadVideos = false
        settings.slideshowVideoEngine = .hls
        settings.slideshowVideoQuality = .auto
        settings.slideshowShowVideoStats = true

        #expect(store.integer(forKey: "slideshowInterval") == 45)
        #expect(store.string(forKey: "slideshowDirection") == "newestToOldest")
        #expect(store.string(forKey: "slideshowLeftAction") == "goToPrevious")
        #expect(store.string(forKey: "slideshowRightAction") == "goToNext")
        #expect(store.string(forKey: "slideshowOnceEndedAction") == "startAgain")
        #expect(store.string(forKey: "slideshowOnceEndedAnotherAlbum") == "newer")
        #expect(store.string(forKey: "slideshowShowProgressBar") == "never")
        #expect(store.string(forKey: "slideshowImageQuality") == "original")
        #expect(store.object(forKey: "slideshowPreloadVideos") as? Bool == false)
        #expect(store.string(forKey: "slideshowVideoEngine") == "hls")
        #expect(store.string(forKey: "slideshowVideoQuality") == "auto")
        #expect(store.object(forKey: "slideshowShowVideoStats") as? Bool == true)
    }

    @Test func aChangeIsSeenByAnotherInstanceOnTheSameStore() throws {
        let store = try makeStore()
        defer { forget(store) }

        SlideshowSettings(store: store).slideshowVideoQuality = .sd480

        #expect(SlideshowSettings(store: store).slideshowVideoQuality == .sd480)
    }

    @Test func aStoredValueThatIsNoLongerACaseFallsBackToTheDefault() throws {
        let store = try makeStore()
        defer { forget(store) }
        store.set("sideways", forKey: "slideshowDirection")
        store.set("8k", forKey: "slideshowVideoQuality")

        let settings = SlideshowSettings(store: store)

        #expect(settings.slideshowDirection == .oldestToNewest)
        #expect(settings.slideshowVideoQuality == .fhd1080)
    }
}
