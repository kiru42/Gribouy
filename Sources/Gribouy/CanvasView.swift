import AppKit
import GribouyCore

/// A transparent layer that redraws only the areas that changed.
class PaintView: NSView {
    var paint: (CGContext, CGRect) -> Void = { _, _ in }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        clipsToBounds = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func invalidate(_ rect: CGRect) {
        if rect.isNull { return }
        if rect.isInfinite { needsDisplay = true } else { setNeedsDisplay(rect.insetBy(dx: -2, dy: -2).intersection(bounds)) }
    }

    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        paint(ctx, dirty.intersection(bounds))
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }
}

protocol CanvasDelegate: AnyObject {
    func canvasPointerDown(at p: CGPoint, pressure: CGFloat?, erases: Bool, flags: NSEvent.ModifierFlags, time: TimeInterval)
    func canvasPointerDragged(to p: CGPoint, pressure: CGFloat?, shift: Bool, time: TimeInterval)
    func canvasPointerUp(at p: CGPoint, time: TimeInterval)
    func canvasPointerMoved(to p: CGPoint)
    func canvasRightClick()
    func canvasDoubleClick(at p: CGPoint) -> Bool
    func canvasScroll(_ delta: CGFloat, time: TimeInterval)
    func canvasCursor() -> NSCursor
}

/// Receives the mouse, trackpad and tablet, and shows figures and everything that moves above them.
final class CanvasView: NSView {
    weak var delegate: (any CanvasDelegate)?
    let figures = PaintView()
    let overlay = PaintView()
    private var isPenEraser = false
    private var button: Int?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for view in [figures, overlay] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .cursorUpdate, .mouseEnteredAndExited], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Only the text editor sits inside the canvas and needs its own events.
        let hit = super.hitTest(point)
        return hit == nil || hit is NSTextView ? hit : self
    }

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
    private func pressure(_ event: NSEvent) -> CGFloat? { event.subtype == .tabletPoint ? CGFloat(event.pressure) : nil }

    override func tabletProximity(with event: NSEvent) { isPenEraser = event.isEnteringProximity && event.pointingDeviceType == .eraser }

    private func down(_ event: NSEvent, erases: Bool) {
        // A second button pressed during a gesture must not restart it.
        guard button == nil else { return }
        button = event.buttonNumber
        delegate?.canvasPointerDown(at: point(event), pressure: pressure(event), erases: erases, flags: event.modifierFlags, time: event.timestamp)
    }

    private func dragged(_ event: NSEvent) {
        guard button == event.buttonNumber else { return }
        delegate?.canvasPointerDragged(to: point(event), pressure: pressure(event), shift: event.modifierFlags.contains(.shift), time: event.timestamp)
    }

    private func up(_ event: NSEvent) {
        guard button == event.buttonNumber else { return }
        button = nil
        delegate?.canvasPointerUp(at: point(event), time: event.timestamp)
        delegate?.canvasPointerMoved(to: point(event))
    }

    /// Forgets a gesture whose end will never arrive, for example when the window is hidden.
    func resetPointer() { button = nil }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, delegate?.canvasDoubleClick(at: point(event)) == true { return }
        down(event, erases: isPenEraser)
    }
    override func mouseDragged(with event: NSEvent) { dragged(event) }
    override func mouseUp(with event: NSEvent) { up(event) }
    override func otherMouseDown(with event: NSEvent) { if event.buttonNumber == 2 { down(event, erases: true) } }
    override func otherMouseDragged(with event: NSEvent) { dragged(event) }
    override func otherMouseUp(with event: NSEvent) { up(event) }
    override func rightMouseDown(with event: NSEvent) { if button == nil { delegate?.canvasRightClick() } }
    override func scrollWheel(with event: NSEvent) { delegate?.canvasScroll(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10, time: event.timestamp) }
    override func mouseMoved(with event: NSEvent) { delegate?.canvasPointerMoved(to: point(event)) }
    override func mouseEntered(with event: NSEvent) { delegate?.canvasPointerMoved(to: point(event)) }
    override func cursorUpdate(with event: NSEvent) { delegate?.canvasCursor().set() }
    override func resetCursorRects() { if let delegate { addCursorRect(bounds, cursor: delegate.canvasCursor()) } }
}
