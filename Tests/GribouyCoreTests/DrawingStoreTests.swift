import CoreGraphics
import Foundation
import Testing
@testable import GribouyCore

@Suite struct DrawingStoreTests {
    private let store = DrawingStore(folder: FileManager.default.temporaryDirectory.appending(path: "Gribouy-\(UUID().uuidString)", directoryHint: .isDirectory))
    private var file: URL { store.folder.appending(path: "A-1.json") }

    /// One of each kind, with everything that can differ from the defaults.
    private var figures: [Figure] {
        let kinds = Tool.allCases.filter { $0 != .laser && $0 != .eraser && $0 != .fadepen }
        return kinds.enumerated().map { i, kind in
            let n = kind.isFreehand ? 30 : kind == .text || kind == .stamp ? 1 : 2
            var f = Figure(kind: kind, points: (0..<n).map { CGPoint(x: Double($0 * 7) + 0.25, y: Double(i * 40) - 0.5) }, colorIndex: i % Palette.count, widthIndex: i % 5, hue: 123.456)
            if kind == .pen { f.pressures = (0..<n).map { Double($0) / 40 } }
            (f.dash, f.edge, f.ratio, f.stampAngle, f.stampHasPointer, f.stampMark) = (.dotted, .sharp, 1.5, -0.75, true, .check)
            if kind == .stamp { (f.stampMark, f.stampNumber) = (.number, 12) }
            if kind.isBox { f.fill = .solid }
            if kind == .text { (f.text, f.textSize, f.scale, f.autoResize) = ("Été 🎨\nà la plage", CGSize(width: 120.5, height: 80), 1.25, false) }
            f.freeze()
            return f
        }
    }

    /// Figures get a new identity when they are loaded.
    private func same(_ a: [Figure], _ b: [Figure]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { x, y in var y = y; y.id = x.id; return x == y }
    }

    @Test func figuresComeBackIdentical() {
        store.save(figures, display: "A-1")
        store.save(Array(figures.prefix(2)), display: "B-2")
        let other = DrawingStore(folder: store.folder)
        store.finish()
        #expect(same(figures, other.load(display: "A-1")))
        #expect(same(Array(figures.prefix(2)), other.load(display: "B-2")))
        #expect(other.load(display: "C-3").isEmpty)
        store.removeAll()
        #expect(store.load(display: "A-1").isEmpty)
    }

    @Test func clearedDrawingsLeaveNoFile() {
        store.save(figures, display: "A-1")
        store.save([], display: "A-1")
        store.finish()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        store.removeAll()
    }

    @Test func unreadableFileIsSetAside() throws {
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        for damaged in ["", "{", "[]", "{\"version\":1}", "{\"version\":1,\"figures\":3}"] {
            try Data(damaged.utf8).write(to: file)
            #expect(store.load(display: "A-1").isEmpty)
            #expect(try Data(contentsOf: file.appendingPathExtension("damaged")) == Data(damaged.utf8))
        }
        store.save(figures, display: "A-1")
        #expect(store.load(display: "A-1").count == figures.count)
        store.removeAll()
    }

    @Test func damagedFiguresAreLeftOut() throws {
        store.save(figures, display: "A-1")
        store.finish()
        let good = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let list = try #require(good["figures"] as? [[String: Any]])
        let changes: [(String, Any)] = [("kind", "eraser"), ("kind", "spray"), ("points", [Double]()), ("points", [1, 2, 3]), ("points", "x"), ("scale", 0), ("scale", -3),
                                        ("ratio", -1), ("text", 5), ("dash", 9), ("fill", 9), ("textSize", [-1, 5]), ("pressures", [0.5])]
        for (key, value) in changes {
            var changed = list
            changed[1][key] = value
            try JSONSerialization.data(withJSONObject: ["version": 1, "figures": changed]).write(to: file)
            #expect(store.load(display: "A-1").count == list.count - 1, "\(key): \(value)")
        }
        var odd = list
        (odd[0]["width"], odd[0]["color"]) = (99, -4)
        try JSONSerialization.data(withJSONObject: ["version": 1, "figures": odd]).write(to: file)
        let first = try #require(store.load(display: "A-1").first)
        #expect(first.widthIndex == 4 && first.colorIndex == 0)
        store.removeAll()
    }

    /// Any change to a real file: no crash, and what comes back can be drawn.
    @Test func randomDamageNeverCrashes() throws {
        store.save(figures, display: "A-1")
        store.finish()
        let good = try Data(contentsOf: file)
        for _ in 0..<400 {
            var data = good
            for _ in 0..<Int.random(in: 1...6) { data[Int.random(in: 0..<data.count)] = UInt8.random(in: 32..<127) }
            if Bool.random() { data = data.prefix(Int.random(in: 0...data.count)) }
            try data.write(to: file)
            for f in store.load(display: "A-1") { #expect(f.isValid && !f.paintedBounds.isNull && f.paintedBounds.width.isFinite) }
        }
        store.removeAll()
    }

    @Test func aLongDrawingIsSavedQuickly() {
        let many = (0..<300).map { i in Figure(kind: .brush, points: (0..<1000).map { CGPoint(x: Double($0) * 1.2345, y: Double(i) * 2.3456) }) }
        let start = ContinuousClock.now
        store.save(many, display: "A-1")
        #expect(ContinuousClock.now - start < .milliseconds(50), "saving must not block the pointer")
        store.finish()
        let saved = ContinuousClock.now
        #expect(store.load(display: "A-1").count == 300)
        print("300 strokes: saved in \(saved - start), loaded in \(ContinuousClock.now - saved), \((try? Data(contentsOf: file).count) ?? 0) bytes")
        store.removeAll()
    }
}
