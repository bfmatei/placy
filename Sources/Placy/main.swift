import AppKit
import PlacyCore

#if !arch(arm64)
    #error("Placy needs a Mac with Apple silicon.")
#endif

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings: Settings
    private let triggers: Triggers
    private let picker: PlacementPanel
    private let settingsWindow: SettingsWindow
    private let tutorial: TutorialWindow
    private let notice = Notice()
    private lazy var status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()

    override init() {
        settings = Settings()
        triggers = Triggers(settings: settings)
        picker = PlacementPanel(settings: settings)
        let permissions = Permissions(triggers: triggers)
        settingsWindow = SettingsWindow(settings: settings, triggers: triggers, permissions: permissions)
        tutorial = TutorialWindow(settings: settings, triggers: triggers, permissions: permissions)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let icon = NSImage(systemSymbolName: "rectangle.split.3x1", accessibilityDescription: "Placy")
        status.button?.image = icon
        if icon == nil { status.button?.title = "P" }
        status.button?.toolTip = "Placy\nScroll over the grid to change pages."
        menu.delegate = self
        status.menu = menu
        status.autosaveName = "Placy"
        settingsWindow.model.icon = status

        picker.onError = { [weak self] message in self?.notice.show(message) }
        picker.onRightClick = { [weak self] in
            guard let self else { return }
            notice.hide()
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
        triggers.onOpen = { [weak self] in self?.openGrid() }
        triggers.onPlace = { [weak self] button in self?.place(button) }

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self, selector: #selector(appActivated(_:)), name: NSWorkspace.didActivateApplicationNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(cancelPicker(_:)), name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil)
        restartTriggers()
        if settings.tutorialStep != nil {
            // It explains the permission before macOS asks for it.
            tutorial.show()
        } else if !settings.asksPerApp, !Access.isAllowed(), !Access.isPartial {
            _ = Access.isAllowed(prompt: true)
        }
    }

    /// macOS can leave the icon out of the menu bar and still call it visible, for example behind the notch.
    /// So opening Placy again is always a way in.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        picker.dismiss()
        notice.hide()
        if settings.tutorialStep == nil { settingsWindow.show() } else { tutorial.show() }
        return false
    }

    @objc private func appActivated(_ notification: Notification) {
        triggers.startTaps(
            infront: notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }

    @objc private func restartTriggers() {
        picker.dismiss()
        triggers.restart()
        if triggers.problems[.shortcut] != nil, let name = settings.shortcut?.name {
            notice.show("Another app uses \(name). To choose a different shortcut, open Placy again.")
        }
    }

    private func openGrid() {
        notice.hide()
        // A second press closes the grid, whatever the pointer is over by now.
        if picker.isOpen { picker.dismiss() } else if canPlace() { picker.show() }
    }

    private func place(_ button: GridButton) {
        notice.hide()
        // The grid only opens for windows that Placy can move.
        if picker.isOpen || canPlace() { picker.place(button) }
    }

    /// Whether Placy can move the window under the pointer. If not, this asks for permission.
    private func canPlace() -> Bool {
        if Access.isAllowed() { return true }
        guard Access.canAskPerApp else {
            _ = Access.isAllowed(prompt: true)
            notice.show("Allow Placy to move windows, then try again.", openSettings: Access.openWindowPage)
            return false
        }
        let owner = VisibleWindow.at(Desktop.current.flip(NSEvent.mouseLocation), on: .current)?.owner
        guard let app = owner.flatMap(NSRunningApplication.init(processIdentifier:)),
            let id = app.bundleIdentifier
        else {
            notice.show(WindowError.unavailable.rawValue)
            return false
        }
        // For an app that's set to Ask First, macOS only asks if Placy names it. For the ones people
        // haven't added yet, it may not ask at all.
        if Access.isAllowed(id, prompt: true) { return true }
        notice.show(
            "Allow Placy to control \(app.localizedName ?? "this app"), then try again.",
            openSettings: Access.openWindowPage)
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let isTaken = triggers.problems[.shortcut] != nil
        let shortcut = isTaken ? "Shortcut unavailable" : settings.shortcut?.name
        menu.addItem(
            withTitle: ["Placy", shortcut].compactMap { $0 }.joined(separator: "   "), action: nil,
            keyEquivalent: "")
        if isTaken { addItem("Retry Shortcut", action: #selector(restartTriggers)) }
        if !Access.isAllowed() {
            addItem(
                Access.isPartial ? "Allow More Apps…" : "Allow Placy to Move Windows…",
                action: #selector(openAccessSettings))
        }
        menu.addItem(.separator())
        addItem("Settings…", action: #selector(showSettings), key: ",")
        addItem("Show Tutorial…", action: #selector(showTutorial))
        menu.addItem(.separator())
        addItem("Quit Placy", action: #selector(quit), key: "q")
    }

    private func addItem(_ title: String, action: Selector, key: String = "") {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }

    @objc private func openAccessSettings() { Access.openSettings(asksPerApp: settings.asksPerApp) }
    @objc private func showSettings() { settingsWindow.show() }
    @objc private func showTutorial() { tutorial.show() }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        picker.dismiss()
        settingsWindow.model.refreshDisplays()
    }

    @objc private func cancelPicker(_ notification: Notification) { picker.dismiss() }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        picker.dismiss()
        triggers.stop()
    }
}

@MainActor private final class Notice {
    private let panel = FloatingPanel(size: .zero)
    private var timeout: DispatchWorkItem?

    /// `openSettings` adds a button for System Settings, and more time to read.
    func show(_ message: String, openSettings: (() -> Void)? = nil) {
        hide()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        guard let area = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        let content = NSStackView(views: [label])
        if let openSettings {
            let button = NoticeButton("Open System Settings…") { [weak self] in
                self?.hide()
                openSettings()
            }
            content.addArrangedSubview(button)
        }
        content.spacing = 14
        content.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
        content.appearance = NSAppearance(named: .darkAqua)
        content.wantsLayer = true
        content.layer?.cornerRadius = 12
        content.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.95).cgColor
        let size = content.fittingSize
        panel.ignoresMouseEvents = openSettings == nil
        panel.setFrame(
            CGRect(
                x: (area.midX - size.width / 2).rounded(), y: area.maxY - size.height - 32,
                width: size.width, height: size.height), display: false)
        panel.contentView = content
        panel.orderFrontRegardless()
        announce(message)
        let task = DispatchWorkItem { [weak self] in self?.hide() }
        timeout = task
        DispatchQueue.main.asyncAfter(deadline: .now() + (openSettings == nil ? 3 : 12), execute: task)
    }

    func hide() {
        timeout?.cancel()
        timeout = nil
        panel.orderOut(nil)
    }
}

private final class NoticeButton: NSButton {
    private let press: () -> Void

    init(_ title: String, press: @escaping () -> Void) {
        self.press = press
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .push
        target = self
        action = #selector(click)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func click() { press() }

    /// The notice stays in the background, where the first click would only bring it forward.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
