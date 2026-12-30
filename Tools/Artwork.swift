import AppKit
import ImageIO

// Renders the README previews with the same code as the app.
@main
struct Artwork {
    static func main() throws {
        let split = GridPage(
            id: 3, rows: [.init(height: 3, columns: [1, 2, 1]), .init(height: 2, columns: [1, 1, 1])])
        let pages: [(name: String, layout: GridPage, selection: Placement)] = [
            ("Grid", .eighths, GridPage.eighths.placement(from: 1, to: 6)),
            ("Sixths", .sixths, GridPage.sixths.placement(from: 1, to: 4)),
            ("Split", split, split.cell(1)),
        ]
        let buttons = GridButton.standard
        let panel = GridPanel(pages: pages.map(\.layout), buttons: buttons.count)
        for (index, page) in pages.enumerated() {
            for dark in [true, false] {
                let image = bitmap(width: Int(panel.size.width) * 2, height: Int(panel.size.height) * 2)
                image.scaleBy(x: 2, y: 2)
                let artwork = GridArtwork(dark: dark)
                artwork.drawBackground(panel.size, in: image)
                artwork.drawGrid(page.layout, in: panel.bounds, selection: page.selection, context: image)
                NSGraphicsContext.current = NSGraphicsContext(cgContext: image, flipped: true)
                for (index, button) in buttons.enumerated() {
                    artwork.drawButton(button, .normal, in: panel.frame(ofButton: index), context: image)
                }
                artwork.drawPages(pages.count, current: index, in: panel, context: image)
                let path = "Resources/\(page.name)\(dark ? "" : "Light").png"
                try png(image).write(to: URL(fileURLWithPath: path))
            }
        }
        try renderAppIcon()
    }

    /// `make artwork` packs the set with iconutil. It stores the 16 and 32 pixel sizes
    /// as ARGB, which macOS needs at 1x. PNGs in those slots show up as noise.
    static func renderAppIcon() throws {
        let folder = URL(fileURLWithPath: ".build/Placy.iconset")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let side = points * scale
                let canvas = bitmap(width: side, height: side)
                canvas.scaleBy(x: CGFloat(side) / 1024, y: CGFloat(side) / 1024)
                drawIcon(in: canvas)
                let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                try png(canvas).write(to: folder.appendingPathComponent(name))
            }
        }
    }

    private static func bitmap(width: Int, height: Int) -> CGContext {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        return context
    }

    private static func png(_ source: CGContext) throws -> Data {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil),
            let image = source.makeImage()
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }

    private static func drawIcon(in context: CGContext) {
        func box(_ bounds: CGRect, _ radius: CGFloat) -> CGPath {
            CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        func gradient(_ shape: CGPath, _ colors: [CGFloat]) {
            context.saveGState()
            context.addPath(shape)
            context.clip()
            let rect = shape.boundingBox
            let gradient = CGGradient(
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                colorComponents: colors, locations: [0, 1], count: 2)!
            context.drawLinearGradient(
                gradient, start: rect.origin, end: CGPoint(x: rect.midX, y: rect.maxY),
                options: [.drawsAfterEndLocation])
            context.restoreGState()
        }
        let base = box(CGRect(x: 100, y: 100, width: 824, height: 824), 184)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: CGColor(gray: 0, alpha: 0.32))
        context.addPath(base)
        context.fillPath()
        context.restoreGState()
        gradient(base, [0.28, 0.27, 0.25, 1, 0.09, 0.085, 0.08, 1])
        let window = box(CGRect(x: 200, y: 290, width: 624, height: 444), 86)
        gradient(window, [1, 0.82, 0.46, 1, 1, 0.61, 0.14, 1])
        let desktop = box(CGRect(x: 244, y: 334, width: 536, height: 356), 48)
        gradient(desktop, [0.095, 0.072, 0.042, 1, 0.24, 0.20, 0.15, 1])
        let column = box(CGRect(x: 390, y: 360, width: 244, height: 304), 30)
        gradient(column, [1, 0.79, 0.39, 1, 1, 0.65, 0.2, 1])
    }
}
