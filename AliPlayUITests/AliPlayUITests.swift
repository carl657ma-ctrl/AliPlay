import XCTest

/// Automated UI verification & screenshot capture suite exercising every control
/// in AliPlay's Promised-Controls Ledger across Light/Dark, Portrait/Landscape,
/// Dark/Bright-White/Busy video frames, Arabic RTL, Largest Dynamic Type (AX5), and iPad.
@MainActor
final class AliPlayUITests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: - 1. Empty Home (Light & Dark)

    func test01_HomeEmptyLightAndDark() {
        let app = launchApp(arguments: ["-AliPlayAppearance", "light"])
        XCTAssertTrue(app.buttons["home.openVideoButton"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["home.openFolderButton"].exists)
        XCTAssertTrue(app.buttons["home.settingsButton"].exists)
        XCTAssertTrue(app.buttons["home.defaultTipLearnMoreButton"].exists)
        XCTAssertTrue(app.buttons["home.dismissDefaultTipButton"].exists)
        captureScreenshot("01_home_empty_light")

        // Exercise dismissing the first-run tip
        app.buttons["home.dismissDefaultTipButton"].tap()
        XCTAssertFalse(app.buttons["home.defaultTipLearnMoreButton"].waitForExistence(timeout: 2))
        app.terminate()

        let darkApp = launchApp(arguments: ["-AliPlayAppearance", "dark"])
        XCTAssertTrue(darkApp.buttons["home.openVideoButton"].waitForExistence(timeout: 12))
        captureScreenshot("02_home_empty_dark")
        darkApp.terminate()
    }

    // MARK: - 2. Populated Home (16:9 Cards, Search, Sort, Grid/List, Context Menu)

    func test02_HomePopulatedSearchSortAndLayout() {
        let app = launchApp(arguments: ["-AliPlaySeedPopulated", "-AliPlayAppearance", "light"])
        XCTAssertTrue(app.buttons["home.sortMenuButton"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["home.openVideoButton"].exists)
        XCTAssertTrue(app.buttons["home.openFolderButton"].exists)
        // Dismiss tip so Recents grid fills screen cleanly for inspection
        if app.buttons["home.dismissDefaultTipButton"].exists {
            app.buttons["home.dismissDefaultTipButton"].tap()
        }
        sleep(1)
        captureScreenshot("03_home_populated_grid_light")

        // Exercise Sort & List layout switch
        app.buttons["home.sortMenuButton"].tap()
        let listOption = app.buttons["List"]
        if listOption.waitForExistence(timeout: 4) {
            listOption.tap()
            sleep(1)
            captureScreenshot("05_home_populated_list")
        }

        // Exercise Search bar
        let searchField = app.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 4) {
            searchField.tap()
            searchField.typeText("Desert")
            sleep(1)
            XCTAssertTrue(app.staticTexts["Desert Horizon"].waitForExistence(timeout: 4))
        }
        app.terminate()

        let darkApp = launchApp(arguments: ["-AliPlaySeedPopulated", "-AliPlayAppearance", "dark"])
        XCTAssertTrue(darkApp.buttons["home.sortMenuButton"].waitForExistence(timeout: 30))
        if darkApp.buttons["home.dismissDefaultTipButton"].exists {
            darkApp.buttons["home.dismissDefaultTipButton"].tap()
        }
        sleep(1)
        captureScreenshot("04_home_populated_grid_dark")
        darkApp.terminate()
    }

    // MARK: - 3. Settings (Strictly 6 Items), Default Player Guide, About & Licenses

    func test03_SettingsDefaultGuideAboutAndLicenses() {
        let app = launchApp(arguments: ["-AliPlayAppearance", "light"])
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 12))
        app.buttons["home.settingsButton"].tap()

        XCTAssertTrue(app.switches["settings.resumePlaybackToggle"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.switches["settings.autoplayNextToggle"].exists)
        XCTAssertTrue(app.switches["settings.backgroundAudioToggle"].exists)
        XCTAssertTrue(app.buttons["settings.clearHistoryButton"].exists)
        XCTAssertTrue(app.buttons["settings.defaultPlayerLink"].exists)
        XCTAssertTrue(app.buttons["settings.aboutLink"].exists)
        XCTAssertTrue(app.buttons["settings.licensesLink"].exists)
        captureScreenshot("06_settings")

        // Exercise toggles
        app.switches["settings.resumePlaybackToggle"].tap()
        app.switches["settings.resumePlaybackToggle"].tap()

        // Navigate to Set as Default Player Guide
        app.buttons["settings.defaultPlayerLink"].tap()
        let guideNavBar = app.navigationBars["Set as Default Player"]
        XCTAssertTrue(guideNavBar.waitForExistence(timeout: 6))
        sleep(1)
        captureScreenshot("07_default_player_guide")
        guideNavBar.buttons.element(boundBy: 0).tap()

        // Navigate to About
        XCTAssertTrue(app.buttons["settings.aboutLink"].waitForExistence(timeout: 6))
        app.buttons["settings.aboutLink"].tap()
        let aboutNavBar = app.navigationBars["About AliPlay"]
        XCTAssertTrue(aboutNavBar.waitForExistence(timeout: 6))
        sleep(1)
        captureScreenshot("08_about")
        aboutNavBar.buttons.element(boundBy: 0).tap()

        // Navigate to Licenses
        XCTAssertTrue(app.buttons["settings.licensesLink"].waitForExistence(timeout: 6))
        app.buttons["settings.licensesLink"].tap()
        XCTAssertTrue(app.navigationBars["Licenses"].waitForExistence(timeout: 6))
        sleep(1)
        captureScreenshot("09_licenses")
        app.terminate()
    }

    // MARK: - 4. Player Controls over Dark, Bright Pure-White, Busy Landscape, Locked & Track Sheet

    func test04_PlayerControlsDarkBrightBusyLandscapeAndLock() {
        // 4A. Dark Cinema Frame + Track Sheet + Lock/Unlock
        let darkPlayer = launchApp(arguments: ["-AliPlayAutoOpen", "dark"])
        ensurePlayerHUDVisible(in: darkPlayer)
        // Pause so HUD stays pinned while exercising every control
        darkPlayer.buttons["player.playPauseButton"].tap()
        sleep(1)

        XCTAssertTrue(darkPlayer.buttons["player.closeButton"].exists)
        XCTAssertTrue(darkPlayer.staticTexts["player.titleLabel"].exists)
        XCTAssertTrue(darkPlayer.buttons["player.tracksButton"].exists)
        XCTAssertTrue(darkPlayer.buttons["player.moreMenuButton"].exists)
        XCTAssertTrue(darkPlayer.buttons["player.skipBackwardButton"].exists)
        XCTAssertTrue(darkPlayer.buttons["player.skipForwardButton"].exists)
        XCTAssertTrue(darkPlayer.descendants(matching: .any)["player.scrubber"].exists)
        XCTAssertTrue(darkPlayer.staticTexts["player.elapsedTime"].exists)
        XCTAssertTrue(darkPlayer.staticTexts["player.remainingTime"].exists)
        XCTAssertTrue(darkPlayer.buttons["player.speedButton"].exists)
        XCTAssertTrue(darkPlayer.buttons["player.aspectButton"].exists)
        XCTAssertTrue(darkPlayer.buttons["player.lockButton"].exists)
        XCTAssertTrue(darkPlayer.buttons["player.rotateButton"].exists)
        captureScreenshot("10_player_portrait_dark")

        // Exercise Aspect mode cycle & Skip controls
        darkPlayer.buttons["player.aspectButton"].tap()
        darkPlayer.buttons["player.skipForwardButton"].tap()
        darkPlayer.buttons["player.skipBackwardButton"].tap()

        // Exercise Track Selection Sheet (Audio, Subtitles, Chapters, Speed)
        darkPlayer.buttons["player.tracksButton"].tap()
        XCTAssertTrue(darkPlayer.buttons["tracks.subtitlesOff"].waitForExistence(timeout: 8))
        XCTAssertTrue(darkPlayer.buttons["tracks.addExternalSubtitleButton"].exists)
        captureScreenshot("11_player_track_sheet")
        let doneButton = darkPlayer.buttons["tracks.doneButton"].exists
            ? darkPlayer.buttons["tracks.doneButton"]
            : darkPlayer.navigationBars.buttons["Done"].firstMatch
        XCTAssertTrue(doneButton.waitForExistence(timeout: 4))
        doneButton.tap()

        // Exercise More -> Media Info Inspector Sheet
        ensurePlayerHUDVisible(in: darkPlayer)
        darkPlayer.buttons["player.moreMenuButton"].tap()
        let infoMenuButton = darkPlayer.buttons["Media Info"]
        if infoMenuButton.waitForExistence(timeout: 4) {
            infoMenuButton.tap()
            let inspectorDone = darkPlayer.buttons["inspector.doneButton"].exists
                ? darkPlayer.buttons["inspector.doneButton"]
                : darkPlayer.navigationBars.buttons["Done"].firstMatch
            XCTAssertTrue(inspectorDone.waitForExistence(timeout: 6))
            inspectorDone.tap()
        }

        // Exercise Lock Controls -> Unlock Pill
        ensurePlayerHUDVisible(in: darkPlayer)
        darkPlayer.buttons["player.lockButton"].tap()
        if !darkPlayer.buttons["player.unlockButton"].waitForExistence(timeout: 4) {
            darkPlayer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(darkPlayer.buttons["player.unlockButton"].waitForExistence(timeout: 6))
        captureScreenshot("12_player_locked_unlock")
        darkPlayer.buttons["player.unlockButton"].tap()
        XCTAssertTrue(darkPlayer.buttons["player.closeButton"].waitForExistence(timeout: 8))
        darkPlayer.terminate()

        // 4B. Pure Bright White Frame Contrast Verification
        let brightPlayer = launchApp(arguments: ["-AliPlayAutoOpen", "bright"])
        ensurePlayerHUDVisible(in: brightPlayer)
        brightPlayer.buttons["player.playPauseButton"].tap()
        sleep(1)
        captureScreenshot("13_player_bright_white")
        brightPlayer.terminate()

        // 4C. Landscape + Busy High-Frequency Color Bars + Playlist Prev/Next
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let playlistPlayer = launchApp(arguments: ["-AliPlayAutoOpen", "playlist"])
        ensurePlayerHUDVisible(in: playlistPlayer)
        playlistPlayer.buttons["player.playPauseButton"].tap()
        sleep(1)
        XCTAssertTrue(playlistPlayer.buttons["player.previousTrackButton"].exists)
        XCTAssertTrue(playlistPlayer.buttons["player.nextTrackButton"].exists)
        captureScreenshot("14_player_landscape_busy_playlist")
        playlistPlayer.terminate()
    }

    // MARK: - 5. Arabic RTL Layout Verification

    func test05_ArabicRTLLayout() {
        let arabicArgs = [
            "-AppleLanguages", "(ar)",
            "-AppleLocale", "ar_IQ",
            "-AliPlaySeedPopulated",
            "-AliPlayAppearance", "light",
        ]
        let app = launchApp(arguments: arabicArgs)
        XCTAssertTrue(app.buttons["home.sortMenuButton"].waitForExistence(timeout: 30))
        sleep(1)
        captureScreenshot("15_arabic_rtl_home")

        app.buttons["home.settingsButton"].tap()
        XCTAssertTrue(app.switches["settings.resumePlaybackToggle"].waitForExistence(timeout: 8))
        captureScreenshot("16_arabic_rtl_settings")
        app.terminate()

        let playerApp = launchApp(arguments: [
            "-AppleLanguages", "(ar)",
            "-AppleLocale", "ar_IQ",
            "-AliPlayAutoOpen", "dark",
        ])
        ensurePlayerHUDVisible(in: playerApp)
        playerApp.buttons["player.playPauseButton"].tap()
        sleep(1)
        captureScreenshot("17_arabic_rtl_player")
        playerApp.terminate()
    }

    // MARK: - 6. Largest Dynamic Type (AX5)

    func test06_DynamicTypeAX5() {
        let ax5Args = [
            "-AliPlayDynamicType", "ax5",
            "-AliPlaySeedPopulated",
            "-AliPlayAppearance", "light",
        ]
        let app = launchApp(arguments: ax5Args)
        XCTAssertTrue(app.buttons["home.sortMenuButton"].waitForExistence(timeout: 30))
        sleep(1)
        captureScreenshot("18_ax5_home")

        app.buttons["home.settingsButton"].tap()
        XCTAssertTrue(app.switches["settings.resumePlaybackToggle"].waitForExistence(timeout: 8))
        captureScreenshot("19_ax5_settings")
        app.terminate()
    }

    // MARK: - 7. iPad Layout (Run on iPad Simulator Job)

    func test07_iPadLayout() {
        let app = launchApp(arguments: ["-AliPlaySeedPopulated", "-AliPlayAppearance", "dark"])
        XCTAssertTrue(app.buttons["home.sortMenuButton"].waitForExistence(timeout: 30))
        if app.buttons["home.dismissDefaultTipButton"].exists {
            app.buttons["home.dismissDefaultTipButton"].tap()
        }
        sleep(1)
        captureScreenshot("20_ipad_home")
        app.terminate()

        let playerApp = launchApp(arguments: ["-AliPlayAutoOpen", "playlist"])
        ensurePlayerHUDVisible(in: playerApp)
        playerApp.buttons["player.playPauseButton"].tap()
        sleep(1)
        captureScreenshot("21_ipad_player")
        playerApp.terminate()
    }


    // MARK: - 8. Open Video / Open Folder Keep Working After Returning From Player (regression)

    func test08_OpenButtonsPresentPickerRepeatedlyAfterPlayer() {
        let app = launchApp(arguments: ["-AliPlayAutoOpen", "dark"])
        ensurePlayerHUDVisible(in: app)
        app.buttons["player.playPauseButton"].tap()
        XCTAssertTrue(app.buttons["player.closeButton"].waitForExistence(timeout: 8))
        app.buttons["player.closeButton"].tap()

        XCTAssertTrue(app.buttons["home.openVideoButton"].waitForExistence(timeout: 12))
        for (index, buttonID) in ["home.openVideoButton", "home.openFolderButton", "home.openVideoButton"].enumerated() {
            app.buttons[buttonID].tap()
            // The document picker is a remote Files UI: detect it by any of its
            // stable landmarks rather than one exact Cancel label.
            let cancelButton = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Cancel")).firstMatch
            let pickerLandmark = app.staticTexts.matching(
                NSPredicate(format: "label IN %@", ["Recents", "Browse", "Locations", "On My iPhone"])
            ).firstMatch
            let pickerAppeared = cancelButton.waitForExistence(timeout: 10)
                || pickerLandmark.waitForExistence(timeout: 5)
            captureScreenshot("22_picker_presentation_\(index)")
            XCTAssertTrue(pickerAppeared, "File picker did not appear after tapping \(buttonID)")
            if cancelButton.exists {
                cancelButton.tap()
            } else {
                app.swipeDown(velocity: .fast)
            }
            XCTAssertTrue(app.buttons["home.openVideoButton"].waitForExistence(timeout: 10))
        }
        captureScreenshot("22_home_after_player_picker_repeat")
        app.terminate()
    }

    // MARK: - Helpers

    private func ensurePlayerHUDVisible(in app: XCUIApplication) {
        // HUD auto-hides after 3s and simulator launches can be slow: retry the
        // centre tap a few times instead of failing on one missed window.
        for _ in 0..<4 {
            if app.buttons["player.playPauseButton"].waitForExistence(timeout: 15) {
                return
            }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        captureScreenshot("99_hud_not_visible")
        XCTAssertTrue(app.buttons["player.playPauseButton"].waitForExistence(timeout: 10))
    }

    private func launchApp(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AliPlayUITestMode"] + arguments
        app.launch()
        return app
    }

    private func captureScreenshot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
