import CoreGraphics
import Foundation

/// Keeps the drawings of each display on disk, one file per display.
/// Everything is written on its own queue: a drawing with thousands of points must not slow the pointer down.
public final class DrawingStore: Sendable {
    public static let standard = DrawingStore(folder: URL.applicationSupportDirectory.appending(path: "Gribouy/Drawings", directoryHint: .isDirectory))

    public let folder: URL
    private let queue = DispatchQueue(label: "Gribouy.DrawingStore", qos: .utility)

    public init(folder: URL) { self.folder = folder }

    /// Never fails. A file that can't be read is set aside, and a damaged figure is left out.
    public func load(display: String) -> [Figure] {
        queue.sync {
            let url = url(display)
            guard let data = try? Data(contentsOf: url) else { return [] }
            if let file = try? JSONDecoder().decode(DrawingFile.self, from: data) { return file.figures }
            let aside = url.appendingPathExtension("damaged")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: url, to: aside)
            return []
        }
    }

    /// No figures: no file.
    public func save(_ figures: [Figure], display: String) {
        queue.async { [self] in
            let url = url(display)
            if figures.isEmpty { try? FileManager.default.removeItem(at: url); return }
            guard let data = try? JSONEncoder().encode(DrawingFile(figures: figures)) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    public func removeAll() {
        queue.async { [self] in try? FileManager.default.removeItem(at: folder) }
    }

    /// Returns once everything asked so far is on disk.
    public func finish() { queue.sync {} }

    private func url(_ display: String) -> URL {
        folder.appending(path: display.filter { $0.isLetter || $0.isNumber || $0 == "-" } + ".json")
    }
}

private struct DrawingFile: Codable {
    var version = 1
    var figures: [Figure]

    init(figures: [Figure]) { self.figures = figures }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        figures = try c.decode([Readable].self, forKey: .figures).compactMap(\.figure)
    }

    /// One damaged figure must not take the others with it.
    private struct Readable: Decodable {
        let figure: Figure?
        init(from decoder: any Decoder) throws { figure = try? Figure(from: decoder) }
    }
}

extension Figure: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, points, pressures, color, width, hue, ratio, dash, edge, fill, stampAngle, stampHasPointer, stampMark, stampNumber, text, textSize, scale, autoResize
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func damaged(_ key: CodingKeys) -> DecodingError { .dataCorruptedError(forKey: key, in: c, debugDescription: "out of range") }
        func number(_ key: CodingKeys, _ range: ClosedRange<CGFloat>) throws -> CGFloat {
            let v = try c.decode(CGFloat.self, forKey: key)
            guard range.contains(v) else { throw damaged(key) }
            return v
        }
        let kind = try c.decode(Tool.self, forKey: .kind)
        let flat = try c.decode([CGFloat].self, forKey: .points)
        guard flat.count.isMultiple(of: 2) else { throw damaged(.points) }
        let points = try stride(from: 0, to: flat.count, by: 2).map { i in
            guard let p = Geometry.sanitize(CGPoint(x: flat[i], y: flat[i + 1])) else { throw damaged(.points) }
            return p
        }
        self.init(kind: kind, points: points,
                  colorIndex: try c.decode(Int.self, forKey: .color).clamped(0, Palette.count - 1),
                  widthIndex: try c.decode(Int.self, forKey: .width).clamped(0, WidthSpec.all.count - 1),
                  hue: try number(.hue, -1e9...1e9))
        guard isValid, kind != .laser, kind != .eraser else { throw damaged(.kind) }
        pressures = try c.decodeIfPresent([CGFloat].self, forKey: .pressures)?.map { $0.clamped(0, 1) }
        if let pressures, pressures.count != points.count { throw damaged(.pressures) }
        ratio = try number(.ratio, 0...1e9)
        dash = try c.decode(Dash.self, forKey: .dash)
        edge = try c.decode(Edge.self, forKey: .edge)
        fill = try c.decodeIfPresent(Fill.self, forKey: .fill) ?? .none
        stampAngle = try number(.stampAngle, -1e9...1e9)
        stampHasPointer = try c.decode(Bool.self, forKey: .stampHasPointer)
        stampMark = try c.decode(StampMark.self, forKey: .stampMark)
        stampNumber = (try c.decodeIfPresent(Int.self, forKey: .stampNumber) ?? 1).clamped(1, Self.maxStampNumber)
        text = try c.decode(String.self, forKey: .text)
        textSize = try c.decode(CGSize.self, forKey: .textSize)
        guard (0...1e6).contains(textSize.width), (0...1e6).contains(textSize.height) else { throw damaged(.textSize) }
        scale = try number(.scale, 0.01...1000)
        autoResize = try c.decode(Bool.self, forKey: .autoResize)
        freeze()
    }

    public func encode(to encoder: any Encoder) throws {
        /// A hundredth of a point is invisible, and makes the file half as long.
        func short(_ v: CGFloat) -> CGFloat { (v * 100).rounded() / 100 }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(points.flatMap { [short($0.x), short($0.y)] }, forKey: .points)
        try c.encodeIfPresent(pressures?.map { ($0 * 1000).rounded() / 1000 }, forKey: .pressures)
        try c.encode(colorIndex, forKey: .color)
        try c.encode(widthIndex, forKey: .width)
        try c.encode(hue, forKey: .hue)
        try c.encode(ratio, forKey: .ratio)
        try c.encode(dash, forKey: .dash)
        try c.encode(edge, forKey: .edge)
        if fill != .none { try c.encode(fill, forKey: .fill) }
        try c.encode(stampAngle, forKey: .stampAngle)
        try c.encode(stampHasPointer, forKey: .stampHasPointer)
        try c.encode(stampMark, forKey: .stampMark)
        if stampMark == .number { try c.encode(stampNumber, forKey: .stampNumber) }
        try c.encode(text, forKey: .text)
        try c.encode(textSize, forKey: .textSize)
        try c.encode(scale, forKey: .scale)
        try c.encode(autoResize, forKey: .autoResize)
    }
}
