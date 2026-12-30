import AppKit

extension GridArtwork {
    /// Draws a button and what's on it. AppKit draws symbols and text, so `context` has to be its current one.
    public func drawButton(_ button: GridButton, _ state: ButtonState, in frame: CGRect, context: CGContext) {
        drawButton(frame, state, in: context)
        if case .area(let area) = button.action, button.name.isEmpty {
            drawArea(area, in: frame, state, context: context)
        } else {
            drawLabel(of: button, in: frame, color: NSColor(cgColor: labelColor(state)) ?? .labelColor)
        }
    }

    /// Falls back to the title if a symbol is missing, as the menu bar icon does.
    private func drawLabel(of button: GridButton, in frame: CGRect, color: NSColor) {
        let configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        if let name = button.symbol,
            let image = NSImage(systemSymbolName: name, accessibilityDescription: button.title)?
                .withSymbolConfiguration(configuration)
        {
            let size = image.size
            let origin = CGPoint(
                x: (frame.midX - size.width / 2).rounded(), y: (frame.midY - size.height / 2).rounded())
            image.draw(
                in: CGRect(origin: origin, size: size), from: .zero,
                operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        func title(_ size: CGFloat) -> NSAttributedString {
            NSAttributedString(
                string: button.title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: color,
                    .paragraphStyle: style,
                ])
        }
        // Long names shrink before they're cut off. The tooltip has all of it.
        let room = frame.width - 8
        let sizes = stride(from: CGFloat(11), through: 7.5, by: -0.5)
        let label = sizes.lazy.map(title).first { $0.size().width <= room } ?? title(7.5)
        let height = label.size().height.rounded(.up)
        label.draw(
            in: CGRect(
                x: frame.minX + 4, y: (frame.midY - height / 2).rounded(), width: room, height: height))
    }
}
