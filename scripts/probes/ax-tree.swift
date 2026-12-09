// Dumps the running Slots app's accessibility tree: role, title, description, value, and
// frame in CGEvent coordinates. Locate a chip or card here, then click or drag at its frame.
// Needs Accessibility for the terminal running it.
// Run: swift scripts/probes/ax-tree.swift
import AppKit
import ApplicationServices

func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}

func frame(_ e: AXUIElement) -> CGRect? {
    var point = CGPoint.zero, size = CGSize.zero
    guard let p = attr(e, kAXPositionAttribute), let s = attr(e, kAXSizeAttribute),
          AXValueGetValue(p as! AXValue, .cgPoint, &point),
          AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
    return CGRect(origin: point, size: size)
}

func describe(_ e: AXUIElement, depth: Int) {
    let role = attr(e, kAXRoleAttribute) as? String ?? "?"
    let title = attr(e, kAXTitleAttribute) as? String ?? ""
    let desc = attr(e, kAXDescriptionAttribute) as? String ?? ""
    let value = attr(e, kAXValueAttribute).map { "\($0)".prefix(30) } ?? ""
    let where_ = frame(e).map { "\($0)" } ?? "-"
    print(String(repeating: "  ", count: depth) + "\(role) title=\(title) desc=\(desc) value=\(value) frame=\(where_)")
    guard depth < 10, let children = attr(e, kAXChildrenAttribute) as? [AXUIElement] else { return }
    for child in children { describe(child, depth: depth + 1) }
}

guard let app = NSWorkspace.shared.runningApplications
    .first(where: { $0.bundleIdentifier == "io.github.vieitesss.Slots" }) else {
    print("Slots is not running"); exit(1)
}
print("trusted=\(AXIsProcessTrusted()) pid=\(app.processIdentifier)")
describe(AXUIElementCreateApplication(app.processIdentifier), depth: 0)
