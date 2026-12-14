import Foundation

public struct ZipNameEntry: Sendable {
    public let index: Int
    public let rawName: Data
    public let flags: UInt16
    public let isDirectory: Bool
    public let uncompressedSize: Int64
    public let crc32: UInt32
    public let unicodePath: Data?

    public init(
        index: Int,
        rawName: Data,
        flags: UInt16,
        isDirectory: Bool,
        uncompressedSize: Int64,
        crc32: UInt32,
        unicodePath: Data?
    ) {
        self.index = index
        self.rawName = rawName
        self.flags = flags
        self.isDirectory = isDirectory
        self.uncompressedSize = uncompressedSize
        self.crc32 = crc32
        self.unicodePath = unicodePath
    }

    public var declaresUTF8: Bool { flags & 0x0800 != 0 }
}

public struct ZipDirectory: Sendable {
    public let entries: [ZipNameEntry]
    public let detectedEncoding: ArchiveNameEncoding
    public let needsEncodingChoice: Bool

    public static func read(from url: URL) -> ZipDirectory? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return nil }
        let fileSize = UInt64(end)
        guard fileSize >= 22 else { return nil }

        let tailSize = Int(min(UInt64(65_557), fileSize))
        guard let tail = try? handle.read(from: fileSize - UInt64(tailSize), count: tailSize) else {
            return nil
        }
        guard let eocdOffsetInTail = findEOCD(in: tail) else { return nil }
        let eocdOffset = fileSize - UInt64(tailSize) + UInt64(eocdOffsetInTail)
        guard let eocd = parseEOCD(tail, at: eocdOffsetInTail) else { return nil }

        var centralDirectoryOffset = eocd.centralOffset
        var centralDirectorySize = eocd.centralSize
        var entryCount = eocd.entryCount

        if entryCount == 0xFFFF || centralDirectoryOffset == 0xFFFF_FFFF || centralDirectorySize == 0xFFFF_FFFF {
            if let zip64 = readZip64(
                handle: handle,
                fileSize: fileSize,
                eocdOffset: eocdOffset,
                tail: tail,
                eocdOffsetInTail: eocdOffsetInTail
            ) {
                centralDirectoryOffset = zip64.centralOffset
                centralDirectorySize = zip64.centralSize
                entryCount = zip64.entryCount
            }
        }

        guard centralDirectoryOffset < fileSize,
              centralDirectorySize <= fileSize,
              centralDirectoryOffset + centralDirectorySize <= fileSize,
              centralDirectorySize <= 512 * 1024 * 1024 else {
            return nil
        }

        guard let cdData = try? handle.read(
            from: centralDirectoryOffset,
            count: Int(centralDirectorySize)
        ) else { return nil }

        var entries: [ZipNameEntry] = []
        var offset = 0
        while offset + 46 <= cdData.count, entries.count < Int(entryCount) + 8 {
            guard cdData.readUInt32(at: offset) == 0x0201_4B50 else {
                offset += 1
                continue
            }
            guard let entry = parseCentralEntry(cdData, offset: offset, index: entries.count) else {
                break
            }
            entries.append(entry)
            let nameLength = Int(cdData.readUInt16(at: offset + 28) ?? 0)
            let extraLength = Int(cdData.readUInt16(at: offset + 30) ?? 0)
            let commentLength = Int(cdData.readUInt16(at: offset + 32) ?? 0)
            offset += 46 + nameLength + extraLength + commentLength
        }
        guard !entries.isEmpty else { return nil }

        let undecided = entries.filter { !$0.declaresUTF8 && $0.unicodePath == nil }
        let detection = NameEncodingDetector.detect(entries.map(\.rawName))
        let needsChoice = detection == .gb18030 ? false : undecided.contains {
            String(data: $0.rawName, encoding: detection.stringEncoding) == nil
        }
        return ZipDirectory(
            entries: entries,
            detectedEncoding: detection,
            needsEncodingChoice: needsChoice
        )
    }

    public func decodedNames(using encoding: ArchiveNameEncoding? = nil) -> [String] {
        entries.map { entry in
            if entry.declaresUTF8 {
                return String(decoding: entry.rawName, as: UTF8.self)
            }
            if let unicode = entry.unicodePath, let text = String(data: unicode, encoding: .utf8) {
                return text
            }
            let chosen = encoding ?? detectedEncoding
            if let text = String(data: entry.rawName, encoding: chosen.stringEncoding) {
                return text
            }
            if let text = String(data: entry.rawName, encoding: .utf8) {
                return text
            }
            let cf = CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.dosLatin1.rawValue)
            )
            return String(data: entry.rawName, encoding: String.Encoding(rawValue: cf))
                ?? String(decoding: entry.rawName, as: UTF8.self)
        }
    }

    private struct EOCD {
        var entryCount: UInt16
        var centralSize: UInt64
        var centralOffset: UInt64
    }

    private static func findEOCD(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let signature: [UInt8] = [0x50, 0x4B, 0x05, 0x06]
        var index = data.count - 22
        while index >= 0 {
            if data[index] == signature[0],
               data[index + 1] == signature[1],
               data[index + 2] == signature[2],
               data[index + 3] == signature[3] {
                return index
            }
            if index == 0 { break }
            index -= 1
        }
        return nil
    }

    private static func parseEOCD(_ data: Data, at offset: Int) -> EOCD? {
        guard offset + 22 <= data.count else { return nil }
        let entryCount = data.readUInt16(at: offset + 10) ?? 0
        let size = UInt64(data.readUInt32(at: offset + 12) ?? 0)
        let cdOffset = UInt64(data.readUInt32(at: offset + 16) ?? 0)
        return EOCD(entryCount: entryCount, centralSize: size, centralOffset: cdOffset)
    }

    private static func readZip64(
        handle: FileHandle,
        fileSize: UInt64,
        eocdOffset: UInt64,
        tail: Data,
        eocdOffsetInTail: Int
    ) -> (entryCount: UInt16, centralSize: UInt64, centralOffset: UInt64)? {
        guard eocdOffset >= 20 else { return nil }
        guard let locator = try? handle.read(from: eocdOffset - 20, count: 20),
              locator.count == 20,
              locator.readUInt32(at: 0) == 0x0706_4B50 else { return nil }
        let zip64Offset = locator.readUInt64(at: 8) ?? 0
        guard zip64Offset < fileSize,
              let record = try? handle.read(from: zip64Offset, count: 56),
              record.count >= 56,
              record.readUInt32(at: 0) == 0x0606_4B50 else { return nil }
        let count = record.readUInt64(at: 32) ?? 0
        let size = record.readUInt64(at: 40) ?? 0
        let offset = record.readUInt64(at: 48) ?? 0
        return (UInt16(clamping: count), size, offset)
    }

    private static func parseCentralEntry(_ data: Data, offset: Int, index: Int) -> ZipNameEntry? {
        guard offset + 46 <= data.count else { return nil }
        let flags = data.readUInt16(at: offset + 8) ?? 0
        let crc = data.readUInt32(at: offset + 16) ?? 0
        let compressed = data.readUInt32(at: offset + 20) ?? 0
        let uncompressed = data.readUInt32(at: offset + 24) ?? 0
        let nameLength = Int(data.readUInt16(at: offset + 28) ?? 0)
        let extraLength = Int(data.readUInt16(at: offset + 30) ?? 0)
        let commentLength = Int(data.readUInt16(at: offset + 32) ?? 0)
        let externalAttributes = data.readUInt32(at: offset + 38) ?? 0
        let nameStart = offset + 46
        let nameEnd = nameStart + nameLength
        let extraEnd = nameEnd + extraLength
        guard nameEnd <= data.count, extraEnd <= data.count, extraEnd + commentLength <= data.count else {
            return nil
        }
        let rawName = data.subdata(in: nameStart..<nameEnd)
        let extra = data.subdata(in: nameEnd..<extraEnd)
        var unicodePath: Data?
        var cursor = 0
        while cursor + 4 <= extra.count {
            let headerID = extra.readUInt16(at: cursor) ?? 0
            let fieldSize = Int(extra.readUInt16(at: cursor + 2) ?? 0)
            let fieldStart = cursor + 4
            let fieldEnd = fieldStart + fieldSize
            guard fieldEnd <= extra.count else { break }
            if headerID == 0x7075, fieldSize >= 5 {
                let version = extra[fieldStart]
                let storedCRC = extra.readUInt32(at: fieldStart + 1) ?? 0
                if version == 1, storedCRC == crc32(rawName) {
                    unicodePath = extra.subdata(in: (fieldStart + 5)..<fieldEnd)
                }
            }
            cursor = fieldEnd
        }
        let mode = (externalAttributes >> 16) & 0xF000
        let directory = rawName.last == 0x2F || mode == 0x4000
        var size = Int64(uncompressed)
        if size == 0xFFFF_FFFF {
            size = Int64(zip64UncompressedSize(in: extra) ?? 0)
        }
        _ = compressed
        return ZipNameEntry(
            index: index,
            rawName: rawName,
            flags: flags,
            isDirectory: directory,
            uncompressedSize: size,
            crc32: crc,
            unicodePath: unicodePath
        )
    }

    private static func zip64UncompressedSize(in extra: Data) -> UInt64? {
        var cursor = 0
        while cursor + 4 <= extra.count {
            let headerID = extra.readUInt16(at: cursor) ?? 0
            let fieldSize = Int(extra.readUInt16(at: cursor + 2) ?? 0)
            let start = cursor + 4
            if headerID == 0x0001, fieldSize >= 8, start + 8 <= extra.count {
                return extra.readUInt64(at: start)
            }
            cursor = start + fieldSize
        }
        return nil
    }
}

public enum NameEncodingDetector {
    public static func detect(_ names: [Data]) -> ArchiveNameEncoding {
        let interesting = names.filter { data in
            data.contains { $0 >= 0x80 }
        }
        guard !interesting.isEmpty else { return .utf8 }

        let utf8Strings = interesting.compactMap { String(data: $0, encoding: .utf8) }
        if utf8Strings.count == interesting.count {
            if utf8Strings.contains(where: containsCJK) {
                return .utf8
            }
            let gbkStrings = interesting.compactMap { String(data: $0, encoding: ArchiveNameEncoding.gb18030.stringEncoding) }
            if gbkStrings.count == interesting.count,
               gbkStrings.contains(where: containsCJK) {
                return .gb18030
            }
            return .utf8
        }

        let candidates: [ArchiveNameEncoding] = [.gb18030, .big5, .shiftJIS, .windowsLatin1]
        for candidate in candidates {
            let strings = interesting.compactMap { String(data: $0, encoding: candidate.stringEncoding) }
            if strings.count == interesting.count {
                if candidate == .windowsLatin1 { continue }
                return candidate
            }
        }
        return .gb18030
    }

    public static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x2E80...0x9FFF).contains(scalar.value)
                || (0xAC00...0xD7AF).contains(scalar.value)
                || (0xF900...0xFAFF).contains(scalar.value)
        }
    }
}

private func crc32(_ data: Data) -> UInt32 {
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in data {
        crc ^= UInt32(byte)
        for _ in 0..<8 {
            crc = (crc >> 1) ^ (0xEDB8_8320 & (0 &- (crc & 1)))
        }
    }
    return crc ^ 0xFFFF_FFFF
}

private extension Data {
    func readUInt16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= count else { return nil }
        return withUnsafeBytes { pointer -> UInt16 in
            let base = pointer.bindMemory(to: UInt8.self)
            return UInt16(base[offset]) | (UInt16(base[offset + 1]) << 8)
        }
    }

    func readUInt32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return withUnsafeBytes { pointer -> UInt32 in
            let base = pointer.bindMemory(to: UInt8.self)
            return UInt32(base[offset])
                | (UInt32(base[offset + 1]) << 8)
                | (UInt32(base[offset + 2]) << 16)
                | (UInt32(base[offset + 3]) << 24)
        }
    }

    func readUInt64(at offset: Int) -> UInt64? {
        guard offset >= 0, offset + 8 <= count else { return nil }
        return withUnsafeBytes { pointer -> UInt64 in
            let base = pointer.bindMemory(to: UInt8.self)
            var value: UInt64 = 0
            for index in 0..<8 {
                value |= UInt64(base[offset + index]) << UInt64(index * 8)
            }
            return value
        }
    }
}

private extension FileHandle {
    func read(from offset: UInt64, count: Int) throws -> Data? {
        try seek(toOffset: offset)
        return readData(ofLength: count)
    }
}
