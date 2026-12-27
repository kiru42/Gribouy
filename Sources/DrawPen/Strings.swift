import DrawPenCore
import Foundation

private let isFrench = Bundle.main.preferredLocalizations.first?.hasPrefix("fr")
    ?? Locale.preferredLanguages.first?.hasPrefix("fr") ?? false

/// The two languages of the app, side by side.
func tr(_ english: String, _ french: String) -> String { isFrench ? french : english }

extension Tool {
    var title: String {
        switch self {
        case .brush: tr("Brush", "Pinceau")
        case .pen: tr("Pen", "Stylo")
        case .fadepen: tr("Fade pen", "Stylo éphémère")
        case .arrow: tr("Arrow", "Flèche")
        case .flatArrow: tr("Flat arrow", "Flèche simple")
        case .rectangle: tr("Rectangle", "Rectangle")
        case .diamond: tr("Diamond", "Losange")
        case .oval: tr("Oval", "Ovale")
        case .line: tr("Line", "Ligne")
        case .stamp: tr("Stamp", "Tampon")
        case .text: tr("Text", "Texte")
        case .highlighter: tr("Highlighter", "Surligneur")
        case .laser: tr("Laser", "Laser")
        case .eraser: tr("Eraser", "Gomme")
        }
    }

    var symbol: String {
        switch self {
        case .brush: "paintbrush.pointed.fill"
        case .pen: "pencil"
        case .fadepen: "wand.and.stars"
        case .arrow: "arrowshape.right.fill"
        case .flatArrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .diamond: "diamond"
        case .oval: "oval"
        case .line: "line.diagonal"
        case .stamp: "xmark.seal.fill"
        case .text: "textformat"
        case .highlighter: "highlighter"
        case .laser: "laser.burst"
        case .eraser: "eraser.fill"
        }
    }

    /// The letter that selects this tool.
    var letter: String? {
        switch self {
        case .brush: "B"
        case .pen, .fadepen: "P"
        case .arrow, .flatArrow: "A"
        case .rectangle: "R"
        case .diamond: "D"
        case .oval: "O"
        case .line: nil
        case .stamp: "S"
        case .text: "T"
        case .highlighter: "H"
        case .laser: "L"
        case .eraser: "E"
        }
    }
}

enum Names {
    static func color(_ index: Int) -> String { index == Palette.rainbowIndex ? tr("Rainbow", "Arc-en-ciel") : tr("Color \(index)", "Couleur \(index)") }
    static let widths = [tr("Extra small", "Très fin"), tr("Small", "Fin"), tr("Medium", "Moyen"), tr("Large", "Épais"), tr("Extra large", "Très épais")]

    static func theme(_ t: BoardTheme) -> String {
        switch t {
        case .white: tr("White", "Blanc")
        case .cream: tr("Cream", "Crème")
        case .blue: tr("Blue", "Bleu")
        case .slate: tr("Slate", "Ardoise")
        case .black: tr("Black", "Noir")
        }
    }

    static func pattern(_ p: BoardPattern) -> String {
        switch p {
        case .plain: tr("Plain", "Uni")
        case .dots: tr("Dots", "Points")
        case .lines: tr("Lines", "Lignes")
        case .grid: tr("Grid", "Grille")
        case .polka: tr("Polka", "Pois")
        }
    }

    static func cursor(_ c: CursorStyle) -> String {
        switch c {
        case .permanent: tr("Tool icon", "Icône de l'outil")
        case .fade: tr("Tool icon, then plain", "Icône, puis simple")
        case .dot: tr("Dot", "Point")
        case .hidden: tr("Hidden", "Masqué")
        }
    }
}
