import Foundation

// File-system integration tests run against temporary folders, never PosterBoard.
do {
let fm = FileManager.default
let temporary = fm.temporaryDirectory.appendingPathComponent("ShenWall-tests-\(UUID().uuidString)", isDirectory: true)
defer { try? fm.removeItem(at: temporary) }
let store = temporary.appendingPathComponent("store", isDirectory: true)
let descriptors = store.appendingPathComponent("61/Extensions/com.apple.WallpaperKit.CollectionsPoster/descriptors", isDirectory: true)
let manifest = temporary.appendingPathComponent("app/installed.json")
let marker = "com.apple.posterkit.provider.descriptor.identifier"

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}

func makePayload(_ name: String, complete: Bool = true, folder: String = "descriptors") throws -> URL {
    let root = temporary.appendingPathComponent(name, isDirectory: true)
    let descriptor = root.appendingPathComponent("\(folder)/pack", isDirectory: true)
    try fm.createDirectory(at: descriptor, withIntermediateDirectories: true)
    if complete { try fm.createDirectory(at: descriptor.appendingPathComponent("versions"), withIntermediateDirectories: true) }
    try Data("12345".utf8).write(to: descriptor.appendingPathComponent(marker))
    let plist: [String: Any] = ["wallpaperRepresentingIdentifier": 12345, "other": "preserve"]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        .write(to: descriptor.appendingPathComponent("com.apple.posterkit.provider.contents.userInfo"))
    return root
}

try fm.createDirectory(at: descriptors, withIntermediateDirectories: true)
let foreign = descriptors.appendingPathComponent("stock-wallpaper", isDirectory: true)
try fm.createDirectory(at: foreign, withIntermediateDirectories: true)
let first = try makePayload("first")
let firstReport = try WallpaperInstaller.install(payload: first, store: store, manifest: manifest)
expect(firstReport.installed == 1 && firstReport.previousRemaining == 0, "first installation failed")
let afterFirst = try fm.contentsOfDirectory(at: descriptors, includingPropertiesForKeys: nil)
let firstOwned = afterFirst.first { $0.lastPathComponent != "stock-wallpaper" }!
expect(fm.fileExists(atPath: firstOwned.path), "new descriptor missing")
let assigned = try String(contentsOf: firstOwned.appendingPathComponent(marker), encoding: .utf8)
let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: firstOwned.appendingPathComponent("com.apple.posterkit.provider.contents.userInfo")), options: [], format: nil) as! [String: Any]
expect((plist["wallpaperRepresentingIdentifier"] as? Int) == Int(assigned), "identifiers not synchronized")
expect((plist["other"] as? String) == "preserve", "unrelated metadata changed")

let invalid = try makePayload("invalid", complete: false)
do {
    _ = try WallpaperInstaller.install(payload: invalid, store: store, manifest: manifest)
    fatalError("invalid archive accepted")
} catch { }
expect(fm.fileExists(atPath: firstOwned.path), "previous wallpaper removed on failure")

let second = try makePayload("second")
let secondReport = try WallpaperInstaller.install(payload: second, store: store, manifest: manifest)
expect(secondReport.installed == 1 && secondReport.previousRemaining == 0, "second installation failed")
expect(!fm.fileExists(atPath: firstOwned.path), "previous ShenWall descriptor not removed")
expect(fm.fileExists(atPath: foreign.path), "foreign descriptor was removed")
let afterSecond = try fm.contentsOfDirectory(at: descriptors, includingPropertiesForKeys: nil)
expect(afterSecond.count == 2, "unexpected number of descriptors")

try Data("not valid json".utf8).write(to: manifest, options: .atomic)
let third = try makePayload("third")
do {
    _ = try WallpaperInstaller.install(payload: third, store: store, manifest: manifest)
    fatalError("invalid manifest accepted")
} catch { }
let afterCorruptManifest = try fm.contentsOfDirectory(at: descriptors, includingPropertiesForKeys: nil)
expect(afterCorruptManifest.count == 2, "invalid manifest changed system files")
expect(fm.fileExists(atPath: foreign.path), "invalid manifest removed foreign descriptor")
// KAMUI-style video-descriptors are routed to the existing Photos provider.
let videoStore = temporary.appendingPathComponent("video-store", isDirectory: true)
let photos = videoStore.appendingPathComponent("61/Extensions/com.apple.PhotosUIPrivate.PhotosPosterProvider/descriptors", isDirectory: true)
try fm.createDirectory(at: photos, withIntermediateDirectories: true)
let videoPayload = try makePayload("video", folder: "video-descriptors")
let videoReport = try WallpaperInstaller.install(payload: videoPayload, store: videoStore,
                                                  manifest: temporary.appendingPathComponent("video-manifest.json"))
expect(videoReport.installed == 1, "video descriptor installation failed")
let photoEntries = try fm.contentsOfDirectory(at: photos, includingPropertiesForKeys: nil)
expect(photoEntries.count == 1, "video descriptor routed to wrong provider")

// An archive explicitly naming the newer Collections provider keeps that provider.
let modernStore = temporary.appendingPathComponent("modern-store", isDirectory: true)
let modern = modernStore.appendingPathComponent("61/Extensions/com.apple.Posters.CollectionsPosterApp/descriptors", isDirectory: true)
try fm.createDirectory(at: modern, withIntermediateDirectories: true)
let modernPayload = try makePayload("modern", folder: "com.apple.Posters.CollectionsPosterApp/descriptors")
let modernReport = try WallpaperInstaller.install(payload: modernPayload, store: modernStore,
                                                   manifest: temporary.appendingPathComponent("modern-manifest.json"))
expect(modernReport.installed == 1, "new Collections provider installation failed")
let modernEntries = try fm.contentsOfDirectory(at: modern, includingPropertiesForKeys: nil)
expect(modernEntries.count == 1, "new Collections descriptor routed to wrong provider")

// A reused Class-7 access path must not make ownership from a different
// actual PosterBoard container eligible for removal.
let aliasManifest = temporary.appendingPathComponent("alias-manifest.json")
let aliasFirst = try makePayload("alias-first")
_ = try WallpaperInstaller.install(payload: aliasFirst, store: store, manifest: aliasManifest, storeIdentity: "target-one")
let beforeAliasSecond = try fm.contentsOfDirectory(at: descriptors, includingPropertiesForKeys: nil)
let aliasSecond = try makePayload("alias-second")
_ = try WallpaperInstaller.install(payload: aliasSecond, store: store, manifest: aliasManifest, storeIdentity: "target-two")
for url in beforeAliasSecond { expect(fm.fileExists(atPath: url.path), "different target's descriptor removed") }
FileHandle.standardError.write(Data("Reached Class-7 ancestor symlink test\n".utf8))
// The store itself may be accessed via the Class-7 Caches symlink.
let symlinkRoot = temporary.appendingPathComponent("class7-link")
try fm.createSymbolicLink(at: symlinkRoot, withDestinationURL: temporary)
let linkedStore = symlinkRoot.appendingPathComponent("store", isDirectory: true)
let linkPayload = try makePayload("link-payload")
let linkReport = try WallpaperInstaller.install(payload: linkPayload, store: linkedStore,
    manifest: temporary.appendingPathComponent("link-manifest.json"), storeIdentity: "real-class7-target")
expect(linkReport.installed == 1, "store-root symlink should be accepted")

FileHandle.standardError.write(Data("Reached nested symlink rejection test\n".utf8))
// But an additional symlink inside the store must never redirect writes.
let unsafeStore = temporary.appendingPathComponent("unsafe-store")
let unsafeExtensions = unsafeStore.appendingPathComponent("61/Extensions")
try fm.createDirectory(at: unsafeExtensions, withIntermediateDirectories: true)
let redirected = temporary.appendingPathComponent("redirected")
try fm.createDirectory(at: redirected.appendingPathComponent("descriptors"), withIntermediateDirectories: true)
try fm.createSymbolicLink(at: unsafeExtensions.appendingPathComponent("com.apple.WallpaperKit.CollectionsPoster"), withDestinationURL: redirected)
let unsafePayload = try makePayload("unsafe-payload")
do {
    _ = try WallpaperInstaller.install(payload: unsafePayload, store: unsafeStore, manifest: temporary.appendingPathComponent("unsafe-manifest.json"))
    fatalError("nested provider symlink accepted")
} catch WallpaperInstaller.InstallationError.unsafeProviderPath(_) { }
let redirectedItems = try fm.contentsOfDirectory(atPath: redirected.appendingPathComponent("descriptors").path)
expect(redirectedItems.isEmpty, "wrote through nested provider symlink")
print("WallpaperInstaller integration tests passed")
}
