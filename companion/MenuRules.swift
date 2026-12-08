import Foundation

struct MenuCommand: Hashable {
    let group: String
    let key: String
    let title: String
}

struct MenuShortcut: Equatable {
    let key: String
    let modifiers: Int
}

struct MenuLabel {
    let title: String
    var shortcut: MenuShortcut? = nil
}

struct MenuAliasCatalog: Decodable {
    struct Entry: Decodable {
        let group: String
        let command: String
        let label: String
    }

    static let byteLimit = 16_384
    static let fileName = "menu-catalog-v1.json"
    let schema: Int
    let revision: Int
    let aliases: [Entry]
}

// Only fixed commands in these static menus are queried. Do not read user
// bookmarks, browsing history, window titles, or the web accessibility tree.
struct MenuRules {
    static let groups: [(key: String, commands: [String])] = [
        ("Dia", ["About Dia", "Settings…", "Personalize Dia"]),
        ("File", ["New Tab", "New Tab in Group", "New Window", "New Incognito Window",
                  "Reopen Closed Tab", "Open Command Bar", "Focus Chat", "Close Tab"]),
        ("Edit", ["Undo", "Redo", "Cut", "Copy", "Paste", "Select All", "Find…",
                  "Find Next", "Find Previous"]),
        ("View", ["Refresh", "Show Tabs in Sidebar", "Auto-Hide Tabs", "Open Split Pane",
                  "Toggle Bookmarks Bar", "Show Full URL", "Zoom to Actual Size", "Zoom In", "Zoom Out",
                  "Enter Full Screen", "Exit Full Screen"]),
        ("Tabs", ["Go Back", "Go Forward", "Next Tab", "Previous Tab", "Search Tabs…",
                  "Pin", "Unpin", "Duplicate", "Mute", "Unmute"]),
        ("Extensions", ["Add Extension…", "Manage Extensions…"])
    ]

    // Alias data can name existing actions in their existing group only. The
    // corresponding shortcuts are tied to the compiled-in action, never to the feed.
    private static let aliasShortcuts: [String: MenuShortcut] = [
        "Settings…": MenuShortcut(key: ",", modifiers: 0),
        "New Tab": MenuShortcut(key: "t", modifiers: 0),
        "New Window": MenuShortcut(key: "n", modifiers: 0),
        "New Incognito Window": MenuShortcut(key: "n", modifiers: 1),
        "Reopen Closed Tab": MenuShortcut(key: "t", modifiers: 1),
        "Find…": MenuShortcut(key: "f", modifiers: 0),
        "Refresh": MenuShortcut(key: "r", modifiers: 0)
    ]

    let translations: [String: String]
    let whitelist: Set<String>
    private(set) var catalogRevision = 0
    private var aliasLabels: [String: [String: String]] = [:]

    init(directory: URL) throws {
        let data = try Data(contentsOf: directory.appendingPathComponent("zh-Hans.strings"))
        guard let strings = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
        else { throw CocoaError(.fileReadCorruptFile) }
        translations = strings
        whitelist = Set(try String(contentsOf: directory.appendingPathComponent("menu-keys.txt"),
                                   encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init))
        let catalogURL = directory.appendingPathComponent(MenuAliasCatalog.fileName)
        if FileManager.default.fileExists(atPath: catalogURL.path) {
            try installCatalog(Self.catalogData(at: catalogURL))
        }
    }

    static func catalogData(at url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: MenuAliasCatalog.byteLimit + 1),
              data.count <= MenuAliasCatalog.byteLimit else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    func withCatalog(_ data: Data) throws -> MenuRules {
        var rules = self
        try rules.installCatalog(data)
        return rules
    }

    private mutating func installCatalog(_ data: Data) throws {
        func invalid() -> CocoaError { CocoaError(.fileReadCorruptFile) }
        guard data.count <= MenuAliasCatalog.byteLimit else { throw invalid() }
        let catalog = try JSONDecoder().decode(MenuAliasCatalog.self, from: data)
        guard catalog.schema == 1, (1...1_000_000_000).contains(catalog.revision),
              catalog.aliases.count <= 64 else { throw invalid() }
        var table: [String: [String: String]] = [:]
        for alias in catalog.aliases {
            let label = canonical(alias.label)
            guard (1...64).contains(alias.label.utf8.count),
                  alias.label.unicodeScalars.allSatisfy({ (32...126).contains($0.value) || $0.value == 0x2026 }),
                  alias.label.unicodeScalars.contains(where: { (65...90).contains($0.value) || (97...122).contains($0.value) }),
                  !label.contains("%"),
                  let group = Self.groups.first(where: { $0.key == alias.group }),
                  group.commands.contains(alias.command), title(for: alias.command) != nil,
                  Self.aliasShortcuts[alias.command] != nil,
                  !group.commands.contains(where: { matches(label, key: $0) }),
                  table[alias.group]?[label] == nil else { throw invalid() }
            table[alias.group, default: [:]][label] = alias.command
        }
        catalogRevision = catalog.revision
        aliasLabels = table
    }

    private func canonical(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "...", with: "…")
    }

    func title(for key: String) -> String? {
        guard whitelist.contains(key), let title = translations[key], !title.isEmpty else { return nil }
        return title
    }

    func matches(_ label: String, key: String) -> Bool {
        guard let title = title(for: key) else { return false }
        let value = canonical(label)
        return value == canonical(key) || value == canonical(title)
    }

    // Return catalog-owned text only, never an arbitrary string from an application.
    func knownLabel(_ label: String, for command: MenuCommand) -> String? {
        let normalized = canonical(label)
        if normalized == canonical(command.key) { return command.key }
        if normalized == canonical(command.title) { return command.title }
        if aliasLabels[command.group]?[normalized] == command.key { return normalized }
        return nil
    }

    func needsShortcut(group: String, label: String) -> Bool {
        aliasLabels[group]?[canonical(label)] != nil
    }

    func command(group: String, label: String, shortcut: MenuShortcut? = nil) -> MenuCommand? {
        let keys = Self.groups.first { $0.key == group }?.commands ?? []
        let candidates = keys.filter { matches(label, key: $0) }
        if candidates.count == 1, let key = candidates.first, let title = title(for: key) {
            return MenuCommand(group: group, key: key, title: title)
        }
        guard candidates.isEmpty, let key = aliasLabels[group]?[canonical(label)],
              let shortcut, shortcut == Self.aliasShortcuts[key], let title = title(for: key) else { return nil }
        return MenuCommand(group: group, key: key, title: title)
    }

    func uniqueCommands(group: String, labels: [MenuLabel]) -> [(Int, MenuCommand)] {
        let found: [(Int, MenuCommand)] = labels.enumerated().compactMap { index, label in
            command(group: group, label: label.title, shortcut: label.shortcut).map { (index, $0) }
        }
        let counts = Dictionary(grouping: found, by: { $0.1 }).mapValues(\.count)
        return found.filter { counts[$0.1] == 1 }
    }
}
