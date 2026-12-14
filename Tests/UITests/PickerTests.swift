import XCTest
import UIKit
import CoreImage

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
    func testPasscodeThemeCreatorOpensAndShowsExportFlow() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let tab = app.buttons["tab-passcode"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20), app.debugDescription)
        tab.tap()
        let create = app.buttons["passcode-creator-create"]
        XCTAssertTrue(create.waitForExistence(timeout: 10), app.debugDescription)
        create.tap()

        XCTAssertTrue(app.navigationBars["Passcode Theme Creator"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["passcode-creator-key-1"].waitForExistence(timeout: 10), app.debugDescription)
        let export = app.buttons["Export .passthm"]
        XCTAssertTrue(export.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(export.isEnabled, "Export should remain unavailable until artwork is selected.")
    }

    func testPasscodeThemeImportFromFilesAndPersists() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let tab = app.buttons["tab-passcode"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20), app.debugDescription)
        tab.tap()
        let importButton = app.buttons["passcode-import"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10), app.debugDescription)
        importButton.tap()

        chooseLocalFile(named: "complete.passthm", in: app)

        XCTAssertTrue(app.staticTexts["Passcode theme imported and checked."].waitForExistence(timeout: 30), app.debugDescription)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["tab-passcode"].waitForExistence(timeout: 20))
        app.buttons["tab-passcode"].tap()
        let imported = app.staticTexts["complete"]
        if !imported.isHittable { app.swipeUp() }
        XCTAssertTrue(imported.waitForExistence(timeout: 15), app.debugDescription)
    }

    func testPasscodeThemeImportFromHomePicker() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let importButton = app.buttons["importWallpapers"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 20), app.debugDescription)
        importButton.tap()
        chooseLocalFile(named: "complete.passthm", in: app)

        let passcodeTab = app.buttons["tab-passcode"]
        XCTAssertTrue(passcodeTab.waitForExistence(timeout: 15), app.debugDescription)
        passcodeTab.tap()
        XCTAssertTrue(app.staticTexts["Passcode theme imported and checked."].waitForExistence(timeout: 30), app.debugDescription)
        let imported = app.staticTexts["complete"]
        if !imported.isHittable { app.swipeUp() }
        XCTAssertTrue(imported.waitForExistence(timeout: 15), app.debugDescription)
    }

    func testPasscodeThemeTabOpensSystemFilesPicker() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let tab = app.buttons["tab-passcode"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20), app.debugDescription)
        tab.tap()
        let importButton = app.buttons["passcode-import"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10), app.debugDescription)
        importButton.tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(importButton.waitForExistence(timeout: 10), app.debugDescription)
    }

    func testLocalFileImportAndPersistence() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let importButton = app.buttons["importWallpapers"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 20))
        importButton.tap()
        let systemUI = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let cancel = firstAvailable([app.buttons["Cancel"], systemUI.buttons["Cancel"]], timeout: 10)
        XCTAssertTrue(cancel.exists, "The system document picker did not appear. App: \(app.debugDescription) System UI: \(systemUI.debugDescription)")
        let browse = firstAvailable([app.buttons["Browse"], systemUI.buttons["Browse"]], timeout: 3)
        if browse.exists { browse.tap() }
        let local = firstAvailable([
            app.descendants(matching: .any).matching(identifier: "On My iPhone").firstMatch,
            systemUI.descendants(matching: .any).matching(identifier: "On My iPhone").firstMatch
        ], timeout: 15)
        XCTAssertTrue(local.exists, "On My iPhone was not available. App: \(app.debugDescription) System UI: \(systemUI.debugDescription)")
        local.tap()
        let shenwall = firstAvailable([
            app.descendants(matching: .any).matching(identifier: "ShenWall Fixtures").firstMatch,
            systemUI.descendants(matching: .any).matching(identifier: "ShenWall Fixtures").firstMatch
        ], timeout: 15)
        XCTAssertTrue(shenwall.exists, "Fixture app was not shown in Files. App: \(app.debugDescription) System UI: \(systemUI.debugDescription)")
        shenwall.tap()
        let fixtures = firstAvailable([
            app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "ImportFixtures")).firstMatch,
            systemUI.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "ImportFixtures")).firstMatch
        ], timeout: 15)
        XCTAssertTrue(fixtures.exists, "Fixture folder was not found. App: \(app.debugDescription) System UI: \(systemUI.debugDescription)")
        fixtures.tap()
        let file = firstAvailable([
            app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "valid.tendies")).firstMatch,
            systemUI.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "valid.tendies")).firstMatch
        ], timeout: 15)
        XCTAssertTrue(file.exists, "Fixture archive was not found. App: \(app.debugDescription) System UI: \(systemUI.debugDescription)")
        file.tap()
        // A single-file picker may show Open as an explicit confirmation on some iOS versions.
        let open = firstAvailable([app.buttons["Open"], systemUI.buttons["Open"]], timeout: 5)
        if open.exists { open.tap() }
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
        let settings = app.buttons["tab-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20), app.debugDescription)
        settings.tap()
        let red = app.buttons["theme-red"]
        XCTAssertTrue(red.waitForExistence(timeout: 15), app.debugDescription)
        red.tap()
        XCTAssertEqual(red.value as? String, "Selected")
        for id in ["red", "raspberry", "purple", "orange"] {
            let choice = app.buttons["theme-" + id]
            if !choice.isHittable { app.swipeUp() }
            if !choice.isHittable { app.swipeLeft() }
            XCTAssertTrue(choice.waitForExistence(timeout: 10), app.debugDescription)
            choice.tap()
            XCTAssertEqual(choice.value as? String, "Selected", app.debugDescription)
        }
        app.terminate()
        app.launch()
        let settingsAgain = app.buttons["tab-settings"]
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
        for id in ["engine", "settings", "logs", "passcode", "home"] {
            let tab = app.buttons["tab-" + id]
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
        let settings = app.buttons["tab-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let red = app.buttons["theme-red"]
        XCTAssertTrue(red.waitForExistence(timeout: 15))
        red.tap()
        XCTAssertEqual(red.value as? String, "Selected")
        app.buttons["tab-home"].tap()
        sleep(1)
        let redRGB = try edgeSample(app: app, name: "red-home")

        settings.tap()
        let purple = app.buttons["theme-purple"]
        if !purple.isHittable { app.swipeUp() }
        if !purple.isHittable { app.swipeLeft() }
        XCTAssertTrue(purple.waitForExistence(timeout: 15))
        purple.tap()
        XCTAssertEqual(purple.value as? String, "Selected")
        app.buttons["tab-home"].tap()
        sleep(1)
        let purpleRGB = try edgeSample(app: app, name: "purple-home")
        XCTAssertGreaterThan(distance(redRGB, purpleRGB), 0.0,
                             "Theme did not recolor the background: red=\(redRGB), purple=\(purpleRGB)")
        for id in ["engine", "settings", "logs"] {
            let button = app.buttons["tab-" + id]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            button.tap()
            XCTAssertTrue(button.isSelected)
            sleep(1)
            let sample = try edgeSample(app: app, name: "purple-\(id)")
            XCTAssertLessThan(distance(purpleRGB, sample), 12.0,
                              "Background changed or was obscured on \(id): home=\(purpleRGB), tab=\(sample)")
        }
        app.terminate()
    }

    private func chooseLocalFile(named filename: String, in app: XCUIApplication) {
        let systemUI = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let browse = firstAvailable([app.buttons["Browse"], systemUI.buttons["Browse"]], timeout: 5)
        if browse.exists { browse.tap() }
        let local = firstAvailable([
            app.descendants(matching: .any).matching(identifier: "On My iPhone").firstMatch,
            systemUI.descendants(matching: .any).matching(identifier: "On My iPhone").firstMatch
        ], timeout: 15)
        XCTAssertTrue(local.exists, "On My iPhone was not available. App: \(app.debugDescription) System UI: \(systemUI.debugDescription)")
        local.tap()
        let provider = firstAvailable([
            app.descendants(matching: .any).matching(identifier: "ShenWall Fixtures").firstMatch,
            systemUI.descendants(matching: .any).matching(identifier: "ShenWall Fixtures").firstMatch
        ], timeout: 15)
        XCTAssertTrue(provider.exists, app.debugDescription)
        provider.tap()
        let folder = firstAvailable([
            app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "ImportFixtures")).firstMatch,
            systemUI.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "ImportFixtures")).firstMatch
        ], timeout: 15)
        XCTAssertTrue(folder.exists, app.debugDescription)
        folder.tap()
        let fixture = firstAvailable([
            app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", filename)).firstMatch,
            systemUI.cells.matching(NSPredicate(format: "label BEGINSWITH %@", filename)).firstMatch
        ], timeout: 15)
        XCTAssertTrue(fixture.exists, "Fixture \(filename) was not available in Files.")
        fixture.tap()
        let open = firstAvailable([app.buttons["Open"], systemUI.buttons["Open"]], timeout: 5)
        if open.exists { open.tap() }
    }

    private func firstAvailable(_ candidates: [XCUIElement], timeout: TimeInterval) -> XCUIElement {
        for (index, candidate) in candidates.enumerated() {
            if candidate.waitForExistence(timeout: index == 0 ? min(timeout, 2) : timeout) { return candidate }
        }
        return candidates[candidates.count - 1]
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
        // Sample the same unobstructed lower-left edge on every tab, away from
        // cards and system controls. CI normalizes screenshot pixel formats.
        let x = Int(Double(image.width) * 0.01)
        let y = Int(Double(image.height) * 0.50) // Center vertically; the narrow edge stays outside page content.
        let extent = CGRect(x: x, y: y, width: 4, height: 4)
        let region = CIImage(cgImage: image).cropped(to: extent)
        let average = region.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: extent)])
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = CIContext(options: [.workingColorSpace: colorSpace, .outputColorSpace: colorSpace])
        let outputExtent = average.extent
        let normalizedAverage = average.transformed(by: CGAffineTransform(translationX: -outputExtent.minX, y: -outputExtent.minY))
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            context.render(normalizedAverage,
                           toBitmap: buffer.baseAddress!,
                           rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8,
                           colorSpace: colorSpace)
        }
        let rgb = pixel.prefix(3).map(Double.init)
        print("CI sample image=\(image.width)x\(image.height), input=\(extent), output=\(outputExtent), bitmap=\(pixel)")
        XCTAssertGreaterThan(rgb.max() ?? 0, 0, "Sample was black/transparent instead of the app canvas: \(rgb)")
        print("Theme edge \(name): RGB \(rgb)")
        return rgb
    }

}
