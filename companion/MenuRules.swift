import Foundation

struct MenuCommand: Hashable {
    let group: String
    let key: String
    let title: String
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

    let translations: [String: String]
    let whitelist: Set<String>

    init(directory: URL) throws {
        let data = try Data(contentsOf: directory.appendingPathComponent("zh-Hans.strings"))
        guard let strings = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
        else { throw CocoaError(.fileReadCorruptFile) }
        translations = strings
        whitelist = Set(try String(contentsOf: directory.appendingPathComponent("menu-keys.txt"),
                                   encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init))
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

    func command(group: String, label: String) -> MenuCommand? {
        let keys = Self.groups.first { $0.key == group }?.commands ?? []
        let candidates = keys.filter { matches(label, key: $0) }
        guard candidates.count == 1, let key = candidates.first, let title = title(for: key) else { return nil }
        return MenuCommand(group: group, key: key, title: title)
    }

    func uniqueCommands(group: String, labels: [String]) -> [(Int, MenuCommand)] {
        let found: [(Int, MenuCommand)] = labels.enumerated().compactMap { index, label in
            command(group: group, label: label).map { (index, $0) }
        }
        let counts = Dictionary(grouping: found, by: { $0.1 }).mapValues(\.count)
        return found.filter { counts[$0.1] == 1 }
    }
}
