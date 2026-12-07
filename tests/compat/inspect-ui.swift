import AppKit
import ApplicationServices
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
func value(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(item, key as CFString, &result) == .success else { return nil }
    return result
}
func items(_ node: AXUIElement, _ key: String) -> [AXUIElement] {
    value(node, key) as? [AXUIElement] ?? []
}
let bundle = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "company.thebrowser.dia").first(where: {
    $0.bundleURL?.resolvingSymlinksInPath().path == bundle.path
}) else { fail("The requested Dia.app is not running") }
if CommandLine.arguments[2] == "quit" {
    guard app.terminate() else { fail("Dia refused normal quit") }
    for _ in 0..<120 {
        if app.isTerminated { exit(0) }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
    }
    fail("Dia did not quit")
}
guard AXIsProcessTrusted() else { fail("A desktop with Accessibility access is required to attest UI behavior") }
let ui = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(ui, 3)
func hasTestPage() -> Bool {
    items(ui, kAXWindowsAttribute).contains { (value($0, kAXTitleAttribute) as? String ?? "").contains("DiaLocaleSmoke921") }
}
for _ in 0..<60 {
    if hasTestPage() { break }
    Thread.sleep(forTimeInterval: 0.5)
}
guard hasTestPage() else { fail("The local test page did not appear in the Dia window") }
guard let rawMenu = value(ui, kAXMenuBarAttribute), CFGetTypeID(rawMenu) == AXUIElementGetTypeID() else { fail("No accessible menu bar") }
let titles = items(rawMenu as! AXUIElement, kAXChildrenAttribute).compactMap { value($0, kAXTitleAttribute) as? String }
guard titles.contains("文件") && titles.contains("编辑") else { fail("Expected Chinese menu headings were not visible") }
print("PASS: official local page opened and the running Dia menu shows 文件 and 编辑")
