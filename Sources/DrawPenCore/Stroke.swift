import CoreGraphics

// Swift port of perfect-freehand 1.2.3 (MIT, Copyright (c) 2021 Stephen Ruiz Ltd)
// and of the pointer smoothing of lazy-brush 2.0.2 (MIT, Copyright 2018 Jan Hug).
// See THIRD_PARTY_LICENSES.md.

public struct StrokeOptions: Sendable {
    public var size: CGFloat
    public var thinning: CGFloat = 0.5
    public var smoothing: CGFloat = 0.5
    public var streamline: CGFloat = 0.5
    public var simulatePressure = true
    public var taperStart = false

    public init(size: CGFloat, thinning: CGFloat = 0.5, simulatePressure: Bool = true, taperStart: Bool = false) {
        self.size = size
        self.thinning = thinning
        self.simulatePressure = simulatePressure
        self.taperStart = taperStart
    }
}

public enum Stroke {
    private struct Point {
        var point: CGPoint
        var pressure: CGFloat
        var vector: CGPoint
        var distance: CGFloat
        var runningLength: CGFloat
    }

    private static let fixedPi = CGFloat.pi + 0.0001
    private static let capSegments = 13
    private static let endCapSegments = 29

    /// The outline of a stroke as a closed polygon.
    public static func outline(_ input: [CGPoint], pressures: [CGFloat]? = nil, options: StrokeOptions) -> [CGPoint] {
        guard options.size > 0 else { return [] }
        return outline(strokePoints(input, pressures: pressures, options: options), options: options)
    }

    /// The same outline, smoothed with quadratic curves through the edge midpoints.
    public static func path(_ input: [CGPoint], pressures: [CGFloat]? = nil, options: StrokeOptions) -> CGPath {
        let outline = outline(input, pressures: pressures, options: options)
        let path = CGMutablePath()
        guard let first = outline.first else { return path }
        path.move(to: first)
        for i in outline.indices {
            let a = outline[i], b = outline[(i + 1) % outline.count]
            path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
        }
        path.closeSubpath()
        return path
    }

    private static func strokePoints(_ input: [CGPoint], pressures: [CGFloat]?, options: StrokeOptions) -> [Point] {
        guard let start = input.first else { return [] }
        let t = 0.15 + (1 - options.streamline) * 0.85

        var points = input
        var pressures = pressures?.count == input.count ? pressures : nil
        if points.count == 2 {
            let last = points[1]
            points = (0..<5).map { lerp(start, last, CGFloat($0) / 4) }
            if let p = pressures { pressures = (0..<5).map { p[0] + (p[1] - p[0]) * CGFloat($0) / 4 } }
        }
        if points.count == 1 {
            points.append(CGPoint(x: start.x + 1, y: start.y + 1))
            if let p = pressures { pressures = [p[0], p[0]] }
        }

        var result = [Point(point: points[0], pressure: pressures?[0] ?? 0.25, vector: CGPoint(x: 1, y: 1), distance: 0, runningLength: 0)]
        result.reserveCapacity(points.count)
        var reachedMinimumLength = false
        var runningLength: CGFloat = 0
        var previous = result[0].point

        for i in 1..<points.count {
            let point = lerp(previous, points[i], t)
            if point == previous { continue }
            let distance = Geometry.distance(point, previous)
            runningLength += distance
            if i < points.count - 1, !reachedMinimumLength {
                if runningLength < options.size { continue }
                reachedMinimumLength = true
            }
            result.append(Point(
                point: point, pressure: pressures?[i] ?? 0.5,
                vector: unit(CGPoint(x: previous.x - point.x, y: previous.y - point.y)),
                distance: distance, runningLength: runningLength
            ))
            previous = point
        }
        result[0].vector = result.count > 1 ? result[1].vector : .zero
        return result
    }

    private static func outline(_ points: [Point], options: StrokeOptions) -> [CGPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        let size = options.size
        let totalLength = last.runningLength
        let taperStart = options.taperStart ? max(size, totalLength) : 0
        let minDistance = size * options.smoothing

        func radius(_ pressure: CGFloat) -> CGFloat { size * (0.5 - options.thinning * (0.5 - pressure)) }
        func simulate(_ previous: CGFloat, _ distance: CGFloat) -> CGFloat {
            let speed = min(1, distance / size)
            return min(1, previous + (min(1, 1 - speed) - previous) * speed * 0.275)
        }

        var previousPressure = points.prefix(10).reduce(first.pressure) { sum, p in
            (sum + (options.simulatePressure ? simulate(sum, p.distance) : p.pressure)) / 2
        }
        var currentRadius = radius(last.pressure)
        var firstRadius: CGFloat?
        var previousVector = first.vector
        var left: [CGPoint] = [], right: [CGPoint] = []
        left.reserveCapacity(points.count + 32)
        right.reserveCapacity(points.count + 64)
        var previousLeft = first.point, previousRight = first.point
        var previousWasSharpCorner = false

        for i in points.indices {
            let p = points[i]
            let isLast = i == points.count - 1
            if !isLast, totalLength - p.runningLength < 3 { continue }

            var pressure = p.pressure
            if options.thinning != 0 {
                if options.simulatePressure { pressure = simulate(previousPressure, p.distance) }
                currentRadius = radius(pressure)
            } else {
                currentRadius = size / 2
            }
            if firstRadius == nil { firstRadius = currentRadius }

            if p.runningLength < taperStart {
                let k = p.runningLength / taperStart
                currentRadius *= k * (2 - k)
            }
            currentRadius = max(0.01, currentRadius)

            let nextVector = isLast ? p.vector : points[i + 1].vector
            let nextDot = isLast ? 1 : dot(p.vector, nextVector)
            let isSharp = dot(p.vector, previousVector) < 0 && !previousWasSharpCorner
            let isNextSharp = nextDot < 0

            if isSharp || isNextSharp {
                let offset = scaled(perpendicular(previousVector), currentRadius)
                for step in 0...capSegments {
                    let angle = fixedPi * CGFloat(step) / CGFloat(capSegments)
                    previousLeft = rotate(CGPoint(x: p.point.x - offset.x, y: p.point.y - offset.y), around: p.point, by: angle)
                    previousRight = rotate(CGPoint(x: p.point.x + offset.x, y: p.point.y + offset.y), around: p.point, by: -angle)
                    left.append(previousLeft)
                    right.append(previousRight)
                }
                if isNextSharp { previousWasSharpCorner = true }
                continue
            }
            previousWasSharpCorner = false

            if isLast {
                let offset = scaled(perpendicular(p.vector), currentRadius)
                left.append(CGPoint(x: p.point.x - offset.x, y: p.point.y - offset.y))
                right.append(CGPoint(x: p.point.x + offset.x, y: p.point.y + offset.y))
                continue
            }

            let offset = scaled(perpendicular(lerp(nextVector, p.vector, nextDot)), currentRadius)
            let l = CGPoint(x: p.point.x - offset.x, y: p.point.y - offset.y)
            if i <= 1 || Geometry.distance(previousLeft, l) > minDistance {
                left.append(l)
                previousLeft = l
            }
            let r = CGPoint(x: p.point.x + offset.x, y: p.point.y + offset.y)
            if i <= 1 || Geometry.distance(previousRight, r) > minDistance {
                right.append(r)
                previousRight = r
            }
            previousPressure = pressure
            previousVector = p.vector
        }

        if points.count == 1 {
            let start = CGPoint(x: first.point.x + (firstRadius ?? currentRadius), y: first.point.y)
            return (1...capSegments).map { rotate(start, around: first.point, by: 2 * .pi * CGFloat($0) / CGFloat(capSegments)) }
        }

        var startCap: [CGPoint] = []
        if taperStart == 0, let firstRight = right.first {
            startCap = (1...capSegments).map { rotate(firstRight, around: first.point, by: fixedPi * CGFloat($0) / CGFloat(capSegments)) }
        }
        let direction = perpendicular(CGPoint(x: -last.vector.x, y: -last.vector.y))
        let capStart = CGPoint(x: last.point.x + direction.x * currentRadius, y: last.point.y + direction.y * currentRadius)
        let endCap = (1..<endCapSegments).map {
            rotate(capStart, around: last.point, by: fixedPi * 3 * CGFloat($0) / CGFloat(endCapSegments))
        }
        return left + endCap + right.reversed() + startCap
    }

    /// Smooths a stroke by dragging the brush on a leash behind the pointer.
    public static func lazyPoints(_ points: [CGPoint], size: CGFloat) -> [CGPoint] {
        guard var brush = points.first else { return [] }
        let radius = min(size / 2, 6)
        var result = [brush]
        result.reserveCapacity(points.count)
        for p in points.dropFirst() {
            let distance = Geometry.distance(brush, p)
            guard distance - radius >= 0.05 else { continue }
            let k = (distance - radius) / distance
            brush = lerp(brush, p, k)
            result.append(brush)
        }
        return result
    }

    private static func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
    private static func dot(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.x * b.x + a.y * b.y }
    private static func perpendicular(_ a: CGPoint) -> CGPoint { CGPoint(x: a.y, y: -a.x) }
    private static func scaled(_ a: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    private static func unit(_ a: CGPoint) -> CGPoint {
        let length = hypot(a.x, a.y)
        return length > 0 ? CGPoint(x: a.x / length, y: a.y / length) : .zero
    }
    private static func rotate(_ a: CGPoint, around c: CGPoint, by angle: CGFloat) -> CGPoint {
        let s = sin(angle), k = cos(angle), dx = a.x - c.x, dy = a.y - c.y
        return CGPoint(x: dx * k - dy * s + c.x, y: dx * s + dy * k + c.y)
    }
}
