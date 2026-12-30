import AppKit
import Observation
import SwiftUI

/// What macOS lets Placy do right now, for the settings and the tutorial to show.
@MainActor
@Observable
final class Permissions {
    enum Windows { case everyApp, someApps, missing }
    enum Trackpad { case allowed, covered, missing }

    private(set) var windows = Windows.everyApp
    private(set) var trackpad = Trackpad.allowed

    @ObservationIgnored private let triggers: Triggers
    @ObservationIgnored private var watching: Task<Void, Never>?

    init(triggers: Triggers) {
        self.triggers = triggers
    }

    func refresh() {
        let everyApp = Access.isAllowed()
        let windows: Windows = everyApp ? .everyApp : Access.isPartial ? .someApps : .missing
        let trackpad: Trackpad =
            Access.isTrackpadAllowed ? .allowed : everyApp && !triggers.trackpadNeedsAccess ? .covered : .missing
        if windows != self.windows { self.windows = windows }
        if trackpad != self.trackpad { self.trackpad = trackpad }
    }

    /// People allow Placy in System Settings with this window still open, so keep checking.
    func watch(_ window: NSWindow) {
        watching?.cancel()
        refresh()
        watching = Task { [weak self, weak window] in
            while (try? await Task.sleep(for: .seconds(1))) != nil, let self, window?.isVisible == true {
                refresh()
            }
        }
    }
}

/// One thing macOS has to allow: what it's for, where to find it and whether it's on.
struct PermissionRow: View {
    let title: String
    let detail: String
    /// What's allowed so far.
    let status: String?
    /// Nil once there's nothing left to allow.
    let open: (() -> Void)?

    var body: some View {
        LabeledContent {
            VStack(alignment: .trailing) {
                if let status {
                    Label(status, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                if let open { Button("Open System Settings…", action: open) }
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }
}

struct WindowPermission: View {
    let permissions: Permissions
    @Bindable var settings: Settings

    var body: some View {
        PermissionRow(title: "Move windows", detail: detail, status: status, open: open)
        if permissions.windows == .someApps { Hint(Access.everyAppHint) }
        if Access.canAskPerApp, permissions.windows == .missing {
            Hint(
                "If Placy isn’t in the list, click + and choose it. Then click Choose Apps and add the ones you want to place windows from, or allow every app at once."
            )
            Hint(
                "For every app, macOS has you confirm a list that includes “Monitor Everything You Do” and enter your password. The list is the same for every app that asks. Placy uses this access to move windows, and to notice the mouse button or trackpad tap you choose."
            )
            Toggle(isOn: $settings.asksPerApp) {
                Text("Ask for each app")
                Text("Placy only asks for the app you point at, and never for every app at once.")
            }
        }
    }

    private var open: (() -> Void)? {
        guard permissions.windows != .everyApp else { return nil }
        return { Access.openSettings(asksPerApp: settings.asksPerApp) }
    }

    private var status: String? {
        switch permissions.windows {
        case .everyApp: "Allowed"
        case .someApps: "Some apps"
        case .missing: nil
        }
    }

    private var detail: String {
        switch permissions.windows {
        case .everyApp: "Placy can place windows from every app."
        case .someApps: "Placy can place windows from the apps you chose. To add one, click ⓘ next to Placy."
        case .missing: "Allow Placy in Privacy & Security → \(Access.page). Nothing works without it."
        }
    }
}

struct TrackpadPermission: View {
    let permissions: Permissions

    var body: some View {
        let isAllowed = permissions.trackpad == .allowed
        PermissionRow(
            title: "See the trackpad", detail: detail, status: isAllowed ? "Allowed" : nil,
            open: isAllowed ? nil : { Access.openTrackpadSettings() })
        if permissions.trackpad == .missing {
            Hint(
                "If Placy isn’t in the list, click + and choose it. macOS describes this as watching your keyboard, but Placy only looks at touches and mouse clicks. If you’ve already allowed it, quit Placy and open it again."
            )
        }
    }

    private var detail: String {
        switch permissions.trackpad {
        case .allowed: "Placy can notice the tap over any app."
        case .covered:
            "Access to every app should cover this. If a tap does nothing, also turn on Placy in Privacy & Security → \(Access.trackpadPage)."
        case .missing:
            "The trackpad has its own permission. Turn on Placy in Privacy & Security → \(Access.trackpadPage)."
        }
    }
}
