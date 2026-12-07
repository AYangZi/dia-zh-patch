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
let mode = CommandLine.arguments[2]
func target() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: "company.thebrowser.dia").first {
        $0.bundleURL?.resolvingSymlinksInPath().path == bundle.path
    }
}
for _ in 0..<50 {
    if target() != nil { break }
    Thread.sleep(forTimeInterval: 0.2)
}
guard let app = target() else { fail("The requested Dia.app is not running") }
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
func containsDocument(_ root: AXUIElement, _ marker: String) -> Bool {
    var queue: [(AXUIElement, Bool)] = [(root, false)]
    var seen = Set<CFHashCode>()
    var index = 0
    while index < queue.count && index < 650 {
        let (node, wasWeb) = queue[index]
        index += 1
        guard seen.insert(CFHash(node)).inserted else { continue }
        let role = value(node, kAXRoleAttribute) as? String ?? ""
        let web = wasWeb || role == "AXWebArea"
        if web {
            for key in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute] {
                if let label = value(node, key) as? String, label.contains(marker) { return true }
            }
        }
        if role != kAXMenuBarRole && role != kAXMenuRole {
            queue.append(contentsOf: items(node, kAXChildrenAttribute).map { ($0, web) })
        }
    }
    return false
}
func showsPage(_ marker: String) -> Bool {
    items(ui, kAXWindowsAttribute).contains { win in
        (value(win, kAXTitleAttribute) as? String ?? "").contains(marker) || containsDocument(win, marker)
    }
}
func menuTitles() -> [String] {
    guard let menu = value(ui, kAXMenuBarAttribute), CFGetTypeID(menu) == AXUIElementGetTypeID() else { return [] }
    return items(menu as! AXUIElement, kAXChildrenAttribute).compactMap { value($0, kAXTitleAttribute) as? String }
}
for _ in 0..<80 {
    if !menuTitles().isEmpty { break }
    Thread.sleep(forTimeInterval: 0.25)
}
let titles = menuTitles()
print("Observed menu headings (\(mode)): \(titles)")
if mode != "original" {
    guard titles.contains("文件") && titles.contains("编辑") else {
        print("Process still running: \(!app.isTerminated); matching browser windows: \(items(ui, kAXWindowsAttribute).count)")
        fail("Expected Chinese menu headings were not visible")
    }
}
if mode == "menu" { print("PASS: visible Chinese main menu"); exit(0) }
for _ in 0..<40 {
    if showsPage("DiaLocaleSmoke921") { break }
    Thread.sleep(forTimeInterval: 0.5)
}
guard showsPage("DiaLocaleSmoke921") else {
    // Only the fresh hosted profile is inspected. This identifies onboarding versus missing AX content.
    let windows = items(ui, kAXWindowsAttribute)
    print("Observed window titles: \(windows.map { value($0, kAXTitleAttribute) as? String ?? "" })")
    var queue = windows
    var labels: [String] = []
    var i = 0
    while i < queue.count && i < 120 && labels.count < 35 {
        let node = queue[i]; i += 1
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
            if let label = value(node, key) as? String, !label.isEmpty {
                labels.append(String(label.prefix(70))); break
            }
        }
        queue.append(contentsOf: items(node, kAXChildrenAttribute))
    }
    print("Visible accessibility labels: \(labels)")
    fail("No test document observed in the browser")
}
if mode == "original" { print("PASS: unmodified Dia opened the local HTTP page"); exit(0) }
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
