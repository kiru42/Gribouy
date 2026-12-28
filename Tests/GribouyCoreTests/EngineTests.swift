import CoreGraphics
import Foundation
import Testing
@testable import GribouyCore

let fakeMeasure = TextMeasurer { text, size in CGFloat(text.count) * size / 2 }

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension DrawingEngine {
    func drag(_ tool: Tool, _ points: [CGPoint], shift: Bool = false, at time: TimeInterval = 0) {
        select(tool: tool)
        gesture(points, shift: shift, at: time)
    }
    func gesture(_ points: [CGPoint], shift: Bool = false, at time: TimeInterval = 0) {
        pointerDown(at: points[0], time: time)
        for p in points.dropFirst() { pointerDragged(to: p, shift: shift, time: time) }
        pointerUp(at: points[points.count - 1], time: time)
    }
}

func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

struct EngineTests {
    let engine = DrawingEngine(measure: fakeMeasure)

    @Test func drawsEveryPersistentTool() {
        var y: CGFloat = 50
        for tool in Tool.allCases where ![.text, .laser, .eraser, .fadepen].contains(tool) {
            engine.drag(tool, [pt(50, y), pt(100, y + 10), pt(200, y + 20)])
            #expect(engine.figures.last?.kind == tool)
            y += 150
        }
        #expect(engine.figures.count == 10)
    }

    @Test func tinyShapesAreDiscarded() {
        engine.drag(.rectangle, [pt(10, 10), pt(12, 12)])
        #expect(engine.figures.isEmpty && !engine.canUndo)
    }

    @Test func undoCoversDrawMoveStyleDeleteAndClear() {
        engine.drag(.line, [pt(0, 0), pt(100, 0)])
        let drawn = engine.figures
        engine.gesture([pt(50, 0), pt(50, 40)])
        #expect(engine.figures[0].origin == pt(0, 40))
        engine.setSelectedColor(3)
        engine.setSelectedDash(.dashed)
        engine.deleteSelected()
        #expect(engine.figures.isEmpty)
        engine.undo()
        #expect(engine.figures[0].dash == .dashed)
        engine.undo(); engine.undo()
        #expect(engine.figures[0].colorIndex == 1)
        engine.undo()
        #expect(engine.figures == drawn)
        engine.clear()
        engine.undo()
        #expect(engine.figures == drawn)
        engine.undo()
        #expect(engine.figures.isEmpty && !engine.canUndo)
        for _ in 0..<10 { engine.redo() }
        #expect(!engine.canRedo)
    }

    @Test func historyIsBounded() {
        for i in 0..<250 { engine.drag(.pen, [pt(CGFloat(i), 0), pt(CGFloat(i), 30)]) }
        var undone = 0
        while engine.canUndo { engine.undo(); undone += 1 }
        #expect(undone == DrawingEngine.undoLimit)
    }

    @Test func eraserRemovesWhatItCrossesInOneUndoStep() {
        engine.drag(.line, [pt(0, 0), pt(100, 0)])
        engine.drag(.pen, [pt(0, 50), pt(50, 50), pt(100, 50)])
        engine.drag(.pen, [pt(300, 50), pt(400, 50)])
        engine.drag(.eraser, [pt(50, -200), pt(50, 200)])
        #expect(engine.figures.count == 1)
        engine.undo()
        #expect(engine.figures.count == 3 && engine.erasing.isEmpty)
    }

    @Test func filledShapesLetOneDrawOverThem() {
        engine.drag(.rectangle, [pt(100, 100), pt(300, 300)])
        engine.gesture([pt(200, 100)])
        #expect(engine.hasSelection)
        engine.setSelectedFill(.solid)
        #expect(engine.figures[0].fill == .solid)
        engine.undo()
        #expect(engine.figures[0].fill == .none)
        engine.drag(.eraser, [pt(200, 200), pt(210, 200)])
        #expect(engine.figures.count == 1, "an outline is not erased from the inside")
        engine.redo()
        engine.drag(.brush, [pt(200, 200), pt(230, 230)])
        #expect(engine.figures.count == 2 && !engine.hasSelection)
        engine.undo()
        engine.drag(.eraser, [pt(200, 200), pt(210, 200)])
        #expect(engine.figures.isEmpty)
    }

    @Test func stampsAreNumbered() {
        func numbers() -> [Int] { engine.figures.map(\.stampNumber) }
        engine.select(tool: .stamp)
        engine.stampMark = .number
        for x in [100, 300, 500] as [CGFloat] { engine.gesture([pt(x, 100)]) }
        #expect(numbers() == [1, 2, 3])
        engine.undo()
        engine.gesture([pt(700, 100)])
        #expect(numbers() == [1, 2, 3], "undo gives the number back")
        engine.gesture([pt(700, 100)])
        engine.duplicateSelected()
        #expect(numbers() == [1, 2, 3, 4], "a copy is the next one")
        engine.clear()
        engine.gesture([pt(100, 100)])
        #expect(numbers() == [1], "clearing starts again")
        engine.stampMark = .check
        engine.gesture([pt(300, 100)])
        engine.gesture([pt(300, 100)])
        #expect(engine.selectedFigure?.stampMark == .check)
        engine.setSelectedStampMark(.number)
        #expect(engine.selectedFigure?.stampNumber == 2)
        engine.setSelectedStampMark(.number)
        #expect(engine.selectedFigure?.stampNumber == 2)
    }

    @Test func severalFiguresChangeTogether() {
        engine.drag(.rectangle, [pt(100, 100), pt(200, 200)])
        engine.drag(.oval, [pt(300, 100), pt(400, 200)])
        engine.drag(.brush, [pt(500, 100), pt(550, 150), pt(600, 200)])
        let drawn = engine.figures, width = CGFloat(500)
        engine.selectAll()
        #expect(engine.selectedIDs.count == 3 && engine.selectedFigure == nil && engine.selectedBounds.width == width)
        // Between the figures, but inside their common frame.
        engine.gesture([pt(250, 150), pt(250, 180), pt(270, 200)])
        #expect(engine.figures.map(\.bounds) == drawn.map { $0.bounds.offsetBy(dx: 20, dy: 50) })
        engine.undo()
        #expect(engine.figures == drawn, "one undo for all")
        engine.selectAll()
        engine.setSelectedColor(4)
        #expect(engine.figures.allSatisfy { $0.colorIndex == 4 })
        engine.undo()
        #expect(engine.figures == drawn)
        engine.selectAll()
        engine.duplicateSelected()
        #expect(engine.figures.count == 6 && engine.selectedIDs == Set(engine.figures.suffix(3).map(\.id)))
        engine.copySelected()
        engine.deleteSelected()
        #expect(engine.figures == drawn && !engine.hasSelection)
        engine.paste(at: pt(1000, 1000))
        #expect(engine.figures.count == 6 && engine.selectedBounds.midX == 1000 && engine.selectedBounds.midY == 1000)
        engine.undo()
        #expect(engine.figures == drawn)
    }

    @Test func framesAndClicksChooseFigures() {
        engine.drag(.rectangle, [pt(100, 100), pt(200, 200)])
        engine.drag(.oval, [pt(300, 100), pt(400, 200)])
        engine.drag(.brush, [pt(500, 100), pt(550, 150), pt(600, 200)])
        let ids = engine.figures.map(\.id)
        func frame(_ a: CGPoint, _ b: CGPoint, adds: Bool = false) {
            engine.pointerDown(at: a, adds: adds, frames: true, time: 0)
            engine.pointerDragged(to: b, time: 0)
            engine.pointerUp(at: b, time: 0)
        }
        func click(_ p: CGPoint) { engine.pointerDown(at: p, adds: true, time: 0); engine.pointerUp(at: p, time: 0) }
        frame(pt(50, 50), pt(320, 150))
        #expect(engine.selectedIDs == [ids[0], ids[1]] && engine.selectionFrame == nil)
        frame(pt(590, 250), pt(560, 90), adds: true)
        #expect(engine.selectedIDs == Set(ids))
        click(pt(100, 150))
        #expect(engine.selectedIDs == [ids[1], ids[2]])
        click(pt(100, 150))
        #expect(engine.selectedIDs == Set(ids))
        frame(pt(130, 130), pt(170, 170))
        #expect(!engine.hasSelection, "inside an outline there is nothing to select")
        frame(pt(550, 150), pt(550, 150))
        #expect(engine.selectedIDs == [ids[2]], "a click with ⌘ picks a stroke")
        engine.gesture([pt(550, 150), pt(550, 160)])
        #expect(engine.figures.count == 3 && engine.figures[2].points[0] == pt(500, 110))
        engine.pointerDown(at: pt(800, 800), time: 0)
        #expect(!engine.hasSelection)
        engine.cancelInteraction()
    }

    @Test func pastedThingsStayOnScreen() throws {
        let area = CGRect(x: 0, y: 30, width: 1000, height: 700)
        let image = try #require(FigureImage(data: DrawingStoreTests.png(400, 200)))
        engine.insert(image, size: image.size, at: pt(990, 40), in: area)
        #expect(engine.figures[0].bounds == CGRect(x: 600, y: 30, width: 400, height: 200) && engine.selectedIDs.count == 1)
        engine.insert(image, size: CGSize(width: 9000, height: 4500), at: pt(500, 300), in: area)
        #expect(area.contains(engine.figures[1].bounds) && engine.figures[1].bounds.width == 700)
        engine.undo()
        // A corner keeps the proportions, and one can draw over the picture.
        engine.pointerDown(at: pt(650, 100), frames: true, time: 0); engine.pointerUp(at: pt(650, 100), time: 0)
        #expect(engine.selectedFigure?.kind == .image)
        engine.gesture([pt(1005, 235), pt(1205, 235), pt(1205, 335)])
        #expect(engine.figures[0].bounds.size == CGSize(width: 600, height: 300))
        engine.deselect()
        engine.drag(.brush, [pt(700, 100), pt(750, 120)])
        #expect(engine.figures.map(\.kind) == [.image, .brush])
        engine.drag(.eraser, [pt(700, 90), pt(700, 110)])
        #expect(engine.figures.map(\.kind) == [.image], "erasing over a picture leaves it")

        engine.insert(text: String(repeating: "mot ", count: 300), at: pt(0, 0), in: area)
        let text = engine.figures[1]
        #expect(area.contains(text.bounds) && !text.autoResize)
    }

    @Test func clickingAStrokeNeverSelectsIt() {
        engine.drag(.brush, [pt(0, 0), pt(100, 0)])
        engine.drag(.brush, [pt(50, 0), pt(50, 100)])
        #expect(engine.figures.count == 2 && !engine.hasSelection)
    }

    @Test func resizeKeepsTheGrabbedOffsetAndTheOppositeCorner() {
        engine.drag(.rectangle, [pt(100, 100), pt(200, 200)])
        engine.gesture([pt(150, 100), pt(150, 100)])
        #expect(engine.hasSelection)
        engine.gesture([pt(207, 207), pt(257, 307)])
        #expect(engine.figures[0].points == [pt(100, 100), pt(250, 300)])
        #expect(abs(engine.figures[0].ratio - 0.75) < 0.001)
        engine.gesture([pt(250, 200), pt(250, 200)])
        engine.gesture([pt(255, 305), pt(400, 320)], shift: true)
        let b = engine.figures[0].bounds
        #expect(abs(b.width / b.height - 0.75) < 0.001)
    }

    @Test func textLifecycle() {
        engine.select(tool: .text)
        engine.pointerDown(at: pt(100, 100), time: 0)
        #expect(engine.textDraft != nil)
        engine.commitText("  \n ")
        #expect(engine.figures.isEmpty && !engine.canUndo)
        engine.pointerDown(at: pt(100, 100), time: 0)
        engine.commitText("Bonjour\n")
        #expect(engine.figures[0].text == "Bonjour")
        engine.gesture([pt(120, 100), pt(120, 100)])
        engine.editSelectedText()
        #expect(engine.textDraft?.figureID == engine.figures[0].id)
        engine.commitText("Salut")
        #expect(engine.figures.count == 1 && engine.figures[0].text == "Salut")
        engine.undo()
        #expect(engine.figures[0].text == "Bonjour")
        engine.gesture([pt(120, 100), pt(120, 100)])
        engine.editSelectedText()
        engine.commitText("")
        #expect(engine.figures.isEmpty)
    }

    @Test func fadingInkDisappearsAndSpaceHoldsIt() {
        engine.drag(.fadepen, [pt(0, 0), pt(100, 0)], at: 10)
        #expect(engine.fadeFigures.count == 1 && engine.figures.isEmpty && engine.needsTick)
        engine.tick(12)
        #expect(engine.fadeAlpha < 1 && engine.fadeAlpha > 0)
        engine.setFadePaused(true, time: 12)
        engine.tick(100)
        #expect(engine.fadeAlpha == 1 && engine.fadeFigures.count == 1)
        engine.setFadePaused(false, time: 100)
        engine.tick(103)
        #expect(engine.fadeFigures.isEmpty && !engine.needsTick)
    }

    @Test func laserAndRippleEnd() {
        engine.drag(.laser, (0..<20).map { pt(CGFloat($0) * 10, 0) }, at: 5)
        engine.gesture([pt(500, 500)], at: 5)
        #expect(engine.lasers.count == 1 && engine.ripples.count == 1)
        engine.tick(8)
        #expect(engine.lasers.isEmpty && engine.ripples.isEmpty && !engine.needsTick)
    }

    @Test func changingScreensKeepsDrawings() {
        engine.drag(.pen, [pt(0, 0), pt(50, 50)])
        let first = engine.exchangeDocument(DrawingDocument())
        #expect(engine.figures.isEmpty)
        engine.drag(.pen, [pt(0, 0), pt(80, 50)])
        _ = engine.exchangeDocument(first)
        #expect(engine.figures.count == 1 && engine.canUndo)
    }

    @Test func invalidPointsAreIgnored() {
        engine.select(tool: .brush)
        engine.pointerDown(at: pt(.nan, 0), time: 0)
        #expect(engine.draft == nil)
        engine.pointerDown(at: pt(0, 0), time: 0)
        engine.pointerDragged(to: pt(.infinity, 0), time: 0)
        engine.pointerUp(at: pt(.nan, .nan), time: 0)
        #expect(engine.figures.count == 1)
    }

    /// Every visible change must be reported, or stale pixels stay on screen.
    @Test func reportedAreasCoverEveryChange() {
        var dirty = CGRect.null
        engine.onFiguresChanged = { dirty = dirty.union($0) }
        engine.drag(.oval, [pt(100, 100), pt(300, 250)])
        #expect(dirty.contains(engine.figures[0].paintedBounds))
        let before = engine.figures[0].paintedBounds
        dirty = .null
        engine.gesture([pt(200, 100), pt(600, 500)])
        #expect(dirty.contains(before) && dirty.contains(engine.figures[0].paintedBounds))
        dirty = .null
        engine.undo()
        #expect(dirty.contains(before))
    }

    /// Thousands of random actions, including nonsense ones, while rendering.
    @Test(arguments: 0..<12) func survivesRandomUse(seed: Int) {
        var random = SeededRandom(state: UInt64(seed) &* 7919 &+ 1)
        let engine = DrawingEngine(measure: fakeMeasure)
        let renderer = Renderer(measure: fakeMeasure)
        let ctx = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let picture = FigureImage(data: DrawingStoreTests.png(64, 32))!
        var time: TimeInterval = 0
        func point() -> CGPoint {
            switch Int.random(in: 0..<40, using: &random) {
            case 0: pt(.nan, 1)
            case 1: pt(1e12, -1e12)
            case 2: engine.figures.randomElement(using: &random)?.origin ?? .zero
            default: pt(.random(in: -50...450, using: &random), .random(in: -50...350, using: &random))
            }
        }
        for step in 0..<4000 {
            time += .random(in: 0...0.2, using: &random)
            switch Int.random(in: 0..<30, using: &random) {
            case 0...2: engine.select(tool: Tool.allCases.randomElement(using: &random)!)
            case 3...6: engine.pointerDown(at: point(), pressure: Bool.random(using: &random) ? .random(in: -1...2, using: &random) : nil, adds: Int.random(in: 0..<3, using: &random) == 0, frames: Int.random(in: 0..<4, using: &random) == 0, time: time)
            case 7...15: engine.pointerDragged(to: point(), pressure: Bool.random(using: &random) ? 0.7 : nil, shift: .random(using: &random), time: time)
            case 16...18: engine.pointerUp(at: point(), time: time)
            case 19: engine.undo()
            case 20: engine.redo()
            case 21: engine.copySelected(); engine.paste(at: point())
            case 22: engine.duplicateSelected()
            case 23: engine.setSelectedWidth(.random(in: -3...9, using: &random)); engine.setSelectedColor(.random(in: -3...9, using: &random))
                engine.stampMark = StampMark.allCases.randomElement(using: &random)!; engine.setSelectedStampMark(engine.stampMark)
            case 24: if step % 2 == 0 { engine.selectAll() } else { engine.editSelectedText() }
            case 25: engine.commitText(["", "a", "deux mots", "Un texte bien plus long\nsur deux lignes"].randomElement(using: &random)!)
            case 26: engine.insert(picture, size: picture.size, at: point(), in: CGRect(x: 0, y: 0, width: 400, height: 300)); engine.setFadePaused(.random(using: &random), time: time)
            case 27: engine.colorIndex = .random(in: -2...9, using: &random); engine.widthIndex = .random(in: -2...9, using: &random)
            case 28: if step % 5 == 0 { engine.clear() } else { engine.deleteSelected() }
            default: engine.tick(time)
            }
            _ = engine.pointerMoved(to: point())
            #expect(!engine.figures.contains { !$0.isValid })
            let ids = Set(engine.figures.map(\.id))
            #expect(ids.count == engine.figures.count && engine.selectedIDs.isSubset(of: ids))
            if step % 20 == 0 {
                for f in engine.figures + engine.fadeFigures { renderer.draw(f, in: ctx, alpha: engine.fadeAlpha, erased: engine.erasing.contains(f.id)) }
                if let draft = engine.draft { renderer.draw(draft, in: ctx) }
                for laser in engine.lasers { renderer.draw(laser: laser, in: ctx) }
                if let trail = engine.eraserTrail { renderer.draw(eraserTrail: trail, in: ctx) }
                for ripple in engine.ripples { renderer.draw(ripple: ripple, at: time, in: ctx) }
                renderer.drawSelection(of: engine.selectedFigures, in: ctx)
                if let frame = engine.selectionFrame { renderer.draw(selectionFrame: frame, in: ctx) }
                if let f = engine.selectedFigure { renderer.drawSelection(of: f, hovered: engine.hoveredHandle, in: ctx) }
            }
        }
    }
}
