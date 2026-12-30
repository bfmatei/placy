import CoreGraphics
import PlacyCore
import Testing

@Test func practiceWindowFollowsTheGridAndTicksOffEachLesson() {
    var practice = Practice()
    let start = practice.window
    let restore = Practice.buttons[2]
    #expect(restore.action == .restore)
    #expect(practice.grid.unavailable == [restore.id])

    let cell = GridSelection.region(GridPage.eighths.cell(0))
    let corner = CGRect(x: 0, y: 50, width: 640, height: 775)
    practice.point(at: cell)
    #expect(practice.preview == corner)
    #expect(practice.window == start)
    practice.choose(cell)
    #expect(practice.preview == nil)
    #expect(practice.window == corner)
    #expect(practice.learned == [.click])

    // The same spot again puts it back, like the real grid.
    practice.choose(cell)
    #expect(practice.window == start)
    practice.choose(cell)

    practice.show(.sixths)
    #expect(practice.grid.layout == .sixths)
    practice.choose(.region(GridPage.sixths.placement(from: 1, to: 4)))
    #expect(practice.learned == [.click, .scroll, .drag])

    practice.choose(.button(Practice.buttons[1]))
    #expect(practice.window.size == CGSize(width: 1920, height: 1080))
    #expect(practice.learned == Set(Practice.Lesson.allCases))
    #expect(practice.grid.unavailable.isEmpty)
    practice.choose(.button(restore))
    #expect(practice.window == start)
    #expect(practice.grid.unavailable == [restore.id])

    // Letting go outside the grid changes nothing.
    practice.choose(nil)
    #expect(practice.window == start)
}
