import CoreGraphics

public enum Geometry {
    public static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(b.x - a.x, b.y - a.y)
    }

    /// Rejects non-finite input and keeps coordinates in a range CoreGraphics handles well.
    public static func sanitize(_ p: CGPoint) -> CGPoint? {
        guard p.x.isFinite, p.y.isFinite else { return nil }
        return CGPoint(x: p.x.clamped(-100_000, 100_000), y: p.y.clamped(-100_000, 100_000))
    }

    public static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return distance(p, a) }
        let t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared).clamped(0, 1)
        return distance(p, CGPoint(x: a.x + t * dx, y: a.y + t * dy))
    }

    public static func segmentsIntersect(_ p1: CGPoint, _ p2: CGPoint, _ q1: CGPoint, _ q2: CGPoint) -> Bool {
        func cross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        let o1 = cross(p1, p2, q1), o2 = cross(p1, p2, q2)
        let o3 = cross(q1, q2, p1), o4 = cross(q1, q2, p2)
        return o1 * o2 < 0 && o3 * o4 < 0
    }

    public static func distance(segment a: CGPoint, _ b: CGPoint, toSegment c: CGPoint, _ d: CGPoint) -> CGFloat {
        if segmentsIntersect(a, b, c, d) { return 0 }
        return min(
            distance(from: a, toSegment: c, d), distance(from: b, toSegment: c, d),
            distance(from: c, toSegment: a, b), distance(from: d, toSegment: a, b)
        )
    }

    /// True when the segment a-b passes within `tolerance` of the polyline.
    public static func polyline(_ points: [CGPoint], isWithin tolerance: CGFloat, ofSegment a: CGPoint, _ b: CGPoint) -> Bool {
        guard let first = points.first else { return false }
        if points.count == 1 { return distance(from: first, toSegment: a, b) <= tolerance }
        for i in 1..<points.count where distance(segment: a, b, toSegment: points[i - 1], points[i]) <= tolerance {
            return true
        }
        return false
    }

    public static func polygon(_ points: [CGPoint], contains p: CGPoint) -> Bool {
        guard points.count > 2 else { return false }
        var inside = false
        var previous = points[points.count - 1]
        for current in points {
            if (current.y > p.y) != (previous.y > p.y) {
                let x = (previous.x - current.x) * (p.y - current.y) / (previous.y - current.y) + current.x
                if p.x < x { inside.toggle() }
            }
            previous = current
        }
        return inside
    }

    public static func boundingBox(_ points: some Collection<CGPoint>) -> CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Snaps to the nearest 15° when the pointer is already close to it.
    public static func softSnap(from start: CGPoint, to p: CGPoint) -> CGPoint {
        let length = distance(start, p)
        guard length >= 30 else { return p }
        let step = CGFloat.pi / 12
        let angle = atan2(p.y - start.y, p.x - start.x)
        let nearest = (angle / step).rounded() * step
        guard abs(angle - nearest) < 0.15 else { return p }
        return CGPoint(x: start.x + length * cos(nearest), y: start.y + length * sin(nearest))
    }

    /// Keeps width / height equal to `ratio`, growing from `start` towards the pointer.
    public static func lockAspectRatio(from start: CGPoint, to p: CGPoint, ratio: CGFloat) -> CGPoint {
        let ratio = ratio.isFinite && ratio > 0 ? ratio : 1
        let dx = p.x - start.x, dy = p.y - start.y
        let signX: CGFloat = dx < 0 ? -1 : 1, signY: CGFloat = dy < 0 ? -1 : 1
        if abs(dy) <= abs(dx) / ratio {
            return CGPoint(x: p.x, y: start.y + signY * abs(dx) / ratio)
        }
        return CGPoint(x: start.x + signX * abs(dy) * ratio, y: p.y)
    }

    /// Replaces everything after `anchor` with an evenly spaced straight segment.
    public static func straightSegment(_ points: [CGPoint], anchor: Int, to end: CGPoint) -> [CGPoint] {
        guard points.indices.contains(anchor) else { return points }
        let from = points[anchor]
        let steps = Int((distance(from, end) / 8).rounded(.up))
        var result = Array(points[...anchor])
        guard steps > 0 else { return result }
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            result.append(step == steps ? end : CGPoint(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t))
        }
        return result
    }

    /// Indices to keep so that consecutive points are at least `minDistance` apart. Both ends are kept.
    public static func indicesFilteringClosePoints(_ points: [CGPoint], minDistance: CGFloat) -> [Int] {
        guard points.count > 2 else { return Array(points.indices) }
        var kept = [0]
        for i in 1..<(points.count - 1) where distance(points[kept[kept.count - 1]], points[i]) > minDistance {
            kept.append(i)
        }
        kept.append(points.count - 1)
        return kept
    }
}

extension Comparable {
    public func clamped(_ low: Self, _ high: Self) -> Self { max(low, min(self, high)) }
}
