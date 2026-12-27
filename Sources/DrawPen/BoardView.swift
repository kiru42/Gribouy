import AppKit
import DrawPenCore

/// The whiteboard under the drawings.
final class BoardView: PaintView {
    private var theme = BoardTheme.white, pattern = BoardPattern.dots, spacing: CGFloat = 40

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.cornerRadius = 20
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        paint = { [unowned self] ctx, dirty in self.drawPattern(ctx, dirty) }
    }

    func update(_ p: Preferences) {
        alphaValue = p.boardOpacity
        guard theme != p.boardTheme || pattern != p.boardPattern || spacing != p.boardSpacing || layer?.backgroundColor == nil else { return }
        (theme, pattern, spacing) = (p.boardTheme, p.boardPattern, p.boardSpacing)
        layer?.backgroundColor = theme.background.cgColor()
        layer?.borderColor = theme.pattern.cgColor(alpha: 0.5)
        needsDisplay = true
    }

    private func drawPattern(_ ctx: CGContext, _ dirty: CGRect) {
        guard pattern != .plain, !dirty.isEmpty else { return }
        let color = theme.pattern.cgColor(alpha: 0.6)
        ctx.setFillColor(color)
        let x0 = Int(dirty.minX / spacing), x1 = Int(dirty.maxX / spacing) + 1
        let y0 = Int(dirty.minY / spacing), y1 = Int(dirty.maxY / spacing) + 1
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) { ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        switch pattern {
        case .plain: break
        case .dots:
            for y in y0...y1 { for x in x0...x1 { dot((CGFloat(x) + 0.5) * spacing, (CGFloat(y) + 0.5) * spacing, 1.5) } }
        case .polka:
            for y in y0...y1 { for x in x0...x1 {
                dot((CGFloat(x) + (y % 2 == 0 ? 0.25 : 0.75)) * spacing, (CGFloat(y) + 0.5) * spacing, spacing / 10)
            } }
        case .lines, .grid:
            for y in max(1, y0)...max(1, y1) { ctx.fill(CGRect(x: dirty.minX, y: CGFloat(y) * spacing, width: dirty.width, height: 1)) }
            if pattern == .grid {
                for x in max(1, x0)...max(1, x1) { ctx.fill(CGRect(x: CGFloat(x) * spacing, y: dirty.minY, width: 1, height: dirty.height)) }
            }
        }
    }
}

/// Handles around the whiteboard while it is being resized.
final class BoardFrameView: NSView {
    var onChange: (CGRect) -> Void = { _ in }
    var onDone: () -> Void = {}
    var area: CGRect = .zero
    var board: CGRect = .zero { didSet { needsDisplay = true; window?.invalidateCursorRects(for: self) } }
    private var drag: (x: Int, y: Int, start: CGRect, from: CGPoint)?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var handles: [(x: Int, y: Int, rect: CGRect)] {
        var result: [(Int, Int, CGRect)] = []
        for y in -1...1 { for x in -1...1 where (x, y) != (0, 0) {
            let c = CGPoint(x: board.midX + CGFloat(x) * board.width / 2, y: board.midY + CGFloat(y) * board.height / 2)
            result.append((x, y, CGRect(x: c.x - 10, y: c.y - 10, width: 20, height: 20)))
        } }
        return result
    }

    override func draw(_ dirtyRect: NSRect) {
        let blue = NSColor.controlAccentColor
        blue.setStroke()
        let outline = NSBezierPath(roundedRect: board.insetBy(dx: 1, dy: 1), xRadius: 20, yRadius: 20)
        outline.lineWidth = 2
        outline.stroke()
        for h in handles {
            let path = NSBezierPath(ovalIn: h.rect.insetBy(dx: 4, dy: 4))
            NSColor.white.setFill()
            path.fill()
            path.lineWidth = 2
            path.stroke()
        }
    }

    override func resetCursorRects() {
        addCursorRect(board, cursor: .openHand)
        for h in handles {
            addCursorRect(h.rect, cursor: Cursors.resize(h.x == 0 ? .top : h.y == 0 ? .right : h.x == h.y ? .topLeft : .topRight))
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let h = handles.first(where: { $0.rect.contains(p) }) {
            drag = (h.x, h.y, board, p)
        } else if board.contains(p) {
            drag = (0, 0, board, p)
        } else {
            onDone()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        let p = convert(event.locationInWindow, from: nil)
        onChange(BoardLayout.resize(drag.start, edgeX: drag.x, edgeY: drag.y, by: CGPoint(x: p.x - drag.from.x, y: p.y - drag.from.y), in: area))
    }

    override func mouseUp(with event: NSEvent) { drag = nil }
    override func rightMouseDown(with event: NSEvent) { onDone() }
}
