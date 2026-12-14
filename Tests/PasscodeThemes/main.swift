import Foundation
import ImageIO

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}

func expectFailure(_ operation: () throws -> Void, _ message: String) {
    do { try operation(); fatalError(message) }
    catch { }
}

guard CommandLine.arguments.count == 2 else { fatalError("Pass a fixture directory") }
let fixtures = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("passthm-tests-\(UUID().uuidString)", isDirectory: true)
let library = temporary.appendingPathComponent("PasscodeThemes", isDirectory: true)
try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temporary) }

let valid = try PasscodeThemeImporter.importTheme(from: fixtures.appendingPathComponent("complete.passthm"), into: library)
expect(valid.digitsPresent.count == 10, "complete theme should contain all ten digits")
expect(valid.missingDigits.isEmpty, "no digit should be missing")
for digit in (0...9).map({ String($0) }) {
    expect(valid.assets.contains(where: { $0.digit == digit }), "digit \(digit) should have a parsed image")
}
expect(valid.cacheTargets == ["TelephonyUI-10", "TelephonyUI-9"], "cache folders should be detected without claiming compatibility")
expect(valid.assets.contains(where: { $0.language == "ru" && $0.relativePath.contains("А Б В Г") }), "Russian filename should remain unchanged")
expect(valid.assets.contains(where: { $0.language == "en" && $0.digit == "2" }), "English filename should be parsed")
for asset in valid.assets {
    let preview = library.appendingPathComponent(valid.folderName).appendingPathComponent(asset.previewPath)
    guard let source = CGImageSourceCreateWithURL(preview as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fatalError("preview image was not decodable: \(asset.relativePath)")
    }
    expect(CGImageGetAlphaInfo(image) != .none, "PNG alpha channel should be retained")
}

let loaded = try PasscodeThemeImporter.loadLibrary(at: library)
expect(loaded.count == 1 && loaded[0].id == valid.id, "library should persist and reload")

let missing = try PasscodeThemeImporter.importTheme(from: fixtures.appendingPathComponent("missing-nine.passthm"), into: library)
expect(missing.missingDigits == ["9"], "missing digit should be reported")

expectFailure({ _ = try PasscodeThemeImporter.importTheme(from: fixtures.appendingPathComponent("broken.passthm"), into: library) }, "corrupt archive should fail")
expectFailure({ _ = try PasscodeThemeImporter.importTheme(from: fixtures.appendingPathComponent("traversal.passthm"), into: library) }, "path traversal archive should fail")
expectFailure({ _ = try PasscodeThemeImporter.importTheme(from: fixtures.appendingPathComponent("bad-png.passthm"), into: library) }, "invalid PNG should fail")
expectFailure({ _ = try PasscodeThemeImporter.importTheme(from: fixtures.appendingPathComponent("symlink.passthm"), into: library) }, "symlink entry should fail")

try PasscodeThemeImporter.remove(valid, from: library)
let afterFirstDelete = try PasscodeThemeImporter.loadLibrary(at: library)
expect(afterFirstDelete.count == 1, "deleting one theme should retain the other")
try PasscodeThemeImporter.remove(missing, from: library)
let afterAllDeletes = try PasscodeThemeImporter.loadLibrary(at: library)
expect(afterAllDeletes.isEmpty, "library should be empty after deletion")

print("Passcode theme archive/parser/library tests passed")
