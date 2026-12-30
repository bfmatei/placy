import AppKit
import Carbon.HIToolbox
import PlacyCore
import Testing

@testable import Placy

/// Real preferences would leave a file behind for every test.
private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]

    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
}

@MainActor
func temporarySettings(_ prepare: (UserDefaults) -> Void = { _ in }) -> (Settings, UserDefaults) {
    let defaults = MemoryDefaults()
    prepare(defaults)
    return (Settings(defaults: defaults), defaults)
}

@MainActor
struct SettingsTests {
    @Test func everythingComesBackAfterARestart() {
        let (settings, defaults) = temporarySettings()
        #expect(settings.pages == [.eighths, .sixths])
        #expect(settings.shortcut == .standard)
        #expect(!settings.asksPerApp)
        #expect(settings.tutorialStep == 0)
        #expect(settings.mouseButton == nil && settings.tapFingers == nil && settings.gap == 0)
        #expect(settings.buttons == GridButton.standard)

        settings.pages.append(splitPage)
        settings.gap = 12
        settings.shortcut = nil
        settings.mouseButton = ButtonCombo(button: 3, modifiers: Modifiers(.option))
        settings.tapFingers = 5
        settings.buttons.removeFirst(3)
        settings.show(false, .eighths, on: "left")
        settings.asksPerApp = true
        settings.tutorialStep = nil
        settings.remember(splitPage, on: "left")

        let restored = Settings(defaults: defaults)
        #expect(restored.pages == [.eighths, .sixths, splitPage])
        #expect(restored.gap == 12)
        #expect(restored.shortcut == nil)
        #expect(restored.mouseButton?.name == "⌥ Button 4")
        #expect(restored.tapFingers == 5)
        #expect(restored.buttons == [GridButton.standard[3]])
        #expect(restored.pages(on: "left") == [.sixths, splitPage])
        #expect(restored.asksPerApp)
        #expect(restored.tutorialStep == nil)
        #expect(restored.page(on: "left") == 1)
        #expect(restored.page(on: "right") == 0)
    }

    @Test func displaysFollowTheirPageWhenPagesMoveOrGoAway() {
        let (settings, _) = temporarySettings()
        settings.remember(.sixths, on: "left")
        #expect(settings.duplicate(0) == 1)
        #expect(settings.pages.map(\.id) == [1, 3, 2])
        #expect(settings.page(on: "left") == 2)
        settings.pages.removeLast()
        #expect(settings.page(on: "left") == 0)
    }

    @Test func everyDisplayKeepsAtLeastOnePage() {
        let (settings, _) = temporarySettings()
        settings.show(false, .eighths, on: "left")
        settings.show(false, .sixths, on: "left")
        #expect(settings.pages(on: "left") == [.sixths])
        #expect(settings.pages(on: "right") == [.eighths, .sixths])

        // A new page shows everywhere, even if it takes the ID of a removed one.
        settings.remember(.sixths, on: "right")
        settings.pages.append(splitPage)
        settings.show(false, splitPage, on: "left")
        settings.pages.removeLast()
        settings.pages.append(splitPage)
        #expect(settings.pages(on: "left") == [.sixths, splitPage])

        // Removing the only page a display shows brings back the others.
        settings.show(false, splitPage, on: "left")
        settings.pages.remove(at: 1)
        #expect(settings.pages(on: "left") == [.eighths, splitPage])
        #expect(settings.page(on: "right") == 0)
        settings.show(false, .eighths, on: "left")
        #expect(settings.pages(on: "left") == [splitPage])
        settings.show(true, .eighths, on: "left")
        #expect(settings.pages(on: "left") == [.eighths, splitPage])
    }

    @Test func buttonsCanBeAddedChangedMovedAndRemoved() {
        let (settings, _) = temporarySettings()
        let model = SettingsModel(settings: settings)
        #expect(model.button == GridButton.standard[0])
        model.addButton(.size(width: 1440, height: 900))
        #expect(settings.buttons.map(\.id) == [1, 2, 3, 4, 5])
        #expect(model.button?.title == "1440×900")
        model.selectButton(0)
        // A text field can finish after another button was selected.
        model.changeButton(5) { $0.name = "Demo" }
        #expect(settings.buttons[4].title == "Demo")
        model.selectButton(4)
        model.moveButton(by: -1)
        #expect(settings.buttons.map(\.id) == [1, 2, 3, 5, 4])
        #expect(model.button?.title == "Demo")
        for _ in 0..<5 { model.removeButton() }
        #expect(settings.buttons.isEmpty && model.button == nil)
        model.addButton(.center)
        #expect(model.button?.action == .center)
    }

    @Test func shortcutsStayWithTheirButtons() {
        let (settings, defaults) = temporarySettings()
        let model = SettingsModel(settings: settings)
        let key = KeyCombo(keyCode: kVK_F5, modifiers: Modifiers([]), key: "F5")
        settings.buttonShortcuts = [1: key, 4: .standard]
        #expect(Settings(defaults: defaults).buttonShortcuts == [1: key, 4: .standard])
        model.moveButton(by: 1)
        model.changeButton(1) { $0.action = .center }
        #expect(settings.buttonShortcuts == [1: key, 4: .standard])

        // The next button takes over the ID of the last one, but not its shortcut.
        model.selectButton(3)
        model.removeButton()
        model.addButton(.restore)
        #expect(model.button?.id == 4)
        #expect(settings.buttonShortcuts == [1: key])

        // Neither does one that was saved without its button.
        defaults.set(try? JSONEncoder().encode([1: key, 9: key]), forKey: "buttonShortcuts")
        #expect(Settings(defaults: defaults).buttonShortcuts == [1: key])
    }

    @Test func fingersFromTheOldGestureCarryOver() {
        func fingers(_ saved: String...) -> Int? {
            temporarySettings {
                for (key, value) in zip(["lift", "tapFingers"], saved) { $0.set(Data(value.utf8), forKey: key) }
            }.0.tapFingers
        }
        #expect(fingers(#"{"resting":4,"lifting":3}"#) == 4)
        #expect(fingers(#"{"resting":2,"lifting":1}"#) == 3)
        #expect(fingers("null") == nil)
        // Turning the tap off stays off.
        #expect(fingers(#"{"resting":4,"lifting":3}"#, "null") == nil)
        #expect(fingers("null", "9") == 5)
    }

    @Test func damagedPreferencesFallBackToTheDefaults() {
        let (settings, _) = temporarySettings {
            $0.set(Data(#"[{"id":1,"rows":[]}]"#.utf8), forKey: "pages")
            $0.set(Data("nonsense".utf8), forKey: "gap")
            $0.set(Data(#"[{"id":1,"name":"","action":{"unknown":{}}}]"#.utf8), forKey: "buttons")
            $0.set(Data(#"{"left":[1,2]}"#.utf8), forKey: "hiddenPages")
        }
        #expect(settings.buttons == GridButton.standard)
        #expect(settings.pages(on: "left") == [.eighths, .sixths])
        #expect(settings.pages == [.eighths, .sixths])
        #expect(settings.gap == 0)
    }

    @Test func tutorialPicksUpWhereItWasUntilItIsClosed() {
        let (settings, defaults) = temporarySettings()
        let tutorial = TutorialModel(settings: settings)
        #expect(tutorial.step == .practice)
        #expect(tutorial.move(by: 1))
        #expect(tutorial.move(by: 1))
        // Allowing access can restart Placy here.
        #expect(TutorialModel(settings: Settings(defaults: defaults)).step == .opening)
        #expect(tutorial.move(by: 1))
        #expect(!tutorial.move(by: 1))
        #expect(tutorial.step == .ready)

        tutorial.finish()
        tutorial.restart()
        #expect(tutorial.move(by: 1))
        // Opening it again from the menu doesn't bring it back at launch.
        #expect(Settings(defaults: defaults).tutorialStep == nil)
    }

    @Test func hidingTheIconAsksMacOSInsteadOfKeepingACopy() {
        final class Icon: MenuBarIcon { var isVisible = false }
        let model = SettingsModel(settings: temporarySettings().0)
        let icon = Icon()
        #expect(!model.isIconHidden)
        model.icon = icon
        #expect(model.isIconHidden)
        model.hideIcon(false)
        #expect(icon.isVisible && !model.isIconHidden)
        model.hideIcon(true)
        #expect(!icon.isVisible && model.isIconHidden)
        icon.isVisible = true
        model.refreshIcon()
        #expect(!model.isIconHidden)
    }

    @Test func onlyShortcutsThatCannotBeTypedAreAccepted() throws {
        func press(_ code: Int, _ characters: String, _ flags: NSEvent.ModifierFlags) throws -> KeyCombo? {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                    context: nil, characters: characters, charactersIgnoringModifiers: characters,
                    isARepeat: false, keyCode: UInt16(code)))
            return KeyCombo(event)
        }
        #expect(try press(kVK_Space, " ", [.option, .command])?.name == "⌥⌘Space")
        #expect(try press(kVK_F5, "\u{F708}", [])?.name == "F5")
        #expect(try press(kVK_ANSI_S, "S", .shift) == nil)
        #expect(try press(kVK_ANSI_S, "s", []) == nil)
        #expect(KeyCombo.standard.name == "⌃⌥⇧⌘S")
        // These work, but they'd take over Copy everywhere, or @ on a German keyboard.
        #expect(try press(kVK_ANSI_C, "c", .command)?.isCommon == true)
        #expect(try press(kVK_ANSI_L, "l", .option)?.isCommon == true)
        #expect(try press(kVK_ANSI_Z, "z", [.shift, .command])?.isCommon == true)
        #expect(try press(kVK_F5, "\u{F708}", [])?.isCommon == false)
        #expect(!KeyCombo.standard.isCommon)
        #expect(KeyCombo.standard.modifiers.carbon == UInt32(controlKey | optionKey | shiftKey | cmdKey))
    }

    @Test func recordingWaitsForSomethingThatCanOpenTheGrid() throws {
        let (settings, _) = temporarySettings()
        settings.shortcut = nil
        let triggers = Triggers(settings: settings)
        // Keeps the recorded triggers from starting here.
        settings.triggersChanged = nil
        func press(_ code: Int, _ character: String, _ flags: NSEvent.ModifierFlags = []) throws {
            triggers.receive(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                        context: nil, characters: character, charactersIgnoringModifiers: character,
                        isARepeat: false, keyCode: UInt16(code))))
        }
        let click = try #require(
            CGEvent(
                mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: .zero, mouseButton: .center
            ))
        click.setIntegerValueField(.mouseEventButtonNumber, value: 4)
        click.flags = .maskCommand
        let sideButton = try #require(NSEvent(cgEvent: click))

        triggers.record(.shortcut)
        try press(kVK_ANSI_G, "g")
        triggers.receive(sideButton)
        #expect(triggers.recording == .shortcut)
        try press(kVK_ANSI_G, "g", [.control, .option])
        #expect(triggers.recording == nil)
        #expect(settings.shortcut?.modifiers.symbols == "⌃⌥")

        settings.shortcut = nil
        triggers.record(.mouseButton)
        try press(kVK_ANSI_G, "g", [.control, .option])
        #expect(triggers.recording == .mouseButton)
        triggers.receive(sideButton)
        #expect(triggers.recording == nil)
        #expect(settings.mouseButton?.name == "⌘ Button 5")
        #expect(settings.shortcut == nil)

        settings.mouseButton = nil
        triggers.record(.button(4))
        triggers.receive(sideButton)
        #expect(triggers.recording == .button(4))
        try press(kVK_ANSI_G, "g", [.control, .option])
        #expect(triggers.recording == nil)
        #expect(settings.buttonShortcuts[4]?.name == "⌃⌥G")
        #expect(settings.shortcut == nil && settings.mouseButton == nil)

        settings.buttonShortcuts = [:]
        triggers.record(.shortcut)
        try press(kVK_Escape, "\u{1B}")
        #expect(triggers.recording == nil)
        #expect(settings.shortcut == nil)
    }

    @Test func mouseButtonTakesItsOwnClicksAndLeavesTheRestAlone() async {
        let mouse = MouseButton()
        mouse.combo = ButtonCombo(button: 2, modifiers: Modifiers(.option))
        var presses = 0
        mouse.onPress = { presses += 1 }
        let option = Modifiers(.option)
        #expect(!mouse.receive(.otherMouseDown, button: 2, modifiers: Modifiers([])))
        #expect(!mouse.receive(.otherMouseUp, button: 2, modifiers: Modifiers([])))
        #expect(!mouse.receive(.otherMouseDown, button: 3, modifiers: option))
        #expect(mouse.receive(.otherMouseDown, button: 2, modifiers: option))
        // The modifier can come up first.
        #expect(mouse.receive(.otherMouseUp, button: 2, modifiers: Modifiers([])))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        #expect(presses == 1)
    }
}
