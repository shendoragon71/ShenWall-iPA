import Foundation
import ImageIO

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}

func expectFailure(_ operation: () throws -> Void, _ message: String) {
    do { try operation(); fatalError(message) }
    catch { }
}

struct TestPasscodeAccess: PasscodeThemeSystemAccess {
    let fail: Bool
    func beginAccess(to directory: URL) throws -> Int64? {
        if fail { throw PasscodeThemeInstallerError.accessDenied(directory.lastPathComponent) }
        return nil
    }
    func endAccess(_ handle: Int64) { }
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
let aliasArchive = fixtures.appendingPathComponent("complete.pastthm")
try FileManager.default.copyItem(at: fixtures.appendingPathComponent("complete.passthm"), to: aliasArchive)
let aliasTheme = try PasscodeThemeImporter.importTheme(from: aliasArchive, into: library)
expect(aliasTheme.sourceFilename == "complete.pastthm", "the pastthm spelling should be accepted as an alias")
try PasscodeThemeImporter.remove(aliasTheme, from: library)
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

// Exercise the local creator -> standard .passthm -> local importer round trip.
// This verifies the Universal Asset Matrix without touching any system cache.
let creator = PasscodeThemeCreatorModel()
try creator.setPoster(Data(contentsOf: fixtures.appendingPathComponent("poster.png")))
let generatedURL = try creator.exportArchive(name: "CreatorMatrix", to: temporary)
let generated = try PasscodeThemeImporter.importTheme(from: generatedURL, into: library)
expect(generated.digitsPresent.count == 10, "creator archive should import a complete keypad")
expect(generated.cacheTargets == ["TelephonyUI-10"], "creator archive should retain its cache target")
let generatedNames = Set(generated.assets.map { URL(fileURLWithPath: $0.relativePath).lastPathComponent })
for name in [
    "en-2-A B C--white.png", "en-2-A B C--white-bold.png",
    "other-2-A B C--white.png", "other-2-A B C--white-bold.png",
    "en-1---white.png", "en-1---white-bold.png",
    "other-1---white.png", "other-1---white-bold.png"
] {
    expect(generatedNames.contains(name), "creator archive should include matrix filename: \(name)")
}
try PasscodeThemeImporter.remove(generated, from: library)

let installAssets = valid.assets.filter { $0.cacheTarget == "TelephonyUI-10" }
let installTheme = PasscodeThemeRecord(id: valid.id, name: valid.name, sourceFilename: valid.sourceFilename,
                                       folderName: valid.folderName, importedAt: valid.importedAt,
                                       assets: installAssets, cacheTargets: ["TelephonyUI-10"])
let cacheRoot = temporary.appendingPathComponent("SystemCaches", isDirectory: true)
let target = cacheRoot.appendingPathComponent("TelephonyUI-10", isDirectory: true)
let backupRoot = temporary.appendingPathComponent("SystemBackup", isDirectory: true)
try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
let originalPath = target.appendingPathComponent("en-2-ABC--white.png")
let originalBytes = Data("pre-existing system asset".utf8)
try originalBytes.write(to: originalPath)
let originalAttributes = try FileManager.default.attributesOfItem(atPath: originalPath.path)
expectFailure({
    _ = try PasscodeThemeSystemInstaller.apply(theme: installTheme, libraryRoot: library,
        backupRoot: backupRoot, cacheRoot: cacheRoot, access: TestPasscodeAccess(fail: true))
}, "failed access preflight must abort before writing")
let afterDeniedAccess = try Data(contentsOf: originalPath)
expect(afterDeniedAccess == originalBytes, "failed access should not alter existing cache files")
let symlinkPath = target.appendingPathComponent("en-1--white.png")
let outsidePath = temporary.appendingPathComponent("outside.png")
let outsideBytes = Data("do not follow symlink".utf8)
try outsideBytes.write(to: outsidePath)
try FileManager.default.createSymbolicLink(at: symlinkPath, withDestinationURL: outsidePath)
expectFailure({
    _ = try PasscodeThemeSystemInstaller.apply(theme: installTheme, libraryRoot: library,
        backupRoot: backupRoot, cacheRoot: cacheRoot, access: TestPasscodeAccess(fail: false))
}, "apply must reject an existing symlink destination")
let symlinkTargetBytes = try Data(contentsOf: outsidePath)
expect(symlinkTargetBytes == outsideBytes, "apply must not follow or overwrite a symlink target")
try FileManager.default.removeItem(at: symlinkPath)

let installReport = try PasscodeThemeSystemInstaller.apply(theme: installTheme, libraryRoot: library,
    backupRoot: backupRoot, cacheRoot: cacheRoot, access: TestPasscodeAccess(fail: false))
expect(installReport.writtenFiles == installAssets.count, "only complete target variants should be written")
expect(installReport.installedTargets == ["TelephonyUI-10"], "only the complete whitelisted target should be applied")
expect(installReport.skippedIncompleteTargets == ["TelephonyUI-9"], "incomplete variants should be skipped")
expect(PasscodeThemeSystemInstaller.hasPendingRestore(backupRoot: backupRoot), "successful installation should retain restore data")
guard let installedOriginalAsset = installAssets.first(where: { $0.digit == "2" }) else {
    fatalError("test fixture lost digit 2")
}
let installedFile = target.appendingPathComponent(URL(fileURLWithPath: installedOriginalAsset.relativePath).lastPathComponent)
let installedBytes = try Data(contentsOf: installedFile)
expect(installedBytes != originalBytes, "theme bytes should replace the selected system asset")
let restoreReport = try PasscodeThemeSystemInstaller.restore(backupRoot: backupRoot, cacheRoot: cacheRoot,
    access: TestPasscodeAccess(fail: false))
expect(restoreReport.restoredEntries == installAssets.count, "restore should account for each managed file")
let restoredBytes = try Data(contentsOf: originalPath)
expect(restoredBytes == originalBytes, "restore must recover the original asset bytes")
let restoredAttributes = try FileManager.default.attributesOfItem(atPath: originalPath.path)
expect((restoredAttributes[.posixPermissions] as? NSNumber)?.intValue == (originalAttributes[.posixPermissions] as? NSNumber)?.intValue,
       "restore must preserve original file permissions")
let absentOriginal = target.appendingPathComponent("en-0-+--white.png")
expect(!FileManager.default.fileExists(atPath: absentOriginal.path), "restore must remove only files that did not originally exist")
expect(!PasscodeThemeSystemInstaller.hasPendingRestore(backupRoot: backupRoot), "successful restore should clear active restore state")

_ = try PasscodeThemeSystemInstaller.apply(theme: installTheme, libraryRoot: library,
    backupRoot: backupRoot, cacheRoot: cacheRoot, access: TestPasscodeAccess(fail: false))
let externalBytes = Data("changed by another process".utf8)
try externalBytes.write(to: installedFile, options: .atomic)
expectFailure({
    _ = try PasscodeThemeSystemInstaller.restore(backupRoot: backupRoot, cacheRoot: cacheRoot,
        access: TestPasscodeAccess(fail: false))
}, "restore must refuse to overwrite a file changed by another process")
let untouchedExternalBytes = try Data(contentsOf: installedFile)
expect(untouchedExternalBytes == externalBytes, "restore conflict must leave external bytes untouched")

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

print("Passcode theme import, transactional install/restore tests passed")
