// Lists the running Slots app's windows as the window server sees them: name, bounds in
// CGEvent coordinates, layer, and whether each is on screen. Needs no Accessibility.
// Run: swift scripts/probes/windows.swift
import CoreGraphics
import Foundation

let info = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for w in info where (w[kCGWindowOwnerName as String] as? String) == "Slots" {
    let name = w[kCGWindowName as String] as? String ?? "-"
    let layer = w[kCGWindowLayer as String] ?? "-"
    let onScreen = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
    print("name=\(name) bounds=\(w[kCGWindowBounds as String] ?? "-") layer=\(layer) onScreen=\(onScreen)")
}
