import CoreGraphics
import Foundation

public enum PointerShape: Equatable, Sendable {
    case crosshair, move, pointingHand, resizeNWSE, resizeNESW, resizeVertical, resizeHorizontal
}

/// Text being typed. The view shows a real text field and hands the result back to the engine.
public struct TextDraft: Equatable, Sendable {
    /// The figure being edited, or nil for new text.
    public var figureID: UUID?
    public var figure: Figure
}

public struct TimedStroke: Equatable, Sendable {
    public var points: [CGPoint]
    var times: [TimeInterval]
    public let widthIndex: Int
}

public struct Ripple: Equatable, Sendable {
    public static let duration: TimeInterval = 0.7
    public let center: CGPoint
    public let start: TimeInterval
}

/// Figures and their history. One per display, so that switching screens loses nothing.
public struct DrawingDocument: Equatable, Sendable {
    public internal(set) var figures: [Figure] = []
    var undoStack: [[Figure]] = []
    var redoStack: [[Figure]] = []
    public init(figures: [Figure] = []) { self.figures = figures }
}

/// All the drawing behavior, without any UI. Points use a top-left origin.
/// Not thread safe: the app only uses it on the main thread.
public final class DrawingEngine {
    public struct Options: Equatable, Sendable {
        public var smoothing = true
        public var laserDuration: TimeInterval = 2
        public var fadeDelay: TimeInterval = 1.5
        public var fadeDuration: TimeInterval = 1
        public init() {}
    }

    private enum Interaction {
        case idle
        case drawing(straightFrom: Int?)
        case moving(last: CGPoint, before: [Figure], moved: Bool)
        case resizing(Handle, original: Figure, offset: CGPoint, before: [Figure])
        case erasing
        case laser
        /// Frames figures, added to the ones already selected.
        case framing(from: CGPoint, base: Set<UUID>)
    }

    static let undoLimit = 100
    static let eraserTrailDuration: TimeInterval = 0.1

    public private(set) var document = DrawingDocument()
    public private(set) var draft: Figure?
    public private(set) var fadeFigures: [Figure] = []
    public private(set) var lasers: [TimedStroke] = []
    public private(set) var eraserTrail: TimedStroke?
    public private(set) var ripples: [Ripple] = []
    public private(set) var erasing: Set<UUID> = []
    public private(set) var selectedIDs: Set<UUID> = []
    /// The frame being dragged to select figures.
    public private(set) var selectionFrame: CGRect?
    public private(set) var hoveredHandle: Handle?
    public private(set) var textDraft: TextDraft?
    public private(set) var hue = CGFloat.random(in: 0..<360)

    public var options = Options()
    public private(set) var tool: Tool = .brush
    public var colorIndex = 1 { didSet { colorIndex = colorIndex.clamped(0, Palette.count - 1) } }
    public var widthIndex = 2 { didSet { widthIndex = widthIndex.clamped(0, WidthSpec.all.count - 1) } }

    /// The mark of the next stamps.
    public var stampMark = StampMark.cross
    /// Follows the numbers on screen, so that undoing or clearing also rewinds the count.
    public var nextStampNumber: Int {
        min(Figure.maxStampNumber, (figures.lazy.filter { $0.kind == .stamp && $0.stampMark == .number }.map(\.stampNumber).max() ?? 0) + 1)
    }

    /// Finished figures changed inside this area.
    public var onFiguresChanged: (CGRect) -> Void = { _ in }
    /// The stroke in progress, laser, eraser, fading strokes or selection changed inside this area.
    public var onOverlayChanged: (CGRect) -> Void = { _ in }
    /// The selection or its style changed.
    public var onSelectionChanged: () -> Void = {}

    private let measure: TextMeasurer
    private var interaction = Interaction.idle
    private var clipboard: [Figure] = []
    private var fadeIdleSince: TimeInterval?
    private var lastTime: TimeInterval = 0
    private var isFadePaused = false
    private var fadeAlphaShown: CGFloat = 1

    public init(measure: TextMeasurer = .coreText) { self.measure = measure }

    // MARK: State

    public var figures: [Figure] { document.figures }
    public var canUndo: Bool { !document.undoStack.isEmpty }
    public var canRedo: Bool { !document.redoStack.isEmpty }
    public var hasSelection: Bool { !selectedIDs.isEmpty }
    public var selectedFigures: [Figure] { hasSelection ? figures.filter { selectedIDs.contains($0.id) } : [] }
    /// nil when several figures are selected: only one at a time can be resized or edited.
    public var selectedFigure: Figure? { selectedIDs.count == 1 ? figures.first { selectedIDs.contains($0.id) } : nil }
    /// Around everything selected.
    public var selectedBounds: CGRect { selectedFigures.reduce(CGRect.null) { $0.union($1.bounds) } }
    private var selectionArea: CGRect { selectedFigures.reduce(CGRect.null) { $0.union($1.selectionBounds) } }
    public var isBusy: Bool { if case .idle = interaction { false } else { true } }
    public var isTransforming: Bool {
        switch interaction { case .moving, .resizing: true; default: false }
    }
    /// True while something must be animated.
    public var needsTick: Bool { !lasers.isEmpty || eraserTrail != nil || !ripples.isEmpty || (!fadeFigures.isEmpty && fadeIdleSince != nil) }
    public var fadeAlpha: CGFloat { fadeAlphaShown }

    public func select(tool newTool: Tool) {
        guard newTool != tool, Tool.allCases.contains(newTool) else { return }
        cancelInteraction()
        deselect()
        tool = newTool
    }

    /// Swaps in another display's drawings and returns the current ones.
    public func exchangeDocument(_ other: DrawingDocument) -> DrawingDocument {
        cancelInteraction()
        clearEphemera()
        deselect()
        textDraft = nil
        let current = document
        document = other
        onFiguresChanged(.infinite)
        return current
    }

    /// Removes everything. The drawings can be brought back with undo.
    public func clear() {
        cancelInteraction()
        clearEphemera()
        deselect()
        textDraft = nil
        guard !figures.isEmpty else { return }
        commit([])
    }

    /// Stops the current gesture, keeping what was drawn so far.
    public func cancelInteraction() {
        switch interaction {
        case .idle: return
        case .drawing: finishDraft()
        case .moving(_, let before, let moved): if moved { record(before) }
        case .resizing(_, let original, _, let before): finishResize(original: original, before: before)
        case .erasing: finishErasing()
        case .laser: break
        case .framing(let start, let base): finishFraming(from: start, base: base)
        }
        interaction = .idle
        onSelectionChanged()
    }

    private func clearEphemera() {
        fadeFigures = []
        lasers = []
        ripples = []
        eraserTrail = nil
        fadeIdleSince = nil
        fadeAlphaShown = 1
        onOverlayChanged(.infinite)
    }

    // MARK: Pointer

    /// `adds` adds the figure to the selection, or takes it out. `frames` selects instead of drawing.
    public func pointerDown(at rawPoint: CGPoint, pressure: CGFloat? = nil, adds: Bool = false, frames: Bool = false, time: TimeInterval) {
        guard let p = Geometry.sanitize(rawPoint) else { return }
        lastTime = time
        cancelInteraction()
        guard textDraft == nil else { return }

        if frames {
            let base = adds ? selectedIDs : []
            select(base)
            selectionFrame = CGRect(origin: p, size: .zero)
            interaction = .framing(from: p, base: base)
            return
        }
        if let selected = selectedFigure {
            if let handle = selected.handle(at: p) {
                if handle == .autoResize {
                    updateSelected { $0.fitText(self.measure) }
                    return
                }
                let anchor = selected.anchor(of: handle)
                setHoveredHandle(nil)
                interaction = .resizing(handle, original: selected, offset: CGPoint(x: p.x - anchor.x, y: p.y - anchor.y), before: figures)
                onSelectionChanged()
                return
            }
        }
        if adds, hasSelection || tool.canSelect, let figure = figures.last(where: { $0.isHit(at: p) }) {
            select(selectedIDs.symmetricDifference([figure.id]))
            return
        }
        if isOverSelection(p) {
            interaction = .moving(last: p, before: figures, moved: false)
            setHoveredHandle(nil)
            onSelectionChanged()
            return
        }
        deselect()

        if tool.canSelect, let index = figures.lastIndex(where: { $0.isHit(at: p) }) {
            let before = figures
            let figure = document.figures.remove(at: index)
            document.figures.append(figure)
            selectedIDs = [figure.id]
            interaction = .moving(last: p, before: before, moved: false)
            onFiguresChanged(figure.paintedBounds)
            onOverlayChanged(figure.selectionBounds)
            onSelectionChanged()
            return
        }

        switch tool {
        case .laser:
            lasers.append(TimedStroke(points: [p], times: [time], widthIndex: widthIndex))
            interaction = .laser
        case .eraser:
            eraserTrail = TimedStroke(points: [p], times: [time], widthIndex: widthIndex)
            interaction = .erasing
            erase(from: p, to: p)
        case .text:
            var figure = Figure(kind: .text, points: [p], colorIndex: colorIndex, widthIndex: widthIndex, hue: hue)
            figure.points[0].y -= figure.width.fontSize * Constants.lineHeight / 2
            textDraft = TextDraft(figureID: nil, figure: figure)
        default:
            var figure = Figure(kind: tool, points: [p], colorIndex: colorIndex, widthIndex: widthIndex, hue: hue)
            if tool.isLinear || tool.isBox { figure.points.append(p) }
            if tool.isFreehand, let pressure { figure.pressures = [pressure.clamped(0, 1)] }
            if tool == .stamp { (figure.stampMark, figure.stampNumber) = (stampMark, nextStampNumber) }
            if tool == .fadepen { pauseFade() }
            draft = figure
            interaction = .drawing(straightFrom: nil)
        }
        onOverlayChanged(overlayBounds)
    }

    public func pointerDragged(to rawPoint: CGPoint, pressure: CGFloat? = nil, shift: Bool = false, time: TimeInterval) {
        guard let p = Geometry.sanitize(rawPoint) else { return }
        lastTime = time
        switch interaction {
        case .idle: return
        case .laser:
            guard !lasers.isEmpty else { return }
            lasers[lasers.count - 1].append(p, time)
            onOverlayChanged(lasers[lasers.count - 1].bounds)
        case .erasing:
            let last = eraserTrail?.points.last ?? p
            if eraserTrail == nil { eraserTrail = TimedStroke(points: [], times: [], widthIndex: widthIndex) }
            eraserTrail?.append(p, time)
            erase(from: last, to: p)
            onOverlayChanged(eraserTrail?.bounds ?? .null)
        case .moving(let last, let before, _):
            guard p != last, hasSelection else { return }
            changeSelected { $0.translate(dx: p.x - last.x, dy: p.y - last.y) }
            interaction = .moving(last: p, before: before, moved: true)
        case .resizing(let handle, let original, let offset, _):
            guard let i = figures.firstIndex(where: { $0.id == original.id }) else { return }
            let resized = original.resized(handle, to: CGPoint(x: p.x - offset.x, y: p.y - offset.y), lock: shift, measure: measure)
            change(at: i) { $0 = resized }
        case .framing(let start, let base):
            let old = selectionFrame ?? .null, frame = Geometry.boundingBox([start, p])
            selectionFrame = frame
            let ids = Self.isClick(frame) ? base : base.union(figures.lazy.filter { $0.isInside(frame: frame) }.map(\.id))
            if ids != selectedIDs { select(ids) }
            onOverlayChanged(old.union(frame).insetBy(dx: -2, dy: -2))
        case .drawing(let anchor):
            extendDraft(to: p, pressure: pressure, shift: shift, anchor: anchor)
        }
    }

    public func pointerUp(at rawPoint: CGPoint, time: TimeInterval) {
        guard case .laser = interaction, let p = Geometry.sanitize(rawPoint), let laser = lasers.last else {
            lastTime = time
            cancelInteraction()
            return
        }
        interaction = .idle
        if let first = laser.points.first, Geometry.distance(first, p) < Constants.minFigureLength, laser.points.count < 10 {
            onOverlayChanged(laser.bounds)
            lasers.removeLast()
            ripples.append(Ripple(center: p, start: time))
        }
        onOverlayChanged(overlayBounds)
    }

    /// Call when the pointer moves without a button pressed.
    public func pointerMoved(to p: CGPoint) -> PointerShape {
        if let selected = selectedFigure {
            let handle = selected.handle(at: p)
            setHoveredHandle(handle)
            if let handle { return Self.shape(for: handle, on: selected) }
        }
        if isOverSelection(p) { return .move }
        if tool.canSelect, figures.contains(where: { $0.isHit(at: p) }) { return .move }
        return .crosshair
    }

    private static func shape(for handle: Handle, on figure: Figure) -> PointerShape {
        switch handle {
        case .top, .bottom: return .resizeVertical
        case .left, .right: return .resizeHorizontal
        case .autoResize: return .pointingHand
        default:
            guard figure.kind.isBox || figure.kind == .text else { return .pointingHand }
            let corner = figure.corner(handle), r = figure.bounds
            return (corner.x <= r.midX) == (corner.y <= r.midY) ? .resizeNWSE : .resizeNESW
        }
    }

    // MARK: Drawing

    private func extendDraft(to p: CGPoint, pressure: CGFloat?, shift: Bool, anchor: Int?) {
        guard var figure = draft else { return }
        draft = nil // Keeps the point array uniquely referenced while it grows.
        defer { draft = figure }

        if figure.kind.isFreehand {
            let count = figure.points.count
            if shift {
                let from = min(anchor ?? count - 1, count - 1)
                let before = Geometry.boundingBox(figure.points[from...])
                figure.points = Geometry.straightSegment(figure.points, anchor: from, to: p)
                if let old = figure.pressures {
                    let kept = Array(old.prefix(figure.points.count))
                    figure.pressures = kept + Array(repeating: kept.last ?? 0.5, count: figure.points.count - kept.count)
                }
                interaction = .drawing(straightFrom: from)
                onOverlayChanged(tail(of: figure, from: from).union(before.insetBy(dx: -margin(figure), dy: -margin(figure))))
            } else {
                guard figure.points.last != p else { return }
                figure.points.append(p)
                if let last = figure.pressures?.last { figure.pressures?.append((pressure ?? last).clamped(0, 1)) }
                interaction = .drawing(straightFrom: nil)
                onOverlayChanged(tail(of: figure, from: figure.points.count - 16))
            }
            return
        }

        let before = figure.paintedBounds
        if figure.kind == .stamp {
            figure.pointStamp(at: p)
        } else {
            var q = p
            if shift {
                q = figure.kind.isLinear ? Geometry.softSnap(from: figure.origin, to: p)
                    : Geometry.lockAspectRatio(from: figure.origin, to: p, ratio: 1)
            }
            figure.points[1] = q
        }
        onOverlayChanged(before.union(figure.paintedBounds))
    }

    private func margin(_ figure: Figure) -> CGFloat {
        max(figure.kind == .highlighter ? figure.width.highlighter : figure.width.brush, 4) * 2 + 8
    }

    /// The part of a growing stroke that can still change. Everything before it is stable.
    private func tail(of figure: Figure, from index: Int) -> CGRect {
        let m = margin(figure)
        // The rainbow is composited as a whole, but only its tail changes too.
        return Geometry.boundingBox(figure.points[max(0, index - 16)...]).insetBy(dx: -m, dy: -m)
    }

    private func finishDraft() {
        guard var figure = draft else { return }
        draft = nil
        let painted = figure.paintedBounds
        onOverlayChanged(painted)

        if figure.kind.isLinear || figure.kind.isBox {
            guard Geometry.distance(figure.origin, figure.end) >= Constants.minFigureLength else { return }
            if figure.kind == .arrow { figure.points[1] = figure.arrowPolygon[3] }
            figure.updateRatio()
        }
        if figure.kind.isBrush, options.smoothing, !figure.isRainbow {
            let kept = Geometry.indicesFilteringClosePoints(figure.points, minDistance: figure.width.smoothing)
            figure.points = kept.map { figure.points[$0] }
            figure.pressures = figure.pressures.map { p in kept.map { p[$0] } }
        }
        figure.freeze()
        advanceHue(by: figure)
        if figure.kind == .fadepen {
            fadeFigures.append(figure)
            fadeIdleSince = isFadePaused ? nil : lastTime
            onOverlayChanged(figure.paintedBounds)
        } else {
            commit(figures + [figure])
        }
    }

    private func advanceHue(by figure: Figure) {
        if figure.isRainbow { hue = (hue + figure.hueSpan).truncatingRemainder(dividingBy: 360) }
    }

    // MARK: Eraser

    private func erase(from a: CGPoint, to b: CGPoint) {
        for figure in figures where !erasing.contains(figure.id) && figure.isErased(byMovingFrom: a, to: b) {
            erasing.insert(figure.id)
            onFiguresChanged(figure.paintedBounds)
        }
        for figure in fadeFigures where !erasing.contains(figure.id) && figure.touches(segment: a, b) {
            erasing.insert(figure.id)
            onOverlayChanged(figure.paintedBounds)
        }
    }

    private func finishErasing() {
        guard !erasing.isEmpty else { return }
        let erased = erasing
        erasing = []
        for figure in fadeFigures where erased.contains(figure.id) { onOverlayChanged(figure.paintedBounds) }
        fadeFigures.removeAll { erased.contains($0.id) }
        if figures.contains(where: { erased.contains($0.id) }) { commit(figures.filter { !erased.contains($0.id) }) }
    }

    // MARK: Animation

    /// Space keeps fading strokes on screen for as long as it is held.
    public func setFadePaused(_ paused: Bool, time: TimeInterval) {
        guard paused != isFadePaused else { return }
        isFadePaused = paused
        if paused { pauseFade() } else if !fadeFigures.isEmpty, draft?.kind != .fadepen { fadeIdleSince = time }
    }

    private func pauseFade() {
        fadeIdleSince = nil
        if fadeAlphaShown != 1 {
            fadeAlphaShown = 1
            onOverlayChanged(fadeBounds)
        }
    }

    public func tick(_ now: TimeInterval) {
        lastTime = now
        let isDrawing = isBusy
        for i in lasers.indices {
            let before = lasers[i].bounds
            if lasers[i].prune(before: now - options.laserDuration, keepLast: isDrawing && i == lasers.count - 1) { onOverlayChanged(before) }
        }
        lasers.removeAll { $0.points.isEmpty }

        if var trail = eraserTrail {
            let before = trail.bounds
            if trail.prune(before: now - Self.eraserTrailDuration, keepLast: isDrawing) { onOverlayChanged(before) }
            eraserTrail = trail.points.isEmpty ? nil : trail
        }

        for ripple in ripples { onOverlayChanged(Self.bounds(of: ripple)) }
        ripples.removeAll { now - $0.start >= Ripple.duration }

        if let since = fadeIdleSince, !fadeFigures.isEmpty {
            let progress = (now - since - options.fadeDelay) / max(options.fadeDuration, 0.05)
            let alpha = CGFloat(1 - progress).clamped(0, 1)
            if alpha != fadeAlphaShown {
                fadeAlphaShown = alpha
                onOverlayChanged(fadeBounds)
            }
            if alpha == 0 {
                fadeFigures = []
                fadeIdleSince = nil
                fadeAlphaShown = 1
            }
        }
    }

    private static func bounds(of ripple: Ripple) -> CGRect {
        CGRect(origin: ripple.center, size: .zero).insetBy(dx: -64, dy: -64)
    }
    private var fadeBounds: CGRect { fadeFigures.reduce(CGRect.null) { $0.union($1.paintedBounds) } }

    private var overlayBounds: CGRect {
        var r = fadeBounds
        if let draft { r = r.union(draft.paintedBounds) }
        for laser in lasers { r = r.union(laser.bounds) }
        for ripple in ripples { r = r.union(Self.bounds(of: ripple)) }
        if let eraserTrail { r = r.union(eraserTrail.bounds) }
        r = r.union(selectionArea)
        return r
    }

    // MARK: Selection

    public func deselect() {
        if hasSelection { select([]) }
    }

    /// Strokes included: a click never picks them, so that one can draw over them.
    public func selectAll() {
        guard !isBusy, textDraft == nil else { return }
        select(Set(figures.map(\.id)))
    }

    private func select(_ ids: Set<UUID>) {
        let old = selectionArea
        selectedIDs = ids
        hoveredHandle = nil
        onOverlayChanged(old.union(selectionArea))
        onSelectionChanged()
    }

    /// Several figures move together from anywhere inside their common frame.
    private func isOverSelection(_ p: CGPoint) -> Bool {
        guard selectedIDs.count > 1 else { return selectedFigure?.isOver(p) == true }
        return selectedBounds.insetBy(dx: -Constants.selectionMargin, dy: -Constants.selectionMargin).contains(p)
    }

    private static func isClick(_ frame: CGRect) -> Bool { max(frame.width, frame.height) < Constants.minFigureLength }

    private func finishFraming(from p: CGPoint, base: Set<UUID>) {
        guard let frame = selectionFrame else { return }
        selectionFrame = nil
        onOverlayChanged(frame.insetBy(dx: -2, dy: -2))
        // Without a frame it is a click, which picks anything, strokes included.
        if Self.isClick(frame) { select(base.symmetricDifference(figures.last { $0.isOver(p) }.map { [$0.id] } ?? [])) }
    }

    private func setHoveredHandle(_ handle: Handle?) {
        guard handle != hoveredHandle else { return }
        hoveredHandle = handle
        if let selectedFigure { onOverlayChanged(selectedFigure.selectionBounds) }
    }

    private func finishResize(original: Figure, before: [Figure]) {
        guard let i = figures.firstIndex(where: { $0.id == original.id }), figures[i] != original else { return }
        change(at: i) { f in
            if f.kind == .arrow { f.points[1] = f.arrowPolygon[3] }
            if f.kind.isBox { f.updateRatio() }
        }
        record(before)
    }

    public func setSelectedColor(_ index: Int) { updateSelected { $0.colorIndex = index.clamped(0, Palette.count - 1) } }
    public func setSelectedDash(_ dash: Dash) { updateSelected { $0.dash = dash } }
    public func setSelectedEdge(_ edge: Edge) { updateSelected { $0.edge = edge } }
    public func setSelectedFill(_ fill: Fill) { updateSelected { $0.fill = fill } }
    public func setSelectedStampMark(_ mark: StampMark) { 
        var number = nextStampNumber
        updateSelected {
            if mark == .number, $0.stampMark != .number {
                $0.stampNumber = min(number, Figure.maxStampNumber)
                number += 1
            }
            $0.stampMark = mark
        }
    }
    public func setSelectedWidth(_ index: Int) {
        updateSelected { f in
            f.widthIndex = index.clamped(0, WidthSpec.all.count - 1)
            if f.kind == .text {
                f.scale = 1
                f.fitText(self.measure)
            }
        }
    }

    public func nudgeSelected(dx: CGFloat, dy: CGFloat) { updateSelected { $0.translate(dx: dx, dy: dy) } }

    public func deleteSelected() {
        guard !isBusy, hasSelection else { return }
        let ids = selectedIDs
        deselect()
        commit(figures.filter { !ids.contains($0.id) })
    }

    public var hasCopy: Bool { !clipboard.isEmpty }
    public func copySelected() { if hasSelection { clipboard = selectedFigures } }

    public func paste(at p: CGPoint) {
        guard !isBusy, let p = Geometry.sanitize(p), !clipboard.isEmpty else { return }
        let b = clipboard.reduce(CGRect.null) { $0.union($1.bounds) }
        insert(clipboard, dx: p.x - b.midX, dy: p.y - b.midY)
    }

    /// Centered on `p`, but entirely inside `area`.
    public func insert(_ image: FigureImage, size: CGSize, at p: CGPoint, in area: CGRect) {
        guard !isBusy, let p = Geometry.sanitize(p), size.width >= 1, size.height >= 1 else { return }
        let k = min(1, area.width * 0.7 / size.width, area.height * 0.7 / size.height)
        var figure = Figure(kind: .image, points: [.zero, CGPoint(x: size.width * k, y: size.height * k)])
        (figure.image, figure.edge) = (image, .sharp)
        figure.updateRatio()
        insert(figure, at: p, in: area)
    }

    /// Long lines are wrapped.
    public func insert(text: String, at p: CGPoint, in area: CGRect) {
        guard !isBusy, let p = Geometry.sanitize(p), !text.isEmpty else { return }
        var figure = Figure(kind: .text, points: [.zero], colorIndex: colorIndex, widthIndex: widthIndex, hue: hue)
        figure.text = text
        figure.fitText(measure)
        let width = max(area.width * 0.7, 100)
        if figure.textSize.width > width {
            figure.textSize = CGSize(width: width, height: measure.height(text, widthIndex: widthIndex, wrappedTo: width))
            figure.autoResize = false
        }
        if figure.textSize.height > area.height * 0.9 { figure.scale = max(Constants.minTextScale, area.height * 0.9 / figure.textSize.height) }
        advanceHue(by: figure)
        insert(figure, at: p, in: area)
    }

    private func insert(_ figure: Figure, at p: CGPoint, in area: CGRect) {
        let size = figure.bounds.size
        insert([figure], dx: (p.x - size.width / 2).clamped(area.minX, max(area.minX, area.maxX - size.width)),
               dy: (p.y - size.height / 2).clamped(area.minY, max(area.minY, area.maxY - size.height)))
    }

    public func duplicateSelected() {
        guard !isBusy, hasSelection else { return }
        insert(selectedFigures, dx: 10, dy: 10)
    }

    private func insert(_ originals: [Figure], dx: CGFloat, dy: CGFloat) {
        var number = nextStampNumber
        let copies = originals.map { original in
            var figure = original
            figure.id = UUID()
            figure.translate(dx: dx, dy: dy)
            if figure.stampMark == .number {
                figure.stampNumber = min(number, Figure.maxStampNumber)
                number += 1
            }
            return figure
        }
        deselect()
        commit(figures + copies)
        select(Set(copies.map(\.id)))
    }

    private func updateSelected(_ body: (inout Figure) -> Void) {
        guard !isBusy, hasSelection else { return }
        let before = figures
        changeSelected(body)
        if figures != before { record(before) }
        onSelectionChanged()
    }

    private func changeSelected(_ body: (inout Figure) -> Void) {
        for i in figures.indices where selectedIDs.contains(figures[i].id) { change(at: i, body) }
    }

    private func change(at i: Int, _ body: (inout Figure) -> Void) {
        let old = document.figures[i]
        body(&document.figures[i])
        let new = document.figures[i]
        onFiguresChanged(old.paintedBounds.union(new.paintedBounds))
        onOverlayChanged(old.selectionBounds.union(new.selectionBounds))
    }

    // MARK: Text

    public func editSelectedText() {
        guard !isBusy, let figure = selectedFigure, figure.kind == .text else { return }
        deselect()
        textDraft = TextDraft(figureID: figure.id, figure: figure)
        onFiguresChanged(figure.paintedBounds)
    }

    /// Ends text editing. Empty text removes the figure.
    public func commitText(_ text: String) {
        guard let current = textDraft else { return }
        textDraft = nil
        var figure = current.figure
        let trailing = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{200B}\u{200C}\u{200D}\u{FEFF}"))
        var scalars = String.UnicodeScalarView(text.unicodeScalars)
        while let last = scalars.last, trailing.contains(last) { scalars.removeLast() }
        figure.text = String(scalars)
        if figure.autoResize {
            figure.fitText(measure)
        } else {
            figure.textSize.height = measure.height(figure.text, widthIndex: figure.widthIndex, wrappedTo: figure.textSize.width)
        }

        onFiguresChanged(current.figure.paintedBounds)
        if let id = current.figureID, let i = figures.firstIndex(where: { $0.id == id }) {
            guard figure != figures[i] else { return }
            var next = figures
            if figure.text.isEmpty { next.remove(at: i) } else { next[i] = figure }
            commit(next)
        } else if !figure.text.isEmpty {
            advanceHue(by: figure)
            commit(figures + [figure])
        }
    }

    // MARK: History

    private func record(_ before: [Figure]) {
        document.undoStack.append(before)
        if document.undoStack.count > Self.undoLimit { document.undoStack.removeFirst() }
        document.redoStack = []
    }

    private func commit(_ next: [Figure]) {
        record(figures)
        replaceFigures(next)
    }

    public func undo() { travel(from: \.undoStack, to: \.redoStack) }
    public func redo() { travel(from: \.redoStack, to: \.undoStack) }

    private func travel(from: WritableKeyPath<DrawingDocument, [[Figure]]>, to: WritableKeyPath<DrawingDocument, [[Figure]]>) {
        cancelInteraction()
        guard textDraft == nil, let next = document[keyPath: from].popLast() else { return }
        deselect()
        document[keyPath: to].append(figures)
        replaceFigures(next)
    }

    private func replaceFigures(_ next: [Figure]) {
        let old = figures
        document.figures = next
        onFiguresChanged(Self.difference(old, next))
    }

    /// The area covered by figures that are not the same in both lists.
    private static func difference(_ a: [Figure], _ b: [Figure]) -> CGRect {
        var start = 0
        while start < a.count, start < b.count, a[start] == b[start] { start += 1 }
        var endA = a.count, endB = b.count
        while endA > start, endB > start, a[endA - 1] == b[endB - 1] { endA -= 1; endB -= 1 }
        return (a[start..<endA] + b[start..<endB]).reduce(CGRect.null) { $0.union($1.paintedBounds) }
    }
}

extension TimedStroke {
    mutating func append(_ p: CGPoint, _ time: TimeInterval) {
        points.append(p)
        times.append(time)
    }

    /// Drops points older than `limit`. Returns true when something changed.
    mutating func prune(before limit: TimeInterval, keepLast: Bool) -> Bool {
        var count = times.firstIndex { $0 > limit } ?? times.count
        if keepLast { count = min(count, max(0, times.count - 1)) }
        guard count > 0 else { return false }
        points.removeFirst(count)
        times.removeFirst(count)
        return true
    }

    public var bounds: CGRect {
        let m = WidthSpec.at(widthIndex).laser.outer + 16
        return Geometry.boundingBox(points).insetBy(dx: -m, dy: -m)
    }
}
