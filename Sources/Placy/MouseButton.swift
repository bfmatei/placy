import AppKit

struct ButtonCombo: Codable, Hashable {
    /// macOS counts from zero, so 2 is the middle button.
    let button: Int
    let modifiers: Modifiers

    var name: String {
        let button = button == 2 ? "Middle button" : "Button \(button + 1)"
        return modifiers.symbols.isEmpty ? button : "\(modifiers.symbols) \(button)"
    }
}

/// Takes over a middle, side or other extra button. Left and right clicks never pass through Placy.
@MainActor
final class MouseButton {
    private var tap: EventTap?
    private var held = false
    var combo: ButtonCombo?
    var onPress: (() -> Void)?
    var isRunning: Bool { tap != nil }

    /// Returns false without permission to control every app.
    func start(_ combo: ButtonCombo) -> Bool {
        stop()
        self.combo = combo
        let types = [CGEventType.otherMouseDown, .otherMouseUp].reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        tap = EventTap(types, active: true) { [weak self] type, event in
            self?.receive(
                type, button: Int(event.getIntegerValueField(.mouseEventButtonNumber)),
                modifiers: Modifiers(NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue)))) ?? false
        }
        return isRunning
    }

    /// Returns true to keep the click from the app under the pointer.
    func receive(_ type: CGEventType, button: Int, modifiers: Modifiers) -> Bool {
        guard let combo, button == combo.button else { return false }
        guard type == .otherMouseDown else {
            // Placy took the press, so it takes the release even if the modifiers are up by now.
            defer { held = false }
            return held
        }
        guard modifiers == combo.modifiers else { return false }
        held = true
        // Finding a window can take a moment, and every click waits for this tap to answer.
        DispatchQueue.main.async { [weak self] in self?.onPress?() }
        return true
    }

    func stop() {
        tap?.stop()
        tap = nil
        held = false
    }
}
