import Foundation

struct ToolRunResult: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String

    var combined: String {
        [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

public enum SevenZipTool {
    public static var executableURL: URL {
        let fm = FileManager.default
        if let override = ProcessInfo.processInfo.environment["MACPICK_7ZZ"],
           fm.fileExists(atPath: override) {
            return URL(fileURLWithPath: override)
        }

        var candidates: [URL] = []
        let bundles = [Bundle.main, Bundle(for: BundleToken.self)]
        for bundle in bundles {
            if let resource = bundle.url(forResource: "7zz", withExtension: nil) {
                candidates.append(resource)
            }
            candidates.append(bundle.bundleURL.appendingPathComponent("Contents/Resources/7zz"))
            candidates.append(bundle.bundleURL.appendingPathComponent("Resources/7zz"))
        }

        let commandLineExecutable = CommandLine.arguments.first.map { URL(fileURLWithPath: $0) }
        let executable = Bundle(for: BundleToken.self).executableURL
            ?? Bundle.main.executableURL
            ?? commandLineExecutable
            ?? URL(fileURLWithPath: "/usr/bin/false")
        var cursor = executable.deletingLastPathComponent()
        for _ in 0..<7 {
            candidates.append(cursor.appendingPathComponent("7zz"))
            candidates.append(cursor.appendingPathComponent("Resources/7zz"))
            candidates.append(cursor.appendingPathComponent("Contents/Resources/7zz"))
            cursor.deleteLastPathComponent()
        }

        if let commandLineExecutable {
            var cliCursor = commandLineExecutable.deletingLastPathComponent()
            for _ in 0..<7 {
                candidates.append(cliCursor.appendingPathComponent("7zz"))
                candidates.append(cliCursor.appendingPathComponent("Resources/7zz"))
                candidates.append(cliCursor.appendingPathComponent("Contents/Resources/7zz"))
                cliCursor.deleteLastPathComponent()
            }
        }

        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        candidates.append(cwd.appendingPathComponent("tools/7zz-arm64"))
        candidates.append(cwd.appendingPathComponent("tools/7zz"))

        for candidate in candidates where fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        return URL(fileURLWithPath: "/usr/bin/false")
    }

    static func run(
        _ arguments: [String],
        workingDirectory: URL? = nil,
        stdin: String? = nil
    ) throws -> ToolRunResult {
        let tool = executableURL
        guard FileManager.default.fileExists(atPath: tool.path),
              tool.lastPathComponent != "false" else {
            throw MacPickError.toolMissing
        }

        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "en_US.UTF-8"
        environment["LANG"] = "en_US.UTF-8"
        process.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let inputPipe: Pipe?
        if let stdin {
            let pipe = Pipe()
            process.standardInput = pipe
            inputPipe = pipe
            pipe.fileHandleForWriting.write(Data(stdin.utf8))
            try? pipe.fileHandleForWriting.close()
        } else {
            process.standardInput = FileHandle.nullDevice
            inputPipe = nil
        }

        try process.run()
        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        _ = inputPipe

        return ToolRunResult(
            status: process.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self)
        )
    }

    public static func version() -> String? {
        guard let result = try? run(["--help"]) else { return nil }
        return result.stdout.split(separator: "\n").first.map(String.init)
    }
}

private final class BundleToken {}

struct SevenZipListingEntry {
    var path: String
    var isDirectory: Bool
    var size: Int64
    var packedSize: Int64
    var modified: Date?
    var crc: String?
    var encrypted: Bool
    var method: String?
}

struct SevenZipListing {
    var typeName: String
    var physicalSize: Int64
    var entries: [SevenZipListingEntry]
}

enum SevenZipLister {
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func list(url: URL, password: String? = nil) throws -> SevenZipListing {
        var args = ["l", "-slt", "-sccUTF-8", "-bd"]
        if let password, !password.isEmpty {
            args.append("-p\(password)")
        }
        args.append(url.path)
        let result = try SevenZipTool.run(args)
        guard result.status == 0 else {
            let message = cleanError(result.combined)
            if isPasswordFailure(result.combined) {
                throw MacPickError.invalidArchive("该压缩包已加密，需要密码。")
            }
            throw MacPickError.invalidArchive(message)
        }

        let parsed = parse(result.stdout)
        guard parsed != nil else {
            throw MacPickError.invalidArchive("无法识别这个文件的内容。")
        }
        return parsed!
    }

    static func parse(_ output: String) -> SevenZipListing? {
        let normalized = output.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var header: [String: String] = [:]
        var entries: [SevenZipListingEntry] = []
        var current: [String: String] = [:]
        var inEntries = false
        var sawSeparator = false

        func finishEntry() {
            guard let path = current["Path"], !path.isEmpty else {
                current.removeAll()
                return
            }
            let folder = current["Folder"] == "+"
            let size = Int64(current["Size"] ?? "") ?? 0
            let packed = Int64(current["Packed Size"] ?? "") ?? 0
            let crc = current["CRC"].flatMap { $0.isEmpty ? nil : $0 }
            let method = current["Method"].flatMap { $0.isEmpty ? nil : $0 }
            let entry = SevenZipListingEntry(
                path: normalizeArchivePath(path),
                isDirectory: folder,
                size: size,
                packedSize: packed,
                modified: dateFormatter.date(from: current["Modified"] ?? ""),
                crc: crc,
                encrypted: current["Encrypted"] == "+",
                method: method
            )
            entries.append(entry)
            current.removeAll()
        }

        for line in lines {
            if !inEntries {
                if line.hasPrefix("----------") {
                    inEntries = true
                    sawSeparator = true
                    continue
                }
                if let range = line.range(of: " = ") {
                    let key = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                    header[key] = value
                }
                continue
            }

            if line.isEmpty {
                finishEntry()
                continue
            }
            if let range = line.range(of: " = ") {
                let key = String(line[..<range.lowerBound])
                let value = String(line[range.upperBound...])
                current[key] = value
            }
        }
        finishEntry()

        guard sawSeparator else { return nil }
        let type = header["Type"] ?? "archive"
        let physical = Int64(header["Physical Size"] ?? "") ?? 0
        return SevenZipListing(typeName: type, physicalSize: physical, entries: entries)
    }

    private static func normalizeArchivePath(_ raw: String) -> String {
        var path = raw.replacingOccurrences(of: "\\", with: "/")
        while path.hasPrefix("./") {
            path.removeFirst(2)
        }
        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path
    }

    private static func isPasswordFailure(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("wrong password")
            || lower.contains("password is incorrect")
            || lower.contains("cannot open encrypted archive")
            || lower.contains("encrypted archive")
    }

    private static func cleanError(_ text: String) -> String {
        let lines = text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("7-Zip ") && !$0.hasPrefix("Scanning the drive") }
        let useful = lines.filter {
            $0.localizedCaseInsensitiveContains("error")
                || $0.localizedCaseInsensitiveContains("cannot")
                || $0.localizedCaseInsensitiveContains("unsupported")
                || $0.localizedCaseInsensitiveContains("data error")
        }
        let selected = useful.isEmpty ? lines.suffix(3) : useful.suffix(3)
        return selected.joined(separator: " ")
    }
}
