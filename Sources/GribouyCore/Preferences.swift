import CoreGraphics
import Foundation

public enum CursorStyle: String, Codable, CaseIterable, Sendable { case permanent, fade, dot, hidden }
/// What happens to a capture.
public enum CaptureOutput: String, Codable, CaseIterable, Sendable { case both, copy, save }
public enum ToolbarOrientation: String, Codable, CaseIterable, Sendable { case horizontal, vertical }
public enum BoardTheme: String, Codable, CaseIterable, Sendable {
    case white, cream, blue, slate, black

    public var background: RGB {
        switch self {
        case .white: RGB(0.961, 0.980, 1)
        case .cream: RGB(1, 0.973, 0.906)
        case .blue: RGB(0.918, 0.953, 1)
        case .slate: RGB(0.118, 0.161, 0.231)
        case .black: RGB(0.157, 0.157, 0.157)
        }
    }
    public var pattern: RGB {
        switch self {
        case .white, .black: RGB(0.616, 0.616, 0.616)
        case .cream: RGB(0.749, 0.643, 0.478)
        case .blue: RGB(0.494, 0.682, 0.937)
        case .slate: RGB(0.580, 0.639, 0.722)
        }
    }
}
public enum BoardPattern: String, Codable, CaseIterable, Sendable { case plain, dots, lines, grid, polka }

/// Every saved setting. Decoding never fails: a missing or damaged value falls back to its default.
public struct Preferences: Codable, Equatable, Sendable {
    public var tool: Tool = .brush
    public var colorIndex = 1
    public var widthIndex = 2
    public var lastBrush: Tool = .brush
    public var lastShape: Tool = .arrow
    public var stampMark: StampMark = .cross
    /// The next stamps are numbered 1, 2, 3… instead of showing `stampMark`.
    public var numbersStamps = false
    public var palette = Palette.defaults
    public var swapColors = [1, 2]
    public var visibleTools = Tool.allCases
    public var showsClearButton = true

    public var showsToolbar = true
    public var toolbarOrientation: ToolbarOrientation = .horizontal
    public var toolbarX: Double = 20
    public var toolbarY: Double = 20
    public var toolbarReversed = false
    public var toolbarCollapsed = false
    public var hidesPointerButton = false

    public var showsBoard = false
    public var boardTheme: BoardTheme = .white
    public var boardPattern: BoardPattern = .dots
    public var boardOpacity: Double = 1
    public var boardSpacing: Double = 40
    /// Fractions of the screen.
    public var boardX = 0.1, boardY = 0.1, boardWidth = 0.8, boardHeight = 0.8

    public var alwaysOn = false
    public var showsBorder = true
    public var cursor: CursorStyle = .permanent
    public var smoothing = true
    public var clearsOnHide = false
    public var laserDuration: Double = 2
    public var fadeDelay: Double = 1.5
    public var fadeDuration: Double = 1

    public var startsHidden = false
    /// Off unless the user wants it: Gribouy promises to send nothing on its own.
    public var checksForUpdates = false
    /// Seconds since 1970.
    public var lastUpdateCheck: Double = 0
    /// UUID of the display to draw on, or empty to follow the pointer.
    public var lockedDisplay = ""
    public var lockedDisplayName = ""
    /// Empty means ~/Pictures/Gribouy.
    public var screenshotFolder = ""
    public var captureOutput: CaptureOutput = .both
    public var spotlightRadius: Double = 160

    public var toggleShortcut: Shortcut? = .defaultToggle
    public var toolbarShortcut: Shortcut? = .defaultToolbar
    public var boardShortcut: Shortcut? = .defaultBoard
    public var clearShortcut: Shortcut? = .defaultClear
    public var screenshotShortcut: Shortcut? = .defaultScreenshot
    public var zoomShortcut: Shortcut? = .defaultZoom
    public var spotlightShortcut: Shortcut? = .defaultSpotlight

    /// The shortcuts of every action except this one.
    public func otherShortcuts(than action: KeyPath<Preferences, Shortcut?>) -> [Shortcut?] {
        let all: [KeyPath<Preferences, Shortcut?>] = [\.toggleShortcut, \.toolbarShortcut, \.boardShortcut, \.clearShortcut, \.screenshotShortcut, \.zoomShortcut, \.spotlightShortcut]
        return all.filter { $0 != action }.map { self[keyPath: $0] }
    }

    public static let laserRange = 0.3...5.0
    public static let fadeDelayRange = 0.3...15.0
    public static let fadeDurationRange = 0.3...5.0
    public static let minimumToolGroups = 3

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case tool, colorIndex, widthIndex, lastBrush, lastShape, stampMark, numbersStamps, palette,
            swapColors, visibleTools, showsClearButton, showsToolbar, toolbarOrientation, toolbarX,
            toolbarY, toolbarReversed, toolbarCollapsed, hidesPointerButton, showsBoard, boardTheme,
            boardPattern, boardOpacity, boardSpacing, boardX, boardY, boardWidth,
            boardHeight, alwaysOn, showsBorder, cursor, smoothing, clearsOnHide,
            laserDuration, fadeDelay, fadeDuration, startsHidden, lockedDisplay, lockedDisplayName,
            screenshotFolder, captureOutput, spotlightRadius, checksForUpdates, lastUpdateCheck, toggleShortcut, toolbarShortcut, boardShortcut, clearShortcut, screenshotShortcut, zoomShortcut, spotlightShortcut
    }

    public init() {}

    public init(from decoder: any Decoder) throws {
        self.init()
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) {
            if let v = try? c.decodeIfPresent(T.self, forKey: key) { value = v }
        }
        func readShortcut(_ key: CodingKeys, _ value: inout Shortcut?) {
            guard c.contains(key) else { return }
            if (try? c.decodeNil(forKey: key)) == true { value = nil } else { read(key, &value) }
        }
        read(.tool, &tool); read(.colorIndex, &colorIndex); read(.widthIndex, &widthIndex)
        read(.lastBrush, &lastBrush); read(.lastShape, &lastShape); read(.palette, &palette)
        read(.stampMark, &stampMark); read(.numbersStamps, &numbersStamps)
        read(.swapColors, &swapColors); read(.visibleTools, &visibleTools); read(.showsClearButton, &showsClearButton)
        read(.showsToolbar, &showsToolbar); read(.toolbarOrientation, &toolbarOrientation)
        read(.toolbarX, &toolbarX); read(.toolbarY, &toolbarY); read(.toolbarReversed, &toolbarReversed)
        read(.toolbarCollapsed, &toolbarCollapsed); read(.hidesPointerButton, &hidesPointerButton)
        read(.showsBoard, &showsBoard); read(.boardTheme, &boardTheme); read(.boardPattern, &boardPattern)
        read(.boardOpacity, &boardOpacity); read(.boardSpacing, &boardSpacing)
        read(.boardX, &boardX); read(.boardY, &boardY); read(.boardWidth, &boardWidth); read(.boardHeight, &boardHeight)
        read(.alwaysOn, &alwaysOn); read(.showsBorder, &showsBorder); read(.cursor, &cursor); read(.smoothing, &smoothing)
        read(.clearsOnHide, &clearsOnHide); read(.laserDuration, &laserDuration); read(.fadeDelay, &fadeDelay)
        read(.fadeDuration, &fadeDuration); read(.startsHidden, &startsHidden)
        read(.lockedDisplay, &lockedDisplay); read(.lockedDisplayName, &lockedDisplayName); read(.screenshotFolder, &screenshotFolder)
        read(.captureOutput, &captureOutput); read(.spotlightRadius, &spotlightRadius)
        read(.checksForUpdates, &checksForUpdates); read(.lastUpdateCheck, &lastUpdateCheck)
        readShortcut(.toggleShortcut, &toggleShortcut); readShortcut(.toolbarShortcut, &toolbarShortcut)
        readShortcut(.boardShortcut, &boardShortcut); readShortcut(.clearShortcut, &clearShortcut)
        readShortcut(.screenshotShortcut, &screenshotShortcut); readShortcut(.zoomShortcut, &zoomShortcut)
        readShortcut(.spotlightShortcut, &spotlightShortcut)
        // Settings saved before these existed can already use their keys for something else.
        if !c.contains(.screenshotShortcut), otherShortcuts(than: \.screenshotShortcut).contains(screenshotShortcut) { screenshotShortcut = nil }
        if !c.contains(.zoomShortcut), otherShortcuts(than: \.zoomShortcut).contains(zoomShortcut) { zoomShortcut = nil }
        if !c.contains(.spotlightShortcut), otherShortcuts(than: \.spotlightShortcut).contains(spotlightShortcut) { spotlightShortcut = nil }
        sanitize()
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tool, forKey: .tool); try c.encode(colorIndex, forKey: .colorIndex); try c.encode(widthIndex, forKey: .widthIndex)
        try c.encode(lastBrush, forKey: .lastBrush); try c.encode(lastShape, forKey: .lastShape); try c.encode(palette, forKey: .palette)
        try c.encode(stampMark, forKey: .stampMark); try c.encode(numbersStamps, forKey: .numbersStamps)
        try c.encode(swapColors, forKey: .swapColors); try c.encode(visibleTools, forKey: .visibleTools)
        try c.encode(showsClearButton, forKey: .showsClearButton); try c.encode(showsToolbar, forKey: .showsToolbar)
        try c.encode(toolbarOrientation, forKey: .toolbarOrientation); try c.encode(toolbarX, forKey: .toolbarX)
        try c.encode(toolbarY, forKey: .toolbarY); try c.encode(toolbarReversed, forKey: .toolbarReversed)
        try c.encode(toolbarCollapsed, forKey: .toolbarCollapsed); try c.encode(hidesPointerButton, forKey: .hidesPointerButton)
        try c.encode(showsBoard, forKey: .showsBoard); try c.encode(boardTheme, forKey: .boardTheme)
        try c.encode(boardPattern, forKey: .boardPattern); try c.encode(boardOpacity, forKey: .boardOpacity)
        try c.encode(boardSpacing, forKey: .boardSpacing); try c.encode(boardX, forKey: .boardX); try c.encode(boardY, forKey: .boardY)
        try c.encode(boardWidth, forKey: .boardWidth); try c.encode(boardHeight, forKey: .boardHeight)
        try c.encode(alwaysOn, forKey: .alwaysOn); try c.encode(showsBorder, forKey: .showsBorder); try c.encode(cursor, forKey: .cursor)
        try c.encode(smoothing, forKey: .smoothing); try c.encode(clearsOnHide, forKey: .clearsOnHide)
        try c.encode(laserDuration, forKey: .laserDuration); try c.encode(fadeDelay, forKey: .fadeDelay)
        try c.encode(fadeDuration, forKey: .fadeDuration); try c.encode(startsHidden, forKey: .startsHidden)
        try c.encode(lockedDisplay, forKey: .lockedDisplay); try c.encode(lockedDisplayName, forKey: .lockedDisplayName)
        try c.encode(screenshotFolder, forKey: .screenshotFolder); try c.encode(captureOutput, forKey: .captureOutput)
        try c.encode(spotlightRadius, forKey: .spotlightRadius)
        try c.encode(checksForUpdates, forKey: .checksForUpdates); try c.encode(lastUpdateCheck, forKey: .lastUpdateCheck)
        // Written even when nil: a removed shortcut must not come back as its default.
        try c.encode(toggleShortcut, forKey: .toggleShortcut); try c.encode(toolbarShortcut, forKey: .toolbarShortcut)
        try c.encode(boardShortcut, forKey: .boardShortcut); try c.encode(clearShortcut, forKey: .clearShortcut)
        try c.encode(screenshotShortcut, forKey: .screenshotShortcut); try c.encode(zoomShortcut, forKey: .zoomShortcut)
        try c.encode(spotlightShortcut, forKey: .spotlightShortcut)
    }

    /// Brings out-of-range values back to something usable.
    public mutating func sanitize() {
        let d = Preferences.defaults
        func number(_ v: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            v.isFinite ? v.clamped(range.lowerBound, range.upperBound) : fallback
        }
        colorIndex = colorIndex.clamped(0, Palette.count - 1)
        widthIndex = widthIndex.clamped(0, WidthSpec.all.count - 1)
        palette = Palette(hexColors: palette).colors.map(\.hex)
        if swapColors.count != 2 || !swapColors.allSatisfy((0..<Palette.count).contains) { swapColors = d.swapColors }
        if !lastBrush.isBrush { lastBrush = d.lastBrush }
        if !Tool.allCases.contains(tool) { tool = d.tool }
        if stampMark == .number { stampMark = d.stampMark }
        if !lastShape.isShape { lastShape = d.lastShape }
        visibleTools = Tool.allCases.filter(visibleTools.contains)
        if visibleTools.isEmpty { visibleTools = d.visibleTools }
        toolbarX = number(toolbarX, 0...20_000, d.toolbarX)
        toolbarY = number(toolbarY, 0...20_000, d.toolbarY)
        boardOpacity = number(boardOpacity, 0...1, d.boardOpacity)
        boardSpacing = number(boardSpacing, 20...120, d.boardSpacing)
        boardWidth = number(boardWidth, 0.1...1, d.boardWidth)
        boardHeight = number(boardHeight, 0.1...1, d.boardHeight)
        boardX = number(boardX, 0...(1 - boardWidth), 0)
        boardY = number(boardY, 0...(1 - boardHeight), 0)
        lastUpdateCheck = number(lastUpdateCheck, 0...1e11, 0)
        spotlightRadius = number(spotlightRadius, SpotlightLayout.radii.lowerBound...SpotlightLayout.radii.upperBound, d.spotlightRadius)
        laserDuration = number(laserDuration, Self.laserRange, d.laserDuration)
        fadeDelay = number(fadeDelay, Self.fadeDelayRange, d.fadeDelay)
        fadeDuration = number(fadeDuration, Self.fadeDurationRange, d.fadeDuration)
    }

    private static let defaults = Preferences()

    // MARK: Toolbar content

    public enum ToolbarItem: Equatable, Hashable, Sendable { case brushes, shapes, tool(Tool), color, width }

    public var visibleBrushes: [Tool] { Tool.brushes.filter(visibleTools.contains) }
    public var visibleShapes: [Tool] { Tool.shapes.filter(visibleTools.contains) }
    public var shownBrush: Tool? { visibleBrushes.contains(lastBrush) ? lastBrush : visibleBrushes.first }
    public var shownShape: Tool? { visibleShapes.contains(lastShape) ? lastShape : visibleShapes.first }

    /// In display order. The position of an item is also its number key.
    public var toolbarItems: [ToolbarItem] {
        var items: [ToolbarItem] = []
        if !visibleBrushes.isEmpty { items.append(.brushes) }
        if !visibleShapes.isEmpty { items.append(.shapes) }
        for tool in [Tool.text, .highlighter, .laser, .eraser] where visibleTools.contains(tool) { items.append(.tool(tool)) }
        return items + [.color, .width]
    }

    /// Shows or hides tools. Refuses to leave fewer than three groups on the toolbar.
    public mutating func setVisible(_ visible: Bool, tools: [Tool]) -> Bool {
        var next = self
        next.visibleTools = Tool.allCases.filter { tools.contains($0) ? visible : visibleTools.contains($0) }
        let before = toolbarItems.count - 2, after = next.toolbarItems.count - 2
        if after < Self.minimumToolGroups, after < before { return false }
        self = next
        return true
    }
}
