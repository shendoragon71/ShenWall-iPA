import Foundation

/// Adapter for the explicitly selected Class-7/App Group or legacy hotd0g route.
/// Probing and installation do not verify wallpaper activation or OS compatibility.
final class Hotd0gWallpaperEngine: WallpaperEngine {
    let choice: EngineManager.EngineChoice
    var identifier: String { choice.rawValue }
    private var store: URL?
    private var class7Candidate: String?

    init(choice: EngineManager.EngineChoice) {
        self.choice = choice
    }

    func probe() -> EngineProbe {
        store = nil
        class7Candidate = nil

        switch choice {
        case .class7AppGroup:
            guard hd_kamui_has_app_group() else {
                return EngineProbe(status: .needsSystemCapability, serviceConnected: false)
            }
            guard let candidate = Self.findClass7Candidate() else {
                return EngineProbe(status: .needsSystemCapability, serviceConnected: true)
            }
            class7Candidate = candidate
            return EngineProbe(status: .readyForAttempt, serviceConnected: true)

        case .legacyHotd0g:
            let connection = asDict(hd_connect())
            guard connection.bool("ok") else {
                let error = connection["error"] as? String ?? "VoiceShortcuts.xpc"
                let detail: String
                if connection["domain"] as? String == NSCocoaErrorDomain,
                   (connection["code"] as? NSNumber)?.intValue == 4097 {
                    detail = String(format: String(localized: "engine_xpc_unavailable"), error)
                } else {
                    detail = error
                }
                return EngineProbe(status: .initializationFailed(detail), serviceConnected: false)
            }
            store = Self.findWritableStore()
            return EngineProbe(status: store == nil ? .needsSystemCapability : .readyForAttempt, serviceConnected: true)
        }
    }

    func install(file: URL, progress: (EngineProgress) -> Void) throws -> EngineInstallResult {
        progress(.extracting)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("tendies-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        try TendiesZipExtractor.extract(zipURL: file, to: temp)
        try WallpaperImport.validatePayload(in: temp)
        progress(.installing)
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let manifest = support.appendingPathComponent("ShenWall/installed-descriptors.json")
        let report: WallpaperInstaller.Report
        switch choice {
        case .class7AppGroup:
            guard let candidate = class7Candidate else { throw EngineManager.SelectionError.noReadyEngine }
            var link: NSString?
            var detail: NSString?
            var handle: Int64 = -1
            guard hd_kamui_grant(candidate, &link, &handle, &detail) else {
                throw Class7Error.access(detail as String? ?? "Class-7 access failed")
            }
            defer { hd_kamui_end(handle) }
            guard let root = link as String? else { throw Class7Error.access("Class-7 returned no access path") }
            let base = URL(fileURLWithPath: root, isDirectory: true)
            let target = base.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore", isDirectory: true)
            // Manifest ownership must be keyed by the real target, not by the
            // reusable App Group Caches symlink, which can point elsewhere.
            let identity = candidate + "/Library/Application Support/PRBPosterExtensionDataStore"
            report = try WallpaperInstaller.install(payload: temp, store: target, manifest: manifest, storeIdentity: identity)
            Self.refreshPosterBoard(in: base)

        case .legacyHotd0g:
            guard let store else { throw EngineManager.SelectionError.noReadyEngine }
            report = try WallpaperInstaller.install(payload: temp, store: store, manifest: manifest)
        }
        return EngineInstallResult(installed: report.installed, previousRemaining: report.previousRemaining)
    }

    private enum Class7Error: LocalizedError {
        case access(String)
        var errorDescription: String? { if case let .access(message) = self { return message }; return nil }
    }

    // Hold and release every grant on the same thread; never retain the App
    // Group symlink or the recursive lock across an async suspension.
    private static func findClass7Candidate() -> String? {
        let roots = ["/private/var/mobile/Containers/Data/Application",
                     "/private/var/mobile/Containers/Shared/AppGroup",
                     "/private/var/containers/Shared/SystemGroup",
                     "/private/var/containers/Data/System",
                     "/private/var/mobile/Containers/Data/InternalDaemon",
                     "/private/var/mobile/Containers/Data/PluginKitPlugin"]
        let sweep = asDict(hd_inode_sweep(1_200_000, 10))
        let entries = sweep["paths"] as? [[String: Any]] ?? []
        var candidates = Set<String>()
        for entry in entries {
            guard let path = entry["path"] as? String else { continue }
            for root in roots where path.hasPrefix(root + "/") {
                let suffix = path.dropFirst(root.count + 1)
                if !suffix.isEmpty && !suffix.contains("/") { candidates.insert(path) }
            }
        }
        let ordered = candidates.sorted { a, b in
            let left = a.contains("/Containers/Data/Application/")
            let right = b.contains("/Containers/Data/Application/")
            return left == right ? a < b : left
        }
        for candidate in ordered.prefix(500) {
            var link: NSString?
            var detail: NSString?
            var handle: Int64 = -1
            guard hd_kamui_grant(candidate, &link, &handle, &detail) else { continue }
            defer { hd_kamui_end(handle) }
            guard let path = link as String? else { continue }
            let root = URL(fileURLWithPath: path).appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore")
            guard let versions = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { continue }
            for version in versions where !version.isEmpty && version.allSatisfy({ $0.isNumber }) {
                let provider = root.appendingPathComponent(version + "/Extensions/com.apple.WallpaperKit.CollectionsPoster/descriptors")
                var directory: ObjCBool = false
                if FileManager.default.fileExists(atPath: provider.path, isDirectory: &directory), directory.boolValue,
                   FileManager.default.isWritableFile(atPath: provider.path) {
                    return candidate
                }
            }
        }
        return nil
    }

    private static func refreshPosterBoard(in base: URL) {
        let preferences = base.appendingPathComponent("Library/Preferences/com.apple.PosterBoard.unprotectedUserDefaults.plist")
        do {
            try FileManager.default.createDirectory(at: preferences.deletingLastPathComponent(), withIntermediateDirectories: true)
            var values = (NSDictionary(contentsOf: preferences) as? [String: Any]) ?? [:]
            values["PBF_RESET_FILE_PROTECTIONS"] = true
            values["PBF_LOCALE_DID_CHANGE"] = false
            try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: preferences, options: .atomic)
        } catch {
            NSLog("ShenWall: PosterBoard refresh preferences could not be updated: %@", error.localizedDescription)
        }
    }

    // MARK: - PosterBoard Discovery & Installation

    private static func findPosterBoardContainer(in appsRoot: String) -> String? {
        let fm = FileManager.default
        guard let uuids = try? fm.contentsOfDirectory(atPath: appsRoot) else { return nil }

        for uuid in uuids {
            let containerPath = (appsRoot as NSString).appendingPathComponent(uuid)

            // Проверка 1: наличие характерной папки хранилища обоев PosterBoard
            let storePath = (containerPath as NSString).appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore")
            if fm.fileExists(atPath: storePath) {
                return containerPath
            }

            // Проверка 2: метаданные контейнера (MCMIdentifier == com.apple.PosterBoard)
            let metaPath = (containerPath as NSString).appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
            if let dict = NSDictionary(contentsOfFile: metaPath),
               let identifier = dict["MCMMetadataIdentifier"] as? String,
               identifier == "com.apple.PosterBoard" {
                return containerPath
            }
        }
        return nil
    }

    private static func findWritableStore() -> URL? {
        let appsRoot = "/private/var/mobile/Containers/Data/Application"
        let rootGrant = asDict(hd_photos_grant(appsRoot))
        var paths: [String] = []
        if rootGrant.bool("ok"), let container = findPosterBoardContainer(in: appsRoot) {
            paths.append(container + "/Library/Application Support/PRBPosterExtensionDataStore")
        }
        paths.append("/private/var/mobile/Library/Application Support/PRBPosterExtensionDataStore")
        for path in paths {
            if asDict(hd_status(path)).bool("writable") { return URL(fileURLWithPath: path, isDirectory: true) }
            _ = hd_grant(path)
            if asDict(hd_status(path)).bool("writable") { return URL(fileURLWithPath: path, isDirectory: true) }
            _ = hd_fid_grant(path)
            if asDict(hd_status(path)).bool("writable") { return URL(fileURLWithPath: path, isDirectory: true) }
        }
        return nil
    }

}

private func asDict(_ value: Any?) -> [AnyHashable: Any] { value as? [AnyHashable: Any] ?? [:] }
private extension Dictionary where Key == AnyHashable {
    func bool(_ key: String) -> Bool { self[key] as? Bool ?? false }
}
