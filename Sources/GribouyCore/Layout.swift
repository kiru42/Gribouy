import CoreGraphics

/// Size and placement of the toolbar: a head (grip and mode switch), then a tail (tools).
public struct ToolbarLayout: Equatable, Sendable {
    public static let thickness: CGFloat = 48
    public static let margin: CGFloat = 10
    public static let item: CGFloat = 34
    public static let spacing: CGFloat = 4
    public static let padding: CGFloat = 7
    public static let grip: CGFloat = 20
    public static let slider: CGFloat = 20
    /// Between the bar and the menu of a group.
    public static let menuGap: CGFloat = 8
    private static let headLength = grip + item + padding
    private static let snapDistance: CGFloat = 15

    public var orientation: ToolbarOrientation
    public var isReversed: Bool
    public var tailLength: CGFloat

    public init(preferences p: Preferences) {
        orientation = p.toolbarOrientation
        isReversed = p.toolbarReversed
        tailLength = (p.toolbarCollapsed ? Self.item + Self.padding * 2 : Self.fullLength(p)) + Self.slider
    }

    /// Tools, color and size, then undo and clear, with a separator before each of the last two groups.
    public static func fullLength(_ p: Preferences) -> CGFloat {
        let items = CGFloat(p.toolbarItems.count) + (p.showsClearButton ? 2 : 1), separators: CGFloat = 2
        return items * item + separators + (items + separators - 1) * spacing + padding * 2
    }

    public static func head(_ orientation: ToolbarOrientation) -> CGSize {
        orientation == .horizontal ? CGSize(width: headLength, height: thickness) : CGSize(width: thickness, height: headLength)
    }
    public var head: CGSize { Self.head(orientation) }

    public var size: CGSize {
        orientation == .horizontal ? CGSize(width: head.width + tailLength, height: head.height)
            : CGSize(width: head.width, height: head.height + tailLength)
    }

    /// Where the menu of the item at `index` starts along the bar: centered on the item, without passing the ends.
    public func menuOffset(index: Int, count: Int, separatorsBefore: Int) -> CGFloat {
        let start = (isReversed ? Self.slider : Self.headLength) + Self.padding
        let center = start + CGFloat(index) * (Self.item + Self.spacing) + CGFloat(separatorsBefore) * (1 + Self.spacing) + Self.item / 2
        let length = Self.menuLength(count)
        return (center - length / 2).clamped(0, max(0, Self.headLength + tailLength - length)).rounded()
    }

    public static func menuLength(_ count: Int) -> CGFloat { CGFloat(count) * item + CGFloat(count - 1) * spacing + padding * 2 }

    /// The menu opens below the bar, or on its right when the bar is vertical, unless the screen ends there.
    public func menuOpensBefore(_ bar: CGRect, in area: CGRect) -> Bool {
        let room = Self.menuGap + Self.thickness
        return orientation == .horizontal ? bar.maxY + room > area.maxY : bar.maxX + room > area.maxX
    }

    /// The whole toolbar when its head is at `origin`.
    public func frame(headAt origin: CGPoint) -> CGRect {
        var o = origin
        if isReversed { if orientation == .horizontal { o.x -= tailLength } else { o.y -= tailLength } }
        return CGRect(origin: o, size: size)
    }

    /// Keeps the toolbar inside `area`. If it does not fit at all, the head stays visible.
    public func fit(_ origin: CGPoint, in area: CGRect) -> CGPoint {
        func fit(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat, _ head: CGFloat, _ tail: CGFloat) -> CGFloat {
            let minimum = low + Self.margin, maximum = high - Self.margin - head
            let a = minimum + (isReversed ? tail : 0), b = maximum - (isReversed ? 0 : tail)
            return a <= b ? v.clamped(a, b) : v.clamped(minimum, max(minimum, maximum))
        }
        let horizontal = orientation == .horizontal
        return CGPoint(
            x: fit(origin.x, area.minX, area.maxX, head.width, horizontal ? tailLength : 0).rounded(),
            y: fit(origin.y, area.minY, area.maxY, head.height, horizontal ? 0 : tailLength).rounded()
        )
    }

    /// Sticks the head to a nearby screen edge while it is dragged.
    public func snap(_ origin: CGPoint, in area: CGRect) -> CGPoint {
        func snap(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            let high = max(low, high)
            if v < low + Self.snapDistance { return low }
            if v > high - Self.snapDistance { return high }
            return v.rounded()
        }
        return CGPoint(
            x: snap(origin.x, area.minX + Self.margin, area.maxX - Self.margin - head.width),
            y: snap(origin.y, area.minY + Self.margin, area.maxY - Self.margin - head.height)
        )
    }

    /// Which way the tail should open for a head dragged to `origin`.
    public func shouldReverse(headAt origin: CGPoint, in area: CGRect) -> Bool {
        let horizontal = orientation == .horizontal
        let before = (horizontal ? origin.x - area.minX : origin.y - area.minY) - Self.margin
        let after = (horizontal ? area.maxX - origin.x - head.width : area.maxY - origin.y - head.height) - Self.margin
        if before < tailLength { return false }
        if after < tailLength { return true }
        return isReversed
    }
}

public enum BoardLayout {
    public static let minimum = CGSize(width: 350, height: 350)

    public static func frame(_ p: Preferences, in area: CGRect) -> CGRect {
        clamp(CGRect(
            x: area.minX + p.boardX * area.width, y: area.minY + p.boardY * area.height,
            width: p.boardWidth * area.width, height: p.boardHeight * area.height
        ), in: area)
    }

    public static func store(_ frame: CGRect, in area: CGRect, to p: inout Preferences) {
        guard area.width > 0, area.height > 0 else { return }
        let f = clamp(frame, in: area)
        p.boardX = (f.minX - area.minX) / area.width
        p.boardY = (f.minY - area.minY) / area.height
        p.boardWidth = f.width / area.width
        p.boardHeight = f.height / area.height
        p.sanitize()
    }

    public static func clamp(_ frame: CGRect, in area: CGRect) -> CGRect {
        let w = frame.width.clamped(min(minimum.width, area.width), area.width)
        let h = frame.height.clamped(min(minimum.height, area.height), area.height)
        return CGRect(
            x: frame.minX.clamped(area.minX, area.maxX - w), y: frame.minY.clamped(area.minY, area.maxY - h),
            width: w, height: h
        )
    }

    /// Moves the edges named by `dx`/`dy` direction (-1, 0 or 1). (0, 0) moves the whole board.
    public static func resize(_ start: CGRect, edgeX: Int, edgeY: Int, by delta: CGPoint, in area: CGRect) -> CGRect {
        if edgeX == 0, edgeY == 0 { return clamp(start.offsetBy(dx: delta.x, dy: delta.y), in: area) }
        var (x0, x1, y0, y1) = (start.minX, start.maxX, start.minY, start.maxY)
        let w = min(minimum.width, area.width), h = min(minimum.height, area.height)
        if edgeX < 0 { x0 = min(max(x0 + delta.x, area.minX), x1 - w) }
        if edgeX > 0 { x1 = max(min(x1 + delta.x, area.maxX), x0 + w) }
        if edgeY < 0 { y0 = min(max(y0 + delta.y, area.minY), y1 - h) }
        if edgeY > 0 { y1 = max(min(y1 + delta.y, area.maxY), y0 + h) }
        return clamp(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), in: area)
    }
}

/// A square around the lit circle, and the four dark sides that fill the rest of the screen without a gap or an overlap.
public struct SpotlightLayout {
    public static let radii: ClosedRange<CGFloat> = 50...600
    public let hole: CGRect
    /// Above, below, left, right.
    public let sides: [CGRect]

    public init(center: CGPoint, radius: CGFloat, screen: CGRect) {
        let r = radius.rounded()
        // Whole points: two layers that meet between pixels leave a visible line.
        let h = CGRect(x: center.x.rounded() - r, y: center.y.rounded() - r, width: 2 * r, height: 2 * r)
        let top = h.minY.clamped(screen.minY, screen.maxY), bottom = h.maxY.clamped(screen.minY, screen.maxY)
        let left = h.minX.clamped(screen.minX, screen.maxX), right = h.maxX.clamped(screen.minX, screen.maxX)
        hole = h
        sides = [
            CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: top - screen.minY),
            CGRect(x: screen.minX, y: bottom, width: screen.width, height: screen.maxY - bottom),
            CGRect(x: screen.minX, y: top, width: left - screen.minX, height: bottom - top),
            CGRect(x: right, y: top, width: screen.maxX - right, height: bottom - top),
        ]
    }

    /// Proportional, so that one notch of the wheel looks the same at every size.
    public static func resized(_ radius: CGFloat, by scroll: CGFloat) -> CGFloat {
        guard scroll.isFinite else { return radius }
        return (radius * exp(scroll.clamped(-50, 50) / 150)).clamped(radii.lowerBound, radii.upperBound)
    }
}

/// The part of a screen to capture, in points from its top left.
public enum CaptureArea {
    /// nil when the pointer hardly moved: that was a click.
    public static func between(_ a: CGPoint, _ b: CGPoint, in screen: CGRect) -> CGRect? {
        let r = Geometry.boundingBox([a, b]).intersection(screen)
        guard !r.isNull, r.width >= 5, r.height >= 5 else { return nil }
        return r.integral.intersection(screen)
    }

    /// The same area in the pixels of a picture of the whole screen.
    public static func pixels(_ area: CGRect, screen: CGSize, image: CGSize) -> CGRect {
        guard screen.width > 0, screen.height > 0 else { return .null }
        let x = image.width / screen.width, y = image.height / screen.height
        return CGRect(x: area.minX * x, y: area.minY * y, width: area.width * x, height: area.height * y).integral
            .intersection(CGRect(origin: .zero, size: image))
    }
}

public enum ZoomLayout {
    /// Top-left corner of the visible area, in zoomed points, that keeps `focus` in view.
    public static func offset(focus: CGPoint, zoom: CGFloat, viewport: CGSize) -> CGPoint {
        func axis(_ c: CGFloat, _ v: CGFloat) -> CGFloat {
            let edge = v / 4
            let near = min(c * (zoom - 1), c * zoom - edge)
            return max(near, c * zoom + edge - v).clamped(0, max(0, v * (zoom - 1)))
        }
        return CGPoint(x: axis(focus.x, viewport.width), y: axis(focus.y, viewport.height))
    }
}

/// Where the style bar of a selected figure goes: below it, above it, or over it when there is no room.
public enum FigureBarLayout {
    public static func origin(for figure: CGRect, bar: CGSize, in area: CGRect) -> CGPoint {
        let gap: CGFloat = 20, margin = ToolbarLayout.margin
        let x = (figure.midX - bar.width / 2).clamped(area.minX + margin, max(area.minX + margin, area.maxX - margin - bar.width))
        let low = area.minY + margin, high = max(low, area.maxY - margin - bar.height)
        let below = figure.maxY + gap, above = figure.minY - gap - bar.height
        let y = below <= high ? below : above >= low ? above : (figure.maxY - gap - bar.height)
        return CGPoint(x: x.rounded(), y: y.clamped(low, high).rounded())
    }
}
