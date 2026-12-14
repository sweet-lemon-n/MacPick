import Foundation
import CLibArchive

enum ZipWriterError: Error, LocalizedError {
    case tooLarge
    case invalidName
    case deflate(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .tooLarge: return "压缩包超过 4 GB，已切换到系统压缩引擎。"
        case .invalidName: return "文件名过长或无法编码。"
        case .deflate(let message): return "压缩数据失败：\(message)"
        case .writeFailed(let message): return "写入压缩包失败：\(message)"
        }
    }
}

enum ZipWriter {
    private struct Entry {
        var path: String
        var url: URL
        var isDirectory: Bool
        var isSymlink: Bool
        var mode: UInt16
        var modified: Date
        var size: Int64
        var symlinkTarget: String?
    }

    private struct CentralRecord {
        var rawName: Data
        var extra: Data
        var flags: UInt16
        var method: UInt16
        var modified: Date
        var crc: UInt32
        var compressedSize: UInt32
        var uncompressedSize: UInt32
        var localOffset: UInt32
        var externalAttributes: UInt32
    }

    static func write(
        staging: URL,
        destination: URL,
        level: CompressionLevel,
        encoding: WindowsNameEncoding
    ) throws {
        let entries = try collectEntries(in: staging)
        guard !entries.isEmpty else {
            throw MacPickError.noFilesToCompress
        }
        guard entries.count <= 65_500 else { throw ZipWriterError.tooLarge }

        let utf8 = encoding == .utf8
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        guard fileManager.createFile(atPath: destination.path, contents: nil) else {
            throw ZipWriterError.writeFailed("无法创建输出文件")
        }
        let handle = try FileHandle(forWritingTo: destination)
        var writer = RawWriter(handle: handle)
        do {
            var central: [CentralRecord] = []
            for entry in entries {
                if writer.offset > 0xFFFF_FF00 {
                    throw ZipWriterError.tooLarge
                }
                let rawName = try rawFileName(entry.path, utf8: utf8)
                guard rawName.count <= 65_535 else { throw ZipWriterError.invalidName }
                let extra = try unicodeExtra(for: entry.path, rawName: rawName, utf8: utf8)
                let localOffset = writer.offset
                let flags: UInt16 = utf8 ? 0x0800 : 0
                let method: UInt16 = (entry.isDirectory || entry.isSymlink || level == .store || entry.size == 0)
                    ? 0
                    : 8
                let (time, date) = dosDateTime(entry.modified)

                writer.u32(0x0403_4B50)
                writer.u16(20)
                writer.u16(flags)
                writer.u16(method)
                writer.u16(time)
                writer.u16(date)
                writer.u32(0)
                writer.u32(0)
                writer.u32(0)
                writer.u16(UInt16(rawName.count))
                writer.u16(UInt16(extra.count))
                writer.write(rawName)
                writer.write(extra)

                let crc: UInt32
                let compressedSize: UInt32
                let uncompressedSize: UInt32
                if entry.isDirectory {
                    crc = 0
                    compressedSize = 0
                    uncompressedSize = 0
                } else if let target = entry.symlinkTarget {
                    let data = Data(target.utf8)
                    crc = zipCRC(0, data)
                    writer.write(data)
                    compressedSize = UInt32(data.count)
                    uncompressedSize = UInt32(data.count)
                } else {
                    let result = try writeFile(
                        entry.url,
                        to: &writer,
                        level: level,
                        compress: method == 8
                    )
                    crc = result.crc
                    compressedSize = result.compressed
                    uncompressedSize = result.uncompressed
                }
                guard writer.offset <= 0xFFFF_FFFF else { throw ZipWriterError.tooLarge }
                try writer.patchUInt32(crc, at: localOffset + 14)
                try writer.patchUInt32(compressedSize, at: localOffset + 18)
                try writer.patchUInt32(uncompressedSize, at: localOffset + 22)

                let mode = UInt32(entry.mode)
                var external = mode << 16
                if entry.isDirectory { external |= 0x10 }
                central.append(CentralRecord(
                    rawName: rawName,
                    extra: extra,
                    flags: flags,
                    method: method,
                    modified: entry.modified,
                    crc: crc,
                    compressedSize: compressedSize,
                    uncompressedSize: uncompressedSize,
                    localOffset: UInt32(localOffset),
                    externalAttributes: external
                ))
            }

            let centralOffset = writer.offset
            for record in central {
                if writer.offset > 0xFFFF_FFFF { throw ZipWriterError.tooLarge }
                let (time, date) = dosDateTime(record.modified)
                writer.u32(0x0201_4B50)
                writer.u16(0x0314)
                writer.u16(20)
                writer.u16(record.flags)
                writer.u16(record.method)
                writer.u16(time)
                writer.u16(date)
                writer.u32(record.crc)
                writer.u32(record.compressedSize)
                writer.u32(record.uncompressedSize)
                writer.u16(UInt16(record.rawName.count))
                writer.u16(UInt16(record.extra.count))
                writer.u16(0)
                writer.u16(0)
                writer.u16(0)
                writer.u32(record.externalAttributes)
                writer.u32(record.localOffset)
                writer.write(record.rawName)
                writer.write(record.extra)
            }
            let centralSize = writer.offset - centralOffset
            guard centralOffset <= 0xFFFF_FFFF, centralSize <= 0xFFFF_FFFF else {
                throw ZipWriterError.tooLarge
            }
            writer.u32(0x0605_4B50)
            writer.u16(0)
            writer.u16(0)
            writer.u16(UInt16(central.count))
            writer.u16(UInt16(central.count))
            writer.u32(UInt32(centralSize))
            writer.u32(UInt32(centralOffset))
            writer.u16(0)
            try writer.finish()
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    // MARK: - Entries

    private static func collectEntries(in root: URL) throws -> [Entry] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [
                .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey,
                .contentModificationDateKey,
            ],
            options: [],
            errorHandler: nil
        ) else {
            throw ZipWriterError.writeFailed("无法枚举待压缩文件")
        }
        var entries: [Entry] = []
        let prefix = root.standardizedFileURL.path + "/"
        var totalSize: Int64 = 0
        for case let item as URL in enumerator {
            let standardized = item.standardizedFileURL.path
            guard standardized.hasPrefix(prefix) else { continue }
            let relative = String(standardized.dropFirst(prefix.count))
            guard !relative.isEmpty else { continue }
            let values = try item.resourceValues(forKeys: [
                .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey,
                .contentModificationDateKey,
            ])
            let isDirectory = values.isDirectory == true && values.isSymbolicLink != true
            let isSymlink = values.isSymbolicLink == true
            let attributes = try? fm.attributesOfItem(atPath: item.path)
            let permissions = UInt16((attributes?[.posixPermissions] as? NSNumber)?.intValue ?? (isDirectory ? 0o755 : 0o644))
            let typeBits: UInt16 = isSymlink ? 0o120000 : (isDirectory ? 0o040000 : 0o100000)
            let mode = typeBits | (permissions & 0o7777)
            let modified = values.contentModificationDate ?? Date()
            let size = Int64(values.fileSize ?? 0)
            totalSize += size
            if totalSize > 0xFFFF_FF00 {
                throw ZipWriterError.tooLarge
            }
            let symlinkTarget = isSymlink
                ? try? fm.destinationOfSymbolicLink(atPath: item.path)
                : nil
            entries.append(Entry(
                path: isDirectory ? relative + "/" : relative,
                url: item,
                isDirectory: isDirectory,
                isSymlink: isSymlink,
                mode: mode,
                modified: modified,
                size: size,
                symlinkTarget: symlinkTarget
            ))
        }
        return entries.sorted { $0.path < $1.path }
    }

    private static func writeFile(
        _ url: URL,
        to writer: inout RawWriter,
        level: CompressionLevel,
        compress: Bool
    ) throws -> (crc: UInt32, compressed: UInt32, uncompressed: UInt32) {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var crc: UInt32 = 0
        var uncompressed: UInt64 = 0
        var compressed: UInt64 = 0
        let outCapacity = 256 * 1024
        var output = [UInt8](repeating: 0, count: outCapacity)

        if !compress {
            while let data = try input.read(upToCount: outCapacity), !data.isEmpty {
                crc = zipCRC(crc, data)
                uncompressed += UInt64(data.count)
                compressed += UInt64(data.count)
                writer.write(data)
                if uncompressed > 0xFFFF_FFFF { throw ZipWriterError.tooLarge }
                if writer.offset > 0xFFFF_FFFF { throw ZipWriterError.tooLarge }
            }
            return (crc, UInt32(compressed), UInt32(uncompressed))
        }

        var errorPointer: UnsafeMutablePointer<CChar>?
        guard let deflater = mp_deflater_new(Int32(level.rawValue), &errorPointer) else {
            let message = errorPointer.map { String(cString: $0) } ?? "无法启动压缩器"
            if let errorPointer { mp_free_string(errorPointer) }
            throw ZipWriterError.deflate(message)
        }
        defer { mp_deflater_free(deflater) }


        while let data = try input.read(upToCount: outCapacity), !data.isEmpty {
            crc = zipCRC(crc, data)
            uncompressed += UInt64(data.count)
            if uncompressed > 0xFFFF_FFFF { throw ZipWriterError.tooLarge }
            var offset = 0
            while offset < data.count {
                var consumed = 0
                var produced = 0
                let status = data.withUnsafeBytes { raw -> Int32 in
                    let base = raw.baseAddress?.advanced(by: offset)
                    return mp_deflater_step(
                        deflater, base, data.count - offset,
                        &output, output.count,
                        &consumed, &produced, 0, &errorPointer
                    )
                }
                if status < 0 {
                    let message = errorPointer.map { String(cString: $0) } ?? "压缩失败"
                    if let errorPointer { mp_free_string(errorPointer) }
                    throw ZipWriterError.deflate(message)
                }
                if produced > 0 {
                    compressed += UInt64(produced)
                    writer.write(Data(output.prefix(produced)))
                }
                offset += consumed
                if consumed == 0 && produced == 0 { throw ZipWriterError.deflate("压缩器没有进展") }
            }
        }

        while true {
            var consumed = 0
            var produced = 0
            let status = mp_deflater_step(
                deflater, nil, 0, &output, output.count,
                &consumed, &produced, 1, &errorPointer
            )
            if produced > 0 {
                compressed += UInt64(produced)
                writer.write(Data(output.prefix(produced)))
            }
            if status == 0 { break }
            if status < 0 {
                let message = errorPointer.map { String(cString: $0) } ?? "压缩失败"
                if let errorPointer { mp_free_string(errorPointer) }
                throw ZipWriterError.deflate(message)
            }
            if produced == 0 { throw ZipWriterError.deflate("压缩器没有完成") }
        }
        if compressed > 0xFFFF_FFFF { throw ZipWriterError.tooLarge }
        return (crc, UInt32(compressed), UInt32(uncompressed))
    }

    // MARK: - Names

    private static func rawFileName(_ path: String, utf8: Bool) throws -> Data {
        if utf8 {
            guard let data = path.data(using: .utf8) else { throw ZipWriterError.invalidName }
            return data
        }
        let cp936 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.dosChineseSimplif.rawValue)
        ))
        guard let data = path.data(using: cp936, allowLossyConversion: false),
              String(data: data, encoding: cp936) == path else {
            throw ZipWriterError.invalidName
        }
        return data
    }

    private static func unicodeExtra(for path: String, rawName: Data, utf8: Bool) throws -> Data {
        guard !utf8, let utf8Name = path.data(using: .utf8) else { return Data() }
        let crc = zipCRC(0, rawName)
        var data = Data()
        data.appendUInt16(0x7075)
        data.appendUInt16(UInt16(5 + utf8Name.count))
        data.append(1)
        data.appendUInt32(crc)
        data.append(utf8Name)
        return data
    }

    // MARK: - Dates

    private static func dosDateTime(_ date: Date) -> (UInt16, UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, min(2107, components.year ?? 1980))
        let month = max(1, min(12, components.month ?? 1))
        let day = max(1, min(31, components.day ?? 1))
        let hour = max(0, min(23, components.hour ?? 0))
        let minute = max(0, min(59, components.minute ?? 0))
        let second = max(0, min(59, components.second ?? 0))
        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }

    private static func zipCRC(_ start: UInt32, _ data: Data) -> UInt32 {
        data.withUnsafeBytes { raw in
            mp_zip_crc32(start, raw.baseAddress, raw.count)
        }
    }
}

private struct RawWriter {
    let handle: FileHandle
    var offset: UInt64 = 0
    var writeError: Error?

    mutating func write(_ data: Data) {
        guard writeError == nil else { return }
        do {
            try handle.write(contentsOf: data)
            offset += UInt64(data.count)
        } catch {
            writeError = error
        }
    }

    mutating func u16(_ value: UInt16) {
        var little = value.littleEndian
        write(Data(bytes: &little, count: 2))
    }

    mutating func u32(_ value: UInt32) {
        var little = value.littleEndian
        write(Data(bytes: &little, count: 4))
    }

    mutating func patchUInt32(_ value: UInt32, at position: UInt64) throws {
        if let writeError { throw writeError }
        let current = offset
        do {
            try handle.seek(toOffset: position)
            var little = value.littleEndian
            try handle.write(contentsOf: Data(bytes: &little, count: 4))
            try handle.seek(toOffset: current)
        } catch {
            writeError = error
            throw error
        }
    }

    mutating func finish() throws {
        if let writeError { throw writeError }
        try handle.synchronize()
        try handle.close()
    }
}

private extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        var little = value.littleEndian
        append(Data(bytes: &little, count: 2))
    }

    mutating func appendUInt32(_ value: UInt32) {
        var little = value.littleEndian
        append(Data(bytes: &little, count: 4))
    }
}
