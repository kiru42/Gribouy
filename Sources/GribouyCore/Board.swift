import CoreGraphics
import Foundation

/// The pages of one screen's whiteboard. The first one is 0.
public struct BoardPages: Equatable, Sendable {
    public private(set) var current = 0
    public private(set) var count: Int

    public init(count: Int = 1) { self.count = max(1, count) }

    public var isLast: Bool { current == count - 1 }

    /// After the last page comes a new one, unless the last one is still blank.
    public func hasNext(isBlank: Bool) -> Bool { !isLast || !isBlank }

    public mutating func next(isBlank: Bool) -> Bool {
        guard hasNext(isBlank: isBlank) else { return false }
        if isLast { count += 1 }
        current += 1
        return true
    }

    /// Leaving a last page that stayed blank removes it.
    public mutating func previous(isBlank: Bool) -> Bool {
        guard current > 0 else { return false }
        if isLast, isBlank { count -= 1 }
        current -= 1
        return true
    }

    /// The name of a page's drawings, next to `display` for the ones made over the apps.
    public static func key(display: String, page: Int) -> String { "\(display)-board-\(page + 1)" }
}

public struct BoardStyle: Equatable, Sendable {
    public var theme: BoardTheme
    public var pattern: BoardPattern
    public var spacing: CGFloat

    public init(_ p: Preferences) { (theme, pattern, spacing) = (p.boardTheme, p.boardPattern, p.boardSpacing) }

    /// Draws the pattern in `dirty`, from the top left corner of the board.
    public func drawPattern(in ctx: CGContext, _ dirty: CGRect) {
        guard pattern != .plain, !dirty.isEmpty, spacing >= 1 else { return }
        ctx.setFillColor(theme.pattern.cgColor(alpha: 0.6))
        let x0 = Int((dirty.minX / spacing).rounded(.down)), x1 = Int(dirty.maxX / spacing) + 1
        let y0 = Int((dirty.minY / spacing).rounded(.down)), y1 = Int(dirty.maxY / spacing) + 1
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) { ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        switch pattern {
        case .plain: break
        case .dots:
            for y in y0...y1 { for x in x0...x1 { dot((CGFloat(x) + 0.5) * spacing, (CGFloat(y) + 0.5) * spacing, 1.5) } }
        case .polka:
            for y in y0...y1 { for x in x0...x1 {
                dot((CGFloat(x) + (y.isMultiple(of: 2) ? 0.25 : 0.75)) * spacing, (CGFloat(y) + 0.5) * spacing, spacing / 10)
            } }
        case .lines, .grid:
            // The edge of the board is a line already.
            for y in y0...y1 where y != 0 { ctx.fill(CGRect(x: dirty.minX, y: CGFloat(y) * spacing, width: dirty.width, height: 1)) }
            if pattern == .grid {
                for x in x0...x1 where x != 0 { ctx.fill(CGRect(x: CGFloat(x) * spacing, y: dirty.minY, width: 1, height: dirty.height)) }
            }
        }
    }
}

extension Renderer {
    /// One sheet for each page, as large as the board, or more when drawings go past its edge.
    public func pdf(of pages: [[Figure]], board: CGRect, screen: CGRect, style: BoardStyle) -> Data? {
        let area = pages.joined().reduce(board) { $0.union($1.paintedBounds.intersection(screen)) }.integral
        var box = CGRect(origin: .zero, size: area.size)
        let data = NSMutableData()
        guard !pages.isEmpty, !area.isEmpty, let consumer = CGDataConsumer(data: data), let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        for figures in pages {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(style.theme.background.cgColor())
            ctx.fill(box)
            ctx.translateBy(x: 0, y: area.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.translateBy(x: -area.minX, y: -area.minY)
            ctx.saveGState()
            ctx.translateBy(x: board.minX, y: board.minY)
            style.drawPattern(in: ctx, area.offsetBy(dx: -board.minX, dy: -board.minY))
            ctx.restoreGState()
            for figure in figures {
                // PDF has no equivalent of the blend mode that paints a rainbow inside letters.
                if figure.kind == .text, figure.isRainbow, let (image, r) = image(of: [figure], in: screen, scale: 3) {
                    ctx.saveGState()
                    ctx.translateBy(x: r.minX, y: r.maxY)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.draw(image, in: CGRect(origin: .zero, size: r.size))
                    ctx.restoreGState()
                } else {
                    draw(figure, in: ctx)
                }
            }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }
}
