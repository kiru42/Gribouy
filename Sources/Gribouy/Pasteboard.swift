import AppKit
import GribouyCore
import UniformTypeIdentifiers

/// What another app copied.
enum Clipping {
    case image(FigureImage), text(String)

    static func read(_ board: NSPasteboard) -> Clipping? {
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]]) as? [URL]
        if let file = files?.first, let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 100_000_000,
           let data = try? Data(contentsOf: file), let image = FigureImage(data: data) { return .image(image) }
        let text = board.string(forType: .string).map(clean) ?? ""
        // Spreadsheets add a picture to the text they copy; browsers add an address to a picture.
        let isAddress = !text.contains(where: \.isWhitespace) && URL(string: text)?.scheme?.hasPrefix("http") == true
        if text.isEmpty || isAddress, let image = image(board) { return .image(image) }
        return text.isEmpty ? nil : .text(text)
    }

    private static func image(_ board: NSPasteboard) -> FigureImage? {
        for type in [NSPasteboard.PasteboardType.png, NSPasteboard.PasteboardType(UTType.jpeg.identifier), .tiff] {
            if let data = board.data(forType: type), let image = FigureImage(data: data) { return image }
        }
        return nil
    }

    private static func clean(_ text: String) -> String {
        let lines = text.prefix(10_000).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\t", with: "    ")
        return lines.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
