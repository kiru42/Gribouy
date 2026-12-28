import AppKit
import GribouyCore

enum Cursors {
    private static var cache: [String: NSCursor] = [:]

    static func cursor(style: CursorStyle, tool: Tool, symbol: String, color: RGB, widthIndex: Int, showsIcon: Bool) -> NSCursor {
        switch style {
        case .hidden: return hidden
        case .dot: return dot(tool: tool, color: color, widthIndex: widthIndex)
        case .permanent, .fade: return showsIcon ? icon(tool: tool, symbol: symbol, color: color) : .crosshair
        }
    }

    private static let hidden = NSCursor(image: NSImage(size: CGSize(width: 1, height: 1)), hotSpot: .zero)

    private static func dot(tool: Tool, color: RGB, widthIndex: Int) -> NSCursor {
        let color = tool.usesColor ? color : tool == .laser ? RGB(1, 0.2, 0.15) : Constants.erasedColor
        let size = max(6, min(40, tool == .highlighter ? WidthSpec.at(widthIndex).highlighter : WidthSpec.at(widthIndex).brush))
        return cached("dot \(size) \(color.hex)") {
            let side = size + 4
            let image = NSImage(size: CGSize(width: side, height: side), flipped: true) { r in
                let path = NSBezierPath(ovalIn: r.insetBy(dx: 2, dy: 2))
                ns(color).setFill()
                path.fill()
                (color.isLight ? NSColor.darkGray : .white).setStroke()
                path.lineWidth = 1
                path.stroke()
                return true
            }
            return NSCursor(image: image, hotSpot: CGPoint(x: side / 2, y: side / 2))
        }
    }

    /// A crosshair with the current tool above and to the right.
    private static func icon(tool: Tool, symbol: String, color: RGB) -> NSCursor {
        let color = tool.usesColor ? color : RGB(1, 1, 1)
        return cached("icon \(symbol) \(color.hex)") {
            let size = CGSize(width: 48, height: 48), center = CGPoint(x: 14, y: 34)
            let image = NSImage(size: size, flipped: true) { _ in
                for (width, ink) in [(3.0, NSColor.white), (1.0, NSColor.black)] {
                    let path = NSBezierPath()
                    path.move(to: CGPoint(x: center.x - 9, y: center.y)); path.line(to: CGPoint(x: center.x + 9, y: center.y))
                    path.move(to: CGPoint(x: center.x, y: center.y - 9)); path.line(to: CGPoint(x: center.x, y: center.y + 9))
                    path.lineWidth = width
                    ink.setStroke()
                    path.stroke()
                }
                let badge = CGRect(x: 25, y: 1, width: 22, height: 22)
                NSColor(white: color.isLight ? 0.15 : 1, alpha: 0.92).setFill()
                NSBezierPath(ovalIn: badge).fill()
                let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
                    .applying(.init(paletteColors: [ns(color)]))
                if let symbol = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
                    let s = symbol.size
                    symbol.draw(in: CGRect(x: badge.midX - s.width / 2, y: badge.midY - s.height / 2, width: s.width, height: s.height),
                                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
                return true
            }
            return NSCursor(image: image, hotSpot: center)
        }
    }

    private static func cached(_ key: String, _ make: () -> NSCursor) -> NSCursor {
        if let c = cache[key] { return c }
        if cache.count > 60 { cache = [:] }
        let c = make()
        cache[key] = c
        return c
    }

    static func shape(_ s: PointerShape) -> NSCursor? {
        switch s {
        case .crosshair: return nil
        case .move: return .openHand
        case .pointingHand: return .pointingHand
        case .resizeVertical: return resize(.top)
        case .resizeHorizontal: return resize(.right)
        case .resizeNWSE: return resize(.topLeft)
        case .resizeNESW: return resize(.topRight)
        }
    }

    enum Edge { case top, right, topLeft, topRight }

    static func resize(_ edge: Edge) -> NSCursor {
        if #available(macOS 15, *) {
            switch edge {
            case .top: return .frameResize(position: .top, directions: .all)
            case .right: return .frameResize(position: .right, directions: .all)
            case .topLeft: return .frameResize(position: .topLeft, directions: .all)
            case .topRight: return .frameResize(position: .topRight, directions: .all)
            }
        }
        switch edge {
        case .top: return .resizeUpDown
        case .right: return .resizeLeftRight
        default: return .crosshair
        }
    }
}

func ns(_ c: RGB, _ alpha: CGFloat = 1) -> NSColor { NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: alpha) }
