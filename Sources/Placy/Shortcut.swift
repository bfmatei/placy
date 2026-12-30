import AppKit
import Carbon.HIToolbox

/// The modifier keys in a shortcut or a mouse click.
struct Modifiers: Codable, Hashable {
    private let flags: UInt

    init(_ flags: NSEvent.ModifierFlags) {
        self.flags = flags.intersection([.control, .option, .shift, .command]).rawValue
    }

    private var keys: [(symbol: String, carbon: Int)] {
        let flags = NSEvent.ModifierFlags(rawValue: flags)
        return [
            (NSEvent.ModifierFlags.control, "⌃", controlKey), (.option, "⌥", optionKey),
            (.shift, "⇧", shiftKey), (.command, "⌘", cmdKey),
        ].filter { flags.contains($0.0) }.map { ($0.1, $0.2) }
    }

    var symbols: String { keys.map(\.symbol).joined() }
    var carbon: UInt32 { UInt32(keys.reduce(0) { $0 | $1.carbon }) }
}

struct KeyCombo: Codable, Hashable {
    let keyCode: Int
    let modifiers: Modifiers
    /// What the key is called on the keyboard that recorded it.
    let key: String

    static let standard = KeyCombo(
        keyCode: kVK_ANSI_S, modifiers: Modifiers([.control, .option, .shift, .command]), key: "S")
    private static let names = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    var name: String { modifiers.symbols + key }

    /// With just one of ⌃, ⌥ and ⌘, such as ⌘C or ⌥L, other apps often use it to edit or type.
    var isCommon: Bool { modifiers.symbols.filter { $0 != "⇧" }.count == 1 }

    /// The same key can have another name on another keyboard.
    func isSame(as other: Self) -> Bool { keyCode == other.keyCode && modifiers == other.modifiers }

    init(keyCode: Int, modifiers: Modifiers, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// Needs ⌃, ⌥ or ⌘ unless it's a function key, so typing never opens the grid.
    init?(_ event: NSEvent) {
        let code = Int(event.keyCode)
        if let key = event.specialKey?.unicodeScalar.value, (0xF704...0xF726).contains(key) {
            self.init(keyCode: code, modifiers: Modifiers(event.modifierFlags), key: "F\(key - 0xF703)")
        } else if !event.modifierFlags.isDisjoint(with: [.control, .option, .command]),
            let key = Self.names[code] ?? event.characters(byApplyingModifiers: [])?.uppercased(), !key.isEmpty
        {
            self.init(keyCode: code, modifiers: Modifiers(event.modifierFlags), key: key)
        } else {
            return nil
        }
    }
}

/// Carbon delivers just these shortcuts. A mapped mouse button can repeat one, so only the first press
/// counts until it's released. All of them share a handler, because Carbon installs the same one only once.
@MainActor
final class Shortcuts {
    nonisolated static let signature: OSType = 0x504C_4359  // PLCY
    private var handler: EventHandlerRef?
    private var registrations: [EventHotKeyRef] = []
    private var held: Set<UInt32> = []
    /// Gets the number that the shortcut was registered with.
    var onPress: ((UInt32) -> Void)?

    func installHandler() -> Bool {
        guard handler == nil else { return true }
        var types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let callback: EventHandlerUPP = { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let result = GetEventParameter(
                event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard result == noErr, identifier.signature == Shortcuts.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let id = identifier.id
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let shortcuts = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                if !pressed {
                    shortcuts.held.remove(id)
                } else if shortcuts.held.insert(id).inserted {
                    shortcuts.onPress?(id)
                }
            }
            return noErr
        }
        return InstallEventHandler(
            GetApplicationEventTarget(), callback, 2, &types,
            Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    }

    /// Returns false if another app already uses the shortcut.
    func register(_ combo: KeyCombo, id: UInt32) -> Bool {
        // Saved shortcuts could be damaged or edited by hand.
        guard installHandler(), let key = UInt32(exactly: combo.keyCode) else { return false }
        var registration: EventHotKeyRef?
        let result = RegisterEventHotKey(
            key, combo.modifiers.carbon, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &registration)
        guard result == noErr, let registration else { return false }
        registrations.append(registration)
        return true
    }

    func unregister() {
        for registration in registrations { UnregisterEventHotKey(registration) }
        registrations = []
        held = []
    }

    func stop() {
        unregister()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
