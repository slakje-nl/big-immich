@testable import BigImmich
import Foundation
import ImmichAPI
import SwiftUI
import UIKit

/// Puts a view on screen in a real window, so SwiftUI lays it out and runs its `.task`s.
/// Hide the returned window when the test is done.
@MainActor
func show(_ view: some View) -> UIWindow {
    let window = if let scene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene }).first
    {
        UIWindow(windowScene: scene)
    } else {
        UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }
    window.rootViewController = UIHostingController(rootView: view)
    window.isHidden = false
    return window
}

/// The app's scene phase as a hosted view sees it, for tests that send the app to the
/// background and bring it back.
@MainActor
@Observable
final class AppPhase {
    var phase: ScenePhase = .active

    /// What pressing Home and then coming back to the app does.
    func leaveAndComeBack() async {
        phase = .inactive
        phase = .background
        try? await Task.sleep(for: .milliseconds(50))
        phase = .inactive
        phase = .active
    }
}

private struct PhaseHost<Content: View>: View {
    let appPhase: AppPhase
    let content: Content

    var body: some View {
        content.environment(\.scenePhase, appPhase.phase)
    }
}

/// Like `show(_:)`, with the scene phase under the test's control.
@MainActor
func show(_ view: some View, appPhase: AppPhase) -> UIWindow {
    show(PhaseHost(appPhase: appPhase, content: view))
}

/// Polls `condition` for up to five seconds; returns whether it became true.
@MainActor
func waitUntil(_ condition: () -> Bool) async -> Bool {
    for _ in 0 ..< 250 {
        if condition() {
            return true
        }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

/// A private, empty on-disk store per test, instead of the caches shared by the whole app.
func freshStore<Value>() -> CodableDiskCache<Value> {
    CodableDiskCache(name: "test-\(UUID().uuidString)")
}

/// An id unique to this test run. Thumbnails also go through the shared on-disk image cache,
/// where a hit would skip the request a test wants to observe.
func uniqueID(_ name: String) -> String {
    "\(name)-\(UUID().uuidString)"
}

extension AlbumSummary {
    static func named(_ name: String, id: String? = nil, cover: AssetID? = nil) -> AlbumSummary {
        AlbumSummary(
            id: AlbumID(rawValue: id ?? name),
            albumName: AlbumName(rawValue: name),
            albumThumbnailAssetId: cover,
            startDate: nil,
            assetCount: 1
        )
    }
}

extension LoadingState {
    var loadedValue: Value? {
        if case let .loaded(value) = self {
            return value
        }
        return nil
    }

    var failureMessage: String? {
        if case let .failed(message) = self {
            return message
        }
        return nil
    }

    var isLoading: Bool {
        if case .loading = self {
            return true
        }
        return false
    }
}
