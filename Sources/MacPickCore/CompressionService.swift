import Foundation

public enum CompressionService {
    private static let macJunkNames: Set<String> = [
        ".DS_Store",
        "._.DS_Store",
        ".Spotlight-V100",
        ".Trashes",
        ".fseventsd",
        ".TemporaryItems",
        ".DocumentRevisions-V100",
        ".vol",
        ".apdisk",
        "__MACOSX",
        ".AppleDouble",
        ".LSOverride",
        "Icon\r",
    ]

    public static func compress(
        _ request: CompressionRequest,
        progress: ((String) -> Void)? = nil
    ) throws -> CompressionResult {
        guard !request.sources.isEmpty else {
            throw MacPickError.noFilesToCompress
        }
        let fm = FileManager.default
        let staging = fm.temporaryDirectory
            .appendingPathComponent("MacPick-compress-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        progress?("正在整理文件…")
        let staged = try stage(
            sources: request.sources,
            in: staging,
            excludeMacMetadata: request.excludeMacMetadata,
            normalizeUnicode: true
        )
        guard staged.fileCount > 0 else {
            throw MacPickError.noFilesToCompress
        }

        var effectiveEncoding = request.nameEncoding
        var fallbackNote: String?
        if request.format == .zip, request.nameEncoding == .gbk {
            let cp936 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.dosChineseSimplif.rawValue)
            ))
            let badNames = staged.relativePaths.filter {
                !isRepresentable($0, in: cp936)
            }
            if !badNames.isEmpty {
                effectiveEncoding = .utf8
                fallbackNote = "文件名中含 GBK 不支持的字符（如 emoji 或日文假名），已自动改用 UTF-8 以完整保留名称。"
            }
        }

        let parent = request.destination.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        if fm.fileExists(atPath: request.destination.path) {
            try fm.removeItem(at: request.destination)
        }

        progress?("正在压缩…")

        if request.format == .zip,
           request.password?.isEmpty != false,
           let customResult = try customZip(
               request: request,
               staging: staging,
               excludedCount: staged.excludedCount,
               effectiveEncoding: &effectiveEncoding,
               fallbackNote: &fallbackNote
           ) {
            return customResult
        }

        if request.format == .zip, effectiveEncoding == .gbk {
            effectiveEncoding = .utf8
            let note = "ZIP 加密或超大压缩包使用 UTF-8 文件名（带标准 UTF-8 标记），现代 Windows 可正常显示中文。"
            fallbackNote = [fallbackNote, note].compactMap { $0 }.joined(separator: "\n")
        }

        var args: [String] = ["a", "-y", "-bd", "-bso0", "-bsp0", "-sccUTF-8"]
        switch request.format {
        case .zip:
            args += ["-tzip", "-mm=Deflate"]
            if request.level == .store {
                args.append("-mx=0")
            } else {
                args.append("-mx=\(request.level.rawValue)")
            }
            args += ["-mcu=on"]
            if let password = request.password, !password.isEmpty {
                args += ["-p\(password)", "-mem=ZipCrypto"]
            }
        case .sevenZ:
            args += ["-t7z", "-m0=LZMA2", "-mx=\(request.level.rawValue)"]
            if let password = request.password, !password.isEmpty {
                args.append("-p\(password)")
            }
        }
        args.append(request.destination.path)
        args.append(contentsOf: staged.topLevelNames)

        let result = try SevenZipTool.run(args, workingDirectory: staging)
        guard result.status == 0, fm.fileExists(atPath: request.destination.path) else {
            throw MacPickError.compressionFailed(
                ArchiveSession.clean(result.combined)
            )
        }

        let attributes = try? fm.attributesOfItem(atPath: request.destination.path)
        let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        return CompressionResult(
            destination: request.destination,
            byteCount: bytes,
            usedEncoding: effectiveEncoding,
            encodingFallbackNote: fallbackNote,
            excludedItemCount: staged.excludedCount
        )
    }

    public static func canEncodeGBK(_ names: [String]) -> Bool {
        let cp936 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.dosChineseSimplif.rawValue)
        ))
        return names.allSatisfy { isRepresentable($0, in: cp936) }
    }

    private static func customZip(
        request: CompressionRequest,
        staging: URL,
        excludedCount: Int,
        effectiveEncoding: inout WindowsNameEncoding,
        fallbackNote: inout String?
    ) throws -> CompressionResult? {
        guard request.format == .zip, request.password?.isEmpty != false else { return nil }
        do {
            try ZipWriter.write(
                staging: staging,
                destination: request.destination,
                level: request.level,
                encoding: effectiveEncoding
            )
            let attributes = try? FileManager.default.attributesOfItem(atPath: request.destination.path)
            let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
            return CompressionResult(
                destination: request.destination,
                byteCount: bytes,
                usedEncoding: effectiveEncoding,
                encodingFallbackNote: fallbackNote,
                excludedItemCount: excludedCount
            )
        } catch ZipWriterError.tooLarge {
            try? FileManager.default.removeItem(at: request.destination)
            if effectiveEncoding == .gbk {
                effectiveEncoding = .utf8
                let note = "压缩包超过 4 GB，已切换到 UTF-8 文件名压缩。"
                fallbackNote = [fallbackNote, note].compactMap { $0 }.joined(separator: "\n")
            }
            return nil
        } catch let error as ZipWriterError {
            throw MacPickError.compressionFailed(error.localizedDescription)
        }
    }

    private struct Staged {
        var fileCount: Int
        var excludedCount: Int
        var relativePaths: [String]
        var topLevelNames: [String]
    }

    private static func stage(
        sources: [URL],
        in staging: URL,
        excludeMacMetadata: Bool,
        normalizeUnicode: Bool
    ) throws -> Staged {
        let fm = FileManager.default
        var usedNames = Set<String>()
        var excluded = 0
        var fileCount = 0
        var relativePaths: [String] = []
        var topLevelNames: [String] = []

        func normalized(_ name: String) -> String {
            normalizeUnicode ? name.precomposedStringWithCanonicalMapping : name
        }

        func uniqueTopName(_ name: String) -> String {
            let clean = normalized(name)
            if usedNames.insert(clean).inserted { return clean }
            let ext = (clean as NSString).pathExtension
            let base = (clean as NSString).deletingPathExtension
            var index = 2
            while true {
                let candidate = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
                if usedNames.insert(candidate).inserted { return candidate }
                index += 1
            }
        }

        func isJunk(_ name: String) -> Bool {
            guard excludeMacMetadata else { return false }
            if macJunkNames.contains(name) { return true }
            if name.hasPrefix("._") { return true }
            return false
        }

        func copyItem(from source: URL, to destination: URL, topLevel: Bool) throws {
            let values = try source.resourceValues(forKeys: [
                .isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey,
            ])
            let name = normalized(source.lastPathComponent)
            if isJunk(name) {
                excluded += 1
                return
            }
            let relative = destination.path.replacingOccurrences(of: staging.path + "/", with: "")
            if values.isSymbolicLink == true {
                let linkTarget = try fm.destinationOfSymbolicLink(atPath: source.path)
                try fm.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try fm.createSymbolicLink(atPath: destination.path, withDestinationPath: linkTarget)
                relativePaths.append(relative)
                return
            }
            if values.isDirectory == true {
                try fm.createDirectory(at: destination, withIntermediateDirectories: true)
                relativePaths.append(relative)
                let children = try fm.contentsOfDirectory(
                    at: source,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey],
                    options: []
                )
                for child in children {
                    let childName = normalized(child.lastPathComponent)
                    let childDestination = destination.appendingPathComponent(childName)
                    try copyItem(from: child, to: childDestination, topLevel: false)
                }
            } else {
                try fm.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if fm.fileExists(atPath: destination.path) {
                    try fm.removeItem(at: destination)
                }
                do {
                    try fm.linkItem(at: source, to: destination)
                } catch {
                    try fm.copyItem(at: source, to: destination)
                }
                fileCount += 1
                relativePaths.append(relative)
            }
        }

        for source in sources {
            let topName = uniqueTopName(source.lastPathComponent)
            let destination = staging.appendingPathComponent(topName)
            let before = fileCount
            try copyItem(from: source, to: destination, topLevel: true)
            if fileCount > before || FileManager.default.fileExists(atPath: destination.path) {
                topLevelNames.append(topName)
            }
        }

        return Staged(
            fileCount: fileCount,
            excludedCount: excluded,
            relativePaths: relativePaths,
            topLevelNames: topLevelNames
        )
    }

    private static func isRepresentable(_ text: String, in encoding: String.Encoding) -> Bool {
        guard let data = text.data(using: encoding, allowLossyConversion: false) else {
            return false
        }
        return String(data: data, encoding: encoding) == text
    }
}
