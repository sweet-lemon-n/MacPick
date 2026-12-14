import SwiftUI
import AppKit

struct UpdateSheet: View {
    @EnvironmentObject private var model: AppModel
    let manifest: UpdateManifest

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("发现新版本 \(manifest.version)")
                        .font(.system(size: 17, weight: .semibold))
                    Text("当前版本 \(UpdateChecker.currentVersion)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            if !manifest.notes.isEmpty {
                ScrollView {
                    Text(manifest.notes)
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 220)
                .padding(12)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(spacing: 10) {
                Button("查看发布页") {
                    NSWorkspace.shared.open(manifest.releasePageURL ?? UpdateChecker.releasesPageURL)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Spacer()
                Button("稍后") {
                    model.postponeUpdate(manifest)
                }
                .keyboardShortcut(.cancelAction)
                Button("下载并安装") {
                    model.installUpdate(manifest)
                }
                .buttonStyle(SoftButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 520)
    }
}
