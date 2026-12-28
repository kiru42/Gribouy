import Foundation

public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let command = Modifiers(rawValue: 1)
    public static let shift = Modifiers(rawValue: 2)
    public static let option = Modifiers(rawValue: 4)
    public static let control = Modifiers(rawValue: 8)
}

/// A key as printed on the user's keyboard plus modifiers, for example ⇧⌘A.
/// Storing the character rather than a key code keeps shortcuts right on AZERTY.
public struct Shortcut: Codable, Hashable, Sendable {
    public var key: String
    public var modifiers: Modifiers

    public init(_ key: String, _ modifiers: Modifiers) { (self.key, self.modifiers) = (key.uppercased(), modifiers) }

    public static let defaultToggle = Shortcut("A", [.command, .shift])
    public static let defaultToolbar = Shortcut("T", .command)
    public static let defaultBoard = Shortcut("E", .command)
    public static let defaultClear = Shortcut("K", .command)
    public static let settings = Shortcut(",", .command)
    // These three work in every app: ⇧⌘P and ⇧⌘M would take shortcuts away from code editors and browsers.
    public static let defaultScreenshot = Shortcut("P", [.control, .option])
    public static let defaultZoom = Shortcut("M", [.control, .option])

    public static let defaultSpotlight = Shortcut("L", [.control, .option])

    static let reserved: Set<Shortcut> = [
        settings,
        Shortcut("A", .command), Shortcut("C", .command), Shortcut("V", .command), Shortcut("X", .command), Shortcut("D", .command),
        Shortcut("Z", .command), Shortcut("Z", [.command, .shift]), Shortcut("Q", .command), Shortcut("W", .command),
    ]

    public var label: String {
        (modifiers.contains(.control) ? "⌃" : "") + (modifiers.contains(.option) ? "⌥" : "")
            + (modifiers.contains(.shift) ? "⇧" : "") + (modifiers.contains(.command) ? "⌘" : "") + key
    }

    public enum Problem: Equatable, Sendable { case needsModifier, reserved, alreadyUsed }

    /// Checks a shortcut the user just typed. `others` are the ones assigned to other actions.
    public func problem(others: [Shortcut?]) -> Problem? {
        if key.isEmpty || modifiers.isDisjoint(with: [.command, .control, .option]) { return .needsModifier }
        if Self.reserved.contains(self) { return .reserved }
        if others.contains(self) { return .alreadyUsed }
        return nil
    }
}

/// What a key press does while drawing.
public enum KeyCommand: Equatable, Sendable {
    case select(Tool), selectStamp(numbered: Bool), cyclePen, cycleArrow, number(Int, backwards: Bool)
    case swapColor, thinner, thicker
    case undo, redo, copy, cut, paste, duplicate, delete, selectAll, editText, escape
    case nudge(dx: Int, dy: Int)
    case toggleToolbar, toggleBoard, clear, openSettings, screenshot, zoom, spotlight, previousPage, nextPage, quit, closeWindow

    public static func resolve(key: String, modifiers: Modifiers, preferences: Preferences) -> KeyCommand? {
        let pressed = Shortcut(key, modifiers)
        switch pressed {
        case preferences.toolbarShortcut: return .toggleToolbar
        case preferences.boardShortcut: return .toggleBoard
        case preferences.clearShortcut: return .clear
        case preferences.screenshotShortcut: return .screenshot
        case preferences.zoomShortcut: return .zoom
        case preferences.spotlightShortcut: return .spotlight
        case .settings: return .openSettings
        default: break
        }
        if modifiers.contains(.command) {
            switch (pressed.key, modifiers) {
            case ("Z", .command): return .undo
            case ("Z", [.command, .shift]): return .redo
            case ("A", .command): return .selectAll
            case ("C", .command): return .copy
            case ("X", .command): return .cut
            case ("V", .command): return .paste
            case ("D", .command): return .duplicate
            case ("Q", .command): return .quit
            case ("W", .command): return .closeWindow
            default: return nil
            }
        }
        guard modifiers.isDisjoint(with: [.control, .option]) else { return nil }
        let shift = modifiers.contains(.shift)
        if let digit = Int(pressed.key), (1...9).contains(digit) { return .number(digit, backwards: shift) }
        let step = shift ? 10 : 2
        switch pressed.key {
        case "B": return .select(.brush)
        case "P": return .cyclePen
        case "A": return .cycleArrow
        case "R": return .select(.rectangle)
        case "D": return .select(.diamond)
        case "O": return .select(.oval)
        case "S": return .selectStamp(numbered: false)
        case "N": return .selectStamp(numbered: true)
        case "T": return .select(.text)
        case "H": return .select(.highlighter)
        case "L": return .select(.laser)
        case "E": return .select(.eraser)
        case "X": return .swapColor
        case "[": return .thinner
        case "]": return .thicker
        case Key.left: return .nudge(dx: -step, dy: 0)
        case Key.right: return .nudge(dx: step, dy: 0)
        case Key.up: return .nudge(dx: 0, dy: -step)
        case Key.down: return .nudge(dx: 0, dy: step)
        case Key.pageUp: return .previousPage
        case Key.pageDown: return .nextPage
        case Key.delete: return .delete
        case Key.enter: return .editText
        case Key.escape: return .escape
        default: return nil
        }
    }
}

public enum Key {
    public static let left = "LEFT", right = "RIGHT", up = "UP", down = "DOWN"
    public static let pageUp = "PAGEUP", pageDown = "PAGEDOWN"
    public static let delete = "DELETE", enter = "ENTER", escape = "ESCAPE", space = "SPACE"
}

extension Array where Element: Equatable {
    /// The element after (or before) `current`, wrapping around.
    public func next(after current: Element, backwards: Bool = false) -> Element? {
        guard !isEmpty else { return nil }
        guard let i = firstIndex(of: current) else { return first }
        return self[(i + (backwards ? -1 : 1) + count) % count]
    }
}
