import AppKit
import PlacyCore
import Testing

@testable import Placy

@MainActor
@Test func gridOnlyInterfaceSupportsScrollClickAndDrag() throws {
    _ = NSApplication.shared
    let panel = PlacementPanel(settings: temporarySettings().0)
    let view = try #require(panel.contentView?.subviews.first as? GridView)
    let buttons = GridButton.standard
    let shape = GridPanel(pages: [.eighths, .sixths], buttons: buttons.count)
    panel.setContentSize(shape.size)
    let middle = CGPoint(x: shape.bounds.midX, y: shape.bounds.midY)
    var page = GridPage.eighths
    view.pageChanged = { page = $0 }
    func prepare() {
        view.prepare(
            PrecisionGrid(
                pages: [.eighths, .sixths], page: page == .sixths ? 1 : 0, buttons: buttons,
                unavailable: [buttons[3].id], at: middle))
    }
    var preview: GridSelection?
    var choices: [GridSelection?] = []
    view.preview = { preview = $0 }
    view.selected = { choices.append($0) }

    // Exercise AppKit's event handlers in-process without posting input to the desktop.
    func wheel(_ delta: Int32) throws -> NSEvent {
        let scroll = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                wheel1: delta, wheel2: 0, wheel3: 0))
        let height = shape.size.height - middle.y
        scroll.location = CGPoint(x: middle.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - height)
        return try #require(NSEvent(cgEvent: scroll))
    }
    func mouse(_ type: NSEvent.EventType, _ cell: Int?) throws -> NSEvent {
        let frame = cell.map { view.grid.layout.cell($0).frame(in: shape.bounds) } ?? .zero
        return try mouse(type, in: frame)
    }
    func mouse(_ type: NSEvent.EventType, onButton index: Int) throws -> NSEvent {
        try mouse(type, in: shape.frame(ofButton: index))
    }
    func mouse(_ type: NSEvent.EventType, in frame: CGRect) throws -> NSEvent {
        let point = view.convert(CGPoint(x: frame.midX, y: frame.midY), to: nil)
        return try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                pressure: 1))
    }

    prepare()
    #expect(view.subviews.isEmpty)
    #expect(view.grid.layout == .eighths)
    #expect(view.hitTest(middle) === view)
    // It opens under the pointer, which shouldn't choose anything yet.
    view.hover(at: CGPoint(x: middle.x + 2, y: middle.y + 2))
    #expect(preview == nil)
    view.mouseDown(with: try mouse(.leftMouseDown, 6))
    #expect(preview == .region(GridPage.eighths.cell(6)))
    view.mouseUp(with: try mouse(.leftMouseUp, 6))
    #expect(choices == [.region(GridPage.eighths.cell(6))])

    prepare()
    view.scrollWheel(with: try wheel(1))
    #expect(view.grid.layout == .sixths)
    #expect(preview == nil)
    view.mouseDown(with: try mouse(.leftMouseDown, 5))
    #expect(preview == .region(GridPage.sixths.cell(5)))
    view.mouseDragged(with: try mouse(.leftMouseDragged, 1))
    #expect(preview == .region(GridPage.sixths.placement(from: 5, to: 1)))
    view.scrollWheel(with: try wheel(-1))
    #expect(view.grid.layout == .sixths)
    #expect(view.grid.isDragging)
    let lastPreview = preview
    view.mouseUp(with: try mouse(.leftMouseUp, 1))
    #expect(choices == [.region(GridPage.eighths.cell(6)), lastPreview])

    prepare()
    #expect(view.grid.layout == .sixths)
    #expect(!view.grid.isDragging)
    #expect(preview == nil)
    view.hover(at: CGPoint(x: 24, y: shape.bounds.maxY - 20))
    #expect(preview == .region(GridPage.sixths.cell(3)))
    #expect(choices.count == 2)

    prepare()
    view.scrollWheel(with: try wheel(-1))
    #expect(view.grid.layout == .eighths)
    view.mouseDown(with: try mouse(.leftMouseDown, 0))
    view.mouseDragged(with: try mouse(.leftMouseDragged, nil))
    #expect(preview == nil)
    view.mouseUp(with: try mouse(.leftMouseUp, nil))
    #expect(choices == [.region(GridPage.eighths.cell(6)), lastPreview, nil])
    choices.removeAll()

    // Point at a button to preview it, then click it.
    prepare()
    view.mouseMoved(with: try mouse(.mouseMoved, onButton: 0))
    #expect(preview == .button(buttons[0]))
    view.mouseDown(with: try mouse(.leftMouseDown, onButton: 0))
    view.mouseUp(with: try mouse(.leftMouseUp, onButton: 0))
    #expect(choices == [.button(buttons[0])])

    // Clicking a page's mark opens it. Pointing at it isn't enough.
    prepare()
    #expect(view.grid.page == 0)
    let mark = shape.frame(ofPage: 1, of: 2)
    view.mouseMoved(with: try mouse(.mouseMoved, in: mark))
    #expect(view.grid.page == 0)
    view.mouseDown(with: try mouse(.leftMouseDown, in: mark))
    view.mouseUp(with: try mouse(.leftMouseUp, in: mark))
    #expect(view.grid.page == 1 && page == .sixths)
    #expect(choices.count == 1)

    // A dimmed button does nothing, and a cell drag ending on a button cancels.
    prepare()
    view.mouseMoved(with: try mouse(.mouseMoved, onButton: 3))
    #expect(preview == nil)
    view.mouseDown(with: try mouse(.leftMouseDown, onButton: 3))
    view.mouseUp(with: try mouse(.leftMouseUp, onButton: 3))
    #expect(choices.count == 1)
    view.mouseDown(with: try mouse(.leftMouseDown, 0))
    view.mouseDragged(with: try mouse(.leftMouseDragged, onButton: 1))
    #expect(preview == nil)
    view.mouseUp(with: try mouse(.leftMouseUp, onButton: 1))
    #expect(choices == [.button(buttons[0]), nil])
}
