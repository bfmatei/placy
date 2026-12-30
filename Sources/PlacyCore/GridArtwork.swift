import CoreGraphics

/// The miniature screen uses the same top-left coordinate system as the real one.
public struct GridArtwork {
    public static let cornerRadius: CGFloat = 16
    public static var accent: CGColor { color(0xFFB343) }
    public enum ButtonState: Sendable { case normal, selected, disabled }

    private let dark: Bool
    private let highContrast: Bool

    public init(dark: Bool, highContrast: Bool = false) {
        self.dark = dark
        self.highContrast = highContrast
    }

    public func drawBackground(_ size: CGSize, in context: CGContext, translucent: Bool = false) {
        let bounds = CGRect(origin: .zero, size: size)
        let surface = dark ? 0x1C1C1B : 0xF5F4F1
        let rim = dark ? 0xB6B2A9 : 0x403A31
        let alpha: CGFloat = translucent && !highContrast ? 0.93 : 1
        context.addPath(rounded(bounds, Self.cornerRadius))
        context.setFillColor(color(surface, alpha))
        context.fillPath()
        context.addPath(rounded(bounds.insetBy(dx: 0.5, dy: 0.5), Self.cornerRadius - 0.5))
        context.setStrokeColor(color(rim, highContrast ? 0.85 : 0.28))
        context.setLineWidth(1)
        context.strokePath()
    }

    /// Marks below the grid show which page is open.
    public func drawPages(_ count: Int, current: Int, in panel: GridPanel, context: CGContext) {
        guard !panel.pageRow.isEmpty else { return }
        for page in 0..<count {
            let frame = panel.frame(ofPage: page, of: count)
            let mark = CGRect(x: frame.minX + 4, y: frame.midY - 3, width: frame.width - 8, height: 4)
            context.addPath(rounded(mark, 2))
            context.setFillColor(color(dark ? 0xD6CCBD : 0x382E21, page == current ? 0.95 : 0.3))
            context.fillPath()
        }
    }

    public func drawGrid(
        _ layout: GridPage, in grid: CGRect, selection: Placement? = nil, context: CGContext
    ) {
        let selected = selection?.frame(in: grid)
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineWidth(1)
        let cells = layout.cells.map { $0.frame(in: grid) }
        for frame in cells {
            if selected?.contains(frame) == true { continue }
            context.addPath(rounded(frame.inset(by: 2.5, leaving: 3), 7.5))
            context.setFillColor(color(dark ? 0x41413E : 0xDAD8D2))
            context.setStrokeColor(color(dark ? 0xD6CCBD : 0x382E21, highContrast ? 0.8 : 0.22))
            context.drawPath(using: .fillStroke)
        }

        guard let selected else { return }
        let outline = rounded(selected.inset(by: 3, leaving: 3), 7)
        context.setFillColor(Self.accent)
        context.setStrokeColor(color(dark ? 0xFFD58D : 0x955007))
        context.setLineWidth(2)
        context.addPath(outline)
        context.drawPath(using: .fillStroke)

        // Keep the cell boundaries visible within a single continuous selection.
        context.addPath(outline)
        context.clip()
        context.setStrokeColor(color(0x5D3400, highContrast ? 0.7 : 0.3))
        context.setLineWidth(1)
        context.setLineDash(phase: 0, lengths: [3, 3])
        for cell in cells {
            context.move(to: CGPoint(x: cell.minX + 0.5, y: cell.maxY))
            context.addLine(to: CGPoint(x: cell.minX + 0.5, y: cell.minY))
            context.move(to: CGPoint(x: cell.minX, y: cell.minY + 0.5))
            context.addLine(to: CGPoint(x: cell.maxX, y: cell.minY + 0.5))
        }
        context.strokePath()
    }

    /// Buttons share the cells' colors, with a lighter fill so they don't read as another row.
    func drawButton(_ frame: CGRect, _ state: ButtonState, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        if state == .selected {
            context.addPath(rounded(frame.insetBy(dx: 3, dy: 3), 7))
            context.setFillColor(Self.accent)
            context.setStrokeColor(color(dark ? 0xFFD58D : 0x955007))
            context.setLineWidth(2)
        } else {
            context.addPath(rounded(frame.insetBy(dx: 2.5, dy: 2.5), 7.5))
            let fill: CGFloat = state == .disabled ? 0.25 : 0.55
            context.setFillColor(color(dark ? 0x41413E : 0xDAD8D2, highContrast ? 1 : fill))
            context.setStrokeColor(color(dark ? 0xD6CCBD : 0x382E21, highContrast ? 0.8 : 0.22))
            context.setLineWidth(1)
        }
        context.drawPath(using: .fillStroke)
    }

    /// A tiny display with the area filled in.
    public func drawArea(_ area: Placement, in button: CGRect, _ state: ButtonState, context: CGContext) {
        let size = CGSize(width: 22, height: 14)
        let display = CGRect(
            x: (button.midX - size.width / 2).rounded(), y: (button.midY - size.height / 2).rounded(),
            width: size.width, height: size.height)
        context.setStrokeColor(labelColor(state))
        context.setFillColor(labelColor(state))
        context.setLineWidth(1)
        context.addPath(rounded(display.insetBy(dx: 0.5, dy: 0.5), 3))
        context.strokePath()
        context.addPath(rounded(area.frame(in: display.insetBy(dx: 2, dy: 2)), 1))
        context.fillPath()
    }

    func labelColor(_ state: ButtonState) -> CGColor {
        switch state {
        case .selected: color(0x3D2200)
        case .normal: color(dark ? 0xE6E1D8 : 0x2F2A24)
        case .disabled: color(dark ? 0xE6E1D8 : 0x2F2A24, highContrast ? 0.6 : 0.3)
        }
    }
}

private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

/// CoreGraphics stops the app if the corners don't fit, so thin cells get smaller ones.
private func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    let radius = min(radius, rect.width / 2, rect.height / 2)
    return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}
