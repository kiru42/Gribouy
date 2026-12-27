import AppKit
import Carbon.HIToolbox
import GribouyCore

/// Turns key events into the characters printed on the user's keyboard, whatever the layout.
enum Keyboard {
    private static var table: [UInt16: String] = [:]

    static let topRowDigits: [UInt16: String] = [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0"]
    private static let special: [UInt16: String] = [
        123: Key.left, 124: Key.right, 125: Key.down, 126: Key.up, 51: Key.delete, 117: Key.delete,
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

/// One system-wide shortcut. Needs no Accessibility permission.
final class HotKey {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            MainActor.assumeIsolated { Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue().action() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Returns false when the shortcut cannot be used.
    func register(_ shortcut: Shortcut?) -> Bool {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        guard let shortcut else { return true }
        guard let code = Keyboard.code(for: shortcut.key) else { return false }
        var flags = 0
        if shortcut.modifiers.contains(.command) { flags |= cmdKey }
        if shortcut.modifiers.contains(.shift) { flags |= shiftKey }
        if shortcut.modifiers.contains(.option) { flags |= optionKey }
        if shortcut.modifiers.contains(.control) { flags |= controlKey }
        let id = EventHotKeyID(signature: 0x4452_5750, id: 1)
        return RegisterEventHotKey(UInt32(code), UInt32(flags), id, GetApplicationEventTarget(), 0, &reference) == noErr
    }
}
