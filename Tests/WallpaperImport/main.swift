import Foundation

do {
    let fm = FileManager.default
    let fixtures = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let root = fm.temporaryDirectory.appendingPathComponent("import-test-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: root) }
    let library = root.appendingPathComponent("library")
    let valid = fixtures.appendingPathComponent("valid.tendies")
    let original = try Data(contentsOf: valid)
    let imported = try WallpaperImport.store(source: valid, library: library)
    let firstContents = try Data(contentsOf: imported)
    precondition(firstContents == original)
    do { _ = try WallpaperImport.store(source: valid, library: library); fatalError("duplicate accepted") }
    catch WallpaperImport.ImportError.duplicate { }
    // Same name, different content: keep both without replacing the first.
    let otherFolder = root.appendingPathComponent("other")
    try fm.createDirectory(at: otherFolder, withIntermediateDirectories: true)
    let other = otherFolder.appendingPathComponent("valid.tendies")
    try fm.copyItem(at: fixtures.appendingPathComponent("different.tendies"), to: other)
    let second = try WallpaperImport.store(source: other, library: library)
    precondition(second != imported && fm.fileExists(atPath: second.path))
    let unchanged = try Data(contentsOf: imported)
    precondition(unchanged == original)
    for name in ["normal.zip", "truncated.zip", "corrupt-crc.zip", "no-versions.tendies"] {
        do { _ = try WallpaperImport.store(source: fixtures.appendingPathComponent(name), library: library); fatalError("invalid payload accepted: \(name)") }
        catch { }
    }
    let wrong = root.appendingPathComponent("wrong.txt")
    try original.write(to: wrong)
    do { _ = try WallpaperImport.store(source: wrong, library: library); fatalError("wrong extension accepted") }
    catch WallpaperImport.ImportError.wrongExtension { }
    let originalAfter = try Data(contentsOf: valid)
    precondition(originalAfter == original)
    print("Wallpaper import storage tests passed")
}
