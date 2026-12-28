import GribouyCore
import Foundation

private enum Language: String { case english = "en", french = "fr", spanish = "es" }

/// The language macOS picked for the app; English when it has none of the three.
private let language: Language = {
    let code = Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"
    return Language(rawValue: String(code.prefix(2))) ?? .english
}()

/// The three languages of the app, side by side.
func tr(_ english: String, _ french: String, _ spanish: String) -> String {
    switch language {
    case .english: english
    case .french: french
    case .spanish: spanish
    }
}

extension Tool {
    var title: String {
        switch self {
        case .brush: tr("Brush", "Pinceau", "Pincel")
        case .pen: tr("Pen", "Stylo", "Bolígrafo")
        case .fadepen: tr("Fade pen", "Stylo éphémère", "Tinta efímera")
        case .arrow: tr("Arrow", "Flèche", "Flecha")
        case .flatArrow: tr("Flat arrow", "Flèche simple", "Flecha simple")
        case .rectangle: tr("Rectangle", "Rectangle", "Rectángulo")
        case .diamond: tr("Diamond", "Losange", "Rombo")
        case .oval: tr("Oval", "Ovale", "Óvalo")
        case .line: tr("Line", "Ligne", "Línea")
        case .stamp: tr("Stamp", "Tampon", "Sello")
        case .text: tr("Text", "Texte", "Texto")
        case .highlighter: tr("Highlighter", "Surligneur", "Marcador")
        case .laser: tr("Laser", "Laser", "Láser")
        case .eraser: tr("Eraser", "Gomme", "Borrador")
        case .image: "Image"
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
        case .image: "photo"
        }
    }

    static let numberSymbol = "1.circle.fill"

    /// The letter that selects this tool.
    var letter: String? {
        switch self {
        case .brush: "B"
        case .pen, .fadepen: "P"
        case .arrow, .flatArrow: "A"
        case .rectangle: "R"
        case .diamond: "D"
        case .oval: "O"
        case .line, .image: nil
        case .stamp: "S"
        case .text: "T"
        case .highlighter: "H"
        case .laser: "L"
        case .eraser: "E"
        }
    }
}

extension Preferences {
    /// The stamp shows what the next one will be: a mark or a number.
    func symbol(of tool: Tool) -> String { tool == .stamp && numbersStamps ? Tool.numberSymbol : tool.symbol }
}

enum Names {
    static func color(_ index: Int) -> String { index == Palette.rainbowIndex ? tr("Rainbow", "Arc-en-ciel", "Arcoíris") : tr("Color \(index)", "Couleur \(index)", "Color \(index)") }
    static let widths = [tr("Extra small", "Très fin", "Muy fino"), tr("Small", "Fin", "Fino"), tr("Medium", "Moyen", "Medio"), tr("Large", "Épais", "Grueso"), tr("Extra large", "Très épais", "Muy grueso")]

    static func theme(_ t: BoardTheme) -> String {
        switch t {
        case .white: tr("White", "Blanc", "Blanco")
        case .cream: tr("Cream", "Crème", "Crema")
        case .blue: tr("Blue", "Bleu", "Azul")
        case .slate: tr("Slate", "Ardoise", "Pizarra")
        case .black: tr("Black", "Noir", "Negro")
        }
    }

    static func pattern(_ p: BoardPattern) -> String {
        switch p {
        case .plain: tr("Plain", "Uni", "Liso")
        case .dots: tr("Dots", "Points", "Puntos")
        case .lines: tr("Lines", "Lignes", "Líneas")
        case .grid: tr("Grid", "Grille", "Cuadrícula")
        case .polka: tr("Polka", "Pois", "Lunares")
        }
    }

    static func cursor(_ c: CursorStyle) -> String {
        switch c {
        case .permanent: tr("Tool icon", "Icône de l'outil", "Icono de la herramienta")
        case .fade: tr("Tool icon, then plain", "Icône, puis simple", "Icono y luego simple")
        case .dot: tr("Dot", "Point", "Punto")
        case .hidden: tr("Hidden", "Masqué", "Oculto")
        }
    }
}
