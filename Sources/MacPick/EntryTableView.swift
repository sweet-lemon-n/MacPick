import SwiftUI
import MacPickCore
import AppKit
import Quartz
import UniformTypeIdentifiers

struct EntryTableView: NSViewRepresentable {
    let entries: [ArchiveEntry]
    let session: ArchiveSession
    @Binding var selectedIDs: Set<ArchiveEntry.ID>
    var onOpen: (ArchiveEntry) -> Void
    var onReveal: (ArchiveEntry) -> Void
    var onCopyName: (ArchiveEntry) -> Void
    var onQuickLookError: (Error) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let table = EntryNSTableView()
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.headerView = CleanTableHeaderView()
        table.rowHeight = 32
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.usesAlternatingRowBackgroundColors = false
        table.backgroundColor = .clear
        table.gridStyleMask = []
        table.selectionHighlightStyle = .regular
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.style = .fullWidth
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.focusRingType = .none
        table.headerView?.focusRingType = .none
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.verticalMotionCanBeginDrag = true
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.handleDoubleClick)
        table.menu = context.coordinator.makeMenu()
        table.onSpace = { [weak coordinator = context.coordinator] in
            coordinator?.quickLookSelection()
        }

        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = "名称"
        nameColumn.width = 440
        nameColumn.minWidth = 220
        nameColumn.resizingMask = .autoresizingMask
        table.addTableColumn(nameColumn)

        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "大小"
        sizeColumn.width = 100
        sizeColumn.minWidth = 80
        sizeColumn.maxWidth = 150
        sizeColumn.resizingMask = .userResizingMask
        table.addTableColumn(sizeColumn)

        let dateColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("date"))
        dateColumn.title = "修改时间"
        dateColumn.width = 168
        dateColumn.minWidth = 130
        dateColumn.maxWidth = 220
        dateColumn.resizingMask = .userResizingMask
        table.addTableColumn(dateColumn)

        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = 0
        scrollView.layer?.masksToBounds = false
        scrollView.layer?.borderWidth = 0
        scrollView.layer?.backgroundColor = NSColor.clear.cgColor

        context.coordinator.tableView = table
        context.coordinator.reload()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let table = scrollView.documentView as? NSTableView else { return }
        coordinator.tableView = table
        if coordinator.entries != entries {
            coordinator.entries = entries
            coordinator.reload()
        }
        coordinator.restoreSelectionIfNeeded()
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: EntryTableView
        var entries: [ArchiveEntry] = []
        weak var tableView: NSTableView?
        private var suppressSelection = false
        private var writers: [NSFilePromiseProvider: EntryPromiseWriter] = [:]
        private var contextRow = -1
        private var quickLookCache: [String: URL] = [:]
        private var quickLookTask: Task<Void, Never>?
        private static let sizeFormatter: ByteCountFormatter = {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            formatter.allowsNonnumericFormatting = true
            return formatter
        }()
        private static let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_Hans_CN")
            formatter.dateFormat = "yyyy/M/d HH:mm"
            return formatter
        }()

        init(parent: EntryTableView) {
            self.parent = parent
            self.entries = parent.entries
        }

        func reload() {
            guard let tableView else { return }
            suppressSelection = true
            tableView.reloadData()
            restoreSelectionIfNeeded()
            suppressSelection = false
        }

        func restoreSelectionIfNeeded() {
            guard let tableView else { return }
            var indexes = IndexSet()
            for (index, entry) in entries.enumerated() where parent.selectedIDs.contains(entry.id) {
                indexes.insert(index)
            }
            if tableView.selectedRowIndexes != indexes {
                suppressSelection = true
                tableView.selectRowIndexes(indexes, byExtendingSelection: false)
                suppressSelection = false
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            entries.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < entries.count, let tableColumn else { return nil }
            let entry = entries[row]
            switch tableColumn.identifier.rawValue {
            case "name":
                return nameCell(for: entry, in: tableView)
            case "size":
                return textCell(
                    identifier: "sizeCell",
                    text: entry.isDirectory ? "—" : Self.sizeFormatter.string(fromByteCount: entry.size),
                    alignment: .right,
                    color: .secondaryLabelColor,
                    monospaced: true,
                    in: tableView
                )
            case "date":
                return textCell(
                    identifier: "dateCell",
                    text: entry.modified.map { Self.dateFormatter.string(from: $0) } ?? "—",
                    alignment: .left,
                    color: .secondaryLabelColor,
                    monospaced: false,
                    in: tableView
                )
            default:
                return nil
            }
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            EntryRowView()
        }

        private func nameCell(for entry: ArchiveEntry, in tableView: NSTableView) -> NSView {
            let identifier = NSUserInterfaceItemIdentifier("nameCell")
            let cell: NSTableCellView
            if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
                cell = reused
            } else {
                cell = NSTableCellView()
                cell.identifier = identifier
                let imageView = NSImageView()
                imageView.translatesAutoresizingMaskIntoConstraints = false
                imageView.imageScaling = .scaleProportionallyDown
                imageView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                cell.addSubview(imageView)
                cell.imageView = imageView

                let textField = NSTextField(labelWithString: "")
                textField.translatesAutoresizingMaskIntoConstraints = false
                textField.lineBreakMode = .byTruncatingMiddle
                textField.maximumNumberOfLines = 1
                textField.font = .systemFont(ofSize: 12.4)
                cell.addSubview(textField)
                cell.textField = textField

                NSLayoutConstraint.activate([
                    imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 9),
                    imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    imageView.widthAnchor.constraint(equalToConstant: 19),
                    imageView.heightAnchor.constraint(equalToConstant: 17),
                    textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 8),
                    textField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
                    textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                ])
            }
            cell.textField?.stringValue = entry.name
            cell.textField?.toolTip = entry.path
            cell.textField?.font = .systemFont(ofSize: 12.4, weight: entry.isDirectory ? .medium : .regular)
            cell.imageView?.image = NSImage(
                systemSymbolName: fileSymbol(for: entry),
                accessibilityDescription: nil
            )
            cell.imageView?.contentTintColor = .secondaryLabelColor
            return cell
        }

        private func textCell(
            identifier rawIdentifier: String,
            text: String,
            alignment: NSTextAlignment,
            color: NSColor,
            monospaced: Bool,
            in tableView: NSTableView
        ) -> NSView {
            let identifier = NSUserInterfaceItemIdentifier(rawIdentifier)
            let cell: NSTableCellView
            if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
                cell = reused
            } else {
                cell = NSTableCellView()
                cell.identifier = identifier
                let field = NSTextField(labelWithString: "")
                field.translatesAutoresizingMaskIntoConstraints = false
                field.font = monospaced
                    ? .monospacedDigitSystemFont(ofSize: 10.8, weight: .regular)
                    : .systemFont(ofSize: 10.8)
                field.lineBreakMode = .byTruncatingTail
                cell.addSubview(field)
                cell.textField = field
                NSLayoutConstraint.activate([
                    field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
                    field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
                    field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                ])
            }
            cell.textField?.stringValue = text
            cell.textField?.alignment = alignment
            cell.textField?.textColor = color
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !suppressSelection, let tableView else { return }
            let ids = Set(tableView.selectedRowIndexes.compactMap { index -> ArchiveEntry.ID? in
                guard index < entries.count else { return nil }
                return entries[index].id
            })
            if parent.selectedIDs != ids {
                parent.selectedIDs = ids
            }
        }

        @objc func handleDoubleClick() {
            guard let table = tableView, table.clickedRow >= 0, table.clickedRow < entries.count else { return }
            parent.onOpen(entries[table.clickedRow])
        }

        // MARK: - Quick Look

        func quickLookSelection() {
            guard let table = tableView else { return }
            let row = table.selectedRow
            guard row >= 0, row < entries.count else { return }
            quickLook(entries[row])
        }

        func quickLook(_ entry: ArchiveEntry) {
            guard !entry.isDirectory, let table = tableView as? EntryNSTableView else { return }
            if let cached = quickLookCache[entry.path],
               FileManager.default.fileExists(atPath: cached.path) {
                table.presentPreview(url: cached)
                return
            }

            let session = parent.session
            quickLookTask?.cancel()
            quickLookTask = Task { [weak self] in
                do {
                    let url = try await Task.detached(priority: .userInitiated) {
                        try session.makeTemporaryCopy(of: entry)
                    }.value
                    guard !Task.isCancelled else { return }
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        if self.quickLookCache.count >= 12 {
                            self.clearQuickLookCache()
                        }
                        self.quickLookCache[entry.path] = url
                        table.presentPreview(url: url)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    await MainActor.run { [weak self] in
                        self?.parent.onQuickLookError(error)
                    }
                }
            }
        }

        private func clearQuickLookCache() {
            for url in quickLookCache.values {
                try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
            }
            quickLookCache.removeAll()
        }

        deinit {
            quickLookTask?.cancel()
            for url in quickLookCache.values {
                try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
            }
        }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard row < entries.count else { return nil }
            let entry = entries[row]
            let typeIdentifier: String
            if entry.isDirectory {
                typeIdentifier = UTType.folder.identifier
            } else if let type = UTType(filenameExtension: entry.fileExtension) {
                typeIdentifier = type.identifier
            } else {
                typeIdentifier = UTType.data.identifier
            }
            let writer = EntryPromiseWriter(entry: entry, session: parent.session)
            let provider = NSFilePromiseProvider(fileType: typeIdentifier, delegate: writer)
            writer.provider = provider
            writer.coordinator = self
            writers[provider] = writer
            return provider
        }

        func finish(provider: NSFilePromiseProvider?) {
            guard let provider else { return }
            writers.removeValue(forKey: provider)
        }

        func makeMenu() -> NSMenu {
            let menu = NSMenu()
            let open = NSMenuItem(title: "打开", action: #selector(contextOpen), keyEquivalent: "")
            open.target = self
            menu.addItem(open)
            let quickLook = NSMenuItem(title: "快速查看", action: #selector(contextQuickLook), keyEquivalent: "")
            quickLook.target = self
            menu.addItem(quickLook)
            let reveal = NSMenuItem(title: "解压并在访达中显示", action: #selector(contextReveal), keyEquivalent: "")
            reveal.target = self
            menu.addItem(reveal)
            let copy = NSMenuItem(title: "拷贝文件名", action: #selector(contextCopyName), keyEquivalent: "")
            copy.target = self
            menu.addItem(copy)
            return menu
        }

        @objc private func contextOpen() {
            guard let table = tableView else { return }
            let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
            guard row >= 0, row < entries.count else { return }
            parent.onOpen(entries[row])
        }

        @objc private func contextQuickLook() {
            guard let table = tableView else { return }
            let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
            guard row >= 0, row < entries.count else { return }
            quickLook(entries[row])
        }

        @objc private func contextReveal() {
            guard let table = tableView else { return }
            let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
            guard row >= 0, row < entries.count else { return }
            parent.onReveal(entries[row])
        }

        @objc private func contextCopyName() {
            guard let table = tableView else { return }
            let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
            guard row >= 0, row < entries.count else { return }
            parent.onCopyName(entries[row])
        }
    }
}

final class EntryNSTableView: NSTableView, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    var onSpace: (() -> Void)?
    private var previewURL: URL?

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.function, .capsLock, .numericPad])
        // Space: preview the selected entry with the system Quick Look panel.
        if event.keyCode == 49, modifiers.isEmpty, selectedRow >= 0 {
            onSpace?()
            return
        }
        super.keyDown(with: event)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        if panel.dataSource === self {
            panel.dataSource = nil
        }
        if panel.delegate === self {
            panel.delegate = nil
        }
    }

    func presentPreview(url: URL) {
        previewURL = url
        window?.makeFirstResponder(self)
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewURL == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        previewURL as NSURL?
    }
}

final class CleanTableHeaderView: NSTableHeaderView {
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

final class EntryRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let rect = bounds.insetBy(dx: 4, dy: 1)
        // The row's text switches to white when the selection is emphasized, so the
        // background has to switch with it. A 5% gray fill left the label fields
        // white-on-light-gray and unreadable.
        let fill = isEmphasized
            ? NSColor.selectedContentBackgroundColor
            : NSColor.unemphasizedSelectedContentBackgroundColor
        fill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
    }
}

final class EntryPromiseWriter: NSObject, NSFilePromiseProviderDelegate {
    let entry: ArchiveEntry
    let session: ArchiveSession
    weak var provider: NSFilePromiseProvider?
    weak var coordinator: EntryTableView.Coordinator?
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()

    init(entry: ArchiveEntry, session: ArchiveSession) {
        self.entry = entry
        self.session = session
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        return entry.name
    }

    func filePromiseProvider(
        _ filePromiseProvider: NSFilePromiseProvider,
        writePromiseTo url: URL,
        completionHandler: @escaping (Error?) -> Void
    ) {
        queue.addOperation { [weak self] in
            guard let self else {
                completionHandler(MacPickError.cancelled)
                return
            }
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("MacPick-promise-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
                let produced = try self.session.extract(entry: self.entry, to: temp)
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.moveItem(at: produced, to: url)
                try? FileManager.default.removeItem(at: temp)
                completionHandler(nil)
            } catch {
                try? FileManager.default.removeItem(at: temp)
                completionHandler(error)
            }
            DispatchQueue.main.async {
                self.coordinator?.finish(provider: self.provider)
            }
        }
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        queue
    }
}
