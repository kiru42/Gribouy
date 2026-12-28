import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import GribouyCore

struct RendererTests {
    static func sample() -> [Figure] {
        var figures: [Figure] = []
        for (row, color) in [1, 0, 5].enumerated() {
            let y = CGFloat(row) * 260 + 60
            let wave = (0..<40).map { pt(30 + CGFloat($0) * 4, y + 20 * sin(CGFloat($0) / 4)) }
            for (i, kind) in [Tool.brush, .pen, .highlighter].enumerated() {
                var f = Figure(kind: kind, points: wave.map { pt($0.x, $0.y + CGFloat(i) * 60) }, colorIndex: color, hue: 30)
                f.freeze()
                figures.append(f)
            }
            for (i, kind) in [Tool.arrow, .flatArrow, .line, .rectangle, .diamond, .oval].enumerated() {
                var f = Figure(kind: kind, points: [pt(230 + CGFloat(i % 3) * 190, y + CGFloat(i / 3) * 110), pt(380 + CGFloat(i % 3) * 190, y + 70 + CGFloat(i / 3) * 110)], colorIndex: color, hue: 80)
                f.dash = Dash(rawValue: i % 3)!
                f.edge = i == 4 ? .sharp : .round
                figures.append(f)
            }
            for (i, kind) in [Tool.rectangle, .diamond, .oval].enumerated() {
                var f = Figure(kind: kind, points: [pt(1240 + CGFloat(i % 2) * 70, y + 100 + CGFloat(i / 2) * 60), pt(1290 + CGFloat(i % 2) * 70, y + 140 + CGFloat(i / 2) * 60)], colorIndex: color, hue: 80)
                f.fill = i == 1 ? .solid : .tint
                figures.append(f)
            }
            for (i, mark) in StampMark.allCases.enumerated() {
                var f = Figure(kind: .stamp, points: [pt(840 + CGFloat(i % 2) * 130, y + CGFloat(i / 2) * 110)], colorIndex: color, hue: 200)
                (f.stampMark, f.stampNumber) = (mark, [1, 27, 345][row])
                if i > 0 { f.pointStamp(at: pt(f.origin.x + 60, f.origin.y + CGFloat(i - 2) * 50)) }
                figures.append(f)
            }
            var photo = Figure(kind: .image, points: [pt(1240, y + 20), pt(1300, y + 60)])
            (photo.image, photo.edge) = (FigureImage(data: DrawingStoreTests.png(60, 40)), .sharp)
            figures.append(photo)
            var text = Figure(kind: .text, points: [pt(1060, y)], colorIndex: color, hue: 10)
            text.text = "Déjà vu\nça marche"
            text.fitText(.coreText)
            figures.append(text)
        }
        return figures
    }

    static func context(_ w: Int, _ h: Int) -> CGContext {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        return ctx
    }

    /// Nothing may be painted outside `paintedBounds`, otherwise partial redraws leave traces.
    @Test func paintsOnlyInsideItsBounds() {
        for figure in Self.sample() {
            for erased in [false, true] {
                let ctx = Self.context(1400, 840)
                Renderer().draw(figure, in: ctx, erased: erased)
                let r = figure.paintedBounds.integral
                let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
                var inside = 0, outside = 0
                for y in 0..<840 { for x in 0..<1400 where bytes[(y * 1400 + x) * 4 + 3] != 0 {
                    if r.contains(pt(CGFloat(x) + 0.5, CGFloat(y) + 0.5)) { inside += 1 } else { outside += 1 }
                } }
                #expect(inside > 20 && outside == 0, "\(figure.kind) erased=\(erased) inside=\(inside) outside=\(outside)")
            }
        }
    }

    /// Set GRIBOUY_SNAPSHOT to a file path to look at the result.
    @Test func snapshot() throws {
        guard let path = ProcessInfo.processInfo.environment["GRIBOUY_SNAPSHOT"] else { return }
        if let font = ProcessInfo.processInfo.environment["GRIBOUY_FONT"] { TextFont.register(URL(fileURLWithPath: font)) }
        let ctx = Self.context(1400, 840)
        ctx.setFillColor(CGColor(srgbRed: 0.85, green: 0.9, blue: 0.95, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1400, height: 840))
        let renderer = Renderer()
        for f in Self.sample() { renderer.draw(f, in: ctx) }
        let laser = TimedStroke(points: (0..<50).map { pt(1080 + CGFloat($0) * 5, 700 + 30 * sin(CGFloat($0) / 6)) }, times: Array(repeating: 0, count: 50), widthIndex: 2)
        renderer.draw(laser: laser, in: ctx)
        renderer.drawSelection(of: Self.sample()[6], hovered: .b, in: ctx)
        let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    /// The exported picture is the same as what the screen shows, at the right place and with a transparent background.
    @Test func exportsFiguresAlone() throws {
        let figures = Self.sample(), area = CGRect(x: 0, y: 0, width: 1400, height: 840)
        let (image, covered) = try #require(Renderer().image(of: figures, in: area, scale: 1))
        #expect(image.width == Int(covered.width) && image.height == Int(covered.height) && area.contains(covered))
        let expected = Self.context(1400, 840)
        let renderer = Renderer()
        for f in figures { renderer.draw(f, in: expected) }
        let whole = try #require(expected.makeImage()?.cropping(to: covered))
        func bytes(_ i: CGImage) -> [UInt8] {
            let ctx = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
            return Array(UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: UInt8.self), count: i.width * i.height * 4))
        }
        let a = bytes(image), b = bytes(whole)
        #expect(a.count == b.count && zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 2 })
        #expect(stride(from: 3, to: a.count, by: 4).contains { a[$0] == 0 })
        let double = try #require(Renderer().image(of: figures, in: area, scale: 2))
        #expect(double.image.width == image.width * 2)
        #expect(Renderer().image(of: [], in: area, scale: 2) == nil)
        #expect(Renderer().image(of: figures, in: CGRect(x: 9000, y: 9000, width: 10, height: 10), scale: 2) == nil)
    }

    @Test func pagesBecomeAPDF() throws {
        let figures = Self.sample(), screen = CGRect(x: 0, y: 0, width: 1400, height: 840), board = CGRect(x: 100, y: 50, width: 1200, height: 700)
        var p = Preferences()
        p.boardPattern = .grid
        let data = try #require(Renderer().pdf(of: [figures, [figures[3]], figures], board: board, screen: screen, style: BoardStyle(p)))
        let document = try #require(CGPDFDocument(CGDataProvider(data: data as CFData)!))
        #expect(document.numberOfPages == 3)
        let page = try #require(document.page(at: 1)), box = page.getBoxRect(.mediaBox)
        #expect(box.width >= board.width && box.height >= board.height && box.width <= screen.width && box.height <= screen.height)
        if let path = ProcessInfo.processInfo.environment["GRIBOUY_SNAPSHOT"] { try data.write(to: URL(fileURLWithPath: path + ".pdf")) }
        #expect(Renderer().pdf(of: [], board: board, screen: screen, style: BoardStyle(p)) == nil)
    }

    @Test func cacheIsTrimmed() {
        let renderer = Renderer(), ctx = Self.context(100, 100)
        let figures = Self.sample()
        for f in figures { renderer.draw(f, in: ctx) }
        #expect(renderer.cachedCount == 9)
        renderer.trimCache(keeping: [figures[0].id])
        #expect(renderer.cachedCount == 1)
    }
}
