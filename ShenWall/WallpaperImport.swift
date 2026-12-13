import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Processes a coordinated local copy, never modifying the provider's original.
enum WallpaperImport {
    enum ImportError: LocalizedError {
        case wrongExtension, duplicate, unreadable, missingDescriptor
        var errorDescription: String? {
            switch self {
            case .wrongExtension: return String(localized: "error_wrong_type")
            case .duplicate: return String(localized: "import_duplicate")
            case .unreadable: return String(localized: "import_unreadable")
            case .missingDescriptor: return String(localized: "import_payload_invalid")
            }
        }
    }

    static func store(source: URL, library: URL, progress: (String) -> Void = { _ in }) throws -> URL {
        let fm = FileManager.default
        let ext = source.pathExtension.lowercased()
        guard ["tendies", "zip"].contains(ext) else { throw ImportError.wrongExtension }
        let work = fm.temporaryDirectory.appendingPathComponent("ShenWall-import-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let copy = work.appendingPathComponent("archive.\(ext)")
        var coordinatorError: NSError?
        var copyError: Error?
        progress("Import: coordinating provider and copying")
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinatorError) { url in
            do { try fm.copyItem(at: url, to: copy) } catch { copyError = error }
        }
        if let error = coordinatorError ?? (copyError as NSError?) { throw error }
        guard fm.isReadableFile(atPath: copy.path) else { throw ImportError.unreadable }
        progress("Import: validating ZIP, CRC and descriptor structure")
        let extracted = work.appendingPathComponent("extracted", isDirectory: true)
        try TendiesZipExtractor.extract(zipURL: copy, to: extracted)
        try validatePayload(in: extracted)
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        let existing = try fm.contentsOfDirectory(at: library, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        if existing.filter({ ["tendies", "zip"].contains($0.pathExtension.lowercased()) }).contains(where: { fm.contentsEqual(atPath: $0.path, andPath: copy.path) }) {
            throw ImportError.duplicate
        }
        let stem = source.deletingPathExtension().lastPathComponent
        var destination = library.appendingPathComponent(source.lastPathComponent)
        var number = 2
        while fm.fileExists(atPath: destination.path) {
            destination = library.appendingPathComponent("\(stem) (\(number)).\(ext)")
            number += 1
        }
        // Place an intermediate copy on the same volume, then rename atomically.
        let staged = library.appendingPathComponent(".import-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: staged) }
        try fm.copyItem(at: copy, to: staged)
        try fm.moveItem(at: staged, to: destination)
        createPreview(in: extracted, destination: previewURL(for: destination))
        progress("Import: validated file added to library")
        return destination
    }

    static func previewURL(for archive: URL) -> URL {
        archive.deletingLastPathComponent().appendingPathComponent("." + archive.lastPathComponent + ".preview.jpg")
    }

    private static func createPreview(in root: URL, destination: URL) {
        let fm = FileManager.default
        guard let files = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return }
        for case let imageURL as URL in files {
            let name = imageURL.lastPathComponent.lowercased()
            guard (name.contains("preview") || name.contains("thumbnail") || name.contains("cover")),
                  ["jpg", "jpeg", "png", "heic"].contains(imageURL.pathExtension.lowercased()),
                  let size = try? imageURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, size <= 8 * 1024 * 1024,
                  let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 256
                  ] as CFDictionary),
                  let target = CGImageDestinationCreateWithURL(destination as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(target, image, nil)
            if CGImageDestinationFinalize(target) { return }
            try? fm.removeItem(at: destination)
        }
    }

    static func validatePayload(in directory: URL) throws {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else { throw ImportError.missingDescriptor }
        var found = false
        for case let url as URL in enumerator {
            let name = url.lastPathComponent.lowercased()
            if name.hasSuffix(".sqlite") || name.hasSuffix(".sqlite3") || name == "configurations" { throw TendiesZipExtractor.ZipError.unsupportedPayload }
            if name == "com.apple.posterkit.provider.descriptor.identifier" {
                var isDirectory: ObjCBool = false
                guard fm.fileExists(atPath: url.deletingLastPathComponent().appendingPathComponent("versions").path, isDirectory: &isDirectory), isDirectory.boolValue else { throw ImportError.missingDescriptor }
                found = true
            }
        }
        guard found else { throw ImportError.missingDescriptor }
    }
}
