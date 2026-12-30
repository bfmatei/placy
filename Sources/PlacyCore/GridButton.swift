import CoreGraphics

/// A shortcut in the row under the cells. People can choose which ones to show.
public struct GridButton: Codable, Hashable, Identifiable, Sendable {
    public enum Action: Codable, Hashable, Sendable {
        case fullScreen, center, nextDisplay, restore
        case size(width: Int, height: Int)
        case area(Placement)
    }

    public static let limit = 5
    public static let sizeLimits = 200...8000
    public static let standard = [
        GridButton(id: 1, action: .fullScreen),
        GridButton(id: 2, name: "1080p", action: .size(width: 1920, height: 1080)),
        GridButton(id: 3, action: .nextDisplay),
        GridButton(id: 4, action: .restore),
    ]

    public let id: Int
    /// Only sizes and areas have one, and it can be empty.
    public var name: String
    public var action: Action

    public init(id: Int, name: String = "", action: Action) {
        self.id = id
        self.name = name
        self.action = action
    }

    /// Saved buttons could be damaged or edited by hand.
    public var isValid: Bool {
        switch action {
        case .size(let width, let height):
            Self.sizeLimits.contains(width) && Self.sizeLimits.contains(height)
        case .area(let area):
            area.left >= 0 && area.top >= 0 && area.right <= 1 && area.bottom <= 1
                && area.left < area.right && area.top < area.bottom
        default: true
        }
    }

    public var title: String {
        switch action {
        case .fullScreen: "Full screen"
        case .center: "Center"
        case .nextDisplay: "Next display"
        case .restore: "Restore"
        case .size(let width, let height): name.isEmpty ? "\(width)×\(height)" : name
        case .area: name.isEmpty ? "Area" : name
        }
    }

    /// The others show their title, or a picture of their area.
    public var symbol: String? {
        switch action {
        case .fullScreen: "arrow.up.left.and.arrow.down.right"
        case .center: "rectangle.center.inset.filled"
        case .nextDisplay: "display.2"
        case .restore: "arrow.uturn.backward"
        case .size, .area: nil
        }
    }

    /// Explains why the button does nothing for a window.
    public var problem: String {
        action == .restore
            ? "Restore: Placy hasn’t moved this window yet" : "\(title) doesn’t work for this window"
    }

    /// Explains the button for a display with this much room.
    public func hint(in area: CGRect) -> String {
        switch action {
        case .fullScreen: return "Full screen: every cell"
        case .center: return "Center: the middle of the display, in the same size"
        case .nextDisplay: return "Next display: the same spot there"
        case .restore: return "Restore: back to where the window was before Placy moved it"
        case .area: return "\(title): a saved part of the grid"
        case .size(let width, let height):
            let wanted = CGSize(width: width, height: height)
            let size = Placement.fit(wanted, in: area)
            return size == wanted
                ? "\(title): a centered \(width)×\(height) window, title bar included"
                : "\(title): \(width)×\(height) doesn’t fit here, so this is \(Int(size.width))×\(Int(size.height))"
        }
    }
}

/// What a click would choose: a range of cells or a button.
public enum GridSelection: Equatable, Sendable {
    case region(Placement)
    case button(GridButton)

    /// The cells to light. Full screen is a shortcut for all of them.
    public var cells: Placement? {
        switch self {
        case .region(let placement): placement
        case .button(let button):
            switch button.action {
            case .fullScreen: .fullScreen
            case .area(let area): area
            default: nil
            }
        }
    }
}

/// Where a selection puts a window.
public struct Spot: Equatable, Sendable {
    public let placement: Placement
    public let area: CGRect
    public let gap: CGFloat
    public var frame: CGRect { placement.frame(in: area, gap: gap) }
}

/// Everything besides the selection that decides where a window goes.
public struct Surroundings: Sendable {
    /// Where the window is now, if it says so.
    public let window: CGRect?
    /// The spot Placy chose for it, if it's still there.
    public let requested: CGRect?
    /// The display without the Dock and menu bar.
    public let area: CGRect
    /// The same for the next display, or nil if there's only one.
    public let nextArea: CGRect?
    public let gap: CGFloat
    public let pages: [GridPage]

    public init(
        window: CGRect?, requested: CGRect? = nil, area: CGRect, nextArea: CGRect? = nil, gap: CGFloat = 0,
        pages: [GridPage]
    ) {
        self.window = window
        self.requested = requested
        self.area = area
        self.nextArea = nextArea
        self.gap = gap
        self.pages = pages
    }

    /// Nil if there's nowhere to go, and always for Restore, which depends on the window's history.
    public func spot(for selection: GridSelection) -> Spot? {
        if let cells = selection.cells { return Spot(placement: cells, area: area, gap: gap) }
        guard case .button(let button) = selection else { return nil }
        switch button.action {
        case .size(let width, let height):
            // The exact size is the point, so it doesn't make room for gaps.
            let size = Placement.fit(CGSize(width: width, height: height), in: area)
            return Spot(placement: .centered(size, in: area), area: area, gap: 0)
        case .center:
            return window.map { Spot(placement: .centered($0.size, in: area), area: area, gap: 0) }
        case .nextDisplay:
            return nextSpot
        default:
            return nil
        }
    }

    /// A window that fills a spot on the grid fills the same one on the next display. Others keep their size.
    private var nextSpot: Spot? {
        guard let window, let nextArea else { return nil }
        if let cells = requested.flatMap(cells) ?? cells(filling: window) {
            return Spot(placement: cells, area: nextArea, gap: gap)
        }
        // Keep the same share of the free space on each side.
        func start(_ offset: CGFloat, _ free: CGFloat, _ nextFree: CGFloat) -> CGFloat {
            (free > 0 ? min(max(offset / free, 0), 1) * nextFree : nextFree / 2).rounded(.down)
        }
        let size = CGSize(
            width: min(window.width, nextArea.width), height: min(window.height, nextArea.height))
        let origin = CGPoint(
            x: nextArea.minX
                + start(window.minX - area.minX, area.width - window.width, nextArea.width - size.width),
            y: nextArea.minY
                + start(window.minY - area.minY, area.height - window.height, nextArea.height - size.height))
        return Spot(
            placement: Placement(CGRect(origin: origin, size: size), in: nextArea), area: nextArea, gap: 0)
    }

    private func cells(filling frame: CGRect) -> Placement? {
        for page in pages {
            let cells = page.cells
            for (index, first) in cells.enumerated() {
                for last in cells[index...] {
                    let placement = first.union(last)
                    if placement.frame(in: area, gap: gap).isWithinAPoint(of: frame) { return placement }
                }
            }
        }
        return nil
    }
}
