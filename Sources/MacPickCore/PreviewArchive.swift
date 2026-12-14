import Foundation
import CLibArchive

public final class PreviewArchive {
    public let url: URL
    public let entries: [ArchiveEntry]
    public let formatName: String
    public let encoding: ArchiveNameEncoding
    private let charset: String?
    private let entryByPath: [String: ArchiveEntry]

    public var displayName: String { url.lastPathComponent }
    public var archiveBaseName: String {
        (url.lastPathComponent as NSString).deletingPathExtension
    }
    public var fileCount: Int { entries.lazy.filter { !$0.isDirectory }.count }
    public var totalUncompressedSize: Int64 {
        entries.lazy.filter { !$0.isDirectory }.reduce(0) { $0 + $1.size }
    }
    public var physicalSize: Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    public init(url: URL) throws {
        self.url = url
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            throw MacPickError.invalidArchive("文件不存在。")
        }

        var zipDirectory: ZipDirectory?
        if let handle = try? FileHandle(forReadingFrom: url),
           let magic = try? handle.read(upToCount: 4),
           magic.count >= 2, magic[0] == 0x50, magic[1] == 0x4B {
            zipDirectory = ZipDirectory.read(from: url)
        }
        let encoding = zipDirectory?.detectedEncoding ?? .utf8
        let resolvedCharset = Self.charsetName(for: encoding, zip: zipDirectory != nil)
        self.encoding = encoding
        self.charset = resolvedCharset
        self.formatName = Self.formatName(for: url)

        var list = MPArchiveList()
        var errorPointer: UnsafeMutablePointer<CChar>?
        let result = url.path.withCString { path in
            (resolvedCharset ?? "").withCString { charsetCString in
                mp_archive_list(path, resolvedCharset == nil ? nil : charsetCString, &list, &errorPointer)
            }
        }
        if result != 0 {
            let message = errorPointer.map { String(cString: $0) } ?? "无法读取压缩包。"
            if let errorPointer { mp_free_string(errorPointer) }
            throw MacPickError.invalidArchive(message)
        }
        defer { mp_free_list(&list) }
        guard let rawEntries = list.entries, list.count > 0 else {
            throw MacPickError.noReadableEntries
        }

        var previewEntries: [(String, MPArchiveEntry)] = []
        for index in 0..<Int(list.count) {
            let raw = rawEntries[index]
            guard let pathPointer = raw.path else { continue }
            let path = String(cString: pathPointer)
            previewEntries.append((path, raw))
        }

        let decodedNames = zipDirectory?.decodedNames()
        var built: [ArchiveEntry] = []
        for (index, pair) in previewEntries.enumerated() {
            let (archivePath, raw) = pair
            var display = archivePath
            if let decodedNames, decodedNames.count == previewEntries.count, index < decodedNames.count {
                display = decodedNames[index]
            }
            let clean = ArchiveSession.normalizeDisplayPath(display)
            guard !clean.isEmpty else { continue }
            built.append(ArchiveEntry(
                id: "preview-\(index):\(clean)",
                index: index,
                path: clean,
                archivePath: ArchiveSession.normalizeArchivePath(archivePath),
                isDirectory: raw.is_directory != 0,
                size: raw.size,
                packedSize: 0,
                modified: raw.mtime > 0 ? Date(timeIntervalSince1970: TimeInterval(raw.mtime)) : nil,
                crc: nil,
                isEncrypted: false,
                method: nil
            ))
        }
        guard !built.isEmpty else {
            throw MacPickError.noReadableEntries
        }
        self.entries = built
        self.entryByPath = Dictionary(built.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func items(in folder: String) -> [ArchiveEntry] {
        let prefix = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var children: [String: ArchiveEntry] = [:]
        for entry in entries {
            let remainder: String
            if prefix.isEmpty {
                remainder = entry.path
            } else if entry.path == prefix {
                continue
            } else if entry.path.hasPrefix(prefix + "/") {
                remainder = String(entry.path.dropFirst(prefix.count + 1))
            } else {
                continue
            }
            guard !remainder.isEmpty else { continue }
            if let slash = remainder.firstIndex(of: "/") {
                let component = String(remainder[..<slash])
                let childPath = prefix.isEmpty ? component : prefix + "/" + component
                if let existing = children[childPath], !existing.id.hasPrefix("dir:") { continue }
                children[childPath] = ArchiveEntry.syntheticFolder(path: childPath)
            } else {
                let childPath = prefix.isEmpty ? remainder : prefix + "/" + remainder
                if children[childPath]?.id.hasPrefix("dir:") == true || children[childPath] == nil {
                    children[childPath] = entry
                }
            }
        }
        return children.values.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    public func entry(at path: String) -> ArchiveEntry? {
        entryByPath[path]
    }

    public func breadcrumb(for folder: String) -> [String] {
        guard !folder.isEmpty else { return [] }
        var result: [String] = []
        var current = ""
        for component in folder.split(separator: "/") {
            current = current.isEmpty ? String(component) : current + "/" + component
            result.append(current)
        }
        return result
    }

    public func extract(entry: ArchiveEntry, to destinationDirectory: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let cacheRoot = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let temp = cacheRoot
            .appendingPathComponent("MacPickPreview", isDirectory: true)
            .appendingPathComponent("extract-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }

        var errorPointer: UnsafeMutablePointer<CChar>?
        let result: Int32 = url.path.withCString { archivePath in
            temp.path.withCString { destination in
                (charset ?? "").withCString { charsetCString -> Int32 in
                    if entry.isDirectory {
                        return Int32(mp_archive_extract(
                            archivePath, nil, entry.archivePath, destination,
                            charset == nil ? nil : charsetCString, &errorPointer
                        ))
                    }
                    return Int32(mp_archive_extract(
                        archivePath, entry.archivePath, nil, destination,
                        charset == nil ? nil : charsetCString, &errorPointer
                    ))
                }
            }
        }
        if result < 0 {
            let message = errorPointer.map { String(cString: $0) } ?? "解压失败。"
            if let errorPointer { mp_free_string(errorPointer) }
            throw MacPickError.extractionFailed(message)
        }
        let direct = temp.appendingPathComponent(entry.archivePath)
        let extracted: URL
        if fm.fileExists(atPath: direct.path) {
            extracted = direct
        } else if let found = findExtracted(in: temp, expectedName: entry.name) {
            extracted = found
        } else {
            throw MacPickError.extractionFailed("没有找到“\(entry.name)”。")
        }
        let target = Self.uniqueURL(destinationDirectory.appendingPathComponent(entry.name))
        try fm.moveItem(at: extracted, to: target)
        return target
    }

    private func findExtracted(in root: URL, expectedName: String) -> URL? {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [],
            errorHandler: nil
        ) else { return nil }
        var matches: [URL] = []
        for case let item as URL in enumerator where item.lastPathComponent == expectedName {
            matches.append(item)
        }
        return matches.count == 1 ? matches[0] : matches.first
    }

    private static func uniqueURL(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let base = url.deletingPathExtension()
        let ext = url.pathExtension
        var index = 2
        while true {
            let name = ext.isEmpty ? "\(base.lastPathComponent) \(index)" : "\(base.lastPathComponent) \(index).\(ext)"
            let candidate = base.deletingLastPathComponent().appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    private static func charsetName(for encoding: ArchiveNameEncoding, zip: Bool) -> String? {
        guard zip, encoding != .utf8 else { return nil }
        switch encoding {
        case .gb18030: return "GBK"
        case .big5: return "CP950"
        case .shiftJIS: return "CP932"
        case .windowsLatin1: return "CP1252"
        case .dosLatin: return "CP437"
        case .utf8: return nil
        }
    }

    private static func formatName(for url: URL) -> String {
        let lower = url.lastPathComponent.lowercased()
        for suffix in ["tar.gz", "tar.bz2", "tar.xz", "tar.zst", "tar.lz4", "tar.lzma", "tar.z"] {
            if lower.hasSuffix("." + suffix) { return suffix.uppercased() }
        }
        switch url.pathExtension.lowercased() {
        case "tgz": return "TAR.GZ"
        case "tbz", "tbz2": return "TAR.BZ2"
        case "txz": return "TAR.XZ"
        case "tzst": return "TAR.ZST"
        default: return url.pathExtension.uppercased()
        }
    }
}
