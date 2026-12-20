//
//  AppLauncher.swift
//  BigImmichUITests
//
//  Shared plumbing for the UI tests that run against the local mock Immich server
//  (test/mock-immich): launching the app pointed at the mock, changing the mock's
//  albums between two launches, and driving the tvOS focus engine with the remote.
//

import Foundation
import XCTest

// MARK: - Launching

enum AppLauncher {
    enum Caches {
        case empty
        case kept
    }

    @MainActor
    @discardableResult
    static func launchConfigured(
        caches: Caches,
        serverURL: String = MockImmich.baseURL
    ) -> XCUIApplication {
        var arguments = [
            "-uiTestImmichURL", serverURL,
            "-uiTestImmichAPIKey", MockImmich.apiKey
        ]
        if caches == .empty {
            arguments.append("-uiTestResetCaches")
        }
        return launch(arguments: arguments)
    }

    @MainActor
    @discardableResult
    static func launchUnconfigured() -> XCUIApplication {
        launch(arguments: ["-uiTestReset", "-uiTestResetCaches"])
    }

    @MainActor
    @discardableResult
    static func relaunchKeepingCaches(_ app: XCUIApplication) -> XCUIApplication {
        app.terminate()
        return launchConfigured(caches: .kept)
    }

    @MainActor
    private static func launch(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }
}

// MARK: - Mock server control

/// The base URL comes from `MOCK_IMMICH_URL` (pass it to xcodebuild as
/// `TEST_RUNNER_MOCK_IMMICH_URL`) and defaults to the port the `just` recipes use.
enum MockImmich {
    static let baseURL = ProcessInfo.processInfo
        .environment["MOCK_IMMICH_URL"] ?? "http://127.0.0.1:8123"
    static let apiKey = "mock-api-key"

    struct Album: Decodable {
        let id: String
        let albumName: String
        let thumbnail: String
        let assets: [String]
    }

    /// The albums the mock serves after a reset, in the app's newest-first order.
    static let vacation = Album(
        id: "10000000-0000-4000-8000-000000000001",
        albumName: "Vacation",
        thumbnail: "20000000-0000-4000-8000-000000000001",
        assets: [
            "20000000-0000-4000-8000-000000000001",
            "20000000-0000-4000-8000-000000000002",
            "20000000-0000-4000-8000-000000000003"
        ]
    )
    static let family = Album(
        id: "10000000-0000-4000-8000-000000000002",
        albumName: "Family",
        thumbnail: "20000000-0000-4000-8000-000000000004",
        assets: [
            "20000000-0000-4000-8000-000000000004",
            "20000000-0000-4000-8000-000000000005"
        ]
    )

    static func reset() throws {
        _ = try send("POST", "/__test__/reset")
    }

    /// While held, the app can only show what it has cached.
    static func hold() throws {
        _ = try send("POST", "/__test__/hold")
    }

    static func release() throws {
        _ = try send("POST", "/__test__/release")
    }

    /// Newer than every album already there, so the app lists it first.
    @discardableResult
    static func addAlbum(named name: String) throws -> Album {
        let data = try send("POST", "/__test__/albums", body: ["albumName": name])
        return try JSONDecoder().decode(Album.self, from: data)
    }

    static func renameAlbum(_ album: Album, to name: String) throws {
        _ = try send("PATCH", "/__test__/albums/\(album.id)", body: ["albumName": name])
    }

    static func setCover(of album: Album, to assetID: String) throws {
        _ = try send("PATCH", "/__test__/albums/\(album.id)", body: ["thumbnail": assetID])
    }

    static func setAssets(of album: Album, to assetIDs: [String]) throws {
        _ = try send("PATCH", "/__test__/albums/\(album.id)", body: ["assets": assetIDs])
    }

    static func removeAlbum(_ album: Album) throws {
        _ = try send("DELETE", "/__test__/albums/\(album.id)")
    }

    private struct RequestFailed: Error, CustomStringConvertible {
        let description: String
    }

    private static func send(
        _ method: String,
        _ path: String,
        body: [String: Any]? = nil
    ) throws -> Data {
        guard let url = URL(string: baseURL + path) else {
            throw RequestFailed(description: "bad mock server URL: \(baseURL + path)")
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        // The tests are synchronous, so block until the mock answers.
        var result: Result<Data, Error> = .failure(
            RequestFailed(description: "\(method) \(path): no answer from the mock server")
        )
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let error {
                result = .failure(RequestFailed(
                    description: "\(method) \(path): \(error.localizedDescription) "
                        + "— is the mock server running at \(baseURL)?"
                ))
            } else if !(200 ..< 300).contains(status) {
                result = .failure(RequestFailed(description: "\(method) \(path): HTTP \(status)"))
            } else {
                result = .success(data ?? Data())
            }
            done.signal()
        }.resume()
        done.wait()
        return try result.get()
    }
}

// MARK: - Remote and focus

extension XCUIRemote {
    /// Pauses between presses so the focus engine keeps up.
    func press(_ button: XCUIRemote.Button, times: Int) {
        for _ in 0 ..< times {
            press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
    }
}

extension XCUIElement {
    func waitForFocus(timeout: TimeInterval = 10) -> Bool {
        waitUntil(timeout: timeout) { self.exists && self.hasFocus }
    }

    func waitForDisappearance(timeout: TimeInterval = 10) -> Bool {
        waitUntil(timeout: timeout) { !self.exists }
    }
}

func waitUntil(timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() {
            return true
        }
        Thread.sleep(forTimeInterval: 0.2)
    }
    return condition()
}

// MARK: - Thumbnail grids

struct GridCell: Equatable, CustomStringConvertible {
    /// From the thumbnail's accessibility identifier; empty while nothing is loaded.
    let shownAssetID: String
    /// `nil` in the asset grid.
    let title: String?
    let isFocused: Bool

    var description: String {
        "\(title ?? "-") [\(shownAssetID.isEmpty ? "no image" : shownAssetID)]"
            + (isFocused ? " (focused)" : "")
    }
}

extension XCUIApplication {
    /// Read from a single snapshot, so the cells describe the same moment.
    @MainActor
    func gridCells() -> [GridCell] {
        guard let root = try? snapshot() else { return [] }
        var all: [XCUIElementSnapshot] = []
        var queue: [XCUIElementSnapshot] = [root]
        while let element = queue.popLast() {
            all.append(element)
            queue.append(contentsOf: element.children)
        }

        let prefix = "thumbnail:"
        let thumbnails = all
            .filter { $0.identifier.hasPrefix(prefix) }
            // The focused cell is drawn slightly larger around its centre, so order by centres.
            .sorted { lhs, rhs in
                if abs(lhs.frame.midY - rhs.frame.midY) > 20 {
                    return lhs.frame.midY < rhs.frame.midY
                }
                return lhs.frame.midX < rhs.frame.midX
            }
        let texts = all.filter { $0.elementType == .staticText }

        return thumbnails.enumerated().map { index, thumbnail in
            // The nearest text below this thumbnail and above the next row.
            let nextRowY = thumbnails[(index + 1)...]
                .first { $0.frame.midY - thumbnail.frame.midY > 20 }?.frame.midY ?? .infinity
            let title = texts
                .filter { text in
                    (thumbnail.frame.minX ... thumbnail.frame.maxX).contains(text.frame.midX)
                        && text.frame.midY > thumbnail.frame.midY
                        && text.frame.midY < nextRowY
                }
                .min { $0.frame.midY < $1.frame.midY }
            return GridCell(
                shownAssetID: String(thumbnail.identifier.dropFirst(prefix.count)),
                title: title?.label,
                isFocused: thumbnail.hasFocus
            )
        }
    }
}

extension XCTestCase {
    @MainActor
    func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
