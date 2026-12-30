import AppKit
import PlacyCore

enum WindowError: String, Error {
    case unavailable = "Point at a window to place it."
    case locked = "This window can’t be moved or resized."
    case fullScreen = "Exit full screen to place this window."
    case failed = "The window didn’t accept the new position."
}

/// Keep the specific AX window for the entire gesture, even if the pointer
/// crosses another app or the grid becomes the key window.
struct WindowTarget: Equatable {
    let window: AXUIElement

    var frame: CGRect? { window.visibleFrame }

    @MainActor
    static func capture(at point: CGPoint, on desktop: Desktop) throws(WindowError) -> Self {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.4)
        let lookup = WindowLookup<AXUIElement>(
            visibleWindow: { VisibleWindow.at($0, on: desktop) },
            appWindows: { pid in
                let app = AXUIElementCreateApplication(pid)
                guard let windows = app.attribute(kAXWindowsAttribute) as? [AXUIElement] else { return [] }
                return windows.compactMap { window in
                    guard let frame = window.visibleFrame else { return nil }
                    return (window, frame)
                }
            },
            hitTest: { accessibilityWindow(at: $0, system: system) })

        guard let window = lookup.window(at: point) else { throw .unavailable }
        if window.attribute("AXFullScreen") as? Bool == true { throw .fullScreen }
        guard window.canSet(kAXPositionAttribute), window.canSet(kAXSizeAttribute) else { throw .locked }
        return WindowTarget(window: window)
    }

    private static func accessibilityWindow(at point: CGPoint, system: AXUIElement) -> AXUIElement? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
            var element = hit
        else { return nil }

        // A web view may have many nested groups. Stop at the root or a
        // repeated element instead of rejecting a valid window at a fixed depth.
        var visited = Set<AXUIElement>()
        while visited.insert(element).inserted {
            if element.attribute(kAXRoleAttribute) as? String == kAXWindowRole { return element }
            guard
                let next = element.relatedElement(kAXWindowAttribute)
                    ?? element.relatedElement(kAXTopLevelUIElementAttribute)
                    ?? element.relatedElement(kAXParentAttribute)
            else { break }
            element = next
        }
        return nil
    }

    func place(_ placement: Placement, in area: CGRect, gap: CGFloat) throws(WindowError) {
        let frame = placement.frame(in: area, gap: gap)
        let old = window.size
        try withoutAnimation { () throws(WindowError) in
            try set(frame)
            let deadline = ContinuousClock.now + .milliseconds(150)
            let actual = Placement.settledSize(from: old, to: frame.size) {
                window.size
            } wait: {
                usleep(10_000)
                return ContinuousClock.now < deadline
            }
            guard let actual, actual != frame.size else { return }
            let origin = placement.origin(for: actual, in: area, gap: gap)
            if origin != frame.origin { try set(origin) }
        }
    }

    func move(to frame: CGRect) throws(WindowError) {
        try withoutAnimation { () throws(WindowError) in try set(frame) }
    }

    /// Assistive apps can turn this on for other apps, and some of those then animate their windows.
    /// They'd report sizes from halfway through.
    private func withoutAnimation(_ change: () throws(WindowError) -> Void) throws(WindowError) {
        let key = "AXEnhancedUserInterface"
        guard let pid = window.owner else { return try change() }
        let app = AXUIElementCreateApplication(pid)
        guard app.attribute(key) as? Bool == true else { return try change() }
        AXUIElementSetAttributeValue(app, key as CFString, kCFBooleanFalse)
        defer { AXUIElementSetAttributeValue(app, key as CFString, kCFBooleanTrue) }
        try change()
    }

    /// Clicking a window brings it to the front, so placing one does too.
    func bringToFront() {
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        // First, so the window is already on top when its app comes forward.
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        guard let app = window.owner.flatMap(NSRunningApplication.init(processIdentifier:)), !app.isActive
        else { return }
        app.activate()
    }

    private func set(_ frame: CGRect) throws(WindowError) {
        var size = frame.size
        guard let newSize = AXValueCreate(.cgSize, &size) else { throw .failed }

        // Shrink before moving so the far edge can reach the Dock. Reapply the
        // size after moving for windows constrained by their previous location.
        let sizeKey = kAXSizeAttribute as CFString
        AXUIElementSetAttributeValue(window, sizeKey, newSize)
        try set(frame.origin)
        guard AXUIElementSetAttributeValue(window, sizeKey, newSize) == .success else { throw .failed }
    }

    private func set(_ origin: CGPoint) throws(WindowError) {
        var position = origin
        guard let value = AXValueCreate(.cgPoint, &position),
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
        else { throw .failed }
    }
}

extension AXUIElement {
    fileprivate func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }

    fileprivate func relatedElement(_ name: String) -> AXUIElement? {
        guard let value = attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID(), !CFEqual(value, self)
        else { return nil }
        return (value as! AXUIElement)
    }

    /// Fetch all geometry in one round trip per window, without reading any page content or titles.
    fileprivate var visibleFrame: CGRect? {
        let names = [kAXPositionAttribute, kAXSizeAttribute, kAXMinimizedAttribute] as CFArray
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(self, names, [], &result) == .success,
            let result
        else { return nil }
        return Self.visibleFrame(from: result as [AnyObject])
    }

    static func visibleFrame(from values: [AnyObject]) -> CGRect? {
        guard values.count == 3, values[2] as? Bool != true,
            CFGetTypeID(values[0]) == AXValueGetTypeID(), CFGetTypeID(values[1]) == AXValueGetTypeID()
        else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(values[0] as! AXValue, .cgPoint, &position),
            AXValueGetValue(values[1] as! AXValue, .cgSize, &size), size.width > 0, size.height > 0
        else { return nil }
        return CGRect(origin: position, size: size)
    }

    fileprivate var owner: pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(self, &pid) == .success ? pid : nil
    }

    fileprivate var size: CGSize? {
        guard let raw = attribute(kAXSizeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(raw as! AXValue, .cgSize, &size), size.width > 0, size.height > 0 else { return nil }
        return size
    }

    fileprivate func canSet(_ name: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(self, name as CFString, &settable) == .success && settable.boolValue
    }
}
