import AppKit
import GribouyCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let app: AppController
    @State var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            ShortcutSettings(app: app).tabItem { Label(tr("Shortcuts", "Raccourcis", "Atajos"), systemImage: "keyboard") }.tag(0)
            AppearanceSettings(model: app.model).tabItem { Label(tr("Drawing", "Dessin", "Dibujo"), systemImage: "paintbrush.pointed") }.tag(1)
            ToolbarSettings(model: app.model).tabItem { Label(tr("Toolbar", "Barre d'outils", "Barra"), systemImage: "wrench.and.screwdriver") }.tag(2)
            ApplicationSettings(app: app).tabItem { Label(tr("Application", "Application", "Aplicación"), systemImage: "gearshape") }.tag(3)
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 520)
    }
}

private struct ShortcutSettings: View {
    let app: AppController

    var body: some View {
        Form {
            Section {
                global(.toggle, tr("Draw or use the pointer", "Dessiner ou utiliser le pointeur", "Dibujar o usar el puntero"))
                global(.screenshot, tr("Capture the screen", "Capturer l'écran", "Capturar la pantalla"))
                global(.zoom, tr("Zoom", "Zoomer", "Zoom"))
                global(.spotlight, tr("Spotlight around the pointer", "Projecteur autour du pointeur", "Foco alrededor del puntero"))
            } header: {
                Text(tr("In every app", "Dans toutes les apps", "En todas las apps"))
            }
            Section(tr("While drawing", "Pendant le dessin", "Mientras dibuja")) {
                row(\.toolbarShortcut, tr("Show or hide the toolbar", "Afficher ou masquer la barre d'outils", "Mostrar u ocultar la barra de herramientas"))
                row(\.boardShortcut, tr("Show or hide the whiteboard", "Afficher ou masquer le tableau blanc", "Mostrar u ocultar la pizarra"))
                row(\.clearShortcut, tr("Clear everything", "Tout effacer", "Borrar todo"))
                fixed(tr("Tools", "Outils", "Herramientas"), "B P A R D O S T H L E, 1–9")
                fixed(tr("Numbered stamps: 1, 2, 3…", "Pastilles numérotées : 1, 2, 3…", "Sellos numerados: 1, 2, 3…"), "N")
                fixed(tr("Thinner, thicker", "Plus fin, plus épais", "Más fino, más grueso"), tr("[ and ]", "les 2 touches à droite de P", "las 2 teclas a la derecha de P"))
                fixed(tr("Swap color", "Changer de couleur", "Cambiar de color"), "X")
                fixed(tr("Straight line, regular shape", "Trait droit, forme régulière", "Línea recta, forma regular"), "⇧")
                fixed(tr("Hold fading ink", "Retenir l'encre éphémère", "Retener la tinta efímera"), tr("Space", "Espace", "Espacio"))
                fixed(tr("Select several drawings", "Sélectionner plusieurs dessins", "Seleccionar varios dibujos"), tr("⌘ drag, ⇧ click, ⌘A", "⌘ glisser, ⇧ clic, ⌘A", "⌘ arrastrar, ⇧ clic, ⌘A"))
                fixed(tr("Paste a picture or some text", "Coller une image ou du texte", "Pegar una imagen o un texto"), "⌘V")
                fixed(tr("Whiteboard pages", "Pages du tableau blanc", "Páginas de la pizarra"), "⇞, ⇟")
                fixed(tr("Undo, redo", "Annuler, rétablir", "Deshacer, rehacer"), "⌘Z, ⇧⌘Z")
                fixed(tr("Leave drawing", "Quitter le dessin", "Salir del dibujo"), tr("Esc twice", "Échap deux fois", "Esc dos veces"))
            }
        }
    }

    private func row(_ shortcut: WritableKeyPath<Preferences, Shortcut?>, _ title: String) -> some View {
        @Bindable var model = app.model
        return ShortcutRow(app: app, title: title, shortcut: Binding { model.prefs[keyPath: shortcut] } set: { model.prefs[keyPath: shortcut] = $0 }, others: model.prefs.otherShortcuts(than: shortcut))
    }

    @ViewBuilder private func global(_ action: GlobalAction, _ title: String) -> some View {
        row(action.shortcut, title)
        if app.model.refusedHotKeys.contains(action) {
            Label(tr("macOS already uses this shortcut. Choose another one.", "macOS utilise déjà ce raccourci. Choisissez-en un autre.", "macOS ya usa este atajo. Elija otro."), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    private func fixed(_ title: String, _ keys: String) -> some View {
        LabeledContent(title) { Text(keys).foregroundStyle(.secondary) }
    }
}

private struct ShortcutRow: View {
    let app: AppController
    let title: String
    @Binding var shortcut: Shortcut?
    let others: [Shortcut?]
    @State private var problem: Shortcut.Problem?

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                ShortcutRecorder(app: app, shortcut: shortcut) { new in
                    problem = new.problem(others: others)
                    if problem == nil { shortcut = new }
                }
                .frame(width: 120, height: 24)
                Button { shortcut = nil; problem = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).disabled(shortcut == nil)
                    .accessibilityLabel(tr("Remove the shortcut", "Supprimer le raccourci", "Eliminar el atajo"))
            }
        } label: {
            Text(title)
            if let problem {
                Text(message(problem)).foregroundStyle(.red)
            }
        }
    }

    private func message(_ p: Shortcut.Problem) -> String {
        switch p {
        case .needsModifier: tr("Add ⌘, ⌥ or ⌃", "Ajoutez ⌘, ⌥ ou ⌃", "Añada ⌘, ⌥ o ⌃")
        case .reserved: tr("Already used by Gribouy", "Déjà utilisé par Gribouy", "Ya lo usa Gribouy")
        case .alreadyUsed: tr("Already used by another action", "Déjà utilisé par une autre action", "Ya lo usa otra acción")
        }
    }
}

/// Click, then press the new shortcut.
private struct ShortcutRecorder: NSViewRepresentable {
    let app: AppController
    let shortcut: Shortcut?
    let onRecord: (Shortcut) -> Void

    final class Field: NSButton {
        var onRecord: (Shortcut) -> Void = { _ in }
        var onRecording: (Bool) -> Void = { _ in }
        var shortcut: Shortcut? { didSet { refresh() } }
        private var isRecording = false { didSet { if isRecording != oldValue { onRecording(isRecording); refresh() } } }

        override var acceptsFirstResponder: Bool { true }
        func refresh() { title = isRecording ? tr("Press keys…", "Tapez les touches…", "Pulse las teclas…") : shortcut?.label ?? tr("None", "Aucun", "Ninguno") }
        @objc func start() { window?.makeFirstResponder(self); isRecording = true }
        override func resignFirstResponder() -> Bool { isRecording = false; return super.resignFirstResponder() }
        override func viewWillMove(toWindow newWindow: NSWindow?) { if newWindow == nil { isRecording = false } }

        override func performKeyEquivalent(with event: NSEvent) -> Bool { isRecording ? record(event) : super.performKeyEquivalent(with: event) }
        override func keyDown(with event: NSEvent) { if !isRecording || !record(event) { super.keyDown(with: event) } }

        private func record(_ event: NSEvent) -> Bool {
            guard event.type == .keyDown else { return false }
            let key = Keyboard.key(for: event)
            isRecording = false
            if key != Key.escape, key.count == 1 { onRecord(Shortcut(key, Keyboard.modifiers(event.modifierFlags))) }
            return true
        }
    }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.bezelStyle = .push
        field.target = field
        field.action = #selector(Field.start)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        field.onRecord = onRecord
        field.onRecording = { [weak app] in app?.suspendHotKeys($0) }
        field.shortcut = shortcut
    }
}

private struct AppearanceSettings: View {
    @Bindable var model: Model

    var body: some View {
        Form {
            Section(tr("Colors", "Couleurs", "Colores")) {
                HStack {
                    ForEach(1..<Palette.count, id: \.self) { i in
                        ColorPicker(Names.color(i), selection: color(i), supportsOpacity: false).labelsHidden()
                    }
                    Spacer()
                    Button(tr("Default colors", "Couleurs d'origine", "Colores originales")) { model.prefs.palette = Palette.defaults }.disabled(model.prefs.palette == Palette.defaults)
                }
                LabeledContent(tr("Swapped with X", "Échangées avec X", "Se intercambian con X")) {
                    swapPicker(0)
                    swapPicker(1)
                }
            }
            Section(tr("Strokes", "Traits", "Trazos")) {
                Toggle(tr("Smooth strokes", "Lisser les traits", "Suavizar los trazos"), isOn: $model.prefs.smoothing)
                duration(tr("Fade pen: delay", "Stylo éphémère : délai", "Tinta efímera: espera"), $model.prefs.fadeDelay, Preferences.fadeDelayRange)
                duration(tr("Fade pen: fading", "Stylo éphémère : disparition", "Tinta efímera: desaparición"), $model.prefs.fadeDuration, Preferences.fadeDurationRange)
                duration(tr("Laser: duration", "Laser : durée", "Láser: duración"), $model.prefs.laserDuration, Preferences.laserRange)
            }
            Section(tr("Screen", "Écran", "Pantalla")) {
                Toggle(tr("Show a border while drawing", "Afficher un cadre pendant le dessin", "Mostrar un marco al dibujar"), isOn: $model.prefs.showsBorder)
                Picker(tr("Pointer", "Pointeur", "Puntero"), selection: $model.prefs.cursor) { ForEach(CursorStyle.allCases, id: \.self) { Text(Names.cursor($0)) } }
                Toggle(tr("Clear drawings when leaving", "Effacer les dessins en quittant", "Borrar los dibujos al salir"), isOn: $model.prefs.clearsOnHide)
            }
        }
    }

    private func color(_ i: Int) -> Binding<CGColor> {
        Binding {
            model.palette.color(i).cgColor()
        } set: { new in
            guard let c = NSColor(cgColor: new)?.usingColorSpace(.sRGB) else { return }
            model.prefs.palette[i - 1] = RGB(c.redComponent, c.greenComponent, c.blueComponent).hex
        }
    }

    private func swapPicker(_ slot: Int) -> some View {
        Menu { ForEach(0..<Palette.count, id: \.self) { i in Button(Names.color(i)) { model.prefs.swapColors[slot] = i } } } label: { Text(Names.color(model.prefs.swapColors[slot])) }
            .fixedSize()
    }

    private func duration(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: range).frame(width: 170)
            Text(String(format: "%.1f s", locale: .current, value.wrappedValue)).monospacedDigit().frame(width: 46, alignment: .trailing)
        }
    }
}

private struct ToolbarSettings: View {
    @Bindable var model: Model

    var body: some View {
        Form {
            Section {
                Picker(tr("Orientation", "Orientation", "Orientación"), selection: $model.prefs.toolbarOrientation) {
                    Text(tr("Horizontal", "Horizontale", "Horizontal")).tag(ToolbarOrientation.horizontal)
                    Text(tr("Vertical", "Verticale", "Vertical")).tag(ToolbarOrientation.vertical)
                }
                Toggle(tr("Hide the drawing button in pointer mode", "Masquer le bouton de dessin en mode pointeur", "Ocultar el botón de dibujo en modo puntero"), isOn: $model.prefs.hidesPointerButton)
            }
            Section {
                ForEach(Tool.allCases, id: \.self) { tool in
                    Toggle(isOn: visible(tool)) { Label(tool.title, systemImage: tool.symbol) }
                }
                Toggle(isOn: $model.prefs.showsClearButton) { Label(tr("Clear", "Tout effacer", "Borrar todo"), systemImage: "trash") }
            } header: {
                Text(tr("Visible tools", "Outils visibles", "Herramientas visibles"))
            } footer: {
                Text(tr("At least three groups of tools stay visible.", "Au moins trois groupes d'outils restent visibles.", "Siempre quedan visibles al menos tres grupos de herramientas.")).foregroundStyle(.secondary)
            }
        }
    }

    private func visible(_ tool: Tool) -> Binding<Bool> {
        Binding { model.prefs.visibleTools.contains(tool) } set: { on in
            var p = model.prefs
            if p.setVisible(on, tools: [tool]) {
                if !p.visibleTools.contains(p.tool) { p.tool = p.visibleTools[0] }
                model.prefs = p
            } else {
                NSSound.beep()
            }
        }
    }
}

private struct ApplicationSettings: View {
    let app: AppController
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @State private var isConfirmingReset = false
    @State private var screens = NSScreen.screens.map { ($0.uuid, $0.localizedName) }

    var body: some View {
        @Bindable var model = app.model
        Form {
            Section {
                Toggle(tr("Open at login", "Ouvrir à l'ouverture de session", "Abrir al iniciar sesión"), isOn: Binding(get: { opensAtLogin }, set: { setLogin($0) }))
                if let loginProblem { Text(loginProblem).foregroundStyle(.red) }
                Toggle(tr("Start in the background", "Démarrer en arrière-plan", "Iniciar en segundo plano"), isOn: $model.prefs.startsHidden)
                Toggle(tr("Always-on: keep drawings visible in pointer mode", "Toujours visible : garder les dessins en mode pointeur", "Siempre visible: mantener los dibujos en modo puntero"), isOn: $model.prefs.alwaysOn)
                Picker(tr("Draw on", "Dessiner sur", "Dibujar en"), selection: Binding { model.prefs.lockedDisplay } set: { id in
                    model.prefs.lockedDisplayName = screens.first { $0.0 == id }?.1 ?? ""
                    model.prefs.lockedDisplay = id
                }) {
                    Text(tr("The screen with the pointer", "L'écran où est le pointeur", "La pantalla donde está el puntero")).tag("")
                    ForEach(screens, id: \.0) { Text($0.1).tag($0.0) }
                    if !model.prefs.lockedDisplay.isEmpty, !screens.contains(where: { $0.0 == model.prefs.lockedDisplay }) {
                        Text(model.prefs.lockedDisplayName + tr(" (disconnected)", " (débranché)", " (desconectada)")).tag(model.prefs.lockedDisplay)
                    }
                }
            }
            Section(tr("Screenshots", "Captures d'écran", "Capturas de pantalla")) {
                Picker(tr("After a capture", "Après une capture", "Tras una captura"), selection: $model.prefs.captureOutput) {
                    Text(tr("Save and copy", "Enregistrer et copier", "Guardar y copiar")).tag(CaptureOutput.both)
                    Text(tr("Copy only", "Copier seulement", "Solo copiar")).tag(CaptureOutput.copy)
                    Text(tr("Save only", "Enregistrer seulement", "Solo guardar")).tag(CaptureOutput.save)
                }
                LabeledContent(app.screenshotFolder.path(percentEncoded: false)) {
                    Button(tr("Open", "Ouvrir", "Abrir")) { app.openScreenshotFolder() }
                    Button(tr("Choose…", "Choisir…", "Elegir…")) { app.chooseScreenshotFolder() }
                    if !model.prefs.screenshotFolder.isEmpty { Button(tr("Default", "Par défaut", "Por omisión")) { model.prefs.screenshotFolder = "" } }
                }
            }
            Section {
                Toggle(tr("Look for a new version every day", "Rechercher une nouvelle version chaque jour", "Buscar una versión nueva cada día"), isOn: $model.prefs.checksForUpdates)
            } footer: {
                Text(tr("Asks GitHub for the latest version number, and nothing else.", "Demande à GitHub le numéro de la dernière version, et rien d'autre.", "Solo pide a GitHub el número de la última versión.")).foregroundStyle(.secondary)
            }
            Section {
                Button(tr("Reset all settings…", "Réinitialiser tous les réglages…", "Restablecer todos los ajustes…")) { isConfirmingReset = true }
                    .confirmationDialog(tr("Reset all settings?", "Réinitialiser tous les réglages ?", "¿Restablecer todos los ajustes?"), isPresented: $isConfirmingReset) {
                        Button(tr("Reset", "Réinitialiser", "Restablecer"), role: .destructive) { app.resetPreferences() }
                    }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens.map { ($0.uuid, $0.localizedName) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginProblem = nil
        } catch {
            loginProblem = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
