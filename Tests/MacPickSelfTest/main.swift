import Foundation
import MacPickCore

var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !condition() {
        failures += 1
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
    }
}

func require<T>(_ value: T?, _ message: String) throws -> T {
    checks += 1
    guard let value else {
        throw TestFailure(message)
    }
    return value
}

struct TestFailure: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

func withTempDirectory(_ body: (URL) throws -> Void) throws {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("MacPickSelfTest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: url) }
    try body(url)
}

func run(_ executable: String, _ arguments: [String], cwd: URL? = nil) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.currentDirectoryURL = cwd
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

if let probe = ProcessInfo.processInfo.environment["MACPICK_PROBE"] {
    let url = URL(fileURLWithPath: probe)
    if let zip = ZipDirectory.read(from: url) {
        print("ZIP probe count=\(zip.entries.count) encoding=\(zip.detectedEncoding.rawValue) needsChoice=\(zip.needsEncodingChoice)")
        for entry in zip.entries.prefix(3) {
            print(" raw=\(entry.rawName as NSData) unicode=\(entry.unicodePath != nil) flag=\(entry.declaresUTF8)")
        }
        if let session = try? ArchiveService.open(url: url) {
            print("session encoding=\(session.info.encoding.rawValue) paths=\(session.info.entries.map(\.path))")
        }
    } else {
        print("ZIP probe failed")
    }
}

do {
    let sample = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Samples/示例项目.zip")
    if FileManager.default.fileExists(atPath: sample.path) {
        do {
            let preview = try PreviewArchive(url: sample)
            print("Sample preview entries:", preview.entries.map(\.path).joined(separator: ", "))
        } catch {
            print("Sample preview failed:", error)
        }
    }

    try withTempDirectory { dir in
        let zipURL = dir.appendingPathComponent("legacy-gbk.zip")
        try LegacyZipWriter.write(entries: [
            ("图片/", Data(), true),
            ("图片/测试文件.txt", Data("hello".utf8), false),
            ("plain.txt", Data("plain".utf8), false),
        ], to: zipURL, encoding: .gb18030)

        let session = try ArchiveService.open(url: zipURL)
        check(session.info.encoding == .gb18030, "legacy ZIP should be detected as GBK")
        check(session.rootItems.contains { $0.path == "图片" && $0.isDirectory }, "GBK folder should be readable")
        check(session.items(in: "图片").first?.name == "测试文件.txt", "GBK file name should be readable")

        let output = dir.appendingPathComponent("out", isDirectory: true)
        try session.extractAll(to: output)
        let target = output.appendingPathComponent("图片/测试文件.txt")
        check(FileManager.default.fileExists(atPath: target.path), "legacy ZIP should extract with readable name")
        check((try? String(contentsOf: target, encoding: .utf8)) == "hello", "extracted contents should match")
    }

    try withTempDirectory { dir in
        let source = dir.appendingPathComponent("项目", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: source.appendingPathComponent("说明.txt"))
        try Data("junk".utf8).write(to: source.appendingPathComponent(".DS_Store"))
        try Data("junk".utf8).write(to: source.appendingPathComponent("._说明.txt"))
        let macFolder = source.appendingPathComponent("__MACOSX", isDirectory: true)
        try FileManager.default.createDirectory(at: macFolder, withIntermediateDirectories: true)
        try Data("junk".utf8).write(to: macFolder.appendingPathComponent("ghost"))
        try FileManager.default.createSymbolicLink(
            atPath: source.appendingPathComponent("说明-link.txt").path,
            withDestinationPath: "说明.txt"
        )

        let destination = dir.appendingPathComponent("out.zip")
        let result = try CompressionService.compress(CompressionRequest(
            sources: [source],
            destination: destination,
            format: .zip,
            level: .normal,
            nameEncoding: .gbk,
            excludeMacMetadata: true
        ))
        check(result.usedEncoding == .gbk, "GBK compression should keep GBK")
        check(result.excludedItemCount > 0, "Mac junk should be excluded")

        let archive = try ArchiveService.open(url: destination)
        let paths = Set(archive.info.entries.map(\.path))
        check(paths.contains("项目/说明.txt"), "GBK ZIP should list Chinese path")
        check(paths.contains("项目/说明-link.txt"), "custom ZIP should include symlinks")
        check(!paths.contains { $0.contains(".DS_Store") }, ".DS_Store should be excluded")
        check(!paths.contains { $0.contains("__MACOSX") }, "__MACOSX should be excluded")
        check(!paths.contains { ($0 as NSString).lastPathComponent.hasPrefix("._") }, "AppleDouble files should be excluded")

        let zip = try require(ZipDirectory.read(from: destination), "compressed file should be a ZIP")
        let cp936 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.dosChineseSimplif.rawValue)
        ))
        let expectedRaw = try require("项目/说明.txt".data(using: cp936), "GBK raw name should be encodable")
        let chinese = try require(zip.entries.first { $0.rawName == expectedRaw }, "GBK raw name should use CP936 bytes")
        check(!chinese.declaresUTF8, "GBK ZIP should not set the UTF-8 flag")
        check(chinese.unicodePath != nil, "GBK ZIP should carry a UTF-8 name hint")
        let quickLook = try PreviewArchive(url: destination)
        check(quickLook.items(in: "").contains { $0.name == "项目" }, "Quick Look libarchive should read MacPick ZIP")
        check(quickLook.entry(at: "项目/说明.txt") != nil, "Quick Look engine should decode custom CP936 names")
        let extracted = dir.appendingPathComponent("custom-out", isDirectory: true)
        try archive.extractAll(to: extracted)
        check((try? String(contentsOf: extracted.appendingPathComponent("项目/说明.txt"), encoding: .utf8)) == "hello",
              "custom CP936 ZIP should extract through 7-Zip")
    }

    try withTempDirectory { dir in
        let zipURL = dir.appendingPathComponent("preview-gbk.zip")
        try LegacyZipWriter.write(entries: [
            ("图片/", Data(), true),
            ("图片/测试文件.txt", Data("preview".utf8), false),
        ], to: zipURL, encoding: .gb18030)
        let preview = try PreviewArchive(url: zipURL)
        check(preview.items(in: "").contains { $0.name == "图片" }, "libarchive preview should list GBK folder")
        check(preview.items(in: "图片").first?.name == "测试文件.txt", "libarchive preview should decode GBK names")
        guard let file = preview.entry(at: "图片/测试文件.txt") else {
            throw TestFailure("preview entry missing")
        }
        let output = dir.appendingPathComponent("preview-out", isDirectory: true)
        let produced = try preview.extract(entry: file, to: output)
        check((try? String(contentsOf: produced, encoding: .utf8)) == "preview", "libarchive preview should extract selected file")
    }

    try withTempDirectory { dir in
        let source = dir.appendingPathComponent("secret", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: source.appendingPathComponent("秘密.txt"))
        let destination = dir.appendingPathComponent("secret.zip")
        _ = try CompressionService.compress(CompressionRequest(
            sources: [source],
            destination: destination,
            format: .zip,
            level: .normal,
            nameEncoding: .gbk,
            excludeMacMetadata: true,
            password: "macpick123"
        ))
        let unlocked = try ArchiveService.open(url: destination, password: "macpick123")
        check(unlocked.info.entries.contains { $0.name == "秘密.txt" }, "encrypted ZIP should list entries")
        let output = dir.appendingPathComponent("secret-out", isDirectory: true)
        try unlocked.extractAll(to: output)
        check((try? String(contentsOf: output.appendingPathComponent("secret/秘密.txt"), encoding: .utf8)) == "secret",
              "encrypted ZIP should extract with password")
        let locked = try ArchiveService.open(url: destination)
        check(locked.info.hasEncryptedEntries, "encrypted ZIP should mark entries as encrypted")
        do {
            try locked.extractAll(to: dir.appendingPathComponent("locked-out", isDirectory: true))
            check(false, "encrypted ZIP extraction should require password")
        } catch {
            check(true, "encrypted ZIP extraction refused without password")
        }
    }

    try withTempDirectory { dir in
        let source = dir.appendingPathComponent("source", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: source.appendingPathComponent("中文.txt"))
        let destination = dir.appendingPathComponent("utf8.zip")
        _ = try CompressionService.compress(CompressionRequest(
            sources: [source],
            destination: destination,
            format: .zip,
            level: .fast,
            nameEncoding: .utf8,
            excludeMacMetadata: true
        ))
        let zip = try require(ZipDirectory.read(from: destination), "UTF-8 ZIP should parse")
        let entry = try require(zip.entries.first { $0.rawName == Data("source/中文.txt".utf8) }, "UTF-8 raw name should exist")
        check(entry.declaresUTF8, "UTF-8 ZIP should set the UTF-8 flag")
    }

    try withTempDirectory { dir in
        let source = dir.appendingPathComponent("emoji", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: source.appendingPathComponent("表情-😀.txt"))
        let destination = dir.appendingPathComponent("emoji.zip")
        let result = try CompressionService.compress(CompressionRequest(
            sources: [source],
            destination: destination,
            format: .zip,
            level: .normal,
            nameEncoding: .gbk,
            excludeMacMetadata: true
        ))
        check(result.usedEncoding == .utf8, "unrepresentable GBK names should fall back to UTF-8")
        check(result.encodingFallbackNote != nil, "fallback should be reported")
        let zip = try require(ZipDirectory.read(from: destination), "fallback ZIP should parse")
        check(zip.entries.contains {
            String(data: $0.rawName, encoding: .utf8) == "emoji/表情-😀.txt" && $0.declaresUTF8
        }, "emoji name should survive in UTF-8")
    }

    try withTempDirectory { dir in
        let source = dir.appendingPathComponent("source", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("tar content".utf8).write(to: source.appendingPathComponent("hello.txt"))
        let tarGZ = dir.appendingPathComponent("sample.tar.gz")
        let status = try run("/usr/bin/tar", ["-czf", tarGZ.path, "-C", dir.path, "source"])
        check(status == 0, "test tarball should be created")

        let session = try ArchiveService.open(url: tarGZ)
        check(session.info.entries.contains { $0.path.contains("hello.txt") }, "tar.gz should list contents")
        let preview = try PreviewArchive(url: tarGZ)
        check(preview.entries.contains { $0.path.contains("hello.txt") }, "Quick Look engine should read tar.gz")
        let output = dir.appendingPathComponent("tar-out", isDirectory: true)
        try session.extractAll(to: output)
        check(FileManager.default.fileExists(atPath: output.appendingPathComponent("source/hello.txt").path)
            || FileManager.default.fileExists(atPath: output.appendingPathComponent("hello.txt").path),
            "tar.gz should extract")
    }

    try withTempDirectory { dir in
        let source = dir.appendingPathComponent("seven", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("seven".utf8).write(to: source.appendingPathComponent("七.txt"))
        let destination = dir.appendingPathComponent("test.7z")
        let result = try CompressionService.compress(CompressionRequest(
            sources: [source],
            destination: destination,
            format: .sevenZ,
            level: .maximum,
            nameEncoding: .utf8,
            excludeMacMetadata: true
        ))
        check(result.byteCount > 0, "7z should be written")
        let session = try ArchiveService.open(url: destination)
        check(session.info.entries.contains { $0.path == "seven/七.txt" }, "7z should round-trip")
        let preview = try PreviewArchive(url: destination)
        check(preview.entries.contains { $0.path == "seven/七.txt" }, "Quick Look engine should read 7z")
    }
} catch {
    failures += 1
    FileHandle.standardError.write(Data("ERROR: \(error)\n".utf8))
}

if failures == 0 {
    print("MacPick self-test passed: \(checks) checks")
    exit(0)
} else {
    print("MacPick self-test failed: \(failures) failure(s) out of \(checks) checks")
    exit(1)
}

private enum LegacyZipWriter {
    static func write(
        entries: [(String, Data, Bool)],
        to url: URL,
        encoding: ArchiveNameEncoding
    ) throws {
        var output = Data()
        var central = Data()
        for (name, data, isDirectory) in entries {
            let raw = try require(name.data(using: encoding.stringEncoding), "encode legacy name")
            let crc = crc32(data)
            let offset = UInt32(output.count)
            output.appendUInt32(0x0403_4B50)
            output.appendUInt16(20)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt16(0)
            output.appendUInt32(crc)
            output.appendUInt32(UInt32(data.count))
            output.appendUInt32(UInt32(data.count))
            output.appendUInt16(UInt16(raw.count))
            output.appendUInt16(0)
            output.append(raw)
            if !isDirectory { output.append(data) }

            central.appendUInt32(0x0201_4B50)
            central.appendUInt16(0x0314)
            central.appendUInt16(20)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt32(crc)
            central.appendUInt32(UInt32(data.count))
            central.appendUInt32(UInt32(data.count))
            central.appendUInt16(UInt16(raw.count))
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt32(isDirectory ? 0x10 : 0)
            central.appendUInt32(offset)
            central.append(raw)
        }
        let centralOffset = UInt32(output.count)
        output.append(central)
        output.appendUInt32(0x0605_4B50)
        output.appendUInt16(0)
        output.appendUInt16(0)
        output.appendUInt16(UInt16(entries.count))
        output.appendUInt16(UInt16(entries.count))
        output.appendUInt32(UInt32(central.count))
        output.appendUInt32(centralOffset)
        output.appendUInt16(0)
        try output.write(to: url)
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc >> 1) ^ (0xEDB8_8320 & (0 &- (crc & 1)))
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendUInt32(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
