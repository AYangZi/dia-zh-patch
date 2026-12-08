import AppKit

struct PaletteEntry {
    let command: MenuCommand
    let groupTitle: String
    let liveLabel: String
    let enabled: Bool

    static func filter(_ entries: [Self], by query: String) -> [Self] {
        func norm(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                          locale: Locale(identifier: "en_US_POSIX"))
        }
        let text = norm(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return entries }
        let terms = text.split(whereSeparator: \.isWhitespace).map(String.init)
        return entries.enumerated().compactMap { (index, entry) -> (Int, Int, Self)? in
            let titles = [entry.command.title, entry.command.key, entry.liveLabel].map(norm)
            let values = titles + [norm(entry.command.group), norm(entry.groupTitle)]
            guard terms.allSatisfy({ term in values.contains { $0.contains(term) } }) else { return nil }
            let score = titles.contains(text) ? 0 : titles.contains(where: { $0.hasPrefix(text) }) ? 1 : 2
            return (score, index, entry)
        }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { $0.2 }
    }
}

private final class PalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class ResultTable: NSTableView {
    var submit: (() -> Void)?
    var dismiss: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: submit?()
        case 53: dismiss?()
        default: super.keyDown(with: event)
        }
    }
}

@MainActor
final class CommandPalette: NSObject, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private let panel = PalettePanel(contentRect: NSRect(x: 0, y: 0, width: 510, height: 350),
                                styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: false)
    private let search = NSSearchField()
    private let table = ResultTable()
    private let hint = NSTextField(labelWithString: "")
    private var entries: [PaletteEntry] = []
    private var filtered: [PaletteEntry] = []
    private var choose: ((MenuCommand) -> Void)?

    override init() {
        super.init()
        panel.title = "搜索 Dia 命令"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.delegate = self
        guard let content = panel.contentView else { return }

        search.placeholderString = "搜索中文或英文命令"
        search.setAccessibilityLabel("搜索中文或英文命令")
        search.delegate = self
        table.headerView = nil
        table.rowHeight = 28
        table.intercellSpacing = NSSize(width: 0, height: 2)
        for (key, width) in [("title", 260), ("source", 206)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key))
            column.width = CGFloat(width)
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClick)
        table.submit = { [weak self] in guard let self else { return }; self.execute(self.table.selectedRow) }
        table.dismiss = { [weak self] in self?.panel.close() }
        table.setAccessibilityLabel("匹配的 Dia 命令")
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.documentView = table
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor
        for view in [search as NSView, scroll, hint] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            search.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            search.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: hint.topAnchor, constant: -6),
            hint.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            hint.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8)
        ])
        panel.center()
    }

    func show(entries: [PaletteEntry], choose: @escaping (MenuCommand) -> Void) {
        self.entries = entries
        self.choose = choose
        search.stringValue = ""
        reload()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
    }

    func windowWillClose(_ notification: Notification) { choose = nil; entries = []; filtered = [] }

    func controlTextDidChange(_ obj: Notification) { reload() }

    private func reload() {
        filtered = PaletteEntry.filter(entries, by: search.stringValue)
        table.reloadData()
        if let first = filtered.firstIndex(where: { $0.enabled }) {
            select(first)
        } else { table.deselectAll(nil) }
        hint.stringValue = filtered.isEmpty ? "没有匹配的命令，试试另一种说法" : "↑ ↓ 选择　↩ 执行　Esc 关闭"
    }

    private func select(_ index: Int) {
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { filtered.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filtered.indices.contains(row), let id = tableColumn?.identifier else { return nil }
        let entry = filtered[row]
        let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? NSTextField) ?? NSTextField(labelWithString: "")
        cell.identifier = id
        cell.lineBreakMode = .byTruncatingTail
        let primary = id.rawValue == "title"
        cell.stringValue = primary ? entry.command.title : (entry.liveLabel == entry.command.title ? entry.command.key : entry.liveLabel)
        cell.toolTip = entry.groupTitle
        cell.textColor = entry.enabled ? (primary ? .labelColor : .secondaryLabelColor) : .disabledControlTextColor
        return cell
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        filtered.indices.contains(row) && filtered[row].enabled
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch NSStringFromSelector(selector) {
        case "cancelOperation:": panel.close()
        case "insertNewline:": execute(table.selectedRow)
        case "moveDown:", "moveUp:":
            let down = NSStringFromSelector(selector) == "moveDown:"
            let rows = filtered.indices.filter { filtered[$0].enabled }
            let pos = down ? rows.first(where: { $0 > table.selectedRow }) : rows.last(where: { $0 < table.selectedRow })
            if let pos { select(pos) }
        default: return false
        }
        return true
    }

    @objc private func doubleClick() { execute(table.clickedRow) }
    private func execute(_ row: Int) {
        guard filtered.indices.contains(row), filtered[row].enabled, let choose else { return }
        let command = filtered[row].command
        panel.close()
        choose(command)
    }
}
