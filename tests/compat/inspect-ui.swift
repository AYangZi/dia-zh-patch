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
func showsPage(_ marker: String) -> Bool {
    items(ui, kAXWindowsAttribute).contains { (value($0, kAXTitleAttribute) as? String ?? "").contains(marker) }
}
for _ in 0..<60 {
    if showsPage("DiaLocaleSmoke921") { break }
    Thread.sleep(forTimeInterval: 0.5)
}
guard showsPage("DiaLocaleSmoke921") else { fail("The local test page did not appear in the Dia window") }
guard let rawMenu = value(ui, kAXMenuBarAttribute), CFGetTypeID(rawMenu) == AXUIElementGetTypeID() else { fail("No accessible menu bar") }
let titles = items(rawMenu as! AXUIElement, kAXChildrenAttribute).compactMap { value($0, kAXTitleAttribute) as? String }
guard titles.contains("文件") && titles.contains("编辑") else { fail("Expected Chinese menu headings were not visible") }
// Exercise the context menu and tab switch that had previously stalled the main thread.
func key(_ code: CGKeyCode, flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.postToPid(app.processIdentifier)
    }
}
guard let window = items(ui, kAXWindowsAttribute).first,
      let rawPosition = value(window, kAXPositionAttribute),
      let rawSize = value(window, kAXSizeAttribute),
      CFGetTypeID(rawPosition) == AXValueGetTypeID(),
      CFGetTypeID(rawSize) == AXValueGetTypeID() else { fail("Missing browser window geometry") }
var origin = CGPoint.zero
var size = CGSize.zero
guard AXValueGetValue(rawPosition as! AXValue, .cgPoint, &origin),
      AXValueGetValue(rawSize as! AXValue, .cgSize, &size) else { fail("Invalid window geometry") }
let middle = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
for kind in [CGEventType.rightMouseDown, .rightMouseUp] {
    CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: middle, mouseButton: .right)?.postToPid(app.processIdentifier)
}
var opened = false
for _ in 0..<30 {
    var hit: AXUIElement?
    if AXUIElementCopyElementAtPosition(ui, Float(middle.x + 15), Float(middle.y + 12), &hit) == .success,
       let hit = hit, let role = value(hit, kAXRoleAttribute) as? String,
       [kAXMenuItemRole as String, kAXMenuRole as String].contains(role) { opened = true; break }
    Thread.sleep(forTimeInterval: 0.1)
}
guard opened else { fail("Could not observe the open context menu") }
key(53) // Escape
key(17, flags: .maskCommand) // Command-T
for _ in 0..<30 {
    if !showsPage("DiaLocaleSmoke921") { break }
    Thread.sleep(forTimeInterval: 0.2)
}
guard !showsPage("DiaLocaleSmoke921") else { fail("New tab did not become active after Escape") }
key(48, flags: [.maskControl, .maskShift]) // previous tab
for _ in 0..<30 {
    if showsPage("DiaLocaleSmoke921") { break }
    Thread.sleep(forTimeInterval: 0.2)
}
guard showsPage("DiaLocaleSmoke921") else { fail("Tab switch did not return to the local page") }
print("PASS: Chinese menus, page display, context menu, Escape and tab switch")
