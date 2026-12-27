import AppKit
import CoreText
import GribouyCore

/// The field shown while a text figure is typed. It lines up exactly with the drawn text.
final class TextEditor: NSTextView {
    private let figure: Figure
    private let wrapWidth: CGFloat?
    private var glyphSize: CGFloat { figure.width.fontSize * figure.scale }
    private let undo = UndoManager()

    init(figure: Figure, color: NSColor) {
        self.figure = figure
        wrapWidth = figure.autoResize ? nil : figure.textSize.width * figure.scale
        let storage = NSTextStorage(), manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: wrapWidth ?? 100_000, height: 1_000_000))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        super.init(frame: CGRect(origin: figure.origin, size: .zero), textContainer: container)

        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = glyphSize * Constants.lineHeight
        style.maximumLineHeight = glyphSize * Constants.lineHeight
        style.lineBreakMode = .byWordWrapping
        let font = TextFont.font(size: glyphSize) as NSFont
        typingAttributes = [.font: font, .foregroundColor: color, .paragraphStyle: style]
        defaultParagraphStyle = style
        self.font = font
        textColor = color
        insertionPointColor = color
        textContainerInset = .zero
        drawsBackground = false
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        textStorage?.setAttributedString(NSAttributedString(string: figure.text, attributes: typingAttributes))
        setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        fit()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var undoManager: UndoManager? { undo }

    override func didChangeText() {
        super.didChangeText()
        fit()
    }

    private func fit() {
        guard let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        let line = glyphSize * Constants.lineHeight
        let height = max(used.maxY, layoutManager.extraLineFragmentRect.maxY, line)
        // Room for the insertion point at the end of the line.
        setFrameSize(CGSize(width: (wrapWidth ?? used.maxX) + glyphSize, height: height + glyphSize * 0.2))
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.gray.withAlphaComponent(0.6).setStroke()
        let path = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
        path.setLineDash([4, 4], count: 2, phase: 0)
        path.stroke()
    }
}
