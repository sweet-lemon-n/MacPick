import SwiftUI
import MacPickCore
import AppKit

@main
struct MacPickApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("MacPick", id: "main") {
            RootView()
                .environmentObject(appDelegate.model)
                .frame(minWidth: 940, minHeight: 620)
                .onAppear { appDelegate.model.attachWindow() }
        }
        .defaultSize(width: 1160, height: 740)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开压缩包…") { appDelegate.model.chooseArchive() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("压缩文件…") { appDelegate.model.chooseFilesToCompress() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(after: .appInfo) {
                Button("检查更新…") { appDelegate.model.checkForUpdates(manual: true) }
            }
            CommandMenu("压缩包") {
                Button("解压全部…") { appDelegate.model.chooseExtractAll() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(appDelegate.model.session == nil)
                Button("解压所选项目…") { appDelegate.model.extractSelected() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(appDelegate.model.selectedIDs.isEmpty)
                Divider()
                Button("重新载入") { appDelegate.model.reloadCurrentArchive() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(appDelegate.model.session == nil)
                Button("关闭压缩包") { appDelegate.model.closeArchive() }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
                    .disabled(appDelegate.model.session == nil)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(appDelegate.model)
                .frame(width: 560, height: 560)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var pendingURLs: [URL] = []
    private var finishedLaunching = false
    private var lastHandled = Date.distantPast

    func applicationWillFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments.dropFirst()
            .filter { FileManager.default.fileExists(atPath: $0) }
        if !arguments.isEmpty {
            pendingURLs = arguments.map { URL(fileURLWithPath: $0) }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = nil
        if let window = NSApp.windows.first {
            window.title = "MacPick"
            window.titlebarAppearsTransparent = false
            window.tabbingMode = .preferred
        }
        model.refreshRecents()
        model.startAutomaticUpdateChecks()
        finishedLaunching = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.activate(ignoringOtherApps: true)
            let urls = self.pendingURLs
            self.pendingURLs.removeAll()
            self.handle(urls)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        receive(urls)
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        receive(filenames.map { URL(fileURLWithPath: $0) })
    }

    private func receive(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if !finishedLaunching {
            pendingURLs = urls
            return
        }
        if Date().timeIntervalSince(lastHandled) < 0.8 { return }
        lastHandled = Date()
        handle(urls)
    }

    private func handle(_ urls: [URL]) {
        guard let first = urls.first else { return }
        if urls.count == 1, ArchiveFormatCatalog.isArchive(first) {
            model.open(first)
        } else if urls.count == 1, !ArchiveFormatCatalog.isArchive(first) {
            if model.session != nil {
                model.presentCompression(for: urls)
            } else {
                model.open(first)
            }
        } else {
            model.presentCompression(for: urls)
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
