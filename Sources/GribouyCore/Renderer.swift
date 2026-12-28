import CoreGraphics
import CoreText
import Foundation

/// Draws figures into a flipped (top-left origin) CoreGraphics context.
/// Outlines are cached per figure, so redrawing an unchanged figure is cheap.
public final class Renderer {
    private struct Entry {
        let points: [CGPoint]
        let widthIndex: Int
        let isRainbow: Bool
        let path: CGPath?
        let lazyPoints: [CGPoint]
    }

    public var palette = Palette()
    private var cache: [UUID: Entry] = [:]
    private let measure: TextMeasurer

    public init(measure: TextMeasurer = .coreText) { self.measure = measure }

    /// Forgets outlines of figures that no longer exist.
    public func trimCache(keeping ids: Set<UUID>) { cache = cache.filter { ids.contains($0.key) } }
    public var cachedCount: Int { cache.count }

    /// The figures alone on a transparent background, without what is outside `area`. Also returns the part they cover.
    public func image(of figures: [Figure], in area: CGRect, scale: CGFloat) -> (image: CGImage, area: CGRect)? {
        let covered = figures.reduce(CGRect.null) { $0.union($1.paintedBounds) }.intersection(area)
        guard !covered.isNull, !covered.isEmpty else { return nil }
        let r = covered.integral.intersection(area)
        guard let ctx = CGContext(data: nil, width: Int((r.width * scale).rounded(.up)), height: Int((r.height * scale).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ctx.height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -r.minX, y: -r.minY)
        for figure in figures { draw(figure, in: ctx) }
        return ctx.makeImage().map { ($0, r) }
    }

    public func draw(_ figure: Figure, in ctx: CGContext, alpha: CGFloat = 1, erased: Bool = false) {
        guard figure.isValid, alpha > 0 else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }

        // These are painted in several passes: fade them as one piece.
        let isLayered = figure.kind == .arrow || figure.kind == .stamp || (figure.kind.isFreehand && figure.isRainbow) || (figure.kind.isBox && figure.fill != .none)
        var opacity = erased ? min(alpha, Constants.erasedAlpha) : alpha
        if figure.kind == .highlighter { opacity = min(opacity, Constants.highlighterAlpha) }
        let usesLayer = isLayered && opacity < 1
        if usesLayer {
            ctx.clip(to: figure.paintedBounds)
            ctx.setAlpha(opacity)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            opacity = 1
        }
        let color = (erased ? Constants.erasedColor : palette.color(figure.colorIndex, hue: figure.hue)).cgColor(alpha: opacity)

        switch figure.kind {
        case .brush, .pen, .fadepen, .highlighter:
            drawFreehand(figure, in: ctx, color: color, erased: erased)
        case .line:
            strokeSetup(figure, ctx)
            ctx.addLines(between: figure.points)
            strokeShape(figure, ctx, color: color, erased: erased, alpha: opacity)
        case .flatArrow:
            strokeSetup(figure, ctx)
            for (a, b) in figure.flatArrowSegments { ctx.move(to: a); ctx.addLine(to: b) }
            strokeShape(figure, ctx, color: color, erased: erased, alpha: opacity)
        case .rectangle, .diamond, .oval:
            fillShape(figure, ctx, color: color, erased: erased)
            strokeSetup(figure, ctx)
            ctx.addPath(figure.boxPath)
            strokeShape(figure, ctx, color: color, erased: erased, alpha: opacity)
        case .arrow:
            let path = CGMutablePath()
            path.addLines(between: figure.arrowPolygon)
            path.closeSubpath()
            outlined(path, figure, in: ctx, color: color, erased: erased, width: figure.arrowOutlineWidth)
        case .stamp:
            drawStamp(figure, in: ctx, erased: erased)
        case .text:
            drawText(figure, in: ctx, color: color, erased: erased, alpha: opacity)
        case .image:
            guard let picture = figure.image?.picture else { break }
            let r = figure.bounds
            ctx.setAlpha(opacity)
            ctx.interpolationQuality = .medium
            ctx.translateBy(x: r.minX, y: r.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(picture, in: CGRect(origin: .zero, size: r.size))
        case .laser, .eraser:
            break
        }
        if usesLayer { ctx.endTransparencyLayer() }
    }

    // MARK: Freehand

    private func entry(for figure: Figure) -> Entry {
        if let hit = cache[figure.id], hit.widthIndex == figure.widthIndex, hit.isRainbow == figure.isRainbow, hit.points == figure.points {
            return hit
        }
        let spec = figure.width
        let entry: Entry
        if figure.isRainbow {
            let size = figure.kind == .highlighter ? spec.highlighter : spec.pen
            entry = Entry(points: figure.points, widthIndex: figure.widthIndex, isRainbow: true, path: nil, lazyPoints: Stroke.lazyPoints(figure.points, size: size))
        } else {
            var options: StrokeOptions = switch figure.kind {
            case .brush: StrokeOptions(size: spec.brush)
            case .highlighter: StrokeOptions(size: spec.highlighter, thinning: 0, simulatePressure: false)
            default: StrokeOptions(size: spec.pen, thinning: 0, simulatePressure: false)
            }
            if figure.kind == .brush, figure.pressures != nil {
                options.simulatePressure = false
                options.thinning = 0.7
            }
            let path = Stroke.path(figure.points, pressures: figure.pressures, options: options)
            entry = Entry(points: figure.points, widthIndex: figure.widthIndex, isRainbow: false, path: path, lazyPoints: [])
        }
        cache[figure.id] = entry
        return entry
    }

    private func drawFreehand(_ figure: Figure, in ctx: CGContext, color: CGColor, erased: Bool) {
        let entry = entry(for: figure)
        if let path = entry.path {
            ctx.setFillColor(color)
            ctx.addPath(path)
            ctx.fillPath()
            return
        }
        let points = entry.lazyPoints
        let width = figure.kind == .highlighter ? figure.width.highlighter : figure.width.pen
        guard let first = points.first else { return }
        if points.count == 1 {
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(origin: first, size: .zero).insetBy(dx: -width / 2, dy: -width / 2))
            return
        }
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        let clip = ctx.boundingBoxOfClipPath.insetBy(dx: -width, dy: -width)
        var hue = figure.hue
        for i in 1..<points.count {
            let a = points[i - 1], b = points[i]
            let span = Geometry.distance(a, b) * Constants.hueSpeed
            defer { hue += span }
            guard clip.intersects(Geometry.boundingBox([a, b]).insetBy(dx: -0.5, dy: -0.5)) else { continue }
            // A hue step under 1° is invisible: long segments are split instead of using a gradient.
            let steps = erased ? 1 : max(1, min(720, Int(span.rounded(.up))))
            for s in 0..<steps {
                let t0 = CGFloat(s) / CGFloat(steps), t1 = CGFloat(s + 1) / CGFloat(steps)
                ctx.setStrokeColor(erased ? color : RGB.rainbow(hue + span * (t0 + t1) / 2).cgColor())
                ctx.move(to: CGPoint(x: a.x + (b.x - a.x) * t0, y: a.y + (b.y - a.y) * t0))
                ctx.addLine(to: CGPoint(x: a.x + (b.x - a.x) * t1, y: a.y + (b.y - a.y) * t1))
                ctx.strokePath()
            }
        }
    }

    // MARK: Shapes

    private func strokeSetup(_ figure: Figure, _ ctx: CGContext) {
        let width = figure.width.figure
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch figure.dash {
        case .solid: break
        case .dashed: ctx.setLineDash(phase: 0, lengths: [width * 3, width * 2])
        case .dotted: ctx.setLineDash(phase: 0, lengths: [0, width * 2])
        }
    }

    private func fillShape(_ figure: Figure, _ ctx: CGContext, color: CGColor, erased: Bool) {
        guard figure.fill != .none else { return }
        let alpha = figure.fill == .solid ? 1 : Constants.tintAlpha
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.addPath(figure.boxPath)
        if figure.isRainbow, !erased {
            ctx.clip()
            // PDF ignores the opacity of the gradient's own colors.
            ctx.setAlpha(alpha)
            gradient(from: figure.origin, to: figure.end, hue: figure.hue, scale: 1, alpha: 1, in: ctx)
        } else {
            ctx.setFillColor(color.copy(alpha: alpha) ?? color)
            ctx.fillPath()
        }
    }

    private func strokeShape(_ figure: Figure, _ ctx: CGContext, color: CGColor, erased: Bool, alpha: CGFloat) {
        guard figure.isRainbow, !erased else {
            ctx.setStrokeColor(color)
            ctx.strokePath()
            return
        }
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        gradient(from: figure.origin, to: figure.end, hue: figure.hue, scale: 1, alpha: alpha, in: ctx)
    }

    private func gradient(from a: CGPoint, to b: CGPoint, hue: CGFloat, scale: CGFloat, alpha: CGFloat, in ctx: CGContext) {
        let span = Geometry.distance(a, b) * Constants.hueSpeed / max(scale, 0.01)
        let stops = max(1, min(360, Int(span.rounded())))
        let colors = (0...stops).map { RGB.rainbow(hue + span * CGFloat($0) / CGFloat(stops)).cgColor(alpha: alpha) }
        guard a != b, let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil) else {
            ctx.setFillColor(RGB.rainbow(hue).cgColor(alpha: alpha))
            ctx.fill(ctx.boundingBoxOfClipPath)
            return
        }
        ctx.drawLinearGradient(gradient, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Fills a path and surrounds it with a white (or dark) line and a thin gray edge.
    private func outlined(_ path: CGPath, _ figure: Figure, in ctx: CGContext, color: CGColor, erased: Bool, width: CGFloat) {
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(RGB(0.5, 0.5, 0.5).cgColor())
        ctx.setLineWidth(width + 2)
        ctx.addPath(path)
        ctx.strokePath()

        ctx.saveGState()
        ctx.addPath(path)
        if figure.isRainbow, !erased, figure.kind == .arrow {
            ctx.clip()
            gradient(from: figure.origin, to: figure.end, hue: figure.hue, scale: 1, alpha: 1, in: ctx)
        } else {
            ctx.setFillColor(color)
            ctx.fillPath()
        }
        ctx.restoreGState()

        ctx.setStrokeColor(outlineColor(figure, erased: erased).cgColor())
        ctx.setLineWidth(width)
        ctx.addPath(path)
        ctx.strokePath()
    }

    private func outlineColor(_ figure: Figure, erased: Bool) -> RGB {
        !erased && !figure.isRainbow && palette.color(figure.colorIndex).isLight ? RGB(0.118, 0.118, 0.118) : RGB(1, 1, 1)
    }

    private func drawStamp(_ figure: Figure, in ctx: CGContext, erased: Bool) {
        let r = figure.width.stampRadius, c = figure.origin
        let color = (erased ? Constants.erasedColor : palette.color(figure.colorIndex, hue: figure.hue + figure.hueSpan / 2)).cgColor()
        if figure.stampHasPointer {
            let pointer = CGMutablePath()
            pointer.addLines(between: figure.stampPointerPolygon)
            pointer.closeSubpath()
            outlined(pointer, figure, in: ctx, color: color, erased: erased, width: figure.width.outline)
        }
        let disc = CGPath(ellipseIn: CGRect(origin: c, size: .zero).insetBy(dx: -r, dy: -r), transform: nil)
        outlined(disc, figure, in: ctx, color: color, erased: erased, width: figure.width.outline)

        ctx.setFillColor(outlineColor(figure, erased: erased).cgColor())
        ctx.fillEllipse(in: CGRect(origin: c, size: .zero).insetBy(dx: -r * 0.65, dy: -r * 0.65))
        Self.drawMark(figure.stampMark, number: figure.stampNumber, center: c, size: r * 0.65, color: color, in: ctx)
    }

    /// Draws a stamp symbol that fits a circle of radius `size`.
    public static func drawMark(_ mark: StampMark, number: Int = 1, center c: CGPoint, size: CGFloat, color: CGColor, in ctx: CGContext) {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x * size, y: c.y + y * size) }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(size * 0.2)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        func dot() { ctx.fillEllipse(in: CGRect(origin: p(0, 0.5), size: .zero).insetBy(dx: -size * 0.13, dy: -size * 0.13)) }
        switch mark {
        case .number:
            let text = String(number)
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size * [1.5, 1.15, 0.8][min(text.count, 3) - 1], nil) ?? TextFont.font(size: size)
            let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color] as CFDictionary
            guard let string = CFAttributedStringCreate(nil, text as CFString, attributes) else { return }
            let line = CTLineCreateWithAttributedString(string), ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            ctx.textPosition = CGPoint(x: c.x - ink.midX, y: c.y + ink.midY)
            CTLineDraw(line, ctx)
        case .cross:
            ctx.move(to: p(-0.36, -0.36)); ctx.addLine(to: p(0.36, 0.36))
            ctx.move(to: p(0.36, -0.36)); ctx.addLine(to: p(-0.36, 0.36))
            ctx.strokePath()
        case .check:
            ctx.addLines(between: [p(-0.45, 0.05), p(-0.13, 0.36), p(0.47, -0.32)])
            ctx.strokePath()
        case .exclamation:
            ctx.move(to: p(0, -0.52)); ctx.addLine(to: p(0, 0.14))
            ctx.strokePath()
            dot()
        case .question:
            ctx.move(to: p(-0.28, -0.27))
            ctx.addCurve(to: p(0.28, -0.27), control1: p(-0.26, -0.64), control2: p(0.26, -0.64))
            ctx.addCurve(to: p(0, 0.16), control1: p(0.28, -0.02), control2: p(0, -0.04))
            ctx.strokePath()
            dot()
        }
    }

    // MARK: Text

    private func drawText(_ figure: Figure, in ctx: CGContext, color: CGColor, erased: Bool, alpha: CGFloat) {
        let size = figure.width.fontSize
        let font = TextFont.font(size: size)
        let lines = figure.autoResize ? TextMeasurer.split(figure.text)
            : measure.lines(figure.text, widthIndex: figure.widthIndex, wrappedTo: figure.textSize.width)
        let rainbow = figure.isRainbow && !erased

        ctx.translateBy(x: figure.origin.x, y: figure.origin.y)
        ctx.scaleBy(x: figure.scale, y: figure.scale)
        // Clipping to the text would be lost after each CTLineDraw, so the gradient is painted
        // over the glyphs inside a transparency layer.
        if rainbow { ctx.beginTransparencyLayer(auxiliaryInfo: nil) }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color] as CFDictionary
        for (i, line) in lines.enumerated() where !line.isEmpty {
            guard let string = CFAttributedStringCreate(nil, line as CFString, attributes) else { continue }
            ctx.textPosition = CGPoint(x: 0, y: Self.baseline(line: i, fontSize: size, font: font))
            CTLineDraw(CTLineCreateWithAttributedString(string), ctx)
        }
        if rainbow {
            ctx.setBlendMode(.sourceIn)
            gradient(from: .zero, to: CGPoint(x: 0, y: figure.textSize.height), hue: figure.hue, scale: figure.scale, alpha: alpha, in: ctx)
            ctx.endTransparencyLayer()
        }
    }

    public static func baseline(line: Int, fontSize: CGFloat, font: CTFont) -> CGFloat {
        CGFloat(line + 1) * fontSize * Constants.lineHeight - CTFontGetDescent(font)
    }

    // MARK: Overlay

    public func draw(laser: TimedStroke, in ctx: CGContext) {
        let (inner, outer) = WidthSpec.at(laser.widthIndex).laser
        func fill(_ size: CGFloat, _ color: CGColor) {
            ctx.setFillColor(color)
            ctx.addPath(Stroke.path(laser.points, options: StrokeOptions(size: size, simulatePressure: false, taperStart: true)))
            ctx.fillPath()
        }
        // Stacked translucent strokes give the glow of a blur at a fraction of its cost.
        for spread in [18, 13, 8, 4] as [CGFloat] { fill(outer + spread, CGColor(srgbRed: 1, green: 0.18, blue: 0.13, alpha: 0.09)) }
        fill(outer, CGColor(srgbRed: 0.918, green: 0.2, blue: 0.137, alpha: 0.8))
        fill(inner, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    }

    public func draw(eraserTrail trail: TimedStroke, in ctx: CGContext) {
        ctx.setFillColor(CGColor(srgbRed: 0.41, green: 0.41, blue: 0.41, alpha: 0.41))
        ctx.addPath(Stroke.path(trail.points, options: StrokeOptions(size: WidthSpec.at(trail.widthIndex).pen, simulatePressure: false, taperStart: true)))
        ctx.fillPath()
    }

    public func draw(ripple: Ripple, at now: TimeInterval, in ctx: CGContext) {
        let t = CGFloat((now - ripple.start) / Ripple.duration).clamped(0, 1)
        let eased = 1 - (1 - t) * (1 - t)
        let line = 4 + 6 * eased
        ctx.setStrokeColor(CGColor(srgbRed: 0.9, green: 0, blue: 0, alpha: 1 - eased))
        ctx.setLineWidth(line)
        ctx.strokeEllipse(in: CGRect(origin: ripple.center, size: .zero).insetBy(dx: -50 * eased - line / 2, dy: -50 * eased - line / 2))
    }

    /// Around several figures: one frame each, and one for all of them.
    public func drawSelection(of figures: [Figure], in ctx: CGContext) {
        let accent = RGB(0.424, 0.765, 0.886), margin = Constants.selectionMargin
        ctx.setLineWidth(1)
        ctx.setStrokeColor(accent.cgColor(alpha: 0.6))
        for figure in figures { ctx.stroke(figure.bounds.insetBy(dx: -2, dy: -2)) }
        ctx.setStrokeColor(accent.cgColor())
        ctx.setLineWidth(1.5)
        ctx.stroke(figures.reduce(CGRect.null) { $0.union($1.bounds) }.insetBy(dx: -margin, dy: -margin))
    }

    public func draw(selectionFrame frame: CGRect, in ctx: CGContext) {
        let accent = RGB(0.424, 0.765, 0.886)
        ctx.setFillColor(accent.cgColor(alpha: 0.15))
        ctx.fill(frame)
        ctx.setStrokeColor(accent.cgColor())
        ctx.setLineWidth(1)
        ctx.stroke(frame)
    }

    public func drawSelection(of figure: Figure, hovered: Handle?, showsHandles: Bool = true, in ctx: CGContext) {
        let accent = RGB(0.424, 0.765, 0.886)
        ctx.setLineWidth(1)
        ctx.setStrokeColor(accent.cgColor())
        if figure.kind.isBox || figure.kind == .text || figure.kind.isFreehand {
            ctx.stroke(figure.bounds.insetBy(dx: -Constants.selectionMargin, dy: -Constants.selectionMargin))
        }
        if let bar = figure.autoResizeBar {
            ctx.move(to: bar.0)
            ctx.addLine(to: bar.1)
            ctx.strokePath()
        }
        guard showsHandles else { return }
        for (handle, point) in figure.handles {
            let center = CGRect(origin: point, size: .zero)
            if handle == hovered {
                ctx.setFillColor(accent.cgColor(alpha: 0.6))
                ctx.fillEllipse(in: center.insetBy(dx: -Constants.handleHitRadius, dy: -Constants.handleHitRadius))
            }
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            let dot = center.insetBy(dx: -Constants.handleRadius, dy: -Constants.handleRadius)
            ctx.fillEllipse(in: dot)
            ctx.strokeEllipse(in: dot)
        }
    }
}
