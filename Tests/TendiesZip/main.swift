import Foundation

// ZIP parser tests use temporary fixtures, not the device's wallpaper store.
do {
    guard CommandLine.arguments.count == 2 else { fatalError("Pass the fixture directory") }
    let fixtures = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("ShenWall-zip-tests-\(UUID().uuidString)")
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    func extract(_ name: String) throws -> URL {
        let target = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try TendiesZipExtractor.extract(zipURL: fixtures.appendingPathComponent(name), to: target)
        return target
    }
    func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() { fatalError(message) }
    }

    let normal = try extract("normal.zip")
    expect(fm.fileExists(atPath: normal.appendingPathComponent("empty-folder").path), "deflated directory")
    let stored = try Data(contentsOf: normal.appendingPathComponent("descriptors/sample/marker"))
    let deflated = try Data(contentsOf: normal.appendingPathComponent("descriptors/sample/versions/item"))
    let empty = try Data(contentsOf: normal.appendingPathComponent("descriptors/sample/empty"))
    expect(stored == Data("stored".utf8), "stored entry")
    expect(deflated == Data(String(repeating: "deflated contents", count: 50).utf8), "deflate entry")
    expect(empty.isEmpty, "empty deflate entry")
    let descriptor = try extract("descriptor.zip")
    let descriptorData = try Data(contentsOf: descriptor.appendingPathComponent("data.bin"))
    expect(descriptorData == Data([115,116,97,114,116,80,75,3,4,109,105,100,100,108,101,80,75,1,2,101,110,100]), "data descriptor with signatures")

    for file in ["traversal.zip", "absolute.zip", "duplicate.zip", "symlink.zip", "corrupt-crc.zip", "unsupported.zip", "zip64.zip", "truncated.zip"] {
        do {
            _ = try extract(file)
            fatalError("Invalid archive accepted: \(file)")
        } catch { }
    }
    expect(!fm.fileExists(atPath: root.appendingPathComponent("escape.txt").path), "path traversal escaped destination")
    print("Tendies ZIP integration tests passed")
}
