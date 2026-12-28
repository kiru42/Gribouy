import AppKit
import Carbon.HIToolbox
import GribouyCore

/// Turns key events into the characters printed on the user's keyboard, whatever the layout.
enum Keyboard {
    private static var table: [UInt16: String] = [:]

    static let topRowDigits: [UInt16: String] = [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0"]
    private static let special: [UInt16: String] = [
        123: Key.left, 124: Key.right, 125: Key.down, 126: Key.up, 116: Key.pageUp, 121: Key.pageDown, 51: Key.delete, 117: Key.delete,
        36: Key.enter, 76: Key.enter, 53: Key.escape, 49: Key.space, 33: "[", 30: "]",
    ]

    static func key(for event: NSEvent) -> String { key(code: event.keyCode) }

    static func key(code: UInt16) -> String {
        // Digits need ⇧ on AZERTY, so the top row is read by position.
        if let known = special[code] ?? topRowDigits[code] { return known }
        if let cached = table[code] { return cached }
        let value = translate(code)
        table[code] = value
        return value
    }

    static func code(for key: String) -> UInt16? { (0..<127).first { self.key(code: $0) == key } }

    static func layoutChanged() { table = [:] }

    static func modifiers(_ flags: NSEvent.ModifierFlags) -> Modifiers {
        var m: Modifiers = []
        if flags.contains(.command) { m.insert(.command) }
        if flags.contains(.shift) { m.insert(.shift) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.control) { m.insert(.control) }
        return m
    }

    private static func translate(_ code: UInt16) -> String {
        // The ASCII capable layout gives Latin letters even when typing in Tamil or Russian.
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "" }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return "" }
            var dead: UInt32 = 0, length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &characters)
            guard status == noErr, length > 0 else { return "" }
            let text = String(utf16CodeUnits: characters, count: length).uppercased()
            return text.unicodeScalars.allSatisfy { $0.value > 32 && $0.value != 127 } ? text : ""
        }
    }
}

/// The actions that have a shortcut in every app.
enum GlobalAction: UInt32, CaseIterable {
    case toggle = 1, screenshot, zoom, spotlight

    var shortcut: WritableKeyPath<Preferences, Shortcut?> {
        switch self {
        case .toggle: \.toggleShortcut
        case .screenshot: \.screenshotShortcut
        case .zoom: \.zoomShortcut
        case .spotlight: \.spotlightShortcut
        }
    }
}

/// System-wide shortcuts. Needs no Accessibility permission.
final class HotKeys {
    static let signature: OSType = 0x4452_5750
    private var references: [GlobalAction: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private let action: (GlobalAction) -> Void

    init(action: @escaping (GlobalAction) -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            guard let context, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == HotKeys.signature, let pressed = GlobalAction(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue().action(pressed) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Returns false when the shortcut cannot be used. macOS says nothing about the shortcuts of other apps.
    func register(_ shortcut: Shortcut?, for action: GlobalAction) -> Bool {
        if let old = references.removeValue(forKey: action) { UnregisterEventHotKey(old) }
        guard let shortcut else { return true }
        guard let code = Keyboard.code(for: shortcut.key) else { return false }
        let flags = Self.flags(shortcut.modifiers)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(code), UInt32(flags), EventHotKeyID(signature: Self.signature, id: action.rawValue), GetApplicationEventTarget(), 0, &reference)
        references[action] = reference
        return status == noErr && !Self.isUsedBySystem(code: Int(code), flags: flags)
    }

    /// This object must outlive its handler.
    func uninstall() { if let handler { RemoveEventHandler(handler) }; handler = nil }

    private static func flags(_ modifiers: Modifiers) -> Int {
        var flags = 0
        if modifiers.contains(.command) { flags |= cmdKey }
        if modifiers.contains(.shift) { flags |= shiftKey }
        if modifiers.contains(.option) { flags |= optionKey }
        if modifiers.contains(.control) { flags |= controlKey }
        return flags
    }

    /// Spotlight, screenshots, Mission Control… as set in System Settings.
    private static func isUsedBySystem(code: Int, flags: Int) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains {
            $0[kHISymbolicHotKeyEnabled] as? Bool == true && $0[kHISymbolicHotKeyCode] as? Int == code && $0[kHISymbolicHotKeyModifiers] as? Int == flags
        }
    }
}
