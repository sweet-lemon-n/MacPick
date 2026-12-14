import Foundation

public final class ArchiveSession {
    public let url: URL
    public let password: String?
    public let info: ArchiveInfo
    private let zipDirectory: ZipDirectory?
    private let entryByPath: [String: ArchiveEntry]
    private let backingURL: URL
    private let ownedTemporaryDirectory: URL?

    init(
        url: URL,
        password: String?,
        info: ArchiveInfo,
        zipDirectory: ZipDirectory?,
        backingURL: URL? = nil,
        ownedTemporaryDirectory: URL? = nil
    ) {
        self.url = url
        self.password = password
        self.info = info
        self.zipDirectory = zipDirectory
        self.backingURL = backingURL ?? url
        self.ownedTemporaryDirectory = ownedTemporaryDirectory
        self.entryByPath = Dictionary(
            info.entries.map { ($0.path, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    deinit {
        if let ownedTemporaryDirectory {
            try? FileManager.default.removeItem(at: ownedTemporaryDirectory)
        }
    }

    public var displayName: String { url.lastPathComponent }

    public var archiveBaseName: String {
        var name = url.lastPathComponent
        let lower = name.lowercased()
        for suffix in [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar.lz4", ".tar.z"] {
            if lower.hasSuffix(suffix) {
                name = String(name.dropLast(suffix.count))
                return name
            }
        }
        return (name as NSString).deletingPathExtension
    }

    public var rootItems: [ArchiveEntry] { items(in: "") }

    public func items(in folder: String) -> [ArchiveEntry] {
        let prefix = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var children: [String: ArchiveEntry] = [:]

        for entry in info.entries {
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
                if let existing = children[childPath], !existing.id.hasPrefix("dir:") {
                    continue
                }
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

    public func reloaded(using encoding: ArchiveNameEncoding) throws -> ArchiveSession {
        guard let zipDirectory else { return self }
        let names = zipDirectory.decodedNames(using: encoding)
        let listing = try SevenZipLister.list(url: backingURL, password: password)
        return try ArchiveService.makeSession(
            url: url,
            password: password,
            listing: listing,
            zipDirectory: zipDirectory,
            zipDisplayPaths: names,
            selectedEncoding: encoding,
            wasDetected: false,
            backingURL: backingURL,
            ownedTemporaryDirectory: ownedTemporaryDirectory,
            formatName: info.formatName
        )
    }

    // MARK: - Extraction

    public func extractAll(to destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let needsNameRepair = info.entries.contains { entry in
            Self.normalizedKey(entry.archivePath) != Self.normalizedKey(entry.path)
        }
        guard needsNameRepair else {
            try runFullExtraction(to: destination)
            return
        }

        let staging = fm.temporaryDirectory
            .appendingPathComponent("MacPick-extract-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        try runFullExtraction(to: staging)
        try copyMappedTree(from: staging, to: destination)
    }

    public func extract(entry: ArchiveEntry, to destinationDirectory: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let staging = fm.temporaryDirectory
            .appendingPathComponent("MacPick-extract-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        var args = ["x", "-y", "-bd", "-bso0", "-bsp0", "-o\(staging.path)", "-sccUTF-8", "-spd"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(backingURL.path)
        args.append(entry.archivePath)
        let result = try SevenZipTool.run(args)
        guard result.status == 0 else {
            throw MacPickError.extractionFailed(Self.clean(result.combined))
        }

        let extracted = try locateExtractedItem(
            in: staging,
            archivePath: entry.archivePath,
            expectedName: entry.name
        )
        let target = Self.uniqueURL(destinationDirectory.appendingPathComponent(entry.name))

        if entry.isDirectory {
            try Self.copyMappedDirectory(
                from: extracted,
                to: target,
                selectedEntry: entry,
                allEntries: info.entries
            )
        } else {
            try fm.moveItem(at: extracted, to: target)
        }
        return target
    }

    public func extract(entries: [ArchiveEntry], to destinationDirectory: URL) throws -> [URL] {
        var urls: [URL] = []
        for entry in entries {
            urls.append(try extract(entry: entry, to: destinationDirectory))
        }
        return urls
    }

    public func test() throws -> String {
        var args = ["t", "-bd", "-bso0", "-sccUTF-8"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(backingURL.path)
        let result = try SevenZipTool.run(args)
        guard result.status == 0 else {
            throw MacPickError.extractionFailed(Self.clean(result.combined))
        }
        return "压缩包完整，没有发现损坏。"
    }

    public func makeTemporaryCopy(of entry: ArchiveEntry) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacPick-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try extract(entry: entry, to: dir)
    }

    // MARK: - Extraction internals

    private func runFullExtraction(to destination: URL) throws {
        var args = ["x", "-y", "-bd", "-bso0", "-bsp0", "-o\(destination.path)", "-sccUTF-8"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(backingURL.path)
        let result = try SevenZipTool.run(args)
        guard result.status == 0 else {
            throw MacPickError.extractionFailed(Self.clean(result.combined))
        }
    }

    private func copyMappedTree(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let mapping = Dictionary(
            info.entries.map { (Self.normalizedKey($0.archivePath), $0.path) },
            uniquingKeysWith: { first, _ in first }
        )
        guard let enumerator = fm.enumerator(
            at: source,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [],
            errorHandler: nil
        ) else {
            throw MacPickError.extractionFailed("无法读取解压结果。")
        }
        let prefix = source.standardizedFileURL.path + "/"
        for case let item as URL in enumerator {
            let standardized = item.standardizedFileURL.path
            guard standardized.hasPrefix(prefix) else { continue }
            let relative = String(standardized.dropFirst(prefix.count))
            let display = mapping[Self.normalizedKey(relative)] ?? relative
            let target = destination.appendingPathComponent(display)
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
            } else {
                try fm.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.copyItem(at: item, to: target)
            }
        }
    }

    private static func copyMappedDirectory(
        from source: URL,
        to destination: URL,
        selectedEntry: ArchiveEntry,
        allEntries: [ArchiveEntry]
    ) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let mapping = Dictionary(
            allEntries.map { (normalizedKey($0.archivePath), $0.path) },
            uniquingKeysWith: { first, _ in first }
        )
        let selectedArchive = normalizedKey(selectedEntry.archivePath)
        let selectedDisplay = selectedEntry.path
        func mappedRelative(_ relative: String) -> String {
            let absolute = selectedArchive.isEmpty ? relative : selectedArchive + "/" + relative
            guard let displayAbsolute = mapping[normalizedKey(absolute)] else {
                return relative
            }
            if displayAbsolute.hasPrefix(selectedDisplay + "/") {
                return String(displayAbsolute.dropFirst(selectedDisplay.count + 1))
            }
            return (displayAbsolute as NSString).lastPathComponent
        }
        guard let enumerator = fm.enumerator(
            at: source,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [],
            errorHandler: nil
        ) else {
            throw MacPickError.extractionFailed("无法读取解压结果。")
        }
        let prefix = source.standardizedFileURL.path + "/"
        for case let item as URL in enumerator {
            let standardized = item.standardizedFileURL.path
            guard standardized.hasPrefix(prefix) else { continue }
            let relative = String(standardized.dropFirst(prefix.count))
            let target = destination.appendingPathComponent(mappedRelative(relative))
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
            } else {
                try fm.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.copyItem(at: item, to: target)
            }
        }
    }

    private func locateExtractedItem(
        in staging: URL,
        archivePath: String,
        expectedName: String
    ) throws -> URL {
        let fm = FileManager.default
        let direct = staging.appendingPathComponent(Self.normalizeArchivePath(archivePath))
        if fm.fileExists(atPath: direct.path) { return direct }

        if let enumerator = fm.enumerator(
            at: staging,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [],
            errorHandler: nil
        ) {
            var matches: [URL] = []
            let expectedArchiveName = (Self.normalizeArchivePath(archivePath) as NSString).lastPathComponent
            for case let item as URL in enumerator {
                if item.lastPathComponent == expectedName
                    || item.lastPathComponent == expectedArchiveName {
                    matches.append(item)
                }
            }
            if matches.count == 1, let match = matches.first { return match }
            if let first = matches.first { return first }
        }
        throw MacPickError.extractionFailed("没有找到“\(expectedName)”。")
    }

    // MARK: - Helpers

    static func normalizeArchivePath(_ raw: String) -> String {
        var path = raw.replacingOccurrences(of: "\\", with: "/")
        while path.hasPrefix("./") { path.removeFirst(2) }
        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path
    }

    static func normalizeDisplayPath(_ raw: String) -> String {
        let parts = raw
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .filter { $0 != "." && $0 != ".." }
            .map(String.init)
        return parts.joined(separator: "/")
    }

    static func normalizedKey(_ raw: String) -> String {
        normalizeArchivePath(raw).precomposedStringWithCanonicalMapping
    }

    static func clean(_ text: String) -> String {
        let lines = text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                !line.isEmpty
                    && !line.hasPrefix("7-Zip ")
                    && !line.hasPrefix("Scanning the drive")
                    && !line.hasPrefix("Extracting archive")
                    && !line.hasPrefix("Everything is Ok")
            }
        return lines.suffix(4).joined(separator: " ")
    }

    static func uniqueURL(_ url: URL) -> URL {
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
}

public enum ArchiveService {
    public static func open(url: URL, password: String? = nil) throws -> ArchiveSession {
        var listing = try SevenZipLister.list(url: url, password: password)
        var backingURL = url
        var ownedTemporaryDirectory: URL?
        var formatOverride: String?
        if shouldUnwrap(listing: listing, originalURL: url) {
            if let unwrapped = try? unwrap(
                url: url,
                password: password,
                formatName: archiveTypeName(for: url)
            ) {
                backingURL = unwrapped.url
                listing = unwrapped.listing
                ownedTemporaryDirectory = unwrapped.temporaryDirectory
                formatOverride = unwrapped.formatName
            }
        }
        let zipDirectory: ZipDirectory?
        if readMagic(url: backingURL) == "zip" {
            zipDirectory = ZipDirectory.read(from: backingURL)
        } else {
            zipDirectory = nil
        }
        let displayPaths = zipDirectory?.decodedNames() ?? []
        return try makeSession(
            url: url,
            password: password,
            listing: listing,
            zipDirectory: zipDirectory,
            zipDisplayPaths: displayPaths,
            selectedEncoding: zipDirectory?.detectedEncoding,
            wasDetected: true,
            backingURL: backingURL,
            ownedTemporaryDirectory: ownedTemporaryDirectory,
            formatName: formatOverride
        )
    }

    static func makeSession(
        url: URL,
        password: String?,
        listing: SevenZipListing,
        zipDirectory: ZipDirectory?,
        zipDisplayPaths: [String],
        selectedEncoding: ArchiveNameEncoding?,
        wasDetected: Bool,
        backingURL: URL? = nil,
        ownedTemporaryDirectory: URL? = nil,
        formatName formatNameOverride: String? = nil
    ) throws -> ArchiveSession {
        guard !listing.entries.isEmpty else {
            throw MacPickError.noReadableEntries
        }
        let archiveItems = listing.entries
        let mappedZip = mapZipNames(
            archiveItems: archiveItems,
            zipDirectory: zipDirectory,
            displayPaths: zipDisplayPaths
        )

        var entries: [ArchiveEntry] = []
        var seenIDs = Set<String>()
        for (index, item) in archiveItems.enumerated() {
            let display = mappedZip[index] ?? item.path
            let displayPath = ArchiveSession.normalizeDisplayPath(display)
            guard !displayPath.isEmpty else { continue }
            let id = "\(index):\(displayPath)"
            guard seenIDs.insert(id).inserted else { continue }
            entries.append(ArchiveEntry(
                id: id,
                index: index,
                path: displayPath,
                archivePath: item.path,
                isDirectory: item.isDirectory,
                size: item.size,
                packedSize: item.packedSize,
                modified: item.modified,
                crc: item.crc,
                isEncrypted: item.encrypted,
                method: item.method
            ))
        }
        guard !entries.isEmpty else {
            throw MacPickError.noReadableEntries
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attributes?[.size] as? NSNumber)?.int64Value ?? listing.physicalSize
        let info = ArchiveInfo(
            url: url,
            formatName: formatNameOverride ?? listing.typeName.uppercased(),
            physicalSize: fileSize,
            entries: entries,
            encoding: selectedEncoding ?? .utf8,
            encodingWasDetected: wasDetected,
            hasEncryptedEntries: entries.contains(where: \.isEncrypted)
        )
        return ArchiveSession(
            url: url,
            password: password,
            info: info,
            zipDirectory: zipDirectory,
            backingURL: backingURL,
            ownedTemporaryDirectory: ownedTemporaryDirectory
        )
    }

    private struct Unwrapped {
        var url: URL
        var listing: SevenZipListing
        var temporaryDirectory: URL
        var formatName: String
    }

    private static func shouldUnwrap(listing: SevenZipListing, originalURL: URL) -> Bool {
        let type = listing.typeName.lowercased()
        let compressionTypes = ["gzip", "bzip2", "xz", "zstd", "lzma", "lz4"]
        guard compressionTypes.contains(type), listing.entries.count == 1 else { return false }
        let name = listing.entries[0].path.lowercased()
        return name.hasSuffix(".tar") || originalURL.lastPathComponent.lowercased().contains(".tar.")
    }

    private static func unwrap(
        url: URL,
        password: String?,
        formatName: String
    ) throws -> Unwrapped {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory
            .appendingPathComponent("MacPick-unwrapped-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        do {
            var args = ["x", "-y", "-bd", "-bso0", "-bsp0", "-sccUTF-8", "-o\(temp.path)"]
            if let password, !password.isEmpty { args.append("-p\(password)") }
            args.append(url.path)
            let result = try SevenZipTool.run(args)
            guard result.status == 0 else {
                throw MacPickError.invalidArchive(ArchiveSession.clean(result.combined))
            }
            let children = try fm.contentsOfDirectory(
                at: temp,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            guard let tarURL = children.first(where: {
                $0.pathExtension.lowercased() == "tar" && (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false
            }) ?? children.first else {
                throw MacPickError.invalidArchive("找不到内层的 tar 文件。")
            }
            let innerListing = try SevenZipLister.list(url: tarURL, password: password)
            return Unwrapped(
                url: tarURL,
                listing: innerListing,
                temporaryDirectory: temp,
                formatName: formatName
            )
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
    }

    private static func archiveTypeName(for url: URL) -> String {
        let lower = url.lastPathComponent.lowercased()
        for suffix in ["tar.gz", "tar.bz2", "tar.xz", "tar.zst", "tar.lz4", "tar.lzma", "tar.z"] {
            if lower.hasSuffix("." + suffix) {
                return suffix.uppercased()
            }
        }
        switch url.pathExtension.lowercased() {
        case "tgz": return "TAR.GZ"
        case "tbz", "tbz2": return "TAR.BZ2"
        case "txz": return "TAR.XZ"
        case "tzst": return "TAR.ZST"
        default: return url.pathExtension.uppercased()
        }
    }

    private static func mapZipNames(
        archiveItems: [SevenZipListingEntry],
        zipDirectory: ZipDirectory?,
        displayPaths: [String]
    ) -> [Int: String] {
        guard let zipDirectory,
              zipDirectory.entries.count == displayPaths.count else { return [:] }
        let zipEntries = zipDirectory.entries
        var result: [Int: String] = [:]

        if zipEntries.count == archiveItems.count {
            for index in zipEntries.indices {
                result[index] = displayPaths[index]
            }
            return result
        }

        var available = Dictionary(uniqueKeysWithValues: zipEntries.enumerated().map { ($0.offset, $0.element) })
        for (index, item) in archiveItems.enumerated() {
            let match = available.first { _, candidate in
                let sameFolder = candidate.isDirectory == item.isDirectory
                let sameSize = candidate.uncompressedSize == 0 || candidate.uncompressedSize == item.size
                let sameCRC: Bool
                if let crc = item.crc, candidate.crc32 != 0 {
                    sameCRC = String(format: "%08X", candidate.crc32).caseInsensitiveCompare(crc) == .orderedSame
                } else {
                    sameCRC = true
                }
                return sameFolder && sameSize && sameCRC
            }
            if let match {
                result[index] = displayPaths[match.key]
                available.removeValue(forKey: match.key)
            }
        }
        return result
    }

    private static func readMagic(url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 8), data.count >= 4 else { return nil }
        if data[0] == 0x50, data[1] == 0x4B { return "zip" }
        if data[0] == 0x37, data[1] == 0x7A, data[2] == 0xBC, data[3] == 0xAF { return "7z" }
        if data[0] == 0x52, data[1] == 0x61, data[2] == 0x72, data[3] == 0x21 { return "rar" }
        return nil
    }
}
