import AppKit
import Carbon.HIToolbox
import Testing

@testable import Placy

@MainActor
@Test func holdingTheShortcutOpensTheGridOnlyOnce() throws {
    _ = NSApplication.shared
    let shortcuts = Shortcuts()
    var presses: [UInt32] = []
    shortcuts.onPress = { presses.append($0) }
    // Send events only to this test process. No system hotkey is registered.
    try #require(shortcuts.installHandler())
    defer { shortcuts.stop() }

    func send(_ kind: Int, _ number: UInt32 = 1) throws {
        var raw: EventRef?
        var id = EventHotKeyID(signature: Shortcuts.signature, id: number)
        let result = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), GetCurrentEventTime(), 0, &raw)
        try #require(result == noErr)
        let event = try #require(raw)
        defer { ReleaseEvent(event) }
        let status = SetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            MemoryLayout<EventHotKeyID>.size, &id)
        try #require(status == noErr)
        #expect(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
    }
    let press = [kEventHotKeyPressed, kEventHotKeyPressed, kEventHotKeyReleased, kEventHotKeyReleased]
    for kind in press + press { try send(kind) }
    #expect(presses == [1, 1])

    // A button's shortcut works while this one is still held.
    try send(kEventHotKeyPressed)
    for kind in press { try send(kind, 2) }
    try send(kEventHotKeyPressed)
    #expect(presses == [1, 1, 1, 2])
}
