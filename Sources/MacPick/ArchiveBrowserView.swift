import SwiftUI
import MacPickCore
import AppKit

struct ArchiveBrowserView: View {
    @EnvironmentObject private var model: AppModel
    let session: ArchiveSession

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.55)
            breadcrumbBar
            content
            statusBar
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(session.displayName)
                    .font(.system(size: 21, weight: .semibold))
                    .tracking(-0.35)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 6) {
                    Text(session.info.formatName)
                    Text("·")
                    Text(session.info.physicalSize.byteString)
                    Text("·")
                    Text("解压后 " + session.info.totalUncompressedSize.byteString)
                    if session.info.hasEncryptedEntries {
                        Text("·")
                        Text("已加密")
                    }
                    if session.info.formatName.contains("ZIP") {
                        Text("·")
                        encodingMenu
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Button {
                    model.extractAll()
                } label: {
                    Label("解压", systemImage: "arrow.down.to.line.compact")
                }
                .buttonStyle(SoftButtonStyle(prominent: true))

                Menu {
                    Button("检查完整性") { model.testCurrentArchive() }
                    Divider()
                    Button("关闭压缩包") { model.closeArchive() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("更多")

                Button {
                    model.closeArchive()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("关闭压缩包")
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 18)
    }

    private var encodingMenu: some View {
        Menu {
            Section("文件名编码") {
                ForEach(ArchiveNameEncoding.allCases.filter(\.canBeChosenForReading), id: \.self) { encoding in
                    Button {
                        model.changeEncoding(encoding)
                    } label: {
                        if encoding == session.info.encoding {
                            Label(encoding.displayName, systemImage: "checkmark")
                        } else {
                            Text(encoding.displayName)
                        }
                    }
                }
            }
            Divider()
            Text("自动识别为 \(session.info.encoding.displayName)")
        } label: {
            HStack(spacing: 3) {
                Text(session.info.encoding.badgeName)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .semibold))
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("文件名编码")
    }

    private var breadcrumbBar: some View {
        HStack(spacing: 10) {
            Button {
                model.navigateUp()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10.5, weight: .medium))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .foregroundStyle(model.folder.isEmpty ? .tertiary : .primary)
            .disabled(model.folder.isEmpty)
            .keyboardShortcut("[", modifiers: .command)

            HStack(spacing: 4) {
                BreadcrumbButton(title: session.displayName, isCurrent: model.folder.isEmpty) {
                    model.navigate(to: "")
                }
                ForEach(session.breadcrumb(for: model.folder), id: \.self) { path in
                    Image(systemName: "chevron.right")
                        .font(.system(size: 7.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                    BreadcrumbButton(
                        title: (path as NSString).lastPathComponent,
                        isCurrent: path == model.folder
                    ) {
                        model.navigate(to: path)
                    }
                }
            }
            .lineLimit(1)

            Spacer()

            if !model.selectedIDs.isEmpty {
                Button {
                    model.extractSelected()
                } label: {
                    Text("解压所选 \(model.selectedIDs.count)")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            searchField
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 9)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(.tertiary)
            TextField("搜索", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .frame(width: 100)
            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var content: some View {
        ZStack {
            if model.visibleItems.isEmpty {
                emptyState
            } else {
                EntryTableView(
                    entries: model.visibleItems,
                    session: session,
                    selectedIDs: $model.selectedIDs,
                    onOpen: { model.openEntry($0) },
                    onReveal: { model.revealInFinder($0) },
                    onCopyName: { model.copyName($0) },
                    onQuickLookError: { model.presentError($0, title: "无法快速查看") }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 20)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: model.searchText.isEmpty ? "folder" : "magnifyingglass")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.tertiary)
            Text(model.searchText.isEmpty ? "空文件夹" : "没有匹配项")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            Text("\(session.info.fileCount) 个文件")
            Text("·")
            Text("\(session.info.folderCount) 个文件夹")
            Spacer()
            if let message = model.statusMessage {
                Text(message)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("拖拽即可导出 · 空格快速查看")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 26)
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.hairline).frame(height: 1)
        }
    }
}

struct BreadcrumbButton: View {
    var title: String
    var isCurrent: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: isCurrent ? .medium : .regular))
                .foregroundStyle(isCurrent ? Color.primary : Color.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 2)
        }
        .buttonStyle(.plain)
    }
}
