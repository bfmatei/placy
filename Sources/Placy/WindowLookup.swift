import AppKit
import PlacyCore

/// WindowServer bounds and AX positions both start at the top left of the primary display.
struct VisibleWindow {
    let number: CGWindowID
    let owner: pid_t
    let frame: CGRect

    @MainActor
    static func at(_ point: CGPoint, on desktop: Desktop) -> Self? {
        // AppKit uses bottom-left coordinates and ignores windows that pass clicks through.
        let hit = NSWindow.windowNumber(at: desktop.flip(point), belowWindowWithWindowNumber: 0)
        guard let id = CGWindowID(exactly: hit), id != kCGNullWindowID,
            let list = CGWindowListCopyWindowInfo([.optionIncludingWindow, .excludeDesktopElements], id)
                as? [[String: Any]],
            let info = list.first(where: { $0[kCGWindowNumber as String] as? CGWindowID == id })
        else { return nil }
        return Self(info: info)
    }

    init?(info: [String: Any]) {
        guard let id = info[kCGWindowNumber as String] as? CGWindowID,
            let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid > 0,
            let bounds = info[kCGWindowBounds as String] as? NSDictionary,
            let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary), !rect.isEmpty
        else { return nil }
        number = id
        owner = pid
        frame = rect
    }

    // AX can return fractional edges where WindowServer rounded to whole points.
    func matches(_ other: CGRect) -> Bool { frame.isWithinAPoint(of: other) }
}

/// Keep window discovery separate from moving the resulting AX window.
struct WindowLookup<Window> {
    let visibleWindow: (CGPoint) -> VisibleWindow?
    let appWindows: (pid_t) -> [(window: Window, frame: CGRect)]
    let hitTest: (CGPoint) -> Window?

    func window(at point: CGPoint) -> Window? {
        guard let hit = visibleWindow(point), hit.frame.contains(point) else { return hitTest(point) }

        // Web content can belong to a renderer with no AX path to the host window.
        // Query only the owner of the actual window under the pointer.
        let matches = appWindows(hit.owner).filter { hit.matches($0.frame) }
        if matches.count == 1 { return matches[0].window }

        // Stacked windows can share bounds. Try the native toolbar, but only
        // if it is still exposed and belongs to the exact same window.
        let header = CGPoint(x: hit.frame.midX, y: hit.frame.minY + min(12, hit.frame.height / 2))
        if header != point, visibleWindow(header)?.number == hit.number, let window = hitTest(header) {
            return window
        }
        return hitTest(point)
    }
}
