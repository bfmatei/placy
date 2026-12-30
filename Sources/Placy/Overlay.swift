import AppKit
import PlacyCore

@MainActor
class FloatingPanel: NSPanel {
    init(size: CGSize, interactive: Bool = false) {
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = interactive
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = !interactive
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        level = interactive ? .popUpMenu : .statusBar
    }
}

extension Desktop {
    @MainActor static var current: Desktop { Desktop(primaryTop: NSScreen.screens.first?.frame.maxY ?? 0) }
}

/// What the grid needs to know about a display. Tests can make up ones that aren't connected.
struct Display: Equatable {
    /// Stays the same when a display is unplugged and comes back.
    let uuid: String
    let frame: CGRect
    let visibleFrame: CGRect
    var name = ""

    @MainActor static var connected: [Display] {
        NSScreen.screens.map { screen in
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            let uuid = id.flatMap { CGDisplayCreateUUIDFromDisplayID($0)?.takeRetainedValue() }
            return Display(
                uuid: uuid.map { CFUUIDCreateString(nil, $0) as String } ?? "", frame: screen.frame,
                visibleFrame: screen.visibleFrame, name: screen.localizedName)
        }
    }
}

final class PlacementPanel: FloatingPanel {
    private struct Session {
        let target: WindowTarget
        let display: String
        /// How everything was when the grid opened.
        let surroundings: Surroundings
    }

    /// The buttons and page marks are close to the edge, so slipping past it a little is fine.
    private static let slack: CGFloat = 10

    private let settings: Settings
    private let displays: () -> [Display]
    private var session: Session?
    private var history = PlacementHistory<WindowTarget>()
    private let gridView = GridView()
    let preview = FloatingPanel(size: .zero)
    private var outsideClick: Any?
    private var tracker: Timer?
    private var pointer = CGPoint.zero
    private var hasEntered = false
    var onError: ((String) -> Void)?
    var onRightClick: (() -> Void)?
    var isOpen: Bool { session != nil }

    init(settings: Settings, displays: @escaping () -> [Display] = { Display.connected }) {
        self.settings = settings
        self.displays = displays
        super.init(size: gridView.grid.panel.size, interactive: true)
        let backdrop = NSVisualEffectView(frame: CGRect(origin: .zero, size: gridView.grid.panel.size))
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.maskImage = Self.mask
        gridView.frame = backdrop.bounds
        gridView.autoresizingMask = [.width, .height]
        backdrop.addSubview(gridView)
        contentView = backdrop
        gridView.preview = { [weak self] selection in self?.showPreview(selection) }
        gridView.selected = { [weak self] selection in self?.choose(selection) }
        gridView.pageChanged = { [weak self] page in
            guard let self, let session else { return }
            self.settings.remember(page, on: session.display)
        }
        acceptsMouseMovedEvents = true
        allowsToolTipsWhenApplicationIsInactive = true
        setAccessibilityLabel("Window placement")
        gridView.setAccessibilityHelp(
            "Press a cell or button to place the window. You can also use the arrow keys, with Shift to cover "
                + "several cells, and then Return. Tab changes pages.")

        let highlight = NSView()
        highlight.wantsLayer = true
        highlight.layer?.cornerRadius = 11
        highlight.layer?.backgroundColor = GridArtwork.accent.copy(alpha: 0.12)
        highlight.layer?.borderColor = GridArtwork.accent
        highlight.layer?.borderWidth = 2
        preview.contentView = highlight
    }

    /// Stretches from the middle, so the corners fit a panel of any size.
    private static var mask: NSImage {
        let radius = GridArtwork.cornerRadius
        let side = radius * 2 + 1
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { bounds in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    override var canBecomeKey: Bool { true }

    func show() {
        guard session == nil else {
            dismiss()
            return
        }
        let mouse = NSEvent.mouseLocation
        if let target = target(at: mouse) { open(for: target, at: mouse) }
    }

    /// Does what the button does, without the grid. If that's open, it's about the window it opened for.
    func place(_ button: GridButton) {
        let mouse = NSEvent.mouseLocation
        guard let session = session ?? target(at: mouse).flatMap({ session(for: $0, at: mouse) }) else { return }
        dismiss()
        if isAvailable(button, in: session) {
            place(.button(button), in: session)
        } else if button.action == .nextDisplay, session.surroundings.nextArea == nil {
            onError?("There’s no other display to move this window to.")
        } else {
            onError?(button.problem)
        }
    }

    /// Nil after saying why there's no window to place.
    private func target(at mouse: CGPoint) -> WindowTarget? {
        do {
            return try WindowTarget.capture(at: Desktop.current.flip(mouse), on: .current)
        } catch {
            onError?(error.rawValue)
            return nil
        }
    }

    /// Nil if the pointer isn't on a display.
    private func session(for target: WindowTarget, at mouse: CGPoint) -> Session? {
        let displays = displays().sorted {
            ($0.frame.minX, -$0.frame.maxY) < ($1.frame.minX, -$1.frame.maxY)
        }
        // Unlike CGRect, NSMouseInRect includes the top row of a display.
        guard let index = displays.firstIndex(where: { NSMouseInRect(mouse, $0.frame, false) }) else { return nil }
        let display = displays[index]
        let next = displays.count > 1 ? displays[(index + 1) % displays.count] : nil
        let desktop = Desktop.current
        let window = target.frame
        let surroundings = Surroundings(
            window: window, requested: window.flatMap { history.requested(for: target, at: $0) },
            area: desktop.flip(display.visibleFrame),
            nextArea: next.map { desktop.flip($0.visibleFrame) }, gap: CGFloat(settings.gap),
            pages: settings.pages)
        return Session(target: target, display: display.uuid, surroundings: surroundings)
    }

    private func isAvailable(_ button: GridButton, in session: Session) -> Bool {
        button.action == .restore
            ? history.original(of: session.target) != nil
            : session.surroundings.spot(for: .button(button)) != nil
    }

    /// Opens centered on the pointer, with the page this display showed last.
    func open(for target: WindowTarget, at mouse: CGPoint) {
        guard let session = session(for: target, at: mouse) else { return }
        self.session = session
        let surroundings = session.surroundings
        let buttons = settings.buttons.filter { $0.action != .nextDisplay || surroundings.nextArea != nil }
        let unavailable = buttons.filter { !isAvailable($0, in: session) }
        let pages = settings.pages(on: session.display)
        let desktop = Desktop.current
        let point = desktop.flip(mouse)
        let frame = GridPanel(pages: pages, buttons: buttons.count).frame(at: point, in: surroundings.area)
        setFrame(desktop.flip(frame), display: true)
        gridView.prepare(
            PrecisionGrid(
                pages: pages, page: settings.page(on: session.display), buttons: buttons,
                unavailable: Set(unavailable.map(\.id)),
                at: CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)),
            area: surroundings.area)
        pointer = mouse
        // Over the Dock or menu bar, the grid opens next to the pointer.
        hasEntered = self.frame.contains(mouse)
        makeKeyAndOrderFront(nil)
        announce("Window grid. Use the arrow keys, then press Return to place the window.")
        outsideClick = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            self?.dismiss()
        }
        // Mouse events aren't enough. A held button turns moves into drags that belong to
        // other apps, and so does everything on another display.
        let tracker = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.track(NSEvent.mouseLocation) }
        }
        RunLoop.main.add(tracker, forMode: .common)
        self.tracker = tracker
    }

    /// Moving off the grid closes it, except during a drag. Letting go outside cancels that.
    func track(_ mouse: CGPoint) {
        guard session != nil, !gridView.grid.isDragging, mouse != pointer else { return }
        pointer = mouse
        if frame.contains(mouse) { hasEntered = true }
        if hasEntered, !frame.insetBy(dx: -Self.slack, dy: -Self.slack).contains(mouse) {
            dismiss()
        } else {
            gridView.hover(at: gridView.convert(convertPoint(fromScreen: mouse), from: nil))
        }
    }

    /// Where the window was before, if `requested` is the spot it already fills.
    private func undo(_ requested: CGRect, in session: Session) -> CGRect? {
        session.surroundings.window.flatMap { history.undo(session.target, at: $0, requesting: requested) }
    }

    private func frame(for selection: GridSelection, in session: Session) -> CGRect? {
        // Only Restore has no spot of its own. The grid ignores other buttons without one.
        guard let requested = session.surroundings.spot(for: selection)?.frame else {
            return history.original(of: session.target)
        }
        return undo(requested, in: session) ?? requested
    }

    private func showPreview(_ selection: GridSelection?) {
        guard let session else { return }
        if let selection, let frame = frame(for: selection, in: session) {
            preview.setFrame(Desktop.current.flip(frame), display: true)
            preview.orderFrontRegardless()
        } else {
            preview.orderOut(nil)
        }
    }

    private func choose(_ selection: GridSelection?) {
        guard let session else { return }
        dismiss()
        if let selection { place(selection, in: session) }
    }

    private func place(_ selection: GridSelection, in session: Session) {
        let target = session.target
        do {
            if let spot = session.surroundings.spot(for: selection) {
                if let previous = undo(spot.frame, in: session) {
                    try target.move(to: previous)
                    history.undone(target)
                } else {
                    try target.place(spot.placement, in: spot.area, gap: spot.gap)
                    if let before = session.surroundings.window, let after = target.frame {
                        history.placed(target, requested: spot.frame, before: before, after: after)
                    }
                }
            } else {
                guard let original = history.original(of: target) else { return }
                try target.move(to: original)
                history.forget(target)
            }
            target.bringToFront()
        } catch {
            onError?(error.rawValue)
        }
    }

    func dismiss() {
        guard session != nil else { return }
        session = nil
        tracker?.invalidate()
        tracker = nil
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
        preview.orderOut(nil)
        orderOut(nil)
    }

    override func resignKey() {
        super.resignKey()
        dismiss()
    }

    override func cancelOperation(_ sender: Any?) { dismiss() }

    override func rightMouseDown(with event: NSEvent) {
        dismiss()
        onRightClick?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { dismiss() } else if !gridView.press(event) { super.keyDown(with: event) }
    }
}

final class GridView: NSView, NSViewToolTipOwner {
    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { false }
    var selected: ((GridSelection?) -> Void)?
    var preview: ((GridSelection?) -> Void)?
    var pageChanged: ((GridPage) -> Void)?
    /// Lit while the pointer is elsewhere.
    var saved: Placement? { didSet { if saved != oldValue { needsDisplay = true } } }
    /// Off in the settings, where the page around it scrolls.
    var scrollsPages = true
    private(set) var grid = PrecisionGrid(pages: [.eighths], at: .zero)
    /// The free space on the display that the grid stands for.
    private var area = CGRect.zero
    private var waitingForMotion = true
    private var selection: GridSelection? {
        didSet {
            guard selection != oldValue else { return }
            preview?(selection)
            needsDisplay = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        let options: NSTrackingArea.Options = [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved]
        addTrackingArea(NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { nil }

    func prepare(_ grid: PrecisionGrid, area: CGRect = .zero) {
        let isResized = grid.panel != self.grid.panel
        self.grid = grid
        self.area = area
        if isResized {
            removeAllToolTips()
            for index in grid.buttons.indices {
                addToolTip(grid.panel.frame(ofButton: index), owner: self, userData: nil)
            }
        }
        waitingForMotion = true
        selection = nil
        updateLayout()
    }

    private func updateLayout() {
        setAccessibilityLabel("\(grid.layout.name) window grid")
        setAccessibilityChildren(elements)
        NSAccessibility.post(element: self, notification: .layoutChanged)
        needsDisplay = true
    }

    private var elements: [GridElement] {
        let layout = grid.layout
        let cells = layout.cells.enumerated().map { index, cell in
            GridElement(layout.name(ofCell: index), cell.frame(in: grid.panel.bounds), in: self) { [weak self] in
                self?.selected?(.region(cell))
            }
        }
        let buttons = grid.buttons.enumerated().map { index, button in
            let isAvailable = !grid.unavailable.contains(button.id)
            let element = GridElement(
                button.title, grid.panel.frame(ofButton: index), in: self,
                press: isAvailable ? { [weak self] in self?.selected?(.button(button)) } : nil)
            element.setAccessibilityHelp(isAvailable ? button.hint(in: area) : button.problem)
            return element
        }
        guard !grid.panel.pageRow.isEmpty else { return cells + buttons }
        let marks = grid.pages.enumerated().map { index, page in
            let mark = grid.panel.frame(ofPage: index, of: grid.pages.count)
            let element = GridElement("Page \(index + 1), \(page.name)", mark, in: self) { [weak self] in
                _ = self?.turnToPage(at: CGPoint(x: mark.midX, y: mark.midY))
            }
            element.setAccessibilitySelected(index == grid.page)
            return element
        }
        return cells + buttons + marks
    }

    override func scrollWheel(with event: NSEvent) {
        guard scrollsPages else {
            super.scrollWheel(with: event)
            return
        }
        guard event.momentumPhase.isEmpty else { return }
        let point = convert(event.locationInWindow, from: nil)
        if event.phase.isEmpty {
            // The shortcut can include Shift, which remaps the wheel to the x axis.
            let delta =
                event.scrollingDeltaY != 0
                ? event.scrollingDeltaY : (event.modifierFlags.contains(.shift) ? event.scrollingDeltaX : 0)
            if grid.scroll(by: delta, at: point, time: event.timestamp) { pageTurned(at: point) }
            return
        }
        // Only trackpads and the Magic Mouse have phases.
        if !event.phase.isDisjoint(with: [.mayBegin, .began]) { grid.beginSwipe() }
        guard !event.phase.isDisjoint(with: [.began, .changed]),
            grid.swipe(x: event.scrollingDeltaX, y: event.scrollingDeltaY, at: point)
        else { return }
        pageTurned(at: point)
    }

    private func pageTurned(at point: CGPoint) {
        pageChanged?(grid.layout)
        updateLayout()
        selection = waitingForMotion ? grid.cursorSelection : grid.hover(at: point)
    }

    /// Returns false if there's no other page's mark.
    private func turnToPage(at point: CGPoint) -> Bool {
        guard grid.turnToPage(at: point) else { return false }
        pageTurned(at: point)
        return true
    }

    // MARK: Keyboard

    /// Returns false for keys that do nothing here.
    func press(_ event: NSEvent) -> Bool {
        guard !grid.isDragging else { return false }
        switch event.specialKey {
        case .leftArrow: move(.left, event)
        case .rightArrow: move(.right, event)
        case .upArrow: move(.up, event)
        case .downArrow: move(.down, event)
        case .tab: turnPage(forward: true)
        case .backTab: turnPage(forward: false)
        case .carriageReturn, .enter: if let selection { selected?(selection) }
        default:
            guard event.charactersIgnoringModifiers == " " else { return false }
            if let selection { selected?(selection) }
        }
        return true
    }

    private func move(_ step: PrecisionGrid.Step, _ event: NSEvent) {
        // People can still be holding the shortcut that opened the grid, so Shift only counts alone.
        grid.move(step, extending: Modifiers(event.modifierFlags) == Modifiers(.shift))
        keyboardMoved()
    }

    private func turnPage(forward: Bool) {
        guard grid.turnPage(forward: forward) else { return }
        pageChanged?(grid.layout)
        updateLayout()
        keyboardMoved(to: "Page \(grid.page + 1), \(grid.layout.name)")
    }

    private func keyboardMoved(to page: String? = nil) {
        // Bumping the mouse shouldn't take over again.
        if let window { grid.rest(at: convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
        waitingForMotion = true
        selection = grid.cursorSelection
        announce([page, grid.cursorName].compactMap { $0 }.joined(separator: ". "))
    }

    // MARK: Pointer

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if turnToPage(at: point) { return }
        waitingForMotion = false
        grid.beginDrag(at: point)
        selection = grid.selection(at: point)
    }

    override func mouseDragged(with event: NSEvent) {
        guard grid.isDragging else { return }
        selection = grid.selection(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        guard grid.isDragging else { return }
        selected?(grid.selection(at: convert(event.locationInWindow, from: nil)))
    }

    func hover(at point: CGPoint) {
        if waitingForMotion, !grid.hasMoved(to: point) { return }
        waitingForMotion = false
        selection = grid.hover(at: point)
    }

    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { if !waitingForMotion { selection = nil } }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let artwork = GridArtwork(
            dark: effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua,
            highContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
        artwork.drawBackground(
            grid.panel.size, in: context,
            translucent: !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        artwork.drawGrid(
            grid.layout, in: grid.panel.bounds, selection: selection.map(\.cells) ?? saved, context: context)
        for (index, button) in grid.buttons.enumerated() {
            let state: GridArtwork.ButtonState =
                selection == .button(button)
                ? .selected : grid.unavailable.contains(button.id) ? .disabled : .normal
            artwork.drawButton(button, state, in: grid.panel.frame(ofButton: index), context: context)
        }
        artwork.drawPages(grid.pages.count, current: grid.page, in: grid.panel, context: context)
    }

    func view(
        _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
        userData data: UnsafeMutableRawPointer?
    ) -> String {
        guard let index = grid.buttons.indices.first(where: { grid.panel.frame(ofButton: $0).contains(point) })
        else { return "" }
        let button = grid.buttons[index]
        return grid.unavailable.contains(button.id) ? button.problem : button.hint(in: area)
    }
}
