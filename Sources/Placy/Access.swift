import AppKit
import ApplicationServices

/// Moving windows needs permission from macOS. Since 27.3 it can cover every app or just some of them.
/// The trackpad gesture needs a second one, because Placy has to notice it over other apps.
@MainActor
enum Access {
    static let canAskPerApp = if #available(macOS 27.3, *) { true } else { false }

    /// Apple has renamed this page twice.
    static let page =
        if #available(macOS 27.3, *) {
            "System & App Protection Override"
        } else if #available(macOS 27, *) {
            "Device Control and Data Access"
        } else {
            "Accessibility"
        }

    static let trackpadPage = "Input Monitoring"

    /// True if Placy can control `app`, or every app when it's nil. With `prompt`, macOS asks for what's missing.
    static func isAllowed(_ app: String? = nil, prompt: Bool = false) -> Bool {
        // The SDK declares the first key as a mutable global, and only has the second since 27.3.
        var options: [String: Any] = ["AXTrustedCheckOptionPrompt": prompt]
        if canAskPerApp { options["AXTrustedCheckOptionTargetBundleIdentifier"] = app ?? "*" }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// Someone who only allowed some apps gets to add another, not to start over.
    static var isPartial: Bool { canAskPerApp && AXIsProcessTrusted() && !isAllowed() }

    /// Going from some apps to all of them takes a fresh start in the list.
    static let everyAppHint =
        "To cover every app, remove Placy from the list with −, add it again with + and choose Override System Protections."

    /// Before macOS 27.3, asking first puts Placy on the page's list. Developers report that people
    /// have to add it there themselves since then.
    static func openSettings(asksPerApp: Bool) {
        // Don't ask for every app if people want to choose.
        if !canAskPerApp || (!asksPerApp && !isPartial) { _ = isAllowed(prompt: true) }
        openWindowPage()
    }

    /// For when Placy has already asked.
    static func openWindowPage() {
        // Still the right link after both renames.
        openPage("Privacy_Accessibility")
    }

    /// macOS may not update this until Placy starts again.
    static var isTrackpadAllowed: Bool { CGPreflightListenEventAccess() }

    /// macOS asks at most once, and developers report that 27.3 doesn't ask at all, so open the page too.
    static func openTrackpadSettings() {
        CGRequestListenEventAccess()
        openPage("Privacy_ListenEvent")
    }

    private static func openPage(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
