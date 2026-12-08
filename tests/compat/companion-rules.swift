import Foundation

@main
struct CompanionRulesTest {
    static func main() throws {
        let rules = try MenuRules(directory: URL(fileURLWithPath: CommandLine.arguments[1]))
        precondition(rules.command(group: "File", label: "New Tab")?.title == "新建标签页")
        precondition(rules.command(group: "Dia", label: "Settings...")?.key == "Settings…")
        precondition(rules.command(group: "Dia", label: "Settings…")?.key == "Settings…")
        precondition(rules.command(group: "File", label: "新建标签页")?.key == "New Tab")
        precondition(rules.command(group: "File", label: "New Tab Now") == nil)
        precondition(rules.command(group: "Bookmarks", label: "New Tab") == nil)
        precondition(rules.command(group: "History", label: "File") == nil)
        precondition(rules.command(group: "File", label: "Quit Dia") == nil)
        precondition(rules.uniqueCommands(group: "File", labels: ["New Tab", "新建标签页", "Close Tab"].map { MenuLabel(title: $0) })
            .map { $0.1.key } == ["Close Tab"])
        for group in MenuRules.groups {
            precondition(rules.title(for: group.key) != nil, "Missing group \(group.key)")
            for key in group.commands {
                precondition(rules.title(for: key) != nil, "Missing command \(key)")
                precondition(rules.command(group: group.key, label: key)?.key == key,
                             "Ambiguous display or English label in \(group.key): \(key)")
            }
        }
        precondition(rules.catalogRevision >= 1)
        let commandR = MenuShortcut(key: "r", modifiers: 0)
        precondition(rules.command(group: "View", label: "Reload", shortcut: commandR)?.title == "刷新")
        precondition(rules.command(group: "View", label: "Reload") == nil)
        precondition(rules.command(group: "View", label: "Reload", shortcut: MenuShortcut(key: "r", modifiers: 1)) == nil)
        precondition(rules.command(group: "Edit", label: "Reload", shortcut: commandR) == nil)
        precondition(rules.uniqueCommands(group: "View", labels: [
            MenuLabel(title: "Refresh"), MenuLabel(title: "Reload", shortcut: commandR), MenuLabel(title: "Zoom Out")
        ]).map { $0.1.key } == ["Zoom Out"])
        print("PASS: companion exact matches, changed versions, ambiguity and protected menus")
    }
}
