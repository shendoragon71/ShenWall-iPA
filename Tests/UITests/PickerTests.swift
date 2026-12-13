import XCTest
import UIKit

final class PickerTests: XCTestCase {
    func testSystemPickerPresentsCancelsAndPresentsAgain() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let importButton = app.buttons["importWallpapers"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 15), app.debugDescription)

        // UIDocumentPicker is hosted by the system and is accessed through the
        // app's accessibility tree. Cancel proves the picker was actually shown,
        // not merely that the button's action executed.
        for _ in 0..<2 {
            XCTAssertTrue(importButton.isEnabled)
            importButton.tap()
            let cancel = app.buttons["Cancel"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 20), app.debugDescription)
            cancel.tap()
            XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        }
    }
    func testLocalFileImportAndPersistence() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let importButton = app.buttons["importWallpapers"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 20))
        importButton.tap()
        let browse = app.buttons["Browse"]
        if browse.waitForExistence(timeout: 3) { browse.tap() }
        let local = app.descendants(matching: .any).matching(identifier: "On My iPhone").firstMatch
        XCTAssertTrue(local.waitForExistence(timeout: 15), app.debugDescription)
        local.tap()
        let shenwall = app.descendants(matching: .any).matching(identifier: "ShenWall Fixtures").firstMatch
        XCTAssertTrue(shenwall.waitForExistence(timeout: 15), app.debugDescription)
        shenwall.tap()
        let fixtures = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "ImportFixtures")).firstMatch
        XCTAssertTrue(fixtures.waitForExistence(timeout: 15), app.debugDescription)
        fixtures.tap()
        let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "valid.tendies")).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 15), app.debugDescription)
        file.tap()
        // Multi-select mode requires the system's Open confirmation.
        let open = app.buttons["Open"]
        if open.waitForExistence(timeout: 5) { open.tap() }
        let success = app.staticTexts["File added to library."]
        XCTAssertTrue(success.waitForExistence(timeout: 30), app.debugDescription)
        app.terminate()
        app.launch()
        let imported = app.staticTexts["valid"]
        XCTAssertTrue(imported.waitForExistence(timeout: 20), app.debugDescription)
        let apply = app.buttons["Apply"]
        if !apply.isHittable { app.swipeUp() }
        XCTAssertTrue(apply.waitForExistence(timeout: 15), app.debugDescription)
        apply.tap()
        let confirmation = app.staticTexts["Replace ShenWall wallpapers?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10), app.debugDescription)
        app.terminate() // Do not confirm or write to a wallpaper store in this UI test.
    }

    func testThemeSelectionAndPersistence() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20), app.debugDescription)
        settings.tap()
        let red = app.buttons["theme-red"]
        XCTAssertTrue(red.waitForExistence(timeout: 15), app.debugDescription)
        red.tap()
        XCTAssertEqual(red.value as? String, "Selected")
        for id in ["red", "raspberry", "purple", "orange"] {
            let choice = app.buttons["theme-" + id]
            if !choice.isHittable { app.swipeUp() }
            XCTAssertTrue(choice.waitForExistence(timeout: 10), app.debugDescription)
            choice.tap()
            XCTAssertEqual(choice.value as? String, "Selected", app.debugDescription)
        }
        app.terminate()
        app.launch()
        let settingsAgain = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsAgain.waitForExistence(timeout: 15))
        settingsAgain.tap()
        let orange = app.buttons["theme-orange"]
        XCTAssertTrue(orange.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertEqual(orange.value as? String, "Selected", app.debugDescription)
    }

    func testMainTabsPresent() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        for title in ["Engine", "Settings", "Logs", "Home"] {
            let tab = app.tabBars.buttons[title]
            XCTAssertTrue(tab.waitForExistence(timeout: 20), app.debugDescription)
            tab.tap()
            XCTAssertTrue(tab.isSelected, app.debugDescription)
        }
        XCTAssertTrue(app.buttons["importWallpapers"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Import .passthm"].exists)
    }

    // Sample an unobstructed edge, never a material-backed card. The screenshot
    // attachments and measured RGB values make failures diagnosable in CI.
    func testBackgroundThemeAcrossTabs() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let red = app.buttons["theme-red"]
        XCTAssertTrue(red.waitForExistence(timeout: 15))
        red.tap()
        XCTAssertEqual(red.value as? String, "Selected")
        app.tabBars.buttons["Home"].tap()
        sleep(1)
        let redRGB = try edgeSample(app: app, name: "red-home")

        settings.tap()
        let purple = app.buttons["theme-purple"]
        if !purple.isHittable { app.swipeUp() }
        XCTAssertTrue(purple.waitForExistence(timeout: 15))
        purple.tap()
        XCTAssertEqual(purple.value as? String, "Selected")
        app.tabBars.buttons["Home"].tap()
        sleep(1)
        let purpleRGB = try edgeSample(app: app, name: "purple-home")
        XCTAssertGreaterThan(distance(redRGB, purpleRGB), 2.0,
                             "Theme did not recolor the background: red=\(redRGB), purple=\(purpleRGB)")
        for tab in ["Engine", "Settings", "Logs"] {
            let button = app.tabBars.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            button.tap()
            XCTAssertTrue(button.isSelected)
            sleep(1)
            let sample = try edgeSample(app: app, name: "purple-\(tab)")
            XCTAssertLessThan(distance(purpleRGB, sample), 12.0,
                              "Background changed or was obscured on \(tab): home=\(purpleRGB), tab=\(sample)")
        }
    }

    private func distance(_ a: [Double], _ b: [Double]) -> Double {
        zip(a, b).map { abs($0 - $1) }.max() ?? 0
    }

    private func edgeSample(app: XCUIApplication, name: String) throws -> [Double] {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let image = try XCTUnwrap(screenshot.image.cgImage)
        // Sample at 3.5% of screen width, inside the display and outside the 20pt content inset, near the lower glow.
        let x = Int(Double(image.width) * 0.035)
        let y = Int(Double(image.height) * 0.75)
        let region = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 4, height: 4)))
        var bytes = [UInt8](repeating: 0, count: 4 * 4 * 4)
        let rendered = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 4, height: 4,
                                          bitsPerComponent: 8, bytesPerRow: 16,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(region, in: CGRect(x: 0, y: 0, width: 4, height: 4))
            return true
        }
        XCTAssertTrue(rendered)
        let rgb = (0..<3).map { channel in
            (0..<16).reduce(0.0) { $0 + Double(bytes[$1 * 4 + channel]) } / 16
        }
        print("Theme edge \(name): RGB \(rgb)")
        return rgb
    }

}
