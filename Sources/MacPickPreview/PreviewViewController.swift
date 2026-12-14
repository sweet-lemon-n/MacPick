import Cocoa
import Quartz
import MacPickCore
import UniformTypeIdentifiers

final class PreviewViewController: NSViewController, QLPreviewingController {
    private var session: PreviewArchive?
    private var folder = ""
    private var entries: [ArchiveEntry] = []
    private var selectedIDs = Set<ArchiveEntry.ID>()
    private var scopedURL: URL?
    private var previewCopyDirectory: URL?
    private var dragTempDirectories: [URL] = []

    private let titleLabel = NSTextField(labelWithString: "正在读取…")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let contentContainer = NSView()

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 880, height: 600))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        view = root
        preferredContentSize = NSSize(width: 880, height: 600)
        buildLayout(in: root)
    }

    private func buildLayout(in root: NSView) {
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(header)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.maximumNumberOfLines = 1
        header.addSubview(titleLabel)

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = .systemFont(ofSize: 11)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.lineBreakMode = .byTruncatingMiddle
        subtitleLabel.maximumNumberOfLines = 1
        header.addSubview(subtitleLabel)

        let toolbar = NSView()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(toolbar)

        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        pathLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.maximumNumberOfLines = 1
        toolbar.addSubview(pathLabel)

        let dragHint = NSTextField(labelWithString: "拖拽即可导出")
        dragHint.translatesAutoresizingMaskIntoConstraints = false
        dragHint.font = .systemFont(ofSize: 10)
        dragHint.textColor = .secondaryLabelColor
        dragHint.alignment = .right
        toolbar.addSubview(dragHint)

        setupTable()
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])
        root.addSubview(contentContainer)

        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.alignment = .center
        messageLabel.font = .systemFont(ofSize: 12)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.isHidden = true
        contentContainer.addSubview(messageLabel)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        contentContainer.addSubview(spinner)

        let footer = NSView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(footer)

        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = .systemFont(ofSize: 10)
        countLabel.textColor = .secondaryLabelColor
        footer.addSubview(countLabel)

        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.heightAnchor.constraint(equalToConstant: 68),

            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            titleLabel.topAnchor.constraint(equalTo: header.topAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            subtitleLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),

            toolbar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: header.bottomAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 34),

            pathLabel.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 20),
            pathLabel.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            pathLabel.trailingAnchor.constraint(lessThanOrEqualTo: dragHint.leadingAnchor, constant: -12),

            dragHint.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -20),
            dragHint.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            contentContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            contentContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            contentContainer.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 0),
            contentContainer.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -6),

            messageLabel.centerXAnchor.constraint(equalTo: contentContainer.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: contentContainer.centerYAnchor),
            messageLabel.widthAnchor.constraint(lessThanOrEqualTo: contentContainer.widthAnchor, constant: -40),

            spinner.centerXAnchor.constraint(equalTo: contentContainer.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: contentContainer.centerYAnchor),

            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 28),

            countLabel.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            countLabel.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
        ])
    }

    private func setupTable() {
        tableView.dataSource = self
        tableView.delegate = self
        tableView.headerView = PreviewHeaderView()
        tableView.rowHeight = 32
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.backgroundColor = .clear
        tableView.gridStyleMask = []
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.style = .fullWidth
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.setDraggingSourceOperationMask(.copy, forLocal: false)

        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = "名称"
        nameColumn.width = 500
        nameColumn.minWidth = 260
        nameColumn.resizingMask = .autoresizingMask
        tableView.addTableColumn(nameColumn)

        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "大小"
        sizeColumn.width = 100
        sizeColumn.minWidth = 80
        sizeColumn.resizingMask = .userResizingMask
        tableView.addTableColumn(sizeColumn)

        let dateColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("date"))
        dateColumn.title = "修改时间"
        dateColumn.width = 155
        dateColumn.minWidth = 125
        dateColumn.resizingMask = .userResizingMask
        tableView.addTableColumn(dateColumn)

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = 0
        scrollView.layer?.masksToBounds = false
        scrollView.layer?.borderWidth = 0
        scrollView.layer?.backgroundColor = NSColor.clear.cgColor
    }

    func preparePreviewOfFile(at url: URL) async throws {
        scopedURL = url
        _ = url.startAccessingSecurityScopedResource()
        titleLabel.stringValue = url.lastPathComponent
        subtitleLabel.stringValue = "正在读取…"
        messageLabel.stringValue = "正在读取压缩包…"
        messageLabel.isHidden = false
        spinner.startAnimation(nil)
        spinner.isHidden = false
        scrollView.isHidden = true

        do {
            let (loaded, copyDirectory) = try await Self.openPreview(url: url)
            await MainActor.run {
                self.session = loaded
                self.previewCopyDirectory = copyDirectory
                let roots = loaded.items(in: "")
                self.folder = (roots.count == 1 && roots[0].isDirectory) ? roots[0].path : ""
                self.titleLabel.stringValue = url.lastPathComponent
                self.subtitleLabel.stringValue = "\(loaded.formatName) · \(loaded.physicalSize.previewByteString) · \(loaded.fileCount) 个文件"
                self.spinner.stopAnimation(nil)
                self.spinner.isHidden = true
                self.scrollView.isHidden = false
                self.messageLabel.isHidden = true
                self.reloadEntries()
            }
        } catch {
            await MainActor.run {
                self.spinner.stopAnimation(nil)
                self.spinner.isHidden = true
                self.scrollView.isHidden = true
                self.messageLabel.isHidden = false
                self.messageLabel.stringValue = Self.failureMessage(for: error)
                self.subtitleLabel.stringValue = "读取失败"
            }
        }
    }

    private static func failureMessage(for error: Error) -> String {
        let detail = error.localizedDescription
        let hint: String
        if detail.contains("Operation not permitted")
            || detail.contains("权限")
            || detail.contains("拒") {
            hint = "这个文件位于其他 App 的沙盒容器里，快速查看拿不到读取权限。可以把压缩包拖到桌面，或直接用 MacPick 打开。"
        } else {
            hint = "可以先把压缩包拖到桌面，或用 MacPick 打开。"
        }
        return "无法预览这个压缩包\n\(detail)\n\n\(hint)"
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        if let scopedURL {
            scopedURL.stopAccessingSecurityScopedResource()
        }
        scopedURL = nil
        session = nil
        if let previewCopyDirectory {
            try? FileManager.default.removeItem(at: previewCopyDirectory)
        }
        previewCopyDirectory = nil
        for directory in dragTempDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        dragTempDirectories.removeAll()
    }

    private static func openPreview(url: URL) async throws -> (PreviewArchive, URL?) {
        do {
            let archive = try await Task.detached(priority: .userInitiated) {
                try PreviewArchive(url: url)
            }.value
            return (archive, nil)
        } catch let directError {
            let fm = FileManager.default
            let cacheRoot = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            let copyRoot = cacheRoot
                .appendingPathComponent("MacPickPreview", isDirectory: true)
                .appendingPathComponent("copy-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: copyRoot, withIntermediateDirectories: true)
            let copy = copyRoot.appendingPathComponent(url.lastPathComponent)
            do {
                try fm.copyItem(at: url, to: copy)
            } catch let copyError {
                try? fm.removeItem(at: copyRoot)
                throw PreviewReadFailure(direct: directError, copyError: copyError)
            }
            do {
                let archive = try await Task.detached(priority: .userInitiated) {
                    try PreviewArchive(url: copy)
                }.value
                return (archive, copyRoot)
            } catch {
                try? fm.removeItem(at: copyRoot)
                throw error
            }
        }
    }

    private func reloadEntries() {
        guard let session else { return }
        let prefix = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var files: [ArchiveEntry] = []
        for entry in session.entries where !entry.isDirectory {
            if prefix.isEmpty {
                files.append(entry)
            } else if entry.path.hasPrefix(prefix + "/") {
                files.append(entry)
            }
        }
        if files.isEmpty {
            files = session.entries.filter { entry in
                guard entry.isDirectory else { return false }
                return prefix.isEmpty || entry.path == prefix || entry.path.hasPrefix(prefix + "/")
            }
        }
        entries = files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        tableView.reloadData()
        pathLabel.stringValue = "全部文件"
        countLabel.stringValue = "\(entries.count) 个项目 · \(session.encoding.badgeName)"
        messageLabel.isHidden = !entries.isEmpty
        if entries.isEmpty {
            messageLabel.stringValue = "这个压缩包里没有可显示的项目"
        }
    }

    private func displayPath(for entry: ArchiveEntry) -> String {
        let prefix = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !prefix.isEmpty, entry.path.hasPrefix(prefix + "/") else { return entry.path }
        return String(entry.path.dropFirst(prefix.count + 1))
    }

    private func cell(
        identifier: String,
        text: String,
        alignment: NSTextAlignment,
        color: NSColor,
        monospaced: Bool
    ) -> NSTableCellView {
        let id = NSUserInterfaceItemIdentifier(identifier)
        if let reused = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView {
            reused.textField?.stringValue = text
            return reused
        }
        let cell = NSTableCellView()
        cell.identifier = id
        let field = NSTextField(labelWithString: text)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.font = monospaced
            ? .monospacedDigitSystemFont(ofSize: 10.7, weight: .regular)
            : .systemFont(ofSize: 10.7)
        field.textColor = color
        field.alignment = alignment
        field.lineBreakMode = .byTruncatingTail
        cell.addSubview(field)
        cell.textField = field
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 9),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}

extension PreviewViewController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        entries.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < entries.count, let tableColumn else { return nil }
        let entry = entries[row]
        switch tableColumn.identifier.rawValue {
        case "name":
            let id = NSUserInterfaceItemIdentifier("nameCell")
            let cell: NSTableCellView
            if let reused = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView {
                cell = reused
            } else {
                cell = NSTableCellView()
                cell.identifier = id
                let imageView = NSImageView()
                imageView.translatesAutoresizingMaskIntoConstraints = false
                imageView.symbolConfiguration = .init(pointSize: 12.5, weight: .medium)
                imageView.imageScaling = .scaleProportionallyDown
                cell.addSubview(imageView)
                cell.imageView = imageView

                let field = NSTextField(labelWithString: "")
                field.translatesAutoresizingMaskIntoConstraints = false
                field.font = .systemFont(ofSize: 12.2)
                field.lineBreakMode = .byTruncatingMiddle
                cell.addSubview(field)
                cell.textField = field

                NSLayoutConstraint.activate([
                    imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 9),
                    imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    imageView.widthAnchor.constraint(equalToConstant: 18),
                    imageView.heightAnchor.constraint(equalToConstant: 16),
                    field.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 8),
                    field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
                    field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                ])
            }
            cell.textField?.stringValue = displayPath(for: entry)
            cell.textField?.font = .systemFont(ofSize: 12.2, weight: entry.isDirectory ? .medium : .regular)
            cell.imageView?.image = NSImage(systemSymbolName: previewSymbol(for: entry), accessibilityDescription: nil)
            cell.imageView?.contentTintColor = .secondaryLabelColor
            return cell
        case "size":
            let value = entry.isDirectory ? "—" : ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file)
            return cell(identifier: "sizeCell", text: value, alignment: .right, color: .secondaryLabelColor, monospaced: true)
        case "date":
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_Hans_CN")
            formatter.dateFormat = "yyyy/M/d HH:mm"
            let value = entry.modified.map { formatter.string(from: $0) } ?? "—"
            return cell(identifier: "dateCell", text: value, alignment: .left, color: .secondaryLabelColor, monospaced: false)
        default:
            return nil
        }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard row < entries.count, let session else { return nil }
        let entry = entries[row]
        let cacheRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dragRoot = cacheRoot
            .appendingPathComponent("MacPickPreview", isDirectory: true)
            .appendingPathComponent("drag-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dragRoot, withIntermediateDirectories: true)
            let url = try session.extract(entry: entry, to: dragRoot)
            dragTempDirectories.append(dragRoot)
            return url as NSURL
        } catch {
            try? FileManager.default.removeItem(at: dragRoot)
            messageLabel.isHidden = false
            messageLabel.stringValue = "无法准备拖出的文件\n\(error.localizedDescription)"
            return nil
        }
    }

    private func previewSymbol(for entry: ArchiveEntry) -> String {
        if entry.isDirectory { return "folder.fill" }
        switch entry.fileExtension {
        case "png", "jpg", "jpeg", "gif", "heic", "webp": return "photo.fill"
        case "mov", "mp4", "m4v": return "play.rectangle.fill"
        case "mp3", "wav", "m4a": return "waveform"
        case "pdf": return "doc.richtext.fill"
        case "txt", "md", "rtf", "doc", "docx": return "doc.text.fill"
        default: return entry.isArchive ? "archivebox.fill" : "doc.fill"
        }
    }
}


private extension Int64 {
    var previewByteString: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

private final class PreviewHeaderView: NSTableHeaderView {
    override func draw(_ dirtyRect: NSRect) {
        guard let tableView else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        for (index, column) in tableView.tableColumns.enumerated() {
            let rect = headerRect(ofColumn: index)
            let title = column.title as NSString
            let size = title.size(withAttributes: attributes)
            let x: CGFloat
            switch column.identifier.rawValue {
            case "size":
                x = rect.maxX - size.width - 10
            default:
                x = rect.minX + 9
            }
            title.draw(
                at: NSPoint(x: x, y: rect.midY - size.height / 2),
                withAttributes: attributes
            )
        }
        NSColor.separatorColor.withAlphaComponent(0.5).setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }
}

/// Reports both the original read failure and the backup-copy failure, so the
/// panel can explain that the file lives somewhere Quick Look cannot reach.
private struct PreviewReadFailure: LocalizedError {
    let direct: Error
    let copyError: Error

    var errorDescription: String? {
        let detail = direct.localizedDescription
        if detail.isEmpty {
            return copyError.localizedDescription
        }
        return detail
    }
}
