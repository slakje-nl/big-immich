//
//  SettingsUITests.swift
//  BigImmichUITests
//
//  First boot and the full-page Settings screen, driven with the remote: what an
//  unconfigured and a configured app show, how the sidebar switches categories, and the
//  two-stage Menu button (detail pane -> sidebar -> back to Albums).
//
//  Needs the mock server (`just e2e`) for the tests of a configured app. Credentials are
//  seeded with launch arguments rather than typed on the tvOS keyboard; typing them is
//  covered by SlideshowJourneyUITests.
//

import XCTest

final class SettingsUITests: XCTestCase {
    private let remote = XCUIRemote.shared

    override func setUpWithError() throws {
        continueAfterFailure = false
        try MockImmich.reset()
    }

    // MARK: - First boot

    @MainActor
    func testFirstBootShowsTheWelcomeTextInsteadOfAlbums() {
        let app = AppLauncher.launchUnconfigured()

        XCTAssertTrue(app.staticTexts["Welcome to Big Immich!"].waitForExistence(timeout: 20))
        XCTAssertTrue(
            app.staticTexts["In order to do that, go to the Settings page and fill in Immich credentials."]
                .exists
        )
        XCTAssertTrue(app.gridCells().isEmpty, "no album should be listed before setup")
    }

    @MainActor
    func testFirstBootSettingsHaveEmptyFieldsAndReportMissingConfiguration() {
        let app = AppLauncher.launchUnconfigured()
        XCTAssertTrue(app.staticTexts["Welcome to Big Immich!"].waitForExistence(timeout: 20))

        openSettings(in: app)

        XCTAssertTrue(app.staticTexts["Caution: missing configuration"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["Connection to Immich works!"].exists)
        // An empty field reports its placeholder as its value.
        let urlField = app.textFields["immichURLField"]
        XCTAssertTrue(urlField.exists)
        XCTAssertEqual(urlField.value as? String, urlField.placeholderValue)
        XCTAssertTrue(app.secureTextFields["apiKeyField"].exists)
    }

    // MARK: - Configured app

    @MainActor
    func testConfiguredAppShowsItsServerAndAWorkingConnection() {
        let app = AppLauncher.launchConfigured(caches: .empty)
        XCTAssertTrue(app.staticTexts["Vacation"].waitForExistence(timeout: 20))

        openSettings(in: app)

        XCTAssertTrue(app.staticTexts["Connection to Immich works!"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.textFields["immichURLField"].value as? String, MockImmich.baseURL)
        XCTAssertTrue(app.staticTexts["API key (recommended)"].exists)
        XCTAssertTrue(app.secureTextFields["apiKeyField"].exists)
        XCTAssertFalse(app.staticTexts["Caution: missing configuration"].exists)
    }

    @MainActor
    func testUnreachableServerIsReportedAsAnError() {
        // Nothing listens on this port.
        let app = AppLauncher.launchConfigured(caches: .empty, serverURL: "http://127.0.0.1:9")

        openSettings(in: app)

        let error = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Error: '"))
        XCTAssertTrue(error.firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["Connection to Immich works!"].exists)
    }

    // MARK: - Sidebar

    @MainActor
    func testSidebarSwitchesCategoriesWithUpAndDown() {
        let app = AppLauncher.launchConfigured(caches: .empty)
        XCTAssertTrue(app.staticTexts["Vacation"].waitForExistence(timeout: 20))
        openSettings(in: app)

        // Settings opens on Connection; one text that only that category's page has, each.
        let connection = app.staticTexts["Immich URL"]
        XCTAssertTrue(connection.waitForExistence(timeout: 10))

        let pagesBelow = [
            "Direction", // Slideshow
            "Play / pause", // Controls
            "Cache size", // Performance
            "Recent errors captured on this device", // Diagnostics
            "Project website" // About
        ]
        for page in pagesBelow {
            remote.press(.down)
            XCTAssertTrue(
                app.staticTexts[page].waitForExistence(timeout: 10),
                "Down in the sidebar should open the page with \(page)"
            )
        }
        XCTAssertFalse(connection.exists)

        // Down on the last category stays there; Up walks back.
        remote.press(.down)
        remote.press(.up)
        XCTAssertTrue(
            app.staticTexts["Recent errors captured on this device"].waitForExistence(timeout: 10),
            "Up from About should open Diagnostics"
        )
        XCTAssertFalse(app.staticTexts["Project website"].exists)
    }

    // MARK: - Leaving

    @MainActor
    func testMenuGoesFromDetailToSidebarAndThenBackToAlbums() {
        let app = AppLauncher.launchConfigured(caches: .empty)
        XCTAssertTrue(app.staticTexts["Vacation"].waitForExistence(timeout: 20))
        openSettings(in: app)
        let backHint = app.staticTexts["Back to leave"]

        // Into the detail pane: one of the Connection controls takes focus.
        XCTAssertFalse(detailPaneHasFocus(in: app), "Settings should open on the sidebar")
        remote.press(.right)
        XCTAssertTrue(
            waitUntil { detailPaneHasFocus(in: app) },
            "Right should move focus from the sidebar into the detail pane"
        )

        // First Menu: back to the sidebar, still in Settings.
        remote.press(.menu)
        XCTAssertTrue(
            waitUntil { !detailPaneHasFocus(in: app) },
            "Menu in the detail pane should give focus back to the sidebar"
        )
        XCTAssertTrue(backHint.exists, "the first Menu must not leave Settings")
        // The sidebar really has focus: Down changes the category.
        remote.press(.down)
        XCTAssertTrue(app.staticTexts["Direction"].waitForExistence(timeout: 10))

        // Second Menu: out of Settings, back on the albums.
        remote.press(.menu)
        XCTAssertTrue(backHint.waitForDisappearance(), "Menu on the sidebar should leave Settings")
        XCTAssertTrue(app.staticTexts["Vacation"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Albums"].isSelected)
    }

    @MainActor
    func testMenuOnTheSidebarLeavesSettingsAtOnce() {
        let app = AppLauncher.launchConfigured(caches: .empty)
        XCTAssertTrue(app.staticTexts["Vacation"].waitForExistence(timeout: 20))
        openSettings(in: app)

        remote.press(.menu)

        XCTAssertTrue(app.staticTexts["Back to leave"].waitForDisappearance())
        XCTAssertTrue(app.staticTexts["Vacation"].waitForExistence(timeout: 20))
        XCTAssertTrue(
            waitUntil { app.gridCells().first?.isFocused == true },
            "back on the albums, the first album should have focus"
        )
    }

    // MARK: - Steps

    /// Goes up to the tab bar and right to its last segment, Settings, which opens the
    /// full-page Settings screen with its sidebar focused.
    @MainActor
    private func openSettings(in app: XCUIApplication) {
        let albumsTab = app.buttons["Albums"]
        let backHint = app.staticTexts["Back to leave"]
        XCTAssertTrue(albumsTab.waitForExistence(timeout: 20), "the tab bar is not on screen")

        for _ in 0 ..< 4 where !albumsTab.hasFocus {
            remote.press(.up)
            _ = albumsTab.waitForFocus(timeout: 2)
        }
        XCTAssertTrue(albumsTab.hasFocus, "could not move focus up to the tab bar")

        remote.press(.right)
        XCTAssertTrue(backHint.waitForExistence(timeout: 10), "Settings did not open")
    }

    /// Whether focus is on one of the Connection page's controls (the auth method menu or
    /// a text field), i.e. in the detail pane rather than on the sidebar.
    @MainActor
    private func detailPaneHasFocus(in app: XCUIApplication) -> Bool {
        let focused = NSPredicate(format: "hasFocus == true")
        return [app.buttons, app.textFields, app.secureTextFields]
            .contains { $0.matching(focused).count > 0 }
    }
}
