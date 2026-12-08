import AppKit
import ApplicationServices
import Foundation

@main
struct ProbeCompanion {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.count == 6 else { throw DiaMenuError.noBrowser }
        let url = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
        let expected = URL(fileURLWithPath: CommandLine.arguments[2]).resolvingSymlinksInPath()
        let version = "\(CommandLine.arguments[3])（\(CommandLine.arguments[4])）"
        let resources = Bundle(url: url)?.resourceURL
        guard let resources else { throw CocoaError(.fileReadNoSuchFile) }
        guard AXIsProcessTrusted() else { throw DiaMenuError.permission }
        let menus = LiveDiaMenus(rules: try MenuRules(directory: resources))
        // Compare outcome on the unmodified, unsigned-in official app.
        var examined: DiaTarget?
        var about: LiveDiaMenus.Visible?
        var observed: LiveDiaMenus.Snapshot?
        for _ in 0..<40 {
            if let target = DiaTarget.current(), target.bundle.path == expected.path,
               target.version == version,
               let snapshot = try? menus.snapshot(target, budget: 8),
               !snapshot.commands.isEmpty,
               let command = snapshot.commands.first(where: { $0.command.key == "About Dia" && $0.enabled }) {
                examined = target
                observed = snapshot
                about = command
                break
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard let target = examined, let about, let observed,
              about.command.title == "关于 Dia" else { throw DiaMenuError.noCommands }
        func windowCount() -> Int {
            let ui = AXUIElementCreateApplication(target.pid)
            var count: CFIndex = 0
            guard AXUIElementGetAttributeValueCount(ui, kAXWindowsAttribute as CFString, &count) == .success
            else { return -1 }
            return count
        }
        let before = windowCount()
        guard before > 0 else { throw DiaMenuError.noCommands }
        let entries = observed.commands.map { PaletteEntry(command: $0.command, groupTitle: $0.command.group,
                                                            liveLabel: $0.label, enabled: $0.enabled) }
        guard let picked = PaletteEntry.filter(entries, by: "关于").first(where: { $0.enabled }),
              picked.command == about.command,
              PaletteEntry.filter(entries, by: "about dia").contains(where: { $0.command == picked.command }) else {
            throw DiaMenuError.noCommands
        }
        try menus.perform(target, command: picked.command)
        for _ in 0..<40 {
            if windowCount() > before {
                let rows = observed.commands.map { ["group": $0.command.group, "key": $0.command.key,
                                                    "title": $0.command.title, "label": $0.label] }
                let payload: [String: Any] = ["schema": 1, "version": CommandLine.arguments[3],
                    "build": CommandLine.arguments[4], "revision": menus.rules.catalogRevision,
                    "groups": observed.readGroups, "commands": rows]
                try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
                    .write(to: URL(fileURLWithPath: CommandLine.arguments[5]), options: .atomic)
                print("PASS: searched for About in Chinese and English and recorded known commands")
                print("PASS: matched the Chinese companion label and opened About Dia in official Dia \(version)")
                return
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        throw DiaMenuError.changed
    }
}
