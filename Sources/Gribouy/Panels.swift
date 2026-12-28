import AppKit
import GribouyCore
import SwiftUI

/// A window without a frame that takes the keyboard without activating the app, so that the app
/// in use before gets the focus back by itself.
final class OverlayPanel: NSPanel {
    var takesKeyboard = false

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovable = false
    }

    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }
    // The panel must cover the whole screen, menu bar included.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// SwiftUI content that reacts to the first click and shows the normal pointer.
final class ControlHost: NSHostingView<AnyView> {
    convenience init(_ view: some View) {
        self.init(rootView: AnyView(view.focusEffectDisabled()))
        sizingOptions = [.intrinsicContentSize]
        safeAreaRegions = []
    }

    /// The parts that take clicks, in this view; nil for all of it.
    var solidAreas: [CGRect]?

    /// `point` is in the view that contains this one.
    func covers(_ point: CGPoint) -> Bool {
        guard let solidAreas else { return frame.contains(point) }
        let p = convert(point, from: superview)
        return solidAreas.contains { $0.contains(p) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { solidAreas == nil || covers(point) ? super.hitTest(point) : nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { for area in solidAreas ?? [bounds] { addCursorRect(area, cursor: .arrow) } }
    override func rightMouseDown(with event: NSEvent) {}
}

/// A grip that reports the pointer in screen coordinates.
struct DragGrip: NSViewRepresentable {
    var isVertical = false
    var began: (CGPoint) -> Void
    var moved: (CGPoint) -> Void
    var ended: () -> Void

    final class Grip: NSView {
        var isVertical = false { didSet { if isVertical != oldValue { needsDisplay = true } } }
        var began: (CGPoint) -> Void = { _ in }, moved: (CGPoint) -> Void = { _ in }, ended: () -> Void = {}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) { began(NSEvent.mouseLocation) }
        override func mouseDragged(with event: NSEvent) { moved(NSEvent.mouseLocation) }
        override func mouseUp(with event: NSEvent) { ended() }
        override func draw(_ dirtyRect: NSRect) {
            NSColor.tertiaryLabelColor.setFill()
            for a in 0..<2 { for b in 0..<3 {
                let across = CGFloat(a) * 5 - 4, along = CGFloat(b) * 5 - 6.5
                NSBezierPath(ovalIn: CGRect(x: bounds.midX + (isVertical ? along : across), y: bounds.midY + (isVertical ? across : along), width: 3, height: 3)).fill()
            } }
        }
    }

    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) { (view.isVertical, view.began, view.moved, view.ended) = (isVertical, began, moved, ended) }
}

/// The logo: a click draws again, a drag moves it.
final class LogoButton: NSView {
    private let app: AppController
    private let logo = NSImage(named: "Logo")
    private var press: CGPoint?
    private var isDragging = false
    private var isHovered = false { didSet { needsDisplay = true } }

    init(app: AppController) {
        self.app = app
        super.init(frame: CGRect(origin: .zero, size: PointerPanel.size))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { nil }

    /// The shortcut can change in the settings.
    func refresh() {
        let title = tr("Draw", "Dessiner", "Dibujar")
        setAccessibilityLabel(title)
        toolTip = hint(title, app.model.prefs.toggleShortcut?.label)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = CGSize(width: 0, height: -1)
        shadow.set()
        logo?.draw(in: bounds.insetBy(dx: isHovered ? 3 : 5, dy: isHovered ? 3 : 5))
        NSGraphicsContext.restoreGraphicsState()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func accessibilityPerformPress() -> Bool { app.setDrawing(true); return true }

    override func mouseDown(with event: NSEvent) {
        press = NSEvent.mouseLocation
        isDragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let press else { return }
        let mouse = NSEvent.mouseLocation
        if !isDragging {
            guard hypot(mouse.x - press.x, mouse.y - press.y) > 4 else { return }
            isDragging = true
            app.toolbarDragBegan(press)
        }
        app.toolbarDragMoved(mouse)
    }
    override func mouseUp(with event: NSEvent) {
        guard press != nil else { return }
        press = nil
        if isDragging { app.toolbarDragEnded() } else { app.setDrawing(true) }
    }
}

/// Keeps the logo on screen in always-on mode.
final class PointerPanel {
    static let size = CGSize(width: 48, height: 48)
    private let panel = OverlayPanel()
    private let button: LogoButton

    init(app: AppController) {
        button = LogoButton(app: app)
        panel.contentView = button
    }

    func show(at origin: CGPoint) {
        button.refresh()
        panel.setFrame(CGRect(origin: origin, size: Self.size), display: true)
        panel.orderFrontRegardless()
    }
    func hide() { panel.orderOut(nil) }
}

/// Short messages at the bottom of the screen.
final class ToastPanel {
    private let panel = OverlayPanel()
    private var timer: Timer?

    /// Above the area picker, which explains itself with a toast.
    init() { panel.level = NSWindow.Level(rawValue: panel.level.rawValue + 1) }

    func show(_ text: String, button: String? = nil, on screen: NSScreen, action: @escaping () -> Void = {}) {
        let host = ControlHost(
            HStack(spacing: 12) {
                Text(text).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420)
                if let button {
                    Button(button) { [weak self] in
                        self?.hide()
                        action()
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)))
            .fixedSize()
        )
        panel.contentView = host
        panel.ignoresMouseEvents = button == nil
        let size = host.fittingSize
        panel.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 60, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: button == nil ? 2.5 : 6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    func hide() {
        timer?.invalidate()
        panel.orderOut(nil)
        panel.contentView = nil
    }
}
