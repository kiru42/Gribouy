import GribouyCore
import SwiftUI

extension View {
    func toolbarSurface(_ radius: CGFloat = 14) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.regularMaterial)
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        }
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.primary.opacity(0.12)))
    }
}

struct ItemStyle: ButtonStyle {
    var isActive = false
    /// Its menu is open.
    var isOpen = false
    func makeBody(configuration: Configuration) -> some View { Content(configuration: configuration, isActive: isActive, isOpen: isOpen) }

    private struct Content: View {
        let configuration: Configuration
        let isActive: Bool, isOpen: Bool
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .foregroundStyle(isActive ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: ToolbarLayout.item, height: ToolbarLayout.item)
                .background(isActive ? Color.accentColor : .primary.opacity(configuration.isPressed ? 0.2 : isHovered || isOpen ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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

/// A stroke rather than a dot, which would look like one more color.
struct WidthIcon: View {
    let index: Int
    var body: some View {
        Capsule().fill(.primary).frame(width: 20, height: [1.5, 3, 5, 7.5, 10.5][index.clamped(0, 4)]).rotationEffect(.degrees(-35))
    }
}

/// A bright dot and the curved trail that fades behind it.
struct LaserIcon: View {
    var body: some View {
        Canvas { context, size in
            let head = CGPoint(x: size.width - 5, y: 5.5)
            var trail = Path()
            trail.move(to: CGPoint(x: 1, y: size.height - 3))
            trail.addQuadCurve(to: CGPoint(x: head.x - 1, y: head.y - 3.6), control: CGPoint(x: 3, y: 4))
            trail.addLine(to: CGPoint(x: head.x + 2, y: head.y + 3.4))
            trail.addQuadCurve(to: CGPoint(x: 1, y: size.height - 3), control: CGPoint(x: 7, y: 8))
            context.opacity = 0.45
            context.fill(trail, with: .foreground)
            context.opacity = 1
            let dot = Path(ellipseIn: CGRect(x: head.x - 4.5, y: head.y - 4.5, width: 9, height: 9))
            context.blendMode = .clear
            context.fill(dot, with: .color(.black))
            context.blendMode = .normal
            context.fill(dot, with: .foreground)
        }
        .frame(width: 20, height: 19)
    }
}

/// The system pencil looks too much like the line.
struct PenIcon: View {
    var body: some View {
        Canvas { context, _ in
            var tip = Path()
            tip.addLines([CGPoint(x: 3.5, y: 21), CGPoint(x: 0.5, y: 15), CGPoint(x: 6.5, y: 15)])
            tip.closeSubpath()
            context.fill(Path(roundedRect: CGRect(x: 0.5, y: 0.5, width: 6, height: 3), cornerRadius: 1.2), with: .foreground)
            context.fill(Path(CGRect(x: 0.5, y: 4.7, width: 6, height: 9)), with: .foreground)
            context.fill(tip, with: .foreground)
        }
        .frame(width: 7, height: 21).rotationEffect(.degrees(40))
    }
}

/// The end of the toolbar that never moves: a grip and the mode switch.
struct ToolbarHead: View {
    let app: AppController
    @State private var isHovered = false

    var body: some View {
        let prefs = app.model.prefs, size = ToolbarLayout.head(prefs.toolbarOrientation)
        let isHorizontal = prefs.toolbarOrientation == .horizontal
        let stack = isHorizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let title = tr("Use the pointer", "Utiliser le pointeur", "Usar el puntero")
        // The grip is always at the outer end.
        let isGripLast = prefs.toolbarReversed
        stack {
            if !isGripLast { grip(isHorizontal) }
            Button { app.toggleDrawing() } label: { Image(systemName: "cursorarrow").font(.system(size: 17, weight: .medium)) }
                .buttonStyle(ItemStyle())
                .help(hint(title, prefs.toggleShortcut?.label)).accessibilityLabel(title)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isHorizontal ? (isGripLast ? .trailing : .leading) : (isGripLast ? .bottom : .top))
            if isGripLast { grip(isHorizontal) }
        }
        .frame(width: size.width, height: size.height)
        .onHover { isHovered = $0 }
    }

    private func grip(_ isHorizontal: Bool) -> some View {
        DragGrip(isVertical: !isHorizontal, began: app.toolbarDragBegan, moved: app.toolbarDragMoved, ended: app.toolbarDragEnded)
            .frame(width: isHorizontal ? ToolbarLayout.grip : nil, height: isHorizontal ? nil : ToolbarLayout.grip)
            .overlay(alignment: isHorizontal ? .top : .trailing) {
                if isHovered {
                    let title = tr("Hide the toolbar", "Masquer la barre d'outils", "Ocultar la barra de herramientas")
                    Button { app.toggleToolbar() } label: {
                        Image(systemName: "xmark").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary).frame(width: 14, height: 14)
                            .background(.primary.opacity(0.1), in: Circle()).contentShape(Circle())
                    }
                    .buttonStyle(.plain).padding(3)
                    .help(hint(title, app.model.prefs.toolbarShortcut?.label)).accessibilityLabel(title)
                }
            }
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
        let across = isHorizontal ? AnyLayout(VStackLayout(alignment: .leading, spacing: ToolbarLayout.menuGap)) : AnyLayout(HStackLayout(alignment: .top, spacing: ToolbarLayout.menuGap))
        across {
            if model.menuOpensBefore { menu(layout) }
            bar(layout)
            if !model.menuOpensBefore { menu(layout) }
        }
        .transaction { $0.animation = nil }
    }

    private var along: AnyLayout { isHorizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0)) }
    private var row: AnyLayout { isHorizontal ? AnyLayout(HStackLayout(spacing: ToolbarLayout.spacing)) : AnyLayout(VStackLayout(spacing: ToolbarLayout.spacing)) }

    private func bar(_ layout: ToolbarLayout) -> some View {
        along {
            if prefs.toolbarReversed {
                slider
                items
                ToolbarHead(app: app)
            } else {
                ToolbarHead(app: app)
                items
                slider
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .toolbarSurface()
    }

    /// The tools of a group, the colors or the sizes, next to the button that opened them.
    @ViewBuilder private func menu(_ layout: ToolbarLayout) -> some View {
        if let open = model.openMenu, let index = prefs.toolbarItems.firstIndex(of: open.item) {
            let offset = layout.menuOffset(index: index, count: open.count, separatorsBefore: open.item == .color || open.item == .width ? 1 : 0)
            let length = ToolbarLayout.menuLength(open.count)
            row {
                switch model.slide {
                case .main: EmptyView()
                case .brushes: group(prefs.visibleBrushes)
                case .shapes: group(prefs.visibleShapes)
                case .colors:
                    ForEach(0..<Palette.count, id: \.self) { i in
                        item(Names.color(i), letter: nil, number: i + 1, isActive: false) { app.pick(color: i) } label: {
                            Swatch(index: i, palette: model.palette).overlay { if prefs.colorIndex == i { Circle().strokeBorder(Color.accentColor, lineWidth: 2.5).frame(width: 29, height: 29) } }
                        }
                    }
                case .widths:
                    ForEach(WidthSpec.all.indices, id: \.self) { i in
                        item(Names.widths[i], letter: nil, number: i + 1, isActive: prefs.widthIndex == i) { app.pick(width: i) } label: { WidthIcon(index: i) }
                    }
                }
            }
            .frame(width: isHorizontal ? length : ToolbarLayout.thickness, height: isHorizontal ? ToolbarLayout.thickness : length)
            .toolbarSurface()
            .padding(isHorizontal ? .leading : .top, offset)
        }
    }

    private var slider: some View {
        let opens = prefs.toolbarCollapsed != prefs.toolbarReversed
        let title = prefs.toolbarCollapsed ? tr("Expand", "Déplier", "Desplegar") : tr("Collapse", "Replier", "Plegar")
        return Button { app.toggleCollapsed() } label: {
            Image(systemName: isHorizontal ? (opens ? "chevron.right" : "chevron.left") : (opens ? "chevron.down" : "chevron.up"))
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                .frame(width: isHorizontal ? ToolbarLayout.slider : nil, height: isHorizontal ? nil : ToolbarLayout.slider)
                .frame(maxWidth: isHorizontal ? nil : .infinity, maxHeight: isHorizontal ? .infinity : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title).accessibilityLabel(title)
    }

    private var items: some View {
        row {
            if prefs.toolbarCollapsed {
                Button { app.toggleCollapsed() } label: { icon(prefs.tool) }.buttonStyle(ItemStyle(isActive: true)).help(prefs.tool.title)
            } else {
                main
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: isHorizontal ? (prefs.toolbarReversed ? .trailing : .leading) : (prefs.toolbarReversed ? .bottom : .top)) { separator }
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
                item(tr("Color", "Couleur", "Color"), letter: nil, number: model.number(of: entry), isActive: false, isOpen: model.slide == .colors) { app.toggle(.colors) } label: { Swatch(index: prefs.colorIndex, palette: model.palette) }
                    .disabled(!prefs.tool.usesColor)
            case .width:
                item(tr("Size", "Épaisseur", "Grosor"), letter: nil, number: model.number(of: entry), isActive: false, isOpen: model.slide == .widths) { app.toggle(.widths) } label: { WidthIcon(index: prefs.widthIndex) }
            }
        }
        separator
        item(tr("Undo", "Annuler", "Deshacer"), letter: "⌘Z", number: nil, isActive: false) { app.perform(.undo) } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium)) }
            .disabled(!model.canUndo)
        if prefs.showsClearButton {
            item(tr("Clear", "Tout effacer", "Borrar todo"), letter: prefs.clearShortcut?.label, number: nil, isActive: false) { app.clear() } label: { Image(systemName: "trash").font(.system(size: 15, weight: .medium)) }
        }
    }

    private var separator: some View {
        Rectangle().fill(.primary.opacity(0.14)).frame(width: isHorizontal ? 1 : 22, height: isHorizontal ? 22 : 1)
    }

    private func group(_ tools: [Tool]) -> some View {
        ForEach(Array(tools.enumerated()), id: \.element) { i, tool in
            toolItem(tool, number: i + 1, hasMore: false, isActive: prefs.tool == tool) { app.pick(tool: tool) }
        }
    }

    @ViewBuilder private func icon(_ tool: Tool) -> some View {
        switch tool {
        case .laser: LaserIcon()
        case .pen: PenIcon()
        case .text: Text(verbatim: "T").font(.system(size: 18, weight: .semibold, design: .serif))
        default: Image(systemName: prefs.symbol(of: tool)).symbolRenderingMode(.monochrome).font(.system(size: 16, weight: .semibold))
        }
    }

    private func toolItem(_ tool: Tool, number: Int?, hasMore: Bool, isActive: Bool, action: @escaping () -> Void) -> some View {
        item(tool.title, letter: tool.letter, number: number, isActive: isActive, action: action) { icon(tool) }
            .overlay(alignment: .bottomTrailing) {
                if hasMore {
                    Path { $0.move(to: CGPoint(x: 5, y: 0)); $0.addLine(to: CGPoint(x: 5, y: 5)); $0.addLine(to: CGPoint(x: 0, y: 5)) }
                        .fill(isActive ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary)).frame(width: 5, height: 5).padding(4).allowsHitTesting(false)
                }
            }
    }

    private func item(_ title: String, letter: String?, number: Int?, isActive: Bool, isOpen: Bool = false, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) { label() }
            .buttonStyle(ItemStyle(isActive: isActive, isOpen: isOpen))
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

/// Style of the selected figures. Only shows what applies to all of them.
struct FigureBar: View {
    enum Menu { case color, width, fill, dash, edge, mark }
    let app: AppController
    @State var menu: Menu?

    var body: some View {
        let figures = app.model.selection
        if let figure = figures.first {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    if let first = figures.first(where: { $0.kind != .image }) {
                        toggle(.color, tr("Color", "Couleur", "Color")) { Swatch(index: first.colorIndex, palette: app.model.palette) }
                        toggle(.width, tr("Size", "Épaisseur", "Grosor")) { WidthIcon(index: first.widthIndex) }
                    }
                    if figures.allSatisfy(\.kind.canBeFilled) { toggle(.fill, tr("Fill", "Remplissage", "Relleno")) { FillIcon(fill: figure.fill) } }
                    if figures.allSatisfy(\.kind.hasDash) { toggle(.dash, tr("Line style", "Style de trait", "Estilo de línea")) { DashIcon(dash: figure.dash) } }
                    if figures.allSatisfy(\.kind.hasEdge) { toggle(.edge, tr("Corners", "Coins", "Esquinas")) { EdgeIcon(edge: figure.edge) } }
                    if figures.allSatisfy({ $0.kind == .stamp }) { toggle(.mark, tr("Mark", "Symbole", "Símbolo")) { MarkIcon(mark: figure.stampMark) } }
                    if figures.count == 1, figure.kind == .text { button("character.cursor.ibeam", hint(tr("Edit the text", "Modifier le texte", "Editar el texto"), "↩")) { app.perform(.editText) } }
                    button("plus.square.on.square", hint(tr("Duplicate", "Dupliquer", "Duplicar"), "⌘D")) { app.perform(.duplicate) }
                    button("trash", hint(tr("Delete", "Supprimer", "Eliminar"), "⌫")) { app.perform(.delete) }
                }
                .padding(4).toolbarSurface(10)

                if let menu { HStack(spacing: 4) { submenu(menu, figures) }.padding(4).toolbarSurface(10) }
            }
            .fixedSize()
            .frame(maxHeight: .infinity, alignment: .top)
            .onChange(of: figures.map(\.id)) { menu = nil }
            .onChange(of: menu) { app.layoutFigureBar() }
        }
    }

    @ViewBuilder private func submenu(_ menu: Menu, _ figures: [Figure]) -> some View {
        let all = { (matches: (Figure) -> Bool) in figures.allSatisfy { $0.kind == .image || matches($0) } }
        switch menu {
        case .color:
            ForEach(0..<Palette.count, id: \.self) { i in choice(Names.color(i), all { $0.colorIndex == i }) { app.engine.setSelectedColor(i) } label: { Swatch(index: i, palette: app.model.palette) } }
        case .width:
            ForEach(WidthSpec.all.indices, id: \.self) { i in choice(Names.widths[i], all { $0.widthIndex == i }) { app.engine.setSelectedWidth(i) } label: { WidthIcon(index: i) } }
        case .fill:
            ForEach(Fill.allCases, id: \.self) { f in choice([tr("Outline only", "Contour seul", "Solo contorno"), tr("Translucent", "Semi-transparent", "Translúcido"), tr("Solid, hides what is below", "Plein, cache ce qui est dessous", "Sólido, oculta lo que hay debajo")][f.rawValue], all { $0.fill == f }) { app.engine.setSelectedFill(f) } label: { FillIcon(fill: f) } }
        case .dash:
            ForEach(Dash.allCases, id: \.self) { d in choice([tr("Solid", "Continu", "Continua"), tr("Dashed", "Tirets", "Discontinua"), tr("Dotted", "Pointillés", "Punteada")][d.rawValue], all { $0.dash == d }) { app.engine.setSelectedDash(d) } label: { DashIcon(dash: d) } }
        case .edge:
            ForEach(GribouyCore.Edge.allCases, id: \.self) { e in choice(e == .sharp ? tr("Sharp", "Droits", "Rectas") : tr("Round", "Arrondis", "Redondeadas"), all { $0.edge == e }) { app.engine.setSelectedEdge(e) } label: { EdgeIcon(edge: e) } }
        case .mark:
            ForEach(StampMark.allCases, id: \.self) { m in choice(m.title, all { $0.stampMark == m }) { app.pick(mark: m) } label: { MarkIcon(mark: m) } }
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
    var hasDash: Bool { self == .flatArrow || self == .line || canBeFilled }
    var hasEdge: Bool { self == .rectangle || self == .diamond }
}

extension StampMark {
    var title: String {
        switch self {
        case .cross: tr("Cross", "Croix", "Cruz")
        case .exclamation: tr("Exclamation", "Exclamation", "Exclamación")
        case .question: tr("Question", "Question", "Interrogación")
        case .check: tr("Check", "Coche", "Marca de verificación")
        case .number: tr("Number: 1, 2, 3…", "Numéro : 1, 2, 3…", "Número: 1, 2, 3…")
        }
    }
    var symbol: String {
        switch self { case .cross: "xmark"; case .exclamation: "exclamationmark"; case .question: "questionmark"; case .check: "checkmark"; case .number: "number" }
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

private struct FillIcon: View {
    let fill: Fill
    var body: some View {
        RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(fill == .none ? 0 : fill == .tint ? 0.35 : 1))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.primary, lineWidth: 1.8)).frame(width: 18, height: 14)
    }
}

private struct EdgeIcon: View {
    let edge: GribouyCore.Edge
    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: edge == .round ? 9 : 0).trim(from: 0, to: 1)
            .stroke(.primary, lineWidth: 2).frame(width: 26, height: 26).offset(x: 6, y: 6).frame(width: 15, height: 15).clipped()
    }
}

/// Goes from one page to the next; a new one comes after the last.
private struct BoardPager: View {
    let app: AppController

    var body: some View {
        let pages = app.model.boardPages, isBlank = app.model.isPageBlank
        HStack(spacing: 0) {
            button("chevron.left", tr("Previous page", "Page précédente", "Página anterior"), "⇞", isEnabled: pages.current > 0) { app.turnPage(forward: false) }
            Text("\(pages.current + 1) / \(pages.count)").font(.system(size: 12, weight: .medium)).monospacedDigit().fixedSize().padding(.horizontal, 4)
                .accessibilityLabel(tr("Page \(pages.current + 1) of \(pages.count)", "Page \(pages.current + 1) sur \(pages.count)", "Página \(pages.current + 1) de \(pages.count)"))
            button(pages.isLast ? "plus" : "chevron.right", pages.isLast ? tr("New page", "Nouvelle page", "Página nueva") : tr("Next page", "Page suivante", "Página siguiente"), "⇟", isEnabled: pages.hasNext(isBlank: isBlank)) { app.turnPage(forward: true) }
        }
        .toolbarSurface(8)
    }

    private func button(_ symbol: String, _ title: String, _ key: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
            .buttonStyle(ItemStyle()).disabled(!isEnabled).help(hint(title, key)).accessibilityLabel(title)
    }
}

/// The settings of the whiteboard, opened from its corner.
struct BoardPanel: View {
    let app: AppController

    var body: some View {
        @Bindable var model = app.model
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 6) {
                BoardPager(app: app)
                Button { model.isBoardPanelOpen.toggle() } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 14)) }
                    .buttonStyle(ItemStyle(isActive: model.isBoardPanelOpen)).toolbarSurface(8)
                .help(tr("Whiteboard settings", "Réglages du tableau blanc", "Ajustes de la pizarra")).accessibilityLabel(tr("Whiteboard settings", "Réglages du tableau blanc", "Ajustes de la pizarra"))
            }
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
                    Button(tr("Export as a PDF", "Exporter en PDF", "Exportar en PDF")) { app.exportPages() }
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
