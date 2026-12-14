import SwiftUI
import MacPickCore
import AppKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Palette.page.ignoresSafeArea()
            HStack(spacing: 0) {
                SidebarView()
                Divider()
                    .overlay(Palette.hairline)
                Group {
                    if let session = model.session {
                        ArchiveBrowserView(session: session)
                    } else {
                        HomeView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if model.isLoading {
                LoadingVeil(message: model.busyMessage)
            }
        }
        .tint(Palette.ink)
        .alert(item: $model.alert) { alert in
            if let reveal = alert.revealURL {
                return Alert(
                    title: Text(alert.title),
                    message: Text(alert.message),
                    primaryButton: .default(Text("在访达中显示")) {
                        NSWorkspace.shared.activateFileViewerSelecting([reveal])
                    },
                    secondaryButton: .cancel(Text("好"))
                )
            }
            return Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("好"))
            )
        }
        .sheet(item: $model.passwordPrompt) { prompt in
            PasswordSheet(prompt: prompt)
                .environmentObject(model)
        }
        .sheet(item: $model.compressionDraft) { draft in
            CompressSheet(draft: draft)
                .environmentObject(model)
        }
        .sheet(item: $model.updateManifest) { manifest in
            UpdateSheet(manifest: manifest)
                .environmentObject(model)
        }
        .onChange(of: model.session?.url.path) { _, _ in
            model.updateWindowTitle()
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel
    @State private var hoveredRecent: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("MacPick")
                .font(.system(size: 18, weight: .semibold))
                .tracking(-0.3)
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 18)

            VStack(spacing: 2) {
                SidebarActionRow(
                    title: "打开压缩包",
                    systemImage: "folder",
                    shortcut: "⌘O"
                ) {
                    model.chooseArchive()
                }
                SidebarActionRow(
                    title: "压缩文件",
                    systemImage: "archivebox",
                    shortcut: "⇧⌘N"
                ) {
                    model.chooseFilesToCompress()
                }
            }
            .padding(.horizontal, 10)

            Divider()
                .padding(.horizontal, 18)
                .padding(.vertical, 16)

            if !model.recents.isEmpty {
                Text("最近")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)

                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.recents) { item in
                            RecentRow(item: item, hovered: hoveredRecent == item.path)
                                .onHover { hoveredRecent = $0 ? item.path : nil }
                                .onTapGesture { model.open(item.url) }
                                .contextMenu {
                                    Button("打开") { model.open(item.url) }
                                    Button("在访达中显示") {
                                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                    }
                                    Divider()
                                    Button("从列表移除") { model.removeRecent(item) }
                                }
                        }
                    }
                    .padding(.horizontal, 10)
                }
                .frame(maxHeight: 260)
            }

            Spacer(minLength: 12)

            SettingsLink {
                Label("设置", systemImage: "gearshape")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
        .frame(width: 216)
        .background(Palette.sidebar)
    }
}

struct SidebarActionRow: View {
    let title: String
    let systemImage: String
    let shortcut: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Spacer(minLength: 6)
                Text(shortcut)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                hovering ? Color.primary.opacity(0.045) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct RecentRow: View {
    let item: RecentArchive
    let hovered: Bool

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "archivebox")
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.format + " · " + item.openedAt.relativeString)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 2)
        }
        .padding(.horizontal, 8)
        .frame(height: 38)
        .background(
            hovered ? Color.primary.opacity(0.045) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
        .contentShape(Rectangle())
    }
}

struct LoadingVeil: View {
    var message: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.08).ignoresSafeArea()
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text(message.isEmpty ? "正在处理…" : message)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Palette.hairline.opacity(0.5), lineWidth: 1)
            )
        }
    }
}

struct PasswordSheet: View {
    @EnvironmentObject private var model: AppModel
    let prompt: PasswordPrompt
    @State private var password = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("需要密码")
                    .font(.system(size: 17, weight: .semibold))
                Text(prompt.url.lastPathComponent)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            SecureField("密码", text: $password)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { submit() }

            HStack(spacing: 8) {
                Spacer()
                Button("取消") { model.passwordPrompt = nil }
                    .keyboardShortcut(.cancelAction)
                Button("打开") { submit() }
                    .buttonStyle(SoftButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 360)
        .onAppear { focused = true }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        model.openWithPassword(password)
    }
}
