import AppKit
import GribouyCore

/// Lets the user drag over a part of one screen. The app in use stays in front.
final class AreaPicker {
    private let panel = OverlayPanel()
    private let view = AreaView(frame: .zero)
    private var finish: ((CGRect?) -> Void)?
    private var observer: (any NSObjectProtocol)?

    var isPicking: Bool { finish != nil }
    var window: NSWindow { panel }

    init() {
        panel.contentView = view
        panel.takesKeyboard = true
        view.onEnd = { [weak self] in self?.end($0) }
        // Another window took over: a menu command, the settings, another app.
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancel() }
        }
    }

    /// The area in points from the top left of the screen: all of it after a simple click, nil when cancelled.
    func pick(on screen: NSScreen) async -> CGRect? {
        cancel()
        panel.setFrame(screen.frame, display: false)
        view.reset()
        return await withCheckedContinuation { continuation in
            finish = { continuation.resume(returning: $0) }
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(view)
            NSCursor.crosshair.set()
        }
    }

    func cancel() { end(nil) }

    private func end(_ area: CGRect?) {
        guard let finish else { return }
        self.finish = nil
        panel.orderOut(nil)
        finish(area)
    }
}

/// Dims everything but the area. Made of layers, so that a drag redraws nothing on a large screen.
private final class AreaView: NSView {
    var onEnd: (CGRect?) -> Void = { _ in }
    private let dim = CAShapeLayer(), outline = CAShapeLayer()
    private let label = NSTextField(labelWithString: "")
    private var start: CGPoint?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        dim.fillRule = .evenOdd
        dim.fillColor = CGColor(gray: 0, alpha: 0.3)
        outline.fillColor = nil
        outline.strokeColor = .white
        outline.lineWidth = 1.5
        layer?.addSublayer(dim)
        layer?.addSublayer(outline)
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        label.textColor = .white
        label.drawsBackground = true
        label.backgroundColor = NSColor(white: 0, alpha: 0.7)
        addSubview(label)
        setAccessibilityLabel(tr("Area to capture", "Zone à capturer", "Zona que se captura"))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func reset() {
        start = nil
        show(nil)
    }

    private func show(_ area: CGRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = CGMutablePath()
        path.addRect(bounds)
        if let area { path.addRect(area) }
        dim.path = path
        outline.path = area.map { CGPath(rect: $0.insetBy(dx: -0.75, dy: -0.75), transform: nil) }
        label.isHidden = area == nil
        if let area {
            label.stringValue = " \(Int(area.width)) × \(Int(area.height)) "
            label.sizeToFit()
            let below = area.maxY + 6
            label.setFrameOrigin(CGPoint(x: area.minX.clamped(0, max(0, bounds.width - label.frame.width)),
                                         y: below + label.frame.height > bounds.height ? max(0, area.maxY - label.frame.height - 6) : below))
        }
        CATransaction.commit()
    }

    private func area(to event: NSEvent) -> CGRect? { start.flatMap { CaptureArea.between($0, convert(event.locationInWindow, from: nil), in: bounds) } }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        reset()
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func mouseDown(with event: NSEvent) { start = convert(event.locationInWindow, from: nil) }
    override func mouseDragged(with event: NSEvent) { show(area(to: event)) }
    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        onEnd(area(to: event) ?? bounds)
    }
    override func rightMouseDown(with event: NSEvent) { onEnd(nil) }
    override func keyDown(with event: NSEvent) {
        switch Keyboard.key(for: event) {
        case Key.escape: onEnd(nil)
        case Key.enter: onEnd(bounds)
        default: break
        }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { true }
}
