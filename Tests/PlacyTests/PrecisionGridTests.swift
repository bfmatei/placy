import CoreGraphics
import Foundation
import PlacyCore
import Testing

private let buttons = GridButton.standard

private func center(_ index: Int, in grid: PrecisionGrid) -> CGPoint {
    let frame = grid.layout.cell(index).frame(in: grid.panel.bounds)
    return CGPoint(x: frame.midX, y: frame.midY)
}

private func center(ofButton index: Int, in grid: PrecisionGrid) -> CGPoint {
    let frame = grid.panel.frame(ofButton: index)
    return CGPoint(x: frame.midX, y: frame.midY)
}

private func grid(_ pages: [GridPage] = testPages, unavailable: Set<GridButton.ID> = []) -> PrecisionGrid {
    PrecisionGrid(pages: pages, buttons: buttons, unavailable: unavailable, at: .zero)
}

@Test(arguments: testPages)
func everyCellCanBeClickedOrDraggedInEitherDirection(_ layout: GridPage) throws {
    let screen = CGRect(x: -5120, y: 30, width: 5120, height: 2130)
    var rectangles: [CGRect] = []
    for first in layout.indices {
        var grid = grid([layout])
        let single = try #require(grid.selection(at: center(first, in: grid))?.cells)
        #expect(grid.selection(at: center(first, in: grid)) == .region(layout.cell(first)))
        grid.beginDrag(at: center(first, in: grid))
        for last in layout.indices {
            let selection = try #require(grid.selection(at: center(last, in: grid))?.cells)
            let expected = single.frame(in: screen).union(layout.cell(last).frame(in: screen))
            #expect(selection.frame(in: screen) == expected)
            if !rectangles.contains(expected) { rectangles.append(expected) }
        }
    }
    // In the split page, both diagonals cover the whole display.
    #expect(rectangles.count == [1: 30, 2: 18, 3: 14][layout.id])
}

@Test(arguments: testPages)
func crossingACellBoundaryOrLeavingTheGridUpdatesTheSelection(_ layout: GridPage) {
    var grid = grid([layout])
    let panel = grid.panel
    let top = center(0, in: grid)
    grid.beginDrag(at: top)
    let x = layout.cell(0).frame(in: panel.bounds).maxX
    #expect(grid.selection(at: CGPoint(x: x - 0.1, y: top.y)) == .region(layout.cell(0)))
    #expect(grid.selection(at: CGPoint(x: x, y: top.y)) == .region(layout.placement(from: 0, to: 1)))
    #expect(grid.selection(at: .zero) == nil)
    let below = layout.rows[0].columns.count + 1
    #expect(grid.selection(at: center(below, in: grid)) == .region(layout.placement(from: 0, to: below)))
}

@Test(arguments: [testPages, [.eighths], [GridPage(id: 1, columns: 7, rows: 2), .sixths]])
func buttonsFillTheRowUnderTheCellsWithoutGaps(_ pages: [GridPage]) {
    for count in 1...GridButton.limit {
        let panel = GridPanel(pages: pages, buttons: count)
        let frames = (0..<count).map(panel.frame(ofButton:))
        #expect(frames.first?.minX == panel.bounds.minX)
        #expect(frames.last?.maxX == panel.bounds.maxX)
        for (left, right) in zip(frames, frames.dropFirst()) { #expect(left.maxX == right.minX) }
        for frame in frames {
            #expect(frame.minY == panel.bounds.maxY)
            #expect(frame.maxY < panel.size.height)
        }
    }
    let grid = grid(pages)
    let below = CGPoint(x: 10, y: grid.panel.bounds.maxY)
    let last = pages[0].rows.dropLast().reduce(0) { $0 + $1.columns.count }
    #expect(grid.selection(at: CGPoint(x: 10, y: below.y - 0.1)) == .region(pages[0].cell(last)))
    #expect(grid.selection(at: below) == .button(buttons[0]))

    // Without any buttons, the row goes away.
    let plain = PrecisionGrid(pages: pages, at: .zero)
    #expect(plain.panel.bounds == grid.panel.bounds)
    #expect(plain.panel.size.height == grid.panel.size.height - 30)
    #expect(plain.selection(at: below) == nil)
}

@Test func buttonsActAloneAndNeverJoinADrag() {
    let plain = grid()
    for (index, button) in buttons.enumerated() {
        #expect(plain.selection(at: center(ofButton: index, in: plain)) == .button(button))
    }
    var pressed = grid()
    pressed.beginDrag(at: center(ofButton: 0, in: pressed))
    #expect(pressed.isDragging)
    #expect(pressed.selection(at: center(ofButton: 0, in: pressed)) == .button(buttons[0]))
    #expect(pressed.selection(at: center(ofButton: 1, in: pressed)) == nil)
    #expect(pressed.selection(at: center(0, in: pressed)) == nil)

    var cells = grid()
    cells.beginDrag(at: center(0, in: cells))
    #expect(cells.selection(at: center(ofButton: 1, in: cells)) == nil)

    var dimmed = grid(unavailable: [buttons[1].id, buttons[3].id])
    #expect(dimmed.selection(at: center(ofButton: 0, in: dimmed)) == .button(buttons[0]))
    #expect(dimmed.selection(at: center(ofButton: 1, in: dimmed)) == nil)
    dimmed.beginDrag(at: center(ofButton: 3, in: dimmed))
    #expect(!dimmed.isDragging)

    // Two buttons can do the same thing.
    let twins = [GridButton(id: 1, action: .center), GridButton(id: 2, action: .center)]
    let twin = PrecisionGrid(pages: testPages, buttons: twins, at: .zero)
    #expect(twin.selection(at: center(ofButton: 1, in: twin)) == .button(twins[1]))
}

@Test func oneSwitchPerScrollBurstAndNoSwitchDuringDrag() {
    var grid = grid([.eighths, .sixths])
    let point = center(0, in: grid)
    func scroll(_ delta: CGFloat, time: TimeInterval) -> Bool {
        grid.scroll(by: delta, at: point, time: time)
    }
    #expect(grid.layout == .eighths)
    #expect(!scroll(0, time: 0))
    #expect(scroll(1, time: 1))
    #expect(grid.layout == .sixths)
    #expect(!scroll(4, time: 1.1))
    #expect(!scroll(2, time: 1.25))
    #expect(scroll(-1, time: 1.3))
    #expect(grid.layout == .eighths)
    #expect(scroll(-1, time: 2))
    #expect(grid.layout == .sixths)
    grid.beginDrag(at: point)
    #expect(!scroll(1, time: 3))
    #expect(grid.layout == .sixths)
    #expect(grid.isDragging)
}

@Test func aSwipeTurnsOnePageAndIgnoresWobbles() {
    var grid = grid()
    let point = center(0, in: grid)
    func swipe(_ steps: [(x: CGFloat, y: CGFloat)]) -> Int {
        grid.beginSwipe()
        for step in steps { _ = grid.swipe(x: step.x, y: step.y, at: point) }
        return grid.page
    }
    // Fingers move a little as they land and lift.
    #expect(swipe([(0, 0), (1, -2), (-1, 3), (0, -4), (2, 6)]) == 0)
    // However long the swipe, and even if it ends with a wobble or drifts sideways.
    #expect(swipe(Array(repeating: (2, -10), count: 40) + [(25, 9), (20, 12)]) == 1)
    // The next one turns the next page right away. Sideways works too.
    #expect(swipe([(-20, 3), (-20, 3)]) == 2)
    #expect(swipe([(-20, 3), (-20, 3)]) == 0)
    // Coming back in the same swipe takes as much movement, from the furthest point.
    #expect(swipe([(0, -40), (0, -200), (0, 20)]) == 1)
    #expect(swipe([(0, -40), (0, -200), (0, 20), (0, 20)]) == 1)

    grid.beginDrag(at: point)
    #expect(swipe([(0, -40)]) == 1)
}

@Test func clickingAMarkOpensItsPage() {
    var grid = grid()
    let point = center(0, in: grid)
    let panel = grid.panel
    for page in [2, 0, 1] {
        let frame = panel.frame(ofPage: page, of: testPages.count)
        #expect(panel.pageRow.contains(frame))
        let mark = CGPoint(x: frame.midX, y: frame.midY)
        let turned = grid.turnToPage(at: mark)
        let again = grid.turnToPage(at: mark)
        #expect(turned && !again)
        #expect(grid.page == page)
        #expect(grid.selection(at: mark) == nil)
    }
    let besideMarks = CGPoint(x: panel.pageRow.minX + 1, y: panel.pageRow.midY)
    for elsewhere in [point, besideMarks] {
        let turned = grid.turnToPage(at: elsewhere)
        #expect(!turned)
    }

    let many = Array(repeating: GridPage.sixths, count: 9)
    let narrow = GridPanel(pages: many)
    #expect(narrow.pageRow.contains(narrow.frame(ofPage: 0, of: 9)))
    #expect(narrow.pageRow.contains(narrow.frame(ofPage: 8, of: 9)))
    #expect(GridPanel(pages: [.eighths]).pageRow.isEmpty)
}

@Test func scrollingWalksThroughEveryPageAndWrapsAround() {
    let point = CGPoint(x: 20, y: 20)
    var grid = PrecisionGrid(pages: testPages, page: 1, at: point)
    var visited: [Int] = []
    for step in 0..<6 {
        _ = grid.scroll(by: step < 3 ? -1 : 1, at: point, time: Double(step))
        visited.append(grid.page)
    }
    #expect(visited == [2, 0, 1, 0, 2, 1])

    var single = PrecisionGrid(pages: [.sixths], at: point)
    let switched = single.scroll(by: 1, at: point, time: 0)
    #expect(!switched)
}

@Test func arrowKeysReachCellsAndButtons() {
    var grid = grid()
    func press(_ steps: PrecisionGrid.Step...) -> GridSelection? {
        for step in steps { grid.move(step) }
        return grid.cursorSelection
    }
    func cell(_ index: Int) -> GridSelection { .region(GridPage.eighths.cell(index)) }
    #expect(press() == nil && grid.cursorName == nil)
    // The first press only shows where they start.
    #expect(press(.down) == cell(0))
    #expect(press(.right, .right, .down) == cell(6))
    #expect(grid.cursorName == "Bottom row, column 3 of 4")
    #expect(press(.right, .right, .right) == cell(7))
    #expect(press(.down, .down) == .button(buttons[3]))
    #expect(press(.left) == .button(buttons[2]))
    #expect(grid.cursorName == "Next display")
    #expect(press(.up, .up, .up) == cell(2))

    // Dimmed buttons are skipped.
    grid = PrecisionGrid(pages: testPages, buttons: buttons, unavailable: [1, 3], at: .zero)
    #expect(press(.down, .down, .down) == .button(buttons[1]))
    #expect(press(.right) == .button(buttons[3]))
    #expect(press(.right, .left, .left) == .button(buttons[1]))
}

@Test func shiftAndTheArrowKeysCoverSeveralCells() {
    var grid = grid()
    func extend(_ step: PrecisionGrid.Step) -> GridSelection? {
        grid.move(step, extending: true)
        return grid.cursorSelection
    }
    func cells(_ first: Int, _ last: Int) -> GridSelection {
        .region(GridPage.eighths.placement(from: first, to: last))
    }
    grid.move(.right)
    #expect(extend(.right) == cells(0, 1))
    #expect(extend(.down) == cells(0, 5))
    #expect(grid.cursorName == "Top row, column 1 of 4 to Bottom row, column 2 of 4")
    // The buttons are never part of it.
    #expect(extend(.down) == cells(0, 5))
    #expect(extend(.up) == cells(0, 1))
    #expect(!grid.isDragging)
    grid.move(.right)
    #expect(grid.cursorSelection == cells(2, 2))
    // Backwards works too.
    #expect(extend(.left) == cells(1, 2))
}

@Test func arrowKeysStayInTheirColumnOnUnevenPages() {
    let page = GridPage(id: 1, rows: [.init(columns: [1, 1, 1]), .init(columns: [1, 1]), .init(columns: [1])])
    for column in 0..<3 {
        var grid = grid([page])
        for _ in 0...column { grid.move(.right) }
        for step in [PrecisionGrid.Step.down, .down, .down, .up, .up, .up] { grid.move(step) }
        #expect(grid.cursorSelection == .region(page.cell(column)))
    }
}

@Test func turningThePageKeepsTheArrowKeysInPlace() {
    var grid = grid([.eighths, .sixths])
    for _ in 0..<4 { grid.move(.right) }
    grid.move(.down, extending: true)
    let turned = grid.turnPage(forward: true)
    // What Shift covered doesn't carry over, because the other page has fewer cells.
    #expect(turned && grid.layout == .sixths)
    #expect(grid.cursorSelection == .region(GridPage.sixths.cell(5)))
    let turnedBack = grid.turnPage(forward: false)
    #expect(turnedBack && grid.cursorSelection == .region(GridPage.eighths.cell(7)))

    var single = PrecisionGrid(pages: [.sixths], at: .zero)
    let turnedAlone = single.turnPage(forward: true)
    #expect(!turnedAlone)
}

@Test func arrowKeysContinueFromThePointer() {
    var grid = grid()
    let pointed = grid.hover(at: center(6, in: grid))
    grid.move(.left)
    #expect(pointed == .region(GridPage.eighths.cell(6)))
    #expect(grid.cursorSelection == .region(GridPage.eighths.cell(5)))
    // The marks have no neighbors.
    let beside = grid.hover(at: CGPoint(x: grid.panel.pageRow.midX, y: grid.panel.pageRow.midY))
    grid.move(.left)
    #expect(beside == nil && grid.cursorSelection == .region(GridPage.eighths.cell(0)))

    // A nudge of the mouse doesn't take over again.
    grid.rest(at: CGPoint(x: 80, y: 80))
    #expect(!grid.hasMoved(to: CGPoint(x: 83, y: 81)) && grid.hasMoved(to: CGPoint(x: 86, y: 80)))
}

@Test func nothingIsSelectedUntilThePointerMoves() {
    let start = CGPoint(x: 100, y: 60)
    let grid = PrecisionGrid(pages: testPages, at: start)
    #expect(!grid.hasMoved(to: start))
    #expect(!grid.hasMoved(to: CGPoint(x: 103, y: 62)))
    #expect(grid.hasMoved(to: CGPoint(x: 104, y: 64)))
}
