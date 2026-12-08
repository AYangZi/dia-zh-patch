import AppKit
import ApplicationServices
import ServiceManagement

@main
@MainActor
final class Companion: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var menus: LiveDiaMenus?
    private var selected: [Selection] = []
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
        if let url = Bundle.main.resourceURL, let rules = try? MenuRules(directory: url) {
            menus = LiveDiaMenus(rules: rules)
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "Dia 中文"
        statusItem.button?.toolTip = "Dia 中文菜单"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(openMenu(_:))
        menu.autoenablesItems = false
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

    private func showMenu(_ result: Result<(DiaTarget, [LiveDiaMenus.Visible]), Error>, at button: NSStatusBarButton) {
        selected.removeAll(keepingCapacity: true)
        menu.removeAllItems()
        line("Dia 中文菜单", in: menu)
        switch result {
        case let .success((target, commands)):
            if let version = target.version { line("当前 Dia：\(version)", in: menu) }
            for group in MenuRules.groups {
                let visible = commands.filter { $0.command.group == group.key }
                guard !visible.isEmpty, let heading = menus?.rules.title(for: group.key) else { continue }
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
        guard let menus else { showMenu(.failure(CocoaError(.fileReadCorruptFile)), at: button); return }
        guard AXIsProcessTrusted() else { showMenu(.failure(DiaMenuError.permission), at: button); return }
        guard let target = DiaTarget.current() else { showMenu(.failure(DiaMenuError.noBrowser), at: button); return }
        readingMenus = true
        button.title = "Dia 中文…"
        reader.async {
            let result = Result { (target, try menus.visible(target)) }
            DispatchQueue.main.async {
                self.readingMenus = false
                button.title = "Dia 中文"
                self.showMenu(result, at: button)
            }
        }
    }

    @objc private func runCommand(_ sender: NSMenuItem) {
        guard selected.indices.contains(sender.tag), let menus else { return }
        let selection = selected[sender.tag]
        // The action comes only from this click. Re-check the current menu and
        // process identity after the popup closes.
        reader.async {
            do {
                try menus.perform(selection.target, command: selection.command)
            } catch { DispatchQueue.main.async { self.report(error) } }
        }
    }

    @objc private func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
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
