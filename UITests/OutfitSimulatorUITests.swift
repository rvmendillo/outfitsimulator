import XCTest

/// End-to-end journey on the simulator, with screenshots: onboarding →
/// one upload (clothes + selfie) → outfits assembled automatically → closet →
/// mix → generator → profile. No piece is ever placed or resized by hand.
final class OutfitSimulatorUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        app.launch()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Waits until the element is on screen and tappable (screens slide in
    /// with an animation), then taps it.
    private func tapWhenReady(_ element: XCUIElement, timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "missing \(element)", file: file, line: line)
        let hittable = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: element)
        wait(for: [hittable], timeout: timeout)
        element.tap()
    }

    /// Scrolls until the element is hittable, then taps it.
    private func tapScrolling(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "missing \(element)", file: file, line: line)
        var attempts = 0
        while !element.isHittable && attempts < 8 {
            app.swipeUp()
            attempts += 1
        }
        tapWhenReady(element, file: file, line: line)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func testUploadAssemblesOutfitsAutomatically() throws {
        // Onboarding.
        let start = app.buttons["onboarding.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 30))
        shot("01-welcome")
        tapWhenReady(start)
        let next = app.buttons["onboarding.continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: next)], timeout: 10)
        shot("02-how-it-works")
        next.tap()
        XCTAssertTrue(element("body.headsTall").waitForExistence(timeout: 10))
        let slider = app.sliders["body.heightSlider"]
        if slider.exists { slider.adjust(toNormalizedSliderPosition: 0.55) }
        shot("03-proportions")
        tapScrolling(app.buttons["onboarding.saveBody"])

        // One upload: clothes photos + selfie.
        let samples = app.buttons["upload.samples"]
        XCTAssertTrue(samples.waitForExistence(timeout: 10))
        shot("04-upload")
        tapScrolling(samples)
        let create = app.buttons["upload.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertTrue(create.isEnabled)
        shot("05-upload-filled")
        tapScrolling(create)

        // The assembled outfits open by themselves.
        let look = element("viewer.outfit")
        XCTAssertTrue(look.waitForExistence(timeout: 300), "outfits assembled and shown")
        shot("06-look-1")
        app.swipeLeft()
        shot("07-look-2")
        tapWhenReady(app.buttons["viewer.done"])

        // Outfits grid: the photographed outfit plus mixes, all new.
        let cards = app.descendants(matching: .any).matching(identifier: "outfits.card")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(cards.count, 3, "photographed look + mixes")
        XCTAssertTrue(element("outfits.importBanner").exists)
        shot("08-outfits")

        // Closet holds every separated piece.
        app.tabBars.buttons["Closet"].tap()
        let garments = app.buttons.matching(identifier: "closet.garment")
        XCTAssertTrue(garments.firstMatch.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(garments.count, 5)
        shot("09-closet")

        // Mix: tapping pieces dresses the avatar; placement is automatic.
        app.tabBars.buttons["Mix"].tap()
        for category in ["top", "bottom", "shoes"] {
            let chip = app.buttons["tray.category.\(category)"]
            if chip.waitForExistence(timeout: 5) {
                chip.tap()
                app.buttons.matching(identifier: "tray.garment").firstMatch.tap()
            }
        }
        XCTAssertTrue(element("studio.canvas").exists)
        shot("10-mix")
        app.buttons["studio.save"].tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Save"].firstMatch.tap()

        // Generator.
        app.tabBars.buttons["Outfits"].tap()
        tapWhenReady(app.buttons["outfits.generate"])
        XCTAssertTrue(app.buttons["generator.shuffle"].waitForExistence(timeout: 10))
        shot("11-generator")
        app.buttons["Done"].tap()

        // Profile.
        app.tabBars.buttons["Me"].tap()
        XCTAssertTrue(app.buttons["profile.face"].waitForExistence(timeout: 10))
        shot("12-profile")
    }
}
