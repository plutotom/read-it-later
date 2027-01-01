import XCTest

final class ReadingUITests: XCTestCase {
    @MainActor func testOfflineReaderMedia() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-ui-test-library", "--ui-testing-reader-media"]
        app.launch()
        let sample = app.staticTexts["Reader media sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 15))
        sample.tap()
        XCTAssertTrue(app.textViews["articleText"].waitForExistence(timeout: 10))

        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        capture("Offline code and table")
        let copy = app.buttons["Copy code"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        copy.tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 5))
        let table = app.buttons["View table"]
        if !table.isHittable { app.swipeUp() }
        table.tap()
        XCTAssertTrue(app.staticTexts["6 × 7"].waitForExistence(timeout: 5))
        capture("Table detail")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.textViews["articleText"].waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssertTrue(app.buttons["Play video · Online"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Play audio · Online"].exists)
        capture("Media controls")
    }

    @MainActor func testLiveLibrarySyncWithBackendOutageAndRestart() throws {
        guard ProcessInfo.processInfo.environment["NATIVE_SYNC_LIVE_TEST"] == "1" else { throw XCTSkip("Requires isolated sync backend/proxy fixtures on ports 4115–4117") }
        try setFixtureBackendOffline(false)
        defer { try? setFixtureBackendOffline(false) }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth-live", "--ui-testing-sync-live", "--reset-ui-test-library"]
        app.launch()
        XCTAssertTrue(app.textFields["authEmail"].waitForExistence(timeout: 15))
        app.textFields["authEmail"].tap(); app.textFields["authEmail"].typeText("native-sync@example.invalid")
        app.secureTextFields["authPassword"].tap(); app.secureTextFields["authPassword"].typeText("isolated-sync-password-123")
        app.buttons["authSignIn"].tap()
        XCTAssertTrue(app.staticTexts["A shared web article"].waitForExistence(timeout: 30))
        app.staticTexts["A shared web article"].tap()
        XCTAssertTrue(app.textViews["articleText"].waitForExistence(timeout: 10))
        app.buttons["Paper Drive"].tap()
        XCTAssertTrue(app.navigationBars["Paper Drive"].waitForExistence(timeout: 5))
        try setFixtureBackendOffline(true)
        app.terminate()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth-live", "--ui-testing-sync-live"]
        app.launch()
        XCTAssertTrue(app.staticTexts["A shared web article"].waitForExistence(timeout: 20))
        let libraryPicker = app.segmentedControls.firstMatch
        let pickerY = libraryPicker.frame.minY
        app.staticTexts["A shared web article"].tap()
        app.buttons["Reading options"].tap()
        app.buttons["Favorite"].tap()
        app.buttons["Paper Drive"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "waiting to sync")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(libraryPicker.frame.minY, pickerY, accuracy: 2, "Sync status must not shift the library picker")
        app.terminate()
        try setFixtureBackendOffline(false)
        app.launch()
        XCTAssertTrue(app.staticTexts["A shared web article"].waitForExistence(timeout: 20))
        app.staticTexts["A shared web article"].tap()
        app.buttons["Reading options"].tap()
        XCTAssertTrue(app.buttons["Remove from Favorites"].waitForExistence(timeout: 10))
        app.buttons["dismissReadingOptions"].tap()
        app.buttons["Paper Drive"].tap()
        app.buttons["Add article"].tap()
        let input = app.textFields["articleURLInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5)); input.tap()
        input.typeText("https://example.com/?from=paper-drive-sync-ui")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Example Domain"].waitForExistence(timeout: 50))
        for _ in 0..<3 where !app.buttons["Done"].exists {
            app.buttons["Settings"].tap()
            _ = app.buttons["Done"].waitForExistence(timeout: 3)
        }
        XCTAssertTrue(app.buttons["Done"].exists)
        let sync = app.buttons["syncNow"]
        for _ in 0..<3 where !sync.isHittable { app.swipeUp() }
        XCTAssertTrue(sync.waitForExistence(timeout: 5)); sync.tap()
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "Shared account library after outage and restart"; attachment.lifetime = .keepAlways; add(attachment)
        app.buttons["Done"].tap()
    }

    @MainActor func testLiveIndependentNotesAndHighlightSync() throws {
        guard ProcessInfo.processInfo.environment["NATIVE_ANNOTATIONS_LIVE_TEST"] == "1" else { throw XCTSkip("Requires the isolated annotation backend and synthetic fixtures") }
        try setFixtureBackendOffline(false)
        defer { try? setFixtureBackendOffline(false) }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth-live", "--ui-testing-sync-live", "--reset-ui-test-library"]
        app.launch()
        XCTAssertTrue(app.textFields["authEmail"].waitForExistence(timeout: 15))
        app.textFields["authEmail"].tap(); app.textFields["authEmail"].typeText("native-sync@example.invalid")
        app.secureTextFields["authPassword"].tap(); app.secureTextFields["authPassword"].typeText("isolated-sync-password-123")
        app.buttons["authSignIn"].tap()
        XCTAssertTrue(app.staticTexts["A shared web article"].waitForExistence(timeout: 30))
        app.staticTexts["A shared web article"].tap()
        XCTAssertTrue(app.textViews["articleText"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["showHighlights"].label, "Highlights (2)")
        app.buttons["showHighlights"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Saved quote")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        try setFixtureBackendOffline(true)
        app.buttons["Add a note"].tap()
        let editor = app.textViews["Article note"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5)); editor.tap(); editor.typeText("A native note saved offline")
        app.buttons["Save"].tap()
        app.terminate()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth-live", "--ui-testing-sync-live"]
        app.launch()
        XCTAssertTrue(app.staticTexts["A shared web article"].waitForExistence(timeout: 20))
        app.staticTexts["A shared web article"].tap()
        let edit = app.buttons["editNote-00000000-0000-4000-8000-000000000045"]
        for _ in 0..<5 where !edit.isHittable || edit.frame.maxY > app.frame.maxY - 100 { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(app.staticTexts["A native note saved offline"].waitForExistence(timeout: 5))
        XCTAssertTrue(edit.isHittable); edit.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5)); editor.tap()
        editor.typeText(" — edited on iOS")
        app.buttons["Save"].tap()
        let remove = app.buttons["deleteNote-00000000-0000-4000-8000-000000000044"]
        for _ in 0..<4 where !remove.isHittable || remove.frame.minY < 120 { app.scrollViews.firstMatch.swipeDown() }
        XCTAssertTrue(remove.isHittable); remove.tap()
        try setFixtureBackendOffline(false)
        app.buttons["Paper Drive"].tap()
        app.buttons["Settings"].tap()
        let sync = app.buttons["syncNow"]
        for _ in 0..<4 where !sync.isHittable { app.swipeUp() }
        XCTAssertTrue(sync.waitForExistence(timeout: 5)); sync.tap()
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5)); done.tap()
        app.staticTexts["A shared web article"].tap()
        for _ in 0..<4 where !app.staticTexts["A native note saved offline"].isHittable { app.swipeUp() }
        XCTAssertFalse(app.staticTexts["First web note"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Second web note", "edited on iOS")).firstMatch.exists)
        let capture = XCTAttachment(screenshot: app.screenshot()); capture.name = "Independent notes after offline restart and sync"; capture.lifetime = .keepAlways; add(capture)
    }

    private func setFixtureBackendOffline(_ offline: Bool) throws {
        let expectation = expectation(description: "fixture backend control")
        var request = URLRequest(url: URL(string: "http://127.0.0.1:4117/state")!)
        request.httpMethod = "POST"; request.httpBody = Data((offline ? "offline" : "online").utf8)
        URLSession.shared.dataTask(with: request) { _, response, error in
            XCTAssertNil(error); XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            expectation.fulfill()
        }.resume()
        wait(for: [expectation], timeout: 10)
    }

    @MainActor func testLivePasswordSessionRoundTrip() throws {
        guard ProcessInfo.processInfo.environment["NATIVE_AUTH_LIVE_TEST"] == "1" else { throw XCTSkip("Requires the isolated local auth fixture server on port 4115") }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth-live", "--reset-ui-test-library"]
        app.launch()
        XCTAssertTrue(app.textFields["authEmail"].waitForExistence(timeout: 15))
        app.textFields["authEmail"].tap(); app.textFields["authEmail"].typeText("native-live@example.invalid")
        app.secureTextFields["authPassword"].tap(); app.secureTextFields["authPassword"].typeText("isolated-fixture-password-123")
        app.buttons["authSignIn"].tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 20))
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["accountEmail"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["accountEmail"].label, "native-live@example.invalid")
        app.buttons["Done"].tap()
        app.terminate()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth-live"]
        app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 20))
        app.buttons["Settings"].tap()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Real password session restored from Keychain"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["accountSignOut"].tap()
        XCTAssertTrue(app.textFields["authEmail"].waitForExistence(timeout: 15))
    }

    @MainActor func testAccountLoginPersistenceOfflineAccessAndIsolation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth", "--reset-ui-test-library"]
        app.launch()
        XCTAssertTrue(app.textFields["authEmail"].waitForExistence(timeout: 10))
        func signIn(_ email: String, password: String = "fixture-password-123") {
            let field = app.textFields["authEmail"]
            field.tap(); field.press(forDuration: 1.1)
            field.typeText(email)
            app.secureTextFields["authPassword"].tap(); app.secureTextFields["authPassword"].typeText(password)
            app.buttons["authSignIn"].tap()
        }
        signIn("alice@example.invalid", password: "wrong")
        XCTAssertTrue(app.staticTexts["authError"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth"]
        app.launch()
        signIn("alice@example.invalid")
        XCTAssertTrue(app.staticTexts["Alice’s private article"].waitForExistence(timeout: 10))
        app.terminate()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth", "--ui-testing-auth-offline"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Alice’s private article"].waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["accountEmail"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["accountEmail"].label, "alice@example.invalid")
        app.buttons["accountSignOut"].tap()
        XCTAssertTrue(app.textFields["authEmail"].waitForExistence(timeout: 5))
        signIn("bob@example.invalid")
        XCTAssertTrue(app.navigationBars["Paper Drive"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Alice’s private article"].exists)
        app.buttons["Settings"].tap(); app.buttons["accountSignOut"].tap()
        XCTAssertTrue(app.textFields["authEmail"].waitForExistence(timeout: 5))
        signIn("alice@example.invalid")
        XCTAssertTrue(app.staticTexts["Alice’s private article"].waitForExistence(timeout: 10))
        app.terminate()
        app.launchArguments = ["--ui-testing", "--ui-testing-auth", "--ui-testing-auth-revoked"]
        app.launch()
        XCTAssertTrue(app.textFields["authEmail"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Alice’s private article"].exists)
    }

    @MainActor private func launchFreshApp(importSharedLinks: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-ui-test-library"]
        if importSharedLinks { app.launchArguments.append("--ui-testing-import-inbox") }
        app.launch()
        return app
    }

    @MainActor private func reopen(_ app: XCUIApplication) {
        app.terminate()
        app.launchArguments = ["--ui-testing"]
        app.launch()
    }

    @MainActor private func openStorage(_ app: XCUIApplication) {
        app.buttons["Settings"].tap()
        let storage = app.buttons["Manage storage"]
        // XCTest can consider a partially visible row hittable while its center is offscreen.
        for _ in 0..<5 where !storage.isHittable || storage.frame.midY > app.frame.maxY - 44 {
            app.swipeUp()
        }
        XCTAssertTrue(storage.waitForExistence(timeout: 5))
        storage.tap()
        XCTAssertTrue(app.navigationBars["Manage storage"].waitForExistence(timeout: 5))
    }

    @MainActor func testStorageLimitClearAndDownloadRemovalSurviveRestart() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-ui-test-library", "--ui-testing-storage"]
        app.launch()
        XCTAssertTrue(app.staticTexts["An offline test article"].waitForExistence(timeout: 15))
        openStorage(app)
        let picker = app.buttons["cacheLimit"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("200 MB"))
        XCTAssertFalse(app.staticTexts["cacheUsage"].label.contains("Zero"))
        picker.tap()
        app.buttons["500 MB"].tap()
        XCTAssertTrue(picker.label.contains("500 MB"))
        app.buttons["clearCache"].tap()
        XCTAssertTrue(app.staticTexts["Cache cleared. Downloaded text is still available offline."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["cacheUsage"].label.contains("Zero"))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Manage storage after clearing audio"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        reopen(app)
        let article = app.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 10))
        article.tap()
        XCTAssertTrue(app.textViews["articleText"].waitForExistence(timeout: 5))
        reopen(app)
        openStorage(app)
        XCTAssertTrue(app.buttons["cacheLimit"].label.contains("500 MB"))
        let remove = app.buttons["removeAllDownloads"]
        for _ in 0..<3 where !remove.isHittable { app.swipeUp() }
        remove.tap()
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.staticTexts["Cache and downloads removed. Your library and annotations are safe."].exists)
        remove.tap()
        app.buttons["Remove caches & downloads"].tap()
        XCTAssertTrue(app.staticTexts["Cache and downloads removed. Your library and annotations are safe."].waitForExistence(timeout: 5))
        reopen(app)
        XCTAssertTrue(article.waitForExistence(timeout: 10))
        article.tap()
        XCTAssertTrue(app.buttons["Download text"].waitForExistence(timeout: 5))
    }

    @MainActor func testLiveSpeechBackendPlayback() throws {
        guard ProcessInfo.processInfo.environment["NATIVE_SPEECH_LIVE_TEST"] == "1" else { throw XCTSkip("Live backend test is opt-in and needs a configured local server") }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-ui-test-library", "--ui-testing-server"]
        app.launch()
        XCTAssertTrue(app.staticTexts["An offline test article"].waitForExistence(timeout: 15))
        app.staticTexts["An offline test article"].tap()
        XCTAssertTrue(app.buttons["Listen"].waitForExistence(timeout: 15))
        app.buttons["Listen"].tap()
        XCTAssertTrue(app.buttons["expandPlayer"].waitForExistence(timeout: 10))
        app.buttons["expandPlayer"].tap()
        let status = app.staticTexts["playbackStatus"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Playing"), object: status)], timeout: 30), .completed)
        XCTAssertFalse(app.otherElements["playbackError"].exists)
        app.buttons["playerPlayPause"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Paused"), object: status)], timeout: 3), .completed)
        app.buttons["playbackVoice"].tap()
        XCTAssertTrue(app.buttons["Alicia · Speechify"].waitForExistence(timeout: 5))
        app.buttons["Alicia · Speechify"].tap()
        XCTAssertEqual(status.label, "Paused")
        app.buttons["playerPlayPause"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Playing"), object: status)], timeout: 30), .completed)
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "Live Speechify playback"; attachment.lifetime = .keepAlways; add(attachment)
        app.buttons["Done"].tap(); app.buttons["Close listening player"].tap()
    }

    @MainActor func testRealPCMRendererContinuesInBackgroundAndSeeks() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-ui-test-library", "--ui-testing-audio"]
        app.launch()
        XCTAssertTrue(app.staticTexts["An offline test article"].waitForExistence(timeout: 15))
        app.staticTexts["An offline test article"].tap()
        app.buttons["Listen"].tap()
        XCTAssertTrue(app.buttons["expandPlayer"].waitForExistence(timeout: 10))
        app.buttons["expandPlayer"].tap()
        let playing = app.staticTexts["playbackStatus"]
        XCTAssertTrue(NSPredicate(format: "label == %@", "Playing").evaluate(with: playing) || XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Playing"), object: playing)], timeout: 10) == .completed)
        // A live progress animation can keep XCTest waiting for the speed menu to idle.
        let toggle = app.buttons["playerPlayPause"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let paused = NSPredicate(format: "label == %@", "Paused")
        toggle.tap()
        guard XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: paused, object: playing)], timeout: 5) == .completed else {
            return XCTFail("Playback did not pause before opening the speed menu")
        }
        app.buttons["playbackSpeed"].tap()
        app.buttons["1.8×"].tap()
        toggle.tap()
        let fastElapsed = app.staticTexts["playbackElapsed"].label
        let advances = NSPredicate(format: "label != %@", fastElapsed)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advances, object: app.staticTexts["playbackElapsed"])], timeout: 5), .completed)
        app.buttons["playerPlayPause"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Paused"), object: playing)], timeout: 3), .completed, "Pause before background")
        app.buttons["playerPlayPause"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let before = app.staticTexts["playbackElapsed"].label
        XCUIDevice.shared.press(.home)
        // The audio session keeps its render clock running while the scene is inactive.
        let delay = expectation(description: "Background audio progresses")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { delay.fulfill() }
        wait(for: [delay], timeout: 5)
        app.activate()
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertNotEqual(app.staticTexts["playbackElapsed"].label, before)
        XCTAssertEqual(playing.label, "Playing")
        app.buttons["playerPlayPause"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Paused"), object: playing)], timeout: 3), .completed)
        app.sliders["playbackPosition"].adjust(toNormalizedSliderPosition: 0.65)
        XCTAssertTrue(app.buttons["Pause audio"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        app.buttons["Close listening player"].tap()
    }

    @MainActor func testRealPCMRendererFinishesAfterLateFinalPackets() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-ui-test-library", "--ui-testing-audio", "--ui-testing-audio-underrun"]
        app.launch()
        XCTAssertTrue(app.staticTexts["An offline test article"].waitForExistence(timeout: 15))
        app.staticTexts["An offline test article"].tap()
        app.buttons["Listen"].tap()
        XCTAssertTrue(app.buttons["expandPlayer"].waitForExistence(timeout: 5))
        app.buttons["expandPlayer"].tap()
        let status = app.staticTexts["playbackStatus"]
        let buffering = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Preparing this section…"), object: status
        )
        XCTAssertEqual(XCTWaiter.wait(for: [buffering], timeout: 4), .completed)
        let finished = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Finished"), object: status
        )
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 12), .completed)
    }

    @MainActor func testJumpToSpokenTextReturnsFromScrolledPositionWithoutResuming() throws {
        let app = launchLongReader()
        app.buttons["startListening"].tap()
        XCTAssertTrue(app.buttons["Pause preview"].waitForExistence(timeout: 5))
        app.buttons["Pause preview"].tap()
        for _ in 0..<3 { app.swipeUp() }
        let jump = app.buttons["jumpToSpokenText"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5))
        assertJumpIsAboveMiniPlayer(app)
        jump.tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 5), "Jump must put the spoken text onscreen even when contentOffset is nonzero")
        XCTAssertTrue(app.buttons["Play preview"].exists, "Following text must preserve paused playback")
        app.swipeUp()
        XCTAssertTrue(jump.waitForExistence(timeout: 5), "Scrolling away must restore the control")
        assertJumpIsAboveMiniPlayer(app)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Spoken text above mini player"
        attachment.lifetime = .keepAlways
        add(attachment)
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: center)
        XCTAssertTrue(app.navigationBars["Paper Drive"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["expandPlayer"].waitForExistence(timeout: 5), "The library must keep its mini player after leaving the reader")
        XCTAssertEqual(app.buttons.matching(identifier: "expandPlayer").count, 1)
        XCTAssertFalse(jump.exists)
        app.cells.containing(.staticText, identifier: "An offline test article").firstMatch.tap()
        XCTAssertTrue(app.buttons["expandPlayer"].waitForExistence(timeout: 5))
        app.buttons["expandPlayer"].tap()
        XCTAssertEqual(app.staticTexts["playbackStatus"].label, "Paused")
        app.buttons["Done"].tap()
    }

    @MainActor func testJumpToSpokenTextReturnsAfterFinishedPlaybackIsSeeked() throws {
        let app = launchLongReader()
        app.buttons["startListening"].tap()
        XCTAssertTrue(app.buttons["expandPlayer"].waitForExistence(timeout: 5))
        app.buttons["expandPlayer"].tap()
        let status = app.staticTexts["playbackStatus"]
        let position = app.sliders["playbackPosition"]
        func seekAndPause() {
            position.adjust(toNormalizedSliderPosition: 0.9)
            XCTAssertTrue(app.buttons["Pause preview"].waitForExistence(timeout: 5))
            app.buttons["playerPlayPause"].tap()
            XCTAssertEqual(status.label, "Paused")
            app.buttons["Done"].tap()
        }
        seekAndPause()
        let jump = app.buttons["jumpToSpokenText"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5))
        app.buttons["expandPlayer"].tap()
        position.adjust(toNormalizedSliderPosition: 1)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Finished"), object: status)], timeout: 10), .completed)
        app.buttons["Done"].tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 5))
        app.buttons["expandPlayer"].tap()
        seekAndPause()
        XCTAssertTrue(jump.waitForExistence(timeout: 5), "Finishing must not erase the cached offscreen direction needed after seeking")
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        app.cells.containing(.staticText, identifier: "An offline test article").firstMatch.tap()
        XCTAssertTrue(jump.waitForExistence(timeout: 5), "Reopening a paused article must restore the offscreen control")
        assertJumpIsAboveMiniPlayer(app)
        jump.tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 5))
    }

    @MainActor private func assertJumpIsAboveMiniPlayer(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let jump = app.buttons["jumpToSpokenText"]
        let controls = [app.buttons["expandPlayer"], app.buttons["Play preview"], app.buttons["Close listening player"]]
        XCTAssertEqual(app.buttons.matching(identifier: "expandPlayer").count, 1, file: file, line: line)
        XCTAssertTrue(jump.isHittable, file: file, line: line)
        for control in controls {
            XCTAssertTrue(control.isHittable, file: file, line: line)
            XCTAssertLessThanOrEqual(jump.frame.maxY + 8, control.frame.minY, "Spoken-text button must sit above every mini-player control", file: file, line: line)
        }
    }

    @MainActor private func launchLongReader() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-ui-test-library", "--ui-testing-long-article"]
        app.launch()
        let article = app.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        article.tap()
        return app
    }

    @MainActor func testSilentListeningPlayerAndParagraphAction() throws {
        // Keep enough playback after seeking to test collapsing the sheet before the article ends.
        let app = launchLongReader()
        let text = app.textViews["articleText"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).tap()
        let play = app.menuItems["Play from paragraph"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap()
        let expand = app.buttons["expandPlayer"]
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        let miniPlayerCenter = expand.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        miniPlayerCenter.press(forDuration: 0.05, thenDragTo: miniPlayerCenter.withOffset(CGVector(dx: 0, dy: -100)))
        XCTAssertTrue(app.staticTexts["Silent listening preview"].waitForExistence(timeout: 5))
        app.buttons["playerPlayPause"].tap()
        XCTAssertEqual(app.staticTexts["playbackStatus"].label, "Paused")
        app.buttons["playbackSpeed"].tap()
        app.buttons["1.5×"].tap()
        app.buttons["playbackVoice"].tap()
        app.buttons["Preview B"].tap()
        XCTAssertEqual(app.staticTexts["playbackStatus"].label, "Paused")
        app.buttons["sleepTimer"].tap()
        app.buttons["5 minutes"].tap()
        app.sliders["playbackPosition"].adjust(toNormalizedSliderPosition: 0.65)
        XCTAssertTrue(app.buttons["Pause preview"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Silent listening player"
        attachment.lifetime = .keepAlways
        add(attachment)
        let sheetHeader = app.navigationBars["Listening"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        sheetHeader.press(forDuration: 0.05, thenDragTo: sheetHeader.withOffset(CGVector(dx: 0, dy: 500)))
        XCTAssertTrue(app.navigationBars["Listening"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Pause preview"].waitForExistence(timeout: 5), "Collapsing the sheet must keep audio playing")
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        let miniPlayerTop = expand.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        miniPlayerTop.press(forDuration: 0.05, thenDragTo: miniPlayerTop.withOffset(CGVector(dx: 0, dy: 50)))
        XCTAssertTrue(expand.waitForNonExistence(timeout: 5))
    }

    @MainActor func testDeleteUndoInLibraryAndReaderKeepsLibraryInPlace() {
        let app = launchFreshApp()
        let article = app.cells.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        let picker = app.segmentedControls.firstMatch
        let pickerY = picker.frame.minY
        let undo = app.buttons["undoArticleDeletion"]
        let confirmDelete = app.buttons.matching(identifier: "confirmArticleDelete").firstMatch

        article.press(forDuration: 1)
        app.buttons["articleContextDelete"].tap()
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 5))
        confirmDelete.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Deleted"].exists)
        XCTAssertFalse(article.exists)
        XCTAssertEqual(picker.frame.minY, pickerY, accuracy: 2)
        undo.tap()
        XCTAssertTrue(article.waitForExistence(timeout: 5))

        article.tap()
        app.buttons["articleEndDelete"].tap()
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 5))
        confirmDelete.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Deleted"].exists)
        XCTAssertFalse(article.exists)
        XCTAssertEqual(picker.frame.minY, pickerY, accuracy: 2)
        undo.tap()
        XCTAssertTrue(article.waitForExistence(timeout: 5))
    }

    @MainActor func testArchiveUndoKeepsEarlierDeleteUndoAvailable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-ui-test-library", "--ui-testing-overlapping-undo"]
        app.launch()
        let first = app.cells.staticTexts["An offline test article"]
        let second = app.cells.staticTexts["Another offline test article"]
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        XCTAssertTrue(second.exists)

        first.press(forDuration: 0.7)
        app.buttons["articleContextDelete"].tap()
        app.buttons.matching(identifier: "confirmArticleDelete").firstMatch.tap()
        second.press(forDuration: 0.7)
        app.buttons["articleContextArchive"].tap()

        let undoArchive = app.buttons["undoArticleArchive"]
        let undoDelete = app.buttons["undoArticleDeletion"]
        XCTAssertTrue(undoArchive.waitForExistence(timeout: 3))
        XCTAssertTrue(undoDelete.isHittable)
        undoDelete.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        XCTAssertFalse(second.exists)
        undoArchive.tap()
        XCTAssertTrue(second.waitForExistence(timeout: 3))
    }

    @MainActor func testArticleContextMenuDeleteCanBeCancelled() throws {
        let app = launchFreshApp()
        let article = app.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        article.press(forDuration: 1)
        XCTAssertTrue(app.buttons["articleContextShare"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["articleContextCopyLink"].exists)
        let menu = XCTAttachment(screenshot: app.screenshot())
        menu.name = "Article context menu"
        menu.lifetime = .keepAlways
        add(menu)
        app.buttons["articleContextDelete"].tap()
        let cancel = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Cancel")).firstMatch
        if cancel.waitForExistence(timeout: 5) {
            cancel.tap()
        } else {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Delete article")).firstMatch.waitForExistence(timeout: 3))
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        }
        XCTAssertTrue(article.exists)
    }

    @MainActor func testOriginalWebsiteViewerTogglesFromReaderAndPausesPreview() throws {
        let app = launchFreshApp()
        let article = app.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        article.tap()
        XCTAssertTrue(app.textViews["articleText"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.webViews["originalWebsite"].exists)
        app.buttons["startListening"].tap()
        XCTAssertTrue(app.buttons["Pause preview"].waitForExistence(timeout: 5))
        app.buttons["Reading options"].tap()
        let web = app.buttons["Switch to Web view"]
        XCTAssertTrue(web.waitForExistence(timeout: 5))
        web.tap()
        if app.buttons["dismissWebViewTip"].waitForExistence(timeout: 3) {
            app.buttons["dismissWebViewTip"].tap()
        }
        XCTAssertTrue(app.webViews["originalWebsite"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["openOriginalWebsite"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["reloadOriginalWebsite"].exists)
        XCTAssertTrue(app.staticTexts["websiteHost"].exists)
        XCTAssertTrue(app.staticTexts["websiteTitle"].exists)
        XCTAssertTrue(app.buttons["Back in website"].exists)
        XCTAssertTrue(app.buttons["Forward in website"].exists)
        XCTAssertFalse(app.buttons["Forward in website"].isEnabled)
        XCTAssertTrue(app.buttons["Share website"].exists)
        app.buttons["reloadOriginalWebsite"].tap()
        XCTAssertFalse(app.textViews["articleText"].isHittable)
        XCTAssertFalse(app.buttons["startListening"].exists)
        XCTAssertFalse(app.buttons["Pause preview"].exists)
        app.buttons["Reading options"].tap()
        XCTAssertTrue(app.buttons["Switch to Reader view"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Larger text"].exists)
        app.buttons["Switch to Reader view"].tap()
        XCTAssertTrue(app.textViews["articleText"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.webViews["originalWebsite"].exists)
        XCTAssertTrue(app.buttons["Play preview"].waitForExistence(timeout: 5) || app.buttons["expandPlayer"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Reader restored after original website"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor func testOfflineReaderAndNote() throws {
        let app = launchFreshApp()
        let article = app.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        article.tap()
        let noteButton = app.buttons["Add a note"]
        XCTAssertTrue(noteButton.waitForExistence(timeout: 5))
        noteButton.tap()
        let editor = app.textViews["Article note"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("An offline note")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["An offline note"].waitForExistence(timeout: 5))
        app.buttons["Reading options"].tap()
        app.buttons["Favorite"].tap()
        app.buttons["Reading options"].tap()
        app.buttons["readerMenuArchive"].tap()
        reopen(app)
        app.segmentedControls.buttons["Archive"].tap()
        app.staticTexts["An offline test article"].tap()
        XCTAssertTrue(app.staticTexts["An offline note"].waitForExistence(timeout: 5))
        app.buttons["Reading options"].tap()
        XCTAssertTrue(app.buttons["Remove from Favorites"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["View original site"].waitForExistence(timeout: 5))
        let unarchive = app.buttons["readerMenuArchive"]
        XCTAssertTrue(unarchive.waitForExistence(timeout: 5))
        XCTAssertEqual(unarchive.label, "Back to Queue")
        unarchive.tap()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Offline reader with note"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor func testQueueTagsFindArchivedArticles() {
        let app = launchFreshApp()
        let article = app.cells.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        let libraryPicker = app.segmentedControls.firstMatch
        let pickerY = libraryPicker.frame.minY
        article.tap()
        app.buttons["Reading options"].tap()
        app.buttons["Edit tags"].tap()
        let tags = app.textFields["articleTags"]
        XCTAssertTrue(tags.waitForExistence(timeout: 5))
        tags.tap()
        tags.typeText("reference")
        app.buttons["Save"].tap()
        app.buttons["Reading options"].tap()
        app.buttons["readerMenuArchive"].tap()
        XCTAssertTrue(app.buttons["undoArticleArchive"].waitForExistence(timeout: 5))
        XCTAssertFalse(article.exists)
        XCTAssertEqual(libraryPicker.frame.minY, pickerY, accuracy: 2, "Undo must not shift the library picker")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("reference")
        XCTAssertTrue(article.waitForExistence(timeout: 5))
    }

    @MainActor func testSearchClearsFilterWhenLastSelectedTagIsRemoved() {
        let app = launchFreshApp()
        let article = app.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        let tagName = "reference"
        let tags = app.textFields["articleTags"]

        article.press(forDuration: 0.7)
        app.buttons["Edit tags"].tap()
        XCTAssertTrue(tags.waitForExistence(timeout: 5))
        tags.tap()
        tags.typeText(tagName)
        app.buttons["Save"].tap()
        app.searchFields.firstMatch.tap()

        let filter = app.buttons["articleTagFilter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.tap()
        app.buttons[tagName].tap()
        XCTAssertTrue(article.exists)

        article.press(forDuration: 0.7)
        app.buttons["Edit tags"].tap()
        XCTAssertTrue(tags.waitForExistence(timeout: 5))
        tags.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        tags.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: tagName.count))
        app.buttons["Save"].tap()
        XCTAssertTrue(filter.waitForNonExistence(timeout: 5))
        XCTAssertTrue(article.exists)
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("offline")
        XCTAssertTrue(article.exists)
    }

    @MainActor func testReadingOptionsOffersViewOriginalSite() throws {
        let app = launchFreshApp()
        let article = app.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        article.tap()
        XCTAssertTrue(app.buttons["startListening"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars.firstMatch.buttons.firstMatch.exists)
        XCTAssertTrue(app.buttons["Reading options"].waitForExistence(timeout: 5))
        app.buttons["Reading options"].tap()
        XCTAssertTrue(app.otherElements["readerOverflowMenu"].waitForExistence(timeout: 5) || app.buttons["View original site"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["View original site"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Archive"].exists)
        XCTAssertTrue(app.buttons["Delete article"].exists)
        XCTAssertTrue(app.buttons["Notes"].exists)
        XCTAssertTrue(app.buttons["Larger text"].exists)
        XCTAssertTrue(app.buttons["Share"].exists)
        XCTAssertTrue(app.buttons["Favorite"].exists)
        XCTAssertFalse(app.buttons["Summarize"].exists)
        XCTAssertFalse(app.buttons["Speed Read"].exists)
        XCTAssertTrue(app.buttons["Edit tags"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Reading options with View original site"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor func testSelectTextHighlightAndRemove() throws {
        let app = launchFreshApp()
        let article = app.staticTexts["An offline test article"]
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        article.tap()
        let reader = app.textViews["articleText"]
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        let firstWord = reader.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 12, dy: 10))
        firstWord.press(forDuration: 1.2)
        let highlightAction = app.menuItems["Highlight"]
        XCTAssertTrue(highlightAction.waitForExistence(timeout: 8))
        highlightAction.tap()
        let highlights = app.buttons["showHighlights"]
        XCTAssertTrue(highlights.waitForExistence(timeout: 5))
        XCTAssertEqual(highlights.label, "Highlights (1)")
        XCTAssertFalse(app.navigationBars["Highlight"].exists)
        firstWord.tap()
        let pink = app.buttons["highlightColor-pink"]
        XCTAssertTrue(pink.waitForExistence(timeout: 5))
        let nextColor = pink.isSelected ? "blue" : "pink"
        let swatch = app.buttons["highlightColor-" + nextColor]
        swatch.tap()
        XCTAssertTrue(swatch.isSelected)
        app.buttons["Use as default"].tap()
        app.buttons["Done"].tap()
        reopen(app)
        app.staticTexts["An offline test article"].tap()
        XCTAssertTrue(highlights.waitForExistence(timeout: 5))
        XCTAssertEqual(highlights.label, "Highlights (1)")
        highlights.tap()
        XCTAssertTrue(app.buttons["highlightColor"].label.contains(nextColor.capitalized))
        let remove = app.buttons["Remove highlight"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(app.staticTexts["No highlights yet"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertEqual(app.buttons["showHighlights"].label, "Highlights (0)")
        firstWord.press(forDuration: 1.2)
        XCTAssertTrue(highlightAction.waitForExistence(timeout: 8))
        highlightAction.tap()
        firstWord.tap()
        XCTAssertTrue(swatch.waitForExistence(timeout: 5))
        XCTAssertTrue(swatch.isSelected, "A new highlight should use the default saved before relaunch")
    }

    @MainActor func testDefaultSaveDestinationStartsAtTopAndPersistsYourChoice() {
        let app = launchFreshApp()
        let save = app.buttons["Add article"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.tap()
        let destination = app.buttons["articleSaveDestination"]
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        XCTAssertEqual(destination.value as? String, "Top of Queue")
        app.buttons["Cancel"].tap()

        app.buttons["Settings"].tap()
        let preference = app.buttons["defaultSaveDestination"]
        XCTAssertTrue(preference.waitForExistence(timeout: 5))
        preference.tap()
        app.buttons["Bottom of Queue"].tap()
        app.buttons["Done"].tap()

        reopen(app)
        save.tap()
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        XCTAssertEqual(destination.value as? String, "Bottom of Queue")
        app.buttons["Cancel"].tap()

        app.buttons["Settings"].tap()
        preference.tap()
        app.buttons["Top of Queue"].tap()
        app.buttons["Done"].tap()
    }

    @MainActor func testInvalidLinkKeepsDraftAndDuplicateKeepsOfflineText() throws {
        let app = launchFreshApp()
        app.buttons["Add article"].tap()
        let input = app.textFields["articleURLInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        let placeholder = XCTAttachment(screenshot: app.screenshot())
        placeholder.name = "Save link placeholder"
        placeholder.lifetime = .keepAlways
        add(placeholder)
        input.typeText("not a url")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.alerts["Could not save link"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        XCTAssertEqual(input.value as? String, "not a url")
        input.tap()
        input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "not a url".count))
        input.typeText("https://example.com/offline#section")
        app.buttons["Save"].tap()
        XCTAssertTrue(input.waitForNonExistence(timeout: 5))
        reopen(app)
        app.staticTexts["An offline test article"].tap()
        let reader = app.textViews["articleText"]
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        XCTAssertTrue((reader.value as? String)?.contains("This text is already stored on this device.") == true)
    }

    @MainActor func testPastedArticleSavesAndReopensOffline() {
        let app = launchFreshApp()
        app.buttons["Add article"].tap()
        app.segmentedControls.buttons["Text"].tap()
        let save = app.buttons["Save"]
        XCTAssertFalse(save.isEnabled)

        let body = app.textViews["pastedArticleBody"]
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        let text = "A short pasted article."
        body.tap()
        body.typeText(text)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(body.waitForNonExistence(timeout: 5))

        reopen(app)
        let title = app.staticTexts[text]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Pasted text"].exists)
        XCTAssertTrue(app.staticTexts["Estimated reading time: 1 minute"].exists)
        title.tap()
        let reader = app.textViews["articleText"]
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        XCTAssertTrue((reader.value as? String)?.contains(text) == true)
    }

    @MainActor func testDownloadAndReopenArticle() throws {
        let app = launchFreshApp()
        app.buttons["Add article"].tap()
        let input = app.textFields["articleURLInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("https://example.com/")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Example Domain"].waitForExistence(timeout: 50))
        reopen(app)
        app.staticTexts["Example Domain"].tap()
        let reader = app.textViews["articleText"]
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        XCTAssertTrue((reader.value as? String)?.contains("documentation") == true)
        XCTAssertFalse(app.buttons["Download text"].exists)
    }

    @MainActor func testSafariShareImportsLink() throws {
        let app = launchFreshApp(importSharedLinks: true)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        defer { safari.terminate() }
        safari.open(URL(string: "https://example.org/")!)
        let pageText = safari.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "documentation")).firstMatch
        XCTAssertTrue(pageText.waitForExistence(timeout: 40))
        let share = safari.buttons["Share"]
        // Safari's compact iOS 26 toolbar moves Share into the More menu.
        if !share.waitForExistence(timeout: 3), safari.buttons["MoreMenuButton"].exists {
            safari.buttons["MoreMenuButton"].tap()
        }
        XCTAssertTrue(share.waitForExistence(timeout: 20))
        share.tap()
        let extensionName = ProcessInfo.processInfo.environment["PAPER_DRIVE_SHARE_NAME"] ?? "Paper Drive"
        let extensionButton = safari.cells[extensionName]
        XCTAssertTrue(extensionButton.waitForExistence(timeout: 20))
        extensionButton.tap()
        let save = safari.buttons["shareSaveLink"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        safari.buttons["shareSaveLocation"].tap()
        safari.buttons["Archive"].tap()
        let tags = safari.textFields["shareTags"]
        tags.tap()
        tags.typeText("from safari")
        save.tap()
        XCTAssertTrue(safari.staticTexts["shareLinkSaved"].waitForExistence(timeout: 10))
        XCTAssertFalse(safari.buttons["shareOpenArticle"].exists)
        safari.buttons["Done"].tap()

        app.activate()
        let read = app.buttons["Read now"]
        XCTAssertTrue(read.waitForExistence(timeout: 20))
        XCTAssertTrue(app.segmentedControls.buttons["Archive"].isSelected)
        read.tap()
        XCTAssertTrue(app.textViews["articleText"].waitForExistence(timeout: 35))
        app.buttons["Paper Drive"].tap()
        XCTAssertTrue(app.staticTexts["from safari"].waitForExistence(timeout: 5))
        reopen(app)
        app.segmentedControls.buttons["Archive"].tap()
        app.staticTexts["Example Domain"].tap()
        XCTAssertTrue(app.textViews["articleText"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Safari capture reopened for offline reading"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
