import AppKit
import Carbon.HIToolbox
import PlacyCore
import Testing

@testable import Placy

@MainActor
@Test
func rightClickOnTheGridReachesThePanelWithoutPlacingAWindow() throws {
    _ = NSApplication.shared
    let panel = PlacementPanel(settings: temporarySettings().0)
    let view = try #require(panel.contentView?.subviews.first as? GridView)
    var clicks = 0
    panel.onRightClick = { clicks += 1 }
    view.selected = { _ in Issue.record("Right-click triggered placement") }
    let event = try #require(
        NSEvent.mouseEvent(
            with: .rightMouseDown, location: CGPoint(x: 25, y: 25),
            modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
    view.rightMouseDown(with: event)
    #expect(clicks == 1)
}

@MainActor
@Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
func everyPageRendersItsActiveCell(in appearance: NSAppearance.Name) throws {
    _ = NSApplication.shared
    let panel = PlacementPanel(settings: temporarySettings().0)
    panel.appearance = NSAppearance(named: appearance)
    let view = try #require(panel.contentView?.subviews.first as? GridView)
    let area = GridButton(id: 5, action: .area(GridPage.eighths.cell(0)))
    let buttons = GridButton.standard + [area]
    // CoreGraphics stops the app if the corners of a cell don't fit.
    let pages = testPages + [thinPage]
    let shape = GridPanel(pages: pages, buttons: buttons.count)
    panel.setContentSize(shape.size)
    #expect(view.bounds.size == shape.size)
    #expect(view.isFlipped)

    for (page, layout) in pages.enumerated() {
        view.prepare(PrecisionGrid(pages: pages, page: page, buttons: buttons, at: .zero))
        #expect(view.grid.layout == layout)
        let active = layout == thinPage ? 0 : layout.indices.count - 1
        let target = layout.cell(active).frame(in: shape.bounds)
        let point = view.convert(CGPoint(x: target.midX, y: target.midY), to: nil)
        let event = try #require(
            NSEvent.mouseEvent(
                with: .mouseMoved, location: point,
                modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 1, clickCount: 0, pressure: 0))
        view.mouseMoved(with: event)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        for index in layout.indices {
            let frame = layout.cell(index).frame(in: shape.bounds)
            let pixel = try #require(bitmap.colorAt(x: Int(frame.midX * scale), y: Int(frame.midY * scale)))
            let amber = pixel.redComponent - pixel.blueComponent > 0.4
            #expect(amber == (index == active))
        }
    }

    // Pointing at Full screen lights every cell and the button, but not the others.
    view.prepare(
        PrecisionGrid(pages: pages, buttons: buttons, unavailable: [buttons[3].id], at: .zero))
    let fullScreen = shape.frame(ofButton: 0)
    let hover = try #require(
        NSEvent.mouseEvent(
            with: .mouseMoved, location: view.convert(CGPoint(x: fullScreen.midX, y: fullScreen.midY), to: nil),
            modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 1, clickCount: 0, pressure: 0))
    view.mouseMoved(with: hover)
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
    func isAmber(_ point: CGPoint) throws -> Bool {
        let pixel = try #require(bitmap.colorAt(x: Int(point.x * scale), y: Int(point.y * scale)))
        return pixel.redComponent - pixel.blueComponent > 0.4
    }
    for cell in view.grid.layout.cells {
        let frame = cell.frame(in: shape.bounds)
        #expect(try isAmber(CGPoint(x: frame.midX, y: frame.midY)))
    }
    for index in buttons.indices {
        // Sample beside the glyph, which sits in the middle.
        let frame = shape.frame(ofButton: index)
        #expect(try isAmber(CGPoint(x: frame.minX + 6, y: frame.midY)) == (index == 0))
    }
}

private let left = Display(
    uuid: "left", frame: CGRect(x: -8000, y: 0, width: 1800, height: 1169),
    visibleFrame: CGRect(x: -8000, y: 70, width: 1800, height: 1060))
private let right = Display(
    uuid: "right", frame: CGRect(x: -6200, y: 0, width: 1080, height: 1920),
    visibleFrame: CGRect(x: -6200, y: 0, width: 1080, height: 1895))

/// Opens the grid without touching a real window. The target can be any element, as long as nothing is chosen.
@MainActor
private func open(
    _ settings: Settings, on displays: [Display] = [left, right], at mouse: CGPoint
) throws -> (PlacementPanel, GridView) {
    _ = NSApplication.shared
    let panel = PlacementPanel(settings: settings) { displays }
    let view = try #require(panel.contentView?.subviews.first as? GridView)
    panel.open(for: WindowTarget(window: AXUIElementCreateSystemWide()), at: mouse)
    return (panel, view)
}

@MainActor
@Test func movingOffTheGridClosesIt() throws {
    let (panel, view) = try open(temporarySettings().0, at: CGPoint(x: -7000, y: 500))
    defer { panel.dismiss() }
    let frame = panel.frame
    #expect(frame.contains(CGPoint(x: -7000, y: 500)))
    let cell = GridPage.eighths.cell(2).frame(in: view.grid.panel.bounds)
    panel.track(CGPoint(x: frame.minX + cell.midX, y: frame.maxY - cell.midY))
    #expect(panel.preview.isVisible)
    let desktop = Desktop.current
    let expected = GridPage.eighths.cell(2).frame(in: desktop.flip(left.visibleFrame))
    #expect(panel.preview.frame == desktop.flip(expected))

    // Slipping past the edge a little is fine.
    panel.track(CGPoint(x: frame.midX, y: frame.minY - 6))
    #expect(panel.isOpen && !panel.preview.isVisible)
    panel.track(CGPoint(x: frame.midX, y: frame.minY - 14))
    #expect(!panel.isOpen && !panel.isVisible)
}

@MainActor
@Test func aGridNextToThePointerWaitsForIt() throws {
    // The Dock is at the bottom, and the grid stays above it.
    let (panel, _) = try open(temporarySettings().0, at: CGPoint(x: -7000, y: 10))
    defer { panel.dismiss() }
    let frame = panel.frame
    #expect(frame.minY == left.visibleFrame.minY)
    panel.track(CGPoint(x: -7000, y: 20))
    #expect(panel.isOpen)
    panel.track(CGPoint(x: -7000, y: frame.midY))
    #expect(panel.isOpen)
    panel.track(CGPoint(x: -7000, y: 20))
    #expect(!panel.isOpen)
}

@MainActor
@Test func eachDisplayShowsItsOwnPagesAndButtons() throws {
    let (settings, _) = temporarySettings()
    settings.show(false, .eighths, on: "right")
    settings.pages.append(splitPage)
    settings.remember(splitPage, on: "right")
    let (first, leftView) = try open(settings, at: CGPoint(x: -7000, y: 500))
    #expect(leftView.grid.pages == [.eighths, .sixths, splitPage])
    #expect(leftView.grid.layout == .eighths)
    #expect(leftView.grid.buttons == GridButton.standard)
    // Placy hasn't moved this window, and it doesn't say where it is.
    #expect(leftView.grid.unavailable == Set(GridButton.standard[2...].map(\.id)))
    first.dismiss()

    let (second, rightView) = try open(settings, on: [right], at: CGPoint(x: -5700, y: 900))
    #expect(rightView.grid.pages == [.sixths, splitPage])
    #expect(rightView.grid.layout == splitPage)
    // There's no next display.
    #expect(!rightView.grid.buttons.contains { $0.action == .nextDisplay })
    second.dismiss()
}

@MainActor
@Test func theOpenGridWorksFromTheKeyboard() throws {
    let (settings, _) = temporarySettings()
    let (panel, view) = try open(settings, at: CGPoint(x: -7000, y: 500))
    defer { panel.dismiss() }
    var choices: [GridSelection?] = []
    // Nothing gets moved here.
    view.selected = { choices.append($0) }
    let arrows = [
        kVK_LeftArrow: NSLeftArrowFunctionKey, kVK_RightArrow: NSRightArrowFunctionKey,
        kVK_UpArrow: NSUpArrowFunctionKey, kVK_DownArrow: NSDownArrowFunctionKey,
    ]
    func press(_ key: Int, _ flags: NSEvent.ModifierFlags = []) throws {
        let others = [kVK_Tab: flags.contains(.shift) ? "\u{19}" : "\t", kVK_Return: "\r", kVK_Escape: "\u{1B}"]
        let arrow = arrows[key].flatMap(UnicodeScalar.init).map { String(Character($0)) }
        let characters = try #require(arrow ?? others[key])
        // Arrow keys always come with these two.
        let extra: NSEvent.ModifierFlags = arrow == nil ? [] : [.numericPad, .function]
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags.union(extra), timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(key)))
        panel.keyDown(with: event)
    }

    // Return waits for a choice.
    try press(kVK_Return)
    #expect(choices.isEmpty && !panel.preview.isVisible)
    try press(kVK_RightArrow)
    #expect(panel.preview.isVisible)
    // The shortcut that opened the grid can still be held down.
    try press(kVK_RightArrow, [.control, .option, .shift, .command])
    try press(kVK_RightArrow, .shift)
    try press(kVK_DownArrow, .shift)
    // Bumping the mouse at the edge of the grid keeps the selection.
    view.mouseExited(with: NSEvent())
    try press(kVK_Return)
    #expect(choices == [.region(GridPage.eighths.placement(from: 1, to: 6))])

    try press(kVK_Tab)
    #expect(view.grid.layout == .sixths && settings.page(on: "left") == 1)
    try press(kVK_Tab, .shift)
    #expect(view.grid.layout == .eighths)
    try press(kVK_Escape)
    #expect(!panel.isOpen)
}

@MainActor
@Test func voiceOverFindsWhatTheGridDraws() throws {
    let (panel, view) = try open(temporarySettings().0, at: CGPoint(x: -7000, y: 500))
    defer { panel.dismiss() }
    var choices: [GridSelection?] = []
    view.selected = { choices.append($0) }
    func elements() throws -> [GridElement] { try #require(view.accessibilityChildren() as? [GridElement]) }
    let names = GridPage.eighths.indices.map(GridPage.eighths.name(ofCell:)) + GridButton.standard.map(\.title)
    #expect(try elements().map { $0.accessibilityLabel() } == names + ["Page 1, 4×2", "Page 2, 3×2"])

    // The first cell is at the top left of the panel, 6 points from its edges.
    let frame = try elements()[0].accessibilityFrame()
    #expect(frame.minX == panel.frame.minX + 6 && frame.maxY == panel.frame.maxY - 6)

    #expect(try elements()[5].accessibilityPerformPress())
    #expect(try elements()[8].accessibilityPerformPress())
    let expected: [GridSelection?] = [.region(GridPage.eighths.cell(5)), .button(GridButton.standard[0])]
    #expect(choices == expected)
    // Placy hasn't moved this window, so Restore is dimmed.
    #expect(try !elements()[11].accessibilityPerformPress())
    #expect(choices == expected)

    #expect(try elements()[13].accessibilityPerformPress())
    #expect(view.grid.layout == .sixths)
    #expect(try elements().count == 12)
}

@MainActor
@Test func aShortcutForAButtonThatCannotWorkSaysWhy() throws {
    var messages: [String] = []
    for (displays, button) in [([left, right], GridButton.standard[3]), ([left], GridButton.standard[2])] {
        let (panel, _) = try open(temporarySettings().0, on: displays, at: CGPoint(x: -7000, y: 500))
        panel.onError = { messages.append($0) }
        panel.place(button)
        #expect(!panel.isOpen)
    }
    #expect(
        messages == [
            "Restore: Placy hasn’t moved this window yet", "There’s no other display to move this window to.",
        ])
}
