import AppKit
import ApplicationServices
import Foundation

@main
struct ProbeCompanion {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw DiaMenuError.noBrowser }
        let url = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
        let resources = Bundle(url: url)?.resourceURL
        guard let resources else { throw CocoaError(.fileReadNoSuchFile) }
        guard AXIsProcessTrusted() else { throw DiaMenuError.permission }
        let menus = LiveDiaMenus(rules: try MenuRules(directory: resources))
        // Compare outcome on the unmodified, unsigned-in official app.
        var examined: DiaTarget?
        var about: LiveDiaMenus.Visible?
        for _ in 0..<40 {
            if let target = DiaTarget.current(),
               let entries = try? menus.visible(target),
               let command = entries.first(where: { $0.command.key == "About Dia" && $0.enabled }) {
                examined = target
                about = command
                break
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard let target = examined, let about,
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
        try menus.perform(target, command: about.command)
        for _ in 0..<40 {
            if windowCount() > before {
                print("PASS: matched the Chinese companion label and opened About Dia in the official browser")
                return
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        throw DiaMenuError.changed
    }
}
