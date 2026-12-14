import Foundation

public enum ArchiveNameEncoding: String, CaseIterable, Codable, Sendable {
    case utf8
    case gb18030
    case big5
    case shiftJIS
    case windowsLatin1
    case dosLatin

    public var stringEncoding: String.Encoding {
        switch self {
        case .utf8:
            return .utf8
        case .gb18030:
            let cf = CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
            return String.Encoding(rawValue: cf)
        case .big5:
            let cf = CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.dosChineseTrad.rawValue)
            )
            return String.Encoding(rawValue: cf)
        case .shiftJIS:
            let cf = CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)
            )
            return String.Encoding(rawValue: cf)
        case .windowsLatin1:
            return .windowsCP1252
        case .dosLatin:
            let cf = CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.dosLatin1.rawValue)
            )
            return String.Encoding(rawValue: cf)
        }
    }

    public var displayName: String {
        switch self {
        case .utf8: return "UTF-8"
        case .gb18030: return "GBK / GB18030"
        case .big5: return "Big5"
        case .shiftJIS: return "Shift-JIS"
        case .windowsLatin1: return "Windows-1252"
        case .dosLatin: return "DOS Latin"
        }
    }

    public var badgeName: String {
        switch self {
        case .utf8: return "UTF-8"
        case .gb18030: return "GBK"
        case .big5: return "Big5"
        case .shiftJIS: return "Shift-JIS"
        case .windowsLatin1: return "CP1252"
        case .dosLatin: return "CP437"
        }
    }

    public var canBeChosenForReading: Bool {
        switch self {
        case .utf8, .gb18030, .big5, .shiftJIS, .windowsLatin1, .dosLatin: return true
        }
    }
}

public enum ArchiveFormat: String, Sendable, CaseIterable {
    case zip = "zip"
    case sevenZ = "7z"

    public var displayName: String {
        switch self {
        case .zip: return "ZIP"
        case .sevenZ: return "7z"
        }
    }

    public var fileExtension: String {
        rawValue
    }
}

public enum WindowsNameEncoding: String, CaseIterable, Sendable {
    case gbk
    case utf8

    public var displayName: String {
        switch self {
        case .gbk: return "Windows 中文 (GBK)"
        case .utf8: return "跨平台 (UTF-8)"
        }
    }

    public var detail: String {
        switch self {
        case .gbk: return "中文 Windows 资源管理器直接显示中文，推荐发给同事。"
        case .utf8: return "macOS、Linux 和现代 Windows 通用，旧版 Windows 可能乱码。"
        }
    }
}

public enum CompressionLevel: Int, CaseIterable, Sendable {
    case store = 0
    case fast = 1
    case normal = 5
    case maximum = 7
    case ultra = 9

    public var displayName: String {
        switch self {
        case .store: return "仅打包"
        case .fast: return "快速"
        case .normal: return "标准"
        case .maximum: return "较小"
        case .ultra: return "最小"
        }
    }
}

public struct ArchiveEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let index: Int
    /// UTF-8 display path, using `/` separators.
    public let path: String
    /// The path exactly as 7-Zip lists it. This is what extraction must pass back.
    public let archivePath: String
    public let isDirectory: Bool
    public let size: Int64
    public let packedSize: Int64
    public let modified: Date?
    public let crc: String?
    public let isEncrypted: Bool
    public let method: String?

    public init(
        id: String,
        index: Int,
        path: String,
        archivePath: String,
        isDirectory: Bool,
        size: Int64,
        packedSize: Int64,
        modified: Date?,
        crc: String?,
        isEncrypted: Bool,
        method: String?
    ) {
        self.id = id
        self.index = index
        self.path = path
        self.archivePath = archivePath
        self.isDirectory = isDirectory
        self.size = size
        self.packedSize = packedSize
        self.modified = modified
        self.crc = crc
        self.isEncrypted = isEncrypted
        self.method = method
    }

    public var name: String {
        (path as NSString).lastPathComponent
    }

    public var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    public var parentPath: String {
        let p = (path as NSString).deletingLastPathComponent
        return p == "." ? "" : p
    }

    public var isArchive: Bool {
        ArchiveFormatCatalog.archiveExtensions.contains(fileExtension)
    }

    public var syntheticFolder: ArchiveEntry? {
        guard id.hasPrefix("dir:") else { return nil }
        return self
    }

    public static func syntheticFolder(path: String) -> ArchiveEntry {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return ArchiveEntry(
            id: "dir:\(clean)",
            index: Int.max,
            path: clean,
            archivePath: clean,
            isDirectory: true,
            size: 0,
            packedSize: 0,
            modified: nil,
            crc: nil,
            isEncrypted: false,
            method: nil
        )
    }
}

public struct ArchiveInfo: Sendable {
    public let url: URL
    public let formatName: String
    public let physicalSize: Int64
    public let entries: [ArchiveEntry]
    public let encoding: ArchiveNameEncoding
    public let encodingWasDetected: Bool
    public let hasEncryptedEntries: Bool

    public var fileCount: Int { entries.lazy.filter { !$0.isDirectory }.count }
    public var folderCount: Int { entries.lazy.filter(\.isDirectory).count }
    public var totalUncompressedSize: Int64 {
        entries.lazy.filter { !$0.isDirectory }.reduce(0) { $0 + $1.size }
    }
}

public struct ArchiveFormatCatalog {
    public static let archiveExtensions: Set<String> = [
        "zip", "zipx", "7z", "rar", "tar", "tgz", "tbz", "tbz2", "txz",
        "gz", "bz2", "xz", "zst", "lzma", "lz4", "z", "cab", "iso", "dmg",
        "pkg", "xar", "cpio", "ar", "deb", "rpm", "apk", "jar", "aar",
        "cbz", "cbr", "lha", "lzh", "sit", "sitx", "arj", "sea", "chm",
        "msi", "exe", "001", "z01", "zip.001", "7z.001", "tar.gz",
        "tar.bz2", "tar.xz", "tar.zst", "tar.lz4", "tar.z",
    ]

    public static let quickLookExtensions: [String] = [
        "zip", "zipx", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2",
        "xz", "txz", "zst", "tzst", "lzma", "lz4", "z", "cab", "iso", "dmg",
        "pkg", "xar", "cpio", "ar", "deb", "rpm", "apk", "jar", "cbz", "cbr",
        "lha", "lzh", "sit", "sitx", "arj", "chm", "msi", "001", "z01",
    ]

    public static func isArchive(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let name = url.lastPathComponent.lowercased()
        if archiveExtensions.contains((name as NSString).pathExtension) {
            return true
        }
        return archiveExtensions.contains { name.hasSuffix("." + $0) }
    }
}

public struct CompressionRequest: Sendable {
    public var sources: [URL]
    public var destination: URL
    public var format: ArchiveFormat
    public var level: CompressionLevel
    public var nameEncoding: WindowsNameEncoding
    public var excludeMacMetadata: Bool
    public var password: String?

    public init(
        sources: [URL],
        destination: URL,
        format: ArchiveFormat = .zip,
        level: CompressionLevel = .normal,
        nameEncoding: WindowsNameEncoding = .gbk,
        excludeMacMetadata: Bool = true,
        password: String? = nil
    ) {
        self.sources = sources
        self.destination = destination
        self.format = format
        self.level = level
        self.nameEncoding = nameEncoding
        self.excludeMacMetadata = excludeMacMetadata
        self.password = password
    }
}

public struct CompressionResult: Sendable {
    public let destination: URL
    public let byteCount: Int64
    public let usedEncoding: WindowsNameEncoding
    public let encodingFallbackNote: String?
    public let excludedItemCount: Int
}

public enum MacPickError: LocalizedError, Sendable {
    case toolMissing
    case commandFailed(String)
    case noReadableEntries
    case invalidArchive(String)
    case destinationUnavailable
    case extractionFailed(String)
    case compressionFailed(String)
    case noFilesToCompress
    case namesNeedUTF8([String])
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .toolMissing:
            return "找不到内置的 7-Zip 引擎。"
        case .commandFailed(let message):
            return message
        case .noReadableEntries:
            return "这个压缩包里没有可读取的文件。"
        case .invalidArchive(let message):
            return "无法打开压缩包：\(message)"
        case .destinationUnavailable:
            return "目标位置不可用。"
        case .extractionFailed(let message):
            return "解压失败：\(message)"
        case .compressionFailed(let message):
            return "压缩失败：\(message)"
        case .noFilesToCompress:
            return "没有可压缩的文件。"
        case .namesNeedUTF8(let names):
            let sample = names.prefix(3).joined(separator: "、")
            return "这些文件名无法用 GBK 表示：\(sample)。"
        case .cancelled:
            return "已取消。"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .toolMissing:
            return "请重新构建应用，或从 7-zip.org 下载 7zz 放入 Contents/Resources。"
        case .namesNeedUTF8:
            return "选择 UTF-8 编码可以完整保留这些文件名。"
        default:
            return nil
        }
    }
}
