import Foundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers
import Darwin

protocol PasscodeThemeSystemAccess {
    func beginAccess(to directory: URL) throws -> Int64?
    func endAccess(_ handle: Int64)
}

enum PasscodeThemeInstallerError: LocalizedError {
    case backendUnavailable
    case accessDenied(String)
    case unexpectedTarget
    case unsupportedCacheTarget(String)
    case incompleteTheme
    case unsafeAsset
    case activeBackupExists
    case invalidBackup
    case backupTooLarge
    case fileConflict(String)
    case applyRollbackFailed(String)
    case backupCleanupFailed

    var errorDescription: String? {
        switch self {
        case .backendUnavailable:
            return String(localized: "passcode_backend_unavailable")
        case .accessDenied(let target):
            return String(format: String(localized: "passcode_access_denied"), target)
        case .unexpectedTarget:
            return String(localized: "passcode_unexpected_target")
        case .unsupportedCacheTarget(let target):
            return String(format: String(localized: "passcode_unsupported_target"), target)
        case .incompleteTheme:
            return String(localized: "passcode_incomplete_theme")
        case .unsafeAsset:
            return String(localized: "passcode_unsafe_asset")
        case .activeBackupExists:
            return String(localized: "passcode_restore_first")
        case .invalidBackup:
            return String(localized: "passcode_invalid_backup")
        case .backupTooLarge:
            return String(localized: "passcode_backup_too_large")
        case .fileConflict(let path):
            return String(format: String(localized: "passcode_file_conflict"), path)
        case .applyRollbackFailed(let detail):
            return String(format: String(localized: "passcode_rollback_failed"), detail)
        case .backupCleanupFailed:
            return String(localized: "passcode_backup_cleanup_failed")
        }
    }
}

struct PasscodeThemeApplyReport: Sendable {
    let writtenFiles: Int
    let installedTargets: [String]
    let skippedIncompleteTargets: [String]
}

struct PasscodeThemeRestoreReport: Sendable {
    let restoredEntries: Int
}

/// Transactional file-level install/restore for the narrowly allow-listed
/// TelephonyUI cache directories. File writes are verified, but cache reload
/// and visual activation are intentionally not claimed.
struct PasscodeThemeSystemInstaller {
    static let systemCacheRoot = URL(fileURLWithPath: "/private/var/mobile/Library/Caches", isDirectory: true)
    static let defaultBackupRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        .appendingPathComponent("ShenWall/PasscodeThemeSystem", isDirectory: true)

    private static let supportedTargets: Set<String> = ["TelephonyUI-8", "TelephonyUI-9", "TelephonyUI-10"]
    private static let maxAssetBytes: Int64 = 32 * 1024 * 1024
    private static let maxBackupBytes: Int64 = 256 * 1024 * 1024
    private static let activeDirectoryName = "active"

    private enum TransactionState: String, Codable {
        case applying
        case active
        case restoring
        case restored
    }

    private struct Transaction: Codable {
        let formatVersion: Int
        let id: String
        let themeID: String
        let createdAt: Date
        var state: TransactionState
        let entries: [Entry]
    }

    private struct Entry: Codable {
        let target: String
        let filename: String
        let backupFilename: String?
        let originalDigest: String?
        let originalPermissions: Int?
        let originalModificationDate: Date?
        let installedDigest: String
    }

    private struct PlannedFile {
        let target: String
        let filename: String
        let sourceURL: URL
        let digest: String
    }

    private enum FileKind {
        case missing
        case regular(size: Int64)
        case directory
        case symbolicLink
        case other
    }

    static func hasPendingRestore(backupRoot: URL = defaultBackupRoot) -> Bool {
        let active = backupRoot.appendingPathComponent(activeDirectoryName, isDirectory: true)
        guard let activeKind = try? fileKind(at: active) else { return true }
        switch activeKind {
        case .missing:
            return false
        case .directory:
            guard let transaction = try? loadTransaction(in: active) else { return true }
            return transaction.state != .restored
        case .regular, .symbolicLink, .other:
            return true
        }
    }

    static func apply(
        theme: PasscodeThemeRecord,
        libraryRoot: URL,
        backupRoot: URL = defaultBackupRoot,
        cacheRoot: URL = systemCacheRoot,
        access: PasscodeThemeSystemAccess
    ) throws -> PasscodeThemeApplyReport {
        let backupRoot = backupRoot.standardizedFileURL
        try ensureDirectory(backupRoot)
        let active = backupRoot.appendingPathComponent(activeDirectoryName, isDirectory: true)
        if case .directory = try fileKind(at: active) {
            let oldTransaction = try loadTransaction(in: active)
            guard oldTransaction.state == .restored else { throw PasscodeThemeInstallerError.activeBackupExists }
            do { try FileManager.default.removeItem(at: active) }
            catch { throw PasscodeThemeInstallerError.backupCleanupFailed }
        }

        let plan = try makePlan(theme: theme, libraryRoot: libraryRoot)
        try validateCacheRoot(cacheRoot)
        let accessHandles = try acquireAccess(to: plan.targets, cacheRoot: cacheRoot, access: access)
        defer { accessHandles.reversed().forEach(access.endAccess) }

        let transactionID = UUID().uuidString.lowercased()
        let staging = backupRoot.appendingPathComponent(".staging-\(transactionID)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        do {
            let originals = staging.appendingPathComponent("originals", isDirectory: true)
            try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: false)
            var backupBytes: Int64 = 0
            var entries: [Entry] = []

            for (index, file) in plan.files.enumerated() {
                let destination = try targetFile(target: file.target, filename: file.filename, cacheRoot: cacheRoot)
                let backupName = String(format: "%04d-%@.bin", index, UUID().uuidString.lowercased())
                switch try fileKind(at: destination) {
                case .missing:
                    entries.append(Entry(target: file.target, filename: file.filename, backupFilename: nil,
                                         originalDigest: nil, originalPermissions: nil, originalModificationDate: nil,
                                         installedDigest: file.digest))
                case .regular(let size):
                    guard size >= 0, size <= maxAssetBytes,
                          let original = try readRegularFile(at: destination, maxBytes: maxAssetBytes) else {
                        throw PasscodeThemeInstallerError.backupTooLarge
                    }
                    backupBytes += Int64(original.count)
                    guard backupBytes <= maxBackupBytes else { throw PasscodeThemeInstallerError.backupTooLarge }
                    let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
                    guard let owner = attributes[.ownerAccountID] as? NSNumber,
                          owner.uint32Value == getuid(),
                          let permissions = attributes[.posixPermissions] as? NSNumber,
                          (permissions.intValue & 0o400) != 0,
                          let modificationDate = attributes[.modificationDate] as? Date else {
                        throw PasscodeThemeInstallerError.unsafeAsset
                    }
                    let backupURL = originals.appendingPathComponent(backupName)
                    try original.write(to: backupURL, options: .atomic)
                    entries.append(Entry(target: file.target, filename: file.filename, backupFilename: backupName,
                                         originalDigest: digest(original), originalPermissions: permissions.intValue,
                                         originalModificationDate: modificationDate, installedDigest: file.digest))
                case .directory, .symbolicLink, .other:
                    throw PasscodeThemeInstallerError.unsafeAsset
                }
            }

            var transaction = Transaction(formatVersion: 1, id: transactionID, themeID: theme.id,
                                          createdAt: Date(), state: .applying, entries: entries)
            try save(transaction, in: staging)
            try FileManager.default.moveItem(at: staging, to: active)

            do {
                for file in plan.files {
                    let destination = try targetFile(target: file.target, filename: file.filename, cacheRoot: cacheRoot)
                    guard let entry = entries.first(where: { $0.target == file.target && $0.filename == file.filename }) else {
                        throw PasscodeThemeInstallerError.invalidBackup
                    }
                    try ensureMatchesExpectedOriginal(file, entry: entry, at: destination)
                    guard let sourceData = try readRegularFile(at: file.sourceURL, maxBytes: maxAssetBytes),
                          digest(sourceData) == file.digest else {
                        throw PasscodeThemeInstallerError.unsafeAsset
                    }
                    try sourceData.write(to: destination, options: .atomic)
                    guard let readBack = try readRegularFile(at: destination, maxBytes: maxAssetBytes),
                          digest(readBack) == file.digest else {
                        throw PasscodeThemeInstallerError.fileConflict(file.target + "/" + file.filename)
                    }
                }
                transaction.state = .active
                try save(transaction, in: active)
            } catch {
                do {
                    try restoreTransaction(in: active, cacheRoot: cacheRoot, access: access, allowPartial: true)
                    try FileManager.default.removeItem(at: active)
                } catch {
                    transaction.state = .restoring
                    try? save(transaction, in: active)
                    throw PasscodeThemeInstallerError.applyRollbackFailed(error.localizedDescription)
                }
                throw error
            }

            return PasscodeThemeApplyReport(writtenFiles: plan.files.count,
                                            installedTargets: plan.targets,
                                            skippedIncompleteTargets: plan.skippedTargets)
        } catch {
            if FileManager.default.fileExists(atPath: staging.path) {
                try? FileManager.default.removeItem(at: staging)
            }
            throw error
        }
    }

    static func restore(
        backupRoot: URL = defaultBackupRoot,
        cacheRoot: URL = systemCacheRoot,
        access: PasscodeThemeSystemAccess
    ) throws -> PasscodeThemeRestoreReport {
        let active = backupRoot.standardizedFileURL.appendingPathComponent(activeDirectoryName, isDirectory: true)
        let transaction = try loadTransaction(in: active)
        guard transaction.state != .restored else {
            do { try FileManager.default.removeItem(at: active) }
            catch { throw PasscodeThemeInstallerError.backupCleanupFailed }
            return PasscodeThemeRestoreReport(restoredEntries: 0)
        }
        try restoreTransaction(in: active, cacheRoot: cacheRoot, access: access, allowPartial: transaction.state != .active)
        do { try FileManager.default.removeItem(at: active) }
        catch { throw PasscodeThemeInstallerError.backupCleanupFailed }
        return PasscodeThemeRestoreReport(restoredEntries: transaction.entries.count)
    }

    private struct Plan {
        let files: [PlannedFile]
        let targets: [String]
        let skippedTargets: [String]
    }

    private static func makePlan(theme: PasscodeThemeRecord, libraryRoot: URL) throws -> Plan {
        guard theme.id == theme.folderName,
              UUID(uuidString: theme.id) != nil,
              theme.assets.count <= 300, !theme.assets.isEmpty else {
            throw PasscodeThemeInstallerError.incompleteTheme
        }
        let declaredTargets = Set(theme.assets.compactMap(\.cacheTarget))
        guard !declaredTargets.isEmpty, declaredTargets.count == Set(theme.assets.map { $0.cacheTarget ?? "" }).count else {
            throw PasscodeThemeInstallerError.incompleteTheme
        }
        for target in declaredTargets where !supportedTargets.contains(target) {
            throw PasscodeThemeInstallerError.unsupportedCacheTarget(target)
        }

        let supportedDigits = Set((0...9).map { String($0) })
        for asset in theme.assets {
            guard supportedDigits.contains(asset.digit),
                  let target = asset.cacheTarget,
                  supportedTargets.contains(target),
                  validArchivePath(asset.relativePath),
                  let targetIndex = asset.relativePath.split(separator: "/").firstIndex(where: { String($0) == target }) else {
                throw PasscodeThemeInstallerError.unsafeAsset
            }
            let components = asset.relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard targetIndex < components.count - 1,
                  components.last.map(validFilename) == true else {
                throw PasscodeThemeInstallerError.unsafeAsset
            }
        }

        let completeTargets = declaredTargets.filter { target in
            let digits = Set(theme.assets.filter { $0.cacheTarget == target }.map(\.digit))
            return supportedDigits.isSubset(of: digits)
        }.sorted()
        guard !completeTargets.isEmpty else { throw PasscodeThemeInstallerError.incompleteTheme }
        let skippedTargets = declaredTargets.subtracting(completeTargets).sorted()
        let filesToInstall = theme.assets.filter { completeTargets.contains($0.cacheTarget ?? "") }
        guard Set(filesToInstall.map { ($0.cacheTarget ?? "") + "/" + URL(fileURLWithPath: $0.relativePath).lastPathComponent }).count == filesToInstall.count else {
            throw PasscodeThemeInstallerError.unsafeAsset
        }

        var files: [PlannedFile] = []
        for asset in filesToInstall {
            guard let target = asset.cacheTarget,
                  validArchivePath(asset.relativePath),
                  let filename = asset.relativePath.split(separator: "/").last.map(String.init) else {
                throw PasscodeThemeInstallerError.unsafeAsset
            }
            let themeFolder = libraryRoot.appendingPathComponent(theme.folderName, isDirectory: true).standardizedFileURL
            let assetsFolder = themeFolder.appendingPathComponent("assets", isDirectory: true)
            let source = try safeThemeAsset(relativePath: asset.relativePath, themeFolder: themeFolder, assetsFolder: assetsFolder)
            guard case .regular(let size) = try fileKind(at: source), size > 0, size <= maxAssetBytes,
                  let data = try readRegularFile(at: source, maxBytes: maxAssetBytes), isPNG(data) else {
                throw PasscodeThemeInstallerError.unsafeAsset
            }
            files.append(PlannedFile(target: target, filename: filename, sourceURL: source, digest: digest(data)))
        }
        guard !files.isEmpty else { throw PasscodeThemeInstallerError.incompleteTheme }
        return Plan(files: files.sorted {
            $0.target == $1.target ? $0.filename < $1.filename : $0.target < $1.target
        }, targets: completeTargets, skippedTargets: skippedTargets)
    }

    private static func safeThemeAsset(relativePath: String, themeFolder: URL, assetsFolder: URL) throws -> URL {
        guard case .directory = try fileKind(at: themeFolder),
              case .directory = try fileKind(at: assetsFolder),
              validArchivePath(relativePath) else { throw PasscodeThemeInstallerError.unsafeAsset }
        var current = assetsFolder
        let components = relativePath.split(separator: "/").map(String.init)
        for (index, component) in components.enumerated() {
            current.appendPathComponent(component, isDirectory: index < components.count - 1)
            let kind = try fileKind(at: current)
            if index == components.count - 1 {
                guard case .regular = kind else { throw PasscodeThemeInstallerError.unsafeAsset }
            } else {
                guard case .directory = kind else { throw PasscodeThemeInstallerError.unsafeAsset }
            }
        }
        return current
    }

    private static func targetFile(target: String, filename: String, cacheRoot: URL) throws -> URL {
        guard supportedTargets.contains(target), validFilename(filename),
              case .directory = try fileKind(at: cacheRoot),
              case .directory = try fileKind(at: cacheRoot.appendingPathComponent(target, isDirectory: true)) else {
            throw PasscodeThemeInstallerError.unsafeAsset
        }
        return cacheRoot.appendingPathComponent(target, isDirectory: true)
            .appendingPathComponent(filename, isDirectory: false)
    }

    private static func acquireAccess(
        to targets: [String],
        cacheRoot: URL,
        access: PasscodeThemeSystemAccess
    ) throws -> [Int64] {
        var handles: [Int64] = []
        do {
            for target in targets {
                let directory = cacheRoot.appendingPathComponent(target, isDirectory: true)
                guard case .directory = try fileKind(at: directory) else {
                    throw PasscodeThemeInstallerError.accessDenied(target)
                }
                if let handle = try access.beginAccess(to: directory) { handles.append(handle) }
            }
            return handles
        } catch {
            handles.reversed().forEach(access.endAccess)
            throw error
        }
    }

    private static func restoreTransaction(
        in transactionDirectory: URL,
        cacheRoot: URL,
        access: PasscodeThemeSystemAccess,
        allowPartial: Bool
    ) throws {
        var transaction = try loadTransaction(in: transactionDirectory)
        guard transaction.state != .restored else { return }
        try validate(transaction)
        try validateCacheRoot(cacheRoot)
        let originalsDirectory = transactionDirectory.appendingPathComponent("originals", isDirectory: true)
        guard case .directory = try fileKind(at: originalsDirectory) else {
            throw PasscodeThemeInstallerError.invalidBackup
        }
        let targets = Array(Set(transaction.entries.map(\.target))).sorted()
        let accessHandles = try acquireAccess(to: targets, cacheRoot: cacheRoot, access: access)
        defer { accessHandles.reversed().forEach(access.endAccess) }

        for entry in transaction.entries {
            let url = try targetFile(target: entry.target, filename: entry.filename, cacheRoot: cacheRoot)
            let current = try currentDigest(at: url)
            let originalIsCurrent = entry.originalDigest == current && (entry.originalDigest != nil || current == nil)
            let installedIsCurrent = entry.installedDigest == current
            if allowPartial {
                guard originalIsCurrent || installedIsCurrent else {
                    throw PasscodeThemeInstallerError.fileConflict(entry.target + "/" + entry.filename)
                }
            } else if !installedIsCurrent {
                throw PasscodeThemeInstallerError.fileConflict(entry.target + "/" + entry.filename)
            }
        }

        transaction.state = .restoring
        try save(transaction, in: transactionDirectory)
        for entry in transaction.entries {
            let url = try targetFile(target: entry.target, filename: entry.filename, cacheRoot: cacheRoot)
            if try originalStateMatches(entry, at: url) { continue }
            let current = try currentDigest(at: url)

            if let backupFilename = entry.backupFilename, let expectedDigest = entry.originalDigest {
                guard validBackupFilename(backupFilename),
                      let originalPermissions = entry.originalPermissions,
                      let originalModificationDate = entry.originalModificationDate,
                      let original = try readRegularFile(at: transactionDirectory.appendingPathComponent("originals", isDirectory: true).appendingPathComponent(backupFilename), maxBytes: maxAssetBytes),
                      digest(original) == expectedDigest else { throw PasscodeThemeInstallerError.invalidBackup }
                try original.write(to: url, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: originalPermissions,
                                                       .modificationDate: originalModificationDate],
                                                      ofItemAtPath: url.path)
                guard try originalStateMatches(entry, at: url) else {
                    throw PasscodeThemeInstallerError.fileConflict(entry.target + "/" + entry.filename)
                }
            } else {
                guard current == entry.installedDigest else {
                    throw PasscodeThemeInstallerError.fileConflict(entry.target + "/" + entry.filename)
                }
                try FileManager.default.removeItem(at: url)
                guard try currentDigest(at: url) == nil else {
                    throw PasscodeThemeInstallerError.fileConflict(entry.target + "/" + entry.filename)
                }
            }
        }
        transaction.state = .restored
        try save(transaction, in: transactionDirectory)
    }

    private static func ensureMatchesExpectedOriginal(_ file: PlannedFile, entry: Entry, at url: URL) throws {
        let actual = try currentDigest(at: url)
        guard actual == entry.originalDigest else {
            throw PasscodeThemeInstallerError.fileConflict(file.target + "/" + file.filename)
        }
    }

    private static func validate(_ transaction: Transaction) throws {
        guard transaction.formatVersion == 1,
              UUID(uuidString: transaction.id) != nil,
              transaction.entries.count <= 300,
              !transaction.entries.isEmpty else { throw PasscodeThemeInstallerError.invalidBackup }
        var unique = Set<String>()
        for entry in transaction.entries {
            guard supportedTargets.contains(entry.target), validFilename(entry.filename),
                  (entry.originalDigest == nil) == (entry.backupFilename == nil),
                  (entry.backupFilename.map(validBackupFilename) ?? (entry.originalDigest == nil)),
                  (entry.originalDigest == nil) == (entry.originalPermissions == nil),
                  (entry.originalDigest == nil) == (entry.originalModificationDate == nil),
                  entry.installedDigest.count == 64,
                  entry.originalDigest == nil || entry.originalDigest?.count == 64 else {
                throw PasscodeThemeInstallerError.invalidBackup
            }
            guard unique.insert(entry.target + "/" + entry.filename).inserted else {
                throw PasscodeThemeInstallerError.invalidBackup
            }
        }
    }

    private static func loadTransaction(in directory: URL) throws -> Transaction {
        guard case .directory = try fileKind(at: directory) else { throw PasscodeThemeInstallerError.invalidBackup }
        let manifest = directory.appendingPathComponent("transaction.json")
        guard case .regular = try fileKind(at: manifest),
              let data = try? Data(contentsOf: manifest),
              let transaction = try? JSONDecoder().decode(Transaction.self, from: data) else {
            throw PasscodeThemeInstallerError.invalidBackup
        }
        try validate(transaction)
        return transaction
    }

    private static func save(_ transaction: Transaction, in directory: URL) throws {
        try JSONEncoder().encode(transaction).write(to: directory.appendingPathComponent("transaction.json"), options: .atomic)
    }

    private static func validateCacheRoot(_ cacheRoot: URL) throws {
        let root = cacheRoot.standardizedFileURL
        if root.path == systemCacheRoot.standardizedFileURL.path {
            for path in ["/private", "/private/var", "/private/var/mobile",
                         "/private/var/mobile/Library", systemCacheRoot.path] {
                guard case .directory = try fileKind(at: URL(fileURLWithPath: path, isDirectory: true)) else {
                    throw PasscodeThemeInstallerError.accessDenied(URL(fileURLWithPath: path).lastPathComponent)
                }
            }
        } else if case .directory = try fileKind(at: root) {
            // Injectable roots are used only by isolated filesystem tests.
        } else {
            throw PasscodeThemeInstallerError.accessDenied(root.lastPathComponent)
        }
    }

    private static func ensureDirectory(_ url: URL) throws {
        switch try fileKind(at: url) {
        case .directory: return
        case .missing: try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        default: throw PasscodeThemeInstallerError.invalidBackup
        }
    }

    private static func fileKind(at url: URL) throws -> FileKind {
        var info = stat()
        let result = url.path.withCString { lstat($0, &info) }
        if result == 0 {
            let type = info.st_mode & mode_t(S_IFMT)
            if type == mode_t(S_IFREG) { return .regular(size: Int64(info.st_size)) }
            if type == mode_t(S_IFDIR) { return .directory }
            if type == mode_t(S_IFLNK) { return .symbolicLink }
            return .other
        }
        if errno == ENOENT { return .missing }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private static func readRegularFile(at url: URL, maxBytes: Int64) throws -> Data? {
        guard case .regular(let size) = try fileKind(at: url) else { return nil }
        guard size >= 0, size <= maxBytes else { throw PasscodeThemeInstallerError.backupTooLarge }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard Int64(data.count) == size else { throw PasscodeThemeInstallerError.fileConflict(url.lastPathComponent) }
        return data
    }

    private static func originalStateMatches(_ entry: Entry, at url: URL) throws -> Bool {
        guard let expectedDigest = entry.originalDigest else {
            return try currentDigest(at: url) == nil
        }
        guard try currentDigest(at: url) == expectedDigest,
              let expectedPermissions = entry.originalPermissions,
              let expectedDate = entry.originalModificationDate else { return false }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let actualPermissions = attributes[.posixPermissions] as? NSNumber,
              let actualDate = attributes[.modificationDate] as? Date else { return false }
        return actualPermissions.intValue == expectedPermissions &&
            abs(actualDate.timeIntervalSince(expectedDate)) < 1.0
    }

    private static func currentDigest(at url: URL) throws -> String? {
        switch try fileKind(at: url) {
        case .missing: return nil
        case .regular(let size):
            guard size <= maxAssetBytes, let data = try readRegularFile(at: url, maxBytes: maxAssetBytes) else {
                throw PasscodeThemeInstallerError.unsafeAsset
            }
            return digest(data)
        case .directory, .symbolicLink, .other:
            throw PasscodeThemeInstallerError.unsafeAsset
        }
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func isPNG(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              type == UTType.png.identifier,
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.intValue > 0, height.intValue > 0,
              width.intValue <= 12_000, height.intValue <= 12_000,
              Int64(width.intValue) * Int64(height.intValue) <= 40_000_000,
              CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else { return false }
        return true
    }

    private static func validArchivePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"),
              !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return false }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return !components.isEmpty && !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
    }

    private static func validFilename(_ filename: String) -> Bool {
        !filename.isEmpty && filename != "." && filename != ".." &&
        !filename.contains("/") && !filename.contains("\\") && filename.utf8.count <= 180 &&
        !filename.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) &&
        !filename.hasPrefix(".") && filename.lowercased().hasSuffix(".png")
    }

    private static func validBackupFilename(_ filename: String) -> Bool {
        filename.range(of: "^[0-9]{4}-[0-9a-f-]{36}\\.bin$", options: .regularExpression) != nil
    }
}
