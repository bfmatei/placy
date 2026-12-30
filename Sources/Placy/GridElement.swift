import AppKit

/// A cell, button or page mark for VoiceOver. The grid draws them all itself, so there are no views to find.
final class GridElement: NSAccessibilityElement {
    private weak var grid: GridView?
    private let area: CGRect
    /// Nil if it does nothing for this window.
    private let press: (() -> Void)?

    init(_ label: String, _ area: CGRect, in grid: GridView, press: (() -> Void)?) {
        self.grid = grid
        self.area = area
        self.press = press
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        setAccessibilityParent(grid)
        setAccessibilityEnabled(press != nil)
    }

    /// The grid moves with its window and scrolls in the settings, so this can't be a fixed spot.
    override func accessibilityFrame() -> NSRect {
        grid.map { NSAccessibility.screenRect(fromView: $0, rect: area) } ?? .zero
    }

    override func accessibilityPerformPress() -> Bool {
        press?()
        return press != nil
    }
}

/// Has VoiceOver say something that otherwise only shows on the screen.
@MainActor
func announce(_ text: String) {
    NSAccessibility.post(
        element: NSApplication.shared, notification: .announcementRequested,
        userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
}
