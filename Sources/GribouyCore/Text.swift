import CoreGraphics
import CoreText
import Foundation

public enum TextFont {
    public static let name = "Excalifont-Regular"

    /// Registers the bundled handwriting font. Falls back to the system font if it is missing.
    public static func register(_ url: URL) { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }

    public static func font(size: CGFloat) -> CTFont { CTFontCreateWithName(name as CFString, max(1, size), nil) }
}

/// Measures and wraps text. The width function can be replaced in tests.
public struct TextMeasurer: Sendable {
    private let lineWidth: @Sendable (String, CGFloat) -> CGFloat

    public init(lineWidth: @escaping @Sendable (String, CGFloat) -> CGFloat) { self.lineWidth = lineWidth }

    public static let coreText = TextMeasurer { text, size in
        guard !text.isEmpty else { return 0 }
        let attributes = [kCTFontAttributeName: TextFont.font(size: size)] as CFDictionary
        guard let string = CFAttributedStringCreate(nil, text as CFString, attributes) else { return 0 }
        return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(string), nil, nil, nil))
    }

    public func width(_ line: String, widthIndex: Int) -> CGFloat { lineWidth(line, WidthSpec.at(widthIndex).fontSize) }

    public func size(_ text: String, widthIndex: Int) -> CGSize {
        let lines = Self.split(text)
        let width = lines.map { self.width($0, widthIndex: widthIndex) }.max() ?? 0
        return CGSize(width: width.rounded(.up), height: CGFloat(lines.count) * WidthSpec.at(widthIndex).fontSize * Constants.lineHeight)
    }

    public func height(_ text: String, widthIndex: Int, wrappedTo width: CGFloat) -> CGFloat {
        CGFloat(lines(text, widthIndex: widthIndex, wrappedTo: width).count) * WidthSpec.at(widthIndex).fontSize * Constants.lineHeight
    }

    public static func split(_ text: String) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }

    public func lines(_ text: String, widthIndex: Int, wrappedTo maxWidth: CGFloat) -> [String] {
        var result: [String] = []
        func fits(_ s: String) -> Bool { width(s, widthIndex: widthIndex) <= maxWidth + 0.5 }

        for paragraph in Self.split(text) {
            if fits(paragraph) { result.append(paragraph); continue }
            var line = "", spaces = ""
            for token in Self.tokens(paragraph) {
                if token.first?.isWhitespace == true { spaces += token; continue }
                if fits(line + spaces + token) {
                    line += spaces + token
                    spaces = ""
                    continue
                }
                if !line.isEmpty { result.append(line) }
                spaces = ""
                line = ""
                for character in token {
                    if !line.isEmpty, !fits(line + String(character)) {
                        result.append(line)
                        line = ""
                    }
                    line.append(character)
                }
            }
            result.append(line)
        }
        return result
    }

    private static func tokens(_ text: String) -> [String] {
        var result: [String] = []
        for c in text {
            if let last = result.last?.last, last.isWhitespace == c.isWhitespace {
                result[result.count - 1].append(c)
            } else {
                result.append(String(c))
            }
        }
        return result
    }
}
