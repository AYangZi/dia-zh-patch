import AppKit
import ApplicationServices
import ServiceManagement

@main
@MainActor
final class Companion: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var rules: MenuRules?
    private let catalogCache = MenuCatalogCache.user
    private var catalogTask: Task<Void, Never>?
    private var catalogTimer: Timer?
    private var nextCatalogCheck: TimeInterval = 0
    private static let autoCatalogKey = "AutomaticallyRefreshMenuCatalog"
    private var selected: [Selection] = []
    private lazy var palette = CommandPalette()
    private var openPalette: (() -> Void)?
    private var pendingOpen = false
    private var readingMenus = false
    private let reader = DispatchQueue(label: "com.diazhpatch.menu-reader", qos: .userInitiated)

    private struct Selection {
        let target: DiaTarget
        let command: MenuCommand
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = Companion()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Self.autoCatalogKey: true])
        if let url = Bundle.main.resourceURL, let bundled = try? MenuRules(directory: url) {
            rules = catalogCache.load(over: bundled)
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "Dia 中文"
        statusItem.button?.toolTip = "Dia 中文菜单"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(openMenu(_:))
        menu.autoenablesItems = false
        catalogTimer = Timer.scheduledTimer(timeInterval: 15 * 60, target: self,
                                            selector: #selector(checkCatalogTimer(_:)), userInfo: nil, repeats: true)
        catalogTimer?.tolerance = 60
        checkCatalogIfDue()
    }

    private func line(_ title: String, in menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func item(_ title: String, _ action: Selector, in menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    private func showMenu(_ result: Result<(DiaTarget, [LiveDiaMenus.Visible], MenuRules), Error>, at button: NSStatusBarButton) {
        selected.removeAll(keepingCapacity: true)
        menu.removeAllItems()
        openPalette = nil
        line("Dia 中文菜单", in: menu)
        switch result {
        case let .success((target, commands, snapshot)):
            if let version = target.version { line("当前 Dia：\(version)", in: menu) }
            line("已匹配 \(commands.count) 项 · 词表第 \(snapshot.catalogRevision) 版", in: menu)
            let search = item("搜索命令…", #selector(searchCommands), in: menu)
            search.keyEquivalent = "f"
            search.keyEquivalentModifierMask = [.command]
            openPalette = { [weak self] in
                guard let self else { return }
                let entries = commands.map { PaletteEntry(command: $0.command,
                    groupTitle: snapshot.title(for: $0.command.group) ?? $0.command.group,
                    liveLabel: $0.label, enabled: $0.enabled) }
                self.palette.show(entries: entries) { [weak self] command in
                    self?.perform(Selection(target: target, command: command))
                }
            }
            for group in MenuRules.groups {
                let visible = commands.filter { $0.command.group == group.key }
                guard !visible.isEmpty, let heading = snapshot.title(for: group.key) else { continue }
                let submenu = NSMenu(title: heading)
                submenu.autoenablesItems = false
                let section = NSMenuItem(title: heading, action: nil, keyEquivalent: "")
                section.submenu = submenu
                menu.addItem(section)
                for op in visible {
                    let entry = item(op.command.title, #selector(runCommand(_:)), in: submenu)
                    entry.tag = selected.count
                    entry.isEnabled = op.enabled
                    selected.append(Selection(target: target, command: op.command))
                }
            }
        case let .failure(error):
            line(error.localizedDescription, in: menu)
            if !AXIsProcessTrusted() {
                _ = item("设置辅助功能权限…", #selector(requestAccess), in: menu)
            }
        }
        menu.addItem(.separator())
        _ = item("打开官方 Dia", #selector(openBrowser), in: menu)
        let catalog = item("自动更新菜单词表", #selector(toggleCatalogUpdates), in: menu)
        catalog.state = automaticallyUpdatesCatalog ? .on : .off
        let status = SMAppService.mainApp.status
        let login = item("登录 Mac 后自动打开中文菜单", #selector(toggleLogin), in: menu)
        login.state = status == .enabled ? .on : .off
        if status == .requiresApproval {
            line("请在系统设置的「登录项」中允许。", in: menu)
        }
        _ = item("退出 Dia 中文菜单", #selector(quit), in: menu)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY : button.bounds.minY),
                   in: button)
    }

    @objc private func openMenu(_ button: NSStatusBarButton) {
        guard !readingMenus else { return }
        checkCatalogIfDue()
        guard let rules else { showMenu(.failure(CocoaError(.fileReadCorruptFile)), at: button); return }
        guard AXIsProcessTrusted() else { showMenu(.failure(DiaMenuError.permission), at: button); return }
        guard let target = DiaTarget.current() else { showMenu(.failure(DiaMenuError.noBrowser), at: button); return }
        readingMenus = true
        button.title = "Dia 中文…"
        reader.async {
            let result = Result { (target, try LiveDiaMenus(rules: rules).visible(target), rules) }
            DispatchQueue.main.async {
                self.readingMenus = false
                button.title = "Dia 中文"
                self.showMenu(result, at: button)
            }
        }
    }

    @objc private func runCommand(_ sender: NSMenuItem) {
        guard selected.indices.contains(sender.tag) else { return }
        perform(selected[sender.tag])
    }

    @objc private func searchCommands() {
        let show = openPalette
        DispatchQueue.main.async { show?() }
    }

    private func perform(_ selection: Selection) {
        guard let rules else { return }
        // The action comes only from this click. Re-check the current menu and
        // process identity after the popup closes.
        reader.async {
            do {
                try LiveDiaMenus(rules: rules).perform(selection.target, command: selection.command)
            } catch { DispatchQueue.main.async { self.report(error) } }
        }
    }

    @objc private func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private var automaticallyUpdatesCatalog: Bool { UserDefaults.standard.bool(forKey: Self.autoCatalogKey) }

    @objc private func checkCatalogTimer(_ timer: Timer) { checkCatalogIfDue() }

    private func checkCatalogIfDue() {
        guard rules != nil, automaticallyUpdatesCatalog, catalogTask == nil,
              ProcessInfo.processInfo.systemUptime >= nextCatalogCheck else { return }
        catalogTask = Task {
            defer { catalogTask = nil }
            // A failed request retries later. Local rules remain usable throughout.
            nextCatalogCheck = ProcessInfo.processInfo.systemUptime + 60 * 60
            do {
                let data = try await MenuCatalogFeed.download()
                guard !Task.isCancelled, automaticallyUpdatesCatalog, let current = rules else { return }
                if let updated = try catalogCache.accept(data, over: current) { rules = updated }
                nextCatalogCheck = ProcessInfo.processInfo.systemUptime + 6 * 60 * 60
            } catch { }
        }
    }

    @objc private func toggleCatalogUpdates() {
        let enable = !automaticallyUpdatesCatalog
        UserDefaults.standard.set(enable, forKey: Self.autoCatalogKey)
        nextCatalogCheck = 0
        if enable { checkCatalogIfDue() } else { catalogTask?.cancel() }
    }

    @objc private func openBrowser() {
        guard !pendingOpen else { return }
        do {
            let url = try DiaTarget.installedOfficialURL()
            pendingOpen = true
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                DispatchQueue.main.async {
                    self.pendingOpen = false
                    if let error { self.report(error) }
                }
            }
        } catch { report(error) }
    }

    @objc private func toggleLogin() {
        do {
            switch SMAppService.mainApp.status {
            case .enabled: try SMAppService.mainApp.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try SMAppService.mainApp.register()
            }
        } catch { report(error) }
    }

    @objc private func quit() { NSApplication.shared.terminate(nil) }

    private func report(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Dia 中文菜单"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
