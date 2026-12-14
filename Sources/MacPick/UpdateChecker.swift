import Foundation
import CryptoKit

struct UpdateManifest: Decodable, Identifiable, Equatable {
    let version: String
    let notes: String
    let downloadURL: String
    let sha256: String
    let signature: String

    var id: String { version }
    var releasePageURL: URL? {
        URL(string: "https://github.com/sweet-lemon-n/MacPick/releases/tag/v\(version)")
    }
}

enum UpdateCheckError: LocalizedError {
    case httpStatus(Int)
    case badManifest
    case badDownloadURL
    case digestMismatch
    case badSignature
    case unzipFailed(String)
    case invalidBundle
    case translocated
    case readOnlyLocation(String)

    var errorDescription: String? {
        switch self {
        case .httpStatus(let status):
            return "更新服务器返回 HTTP \(status)。"
        case .badManifest:
            return "更新信息格式不正确。"
        case .badDownloadURL:
            return "更新下载地址无效。"
        case .digestMismatch:
            return "下载的更新包校验值不一致，已停止安装。"
        case .badSignature:
            return "更新包签名无效，已停止安装。"
        case .unzipFailed(let detail):
            return "解压更新包失败：\(detail)"
        case .invalidBundle:
            return "更新包里的 MacPick 版本不正确。"
        case .translocated:
            return "MacPick 正从临时位置运行。请先把 MacPick 拖到“应用程序”文件夹再更新。"
        case .readOnlyLocation(let path):
            return "没有权限写入 \(path)。"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .digestMismatch, .badSignature, .badManifest, .invalidBundle, .unzipFailed:
            return "请到发布页手动下载：https://github.com/sweet-lemon-n/MacPick/releases/latest"
        case .translocated, .readOnlyLocation:
            return "请到发布页手动下载并重新安装：https://github.com/sweet-lemon-n/MacPick/releases/latest"
        default:
            return nil
        }
    }
}

enum UpdateChecker {
    static let feedURL = URL(string: "https://github.com/sweet-lemon-n/MacPick/releases/latest/download/latest.json")!
    static let releasesPageURL = URL(string: "https://github.com/sweet-lemon-n/MacPick/releases/latest")!
    /// Ed25519 public key. The private key stays in `~/.config/macpick/update-ed25519.key`
    /// on the release machine and is never committed.
    static let publicKeyBase64 = "5gMV97XbZ77I9RJz1OjX7LulcscB4m3RVQtV7umAzOg="

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ value: String) -> [Int] {
            value.split(separator: ".").map { Int($0) ?? 0 }
        }
        let lhs = parts(candidate)
        let rhs = parts(current)
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    static func fetchLatest() async throws -> UpdateManifest {
        // GitHub caches the "latest" redirect for a few minutes after a release.
        // A changing query string keeps the redirect fresh.
        let stamp = Int(Date().timeIntervalSince1970)
        guard let freshURL = URL(string: feedURL.absoluteString + "?t=\(stamp)") else {
            throw UpdateCheckError.badManifest
        }
        var request = URLRequest(url: freshURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
        request.setValue("MacPick/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw UpdateCheckError.httpStatus(http.statusCode)
        }
        do {
            return try JSONDecoder().decode(UpdateManifest.self, from: data)
        } catch {
            throw UpdateCheckError.badManifest
        }
    }

    struct PreparedUpdate {
        let appURL: URL
        let stagingDirectory: URL
        let version: String
    }

    static func downloadAndPrepare(_ manifest: UpdateManifest) async throws -> PreparedUpdate {
        guard let url = URL(string: manifest.downloadURL) else {
            throw UpdateCheckError.badDownloadURL
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 180)
        request.setValue("MacPick/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (downloadedURL, response) = try await URLSession.shared.download(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw UpdateCheckError.httpStatus(http.statusCode)
        }

        let fm = FileManager.default
        let staging = fm.temporaryDirectory
            .appendingPathComponent("MacPickUpdate-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            let zipURL = staging.appendingPathComponent("MacPick-\(manifest.version).zip")
            try fm.moveItem(at: downloadedURL, to: zipURL)

            let data = try Data(contentsOf: zipURL)
            let digest = SHA256.hash(data: data)
            let hex = digest.map { String(format: "%02x", $0) }.joined()
            guard hex == manifest.sha256.lowercased() else {
                throw UpdateCheckError.digestMismatch
            }
            guard let publicKeyData = Data(base64Encoded: publicKeyBase64),
                  let signature = Data(base64Encoded: manifest.signature) else {
                throw UpdateCheckError.badSignature
            }
            let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData)
            guard publicKey.isValidSignature(signature, for: Data(digest)) else {
                throw UpdateCheckError.badSignature
            }

            let unzipped = staging.appendingPathComponent("unzipped", isDirectory: true)
            try fm.createDirectory(at: unzipped, withIntermediateDirectories: true)
            let (status, output) = try runCommand("/usr/bin/ditto", ["-x", "-k", zipURL.path, unzipped.path])
            guard status == 0 else {
                throw UpdateCheckError.unzipFailed(output)
            }
            let items = try fm.contentsOfDirectory(at: unzipped, includingPropertiesForKeys: nil)
            guard let appURL = items.first(where: { $0.pathExtension == "app" }),
                  let bundle = Bundle(url: appURL),
                  bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
                  (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) == manifest.version
            else {
                throw UpdateCheckError.invalidBundle
            }
            return PreparedUpdate(appURL: appURL, stagingDirectory: staging, version: manifest.version)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    /// Starts a detached shell script. It waits for this process to exit, swaps in
    /// the new app, re-registers the Quick Look extension, restarts Finder and
    /// reopens MacPick.
    static func install(_ prepared: PreparedUpdate) throws {
        let fm = FileManager.default
        let installedApp = Bundle.main.bundleURL
        guard !installedApp.path.contains("/AppTranslocation/") else {
            throw UpdateCheckError.translocated
        }
        let parent = installedApp.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path) else {
            throw UpdateCheckError.readOnlyLocation(parent.path)
        }

        let scriptURL = fm.temporaryDirectory
            .appendingPathComponent("macpick-update-\(UUID().uuidString).sh")
        let script = """
        #!/bin/sh
        APP="$1"
        NEW="$2"
        PID="$3"
        STAGE="$4"
        while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
        sleep 0.4
        OLD="${APP}.previous"
        rm -rf "$OLD"
        if ! mv "$APP" "$OLD" 2>/dev/null; then
          /usr/bin/open "$APP" >/dev/null 2>&1
          exit 1
        fi
        if ! mv "$NEW" "$APP" 2>/dev/null; then
          mv "$OLD" "$APP" 2>/dev/null
          /usr/bin/open "$APP" >/dev/null 2>&1
          exit 1
        fi
        /usr/bin/xattr -dr com.apple.quarantine "$APP" >/dev/null 2>&1
        LSR="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        "$LSR" -f "$APP" >/dev/null 2>&1
        /usr/bin/pluginkit -a "$APP/Contents/PlugIns/MacPickPreview.appex" >/dev/null 2>&1
        /usr/bin/pluginkit -e use -i app.macpick.local.preview >/dev/null 2>&1
        /usr/bin/qlmanage -r >/dev/null 2>&1
        /usr/bin/killall Finder >/dev/null 2>&1
        rm -rf "$OLD" "$STAGE"
        /usr/bin/open "$APP" >/dev/null 2>&1
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            scriptURL.path,
            installedApp.path,
            prepared.appURL.path,
            String(ProcessInfo.processInfo.processIdentifier),
            prepared.stagingDirectory.path,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    @discardableResult
    private static func runCommand(_ executable: String, _ arguments: [String]) throws -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        return (process.terminationStatus, output.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
