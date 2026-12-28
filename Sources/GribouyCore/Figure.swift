import CoreGraphics
import Foundation

public enum Dash: Int, Codable, CaseIterable, Sendable { case solid, dashed, dotted }
public enum Edge: Int, Codable, CaseIterable, Sendable { case sharp, round }
/// The inside of a rectangle, a diamond or an oval. `solid` hides what is below.
public enum Fill: Int, Codable, CaseIterable, Sendable { case none, tint, solid }
public enum StampMark: String, Codable, CaseIterable, Sendable { case cross, exclamation, question, check, number }

public enum Handle: Sendable, Equatable, CaseIterable {
    /// Corners are relative to the figure's points: `a` is points[0], `b` is points[1],
    /// `c` is (a.x, b.y) and `d` is (b.x, a.y). For text, `a` is the top left.
    case a, b, c, d
    case top, bottom, left, right
    case autoResize

    public var isCorner: Bool { self == .a || self == .b || self == .c || self == .d }
}

public struct Figure: Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var kind: Tool
    public var points: [CGPoint]
    /// Real tablet pressure, one value per point. Nil when drawn with a mouse or trackpad.
    public var pressures: [CGFloat]?
    public var colorIndex: Int
    public var widthIndex: Int
    public var hue: CGFloat = 0
    public var ratio: CGFloat = 1
    public var dash: Dash = .solid
    public var edge: Edge = .round
    public var fill: Fill = .none
    public var stampAngle: CGFloat = 0
    public var stampHasPointer = false
    public var stampMark: StampMark = .cross
    /// Shown when the mark is `number`.
    public var stampNumber = 1
    public var text = ""
    public var image: FigureImage?
    public var textSize: CGSize = .zero
    public var scale: CGFloat = 1
    public var autoResize = true
    /// Bounding box of `points`, stored once a freehand stroke is finished.
    var hull: CGRect?

    public init(kind: Tool, points: [CGPoint], colorIndex: Int = 1, widthIndex: Int = 2, hue: CGFloat = 0) {
        self.kind = kind
        self.points = points
        self.colorIndex = colorIndex
        self.widthIndex = widthIndex
        self.hue = hue
    }

    public static let maxStampNumber = 999

    public var isRainbow: Bool { colorIndex == Palette.rainbowIndex }
    public var width: WidthSpec { .at(widthIndex) }
    public var origin: CGPoint { points.first ?? .zero }
    public var end: CGPoint { points.count > 1 ? points[1] : origin }
    public var isValid: Bool { !points.isEmpty && (!(kind.isLinear || kind.isBox) || points.count == 2) && (kind != .image || image != nil) }

    public mutating func freeze() { if kind.isFreehand { hull = Geometry.boundingBox(points) } }

    public mutating func translate(dx: CGFloat, dy: CGFloat) {
        for i in points.indices { points[i].x += dx; points[i].y += dy }
        hull = hull?.offsetBy(dx: dx, dy: dy)
    }

    // MARK: Bounds

    /// The figure itself, without stroke width or selection handles.
    public var bounds: CGRect {
        switch kind {
        case .text:
            CGRect(x: origin.x, y: origin.y, width: textSize.width * scale, height: textSize.height * scale)
        case .stamp:
            Geometry.boundingBox(stampPointerPolygon)
                .union(CGRect(x: origin.x, y: origin.y, width: 0, height: 0).insetBy(dx: -width.stampRadius, dy: -width.stampRadius))
        case .arrow:
            Geometry.boundingBox(arrowPolygon)
        case .flatArrow:
            Geometry.boundingBox(flatArrowSegments.flatMap { [$0.0, $0.1] })
        default:
            hull ?? Geometry.boundingBox(points)
        }
    }

    /// Everything the figure can paint. Used to limit redraws.
    public var paintedBounds: CGRect {
        let margin: CGFloat = switch kind {
        case .highlighter: width.highlighter
        case .text: width.fontSize * scale * 0.5 + 4
        default: width.brush + 6
        }
        return bounds.insetBy(dx: -margin, dy: -margin)
    }

    /// `paintedBounds` plus the selection frame and handles.
    public var selectionBounds: CGRect { paintedBounds.union(bounds.insetBy(dx: -22, dy: -22)) }

    // MARK: Outlines

    public var arrowPolygon: [CGPoint] {
        let spec = width.arrow
        let length = max(Geometry.distance(origin, end), Constants.minArrowLength)
        let k = min(length / spec.fullLength, 1)
        return transform([
            CGPoint(x: 0, y: 0),
            CGPoint(x: length - spec.notchX * k, y: spec.notchY * k),
            CGPoint(x: length - spec.headX * k, y: spec.headY * k),
            CGPoint(x: length, y: 0),
            CGPoint(x: length - spec.headX * k, y: -spec.headY * k),
            CGPoint(x: length - spec.notchX * k, y: -spec.notchY * k),
        ])
    }

    public var flatArrowSegments: [(CGPoint, CGPoint)] {
        let spec = width.flatArrow
        let length = max(Geometry.distance(origin, end), 20)
        let k = min(length / spec.fullLength, 1)
        let p = transform([
            .zero, CGPoint(x: length, y: 0),
            CGPoint(x: length - spec.headLength * k, y: -spec.headHalf * k),
            CGPoint(x: length - spec.headLength * k, y: spec.headHalf * k),
        ])
        return [(p[0], p[1]), (p[1], p[2]), (p[1], p[3])]
    }

    /// White outline thickness of the arrow, thinner for short arrows.
    public var arrowOutlineWidth: CGFloat {
        let full = width.arrow.fullLength, short = Constants.minArrowLength
        let k = ((Geometry.distance(origin, end) - short) / (full - short)).clamped(0, 1)
        return 1 + (width.outline - 1) * k
    }

    private func transform(_ local: [CGPoint]) -> [CGPoint] {
        let length = Geometry.distance(origin, end)
        let c = length > 0 ? (end.x - origin.x) / length : 1
        let s = length > 0 ? (end.y - origin.y) / length : 0
        return local.map { CGPoint(x: origin.x + $0.x * c - $0.y * s, y: origin.y + $0.x * s + $0.y * c) }
    }

    /// The pointed part of a stamp. Empty for a plain round stamp.
    public var stampPointerPolygon: [CGPoint] {
        guard stampHasPointer else { return [] }
        let r = width.stampRadius, c = cos(stampAngle), s = sin(stampAngle)
        return [(0, -0.55), (1.3, -0.55), (1.8, 0), (1.3, 0.55), (0, 0.55)].map { (x: CGFloat, y: CGFloat) in
            CGPoint(x: origin.x + (x * c - y * s) * r, y: origin.y + (x * s + y * c) * r)
        }
    }

    public mutating func pointStamp(at p: CGPoint) {
        stampAngle = atan2(p.y - origin.y, p.x - origin.x)
        stampHasPointer = Geometry.distance(origin, p) > width.stampRadius + 1
    }

    public var boxPath: CGPath {
        let rect = Geometry.boundingBox(points)
        let path = CGMutablePath()
        switch kind {
        case .oval:
            path.addEllipse(in: rect)
        case .diamond:
            let top = CGPoint(x: rect.midX, y: rect.minY), right = CGPoint(x: rect.maxX, y: rect.midY)
            let bottom = CGPoint(x: rect.midX, y: rect.maxY), left = CGPoint(x: rect.minX, y: rect.midY)
            if edge == .sharp {
                path.addLines(between: [top, right, bottom, left])
            } else {
                let dx = rect.width / 8, dy = rect.height / 8
                path.move(to: CGPoint(x: top.x + dx, y: top.y + dy))
                path.addLine(to: CGPoint(x: right.x - dx, y: right.y - dy))
                path.addCurve(to: CGPoint(x: right.x - dx, y: right.y + dy), control1: right, control2: right)
                path.addLine(to: CGPoint(x: bottom.x + dx, y: bottom.y - dy))
                path.addCurve(to: CGPoint(x: bottom.x - dx, y: bottom.y - dy), control1: bottom, control2: bottom)
                path.addLine(to: CGPoint(x: left.x + dx, y: left.y + dy))
                path.addCurve(to: CGPoint(x: left.x + dx, y: left.y - dy), control1: left, control2: left)
                path.addLine(to: CGPoint(x: top.x - dx, y: top.y + dy))
                path.addCurve(to: CGPoint(x: top.x + dx, y: top.y + dy), control1: top, control2: top)
            }
            path.closeSubpath()
        default:
            let r = edge == .sharp ? 0 : min(min(rect.width, rect.height) * 0.25, 32)
            if r > 0 {
                path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
                path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
                path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
                path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
                path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
                path.closeSubpath()
            } else {
                path.addRect(rect)
            }
        }
        return path
    }

    /// The outline of a box figure as a closed polyline, for hit testing.
    var boxPolyline: [CGPoint] {
        var result: [CGPoint] = []
        var current = CGPoint.zero
        boxPath.applyWithBlock { pointer in
            let e = pointer.pointee
            switch e.type {
            case .moveToPoint, .addLineToPoint:
                current = e.points[0]
                result.append(current)
            case .addQuadCurveToPoint:
                let (p0, c, p1) = (current, e.points[0], e.points[1])
                for i in 1...6 {
                    let t = CGFloat(i) / 6, u = 1 - t
                    result.append(CGPoint(x: u * u * p0.x + 2 * u * t * c.x + t * t * p1.x, y: u * u * p0.y + 2 * u * t * c.y + t * t * p1.y))
                }
                current = p1
            case .addCurveToPoint:
                let (p0, c1, c2, p1) = (current, e.points[0], e.points[1], e.points[2])
                for i in 1...12 {
                    let t = CGFloat(i) / 12, u = 1 - t
                    result.append(CGPoint(
                        x: u * u * u * p0.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p1.x,
                        y: u * u * u * p0.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p1.y
                    ))
                }
                current = p1
            default: break
            }
        }
        if let first = result.first { result.append(first) }
        return result
    }

    // MARK: Hit testing

    /// True when a click at `p` picks the figure up. Freehand strokes are never picked,
    /// so that one can keep drawing over them.
    public func isHit(at p: CGPoint) -> Bool { !kind.isFreehand && touches(segment: p, p) }

    /// True when the pointer is anywhere over an already selected figure.
    public func isOver(_ p: CGPoint) -> Bool {
        touches(segment: p, p) || covers(p)
    }

    private func covers(_ p: CGPoint) -> Bool { kind.isBox && Geometry.polygon(boxPolyline, contains: p) }

    /// True when a selection frame reaches the figure.
    public func isInside(frame: CGRect) -> Bool {
        if frame.contains(bounds) { return true }
        guard paintedBounds.intersects(frame) else { return false }
        let a = CGPoint(x: frame.minX, y: frame.minY), b = CGPoint(x: frame.maxX, y: frame.minY)
        let c = CGPoint(x: frame.maxX, y: frame.maxY), d = CGPoint(x: frame.minX, y: frame.maxY)
        return points.contains(where: frame.contains) && !kind.isBox || [(a, b), (b, c), (c, d), (d, a)].contains { touches(segment: $0, $1) }
    }

    /// The eraser also takes a filled shape from the inside. A click does not pick it up there,
    /// so that one can draw over it.
    public func isErased(byMovingFrom a: CGPoint, to b: CGPoint) -> Bool {
        touches(segment: a, b) || (isValid && fill != .none && covers(b))
    }

    /// True when the segment a-b touches the figure. A filled shape counts as its outline only.
    public func touches(segment a: CGPoint, _ b: CGPoint) -> Bool {
        let reach = Geometry.boundingBox([a, b]).insetBy(dx: -1, dy: -1)
        guard isValid, paintedBounds.insetBy(dx: -8, dy: -8).intersects(reach) else { return false }

        func filled(_ polygon: [CGPoint], tolerance: CGFloat = 0) -> Bool {
            guard let first = polygon.first else { return false }
            return Geometry.polygon(polygon, contains: b) || Geometry.polygon(polygon, contains: a)
                || Geometry.polyline(polygon + [first], isWithin: tolerance, ofSegment: a, b)
        }
        let tolerance = 5 + width.figure / 2
        switch kind {
        case .brush, .pen, .fadepen, .highlighter:
            let stroke = switch kind {
            case .highlighter: width.highlighter
            case .brush where !isRainbow: width.brush
            default: width.pen
            }
            return Geometry.polyline(points, isWithin: 5 + stroke / 2, ofSegment: a, b)
        case .arrow:
            return filled(arrowPolygon, tolerance: 3)
        case .flatArrow:
            return flatArrowSegments.contains { Geometry.distance(segment: a, b, toSegment: $0.0, $0.1) <= tolerance }
        case .line:
            return Geometry.polyline(points, isWithin: tolerance, ofSegment: a, b)
        case .rectangle, .diamond, .oval, .image:
            return Geometry.polyline(boxPolyline, isWithin: tolerance, ofSegment: a, b)
        case .stamp:
            return Geometry.distance(from: origin, toSegment: a, b) <= width.stampRadius + 5 || filled(stampPointerPolygon)
        case .text:
            let r = bounds.insetBy(dx: -Constants.selectionMargin, dy: -Constants.selectionMargin)
            return filled([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)])
        case .laser, .eraser:
            return false
        }
    }

    // MARK: Handles

    /// Where the round handles are drawn, in the order they are hit tested.
    public var handles: [(handle: Handle, point: CGPoint)] {
        switch kind {
        case .line, .arrow, .flatArrow:
            return [(.a, origin), (.b, end)]
        case .stamp:
            let r = width.stampRadius * (stampHasPointer ? 1.8 : 1)
            return [(.a, CGPoint(x: origin.x + cos(stampAngle) * r, y: origin.y + sin(stampAngle) * r))]
        case .rectangle, .diamond, .oval, .image, .text:
            let a = corner(.a), b = corner(.b), m = Constants.selectionMargin
            let dx = a.x <= b.x ? m : -m, dy = a.y <= b.y ? m : -m
            return [
                (.a, CGPoint(x: a.x - dx, y: a.y - dy)), (.b, CGPoint(x: b.x + dx, y: b.y + dy)),
                (.c, CGPoint(x: a.x - dx, y: b.y + dy)), (.d, CGPoint(x: b.x + dx, y: a.y - dy)),
            ]
        default:
            return []
        }
    }

    func corner(_ handle: Handle) -> CGPoint {
        let a = origin
        let b = kind == .text ? CGPoint(x: bounds.maxX, y: bounds.maxY) : end
        return switch handle {
        case .b: b
        case .c: CGPoint(x: a.x, y: b.y)
        case .d: CGPoint(x: b.x, y: a.y)
        default: a
        }
    }

    /// A small bar beside fixed-width text. Clicking it restores the automatic width.
    public var autoResizeBar: (CGPoint, CGPoint)? {
        guard kind == .text, !autoResize, bounds.height * 0.8 >= 16 else { return nil }
        let x = bounds.maxX + Constants.selectionMargin * 3
        return (CGPoint(x: x, y: bounds.midY - 8), CGPoint(x: x, y: bounds.midY + 8))
    }

    public func handle(at p: CGPoint) -> Handle? {
        if let hit = handles.first(where: { Geometry.distance($0.point, p) <= Constants.handleHitRadius }) { return hit.handle }
        if let bar = autoResizeBar, Geometry.distance(from: p, toSegment: bar.0, bar.1) <= 5 { return .autoResize }
        guard kind.isBox || kind == .text else { return nil }
        let r = bounds.insetBy(dx: -Constants.selectionMargin, dy: -Constants.selectionMargin)
        let tolerance: CGFloat = 5
        guard r.insetBy(dx: -tolerance, dy: -tolerance).contains(p) else { return nil }
        if abs(p.y - r.minY) <= tolerance { return .top }
        if abs(p.y - r.maxY) <= tolerance { return .bottom }
        if abs(p.x - r.minX) <= tolerance { return .left }
        if abs(p.x - r.maxX) <= tolerance { return .right }
        return nil
    }

    /// The point a handle controls, so that grabbing it off-center does not make it jump.
    func anchor(of handle: Handle) -> CGPoint {
        let r = bounds
        switch handle {
        case .top: return CGPoint(x: r.midX, y: r.minY)
        case .bottom: return CGPoint(x: r.midX, y: r.maxY)
        case .left: return CGPoint(x: r.minX, y: r.midY)
        case .right: return CGPoint(x: r.maxX, y: r.midY)
        default: return kind == .stamp ? handles[0].point : corner(handle)
        }
    }

    // MARK: Resizing

    /// Returns this figure resized by moving `handle` to `p`. Always call it on the figure as it was
    /// when the drag began, so that rounding never accumulates.
    public func resized(_ handle: Handle, to p: CGPoint, lock: Bool, measure: TextMeasurer) -> Figure {
        var f = self
        switch kind {
        case .line, .arrow, .flatArrow:
            let i = handle == .a ? 0 : 1
            f.points[i] = lock ? Geometry.softSnap(from: points[1 - i], to: p) : p
        case .stamp:
            f.pointStamp(at: p)
        case .rectangle, .diamond, .oval, .image:
            // A picture keeps its proportions unless ⇧ is held; shapes do the opposite.
            f.resizeBox(handle, to: p, lock: lock != (kind == .image))
        case .text:
            f.resizeText(handle, to: p, measure: measure)
        default: break
        }
        return f
    }

    private mutating func resizeBox(_ handle: Handle, to p: CGPoint, lock: Bool) {
        if handle.isCorner {
            let opposite: Handle = switch handle { case .a: .b; case .b: .a; case .c: .d; default: .c }
            let q = lock ? Geometry.lockAspectRatio(from: corner(opposite), to: p, ratio: ratio) : p
            points[handle == .a || handle == .c ? 0 : 1].x = q.x
            points[handle == .a || handle == .d ? 0 : 1].y = q.y
            return
        }
        let r = bounds
        if handle == .top || handle == .bottom {
            let first = (points[0].y <= points[1].y) == (handle == .top)
            points[first ? 0 : 1].y = p.y
            if lock {
                let half = abs(points[1].y - points[0].y) * ratio / 2 * (points[0].x <= points[1].x ? 1 : -1)
                points[0].x = r.midX - half
                points[1].x = r.midX + half
            }
        } else {
            let first = (points[0].x <= points[1].x) == (handle == .left)
            points[first ? 0 : 1].x = p.x
            if lock {
                let half = abs(points[1].x - points[0].x) / ratio / 2 * (points[0].y <= points[1].y ? 1 : -1)
                points[0].y = r.midY - half
                points[1].y = r.midY + half
            }
        }
    }

    private mutating func resizeText(_ handle: Handle, to p: CGPoint, measure: TextMeasurer) {
        guard textSize.width > 0, textSize.height > 0, scale > 0 else { return }
        let r = bounds
        func rescale(_ k: CGFloat, keepRight: Bool, keepBottom: Bool) {
            scale = k.clamped(Constants.minTextScale, 20)
            if keepRight { points[0].x = r.maxX - textSize.width * scale }
            if keepBottom { points[0].y = r.maxY - textSize.height * scale }
        }
        func setWidth(_ w: CGFloat, keepRight: Bool) {
            let minimum = measure.width("W", widthIndex: widthIndex)
            textSize.width = (w / scale).clamped(minimum, 20_000)
            textSize.height = measure.height(text, widthIndex: widthIndex, wrappedTo: textSize.width)
            autoResize = false
            if keepRight { points[0].x = r.maxX - textSize.width * scale }
        }
        switch handle {
        case .a: rescale(max((r.maxX - p.x) / textSize.width, (r.maxY - p.y) / textSize.height), keepRight: true, keepBottom: true)
        case .b: rescale(max((p.x - r.minX) / textSize.width, (p.y - r.minY) / textSize.height), keepRight: false, keepBottom: false)
        case .c: rescale(max((r.maxX - p.x) / textSize.width, (p.y - r.minY) / textSize.height), keepRight: true, keepBottom: false)
        case .d: rescale(max((p.x - r.minX) / textSize.width, (r.maxY - p.y) / textSize.height), keepRight: false, keepBottom: true)
        case .top: rescale((r.maxY - p.y) / textSize.height, keepRight: true, keepBottom: true)
        case .bottom: rescale((p.y - r.minY) / textSize.height, keepRight: false, keepBottom: false)
        case .left: setWidth(r.maxX - p.x, keepRight: true)
        case .right: setWidth(p.x - r.minX, keepRight: false)
        case .autoResize: fitText(measure)
        }
    }

    public mutating func fitText(_ measure: TextMeasurer) {
        textSize = measure.size(text, widthIndex: widthIndex)
        autoResize = true
    }

    mutating func updateRatio() {
        let dx = abs(end.x - origin.x), dy = abs(end.y - origin.y)
        if dx > 0 || dy > 0 { ratio = dy > 0 ? (dx / dy).clamped(0.02, 50) : 50 }
    }

    /// How far the rainbow advances along this figure, in degrees.
    var hueSpan: CGFloat {
        let length: CGFloat = switch kind {
        case .stamp: width.stampRadius * 2.8
        case .text: textSize.height
        case .line, .arrow, .flatArrow, .rectangle, .diamond, .oval: Geometry.distance(origin, end)
        default: zip(points, points.dropFirst()).reduce(0) { $0 + Geometry.distance($1.0, $1.1) }
        }
        return length * Constants.hueSpeed
    }
}
