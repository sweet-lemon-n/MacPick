import Foundation
import AppKit
import SwiftUI
import MacPickCore
import UniformTypeIdentifiers

struct RecentArchive: Codable, Identifiable, Hashable {
    var path: String
    var name: String
    var format: String
    var openedAt: Date
    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }
}

struct AppAlert: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    var revealURL: URL? = nil
}

struct PasswordPrompt: Identifiable {
    let id = UUID()
    var url: URL
    var message: String
}

struct CompressionDraft: Identifiable {
    let id = UUID()
    var sources: [URL]
    var format: ArchiveFormat
    var level: CompressionLevel
    var encoding: WindowsNameEncoding
    var excludeMacMetadata: Bool
    var destination: URL
    var password: String = ""

    var archiveBaseName: String {
        if sources.count == 1, let first = sources.first {
            if first.hasDirectoryPath {
                return first.lastPathComponent
            }
            return first.deletingPathExtension().lastPathComponent
        }
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmm"
        return "MacPick 归档 " + f.string(from: Date())
    }

    static func make(sources: [URL]) -> CompressionDraft {
        let format: ArchiveFormat = .zip
        let encoding: WindowsNameEncoding =
            UserDefaults.standard.string(forKey: "defaultEncoding") == "utf8" ? .utf8 : .gbk
        let exclude = UserDefaults.standard.object(forKey: "excludeMacData") as? Bool ?? true
        let base = sources.count == 1
            ? (sources[0].hasDirectoryPath ? sources[0].lastPathComponent : sources[0].deletingPathExtension().lastPathComponent)
            : "MacPick 归档"
        let parent = sources.first?.deletingLastPathComponent()
            ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        let destination = AppModel.uniqueURL(
            parent.appendingPathComponent(base).appendingPathExtension(format.fileExtension)
        )
        return CompressionDraft(
            sources: sources,
            format: format,
            level: .normal,
            encoding: encoding,
            excludeMacMetadata: exclude,
            destination: destination
        )
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var session: ArchiveSession?
    @Published var folder = ""
    @Published var searchText = ""
    @Published var selectedIDs = Set<ArchiveEntry.ID>()
    @Published var recents: [RecentArchive] = []
    @Published var isLoading = false
    @Published var busyMessage = "正在打开…"
    @Published var alert: AppAlert?
    @Published var passwordPrompt: PasswordPrompt?
    @Published var compressionDraft: CompressionDraft?
    @Published var statusMessage: String?
    @Published var sidebarVisible = true
    @Published var updateManifest: UpdateManifest?
    @Published var updateStatusMessage: String?
    @Published var isCheckingForUpdates = false
    @Published var isInstallingUpdate = false

    private var loadGeneration = 0
    private weak var window: NSWindow?
    private let recentKey = "recentArchives"
    private var updateTimer: Timer?

    var visibleItems: [ArchiveEntry] {
        guard let session else { return [] }
        let items = session.items(in: folder)
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return items }
        return items.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var archiveTitle: String {
        session?.displayName ?? "MacPick"
    }

    var currentFolderName: String {
        folder.isEmpty ? "" : (folder as NSString).lastPathComponent
    }

    func attachWindow() {
        DispatchQueue.main.async {
            guard let window = NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) }) else { return }
            self.window = window
            window.title = "MacPick"
            window.minSize = NSSize(width: 940, height: 620)
            window.titlebarAppearsTransparent = false
            window.backgroundColor = .windowBackgroundColor
            self.updateWindowTitle()
        }
    }

    func refreshRecents() {
        guard let data = UserDefaults.standard.data(forKey: recentKey),
              let decoded = try? JSONDecoder().decode([RecentArchive].self, from: data) else {
            recents = []
            return
        }
        recents = decoded.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func open(_ url: URL, password: String? = nil) {
        guard !isLoading else { return }
        if url.hasDirectoryPath {
            presentCompression(for: [url])
            return
        }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        busyMessage = "正在读取 \(url.lastPathComponent)…"
        passwordPrompt = nil
        Task {
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try ArchiveService.open(url: url, password: password)
                }.value
                guard self.loadGeneration == generation else { return }
                self.session = loaded
                let roots = loaded.rootItems
                self.folder = (roots.count == 1 && roots[0].isDirectory) ? roots[0].path : ""
                self.selectedIDs = []
                self.searchText = ""
                self.isLoading = false
                self.busyMessage = ""
                self.addRecent(loaded)
                self.updateWindowTitle()
                DispatchQueue.main.async { self.updateWindowTitle() }
                self.statusMessage = nil
            } catch {
                guard self.loadGeneration == generation else { return }
                self.isLoading = false
                if isPasswordError(error) {
                    self.passwordPrompt = PasswordPrompt(
                        url: url,
                        message: "这个压缩包受密码保护。输入密码后会在本机内存中打开，不会上传。"
                    )
                } else {
                    self.presentError(error, title: "无法打开压缩包")
                }
            }
        }
    }

    func openWithPassword(_ password: String) {
        guard let prompt = passwordPrompt else { return }
        passwordPrompt = nil
        open(prompt.url, password: password)
    }

    func chooseArchive() {
        let panel = NSOpenPanel()
        panel.title = "打开压缩包"
        panel.prompt = "打开"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        if panel.runModal() == .OK, let url = panel.url {
            open(url)
        }
    }

    func chooseFilesToCompress() {
        let panel = NSOpenPanel()
        panel.title = "选择要压缩的文件或文件夹"
        panel.prompt = "下一步"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = true
        if panel.runModal() == .OK {
            presentCompression(for: panel.urls)
        }
    }

    func presentCompression(for urls: [URL]) {
        let clean = urls.filter { !$0.lastPathComponent.isEmpty }
        guard !clean.isEmpty else { return }
        compressionDraft = CompressionDraft.make(sources: clean)
    }

    func handleDrop(_ urls: [URL]) {
        let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return }
        if existing.count == 1,
           !existing[0].hasDirectoryPath,
           ArchiveFormatCatalog.isArchive(existing[0]) {
            open(existing[0])
        } else {
            presentCompression(for: existing)
        }
    }

    func navigate(to path: String) {
        folder = path
        selectedIDs = []
        searchText = ""
    }

    func navigateUp() {
        guard !folder.isEmpty else { return }
        let parent = (folder as NSString).deletingLastPathComponent
        navigate(to: parent == "." ? "" : parent)
    }

    func openEntry(_ entry: ArchiveEntry) {
        if entry.isDirectory {
            navigate(to: entry.path)
        } else {
            openFile(entry)
        }
    }

    func openFile(_ entry: ArchiveEntry) {
        guard let session else { return }
        isLoading = true
        busyMessage = "正在准备 \(entry.name)…"
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try session.makeTemporaryCopy(of: entry)
                }.value
                self.isLoading = false
                NSWorkspace.shared.open(url)
            } catch {
                self.isLoading = false
                self.presentError(error, title: "无法打开文件")
            }
        }
    }

    func chooseExtractAll() {
        extractAll()
    }

    func extractAll() {
        guard let session else { return }
        let panel = NSOpenPanel()
        panel.title = "选择解压位置"
        panel.message = "会在所选位置创建“\(session.archiveBaseName)”文件夹。"
        panel.prompt = "解压到这里"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let target = Self.uniqueURL(parent.appendingPathComponent(session.archiveBaseName, isDirectory: true))
        isLoading = true
        busyMessage = "正在解压 \(session.displayName)…"
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try session.extractAll(to: target)
                }.value
                self.isLoading = false
                self.statusMessage = "已解压到 \(target.lastPathComponent)"
                self.alert = AppAlert(
                    title: "解压完成",
                    message: "\(session.displayName) 已解压到“\(target.lastPathComponent)”。",
                    revealURL: target
                )
            } catch {
                self.isLoading = false
                self.presentError(error, title: "解压失败")
            }
        }
    }

    func extractSelected() {
        guard let session, !selectedIDs.isEmpty else { return }
        let entries = selectedIDs.compactMap { id in session.info.entries.first { $0.id == id } }
        guard !entries.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.title = "解压所选项目"
        panel.prompt = "解压到这里"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        isLoading = true
        busyMessage = "正在解压所选项目…"
        Task {
            do {
                let urls = try await Task.detached(priority: .userInitiated) {
                    try session.extract(entries: entries, to: parent)
                }.value
                self.isLoading = false
                if let first = urls.first {
                    NSWorkspace.shared.activateFileViewerSelecting(urls)
                    self.statusMessage = "已解压 \(urls.count) 个项目到 \(parent.lastPathComponent)"
                    self.alert = AppAlert(title: "解压完成", message: "已解压 \(urls.count) 个项目。", revealURL: first)
                } else {
                    self.isLoading = false
                }
            } catch {
                self.isLoading = false
                self.presentError(error, title: "解压失败")
            }
        }
    }

    func testCurrentArchive() {
        guard let session else { return }
        isLoading = true
        busyMessage = "正在检查压缩包完整性…"
        Task {
            do {
                let message = try await Task.detached(priority: .userInitiated) {
                    try session.test()
                }.value
                self.isLoading = false
                self.alert = AppAlert(title: "检查完成", message: message)
            } catch {
                self.isLoading = false
                self.presentError(error, title: "压缩包检查失败")
            }
        }
    }

    func reloadCurrentArchive() {
        guard let session else { return }
        open(session.url, password: session.password)
    }

    func closeArchive() {
        session = nil
        folder = ""
        selectedIDs = []
        searchText = ""
        updateWindowTitle()
    }

    func changeEncoding(_ encoding: ArchiveNameEncoding) {
        guard let session else { return }
        isLoading = true
        busyMessage = "正在用 \(encoding.badgeName) 重新读取文件名…"
        Task {
            do {
                let reloaded = try await Task.detached(priority: .userInitiated) {
                    try session.reloaded(using: encoding)
                }.value
                self.session = reloaded
                self.folder = ""
                self.selectedIDs = []
                self.isLoading = false
                self.statusMessage = "文件名编码：\(encoding.badgeName)"
                self.addRecent(reloaded)
            } catch {
                self.isLoading = false
                self.presentError(error, title: "重新解码失败")
            }
        }
    }

    func compress(_ request: CompressionRequest, note: String? = nil) {
        isLoading = true
        busyMessage = "正在压缩 \(request.sources.count) 个项目…"
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try CompressionService.compress(request)
                }.value
                UserDefaults.standard.set(
                    request.nameEncoding == .utf8 ? "utf8" : "gbk",
                    forKey: "defaultEncoding"
                )
                UserDefaults.standard.set(request.excludeMacMetadata, forKey: "excludeMacData")
                self.isLoading = false
                var message = "\(result.destination.lastPathComponent) · \(result.byteCount.byteString)"
                if let fallback = result.encodingFallbackNote {
                    message += "\n" + fallback
                }
                self.alert = AppAlert(
                    title: "压缩完成",
                    message: message,
                    revealURL: result.destination
                )
                self.open(result.destination)
            } catch {
                self.isLoading = false
                self.presentError(error, title: "压缩失败")
            }
        }
    }

    func presentError(_ error: Error, title: String) {
        let nsError = error as NSError
        var message = nsError.localizedDescription
        if message.isEmpty { message = String(describing: error) }
        if let suggestion = (error as? LocalizedError)?.recoverySuggestion, !suggestion.isEmpty {
            message += "\n\n" + suggestion
        }
        alert = AppAlert(title: title, message: message)
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func revealInFinder(_ entry: ArchiveEntry) {
        guard let session else { return }
        isLoading = true
        busyMessage = "正在准备 \(entry.name)…"
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try session.makeTemporaryCopy(of: entry)
                }.value
                self.isLoading = false
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                self.isLoading = false
                self.presentError(error, title: "无法在访达中显示")
            }
        }
    }

    func copyName(_ entry: ArchiveEntry) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.name, forType: .string)
        statusMessage = "已复制文件名"
    }

    // MARK: - Updates

    func startAutomaticUpdateChecks() {
        updateTimer?.invalidate()
        let timer = Timer(timeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkForUpdatesIfDue()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        updateTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.checkForUpdatesIfDue()
        }
    }

    func checkForUpdatesIfDue() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "autoCheckUpdates") as? Bool == false { return }
        let last = defaults.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) >= 24 * 60 * 60 else { return }
        checkForUpdates(manual: false)
    }

    func checkForUpdates(manual: Bool) {
        guard !isCheckingForUpdates, !isInstallingUpdate else { return }
        isCheckingForUpdates = true
        if manual { updateStatusMessage = "正在检查更新…" }
        Task { [weak self] in
            do {
                let manifest = try await UpdateChecker.fetchLatest()
                guard let self else { return }
                self.isCheckingForUpdates = false
                UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
                if UpdateChecker.isNewer(manifest.version, than: UpdateChecker.currentVersion) {
                    self.updateStatusMessage = "发现新版本 \(manifest.version)"
                    if manual || UserDefaults.standard.string(forKey: "skippedUpdateVersion") != manifest.version {
                        self.updateManifest = manifest
                    }
                } else if manual {
                    self.updateStatusMessage = "已是最新版本"
                } else {
                    self.updateStatusMessage = nil
                }
            } catch {
                guard let self else { return }
                self.isCheckingForUpdates = false
                if manual {
                    self.updateStatusMessage = "检查更新失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func postponeUpdate(_ manifest: UpdateManifest) {
        UserDefaults.standard.set(manifest.version, forKey: "skippedUpdateVersion")
        updateManifest = nil
        updateStatusMessage = "已跳过 \(manifest.version)"
    }

    func installUpdate(_ manifest: UpdateManifest) {
        guard !isInstallingUpdate else { return }
        isInstallingUpdate = true
        updateManifest = nil
        isLoading = true
        busyMessage = "正在下载更新 \(manifest.version)…"
        Task { [weak self] in
            do {
                let prepared = try await UpdateChecker.downloadAndPrepare(manifest)
                guard let self else { return }
                self.busyMessage = "正在安装更新 \(manifest.version)…"
                try UpdateChecker.install(prepared)
                self.isInstallingUpdate = false
                self.isLoading = false
                NSApp.terminate(nil)
            } catch {
                guard let self else { return }
                self.isInstallingUpdate = false
                self.isLoading = false
                self.updateStatusMessage = "更新失败"
                self.presentError(error, title: "自动更新失败")
            }
        }
    }

    func updateWindowTitle() {
        let title = session == nil ? "MacPick" : "\(session!.displayName) — MacPick"
        window?.title = title
        NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) })?.title = title
    }

    private func addRecent(_ session: ArchiveSession) {
        let item = RecentArchive(
            path: session.url.path,
            name: session.displayName,
            format: session.info.formatName,
            openedAt: Date()
        )
        recents.removeAll { $0.path == item.path }
        recents.insert(item, at: 0)
        recents = Array(recents.prefix(8))
        if let data = try? JSONEncoder().encode(recents) {
            UserDefaults.standard.set(data, forKey: recentKey)
        }
    }

    func removeRecent(_ item: RecentArchive) {
        recents.removeAll { $0.path == item.path }
        if let data = try? JSONEncoder().encode(recents) {
            UserDefaults.standard.set(data, forKey: recentKey)
        }
    }

    nonisolated static func uniqueURL(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let base = url.deletingPathExtension()
        let ext = url.pathExtension
        var index = 2
        while true {
            let name = ext.isEmpty ? "\(base.lastPathComponent) \(index)" : "\(base.lastPathComponent) \(index).\(ext)"
            let candidate = base.deletingLastPathComponent().appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    private func isPasswordError(_ error: Error) -> Bool {
        let text = String(describing: error) + " " + ((error as NSError).localizedDescription)
        return text.contains("密码") || text.localizedCaseInsensitiveContains("password")
    }
}
