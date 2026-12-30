import CoreGraphics
import Foundation
import PlacyCore
import Testing

private let laptop = CGRect(x: 0, y: 37, width: 1512, height: 945)
private let ultrawide = CGRect(x: 1512, y: -500, width: 5120, height: 2130)

private func spot(
    _ action: GridButton.Action, window: CGRect? = nil, area: CGRect = ultrawide, next: CGRect? = nil,
    gap: CGFloat = 0
) -> Spot? {
    Surroundings(window: window, area: area, nextArea: next, gap: gap, pages: testPages)
        .spot(for: .button(GridButton(id: 1, action: action)))
}

@Test func onlySpotsOnTheGridLeaveRoomForGaps() throws {
    for page in testPages { #expect(page.placement(from: 0, to: page.indices.count - 1) == .fullScreen) }
    #expect(spot(.fullScreen, gap: 10)?.frame == ultrawide.insetBy(dx: 10, dy: 10))
    let half = GridPage.eighths.placement(from: 0, to: 5)
    #expect(spot(.area(half), gap: 10)?.frame == half.frame(in: ultrawide, gap: 10))
    let hd = try #require(spot(.size(width: 1920, height: 1080), gap: 10))
    #expect(hd.frame.size == CGSize(width: 1920, height: 1080))
    // Restore depends on the window's history instead.
    #expect(spot(.restore, window: laptop) == nil)
}

@Test func sizesWorkOnDisplaysThatAreTooSmall() throws {
    let hd = GridButton.standard[1]
    let frame = try #require(spot(hd.action, area: laptop)).frame
    #expect(laptop.contains(frame))
    #expect(frame.width == laptop.width)
    #expect(abs(frame.width / frame.height - 16 / 9) < 0.01)
    #expect(hd.hint(in: ultrawide) == "1080p: a centered 1920×1080 window, title bar included")
    #expect(hd.hint(in: laptop) == "1080p: 1920×1080 doesn’t fit here, so this is 1512×850")
}

@Test func centerKeepsTheSizeOfTheWindow() {
    let window = CGRect(x: 1600, y: -400, width: 801, height: 601)
    let centered = spot(.center, window: window)?.frame
    #expect(centered == CGRect(x: 3671, y: 264, width: 801, height: 601))
    #expect(spot(.center, window: ultrawide.insetBy(dx: -50, dy: -50))?.frame == ultrawide)
    #expect(spot(.center) == nil)
}

@Test func nextDisplayKeepsTheSpotOnTheGrid() throws {
    for gap: CGFloat in [0, 10] {
        for page in testPages {
            for cells in [page.cell(0), page.placement(from: 1, to: page.indices.count - 1)] {
                let window = cells.frame(in: laptop, gap: gap)
                let next = spot(.nextDisplay, window: window, area: laptop, next: ultrawide, gap: gap)
                #expect(next?.frame == cells.frame(in: ultrawide, gap: gap))
            }
        }
    }
    #expect(spot(.nextDisplay, window: laptop, area: laptop) == nil)
    #expect(spot(.nextDisplay, area: laptop, next: ultrawide) == nil)
}

@Test func nextDisplayRemembersTheSpotOfAppsThatRoundTheirSize() {
    let half = GridPage.eighths.placement(from: 0, to: 5)
    let requested = half.frame(in: laptop)
    // Terminals only grow by whole characters.
    let actual = CGRect(x: 0, y: 37, width: requested.width - 6, height: requested.height - 9)
    var history = PlacementHistory<Int>()
    history.placed(0, requested: requested, before: CGRect(x: 90, y: 90, width: 400, height: 300), after: actual)
    func next(from window: CGRect) -> CGRect? {
        Surroundings(
            window: window, requested: history.requested(for: 0, at: window), area: laptop, nextArea: ultrawide,
            pages: testPages
        ).spot(for: .button(GridButton(id: 1, action: .nextDisplay)))?.frame
    }
    #expect(next(from: actual) == half.frame(in: ultrawide))
    // After a move by hand, it's not in that spot anymore.
    #expect(next(from: actual.offsetBy(dx: 80, dy: 0))?.size == actual.size)
}

@Test func otherWindowsKeepTheirSizeOnTheNextDisplay() throws {
    func move(_ window: CGRect, _ area: CGRect, _ next: CGRect) throws -> CGRect {
        try #require(spot(.nextDisplay, window: window, area: area, next: next)).frame
    }
    // A third of the free space is on the left, and all of it is above.
    let low = CGRect(x: 304, y: 382, width: 600, height: 600)
    #expect(try move(low, laptop, ultrawide) == CGRect(x: 3018, y: 1030, width: 600, height: 600))
    // Whatever doesn't fit is cut off, and windows that hang over the edge come back.
    let wide = CGRect(x: 1400, y: -500, width: 3000, height: 700)
    #expect(try move(wide, ultrawide, laptop) == CGRect(x: 0, y: 37, width: 1512, height: 700))
}

@Test func savedButtonsSurviveARoundTripAndDamagedOnesAreDropped() throws {
    let area = GridButton(id: 5, name: "Reading", action: .area(GridPage.sixths.cell(1)))
    let buttons = GridButton.standard + [area]
    let copy = try JSONDecoder().decode([GridButton].self, from: JSONEncoder().encode(buttons))
    #expect(copy == buttons)
    #expect(buttons.allSatisfy { $0.isValid })
    #expect(!GridButton(id: 1, action: .size(width: 0, height: 900)).isValid)
    #expect(!GridButton(id: 1, action: .size(width: 900, height: 90_000)).isValid)
    #expect(area.title == "Reading")
    #expect(GridButton(id: 1, action: .size(width: 1440, height: 900)).title == "1440×900")
}
