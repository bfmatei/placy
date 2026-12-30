import CoreGraphics
import Foundation

/// One page of the grid. Each row has its own height and columns, so the bottom
/// row can be split differently from the top.
public struct GridPage: Codable, Hashable, Identifiable, Sendable {
    /// Sizes are relative: [1, 1, 1] is three equal columns and [1, 2, 1] is 25/50/25.
    public struct Row: Codable, Hashable, Sendable {
        public var height: Double
        public var columns: [Double]

        public init(height: Double = 1, columns: [Double]) {
            self.height = height
            self.columns = columns
        }
    }

    /// A line between two cells, or between two rows when `column` is nil.
    public struct Divider: Hashable, Sendable {
        public let row: Int
        public let column: Int?

        public init(row: Int, column: Int?) {
            self.row = row
            self.column = column
        }
    }

    public static let rowLimits = 1...4
    public static let columnLimits = 1...8
    public static let eighths = GridPage(id: 1, columns: 4, rows: 2)
    public static let sixths = GridPage(id: 2, columns: 3, rows: 2)

    public let id: Int
    public var rows: [Row]

    public init(id: Int, rows: [Row]) {
        self.id = id
        self.rows = rows
    }

    public init(id: Int, columns: Int, rows: Int) {
        self.init(id: id, rows: Array(repeating: Row(columns: Self.even(columns)), count: rows))
    }

    /// Saved pages could be damaged or edited by hand.
    public var isValid: Bool {
        Self.rowLimits.contains(rows.count)
            && rows.allSatisfy { row in
                Self.columnLimits.contains(row.columns.count)
                    && ([row.height] + row.columns).allSatisfy { $0 > 0 && $0.isFinite }
            }
    }

    /// "4×2", or "2 over 3" when the rows differ.
    public var name: String {
        let counts = rows.map(\.columns.count)
        return Set(counts).count == 1
            ? "\(counts[0])×\(counts.count)" : counts.map(String.init).joined(separator: " over ")
    }

    /// "Row 2" only when there are too many rows to name.
    public func name(ofRow row: Int) -> String {
        switch (row, rows.count) {
        case (0, _): "Top row"
        case (let row, let count) where row == count - 1: "Bottom row"
        case (_, 3): "Middle row"
        default: "Row \(row + 1)"
        }
    }

    /// What VoiceOver calls a cell, such as "Top row, column 2 of 4".
    public func name(ofCell index: Int) -> String {
        var column = index
        var row = 0
        while column >= rows[row].columns.count {
            column -= rows[row].columns.count
            row += 1
        }
        let count = rows[row].columns.count
        if rows.count == 1 { return count == 1 ? "Whole display" : "Column \(column + 1) of \(count)" }
        return name(ofRow: row) + (count == 1 ? "" : ", column \(column + 1) of \(count)")
    }

    // MARK: Cells

    public var indices: Range<Int> { 0..<rows.reduce(0) { $0 + $1.columns.count } }

    /// Every cell from left to right, starting with the top row.
    public var cells: [Placement] {
        let y = rowEdges
        return rows.indices.flatMap { row in
            let x = Self.edges(rows[row].columns)
            return rows[row].columns.indices.map {
                Placement(left: x[$0], top: y[row], right: x[$0 + 1], bottom: y[row + 1])
            }
        }
    }

    public func cell(_ index: Int) -> Placement { cells[index] }

    public func placement(from first: Int, to last: Int) -> Placement {
        cells[first].union(cells[last])
    }

    // MARK: Editing

    public var rowsMatch: Bool { rows.allSatisfy { $0.columns == rows[0].columns } }

    /// Rows return to equal heights. New ones copy the columns of the last row.
    public mutating func setRows(_ count: Int) {
        rows = (0..<count).map { Row(columns: rows[min($0, rows.count - 1)].columns) }
    }

    /// Columns return to equal widths. Leave out `row` to change every row.
    public mutating func setColumns(_ count: Int, inRow row: Int? = nil) {
        for index in rows.indices where row == nil || row == index {
            rows[index].columns = Self.even(count)
        }
    }

    /// Where each row starts, and where the last one ends.
    public var rowEdges: [CGFloat] { Self.edges(rows.map(\.height)) }

    public var dividers: [Divider] {
        rows.indices.flatMap { row in
            rows[row].columns.indices.dropLast().map { Divider(row: row, column: $0) }
                + (row < rows.count - 1 ? [Divider(row: row, column: nil)] : [])
        }
    }

    public func position(of divider: Divider) -> CGFloat {
        let sizes = divider.column == nil ? rows.map(\.height) : rows[divider.row].columns
        return Self.edges(sizes)[(divider.column ?? divider.row) + 1]
    }

    /// `everyRow` keeps the columns of all rows lined up.
    public mutating func move(_ divider: Divider, to position: CGFloat, everyRow: Bool) {
        if let column = divider.column {
            let columns = Self.moveEdge(after: column, to: position, in: rows[divider.row].columns)
            for index in rows.indices where everyRow || index == divider.row { rows[index].columns = columns }
        } else {
            let heights = Self.moveEdge(after: divider.row, to: position, in: rows.map(\.height))
            for index in rows.indices { rows[index].height = heights[index] }
        }
    }

    private static func even(_ count: Int) -> [Double] { Array(repeating: 1, count: count) }

    private static func edges(_ sizes: [Double]) -> [CGFloat] {
        let total = sizes.reduce(0, +)
        var sum = 0.0
        return [0]
            + sizes.map {
                sum += $0
                return CGFloat(sum / total)
            }
    }

    /// Snaps to 5% steps and thirds, and leaves at least 5% on both sides.
    private static func moveEdge(after index: Int, to position: CGFloat, in sizes: [Double]) -> [Double] {
        var lines = edges(sizes)
        let lowest = lines[index] + 0.0499
        let highest = lines[index + 2] - 0.0499
        let stops: [CGFloat] = (1...19).map { CGFloat($0) / 20 } + [1.0 / 3, 2.0 / 3]
        let allowed = stops.filter { $0 >= lowest && $0 <= highest }
        guard let stop = allowed.min(by: { abs($0 - position) < abs($1 - position) }) else { return sizes }
        lines[index + 1] = stop
        return zip(lines, lines.dropFirst()).map { Double($1 - $0) }
    }
}
