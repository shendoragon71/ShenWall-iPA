import Foundation
import Combine
import ImageIO
import UniformTypeIdentifiers

struct PasscodeThemeAsset: Codable, Identifiable, Hashable, Sendable {
    let relativePath: String
    let previewPath: String
    let digit: String
    let language: String?
    let subtext: String?
    let isBold: Bool
    let cacheTarget: String?

    var id: String { relativePath }
}

struct PasscodeThemeRecord: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let sourceFilename: String
    let folderName: String
    let importedAt: Date
    let assets: [PasscodeThemeAsset]
    let cacheTargets: [String]

    var digitsPresent: Set<String> { Set(assets.map(\.digit)) }
    var missingDigits: [String] { (0...9).map { String($0) }.filter { !digitsPresent.contains($0) } }
}

enum PasscodeThemeError: LocalizedError {
    case unsupportedFormat
    case archiveTooLarge
    case invalidArchive
    case noKeyImages
    case invalidPNG(String)
    case unsafeLibraryItem
    case missingLibrary

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return String(localized: "passcode_error_format")
        case .archiveTooLarge: return String(localized: "passcode_error_too_large")
        case .invalidArchive: return String(localized: "passcode_error_invalid_archive")
        case .noKeyImages: return String(localized: "passcode_error_no_images")
        case .invalidPNG(let name): return String(format: String(localized: "passcode_error_bad_png"), name)
        case .unsafeLibraryItem: return String(localized: "passcode_error_unsafe_item")
        case .missingLibrary: return String(localized: "passcode_error_missing_library")
        }
    }
}

enum PasscodeThemeParser {
    private static let languagePrefix = try! NSRegularExpression(
        pattern: "^(other|[A-Za-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*)-([0-9])(?:-|$)",
        options: [.caseInsensitive]
    )
    private static let unprefixedDigit = try! NSRegularExpression(pattern: "^([0-9])(?:-|$)")
    private static let fallbackDigit = try! NSRegularExpression(pattern: "(?:^|[-_])([0-9])(?=[-_]|$)")
    private static let appearanceSuffix = try! NSRegularExpression(
        pattern: "--(?:white|black|light|dark|normal)(?:-(bold|regular))?$",
        options: [.caseInsensitive]
    )
    private static let cacheDirectory = try! NSRegularExpression(pattern: "^TelephonyUI(?:-[0-9]+)?$", options: [.caseInsensitive])
    private static let maxPixelDimension = 12_000
    private static let maxPixelCount = 40_000_000
    private static let maxPNGBytes: Int64 = 32 * 1024 * 1024
    private static let maxKeyAssets = 300

    private struct NameParts {
        let digit: String
        let language: String?
        let subtext: String?
        let isBold: Bool
    }

    static func parse(extractedRoot: URL, previewRoot: URL) throws -> [PasscodeThemeAsset] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: extractedRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { throw PasscodeThemeError.noKeyImages }

        var files: [(URL, String, String?)] = []
        var archiveHasTelephonyFolders = false
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            let relative = try relativePath(of: url, under: extractedRoot)
            let target = relative.split(separator: "/").first(where: { isCacheDirectory(String($0)) }).map { String($0) }
            if target != nil { archiveHasTelephonyFolders = true }
            guard url.pathExtension.lowercased() == "png" else { continue }
            files.append((url, relative, target))
        }

        var assets: [PasscodeThemeAsset] = []
        try fm.createDirectory(at: previewRoot, withIntermediateDirectories: true)
        for (url, relative, target) in files {
            if archiveHasTelephonyFolders && target == nil { continue }
            guard let parts = parseName(url.lastPathComponent, allowFallback: target != nil || !archiveHasTelephonyFolders) else { continue }
            guard assets.count < maxKeyAssets else { throw PasscodeThemeError.archiveTooLarge }
            let previewName = String(format: "%03d-%@.png", assets.count, UUID().uuidString)
            let previewURL = previewRoot.appendingPathComponent(previewName)
            try createValidatedPreview(from: url, to: previewURL, relativeName: relative)
            assets.append(PasscodeThemeAsset(
                relativePath: relative,
                previewPath: "previews/" + previewName,
                digit: parts.digit,
                language: parts.language,
                subtext: parts.subtext,
                isBold: parts.isBold,
                cacheTarget: target
            ))
        }
        guard !assets.isEmpty else { throw PasscodeThemeError.noKeyImages }
        return assets.sorted {
            if $0.digit != $1.digit { return $0.digit < $1.digit }
            if $0.isBold != $1.isBold { return !$0.isBold }
            if ($0.language ?? "") != ($1.language ?? "") { return ($0.language ?? "") < ($1.language ?? "") }
            return $0.relativePath < $1.relativePath
        }
    }

    private static func parseName(_ filename: String, allowFallback: Bool) -> NameParts? {
        let ext = (filename as NSString).pathExtension
        guard ext.lowercased() == "png" else { return nil }
        let stem = (filename as NSString).deletingPathExtension
        var working = stem
        var isBold = false
        if let suffix = appearanceSuffix.firstMatch(in: working, range: NSRange(working.startIndex..<working.endIndex, in: working)),
           let range = Range(suffix.range, in: working) {
            let suffixText = String(working[range]).lowercased()
            isBold = suffixText.contains("bold")
            working.removeSubrange(range)
        }

        let range = NSRange(working.startIndex..<working.endIndex, in: working)
        var digit: String?
        var language: String?
        var remainderStart: String.Index?
        if let match = languagePrefix.firstMatch(in: working, range: range),
           let digitRange = Range(match.range(at: 2), in: working),
           let wholeRange = Range(match.range, in: working) {
            digit = String(working[digitRange])
            if let languageRange = Range(match.range(at: 1), in: working) {
                language = String(working[languageRange]).replacingOccurrences(of: "_", with: "-").lowercased()
            }
            remainderStart = wholeRange.upperBound
        } else if let match = unprefixedDigit.firstMatch(in: working, range: range),
                  let digitRange = Range(match.range(at: 1), in: working),
                  let wholeRange = Range(match.range, in: working) {
            digit = String(working[digitRange])
            remainderStart = wholeRange.upperBound
        } else if allowFallback,
                  let match = fallbackDigit.firstMatch(in: working, range: range),
                  let digitRange = Range(match.range(at: 1), in: working) {
            digit = String(working[digitRange])
            remainderStart = digitRange.upperBound
        }
        guard let parsedDigit = digit, let start = remainderStart else { return nil }
        var tail = String(working[start...])
        while tail.hasPrefix("-") || tail.hasPrefix("_") { tail.removeFirst() }
        if let marker = tail.range(of: "--") { tail = String(tail[..<marker.lowerBound]) }
        let subtext = tail.trimmingCharacters(in: .whitespacesAndNewlines)
        return NameParts(digit: parsedDigit, language: language, subtext: subtext.isEmpty ? nil : subtext, isBold: isBold)
    }

    private static func createValidatedPreview(from source: URL, to destination: URL, relativeName: String) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: source.path)
        guard let size = attrs[.size] as? NSNumber, size.int64Value > 0, size.int64Value <= maxPNGBytes,
              let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let type = CGImageSourceGetType(imageSource) as String?, type == UTType.png.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.intValue > 0, height.intValue > 0,
              width.intValue <= maxPixelDimension, height.intValue <= maxPixelDimension,
              Int64(width.intValue) * Int64(height.intValue) <= Int64(maxPixelCount),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 512
              ] as CFDictionary),
              let destinationImage = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw PasscodeThemeError.invalidPNG(relativeName)
        }
        CGImageDestinationAddImage(destinationImage, thumbnail, nil)
        guard CGImageDestinationFinalize(destinationImage) else {
            try? FileManager.default.removeItem(at: destination)
            throw PasscodeThemeError.invalidPNG(relativeName)
        }
    }

    private static func relativePath(of url: URL, under root: URL) throws -> String {
        let rootPath = root.standardizedFileURL.path + "/"
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath) else { throw PasscodeThemeError.unsafeLibraryItem }
        let relative = String(path.dropFirst(rootPath.count))
        let components = relative.split(separator: "/", omittingEmptySubsequences: false)
        guard !relative.isEmpty, !components.contains(where: { $0 == "." || $0 == ".." || $0.isEmpty }) else {
            throw PasscodeThemeError.unsafeLibraryItem
        }
        return relative
    }

    private static func isCacheDirectory(_ component: String) -> Bool {
        let range = NSRange(component.startIndex..<component.endIndex, in: component)
        return cacheDirectory.firstMatch(in: component, range: range) != nil
    }
}

enum PasscodeThemeImporter {
    private static let maxArchiveBytes: Int64 = 128 * 1024 * 1024
    private static let manifestName = "theme.json"

    static func importTheme(from source: URL, into libraryRoot: URL) throws -> PasscodeThemeRecord {
        let ext = source.pathExtension.lowercased()
        guard ["passthm", "pastthm", "passtheme", "zip"].contains(ext) else { throw PasscodeThemeError.unsupportedFormat }
        let fm = FileManager.default
        try fm.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        let id = UUID().uuidString.lowercased()
        let staging = libraryRoot.appendingPathComponent(".staging-\(id)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }

        let safeFilename = source.lastPathComponent.isEmpty ? "Theme.\(ext)" : source.lastPathComponent
        let archive = staging.appendingPathComponent(safeFilename)
        var coordinatorError: NSError?
        var copyError: Error?
        var oversizedSource = false
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                let sourceAttributes = try fm.attributesOfItem(atPath: coordinatedURL.path)
                guard (sourceAttributes[.type] as? FileAttributeType) == .typeRegular,
                      let sourceSize = sourceAttributes[.size] as? NSNumber,
                      sourceSize.int64Value > 0, sourceSize.int64Value <= maxArchiveBytes else {
                    oversizedSource = true
                    return
                }
                try fm.copyItem(at: coordinatedURL, to: archive)
            } catch { copyError = error }
        }
        if let error = coordinatorError { throw error }
        if oversizedSource { throw PasscodeThemeError.archiveTooLarge }
        if let error = copyError { throw error }
        guard let size = try? fm.attributesOfItem(atPath: archive.path)[.size] as? NSNumber,
              size.int64Value > 0, size.int64Value <= maxArchiveBytes else { throw PasscodeThemeError.archiveTooLarge }

        let extracted = staging.appendingPathComponent("assets", isDirectory: true)
        do {
            try TendiesZipExtractor.extract(zipURL: archive, to: extracted)
        } catch {
            throw PasscodeThemeError.invalidArchive
        }
        let previewRoot = staging.appendingPathComponent("previews", isDirectory: true)
        let assets = try PasscodeThemeParser.parse(extractedRoot: extracted, previewRoot: previewRoot)
        let targets = Array(Set(assets.compactMap(\.cacheTarget))).sorted()
        let record = PasscodeThemeRecord(
            id: id,
            name: source.deletingPathExtension().lastPathComponent,
            sourceFilename: safeFilename,
            folderName: id,
            importedAt: Date(),
            assets: assets,
            cacheTargets: targets
        )
        let manifest = staging.appendingPathComponent(manifestName)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(record).write(to: manifest, options: .atomic)
        let destination = libraryRoot.appendingPathComponent(id, isDirectory: true)
        guard !fm.fileExists(atPath: destination.path) else { throw PasscodeThemeError.unsafeLibraryItem }
        try fm.moveItem(at: staging, to: destination)
        return record
    }

    static func loadLibrary(at root: URL) throws -> [PasscodeThemeRecord] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return [] }
        let folders = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [])
        for folder in folders where folder.lastPathComponent.hasPrefix(".staging-") {
            try? fm.removeItem(at: folder)
        }
        var records: [PasscodeThemeRecord] = []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for folder in folders {
            guard let values = try? folder.resourceValues(forKeys: [.isDirectoryKey]), values.isDirectory == true,
                  folder.lastPathComponent.range(of: "^[0-9a-fA-F-]{36}$", options: .regularExpression) != nil else { continue }
            let manifest = folder.appendingPathComponent(manifestName)
            guard let data = try? Data(contentsOf: manifest),
                  let record = try? decoder.decode(PasscodeThemeRecord.self, from: data),
                  record.id == folder.lastPathComponent,
                  record.folderName == folder.lastPathComponent,
                  validateRecord(record, in: root) else { continue }
            records.append(record)
        }
        return records.sorted { $0.importedAt > $1.importedAt }
    }

    static func remove(_ record: PasscodeThemeRecord, from root: URL) throws {
        guard record.folderName == record.id,
              record.folderName.range(of: "^[0-9a-fA-F-]{36}$", options: .regularExpression) != nil else {
            throw PasscodeThemeError.unsafeLibraryItem
        }
        let folder = root.appendingPathComponent(record.folderName, isDirectory: true).standardizedFileURL
        guard folder.deletingLastPathComponent() == root.standardizedFileURL else { throw PasscodeThemeError.unsafeLibraryItem }
        try FileManager.default.removeItem(at: folder)
    }

    private static func validateRecord(_ record: PasscodeThemeRecord, in root: URL) -> Bool {
        guard record.assets.count <= 300, !record.assets.isEmpty,
              validRelative(record.sourceFilename), !record.sourceFilename.contains("/"),
              validRelative(record.folderName) else { return false }
        let themeFolder = root.appendingPathComponent(record.folderName, isDirectory: true).standardizedFileURL
        let archive = themeFolder.appendingPathComponent(record.sourceFilename).standardizedFileURL
        guard archive.path.hasPrefix(themeFolder.path + "/"), FileManager.default.fileExists(atPath: archive.path) else { return false }
        return record.assets.allSatisfy { asset in
            guard validRelative(asset.relativePath), validRelative(asset.previewPath) else { return false }
            let folder = root.appendingPathComponent(record.folderName, isDirectory: true).standardizedFileURL
            let original = folder.appendingPathComponent("assets").appendingPathComponent(asset.relativePath).standardizedFileURL
            let preview = folder.appendingPathComponent(asset.previewPath).standardizedFileURL
            return original.path.hasPrefix(folder.path + "/") && preview.path.hasPrefix(folder.path + "/") &&
                FileManager.default.fileExists(atPath: original.path) && FileManager.default.fileExists(atPath: preview.path)
        }
    }

    private static func validRelative(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\") else { return false }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return !components.isEmpty && !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
    }
}

@MainActor
final class PasscodeThemeLibrary: ObservableObject {
    @Published private(set) var themes: [PasscodeThemeRecord] = []
    @Published private(set) var isImporting = false
    @Published internal(set) var isSystemOperationInProgress = false
    @Published internal(set) var hasSystemBackup = false
    @Published var statusMessage: String?

    let root: URL
    let backupRoot = PasscodeThemeSystemInstaller.defaultBackupRoot

    init(root: URL? = nil) {
        if let root {
            self.root = root
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.root = support.appendingPathComponent("ShenWall/PasscodeThemes", isDirectory: true)
        }
        hasSystemBackup = PasscodeThemeSystemInstaller.hasPendingRestore(backupRoot: backupRoot)
        reload()
    }

    func add(url: URL) {
        guard !isImporting else { return }
        isImporting = true
        statusMessage = nil
        let libraryRoot = root
        let scopedAccess = url.startAccessingSecurityScopedResource()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { if scopedAccess { url.stopAccessingSecurityScopedResource() } }
            do {
                let record = try PasscodeThemeImporter.importTheme(from: url, into: libraryRoot)
                DispatchQueue.main.async {
                    self?.themes.insert(record, at: 0)
                    self?.isImporting = false
                    self?.statusMessage = String(localized: "passcode_import_success")
                }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async {
                    self?.isImporting = false
                    self?.statusMessage = message
                }
            }
        }
    }

    func remove(_ theme: PasscodeThemeRecord) {
        guard !isSystemOperationInProgress else { return }
        do {
            try PasscodeThemeImporter.remove(theme, from: root)
            themes.removeAll { $0.id == theme.id }
            statusMessage = String(localized: "passcode_delete_success")
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func reload() {
        do {
            themes = try PasscodeThemeImporter.loadLibrary(at: root)
        } catch {
            statusMessage = String(localized: "passcode_error_missing_library")
        }
        hasSystemBackup = PasscodeThemeSystemInstaller.hasPendingRestore(backupRoot: backupRoot)
    }

    func previewAsset(for theme: PasscodeThemeRecord, digit: String) -> PasscodeThemeAsset? {
        let matches = theme.assets.filter { $0.digit == digit }
        guard !matches.isEmpty else { return nil }
        let preferredLanguage = Locale.current.languageCode?.lowercased() ?? "en"
        return matches.min { score($0, language: preferredLanguage) < score($1, language: preferredLanguage) }
    }

    func previewURL(for theme: PasscodeThemeRecord, digit: String) -> URL? {
        guard let asset = previewAsset(for: theme, digit: digit) else { return nil }
        return root.appendingPathComponent(theme.folderName, isDirectory: true).appendingPathComponent(asset.previewPath)
    }

    private func score(_ asset: PasscodeThemeAsset, language: String) -> Int {
        let keyLanguage = asset.language?.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init)?.lowercased()
        let languageScore: Int
        if keyLanguage == language { languageScore = 0 }
        else if keyLanguage == "en" { languageScore = 1 }
        else if keyLanguage == "other" { languageScore = 2 }
        else if keyLanguage == nil { languageScore = 3 }
        else { languageScore = 4 }
        return languageScore * 2 + (asset.isBold ? 1 : 0)
    }
}
