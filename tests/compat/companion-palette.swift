import AppKit

@main
struct PaletteTest {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let newTab = MenuCommand(group: "File", key: "New Tab", title: "新建标签页")
        let refresh = MenuCommand(group: "View", key: "Refresh", title: "刷新")
        let entries = [
            PaletteEntry(command: newTab, groupTitle: "文件", liveLabel: "New Tab", enabled: true),
            PaletteEntry(command: refresh, groupTitle: "显示", liveLabel: "Reload", enabled: false)
        ]
        precondition(PaletteEntry.filter(entries, by: "文件 tab").map(\.command) == [newTab])
        precondition(PaletteEntry.filter(entries, by: "ＲＥＬＯＡＤ").map(\.command) == [refresh])
        precondition(PaletteEntry.filter(entries, by: "不存在").isEmpty)
        let palette = CommandPalette()
        var actions: [MenuCommand] = []
        func open() -> (NSPanel, NSSearchField, NSTableView) {
            palette.show(entries: entries) { actions.append($0) }
            let panel = app.windows.compactMap { $0 as? NSPanel }.first { $0.title == "搜索 Dia 命令" }!
            let field = panel.contentView!.subviews.compactMap { $0 as? NSSearchField }.first!
            let table = panel.contentView!.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTableView }.first!
            precondition(panel.isVisible)
            return (panel, field, table)
        }
        let (panel, field, table) = open()
        func search(_ text: String) {
            field.stringValue = text
            palette.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        }
        func key(_ selector: String) {
            precondition(palette.control(field, textView: NSTextView(), doCommandBy: NSSelectorFromString(selector)))
        }
        search("reload")
        precondition(table.numberOfRows == 1 && table.selectedRow == -1)
        key("insertNewline:")
        precondition(actions.isEmpty && panel.isVisible)
        search("不存在")
        precondition(table.numberOfRows == 0)
        search("新建")
        precondition(table.numberOfRows == 1 && table.selectedRow == 0)
        key("insertNewline:")
        precondition(actions == [newTab] && !panel.isVisible)
        _ = open()
        key("cancelOperation:")
        precondition(!panel.isVisible && actions == [newTab])
        print("PASS: bilingual palette, mixed search, disabled commands, Return and Escape")
    }
}
