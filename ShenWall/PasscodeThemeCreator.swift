import Foundation
import Combine
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Safe, local-only creator for .passthm archives. It does not flash or access
/// system caches; the generated archive can be exported to Files or imported
/// back into ShenWall.
enum PasscodeThemeCreatorMode: String, CaseIterable, Identifiable {
    case posterSlice
    case individualKeys

    var id: String { rawValue }
}

enum PasscodeThemeMarkerSize: String, CaseIterable, Identifiable {
    case big
    case small

    var id: String { rawValue }
    var archiveMarker: String { "_" + rawValue }
}

enum PasscodeThemeCreatorError: LocalizedError {
    case invalidImage
    case imageTooLarge
    case noArtwork
    case unsafeName
    case archiveTooLarge
    case archiveWriteFailed
    case unsafeThemeAsset

    var errorDescription: String? {
        switch self {
        case .invalidImage: return "The selected file is not a supported image."
        case .imageTooLarge: return "The selected image exceeds the safe size limit."
        case .noArtwork: return "Choose a poster or add at least one key image before exporting."
        case .unsafeName: return "The theme name cannot be used as a file name."
        case .archiveTooLarge: return "The exported theme exceeds the safe archive size limit."
        case .archiveWriteFailed: return "The .passthm archive could not be written."
        case .unsafeThemeAsset: return "The selected theme contains an unsafe asset path."
        }
    }
}

/// Builds preview crops and interoperable .passthm ZIP files from local images.
/// Poster geometry follows the 3 x 4 numeric keypad; missing individual keys
/// are omitted rather than silently replaced with unrelated artwork.
final class PasscodeThemeCreatorModel: ObservableObject {
    static let digits = (0...9).map(String.init)
    static let keypadSubtexts: [String: String] = [
        "0": "+", "1": "", "2": "A B C", "3": "D E F", "4": "G H I",
        "5": "J K L", "6": "M N O", "7": "P Q R S", "8": "T U V", "9": "W X Y Z"
    ]

    @Published var mode: PasscodeThemeCreatorMode = .posterSlice
    @Published var posterData: Data?
    @Published var keyImageData: [String: Data] = [:]
    @Published var zoom: CGFloat = 1
    @Published var offsetX: CGFloat = 0
    @Published var offsetY: CGFloat = 0
    @Published var fillFrame = true
    @Published var markerSize: PasscodeThemeMarkerSize = .big
    @Published private(set) var previewData: [String: Data] = [:]

    private let outputPixels = 300
    private let keyDiameter: CGFloat = 75
    private let gridWidth: CGFloat = 273
    private let gridHeight: CGFloat = 354
    private let maxInputBytes = 32 * 1024 * 1024
    private let maxInputPixels: Int64 = 40_000_000
    private let maxArchiveBytes = 128 * 1024 * 1024

    func setPoster(_ data: Data) throws {
        _ = try decodedImage(data)
        posterData = data
        mode = .posterSlice
        try refreshPreview()
    }

    func setKeyImage(_ data: Data, for digit: String) throws {
        guard Self.digits.contains(digit) else { throw PasscodeThemeCreatorError.invalidImage }
        _ = try decodedImage(data)
        keyImageData[digit] = data
        mode = .individualKeys
        try refreshPreview()
    }

    func clearKey(_ digit: String) {
        keyImageData.removeValue(forKey: digit)
        previewData.removeValue(forKey: digit)
        try? refreshPreview()
    }

    func clearAll() {
        posterData = nil
        keyImageData.removeAll()
        previewData.removeAll()
        zoom = 1
        offsetX = 0
        offsetY = 0
    }

    func load(theme: PasscodeThemeRecord, from libraryRoot: URL) throws {
        var loaded: [String: Data] = [:]
        let preferredLanguage = Locale.current.languageCode?.lowercased() ?? "en"
        for digit in Self.digits {
            let candidates = theme.assets.filter { $0.digit == digit }.sorted { lhs, rhs in
                let leftScore = languageScore(lhs.language, preferred: preferredLanguage, bold: lhs.isBold)
                let rightScore = languageScore(rhs.language, preferred: preferredLanguage, bold: rhs.isBold)
                if leftScore != rightScore { return leftScore < rightScore }
                return lhs.relativePath < rhs.relativePath
            }
            guard let asset = candidates.first else { continue }
            guard Self.safeRelativePath(asset.relativePath) else { throw PasscodeThemeCreatorError.unsafeThemeAsset }
            let folder = libraryRoot.appendingPathComponent(theme.folderName, isDirectory: true)
                .appendingPathComponent("assets", isDirectory: true).standardizedFileURL
            let source = folder.appendingPathComponent(asset.relativePath).standardizedFileURL
            guard source.path.hasPrefix(folder.path + "/"),
                  let data = try? Data(contentsOf: source) else { throw PasscodeThemeCreatorError.unsafeThemeAsset }
            _ = try decodedImage(data)
            loaded[digit] = data
        }
        guard !loaded.isEmpty else { throw PasscodeThemeCreatorError.noArtwork }
        keyImageData = loaded
        posterData = nil
        mode = .individualKeys
        zoom = 1
        offsetX = 0
        offsetY = 0
        try refreshPreview()
    }

    func refreshPreview() throws {
        switch mode {
        case .posterSlice:
            guard let posterData else { previewData = [:]; return }
            let image = try decodedImage(posterData)
            var rendered: [String: Data] = [:]
            for digit in Self.digits {
                let (column, row) = Self.gridPosition(for: digit)
                let center = CGPoint(x: CGFloat(column) * 99 + keyDiameter / 2,
                                     y: CGFloat(row) * 93 + keyDiameter / 2)
                rendered[digit] = try makeCircularPNG(
                    image: image,
                    frameSize: CGSize(width: gridWidth, height: gridHeight),
                    keyCenter: center,
                    imageZoom: zoom,
                    pan: CGSize(width: offsetX, height: offsetY)
                )
            }
            previewData = rendered
        case .individualKeys:
            var rendered: [String: Data] = [:]
            for (digit, data) in keyImageData where Self.digits.contains(digit) {
                let image = try decodedImage(data)
                rendered[digit] = try makeCircularPNG(
                    image: image,
                    frameSize: CGSize(width: keyDiameter, height: keyDiameter),
                    keyCenter: CGPoint(x: keyDiameter / 2, y: keyDiameter / 2),
                    imageZoom: zoom,
                    pan: CGSize(width: offsetX, height: offsetY)
                )
            }
            previewData = rendered
        }
    }

    /// Writes a store-only ZIP (valid standard ZIP; no external library needed)
    /// with English and `other` locale variants, subtext/no-subtext fallbacks,
    /// regular and bold white artwork, and a `_big`/`_small` marker.
    func exportArchive(name: String, to directory: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let images = try renderKeyPNGs()
        guard !images.isEmpty else { throw PasscodeThemeCreatorError.noArtwork }
        let safeName = try Self.safeArchiveName(name)
        var entries: [String: Data] = [markerSize.archiveMarker: Data()]
        for digit in Self.digits {
            guard let image = images[digit] else { continue }
            let letters = Self.keypadSubtexts[digit] ?? ""
            for language in ["en", "other"] {
                for bold in [false, true] {
                    let appearance = bold ? "--white-bold.png" : "--white.png"
                    if !letters.isEmpty {
                        let withLetters = "\(language)-\(digit)-\(letters)\(appearance)"
                        entries["TelephonyUI-10/\(withLetters)"] = image
                    }
                    let noLetters = "\(language)-\(digit)---white\(bold ? "-bold" : "").png"
                    entries["TelephonyUI-10/\(noLetters)"] = image
                }
            }
        }
        let totalBytes = entries.values.reduce(Int64(0)) { $0 + Int64($1.count) }
        guard totalBytes <= Int64(maxArchiveBytes) else { throw PasscodeThemeCreatorError.archiveTooLarge }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var destination = directory.appendingPathComponent(safeName + ".passthm")
        if FileManager.default.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent(safeName + "-" + String(UUID().uuidString.prefix(8)) + ".passthm")
        }
        try StoredPasscodeThemeZIP.write(entries, to: destination)
        return destination
    }

    private func renderKeyPNGs() throws -> [String: Data] {
        switch mode {
        case .posterSlice:
            guard let posterData else { throw PasscodeThemeCreatorError.noArtwork }
            let image = try decodedImage(posterData)
            var output: [String: Data] = [:]
            for digit in Self.digits {
                let (column, row) = Self.gridPosition(for: digit)
                let center = CGPoint(x: CGFloat(column) * 99 + keyDiameter / 2,
                                     y: CGFloat(row) * 93 + keyDiameter / 2)
                output[digit] = try makeCircularPNG(
                    image: image,
                    frameSize: CGSize(width: gridWidth, height: gridHeight),
                    keyCenter: center,
                    imageZoom: zoom,
                    pan: CGSize(width: offsetX, height: offsetY)
                )
            }
            return output
        case .individualKeys:
            var output: [String: Data] = [:]
            for digit in Self.digits {
                guard let data = keyImageData[digit] else { continue }
                output[digit] = try makeCircularPNG(
                    image: decodedImage(data),
                    frameSize: CGSize(width: keyDiameter, height: keyDiameter),
                    keyCenter: CGPoint(x: keyDiameter / 2, y: keyDiameter / 2),
                    imageZoom: zoom,
                    pan: CGSize(width: offsetX, height: offsetY)
                )
            }
            return output
        }
    }

    private func makeCircularPNG(
        image: CGImage,
        frameSize: CGSize,
        keyCenter: CGPoint,
        imageZoom: CGFloat,
        pan: CGSize
    ) throws -> Data {
        let sourceWidth = CGFloat(image.width)
        let sourceHeight = CGFloat(image.height)
        let fitScale = min(frameSize.width / sourceWidth, frameSize.height / sourceHeight)
        let fillScale = max(frameSize.width / sourceWidth, frameSize.height / sourceHeight)
        let scale = (fillFrame ? fillScale : fitScale) * max(0.5, min(2.5, imageZoom))
        let drawWidth = sourceWidth * scale
        let drawHeight = sourceHeight * scale
        let imageOriginX = (frameSize.width - drawWidth) / 2 + pan.width
        let imageOriginY = (frameSize.height - drawHeight) / 2 + pan.height
        let outputSize = outputPixels
        let factor = CGFloat(outputSize) / keyDiameter
        guard let context = CGContext(data: nil, width: outputSize, height: outputSize,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else {
            throw PasscodeThemeCreatorError.archiveWriteFailed
        }
        context.clear(CGRect(x: 0, y: 0, width: outputSize, height: outputSize))
        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(outputSize))
        context.scaleBy(x: 1, y: -1)
        context.addEllipse(in: CGRect(x: 0, y: 0, width: outputSize, height: outputSize))
        context.clip()
        let destination = CGRect(
            x: (imageOriginX - keyCenter.x + keyDiameter / 2) * factor,
            y: (imageOriginY - keyCenter.y + keyDiameter / 2) * factor,
            width: drawWidth * factor,
            height: drawHeight * factor
        )
        context.interpolationQuality = .high
        context.draw(image, in: destination)
        context.restoreGState()
        guard let cgImage = context.makeImage() else { throw PasscodeThemeCreatorError.archiveWriteFailed }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw PasscodeThemeCreatorError.archiveWriteFailed
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { throw PasscodeThemeCreatorError.archiveWriteFailed }
        return output as Data
    }

    private func decodedImage(_ data: Data) throws -> CGImage {
        guard data.count > 0, data.count <= maxInputBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber else {
            throw PasscodeThemeCreatorError.invalidImage
        }
        guard width.int64Value > 0, height.int64Value > 0,
              width.int64Value <= 12_000, height.int64Value <= 12_000,
              width.int64Value * height.int64Value <= maxInputPixels else {
            throw PasscodeThemeCreatorError.imageTooLarge
        }
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096
        ] as CFDictionary) else { throw PasscodeThemeCreatorError.invalidImage }
        return image
    }

    private static func gridPosition(for digit: String) -> (Int, Int) {
        if digit == "0" { return (1, 3) }
        guard let value = Int(digit), (1...9).contains(value) else { return (1, 3) }
        return ((value - 1) % 3, (value - 1) / 3)
    }

    private func languageScore(_ language: String?, preferred: String, bold: Bool) -> Int {
        let code = language?.lowercased() ?? ""
        let localeScore = code == preferred ? 0 : (code.hasPrefix(preferred + "-") ? 1 : (code == "en" ? 2 : (code == "other" ? 3 : 4)))
        return localeScore * 2 + (bold ? 1 : 0)
    }

    private static func safeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\") else { return false }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return !components.isEmpty && !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
    }

    private static func safeArchiveName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PasscodeThemeCreatorError.unsafeName }
        let safe = trimmed.unicodeScalars.map { scalar -> Character in
            if CharacterSet.controlCharacters.contains(scalar) || "/\\:".unicodeScalars.contains(scalar) { return "-" }
            return Character(scalar)
        }
        let value = String(safe).trimmingCharacters(in: CharacterSet(charactersIn: ". -_"))
        guard !value.isEmpty, value.utf8.count <= 100 else { throw PasscodeThemeCreatorError.unsafeName }
        return value
    }
}

/// Minimal ZIP writer using STORE compression. It writes only safe relative paths
/// and keeps the generated archive interoperable with standard ZIP readers.
private enum StoredPasscodeThemeZIP {
    private static let maxEntries = 256
    private static let maxBytes: Int64 = 128 * 1024 * 1024

    static func write(_ files: [String: Data], to destination: URL) throws {
        guard !files.isEmpty, files.count <= maxEntries else { throw PasscodeThemeCreatorError.archiveTooLarge }
        let totalBytes = files.values.reduce(Int64(0)) { $0 + Int64($1.count) }
        guard totalBytes <= maxBytes else { throw PasscodeThemeCreatorError.archiveTooLarge }
        var localRecords = Data()
        var centralRecords = Data()
        for (path, contents) in files.sorted(by: { $0.key < $1.key }) {
            guard safePath(path), let size = UInt32(exactly: contents.count), let nameLength = UInt16(exactly: path.utf8.count) else {
                throw PasscodeThemeCreatorError.unsafeName
            }
            let name = Data(path.utf8)
            let checksum = crc32(contents)
            let localOffset = UInt32(localRecords.count)
            localRecords.appendLE(UInt32(0x04034b50))
            localRecords.appendLE(UInt16(20))
            localRecords.appendLE(UInt16(0x0800)) // UTF-8 file names
            localRecords.appendLE(UInt16(0)) // STORE
            localRecords.appendLE(UInt16(0))
            localRecords.appendLE(UInt16(0))
            localRecords.appendLE(checksum)
            localRecords.appendLE(size)
            localRecords.appendLE(size)
            localRecords.appendLE(nameLength)
            localRecords.appendLE(UInt16(0))
            localRecords.append(name)
            localRecords.append(contents)

            centralRecords.appendLE(UInt32(0x02014b50))
            centralRecords.appendLE(UInt16(20))
            centralRecords.appendLE(UInt16(20))
            centralRecords.appendLE(UInt16(0x0800))
            centralRecords.appendLE(UInt16(0))
            centralRecords.appendLE(UInt16(0))
            centralRecords.appendLE(UInt16(0))
            centralRecords.appendLE(checksum)
            centralRecords.appendLE(size)
            centralRecords.appendLE(size)
            centralRecords.appendLE(nameLength)
            centralRecords.appendLE(UInt16(0))
            centralRecords.appendLE(UInt16(0))
            centralRecords.appendLE(UInt16(0))
            centralRecords.appendLE(UInt16(0))
            centralRecords.appendLE(UInt32(0))
            centralRecords.appendLE(localOffset)
            centralRecords.append(name)
        }
        guard let entryCount = UInt16(exactly: files.count),
              let centralSize = UInt32(exactly: centralRecords.count),
              let centralOffset = UInt32(exactly: localRecords.count) else {
            throw PasscodeThemeCreatorError.archiveTooLarge
        }
        localRecords.append(centralRecords)
        localRecords.appendLE(UInt32(0x06054b50))
        localRecords.appendLE(UInt16(0))
        localRecords.appendLE(UInt16(0))
        localRecords.appendLE(entryCount)
        localRecords.appendLE(entryCount)
        localRecords.appendLE(centralSize)
        localRecords.appendLE(centralOffset)
        localRecords.appendLE(UInt16(0))
        do { try localRecords.write(to: destination, options: .atomic) }
        catch { throw PasscodeThemeCreatorError.archiveWriteFailed }
    }

    private static func safePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"),
              !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return false }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return !components.isEmpty && !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc = UInt32.max
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb88320 : crc >> 1 }
        }
        return crc ^ UInt32.max
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}
