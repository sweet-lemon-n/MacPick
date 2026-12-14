import AppKit
import Foundation

/// Repairs the common "找不到此内容的有效扩展" state.
///
/// Quick Look keeps its own cache of app extensions. After MacPick is rebuilt,
/// moved out of `/Applications`, or re-signed, that cache can still point at the
/// old `.appex`; Finder then refuses to preview archives until the extension is
/// re-registered and the Quick Look host is restarted.
enum QuickLookRepair {
    static let extensionIdentifier = "app.macpick.local.preview"

    struct Outcome {
        var succeeded: Bool
        var message: String
    }

    @discardableResult
    static func run(restartFinder: Bool = true) -> Outcome {
        let fm = FileManager.default
        let bundle = Bundle.main.bundleURL
        let appex = bundle
            .appendingPathComponent("Contents/PlugIns/MacPickPreview.appex", isDirectory: true)

        guard fm.fileExists(atPath: appex.path) else {
            return Outcome(
                succeeded: false,
                message: "找不到预览扩展。请把 MacPick 放进“应用程序”文件夹后再试。"
            )
        }

        var failures: [String] = []

        let register = run(
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
            ["-f", bundle.path]
        )
        if register != 0 { failures.append("注册应用 (lsregister)") }

        if run("/usr/bin/pluginkit", ["-a", appex.path]) != 0 {
            failures.append("添加预览扩展 (pluginkit -a)")
        }
        if run("/usr/bin/pluginkit", ["-e", "use", "-i", extensionIdentifier]) != 0 {
            failures.append("启用预览扩展 (pluginkit -e use)")
        }
        if run("/usr/bin/qlmanage", ["-r"]) != 0 {
            failures.append("刷新快速查看 (qlmanage -r)")
        }

        if restartFinder {
            _ = run("/usr/bin/killall", ["Finder"])
        }

        if failures.isEmpty {
            return Outcome(
                succeeded: true,
                message: restartFinder
                    ? "已重新注册预览扩展并重启访达。回到访达再按一次空格试试。"
                    : "已重新注册预览扩展。若仍无法预览，请重启访达或注销后重试。"
            )
        }
        return Outcome(
            succeeded: false,
            message: "部分步骤失败：" + failures.joined(separator: "、")
        )
    }

    @discardableResult
    private static func run(_ executable: String, _ arguments: [String]) -> Int32 {
        guard FileManager.default.isExecutableFile(atPath: executable) else { return -1 }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
