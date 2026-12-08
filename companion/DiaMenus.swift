import AppKit
import ApplicationServices
import Foundation
import Security

enum DiaMenuError: LocalizedError {
    case permission, noBrowser, identity, noCommands, changed
    var errorDescription: String? {
        switch self {
        case .permission: return "需要在系统设置中允许「Dia 中文菜单」使用辅助功能。"
        case .noBrowser: return "请先打开官方 Dia。如果打开了多个副本，请先切到你要用的一个。"
        case .identity: return "无法确认 Dia 的官方签名。请使用官方安装包。"
        case .noCommands: return "当前未读到可匹配的菜单。等 Dia 加载完成后再打开中文菜单。"
        case .changed: return "这个操作当前不可用，请重新打开中文菜单。"
        }
    }
}

struct DiaTarget: Equatable {
    static let bundleID = "company.thebrowser.dia"
    private static let requirement = #"anchor apple generic and identifier "company.thebrowser.dia" and certificate leaf[subject.OU] = "S6N382Y83G""#
    let pid: pid_t
    let launched: Date?
    let bundle: URL

    init?(_ app: NSRunningApplication) {
        guard app.bundleIdentifier == Self.bundleID, !app.isTerminated, let url = app.bundleURL else { return nil }
        pid = app.processIdentifier
        launched = app.launchDate
        bundle = url.resolvingSymlinksInPath()
    }

    @MainActor
    static func current() -> DiaTarget? {
        if let front = NSWorkspace.shared.frontmostApplication, let dia = DiaTarget(front) { return dia }
        let targets = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).compactMap(DiaTarget.init)
        return targets.count == 1 ? targets.first : nil
    }

    private static func officialRequirement() throws -> SecRequirement {
        var required: SecRequirement?
        guard SecRequirementCreateWithString(requirement as CFString, SecCSFlags(), &required) == errSecSuccess,
              let required else { throw DiaMenuError.identity }
        return required
    }

    func verify() throws {
        guard let app = NSRunningApplication(processIdentifier: pid), DiaTarget(app) == self
        else { throw DiaMenuError.changed }
        let required = try Self.officialRequirement()
        var guest: SecCode?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, SecCSFlags(), &guest) == errSecSuccess,
              let guest, SecCodeCheckValidity(guest, SecCSFlags(), required) == errSecSuccess
        else { throw DiaMenuError.identity }
    }

    @MainActor
    static func installedOfficialURL() throws -> URL {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { throw DiaMenuError.noBrowser }
        let required = try officialRequirement()
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, SecCSFlags(), required) == errSecSuccess
        else { throw DiaMenuError.identity }
        return url
    }

    var version: String? {
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              let version = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String,
              version.range(of: #"^[0-9]+(\.[0-9]+){1,3}$"#, options: .regularExpression) != nil,
              build.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil else { return nil }
        return "\(version)（\(build)）"
    }
}

struct LiveDiaMenus {
    struct Visible {
        let command: MenuCommand
        let enabled: Bool
        let label: String
    }

    struct Snapshot {
        let commands: [Visible]
        let readGroups: [String]
    }

    let rules: MenuRules

    private func attribute(_ item: AXUIElement, _ key: String, until: TimeInterval) throws -> CFTypeRef? {
        guard ProcessInfo.processInfo.systemUptime < until else { throw DiaMenuError.noCommands }
        var result: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(item, key as CFString, &result)
        if status == .attributeUnsupported || status == .noValue { return nil }
        guard status == .success else { throw DiaMenuError.noCommands }
        return result
    }

    private func value(_ item: AXUIElement, _ key: String, until: TimeInterval) -> CFTypeRef? {
        try? attribute(item, key, until: until)
    }

    private func children(_ element: AXUIElement, max: Int) -> [AXUIElement] {
        var values: CFArray?
        guard AXUIElementCopyAttributeValues(element, kAXChildrenAttribute as CFString, 0, max, &values) == .success
        else { return [] }
        return values as? [AXUIElement] ?? []
    }

    private func enabled(_ item: AXUIElement, until: TimeInterval) -> Bool {
        value(item, kAXEnabledAttribute, until: until) as? Bool == true
    }

    private func shortcut(_ item: AXUIElement, until: TimeInterval) -> MenuShortcut? {
        guard let key = value(item, kAXMenuItemCmdCharAttribute, until: until) as? String,
              key.utf8.count == 1,
              let modifiers = value(item, kAXMenuItemCmdModifiersAttribute, until: until) as? Int
        else { return nil }
        return MenuShortcut(key: key.lowercased(), modifiers: modifiers)
    }

    private func menuBar(_ target: DiaTarget, until: TimeInterval) throws -> AXUIElement {
        try target.verify()
        guard AXIsProcessTrusted() else { throw DiaMenuError.permission }
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
        let app = AXUIElementCreateApplication(target.pid)
        guard let raw = value(app, kAXMenuBarAttribute, until: until), CFGetTypeID(raw) == AXUIElementGetTypeID()
        else { throw DiaMenuError.noCommands }
        return raw as! AXUIElement
    }

    private func nodes(_ group: String, roots: [(AXUIElement, String)], until: TimeInterval)
        -> [(AXUIElement, MenuCommand, String)]? {
        guard ProcessInfo.processInfo.systemUptime < until else { return nil }
        let matching = roots.filter { rules.matches($0.1, key: group) }
        guard matching.count == 1, let root = matching.first,
              let menu = children(root.0, max: 2).first(where: {
                  value($0, kAXRoleAttribute, until: until) as? String == kAXMenuRole
              }) else { return nil }
        var count: CFIndex = 0
        guard AXUIElementGetAttributeValueCount(menu, kAXChildrenAttribute as CFString, &count) == .success,
              (0...48).contains(count) else { return nil }
        if count == 0 { return [] }
        let leaves = children(menu, max: count)
        guard leaves.count == count else { return nil }
        guard let labels = try? leaves.map({ node in
            let title = try self.attribute(node, kAXTitleAttribute, until: until) as? String ?? ""
            let shortcut = rules.needsShortcut(group: group, label: title) ? self.shortcut(node, until: until) : nil
            return MenuLabel(title: title, shortcut: shortcut)
        }) else { return nil }
        var result: [(AXUIElement, MenuCommand, String)] = []
        for (index, command) in rules.uniqueCommands(group: group, labels: labels) {
            let leaf = leaves[index]
            guard let role = value(leaf, kAXRoleAttribute, until: until) as? String else { return nil }
            if role == kAXMenuItemRole, let label = rules.knownLabel(labels[index].title, for: command) {
                result.append((leaf, command, label))
            }
        }
        return ProcessInfo.processInfo.systemUptime < until ? result : nil
    }

    private func roots(_ target: DiaTarget, until: TimeInterval) throws -> [(AXUIElement, String)] {
        let bar = try menuBar(target, until: until)
        var count: CFIndex = 0
        guard AXUIElementGetAttributeValueCount(bar, kAXChildrenAttribute as CFString, &count) == .success,
              count > 0, count <= 24 else { throw DiaMenuError.noCommands }
        let children = children(bar, max: count)
        guard children.count == count else { throw DiaMenuError.noCommands }
        let roots = try children.compactMap { node in
            (try attribute(node, kAXTitleAttribute, until: until) as? String).map { (node, $0) }
        }
        guard ProcessInfo.processInfo.systemUptime < until else { throw DiaMenuError.noCommands }
        return roots
    }

    func snapshot(_ target: DiaTarget, budget: TimeInterval = 3) throws -> Snapshot {
        let until = ProcessInfo.processInfo.systemUptime + budget
        let roots = try roots(target, until: until)
        var commands: [Visible] = []
        var groups: [String] = []
        for group in MenuRules.groups {
            guard let entries = nodes(group.key, roots: roots, until: until) else { continue }
            groups.append(group.key)
            commands += entries.map { Visible(command: $0.1, enabled: enabled($0.0, until: until), label: $0.2) }
        }
        guard !commands.isEmpty else { throw DiaMenuError.noCommands }
        return Snapshot(commands: commands, readGroups: groups)
    }

    func visible(_ target: DiaTarget) throws -> [Visible] { try snapshot(target).commands }

    func perform(_ target: DiaTarget, command: MenuCommand) throws {
        let until = ProcessInfo.processInfo.systemUptime + 3
        let roots = try roots(target, until: until)
        guard let item = nodes(command.group, roots: roots, until: until)?.first(where: { $0.1 == command })?.0,
              enabled(item, until: until) else { throw DiaMenuError.changed }
        var pid: pid_t = 0
        var actions: CFArray?
        guard AXUIElementGetPid(item, &pid) == .success, pid == target.pid,
              AXUIElementCopyActionNames(item, &actions) == .success,
              (actions as? [String] ?? []).contains(kAXPressAction as String)
        else { throw DiaMenuError.changed }
        try target.verify()
        guard AXUIElementPerformAction(item, kAXPressAction as CFString) == .success else { throw DiaMenuError.changed }
    }
}
