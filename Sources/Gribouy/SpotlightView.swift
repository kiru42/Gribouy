import AppKit
import GribouyCore

/// Darkens the screen except for a circle around the pointer.
/// Five layers that only move: following the pointer redraws nothing, whatever the size of the screen.
final class SpotlightView: NSView {
    private static let dim = CGColor(gray: 0, alpha: 0.6)
    private let hole = CALayer()
    private let sides = (0..<4).map { _ in CALayer() }
    private(set) var center = CGPoint.zero
    private(set) var radius: CGFloat = 0

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = true
        hole.contents = Self.picture
        hole.contentsGravity = .resize
        for side in sides { side.backgroundColor = Self.dim }
        for sublayer in sides + [hole] { layer?.addSublayer(sublayer) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(at p: CGPoint, radius r: CGFloat) {
        (center, radius) = (p, r)
        let layout = SpotlightLayout(center: p, radius: r, screen: bounds)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hole.frame = layout.hole
        for (side, frame) in zip(sides, layout.sides) { side.frame = frame }
        CATransaction.commit()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        show(at: center, radius: radius)
    }

    /// A dark square with a round hole whose edge is slightly soft.
    private static let picture: CGImage? = {
        let side = 1024
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let edge = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [CGColor(gray: 0, alpha: 0), dim] as CFArray, locations: nil) else { return nil }
        let c = CGPoint(x: side / 2, y: side / 2), r = CGFloat(side) / 2
        ctx.drawRadialGradient(edge, startCenter: c, startRadius: r * 0.96, endCenter: c, endRadius: r * 0.995, options: .drawsAfterEndLocation)
        return ctx.makeImage()
    }()
}
