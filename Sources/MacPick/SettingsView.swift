import SwiftUI
import MacPickCore
import AppKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("defaultEncoding") private var defaultEncoding = "gbk"
    @AppStorage("excludeMacData") private var excludeMacData = true
    @AppStorage("autoCheckUpdates") private var autoCheckUpdates = true
    @State private var defaultMessage: String?
    @State private var quickLookMessage: String?

    var body: some View {
        Form {
            Section("压缩") {
                Picker("ZIP 文件名", selection: $defaultEncoding) {
                    Text("Windows (GBK)").tag("gbk")
                    Text("UTF-8").tag("utf8")
                }
                Toggle("排除 Mac 元数据", isOn: $excludeMacData)
                    .tint(Palette.accentDeep)
            }

            Section("快速查看") {
                Text("在访达中选中压缩包，按空格即可预览。微信、企业微信等 App 容器里的文件如果提示“找不到此内容的有效扩展”，点下面的按钮重新注册预览扩展。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("修复快速查看") {
                        let outcome = QuickLookRepair.run()
                        quickLookMessage = outcome.message
                    }
                    Button("打开扩展设置") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Text("修复会重新注册 MacPick 预览扩展并重启访达；已打开的访达窗口会重新出现。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                if let quickLookMessage {
                    Text(quickLookMessage)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }

            Section("默认应用") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ZIP 归档")
                        Text("打开 .zip 压缩包")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("设为默认") {
                        let status = DefaultApps.setZipAsDefault()
                        if status == noErr {
                            defaultMessage = "已请求设为默认；若出现确认框，请选择 MacPick"
                        } else {
                            defaultMessage = "设置失败（\(status)）"
                        }
                    }
                }
                if let defaultMessage {
                    Text(defaultMessage)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }

            Section("关于") {
                HStack {
                    Text("MacPick")
                    Spacer()
                    Text("版本 \(appVersion)")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Button("检查更新") {
                        model.checkForUpdates(manual: true)
                    }
                    .disabled(model.isCheckingForUpdates || model.isInstallingUpdate)
                    if model.isCheckingForUpdates {
                        ProgressView()
                            .controlSize(.small)
                    }
                    if let message = model.updateStatusMessage {
                        Text(message)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Toggle("启动后自动检查更新", isOn: $autoCheckUpdates)
                    .tint(Palette.accentDeep)
            }
        }
        .formStyle(.grouped)
    }

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }
}
