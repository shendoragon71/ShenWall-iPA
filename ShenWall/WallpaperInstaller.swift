import Foundation
import Darwin

/// Experimental PosterBoard file installation. It does not activate a wallpaper.
/// Ownership is recorded outside the system store; unrecorded files are never deleted.
struct WallpaperInstaller {
    struct Report {
        let installed: Int
        let previousRemaining: Int
    }

    enum InstallationError: LocalizedError {
        case invalidStore
        case noDescriptors
        case invalidDescriptor(String)
        case unsafeProviderPath(String)
        case invalidManifest
        case identifiersExhausted

        var errorDescription: String? {
            switch self {
            case .invalidStore: return "No writable PosterBoard version with an Extensions directory was found."
            case .noDescriptors: return "No complete wallpaper descriptors were found in the archive."
            case .invalidDescriptor(let name): return "Invalid descriptor metadata: \(name)"
            case .unsafeProviderPath(let name): return "Provider path failed the directory safety check: \(name)"
            case .invalidManifest: return "ShenWall's installation record is invalid; no wallpapers were removed."
            case .identifiersExhausted: return "Could not allocate a unique wallpaper identifier."
            }
        }
    }

    private struct Record: Codable, Equatable {
        let store: String
        let version: String
        let provider: String
        let directory: String
    }

    private static let marker = "com.apple.posterkit.provider.descriptor.identifier"
    private static let providers = [
        "com.apple.WallpaperKit.CollectionsPoster",
        "com.apple.MercuryPoster",
        "com.apple.PhotosUIPrivate.PhotosPosterProvider",
        "com.apple.Posters.CollectionsPosterApp"
    ]

    /// Copies new descriptors first. Only after recording them durably does it try
    /// to remove previously recorded ShenWall descriptors. Failure never authorizes
    /// removing an unrecorded directory; failed removals remain in the record.
    static func install(payload: URL, store: URL, manifest: URL, storeIdentity: String? = nil) throws -> Report {
        let fm = FileManager.default
        let root = store.standardizedFileURL
        // Build child URLs from names: Foundation's URL directory listing can
        // canonicalize a symlink ancestor and lose the Class-7 access path.
        let versions = try fm.contentsOfDirectory(atPath: root.path).map {
            root.appendingPathComponent($0, isDirectory: true)
        }
        let candidates = versions.filter { url in
            guard !url.lastPathComponent.isEmpty,
                  url.lastPathComponent.allSatisfy({ $0.isNumber }),
                  let values = try? url.resourceValues(forKeys: [.isDirectoryKey]), values.isDirectory == true else { return false }
            var isDirectory: ObjCBool = false
            return fm.fileExists(atPath: url.appendingPathComponent("Extensions").path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
        guard let version = candidates.max(by: { (Int($0.lastPathComponent) ?? 0) < (Int($1.lastPathComponent) ?? 0) }) else {
            throw InstallationError.invalidStore
        }

        let sources = try descriptorDirectories(in: payload)
        guard !sources.isEmpty else { throw InstallationError.noDescriptors }
        let oldRecords = try loadRecords(from: manifest)
        let storePath = storeIdentity ?? root.path
        let oldHere = oldRecords.filter { $0.store == storePath }
        var newRecords: [Record] = []
        var created: [URL] = []
        var usedIDs = existingIdentifiers(version: version)

        do {
            for source in sources {
                let provider = providerFor(source: source, payload: payload)
                let descriptors = version.appendingPathComponent("Extensions", isDirectory: true)
                    .appendingPathComponent(provider, isDirectory: true)
                    .appendingPathComponent("descriptors", isDirectory: true)
                // Do not create a new provider or version in the system store.
                var isDirectory: ObjCBool = false
                guard fm.fileExists(atPath: descriptors.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                    throw InstallationError.invalidDescriptor("missing provider \(provider)")
                }
                guard isExpectedDirectory(descriptors, under: root) else {
                    throw InstallationError.unsafeProviderPath(provider)
                }
                let wallpaperID = try nextIdentifier(excluding: usedIDs)
                usedIDs.insert(wallpaperID)
                try updateIdentity(in: source, identifier: wallpaperID)

                let directory = UUID().uuidString.uppercased()
                let destination = descriptors.appendingPathComponent(directory, isDirectory: true)
                guard !fm.fileExists(atPath: destination.path) else { throw InstallationError.invalidDescriptor(directory) }
                // Track the path before copying so a partial copy can be cleaned up.
                created.append(destination)
                try fm.copyItem(at: source, to: destination)
                guard fm.fileExists(atPath: destination.appendingPathComponent(marker).path),
                      fm.fileExists(atPath: destination.appendingPathComponent("versions").path) else {
                    throw InstallationError.invalidDescriptor(directory)
                }
                newRecords.append(Record(store: storePath, version: version.lastPathComponent, provider: provider, directory: directory))
            }
            // Write before deleting anything. A missing or invalid manifest always fails closed.
            try saveRecords(oldRecords + newRecords, to: manifest)
        } catch {
            for url in created { try? fm.removeItem(at: url) }
            throw error
        }

        var remaining: [Record] = []
        for record in oldHere {
            guard let url = safeURL(for: record, store: root, identity: storePath) else {
                remaining.append(record)
                continue
            }
            do {
                if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
            } catch {
                remaining.append(record)
            }
        }
        // If this write fails, the prior manifest still contains the new records,
        // so the next run can safely retry old cleanup.
        let finalRecords = oldRecords.filter { $0.store != storePath } + remaining + newRecords
        try saveRecords(finalRecords, to: manifest)
        return Report(installed: newRecords.count, previousRemaining: remaining.count)
    }

    private static func descriptorDirectories(in payload: URL) throws -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: payload, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            throw InstallationError.noDescriptors
        }
        var result: [URL] = []
        for case let url as URL in enumerator {
            let name = url.lastPathComponent.lowercased()
            if name.hasSuffix(".sqlite") || name.hasSuffix(".sqlite3") || name == "configurations" {
                throw InstallationError.invalidDescriptor(name)
            }
            guard name == marker else { continue }
            let dir = url.deletingLastPathComponent()
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: dir.appendingPathComponent("versions").path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw InstallationError.invalidDescriptor(dir.lastPathComponent)
            }
            result.append(dir)
        }
        return result.sorted { $0.path < $1.path }
    }

    private static func providerFor(source: URL, payload: URL) -> String {
        let components = source.pathComponents.map { $0.lowercased() }
        if let provider = providers.first(where: { components.contains($0.lowercased()) }) { return provider }
        if components.contains(where: { $0 == "video-descriptor" || $0 == "video-descriptors" }) { return providers[2] }
        return providers[0]
    }

    private static func existingIdentifiers(version: URL) -> Set<Int> {
        var ids = Set<Int>()
        for provider in providers {
            let folder = version.appendingPathComponent("Extensions/\(provider)/descriptors", isDirectory: true)
            guard let children = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { continue }
            for child in children {
                guard let text = try? String(contentsOf: child.appendingPathComponent(marker), encoding: .utf8),
                      let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { continue }
                ids.insert(value)
            }
        }
        return ids
    }

    private static func nextIdentifier(excluding existing: Set<Int>) throws -> Int {
        for _ in 0..<1000 {
            let candidate = Int.random(in: 10_000...99_999)
            if !existing.contains(candidate) { return candidate }
        }
        throw InstallationError.identifiersExhausted
    }

    private static func updateIdentity(in descriptor: URL, identifier: Int) throws {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: descriptor, includingPropertiesForKeys: nil) else {
            throw InstallationError.invalidDescriptor(descriptor.lastPathComponent)
        }
        var found = false
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            if name == marker {
                try Data(String(identifier).utf8).write(to: url, options: .atomic)
                found = true
            } else if name == "com.apple.posterkit.provider.contents.userInfo" || name.hasSuffix("Wallpaper.plist") {
                let data = try Data(contentsOf: url)
                var format = PropertyListSerialization.PropertyListFormat.binary
                guard var plist = try PropertyListSerialization.propertyList(from: data, options: [], format: &format) as? [String: Any] else {
                    throw InstallationError.invalidDescriptor(name)
                }
                let key = name.hasSuffix("Wallpaper.plist") ? "identifier" : "wallpaperRepresentingIdentifier"
                plist[key] = identifier
                try PropertyListSerialization.data(fromPropertyList: plist, format: format, options: 0).write(to: url, options: .atomic)
            }
        }
        guard found else { throw InstallationError.invalidDescriptor(descriptor.lastPathComponent) }
    }

    private static func safeURL(for record: Record, store: URL, identity: String) -> URL? {
        guard record.store == identity,
              !record.version.isEmpty, record.version.allSatisfy({ $0.isNumber }),
              providers.contains(record.provider),
              UUID(uuidString: record.directory) != nil,
              record.directory == record.directory.uppercased() else { return nil }
        let parent = store.appendingPathComponent(record.version, isDirectory: true)
            .appendingPathComponent("Extensions", isDirectory: true)
            .appendingPathComponent(record.provider, isDirectory: true)
            .appendingPathComponent("descriptors", isDirectory: true)
        guard isExpectedDirectory(parent, under: store) else { return nil }
        let child = parent.appendingPathComponent(record.directory, isDirectory: true)
        if FileManager.default.fileExists(atPath: child.path) {
            guard let values = try? child.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]),
                  values.isSymbolicLink != true, values.isDirectory == true else { return nil }
        }
        return child
    }

    // Class-7 intentionally accesses the store through the App Group Caches
    // symlink. Check each component *below* that trusted root with lstat-style
    // attributes instead of resolving the sandboxed target to an inaccessible
    // real path. Symlinks inside the store remain forbidden.
    private static func isExpectedDirectory(_ directory: URL, under root: URL) -> Bool {
        let base = root.standardizedFileURL.path
        let candidate = directory.standardizedFileURL.path
        guard candidate.hasPrefix(base + "/") else { return false }
        let suffix = candidate.dropFirst(base.count + 1)
        var current = root
        for component in suffix.split(separator: "/") {
            guard component != ".", component != ".." else { return false }
            current.appendPathComponent(String(component), isDirectory: true)
            var info = stat()
            guard lstat(current.path, &info) == 0,
                  (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else { return false }
        }
        return true
    }

    private static func loadRecords(from url: URL) throws -> [Record] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        do { return try JSONDecoder().decode([Record].self, from: Data(contentsOf: url)) }
        catch { throw InstallationError.invalidManifest }
    }

    private static func saveRecords(_ records: [Record], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(records).write(to: url, options: .atomic)
    }
}
