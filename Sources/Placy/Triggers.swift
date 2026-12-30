import AppKit
import Carbon.HIToolbox
import Observation
import PlacyCore

/// Everything that opens the grid: a keyboard shortcut, a mouse button and a trackpad tap.
/// The buttons under the grid can have shortcuts of their own, which place a window right away.
@MainActor
@Observable
final class Triggers {
    enum Recording: Hashable {
        case shortcut, mouseButton
        case button(GridButton.ID)
    }

    /// Why a shortcut doesn't work.
    private(set) var problems: [Recording: String] = [:]
    private(set) var mouseNeedsAccess = false
    private(set) var trackpadNeedsAccess = false
    /// Fingers on the trackpad right now, so people can check it in Settings.
    private(set) var fingers = 0
    private(set) var recording: Recording?

    @ObservationIgnored var onOpen: (() -> Void)?
    @ObservationIgnored var onPlace: ((GridButton) -> Void)?
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let shortcuts = Shortcuts()
    /// What each registered shortcut is for. Its number is the position, starting with 1.
    @ObservationIgnored private var uses: [Recording] = []
    @ObservationIgnored private let mouse = MouseButton()
    @ObservationIgnored private let trackpad = Trackpad()
    @ObservationIgnored private var recorder: Any?

    init(settings: Settings) {
        self.settings = settings
        shortcuts.onPress = { [weak self] in self?.press($0) }
        mouse.onPress = { [weak self] in self?.onOpen?() }
        trackpad.onTap = { [weak self] in self?.onOpen?() }
        trackpad.onFingers = { [weak self] in self?.fingers = $0 }
        settings.triggersChanged = { [weak self] in self?.restart() }
    }

    func restart() {
        stopAll()
        guard recording == nil else { return }
        registerShortcuts()
        mouseNeedsAccess = false
        trackpadNeedsAccess = false
        startTaps(infront: NSWorkspace.shared.frontmostApplication)
    }

    private func registerShortcuts() {
        problems = [:]
        uses = []
        var registered: [(combo: KeyCombo, name: String)] = []
        func register(_ combo: KeyCombo?, for use: Recording, _ name: String) {
            guard let combo else { return }
            // Carbon reports both with the same error.
            if let other = registered.first(where: { $0.combo.isSame(as: combo) }) {
                problems[use] = "Placy already uses this shortcut for \(other.name)."
            } else if shortcuts.register(combo, id: UInt32(uses.count + 1)) {
                uses.append(use)
                registered.append((combo, name))
            } else {
                problems[use] = "Another app already uses this shortcut."
            }
        }
        register(settings.shortcut, for: .shortcut, "the grid")
        for button in settings.buttons {
            register(settings.buttonShortcuts[button.id], for: .button(button.id), "“\(button.title)”")
        }
    }

    private func press(_ number: UInt32) {
        let index = Int(number) - 1
        guard uses.indices.contains(index) else { return }
        switch uses[index] {
        case .shortcut: onOpen?()
        case .mouseButton: break
        case .button(let id):
            if let button = settings.buttons.first(where: { $0.id == id }) { onPlace?(button) }
        }
    }

    /// People have seen all input freeze after taking back an app's permission while it had an active tap.
    /// Permissions change in System Settings, so Placy has no taps while that's in front.
    func startTaps(infront app: NSRunningApplication?) {
        guard app?.bundleIdentifier != "com.apple.systempreferences" else {
            mouse.stop()
            trackpad.stop()
            return
        }
        guard recording == nil else { return }
        if let button = settings.mouseButton, !mouse.isRunning {
            mouseNeedsAccess = !(Access.isAllowed() && mouse.start(button))
        }
        if let fingers = settings.tapFingers, !trackpad.isRunning {
            trackpadNeedsAccess = !trackpad.start(fingers: fingers)
        }
    }

    private func stopAll() {
        shortcuts.unregister()
        mouse.stop()
        trackpad.stop()
    }

    func stop() {
        record(nil)
        stopAll()
        shortcuts.stop()
    }

    // MARK: Recording

    /// Triggers pause while recording. Otherwise the current shortcut would open the grid.
    func record(_ next: Recording?) {
        guard recording != next else { return }
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
        recording = next
        restart()
        guard next != nil else { return }
        recorder = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .otherMouseDown]) { [weak self] event in
            self?.receive(event)
            return nil
        }
    }

    /// Ignores anything that can't be a shortcut, so people can simply try again.
    func receive(_ event: NSEvent) {
        if event.type == .keyDown, Int(event.keyCode) == kVK_Escape {
            record(nil)
        } else if recording == .mouseButton {
            guard event.type == .otherMouseDown else { return }
            record(nil)
            settings.mouseButton = ButtonCombo(
                button: event.buttonNumber, modifiers: Modifiers(event.modifierFlags))
        } else if let use = recording, event.type == .keyDown, let combo = KeyCombo(event) {
            record(nil)
            if case .button(let id) = use {
                settings.buttonShortcuts[id] = combo
            } else {
                settings.shortcut = combo
            }
        }
    }
}
