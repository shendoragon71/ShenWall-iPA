import Foundation
import Compression

/// Extracts the ZIP subset used by .tendies, using central-directory sizes.
/// Central-directory handling is informed by KAMUI (MIT), see ThirdParty/KAMUI-LICENSE.txt.
/// Extraction is deliberately fail-closed: unsupported entries are not skipped.
enum TendiesZipExtractor {
    enum ZipError: LocalizedError {
        case invalidArchive
        case unsupportedPayload
        case conflictingFile(String)
        case decompressionFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidArchive: return "Invalid or unsupported ZIP archive"
            case .unsupportedPayload: return "Archive must contain wallpaper descriptors, not a full PosterBoard dump or configurations"
            case .conflictingFile(let file): return "A system file already exists: \(file). Nothing was overwritten."
            case .decompressionFailed(let file): return "Failed to extract: \(file)"
            }
        }
    }

    private struct Entry {
        let name: String
        let rawName: Data
        let isDirectory: Bool
        let flags: UInt16
        let method: UInt16
        let checksum: UInt32
        let compressedSize: Int
        let uncompressedSize: Int
        let localOffset: Int
    }

    private static let maxArchiveBytes = 128 * 1024 * 1024
    private static let maxFileBytes = 64 * 1024 * 1024
    private static let maxExpandedBytes = 256 * 1024 * 1024
    private static let maxEntries = 2000

    static func extract(zipURL: URL, to destinationDir: URL) throws {
        let fm = FileManager.default
        let attrs = try fm.attributesOfItem(atPath: zipURL.path)
        guard let length = attrs[.size] as? NSNumber, length.int64Value >= 0,
              length.int64Value <= Int64(maxArchiveBytes) else { throw ZipError.invalidArchive }
        let data = try Data(contentsOf: zipURL)
        guard data.count <= maxArchiveBytes else { throw ZipError.invalidArchive }
        let (entries, centralOffset) = try readDirectory(data)
        try fm.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        // Never extract into a directory that might contain symlinks or user files.
        guard try fm.contentsOfDirectory(atPath: destinationDir.path).isEmpty else { throw ZipError.invalidArchive }
        var extracted = 0
        for entry in entries {
            let offset = entry.localOffset
            guard try u32(data, offset) == 0x04034b50,
                  try u16(data, offset + 6) == entry.flags,
                  try u16(data, offset + 8) == entry.method else { throw ZipError.invalidArchive }
            let nameLength = Int(try u16(data, offset + 26))
            let extraLength = Int(try u16(data, offset + 28))
            let nameStart = offset + 30
            guard nameStart <= centralOffset, nameLength <= centralOffset - nameStart,
                  extraLength <= centralOffset - nameStart - nameLength else { throw ZipError.invalidArchive }
            guard data.subdata(in: nameStart..<(nameStart + nameLength)) == entry.rawName else { throw ZipError.invalidArchive }
            let start = nameStart + nameLength + extraLength
            guard start <= centralOffset, entry.compressedSize <= centralOffset - start else { throw ZipError.invalidArchive }
            let output = destinationDir.appendingPathComponent(entry.name, isDirectory: entry.isDirectory)
            let compressed = data.subdata(in: start..<(start + entry.compressedSize))
            if entry.isDirectory {
                guard entry.uncompressedSize == 0 else { throw ZipError.invalidArchive }
                if entry.method == 8 {
                    _ = try inflate(compressed, expectedSize: 0, name: entry.name)
                } else if entry.compressedSize != 0 {
                    throw ZipError.invalidArchive
                }
                guard entry.checksum == 0 else { throw ZipError.invalidArchive }
                try fm.createDirectory(at: output, withIntermediateDirectories: true)
                continue
            }
            let contents: Data
            switch entry.method {
            case 0:
                guard entry.compressedSize == entry.uncompressedSize else { throw ZipError.invalidArchive }
                contents = compressed
            case 8:
                contents = try inflate(compressed, expectedSize: entry.uncompressedSize, name: entry.name)
            default:
                throw ZipError.invalidArchive
            }
            guard crc32(contents) == entry.checksum else { throw ZipError.decompressionFailed(entry.name) }
            try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Exclusive creation prevents archive entries from overwriting each other.
            guard !fm.fileExists(atPath: output.path) else { throw ZipError.invalidArchive }
            try contents.write(to: output, options: .withoutOverwriting)
            extracted += 1
        }
        guard extracted > 0 else { throw ZipError.invalidArchive }
    }

    private static func readDirectory(_ data: Data) throws -> ([Entry], Int) {
        guard data.count >= 22 else { throw ZipError.invalidArchive }
        let earliest = max(0, data.count - 22 - 65535)
        var end: Int?
        for offset in stride(from: data.count - 22, through: earliest, by: -1) {
            if try u32(data, offset) == 0x06054b50 {
                let commentLength = Int(try u16(data, offset + 20))
                if offset + 22 + commentLength == data.count { end = offset; break }
            }
        }
        guard let end = end else { throw ZipError.invalidArchive }
        let disk = try u16(data, end + 4)
        let centralDisk = try u16(data, end + 6)
        let diskEntries = Int(try u16(data, end + 8))
        let count = Int(try u16(data, end + 10))
        let centralSize = Int(try u32(data, end + 12))
        let centralOffset = Int(try u32(data, end + 16))
        // Split archives and ZIP64 are intentionally unsupported.
        guard disk == 0, centralDisk == 0, diskEntries == count, count > 0, count <= maxEntries,
              centralSize != Int(UInt32.max), centralOffset != Int(UInt32.max),
              centralOffset <= end, centralSize == end - centralOffset else { throw ZipError.invalidArchive }
        var cursor = centralOffset
        var total = 0
        var result: [Entry] = []
        var names = Set<String>()
        for _ in 0..<count {
            guard cursor <= end, end - cursor >= 46, try u32(data, cursor) == 0x02014b50 else { throw ZipError.invalidArchive }
            let madeBy = try u16(data, cursor + 4)
            let flags = try u16(data, cursor + 8)
            let method = try u16(data, cursor + 10)
            let checksum = try u32(data, cursor + 16)
            let compressedSize = Int(try u32(data, cursor + 20))
            let uncompressedSize = Int(try u32(data, cursor + 24))
            let nameLength = Int(try u16(data, cursor + 28))
            let extraLength = Int(try u16(data, cursor + 30))
            let commentLength = Int(try u16(data, cursor + 32))
            let diskStart = try u16(data, cursor + 34)
            let externalAttributes = try u32(data, cursor + 38)
            let localOffset = Int(try u32(data, cursor + 42))
            let remaining = end - cursor - 46
            guard nameLength > 0, nameLength <= remaining, extraLength <= remaining - nameLength,
                  commentLength <= remaining - nameLength - extraLength,
                  diskStart == 0, (flags & 0x41) == 0, method == 0 || method == 8,
                  compressedSize != Int(UInt32.max), uncompressedSize <= maxFileBytes,
                  localOffset < centralOffset else { throw ZipError.invalidArchive }
            // UNIX symbolic links are not regular archive files.
            let host = madeBy >> 8
            let fileType = (externalAttributes >> 16) & 0xF000
            guard host != 3 || fileType != 0xA000 else { throw ZipError.invalidArchive }
            let nameStart = cursor + 46
            let rawName = data.subdata(in: nameStart..<(nameStart + nameLength))
            guard let decoded = String(data: rawName, encoding: .utf8) else { throw ZipError.invalidArchive }
            let normalized = decoded.replacingOccurrences(of: "\\", with: "/")
            let isDirectory = normalized.hasSuffix("/")
            let parts = normalized.split(separator: "/", omittingEmptySubsequences: false)
            let actualParts = isDirectory ? Array(parts.dropLast()) : parts
            guard !normalized.hasPrefix("/"), !actualParts.isEmpty,
                  !actualParts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0.contains("\0") }) else {
                throw ZipError.invalidArchive
            }
            let name = actualParts.joined(separator: "/")
            guard names.insert(name.lowercased()).inserted else { throw ZipError.invalidArchive }
            total += uncompressedSize
            guard total <= maxExpandedBytes else { throw ZipError.invalidArchive }
            result.append(Entry(name: name, rawName: rawName, isDirectory: isDirectory, flags: flags,
                                method: method, checksum: checksum, compressedSize: compressedSize,
                                uncompressedSize: uncompressedSize, localOffset: localOffset))
            cursor += 46 + nameLength + extraLength + commentLength
        }
        guard cursor == end else { throw ZipError.invalidArchive }
        return (result, centralOffset)
    }

    private static func inflate(_ source: Data, expectedSize: Int, name: String) throws -> Data {
        guard !source.isEmpty else { throw ZipError.decompressionFailed(name) }
        var buffer = [UInt8](repeating: 0, count: max(1, expectedSize + 1))
        let valid = source.withUnsafeBytes { raw -> Bool in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            return buffer.withUnsafeMutableBufferPointer { destination in
                guard let output = destination.baseAddress else { return false }
                var stream = compression_stream(dst_ptr: output, dst_size: destination.count,
                                                src_ptr: base, src_size: source.count, state: nil)
                guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return false }
                defer { compression_stream_destroy(&stream) }
                stream.src_ptr = base
                stream.src_size = source.count
                stream.dst_ptr = output
                stream.dst_size = destination.count
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                return status == COMPRESSION_STATUS_END && stream.src_size == 0 &&
                       destination.count - stream.dst_size == expectedSize
            }
        }
        guard valid else { throw ZipError.decompressionFailed(name) }
        return Data(buffer.prefix(expectedSize))
    }

    private static let crcTable: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 { crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1 }
        return crc
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc = UInt32.max
        for byte in data { crc = (crc >> 8) ^ crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] }
        return crc ^ UInt32.max
    }

    private static func u16(_ data: Data, _ offset: Int) throws -> UInt16 {
        guard offset >= 0, offset <= data.count, data.count - offset >= 2 else { throw ZipError.invalidArchive }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func u32(_ data: Data, _ offset: Int) throws -> UInt32 {
        guard offset >= 0, offset <= data.count, data.count - offset >= 4 else { throw ZipError.invalidArchive }
        return UInt32(data[offset]) | (UInt32(data[offset + 1]) << 8) |
               (UInt32(data[offset + 2]) << 16) | (UInt32(data[offset + 3]) << 24)
    }
}
