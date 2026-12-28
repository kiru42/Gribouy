import CoreGraphics

public enum Tool: String, Codable, CaseIterable, Sendable {
    case brush, pen, fadepen
    case arrow, flatArrow, rectangle, diamond, oval, line, stamp
    case text, highlighter, laser, eraser
    /// A pasted picture: a kind of figure, not a tool one can pick.
    case image

    public static let allCases: [Tool] = [.brush, .pen, .fadepen, .arrow, .flatArrow, .rectangle, .diamond, .oval, .line, .stamp, .text, .highlighter, .laser, .eraser]

    public static let brushes: [Tool] = [.brush, .pen, .fadepen]
    public static let shapes: [Tool] = [.arrow, .flatArrow, .rectangle, .diamond, .oval, .line, .stamp]

    public var isBrush: Bool { Self.brushes.contains(self) }
    public var isShape: Bool { Self.shapes.contains(self) }
    public var isFreehand: Bool { isBrush || self == .highlighter }
    public var isLinear: Bool { self == .arrow || self == .flatArrow || self == .line }
    /// Two opposite corners.
    public var isBox: Bool { canBeFilled || self == .image }
    public var canBeFilled: Bool { self == .rectangle || self == .diamond || self == .oval }
    /// Tools that can pick up an existing figure instead of drawing a new one.
    public var canSelect: Bool { isBrush || isShape || self == .text }
    public var usesColor: Bool { self != .laser && self != .eraser }
}

public struct RGB: Equatable, Hashable, Sendable {
    public var r, g, b: CGFloat

    public init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { (self.r, self.g, self.b) = (r, g, b) }

    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else { return nil }
        self.init(CGFloat(value >> 16 & 255) / 255, CGFloat(value >> 8 & 255) / 255, CGFloat(value & 255) / 255)
    }

    public var hex: String {
        let digits = "0123456789ABCDEF".map(String.init)
        return "#" + [r, g, b].map { c in
            let v = Int((c.clamped(0, 1) * 255).rounded())
            return digits[v / 16] + digits[v % 16]
        }.joined()
    }

    public func cgColor(alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }

    /// Light colors need a dark outline to stay readable.
    public var isLight: Bool { (r * 299 + g * 587 + b * 114) * 255 / 1000 > 200 }

    /// hsl(degrees, 70%, 60%), the rainbow used by Gribouy.
    public static func rainbow(_ degrees: CGFloat) -> RGB {
        var h = degrees.truncatingRemainder(dividingBy: 360) / 60
        if h < 0 { h += 6 }
        if !h.isFinite { h = 0 }
        let chroma: CGFloat = 0.56, low: CGFloat = 0.32
        let x = chroma * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (CGFloat, CGFloat, CGFloat) = switch h {
        case ..<1: (chroma, x, 0)
        case ..<2: (x, chroma, 0)
        case ..<3: (0, chroma, x)
        case ..<4: (0, x, chroma)
        case ..<5: (x, 0, chroma)
        default: (chroma, 0, x)
        }
        return RGB(r + low, g + low, b + low)
    }
}

/// Seven colors: index 0 is the rainbow, 1...6 are configurable.
public struct Palette: Equatable, Sendable {
    public static let rainbowIndex = 0
    public static let count = 7
    public static let defaults = ["#529BE0", "#E05252", "#52E06C", "#E0A552", "#FFFFFF", "#1E1E1E"]

    public let colors: [RGB]

    public init(hexColors: [String] = Palette.defaults) {
        colors = Palette.defaults.indices.map { i in
            (hexColors.indices.contains(i) ? RGB(hex: hexColors[i]) : nil) ?? RGB(hex: Palette.defaults[i])!
        }
    }

    public func color(_ index: Int, hue: CGFloat = 0) -> RGB {
        index == Self.rainbowIndex ? .rainbow(hue) : colors[(index - 1).clamped(0, colors.count - 1)]
    }
}

public struct WidthSpec: Sendable {
    public let pen, brush, figure, stampRadius, highlighter: CGFloat
    public let laser: (inner: CGFloat, outer: CGFloat)
    public let fontSize, smoothing, outline: CGFloat
    let arrow: ArrowSpec, flatArrow: FlatArrowSpec

    struct ArrowSpec: Sendable { let fullLength, notchY, headY, notchX, headX: CGFloat }
    struct FlatArrowSpec: Sendable { let fullLength, headLength, headHalf: CGFloat }

    public static let all: [WidthSpec] = [
        .init(pen: 2, brush: 2, figure: 2, stampRadius: 20, highlighter: 10, laser: (2, 6), fontSize: 20, smoothing: 1, outline: 2,
              arrow: .init(fullLength: 100, notchY: 4, headY: 18, notchX: 17, headX: 20), flatArrow: .init(fullLength: 70, headLength: 17, headHalf: 8)),
        .init(pen: 4, brush: 5, figure: 4, stampRadius: 25, highlighter: 18, laser: (3, 8), fontSize: 28, smoothing: 2, outline: 2,
              arrow: .init(fullLength: 150, notchY: 7, headY: 30, notchX: 28, headX: 33), flatArrow: .init(fullLength: 92, headLength: 24, headHalf: 11)),
        .init(pen: 6, brush: 8, figure: 6, stampRadius: 30, highlighter: 26, laser: (4, 10), fontSize: 42, smoothing: 3, outline: 3,
              arrow: .init(fullLength: 200, notchY: 10, headY: 42, notchX: 39, headX: 46), flatArrow: .init(fullLength: 121, headLength: 33, headHalf: 15)),
        .init(pen: 8, brush: 11, figure: 8, stampRadius: 35, highlighter: 34, laser: (5, 12), fontSize: 56, smoothing: 4, outline: 4,
              arrow: .init(fullLength: 250, notchY: 13, headY: 54, notchX: 50, headX: 59), flatArrow: .init(fullLength: 150, headLength: 42, headHalf: 19)),
        .init(pen: 10, brush: 14, figure: 10, stampRadius: 40, highlighter: 42, laser: (6, 16), fontSize: 70, smoothing: 5, outline: 5,
              arrow: .init(fullLength: 300, notchY: 16, headY: 66, notchX: 61, headX: 72), flatArrow: .init(fullLength: 179, headLength: 51, headHalf: 23)),
    ]

    public static func at(_ index: Int) -> WidthSpec { all[index.clamped(0, all.count - 1)] }
}

public enum Constants {
    public static let highlighterAlpha: CGFloat = 0.35
    public static let tintAlpha: CGFloat = 0.3
    public static let erasedAlpha: CGFloat = 0.5
    public static let erasedColor = RGB(0.827, 0.827, 0.827)
    public static let hueSpeed: CGFloat = 0.03
    public static let minFigureLength: CGFloat = 5
    public static let handleRadius: CGFloat = 5
    public static let handleHitRadius: CGFloat = 10
    public static let selectionMargin: CGFloat = 5
    public static let minTextScale: CGFloat = 0.2
    public static let lineHeight: CGFloat = 1.25
    public static let minArrowLength: CGFloat = 30
    public static let zoomLevels: [CGFloat] = [1.25, 1.5, 1.75, 2, 2.5, 3, 3.5, 4]
    public static let initialZoomIndex = 3
}
