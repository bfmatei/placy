import CoreGraphics
import Foundation

/// The shape depends on the pages and not on the display. All pages share it, so changing pages never moves the grid.
public struct GridPanel: Equatable, Sendable {
    public let size: CGSize
    /// The cells.
    public let bounds: CGRect
    /// Right below the cells, and empty without any buttons.
    public let buttonRow: CGRect
    public let buttons: Int
    /// The marks that show which page is open come last. Empty if there's nothing to choose.
    public let pageRow: CGRect

    public init(pages: [GridPage], buttons: Int = 0, marks: Bool = true) {
        // More columns make it wider, so that cells look like windows instead of towers.
        let widest = pages.map { page in
            CGFloat(page.rows.map(\.columns.count).max() ?? 1) / CGFloat(page.rows.count)
        }.max()
        let ratio = min(max((widest ?? 1) * 1.1, 1.6), 3)
        let height = (25_920 / ratio).squareRoot().rounded()
        bounds = CGRect(x: 6, y: 6, width: (height * ratio).rounded(), height: height)
        self.buttons = buttons
        buttonRow = CGRect(x: bounds.minX, y: bounds.maxY, width: bounds.width, height: buttons > 0 ? 30 : 0)
        pageRow = CGRect(
            x: bounds.minX, y: buttonRow.maxY, width: bounds.width, height: marks && pages.count > 1 ? 18 : 0)
        size = CGSize(width: bounds.width + 12, height: pageRow.maxY + (pageRow.isEmpty ? 6 : 0))
    }

    /// Where to point for a page. The mark itself is smaller.
    public func frame(ofPage page: Int, of count: Int) -> CGRect {
        let width = min(24, pageRow.width / CGFloat(count))
        return CGRect(
            x: pageRow.midX + (CGFloat(page) - CGFloat(count) / 2) * width, y: pageRow.minY,
            width: width, height: pageRow.height)
    }

    public func frame(ofButton index: Int) -> CGRect {
        let width = buttonRow.width / CGFloat(max(buttons, 1))
        let left = (CGFloat(index) * width).rounded()
        let right = (CGFloat(index + 1) * width).rounded()
        return CGRect(
            x: buttonRow.minX + left, y: buttonRow.minY, width: right - left, height: buttonRow.height)
    }

    /// Centers the cells on the pointer without leaving the display.
    public func frame(at point: CGPoint, in area: CGRect) -> CGRect {
        let x = min(area.maxX - size.width, (point.x - bounds.midX).rounded())
        let y = min(area.maxY - size.height, (point.y - bounds.midY).rounded())
        return CGRect(origin: CGPoint(x: max(area.minX, x), y: max(area.minY, y)), size: size)
    }
}

/// Points are local to the flipped grid view. The visual gaps between cells
/// and buttons are clickable so crossing a divider never drops the selection.
public struct PrecisionGrid: Sendable {
    private enum Target {
        case cell(Int)
        case button(Int)
    }

    /// One press of an arrow key.
    public enum Step: Sendable { case left, right, up, down }

    public let pages: [GridPage]
    public let buttons: [GridButton]
    /// These are dimmed and ignore the pointer.
    public let unavailable: Set<GridButton.ID>
    public let panel: GridPanel
    public private(set) var page: Int {
        // The next page can have fewer cells.
        didSet { anchor = nil }
    }
    private var entryPoint: CGPoint
    private var start: Target?
    /// Where the pointer or the arrow keys are. As a point, it stays in its column on the way up and down.
    private var cursor: CGPoint?
    /// The cell where Shift and the arrow keys started.
    private var anchor: Int?
    private var lastScroll: (sign: FloatingPointSign, time: TimeInterval)?
    private var travel = CGPoint.zero
    private var lastTurn: (isSideways: Bool, sign: FloatingPointSign)?
    public var layout: GridPage { pages[page] }
    public var isDragging: Bool { start != nil }

    public init(
        pages: [GridPage], page: Int = 0, buttons: [GridButton] = [], unavailable: Set<GridButton.ID> = [],
        at point: CGPoint
    ) {
        self.pages = pages
        self.page = page
        self.buttons = buttons
        self.unavailable = unavailable
        panel = GridPanel(pages: pages, buttons: buttons.count)
        entryPoint = point
    }

    private func canTurn(at point: CGPoint) -> Bool {
        pages.count > 1 && !isDragging && CGRect(origin: .zero, size: panel.size).contains(point)
    }

    /// Scrolling down or to the right shows the next page, and the last page leads back to the first.
    private mutating func turn(_ sign: FloatingPointSign) {
        page = (page + (sign == .minus ? 1 : pages.count - 1)) % pages.count
    }

    /// One page per wheel burst. Reversing direction switches back immediately.
    public mutating func scroll(by delta: CGFloat, at point: CGPoint, time: TimeInterval) -> Bool {
        guard canTurn(at: point), delta != 0 else { return false }
        let previous = lastScroll
        lastScroll = (delta.sign, time)
        if let previous, previous.sign == delta.sign, time - previous.time < 0.25 { return false }
        turn(delta.sign)
        return true
    }

    /// Call this when fingers start to scroll on a trackpad.
    public mutating func beginSwipe() {
        travel = .zero
        lastTurn = nil
    }

    /// One page per swipe, however long it is. Fingers wobble as they land and lift, so it takes
    /// a clear movement to turn the page, and just as much in the other direction to turn it back.
    public mutating func swipe(x: CGFloat, y: CGFloat, at point: CGPoint) -> Bool {
        guard canTurn(at: point) else { return false }
        travel = CGPoint(x: travel.x + x, y: travel.y + y)
        let isSideways = lastTurn?.isSideways ?? (abs(travel.x) > abs(travel.y))
        let distance = isSideways ? travel.x : travel.y
        if distance.sign == lastTurn?.sign {
            // Measure the way back from the furthest point.
            travel = .zero
            return false
        }
        guard abs(distance) >= 30 else { return false }
        lastTurn = (isSideways, distance.sign)
        travel = .zero
        turn(distance.sign)
        return true
    }

    /// Opens the page whose mark is under the pointer. Returns false if there's none or it's already open.
    public mutating func turnToPage(at point: CGPoint) -> Bool {
        let marked = pages.indices.first { panel.frame(ofPage: $0, of: pages.count).contains(point) }
        guard !isDragging, let marked, marked != page else { return false }
        page = marked
        return true
    }

    /// From left to right, starting with the top row.
    private var targets: [(target: Target, frame: CGRect)] {
        layout.cells.enumerated().map { (.cell($0), $1.frame(in: panel.bounds)) }
            + buttons.indices.filter { !unavailable.contains(buttons[$0].id) }
            .map { (.button($0), panel.frame(ofButton: $0)) }
    }

    private func target(at point: CGPoint) -> Target? {
        targets.first { $0.frame.contains(point) }?.target
    }

    public mutating func beginDrag(at point: CGPoint) {
        start = target(at: point)
    }

    /// A drag can't cross between the cells and the buttons, or from one button to another.
    public func selection(at point: CGPoint) -> GridSelection? {
        guard let end = target(at: point) else { return nil }
        switch (start ?? end, end) {
        case (.cell(let first), .cell(let last)): return .region(layout.placement(from: first, to: last))
        case (.button(let pressed), .button(let button)) where pressed == button:
            return .button(buttons[button])
        default: return nil
        }
    }

    /// The grid opens under the pointer, so nothing is selected until it moves a little.
    public func hasMoved(to point: CGPoint) -> Bool {
        hypot(point.x - entryPoint.x, point.y - entryPoint.y) >= 5
    }

    /// From now on, the pointer has to move away from here to count.
    public mutating func rest(at point: CGPoint) { entryPoint = point }

    // MARK: Keyboard

    /// The arrow keys continue from where the pointer was last.
    public mutating func hover(at point: CGPoint) -> GridSelection? {
        cursor = point
        anchor = nil
        return selection(at: point)
    }

    /// Moves to the next cell or button. The first step picks the top-left cell. Extending covers
    /// every cell on the way, like a drag, so it stays away from the buttons.
    public mutating func move(_ step: Step, extending: Bool = false) {
        guard let cursor, let current = targets.first(where: { $0.frame.contains(cursor) }) else {
            self.cursor = targets.first.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
            return
        }
        guard extending, case .cell(let cell) = current.target else {
            anchor = nil
            self.cursor = closest(to: cursor, in: current.frame, step, among: targets.map(\.frame)) ?? cursor
            return
        }
        anchor = anchor ?? cell
        let cells = layout.cells.map { $0.frame(in: panel.bounds) }
        self.cursor = closest(to: cursor, in: current.frame, step, among: cells) ?? cursor
    }

    private func closest(
        to point: CGPoint, in frame: CGRect, _ step: Step, among frames: [CGRect]
    ) -> CGPoint? {
        let row = frames.filter { $0.minY == frame.minY }
        switch step {
        case .left: return row.last { $0.maxX <= frame.minX }.map { CGPoint(x: $0.midX, y: point.y) }
        case .right: return row.first { $0.minX >= frame.maxX }.map { CGPoint(x: $0.midX, y: point.y) }
        case .up, .down:
            let isUp = step == .up
            let ahead = frames.filter { isUp ? $0.maxY <= frame.minY : $0.minY >= frame.maxY }
            guard let top = isUp ? ahead.map(\.minY).max() : ahead.map(\.minY).min() else { return nil }
            func distance(_ frame: CGRect) -> CGFloat { max(frame.minX - point.x, point.x - frame.maxX, 0) }
            return ahead.filter { $0.minY == top }.min { distance($0) < distance($1) }.map {
                CGPoint(x: min(max(point.x, $0.minX), $0.maxX - 1), y: $0.midY)
            }
        }
    }

    /// Returns false if there's no other page.
    public mutating func turnPage(forward: Bool) -> Bool {
        guard pages.count > 1, !isDragging else { return false }
        turn(forward ? .minus : .plus)
        return true
    }

    /// What the pointer or the arrow keys are on.
    public var cursorSelection: GridSelection? {
        guard let anchor, let cursor, case .cell(let cell) = target(at: cursor) else {
            return cursor.flatMap(selection)
        }
        return .region(layout.placement(from: anchor, to: cell))
    }

    /// The same for VoiceOver.
    public var cursorName: String? {
        switch cursor.flatMap(target) {
        case .button(let index): return buttons[index].title
        case .cell(let cell):
            let name = layout.name(ofCell: cell)
            guard let anchor, anchor != cell else { return name }
            return "\(layout.name(ofCell: anchor)) to \(name)"
        case nil: return nil
        }
    }
}
