import GribouyCore
import SwiftUI

extension View {
    func toolbarSurface(_ radius: CGFloat = 12) -> some View {
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.primary.opacity(0.12)))
    }
}

struct ItemStyle: ButtonStyle {
    var isActive = false
    func makeBody(configuration: Configuration) -> some View { Content(configuration: configuration, isActive: isActive) }

    private struct Content: View {
        let configuration: Configuration
        let isActive: Bool
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .foregroundStyle(isActive ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: ToolbarLayout.item, height: ToolbarLayout.item)
                .background(isActive ? Color.accentColor : .primary.opacity(configuration.isPressed ? 0.2 : isHovered ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.35)
                .onHover { isHovered = $0 }
        }
    }
}

struct Swatch: View {
    let index: Int
    let palette: Palette
    var size: CGFloat = 20

    var body: some View {
        Circle()
            .fill(index == Palette.rainbowIndex
                ? AnyShapeStyle(AngularGradient(colors: stride(from: 0.0, through: 360, by: 45).map { Color(rgb: .rainbow($0)) }, center: .center))
                : AnyShapeStyle(Color(rgb: palette.color(index))))
            .overlay(Circle().strokeBorder(.primary.opacity(0.3)))
            .frame(width: size, height: size)
    }
}

extension Color {
    init(rgb: RGB) { self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b) }
}

struct WidthDot: View {
    let index: Int
    var body: some View { Circle().fill(.primary).frame(width: 4 + CGFloat(index) * 3.5, height: 4 + CGFloat(index) * 3.5) }
}

/// The square end of the toolbar: grips, close button and mode switch.
struct ToolbarHead: View {
    let app: AppController
    let isPointerMode: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 0) {
            grip
            Button { app.toggleDrawing() } label: {
                Image(systemName: isPointerMode ? "pencil.tip.crop.circle" : "cursorarrow")
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(hint(isPointerMode ? tr("Draw", "Dessiner", "Dibujar") : tr("Use the pointer", "Utiliser le pointeur", "Usar el puntero"), app.model.prefs.toggleShortcut?.label))
            .accessibilityLabel(isPointerMode ? tr("Draw", "Dessiner", "Dibujar") : tr("Use the pointer", "Utiliser le pointeur", "Usar el puntero"))
            grip
        }
        .frame(width: ToolbarLayout.head.width, height: ToolbarLayout.head.height)
        .toolbarSurface()
        .overlay(alignment: .topTrailing) {
            if isHovered, !isPointerMode {
                Button { app.toggleToolbar() } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).frame(width: 16, height: 16)
                        .background(.primary.opacity(0.12), in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.plain).padding(4)
                .help(hint(tr("Hide the toolbar", "Masquer la barre d'outils", "Ocultar la barra de herramientas"), app.model.prefs.toolbarShortcut?.label))
                .accessibilityLabel(tr("Hide the toolbar", "Masquer la barre d'outils", "Ocultar la barra de herramientas"))
            }
        }
        .onHover { isHovered = $0 }
    }

    private var grip: some View {
        DragGrip(began: app.toolbarDragBegan, moved: app.toolbarDragMoved, ended: app.toolbarDragEnded)
            .frame(width: 18).frame(maxHeight: .infinity)
    }
}

func hint(_ title: String, _ keys: String?...) -> String {
    let keys = keys.compactMap(\.self)
    return keys.isEmpty ? title : "\(title) (\(keys.joined(separator: ", ")))"
}

struct ToolbarView: View {
    let app: AppController
    private var model: Model { app.model }
    private var prefs: Preferences { model.prefs }
    private var isHorizontal: Bool { prefs.toolbarOrientation == .horizontal }

    var body: some View {
        let layout = ToolbarLayout(preferences: prefs)
        let stack = isHorizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        stack {
            if prefs.toolbarReversed {
                tail(layout)
                ToolbarHead(app: app, isPointerMode: false)
            } else {
                ToolbarHead(app: app, isPointerMode: false)
                tail(layout)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .transaction { $0.animation = nil }
    }

    private func tail(_ layout: ToolbarLayout) -> some View {
        let stack = isHorizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return stack {
            if prefs.toolbarReversed { slider }
            items.frame(maxWidth: .infinity, maxHeight: .infinity)
            if !prefs.toolbarReversed { slider }
        }
        .frame(width: isHorizontal ? layout.tailLength : ToolbarLayout.thickness, height: isHorizontal ? ToolbarLayout.thickness : layout.tailLength)
        .toolbarSurface()
    }

    private var slider: some View {
        let opens = prefs.toolbarCollapsed != prefs.toolbarReversed
        return Button { app.toggleCollapsed() } label: {
            Image(systemName: isHorizontal ? (opens ? "chevron.right" : "chevron.left") : (opens ? "chevron.down" : "chevron.up"))
                .font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: isHorizontal ? ToolbarLayout.slider : nil, height: isHorizontal ? nil : ToolbarLayout.slider)
                .frame(maxWidth: isHorizontal ? nil : .infinity, maxHeight: isHorizontal ? .infinity : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(prefs.toolbarCollapsed ? tr("Expand", "Déplier", "Desplegar") : tr("Collapse", "Replier", "Plegar"))
    }

    @ViewBuilder private var items: some View {
        let stack = isHorizontal ? AnyLayout(HStackLayout(spacing: ToolbarLayout.spacing)) : AnyLayout(VStackLayout(spacing: ToolbarLayout.spacing))
        stack {
            if prefs.toolbarCollapsed {
                Button { app.toggleCollapsed() } label: { icon(prefs.tool) }.buttonStyle(ItemStyle(isActive: true)).help(prefs.tool.title)
            } else {
                switch model.slide {
                case .main: main
                case .brushes: group(prefs.visibleBrushes)
                case .shapes: group(prefs.visibleShapes)
                case .colors:
                    ForEach(0..<Palette.count, id: \.self) { i in
                        item(Names.color(i), letter: nil, number: i + 1, isActive: prefs.colorIndex == i) { app.pick(color: i) } label: { Swatch(index: i, palette: model.palette) }
                    }
                case .widths:
                    ForEach(WidthSpec.all.indices, id: \.self) { i in
                        item(Names.widths[i], letter: nil, number: i + 1, isActive: prefs.widthIndex == i) { app.pick(width: i) } label: { WidthDot(index: i) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var main: some View {
        ForEach(prefs.toolbarItems, id: \.self) { entry in
            switch entry {
            case .brushes:
                if let tool = prefs.shownBrush { toolItem(tool, number: model.number(of: entry), hasMore: prefs.visibleBrushes.count > 1, isActive: prefs.tool.isBrush) { app.pickGroup(brushes: true) } }
            case .shapes:
                if let tool = prefs.shownShape { toolItem(tool, number: model.number(of: entry), hasMore: prefs.visibleShapes.count > 1, isActive: prefs.tool.isShape) { app.pickGroup(brushes: false) } }
            case .tool(let tool):
                toolItem(tool, number: model.number(of: entry), hasMore: false, isActive: prefs.tool == tool) { app.pick(tool: tool) }
            case .color:
                separator
                item(tr("Color", "Couleur", "Color"), letter: nil, number: model.number(of: entry), isActive: false) { model.slide = .colors } label: { Swatch(index: prefs.colorIndex, palette: model.palette) }
                    .disabled(!prefs.tool.usesColor)
            case .width:
                item(tr("Size", "Épaisseur", "Grosor"), letter: nil, number: model.number(of: entry), isActive: false) { model.slide = .widths } label: { WidthDot(index: prefs.widthIndex) }
            }
        }
        if prefs.showsClearButton {
            separator
            item(tr("Clear", "Tout effacer", "Borrar todo"), letter: prefs.clearShortcut?.label, number: nil, isActive: false) { app.clear() } label: { Image(systemName: "trash").font(.system(size: 15)) }
        }
    }

    private var separator: some View {
        Rectangle().fill(.primary.opacity(0.18)).frame(width: isHorizontal ? 1 : 24, height: isHorizontal ? 24 : 1)
    }

    private func group(_ tools: [Tool]) -> some View {
        ForEach(Array(tools.enumerated()), id: \.element) { i, tool in
            toolItem(tool, number: i + 1, hasMore: false, isActive: prefs.tool == tool) { app.pick(tool: tool) }
        }
    }

    private func icon(_ tool: Tool) -> some View { Image(systemName: tool.symbol).font(.system(size: 16, weight: .medium)) }

    private func toolItem(_ tool: Tool, number: Int?, hasMore: Bool, isActive: Bool, action: @escaping () -> Void) -> some View {
        item(tool.title, letter: tool.letter, number: number, isActive: isActive, action: action) { icon(tool) }
            .overlay(alignment: .bottomTrailing) {
                if hasMore {
                    Image(systemName: "arrowtriangle.down.fill").font(.system(size: 5)).rotationEffect(.degrees(-45))
                        .foregroundStyle(isActive ? .white : .secondary).padding(3).allowsHitTesting(false)
                }
            }
    }

    private func item(_ title: String, letter: String?, number: Int?, isActive: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) { label() }
            .buttonStyle(ItemStyle(isActive: isActive))
            .help(hint(title, letter, number.map(String.init)))
            .accessibilityLabel(title)
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .overlay(alignment: .topLeading) {
                if let showsLetters = model.hintsShowLetters, let text = (showsLetters ? letter : nil) ?? number.map(String.init) ?? letter {
                    Text(text).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 3).frame(minWidth: 13, minHeight: 13)
                        .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
                        .fixedSize().offset(x: -3, y: -4).allowsHitTesting(false)
                }
            }
    }
}

/// Style of the selected figure.
struct FigureBar: View {
    enum Menu { case color, width, dash, edge, mark }
    let app: AppController
    @State private var menu: Menu?

    var body: some View {
        if let figure = app.model.selection {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    toggle(.color, tr("Color", "Couleur", "Color")) { Swatch(index: figure.colorIndex, palette: app.model.palette) }
                    toggle(.width, tr("Size", "Épaisseur", "Grosor")) { WidthDot(index: figure.widthIndex) }
                    if figure.kind.hasDash { toggle(.dash, tr("Line style", "Style de trait", "Estilo de línea")) { DashIcon(dash: figure.dash) } }
                    if figure.kind.hasEdge { toggle(.edge, tr("Corners", "Coins", "Esquinas")) { EdgeIcon(edge: figure.edge) } }
                    if figure.kind == .stamp { toggle(.mark, tr("Mark", "Symbole", "Símbolo")) { MarkIcon(mark: figure.stampMark) } }
                    if figure.kind == .text { button("character.cursor.ibeam", hint(tr("Edit the text", "Modifier le texte", "Editar el texto"), "↩")) { app.perform(.editText) } }
                    button("plus.square.on.square", hint(tr("Duplicate", "Dupliquer", "Duplicar"), "⌘D")) { app.perform(.duplicate) }
                    button("trash", hint(tr("Delete", "Supprimer", "Eliminar"), "⌫")) { app.perform(.delete) }
                }
                .padding(4).toolbarSurface(10)

                if let menu { HStack(spacing: 4) { submenu(menu, figure) }.padding(4).toolbarSurface(10) }
            }
            .fixedSize()
            .frame(maxHeight: .infinity, alignment: .top)
            .onChange(of: figure.id) { menu = nil }
            .onChange(of: menu) { app.layoutFigureBar() }
        }
    }

    @ViewBuilder private func submenu(_ menu: Menu, _ figure: Figure) -> some View {
        switch menu {
        case .color:
            ForEach(0..<Palette.count, id: \.self) { i in choice(Names.color(i), figure.colorIndex == i) { app.engine.setSelectedColor(i) } label: { Swatch(index: i, palette: app.model.palette) } }
        case .width:
            ForEach(WidthSpec.all.indices, id: \.self) { i in choice(Names.widths[i], figure.widthIndex == i) { app.engine.setSelectedWidth(i) } label: { WidthDot(index: i) } }
        case .dash:
            ForEach(Dash.allCases, id: \.self) { d in choice([tr("Solid", "Continu", "Continua"), tr("Dashed", "Tirets", "Discontinua"), tr("Dotted", "Pointillés", "Punteada")][d.rawValue], figure.dash == d) { app.engine.setSelectedDash(d) } label: { DashIcon(dash: d) } }
        case .edge:
            ForEach(GribouyCore.Edge.allCases, id: \.self) { e in choice(e == .sharp ? tr("Sharp", "Droits", "Rectas") : tr("Round", "Arrondis", "Redondeadas"), figure.edge == e) { app.engine.setSelectedEdge(e) } label: { EdgeIcon(edge: e) } }
        case .mark:
            ForEach(StampMark.allCases, id: \.self) { m in choice(m.title, figure.stampMark == m) { app.engine.setSelectedStampMark(m) } label: { MarkIcon(mark: m) } }
        }
    }

    private func toggle(_ value: Menu, _ title: String, @ViewBuilder label: () -> some View) -> some View {
        Button { menu = menu == value ? nil : value } label: { label() }
            .buttonStyle(ItemStyle(isActive: menu == value)).help(title).accessibilityLabel(title)
    }

    private func choice(_ title: String, _ isActive: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button { action(); app.engineChanged() } label: { label() }.buttonStyle(ItemStyle(isActive: isActive)).help(title).accessibilityLabel(title)
    }

    private func button(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 14)) }.buttonStyle(ItemStyle()).help(title).accessibilityLabel(title)
    }
}

extension Tool {
    var hasDash: Bool { self == .flatArrow || self == .line || isBox }
    var hasEdge: Bool { self == .rectangle || self == .diamond }
}

extension StampMark {
    var title: String {
        switch self {
        case .cross: tr("Cross", "Croix", "Cruz")
        case .exclamation: tr("Exclamation", "Exclamation", "Exclamación")
        case .question: tr("Question", "Question", "Interrogación")
        case .check: tr("Check", "Coche", "Marca de verificación")
        }
    }
    var symbol: String {
        switch self { case .cross: "xmark"; case .exclamation: "exclamationmark"; case .question: "questionmark"; case .check: "checkmark" }
    }
}

private struct MarkIcon: View {
    let mark: StampMark
    var body: some View { Image(systemName: mark.symbol).font(.system(size: 13, weight: .bold)) }
}

private struct DashIcon: View {
    let dash: Dash
    var body: some View {
        Path { $0.move(to: CGPoint(x: 0, y: 2)); $0.addLine(to: CGPoint(x: 18, y: 2)) }
            .stroke(.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: dash == .solid ? [] : dash == .dashed ? [4, 5] : [0.1, 4.4]))
            .frame(width: 18, height: 4)
    }
}

private struct EdgeIcon: View {
    let edge: GribouyCore.Edge
    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: edge == .round ? 9 : 0).trim(from: 0, to: 1)
            .stroke(.primary, lineWidth: 2).frame(width: 26, height: 26).offset(x: 6, y: 6).frame(width: 15, height: 15).clipped()
    }
}

/// The settings of the whiteboard, opened from its corner.
struct BoardPanel: View {
    let app: AppController

    var body: some View {
        @Bindable var model = app.model
        VStack(alignment: .trailing, spacing: 6) {
            Button { model.isBoardPanelOpen.toggle() } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 14)) }
                .buttonStyle(ItemStyle(isActive: model.isBoardPanelOpen)).toolbarSurface(8)
                .help(tr("Whiteboard settings", "Réglages du tableau blanc", "Ajustes de la pizarra")).accessibilityLabel(tr("Whiteboard settings", "Réglages du tableau blanc", "Ajustes de la pizarra"))
            if model.isBoardPanelOpen {
                VStack(alignment: .leading, spacing: 10) {
                    row(tr("Theme", "Thème", "Tema")) {
                        ForEach(BoardTheme.allCases, id: \.self) { t in
                            Button { model.prefs.boardTheme = t } label: {
                                RoundedRectangle(cornerRadius: 5).fill(Color(rgb: t.background)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.3))).frame(width: 22, height: 22)
                            }
                            .buttonStyle(ItemStyle(isActive: model.prefs.boardTheme == t)).help(Names.theme(t)).accessibilityLabel(Names.theme(t))
                        }
                    }
                    row(tr("Pattern", "Motif", "Patrón")) {
                        ForEach(BoardPattern.allCases, id: \.self) { p in
                            Button { model.prefs.boardPattern = p } label: { Image(systemName: p.symbol).font(.system(size: 14)) }
                                .buttonStyle(ItemStyle(isActive: model.prefs.boardPattern == p)).help(Names.pattern(p)).accessibilityLabel(Names.pattern(p))
                        }
                    }
                    Text(tr("Opacity", "Opacité", "Opacidad") + tr(": ", " : ", ": ") + "\(Int((model.prefs.boardOpacity * 100).rounded())) %").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $model.prefs.boardOpacity, in: 0...1, step: 0.05) { Text(tr("Opacity", "Opacité", "Opacidad")) }.labelsHidden()
                    Text(tr("Spacing", "Espacement", "Espaciado") + tr(": ", " : ", ": ") + "\(Int(model.prefs.boardSpacing)) px").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $model.prefs.boardSpacing, in: 20...120, step: 5) { Text(tr("Spacing", "Espacement", "Espaciado")) }.labelsHidden().disabled(model.prefs.boardPattern == .plain)
                    HStack {
                        Button(model.isBoardResizing ? tr("Done", "Terminé", "Listo") : tr("Resize", "Redimensionner", "Redimensionar")) { app.toggleBoardResizing() }.fixedSize()
                        Menu(tr("Size", "Taille", "Tamaño")) {
                            preset(tr("Full screen", "Plein écran", "Pantalla completa"), CGRect(x: 0, y: 0, width: 1, height: 1))
                            preset(tr("Centered", "Centré", "Centrada"), CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
                            preset(tr("Left half", "Moitié gauche", "Mitad izquierda"), CGRect(x: 0, y: 0, width: 0.5, height: 1))
                            preset(tr("Right half", "Moitié droite", "Mitad derecha"), CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
                        }
                    }
                }
                .padding(12).frame(width: 236).toolbarSurface()
            }
        }
        .fixedSize()
        .onChange(of: model.isBoardPanelOpen) { app.layoutBoard() }
    }

    private func row(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) { content() }
        }
    }

    private func preset(_ title: String, _ r: CGRect) -> some View {
        Button(title) {
            var p = app.model.prefs
            (p.boardX, p.boardY, p.boardWidth, p.boardHeight) = (r.minX, r.minY, r.width, r.height)
            app.model.prefs = p
        }
    }
}

extension BoardPattern {
    var symbol: String {
        switch self {
        case .plain: "square"
        case .dots: "circle.grid.3x3"
        case .lines: "line.3.horizontal"
        case .grid: "grid"
        case .polka: "circle.hexagongrid.fill"
        }
    }
}
