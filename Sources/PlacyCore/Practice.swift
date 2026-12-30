import CoreGraphics

/// A pretend display with one window, so people can try the grid before Placy can move real ones.
public struct Practice {
    public enum Lesson: CaseIterable, Sendable { case click, drag, scroll, button }

    public static let display = CGSize(width: 2560, height: 1600)
    /// Leaves room for the menu bar.
    public static let area = CGRect(x: 0, y: 50, width: 2560, height: 1550)
    public static let pages = [GridPage.eighths, .sixths]
    /// There's no other display to practice on.
    public static let buttons = GridButton.standard.filter { $0.action != .nextDisplay }
    public static let panel = GridPanel(pages: pages, buttons: buttons.count)

    public private(set) var window = CGRect(x: 700, y: 430, width: 1100, height: 760)
    /// Where the window would go, while the pointer is over a cell or button.
    public private(set) var preview: CGRect?
    public private(set) var learned: Set<Lesson> = []
    private var page = 0
    private var history = PlacementHistory<Int>()

    public init() {}

    /// Starts out away from the pointer, so pointing at a cell previews it right away.
    public var grid: PrecisionGrid {
        let restores = Self.buttons.filter { $0.action == .restore }
        return PrecisionGrid(
            pages: Self.pages, page: page, buttons: Self.buttons,
            unavailable: history.original(of: 0) == nil ? Set(restores.map(\.id)) : [],
            at: CGPoint(x: -100, y: -100))
    }

    public mutating func show(_ page: GridPage) {
        self.page = Self.pages.firstIndex(of: page) ?? 0
        learned.insert(.scroll)
    }

    public mutating func point(at selection: GridSelection?) {
        preview = selection.flatMap(frame)
    }

    /// Follows the same rules as the real grid.
    public mutating func choose(_ selection: GridSelection?) {
        preview = nil
        guard let selection, let frame = frame(for: selection) else { return }
        switch requested(by: selection) {
        case nil: history.forget(0)
        case frame: history.placed(0, requested: frame, before: window, after: frame)
        default: history.undone(0)
        }
        window = frame
        switch selection {
        case .button: learned.insert(.button)
        case .region(let cells): learned.insert(Self.pages[page].cells.contains(cells) ? .click : .drag)
        }
    }

    /// Nil for Restore.
    private func requested(by selection: GridSelection) -> CGRect? {
        Surroundings(window: window, area: Self.area, pages: Self.pages).spot(for: selection)?.frame
    }

    private func frame(for selection: GridSelection) -> CGRect? {
        guard let requested = requested(by: selection) else { return history.original(of: 0) }
        return history.undo(0, at: window, requesting: requested) ?? requested
    }
}
