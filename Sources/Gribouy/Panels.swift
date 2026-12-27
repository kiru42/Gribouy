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

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func rightMouseDown(with event: NSEvent) {}
}

/// A grip that reports the pointer in screen coordinates.
struct DragGrip: NSViewRepresentable {
    var isVertical = false
    var began: (CGPoint) -> Void
    var moved: (CGPoint) -> Void
    var ended: () -> Void

    final class Grip: NSView {
        var began: (CGPoint) -> Void = { _ in }, moved: (CGPoint) -> Void = { _ in }, ended: () -> Void = {}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) { began(NSEvent.mouseLocation) }
        override func mouseDragged(with event: NSEvent) { moved(NSEvent.mouseLocation) }
        override func mouseUp(with event: NSEvent) { ended() }
        override func draw(_ dirtyRect: NSRect) {
            NSColor.secondaryLabelColor.setFill()
            for x in 0..<2 { for y in 0..<3 {
                NSBezierPath(ovalIn: CGRect(x: bounds.midX - 4 + CGFloat(x) * 5, y: bounds.midY - 6.5 + CGFloat(y) * 5, width: 3, height: 3)).fill()
            } }
        }
    }

    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) { (view.began, view.moved, view.ended) = (began, moved, ended) }
}

/// The small "draw again" button left on screen in always-on mode.
final class PointerPanel {
    private let panel = OverlayPanel()

    init(app: AppController) {
        panel.contentView = ControlHost(ToolbarHead(app: app, isPointerMode: true).frame(width: ToolbarLayout.head.width, height: ToolbarLayout.head.height))
    }

    func show(at frame: CGRect) {
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }
    func hide() { panel.orderOut(nil) }
}

/// Short messages at the bottom of the screen.
final class ToastPanel {
    private let panel = OverlayPanel()
    private var timer: Timer?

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
