import CoreGraphics
import Foundation

/// All layout math uses the Accessibility convention, with the origin at top left.
/// Edges are fractions of the display. Neighbors use the same number, so they always meet.
public struct Placement: Codable, Hashable, Sendable {
    public let left, top, right, bottom: CGFloat

    public static let fullScreen = Placement(left: 0, top: 0, right: 1, bottom: 1)

    /// `size`, or the largest one with the same shape if there isn't enough room.
    public static func fit(_ size: CGSize, in area: CGRect) -> CGSize {
        let scale = min(area.width / size.width, area.height / size.height)
        guard scale < 1 else { return size }
        return CGSize(
            width: (size.width * scale).rounded(.down), height: (size.height * scale).rounded(.down))
    }

    /// The middle of the area. A size that's too large is cut off.
    public static func centered(_ size: CGSize, in area: CGRect) -> Self {
        let size = CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
        // Start on whole points so rounding can't change the size.
        let origin = CGPoint(
            x: (area.midX - size.width / 2).rounded(.down), y: (area.midY - size.height / 2).rounded(.down))
        return Placement(CGRect(origin: origin, size: size), in: area)
    }

    init(left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    /// The part of the area that a frame covers.
    init(_ frame: CGRect, in area: CGRect) {
        self.init(
            left: (frame.minX - area.minX) / area.width, top: (frame.minY - area.minY) / area.height,
            right: (frame.maxX - area.minX) / area.width, bottom: (frame.maxY - area.minY) / area.height)
    }

    /// The smallest rectangle that covers both.
    public func union(_ other: Self) -> Self {
        Placement(
            left: min(left, other.left), top: min(top, other.top),
            right: max(right, other.right), bottom: max(bottom, other.bottom))
    }

    /// `gap` is the space between neighbors and around the edge of the display.
    public func frame(in area: CGRect, gap: CGFloat = 0) -> CGRect {
        // Each side of a gap takes half, and so does the edge of the display.
        let area = area.insetBy(dx: gap / 2, dy: gap / 2)
        // Round shared edges instead of dimensions so odd-sized desktops tile cleanly.
        let x1 = (area.minX + left * area.width).rounded()
        let y1 = (area.minY + top * area.height).rounded()
        let x2 = (area.minX + right * area.width).rounded()
        let y2 = (area.minY + bottom * area.height).rounded()
        // A thin cell can be smaller than the gap.
        return CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1).inset(by: gap / 2, leaving: 20)
    }

    /// Keep a window aligned to its chosen edge if the app enforces a size limit.
    public func origin(for actual: CGSize, in area: CGRect, gap: CGFloat = 0) -> CGPoint {
        let frame = frame(in: area, gap: gap)
        func offset(_ difference: CGFloat, _ center: CGFloat) -> CGFloat {
            if abs(center - 0.5) < 0.001 { return (difference / 2).rounded() }
            return center < 0.5 ? 0 : difference
        }
        return CGPoint(
            x: max(area.minX, frame.minX + offset(frame.width - actual.width, (left + right) / 2)),
            y: max(area.minY, frame.minY + offset(frame.height - actual.height, (top + bottom) / 2)))
    }

    /// Some apps report a window's old size for a moment after a change. Aligning by that would push the
    /// window off its spot, so this reads again until the size is the wanted one or stops changing.
    /// `wait` returns false when it's time to give up.
    public static func settledSize(
        from old: CGSize?, to wanted: CGSize, read: () -> CGSize?, wait: () -> Bool
    ) -> CGSize? {
        guard var size = read() else { return nil }
        // An app that keeps the old size looks just like a late one, so only that takes the whole time.
        while size != wanted, wait() {
            guard let next = read() else { return nil }
            let isSettled = next == size && next != old
            size = next
            if isSettled { break }
        }
        return size
    }
}

/// AppKit and Accessibility share an x axis and flip around the primary screen's top.
public struct Desktop: Sendable {
    public let primaryTop: CGFloat

    public init(primaryTop: CGFloat) {
        self.primaryTop = primaryTop
    }

    public func flip(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryTop - point.y)
    }

    public func flip(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }
}

extension CGRect {
    /// Leaves `rest` points of a side that's too short. `insetBy` returns an infinite rectangle for those.
    func inset(by amount: CGFloat, leaving rest: CGFloat) -> CGRect {
        func limited(_ side: CGFloat) -> CGFloat { min(amount, max(0, ((side - rest) / 2).rounded(.down))) }
        return insetBy(dx: limited(width), dy: limited(height))
    }

    /// Apps and WindowServer can round the same edge differently.
    public func isWithinAPoint(of other: CGRect) -> Bool {
        abs(minX - other.minX) <= 1 && abs(minY - other.minY) <= 1
            && abs(maxX - other.maxX) <= 1 && abs(maxY - other.maxY) <= 1
    }
}

/// Picking the spot a window already fills puts it back where it was before.
/// Restore goes further, to where it was before Placy first moved it.
public struct PlacementHistory<Window: Equatable> {
    private struct Move {
        let window: Window
        let requested, before, after: CGRect

        /// Some apps report their old frame for a moment, so the requested one counts too.
        func isStill(at frame: CGRect) -> Bool {
            after.isWithinAPoint(of: frame) || requested.isWithinAPoint(of: frame)
        }
    }

    private var moves: [Move] = []

    public init() {}

    /// Where the window goes back to, or nil if this is a new spot or the window has moved since.
    public func undo(_ window: Window, at current: CGRect, requesting requested: CGRect) -> CGRect? {
        guard let last = moves.last(where: { $0.window == window }), last.requested == requested,
            last.isStill(at: current)
        else { return nil }
        return last.before
    }

    /// The spot Placy chose for a window that's still there. Its real frame can differ a little,
    /// because some apps have a minimum size or only grow in steps.
    public func requested(for window: Window, at current: CGRect) -> CGRect? {
        moves.last { $0.window == window }.flatMap { $0.isStill(at: current) ? $0.requested : nil }
    }

    /// Where the window was before Placy first moved it. Placing it after a move by hand starts over from there.
    public func original(of window: Window) -> CGRect? { moves.first { $0.window == window }?.before }

    public mutating func placed(_ window: Window, requested: CGRect, before: CGRect, after: CGRect) {
        // Moving a window by hand starts its history over.
        if let last = moves.last(where: { $0.window == window }), !last.isStill(at: before) { forget(window) }
        guard !before.isWithinAPoint(of: requested) else { return }
        moves.append(Move(window: window, requested: requested, before: before, after: after))
        if moves.count > 200 { moves.removeFirst() }
    }

    public mutating func undone(_ window: Window) {
        if let index = moves.lastIndex(where: { $0.window == window }) { moves.remove(at: index) }
    }

    public mutating func forget(_ window: Window) {
        moves.removeAll { $0.window == window }
    }
}
