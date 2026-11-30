// UI acceptance for the installed release, on the disposable macOS runner.
import AppKit
import ApplicationServices

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func attribute(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success ? value : nil
}

func children(_ item: AXUIElement) -> [AXUIElement] {
    attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
}

func wait<T>(_ label: String, _ probe: () -> T?) throws -> T {
    let end = Date().addingTimeInterval(12)
    repeat {
        if let value = probe() { return value }
        Thread.sleep(forTimeInterval: 0.15)
    } while Date() < end
    throw Failure("Timed out waiting for " + label)
}

func app() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: "local.goldbar").first
}

func statusItem() -> AXUIElement? {
    guard let pid = app()?.processIdentifier else { return nil }
    let root = AXUIElementCreateApplication(pid)
    for key in [kAXExtrasMenuBarAttribute, kAXMenuBarAttribute] {
        guard let bar = attribute(root, key), CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
        if let button = children(bar as! AXUIElement).first { return button }
    }
    return nil
}

func menuItems() -> [String: AXUIElement] {
    guard let button = statusItem() else { return [:] }
    var result = [String: AXUIElement]()
    for menu in children(button) {
        for item in children(menu) {
            if let title = attribute(item, kAXTitleAttribute) as? String {
                result[title] = item
            }
        }
    }
    return result
}

func press(_ item: AXUIElement, _ label: String) throws {
    let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
    if result != .success { throw Failure("AXPress \(label): \(result.rawValue)") }
}

let toggle = "登录时启动"

func openMenu(_ step: String) throws -> [String: AXUIElement] {
    let button = try wait(step + " status item", statusItem)
    try press(button, "status item")
    return try wait(step + " menu") {
        let items = menuItems()
        return items[toggle] == nil ? nil : items
    }
}

func select(_ items: [String: AXUIElement], _ label: String) throws {
    guard let item = items[label] else { throw Failure("Missing " + label) }
    try press(item, label)
    _ = try wait(label + " menu dismissal") { menuItems()[toggle] == nil ? true : nil }
}

func checkedMenu(_ expected: Bool, _ step: String, allowPending: Bool = false) throws -> [String: AXUIElement] {
    let items = try openMenu(step)
    let item = items[toggle]!
    let mark = attribute(item, kAXMenuItemMarkCharAttribute) as? String ?? ""
    let pending = items.keys.contains { $0.contains("待批准") }
    let enabled = !mark.isEmpty && !pending
    let validState = (allowPending || !pending) && enabled == expected
    if !validState || items.keys.contains(where: { $0.contains("设置失败") }) {
        throw Failure("\(step): mark=\(mark), items=\(items.keys.sorted())")
    }
    print("Verified \(step), mark=\(mark), pending=\(pending)")
    return items
}

func runTool(_ path: String, _ arguments: [String]) throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = arguments
    try p.run()
    p.waitUntilExit()
    if p.terminationStatus != 0 { throw Failure(path + " failed") }
}

do {
    var menu = try checkedMenu(false, "first launch")
    try select(menu, toggle)
    menu = try checkedMenu(true, "enabled")
    try select(menu, "退出")
    _ = try wait("app termination") { app() == nil ? true : nil }
    try runTool("/usr/bin/open", ["/Applications/GoldBar.app"])
    menu = try checkedMenu(true, "after relaunch")
    try select(menu, toggle)
    menu = try checkedMenu(false, "disabled")
    try select(menu, toggle)
    try runTool("/usr/bin/osascript", ["-e", """
        tell application "System Events" to delete (first login item whose path is "/Applications/GoldBar.app")
        """])
    menu = try checkedMenu(false, "external removal", allowPending: true)
    try select(menu, "退出")
} catch {
    fputs("Mac login acceptance failed: \(error)\n", stderr)
    exit(1)
}
