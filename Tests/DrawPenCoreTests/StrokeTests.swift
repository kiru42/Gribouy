import CoreGraphics
import Foundation
import Testing
@testable import DrawPenCore

/// Compares the Swift port with the output of the original JavaScript libraries.
struct StrokeTests {
    struct Fixture: Decodable {
        struct Case: Decodable { let name, option: String; let points, outline: [[CGFloat]] }
        struct Lazy: Decodable { let name: String; let points, result: [[CGFloat]] }
        let strokes: [Case]
        let lazy: [Lazy]
    }

    static let fixture: Fixture = {
        let url = Bundle.module.url(forResource: "strokes", withExtension: "json", subdirectory: "Fixtures")!
        return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }()

    @Test func outlinesMatchPerfectFreehand() {
        for c in Self.fixture.strokes {
            let options = switch c.option {
            case "brush": StrokeOptions(size: 8)
            case "pen": StrokeOptions(size: 6, thinning: 0, simulatePressure: false)
            default: StrokeOptions(size: 10, simulatePressure: false, taperStart: true)
            }
            let outline = Stroke.outline(c.points.map { CGPoint(x: $0[0], y: $0[1]) }, options: options)
            let expected = Geometry.boundingBox(c.outline.map { CGPoint(x: $0[0], y: $0[1]) })
            let actual = Geometry.boundingBox(outline)
            #expect(abs(outline.count - c.outline.count) <= 3, "\(c.name)")
            for (a, b) in [(actual.minX, expected.minX), (actual.maxX, expected.maxX), (actual.minY, expected.minY), (actual.maxY, expected.maxY)] {
                #expect(abs(a - b) < 0.2, "\(c.name)")
            }
            if outline.count == c.outline.count {
                for (p, q) in zip(outline, c.outline) { #expect(Geometry.distance(p, CGPoint(x: q[0], y: q[1])) < 0.01, "\(c.name)") }
            }
        }
    }

    @Test func lazyPointsMatchLazyBrush() {
        for c in Self.fixture.lazy {
            let result = Stroke.lazyPoints(c.points.map { CGPoint(x: $0[0], y: $0[1]) }, size: 8)
            #expect(result.count == c.result.count, "\(c.name)")
            for (p, q) in zip(result, c.result) { #expect(Geometry.distance(p, CGPoint(x: q[0], y: q[1])) < 0.01, "\(c.name)") }
        }
    }

    @Test func degenerateStrokesAreSafe() {
        let p = CGPoint(x: 5, y: 5)
        for points in [[], [p], [p, p], Array(repeating: p, count: 50)] {
            for option in [StrokeOptions(size: 0), StrokeOptions(size: 8), StrokeOptions(size: 8, taperStart: true)] {
                #expect(Stroke.outline(points, options: option).allSatisfy { $0.x.isFinite && $0.y.isFinite })
            }
        }
    }

    @Test func mismatchedPressuresAreIgnored() {
        let points = [CGPoint.zero, CGPoint(x: 20, y: 0), CGPoint(x: 40, y: 0)]
        #expect(!Stroke.outline(points, pressures: [1], options: StrokeOptions(size: 8)).isEmpty)
    }

    /// Growing a stroke may only change its tail: this is what makes partial redraws correct.
    @Test func onlyTheTailOfAGrowingStrokeChanges() {
        let points = (0..<200).map { CGPoint(x: CGFloat($0) * 4, y: 100 + 50 * sin(CGFloat($0) / 9)) }
        let options = StrokeOptions(size: 8)
        let a = Stroke.outline(Array(points[..<150]), options: options), b = Stroke.outline(points, options: options)
        let far: (CGPoint) -> Bool = { $0.x < points[150 - 16].x - 24 }
        #expect(a.filter(far) == b.filter(far))
    }
}
