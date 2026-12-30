import CoreGraphics
import Foundation
import PlacyCore
import Testing

/// Two columns above three, with a taller top row.
let splitPage = GridPage(
    id: 3, rows: [.init(height: 3, columns: [1, 1]), .init(height: 2, columns: [1, 1, 1])])
let testPages = [GridPage.eighths, .sixths, splitPage]
/// The first cell is as small as they get.
let thinPage: GridPage = {
    var page = GridPage(id: 4, columns: 4, rows: 2)
    page.move(.init(row: 0, column: nil), to: 0.05, everyRow: true)
    page.move(.init(row: 0, column: 0), to: 0.05, everyRow: true)
    return page
}()

@Test(arguments: testPages, [CGFloat(0), 12])
func cellsMeetOnOddSizedDisplaysAndLeaveEqualGaps(_ layout: GridPage, gap: CGFloat) {
    for area in [
        CGRect(x: -1729, y: -767, width: 1729, height: 1001),
        CGRect(x: 0, y: 30, width: 5120, height: 2130),
    ] {
        var cells = layout.cells.map { $0.frame(in: area, gap: gap) }[...]
        var top = area.minY
        for row in layout.rows {
            let frames = Array(cells.prefix(row.columns.count))
            cells = cells.dropFirst(row.columns.count)
            #expect(frames[0].minX == area.minX + gap)
            #expect(frames.last?.maxX == area.maxX - gap)
            for (left, right) in zip(frames, frames.dropFirst()) { #expect(left.maxX + gap == right.minX) }
            for frame in frames {
                #expect(frame.minY == top + gap)
                #expect(frame.maxY == frames[0].maxY)
            }
            top = frames[0].maxY
        }
        #expect(top == area.maxY - gap)
        #expect(cells.isEmpty)
    }
}

@Test func sixthsAndEighthsOnAnUltrawide() {
    let area = CGRect(x: 0, y: 30, width: 5120, height: 2130)
    #expect(GridPage.eighths.cell(7).frame(in: area) == CGRect(x: 3840, y: 1095, width: 1280, height: 1065))
    #expect(GridPage.sixths.cell(0).frame(in: area) == CGRect(x: 0, y: 30, width: 1707, height: 1065))
    #expect(GridPage.sixths.cell(4).frame(in: area) == CGRect(x: 1707, y: 1095, width: 1706, height: 1065))
    #expect(GridPage.sixths.cell(5).frame(in: area) == CGRect(x: 3413, y: 1095, width: 1707, height: 1065))
    #expect(
        GridPage.sixths.placement(from: 4, to: 0).frame(in: area)
            == CGRect(x: 0, y: 30, width: 3413, height: 2130))
}

@Test func appKitAndAccessibilityUseTheSamePrimaryScreen() {
    let desktop = Desktop(primaryTop: 1080)
    let above = CGRect(x: -250, y: 1080, width: 1440, height: 870)
    #expect(desktop.flip(above) == CGRect(x: -250, y: -870, width: 1440, height: 870))
    #expect(desktop.flip(desktop.flip(above)) == above)
    #expect(desktop.flip(CGPoint(x: -100, y: -200)) == CGPoint(x: -100, y: 1280))
}

@Test func fixedSizesAreExactAndCentered() {
    let size = CGSize(width: 1920, height: 1080)
    let ultrawide = CGRect(x: 0, y: 30, width: 5120, height: 2130)
    let hd = Placement.centered(size, in: ultrawide)
    #expect(hd.frame(in: ultrawide) == CGRect(x: 1600, y: 555, width: 1920, height: 1080))

    for area in [
        CGRect(x: -2559, y: -1417, width: 2559, height: 1415),
        CGRect(x: -1728.5, y: 24.5, width: 2561, height: 1417),
        CGRect(x: 3008, y: -413, width: 1921, height: 1081),
    ] {
        let frame = Placement.centered(size, in: area).frame(in: area)
        #expect(frame.size == size)
        #expect(area.contains(frame))
        #expect(abs(frame.midX - area.midX) <= 0.5 && abs(frame.midY - area.midY) <= 0.5)
    }

    // The menu bar takes some of a full HD display, and laptops are smaller. The shape stays the same.
    let small = [
        (CGRect(x: 0, y: 30, width: 1920, height: 1050), CGRect(x: 27, y: 30, width: 1866, height: 1050)),
        (CGRect(x: 0, y: 37, width: 1512, height: 945), CGRect(x: 0, y: 84, width: 1512, height: 850)),
    ]
    for (area, expected) in small {
        #expect(Placement.centered(Placement.fit(size, in: area), in: area).frame(in: area) == expected)
    }
    #expect(Placement.fit(size, in: ultrawide) == size)

    // An app with a larger minimum size stays centered.
    let area = CGRect(x: -5121, y: 30, width: 5121, height: 2131)
    let odd = Placement.centered(size, in: area)
    let frame = odd.frame(in: area)
    #expect(
        odd.origin(for: CGSize(width: 2000, height: 1200), in: area)
            == CGPoint(x: frame.minX - 40, y: frame.minY - 60))
}

@Test func cellsLookLikeWindowsInsteadOfTowers() {
    let shapes = [(3, 2), (4, 2), (5, 2), (6, 2), (2, 1), (2, 4), (1, 3)]
    for (columns, rows) in shapes {
        let page = GridPage(id: 1, columns: columns, rows: rows)
        // Another page can only make the panel wider.
        for pages in [[page], [page, .eighths]] {
            let cell = page.cell(0).frame(in: GridPanel(pages: pages).bounds)
            #expect(cell.width >= cell.height, "\(page.name)")
        }
    }
    #expect(GridPanel(pages: [.eighths, .sixths]).bounds.size == CGSize(width: 240, height: 109))
}

@Test(arguments: [
    CGSize(width: 5120, height: 2160), CGSize(width: 1512, height: 982), CGSize(width: 1080, height: 1920),
])
func panelStaysOnItsDisplay(_ display: CGSize) {
    let screen = CGRect(origin: CGPoint(x: -display.width, y: 24), size: display)
    let panel = GridPanel(pages: testPages, buttons: GridButton.limit)
    let rows = panel.bounds.union(panel.buttonRow).union(panel.pageRow)
    #expect(CGRect(origin: .zero, size: panel.size).contains(rows))
    for x in [screen.minX, screen.midX, screen.maxX - 1] {
        for y in [screen.minY, screen.midY, screen.maxY - 1] {
            let point = CGPoint(x: x, y: y)
            let frame = panel.frame(at: point, in: screen)
            #expect(screen.contains(frame))
            #expect(frame.contains(point))
        }
    }
}

@Test func minimumSizesStayAnchoredToTheSelectedEdge() {
    let area = CGRect(x: -1600, y: 30, width: 1600, height: 900)
    let size = CGSize(width: 940, height: 500)
    for layout in [GridPage.eighths, .sixths] {
        let columns = layout.rows[0].columns.count
        let topRight = layout.cell(columns - 1)
        let bottomRight = layout.cell(layout.indices.count - 1)
        let bottomCenter = layout.placement(from: columns + 1, to: layout.indices.count - 2)
        #expect(layout.cell(0).origin(for: size, in: area) == area.origin)
        #expect(topRight.origin(for: size, in: area) == CGPoint(x: -940, y: 30))
        #expect(bottomCenter.origin(for: size, in: area) == CGPoint(x: -1270, y: 430))
        #expect(bottomRight.origin(for: size, in: area) == CGPoint(x: -940, y: 430))
        #expect(bottomRight.origin(for: CGSize(width: 2000, height: 1100), in: area) == area.origin)
        #expect(bottomRight.origin(for: size, in: area, gap: 10) == CGPoint(x: -950, y: 420))
    }
}

@Test(arguments: [
    CGRect(x: 0, y: 25, width: 1440, height: 875), CGRect(x: 0, y: 25, width: 1280, height: 775),
    CGRect(x: 0, y: 37, width: 1470, height: 919),
])
func aLargeGapLeavesSomethingOfThinCells(_ area: CGRect) {
    for cell in thinPage.cells {
        let frame = cell.frame(in: area, gap: 40)
        #expect(area.contains(frame))
        #expect(frame.width >= 20 && frame.height >= 20)
    }
    // Where there's room, the gap is as large as it should be.
    #expect(thinPage.cell(7).frame(in: area, gap: 40).maxX == area.maxX - 40)
}

@Test func windowsAreAlignedByTheirNewSize() {
    let old = CGSize(width: 1200, height: 700)
    let wanted = CGSize(width: 720, height: 875)
    let smallest = CGSize(width: 940, height: 875)
    /// Plays back what an app reports. The last size stays.
    func settle(_ reports: CGSize?..., tries: Int = 15) -> (size: CGSize?, waits: Int) {
        var reports = reports
        var waits = 0
        let size = Placement.settledSize(from: old, to: wanted) {
            reports.count > 1 ? reports.removeFirst() : reports[0]
        } wait: {
            waits += 1
            return waits <= tries
        }
        return (size, waits)
    }
    #expect(settle(wanted).waits == 0)
    // Some apps are late, and others get there in steps.
    #expect(settle(old, old, old, wanted).size == wanted)
    #expect(settle(old, CGSize(width: 900, height: 800), CGSize(width: 760, height: 850), wanted).size == wanted)
    // One with a minimum size answers right away, unless the window already had that size.
    let limited = settle(smallest)
    #expect(limited.size == smallest && limited.waits == 1)
    #expect(settle(old).size == old)
    // A window that closed, or an app that hangs, doesn't get another try.
    let closed = settle(old, nil)
    #expect(closed.size == nil && closed.waits == 1)
}

@Test func everyCellHasItsOwnName() {
    #expect(GridPage.eighths.name(ofCell: 5) == "Bottom row, column 2 of 4")
    #expect(splitPage.name(ofCell: 4) == "Bottom row, column 3 of 3")
    let rows = GridPage(id: 1, columns: 1, rows: 3)
    #expect(rows.indices.map(rows.name(ofCell:)) == ["Top row", "Middle row", "Bottom row"])
    #expect(GridPage(id: 1, columns: 2, rows: 4).name(ofCell: 3) == "Row 2, column 2 of 2")
    #expect(GridPage(id: 1, columns: 3, rows: 1).name(ofCell: 1) == "Column 2 of 3")
    #expect(GridPage(id: 1, columns: 1, rows: 1).name(ofCell: 0) == "Whole display")
    for page in testPages { #expect(Set(page.indices.map(page.name(ofCell:))).count == page.indices.count) }
}

@Test func draggingALineResizesOnlyItsNeighbors() {
    var page = GridPage(id: 1, columns: 3, rows: 2)
    let first = GridPage.Divider(row: 1, column: 0)
    page.move(first, to: 0.26, everyRow: false)
    #expect(page.position(of: first) == 0.25)
    #expect(abs(page.position(of: .init(row: 1, column: 1)) - 2 / 3) < 0.0001)
    #expect(page.rows[0].columns == [1, 1, 1])
    #expect(!page.rowsMatch)

    // Thirds are as easy to hit as 5% steps, and a cell never disappears.
    page.move(first, to: 0.34, everyRow: true)
    #expect(abs(page.position(of: first) - 1 / 3) < 0.0001)
    #expect(page.rowsMatch)
    page.move(first, to: 5, everyRow: true)
    #expect(page.position(of: first) == 0.6)

    page.move(.init(row: 0, column: nil), to: 0.7, everyRow: true)
    #expect(abs(page.cell(0).bottom - 0.7) < 0.0001)
    #expect(page.dividers.count == 5)
    #expect(page.isValid)
}

@Test func rowsKeepTheirColumnsWhenTheirNumberChanges() {
    var page = splitPage
    page.setRows(3)
    #expect(page.rows.map(\.columns.count) == [2, 3, 3])
    #expect(page.name == "2 over 3 over 3")
    page.setRows(1)
    page.setColumns(5)
    #expect(page.name == "5×1")
    #expect(!GridPage(id: 1, rows: []).isValid)
    #expect(!GridPage(id: 1, rows: [.init(columns: [1, 0])]).isValid)
}

@Test func pickingTheSameSpotAgainPutsAWindowBack() {
    var history = PlacementHistory<String>()
    let floating = CGRect(x: 40, y: 60, width: 700, height: 500)
    let left = CGRect(x: 0, y: 30, width: 800, height: 900)
    let right = CGRect(x: 800, y: 30, width: 800, height: 900)
    #expect(history.undo("a", at: floating, requesting: left) == nil)
    history.placed("a", requested: left, before: floating, after: left)
    history.placed("a", requested: right, before: left, after: right)
    #expect(history.undo("a", at: right, requesting: left) == nil)
    #expect(history.undo("b", at: right, requesting: right) == nil)

    #expect(history.undo("a", at: right, requesting: right) == left)
    history.undone("a")
    #expect(history.undo("a", at: left, requesting: left) == floating)

    // Some apps move a moment later, so the frame read right after placing is still the old one.
    history.placed("slow", requested: left, before: floating, after: floating)
    #expect(history.undo("slow", at: left, requesting: left) == floating)

    // Moving the window by hand starts over.
    #expect(history.undo("a", at: floating, requesting: left) == nil)
    history.placed("a", requested: right, before: floating, after: right)
    history.undone("a")
    #expect(history.undo("a", at: left, requesting: left) == nil)
}

@Test func restoreGoesBackToBeforePlacyFirstMovedTheWindow() {
    var history = PlacementHistory<String>()
    let floating = CGRect(x: 40, y: 60, width: 700, height: 500)
    let left = CGRect(x: 0, y: 30, width: 800, height: 900)
    let right = CGRect(x: 800, y: 30, width: 800, height: 900)
    #expect(history.original(of: "a") == nil)
    history.placed("a", requested: left, before: floating, after: left)
    // Accessibility can report fractional edges for the frame Placy just set.
    history.placed("a", requested: right, before: left.offsetBy(dx: 0.5, dy: -0.5), after: right)
    #expect(history.original(of: "a") == floating)
    #expect(history.original(of: "b") == nil)

    // After a move by hand, that's the new original.
    let moved = CGRect(x: 300, y: 200, width: 1000, height: 800)
    history.placed("a", requested: left, before: moved, after: left)
    #expect(history.original(of: "a") == moved)
    history.forget("a")
    #expect(history.original(of: "a") == nil)
}
