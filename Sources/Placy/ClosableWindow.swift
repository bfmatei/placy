import AppKit
import SwiftUI

/// A regular window with a SwiftUI view, for the settings and the tutorial.
final class ClosableWindow: NSWindow {
    static func make(
        _ title: String, size: CGSize, isResizable: Bool = false, view: some View
    ) -> ClosableWindow {
        let window = ClosableWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = isResizable ? [.titled, .closable, .resizable] : [.titled, .closable]
        window.setContentSize(size)
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    func show() {
        makeKeyAndOrderFront(nil)
        // macOS can turn down a menu bar app's request to come forward. The window should show either way.
        orderFrontRegardless()
        NSApp.activate()
    }

    /// Menu bar apps have no Window menu to provide ⌘W.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
            event.charactersIgnoringModifiers == "w"
        else { return super.performKeyEquivalent(with: event) }
        performClose(nil)
        return true
    }
}
