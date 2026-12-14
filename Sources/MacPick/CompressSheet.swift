import SwiftUI
import MacPickCore
import AppKit
import UniformTypeIdentifiers

struct CompressSheet: View {
    @EnvironmentObject private var model: AppModel
    let draft: CompressionDraft

    @State private var sources: [URL]
    @State private var format: ArchiveFormat
    @State private var level: CompressionLevel
    @State private var encoding: WindowsNameEncoding
    @State private var excludeMacMetadata: Bool
    @State private var destination: URL
    @State private var password = ""
    @State private var showPassword = false

    init(draft: CompressionDraft) {
        self.draft = draft
        _sources = State(initialValue: draft.sources)
        _format = State(initialValue: draft.format)
        _level = State(initialValue: draft.level)
        _encoding = State(initialValue: draft.encoding)
        _excludeMacMetadata = State(initialValue: draft.excludeMacMetadata)
        _destination = State(initialValue: draft.destination)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.55)
            ScrollView {
                VStack(spacing: 0) {
                    sourceSection
                    Divider().padding(.vertical, 4)
                    formatSection
                    Divider().padding(.vertical, 4)
                    optionsSection
                    Divider().padding(.vertical, 4)
                    destinationSection
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
            }
            Divider().opacity(0.55)
            footer
        }
        .frame(width: 520, height: 480)
        .background(Palette.page)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("压缩")
                    .font(.system(size: 18, weight: .semibold))
                Text("\(sources.count) 个项目 · \(format.displayName)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                model.compressionDraft = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    private var sourceSection: some View {
        VStack(spacing: 0) {
            HStack {
                Text("内容")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(sources.count)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)

            ForEach(Array(sources.prefix(3).enumerated()), id: \.offset) { index, url in
                HStack(spacing: 8) {
                    Image(systemName: "doc")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.tertiary)
                        .frame(width: 15)
                    Text(url.lastPathComponent)
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .frame(height: 28)
                if index < min(sources.count, 3) - 1 {
                    Divider().padding(.leading, 23)
                }
            }

            if sources.count > 3 {
                Text("另有 \(sources.count - 3) 个项目")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 23)
                    .padding(.top, 5)
            }
        }
    }

    private var formatSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("格式")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Picker("", selection: $format) {
                    ForEach(ArchiveFormat.allCases, id: \.self) { value in
                        Text(value == .zip ? "ZIP" : "7z").tag(value)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 110)
                .onChange(of: format) { _, newValue in
                    if destination.pathExtension.lowercased() != newValue.fileExtension {
                        destination = destination
                            .deletingPathExtension()
                            .appendingPathExtension(newValue.fileExtension)
                    }
                }
            }

            if format == .zip {
                HStack {
                    Text("文件名")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Picker("", selection: $encoding) {
                        ForEach(WindowsNameEncoding.allCases, id: \.self) { value in
                            Text(value == .gbk ? "Windows (GBK)" : "UTF-8").tag(value)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 180)
                }
            }
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("排除 Mac 元数据")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Toggle("", isOn: $excludeMacMetadata)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(Palette.accentDeep)
            }

            HStack {
                Text("压缩级别")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Picker("", selection: $level) {
                    ForEach(CompressionLevel.allCases, id: \.self) { value in
                        Text(value.displayName).tag(value)
                    }
                }
                .labelsHidden()
                .frame(width: 110)
            }

            DisclosureGroup(isExpanded: $showPassword) {
                SecureField("密码", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .padding(.top, 4)
            } label: {
                Text("添加密码")
                    .font(.system(size: 12, weight: .medium))
            }
        }
    }

    private var destinationSection: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder")
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.tertiary)
            Text(destination.path)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer(minLength: 6)
            Button("更改…") { chooseDestination() }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(height: 28)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Spacer()
            Button("取消") {
                model.compressionDraft = nil
            }
            .keyboardShortcut(.cancelAction)

            Button {
                startCompression()
            } label: {
                Text("压缩")
            }
            .buttonStyle(SoftButtonStyle(prominent: true))
            .keyboardShortcut(.defaultAction)
            .disabled(sources.isEmpty || destination.path.isEmpty)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    private func chooseDestination() {
        let panel = NSSavePanel()
        panel.title = "保存压缩包"
        panel.prompt = "保存"
        panel.nameFieldStringValue = destination.lastPathComponent
        panel.directoryURL = destination.deletingLastPathComponent()
        var types: [UTType] = []
        if format == .zip, let zip = UTType(filenameExtension: "zip") { types.append(zip) }
        if format == .sevenZ, let seven = UTType(filenameExtension: "7z") { types.append(seven) }
        panel.allowedContentTypes = types
        if panel.runModal() == .OK, let url = panel.url {
            destination = url
        }
    }

    private func startCompression() {
        let request = CompressionRequest(
            sources: sources,
            destination: destination,
            format: format,
            level: level,
            nameEncoding: encoding,
            excludeMacMetadata: excludeMacMetadata,
            password: password.isEmpty ? nil : password
        )
        model.compressionDraft = nil
        model.compress(request)
    }
}
