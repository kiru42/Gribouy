import AppKit
import DrawPenCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let app: AppController

    var body: some View {
        TabView {
            ShortcutSettings(app: app).tabItem { Label(tr("Shortcuts", "Raccourcis"), systemImage: "keyboard") }
            AppearanceSettings(model: app.model).tabItem { Label(tr("Drawing", "Dessin"), systemImage: "paintbrush.pointed") }
            ToolbarSettings(model: app.model).tabItem { Label(tr("Toolbar", "Barre d'outils"), systemImage: "wrench.and.screwdriver") }
            ApplicationSettings(app: app).tabItem { Label(tr("Application", "Application"), systemImage: "gearshape") }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 520)
    }
}

private struct ShortcutSettings: View {
    let app: AppController

    var body: some View {
        @Bindable var model = app.model
        let p = model.prefs
        Form {
            Section {
                ShortcutRow(app: app, title: tr("Draw or use the pointer", "Dessiner ou utiliser le pointeur"), detail: tr("Works in every app", "Fonctionne dans toutes les apps"),
                            shortcut: $model.prefs.toggleShortcut, others: [p.toolbarShortcut, p.boardShortcut, p.clearShortcut])
                if model.isHotKeyRefused {
                    Label(tr("macOS refused this shortcut. Choose another one.", "macOS a refusé ce raccourci. Choisissez-en un autre."), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                ShortcutRow(app: app, title: tr("Show or hide the toolbar", "Afficher ou masquer la barre d'outils"), detail: nil, shortcut: $model.prefs.toolbarShortcut, others: [p.toggleShortcut, p.boardShortcut, p.clearShortcut])
                ShortcutRow(app: app, title: tr("Show or hide the whiteboard", "Afficher ou masquer le tableau blanc"), detail: nil, shortcut: $model.prefs.boardShortcut, others: [p.toggleShortcut, p.toolbarShortcut, p.clearShortcut])
                ShortcutRow(app: app, title: tr("Clear everything", "Tout effacer"), detail: nil, shortcut: $model.prefs.clearShortcut, others: [p.toggleShortcut, p.toolbarShortcut, p.boardShortcut])
            }
            Section(tr("While drawing", "Pendant le dessin")) {
                fixed(tr("Tools", "Outils"), "B P A R D O S T H L E, 1–9")
                fixed(tr("Thinner, thicker", "Plus fin, plus épais"), tr("[ and ]", "les 2 touches à droite de P"))
                fixed(tr("Swap color", "Changer de couleur"), "X")
                fixed(tr("Straight line, regular shape", "Trait droit, forme régulière"), "⇧")
                fixed(tr("Hold fading ink", "Retenir l'encre éphémère"), tr("Space", "Espace"))
                fixed(tr("Undo, redo", "Annuler, rétablir"), "⌘Z, ⇧⌘Z")
                fixed(tr("Capture the screen", "Capturer l'écran"), Shortcut.screenshot.label)
                fixed(tr("Zoom", "Zoom"), Shortcut.zoom.label)
                fixed(tr("Leave drawing", "Quitter le dessin"), tr("Esc twice", "Échap deux fois"))
            }
        }
    }

    private func fixed(_ title: String, _ keys: String) -> some View {
        LabeledContent(title) { Text(keys).foregroundStyle(.secondary) }
    }
}

private struct ShortcutRow: View {
    let app: AppController
    let title: String
    let detail: String?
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
                    .accessibilityLabel(tr("Remove the shortcut", "Supprimer le raccourci"))
            }
        } label: {
            Text(title)
            if let problem {
                Text(message(problem)).foregroundStyle(.red)
            } else if let detail {
                Text(detail)
            }
        }
    }

    private func message(_ p: Shortcut.Problem) -> String {
        switch p {
        case .needsModifier: tr("Add ⌘, ⌥ or ⌃", "Ajoutez ⌘, ⌥ ou ⌃")
        case .reserved: tr("Already used by DrawPen", "Déjà utilisé par DrawPen")
        case .alreadyUsed: tr("Already used by another action", "Déjà utilisé par une autre action")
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
        func refresh() { title = isRecording ? tr("Press keys…", "Tapez les touches…") : shortcut?.label ?? tr("None", "Aucun") }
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
        field.onRecording = { [weak app] in app?.suspendHotKey($0) }
        field.shortcut = shortcut
    }
}

private struct AppearanceSettings: View {
    @Bindable var model: Model

    var body: some View {
        Form {
            Section(tr("Colors", "Couleurs")) {
                HStack {
                    ForEach(1..<Palette.count, id: \.self) { i in
                        ColorPicker(Names.color(i), selection: color(i), supportsOpacity: false).labelsHidden()
                    }
                    Spacer()
                    Button(tr("Default colors", "Couleurs d'origine")) { model.prefs.palette = Palette.defaults }.disabled(model.prefs.palette == Palette.defaults)
                }
                LabeledContent(tr("Swapped with X", "Échangées avec X")) {
                    swapPicker(0)
                    swapPicker(1)
                }
            }
            Section(tr("Strokes", "Traits")) {
                Toggle(tr("Smooth strokes", "Lisser les traits"), isOn: $model.prefs.smoothing)
                duration(tr("Fade pen: delay", "Stylo éphémère : délai"), $model.prefs.fadeDelay, Preferences.fadeDelayRange)
                duration(tr("Fade pen: fading", "Stylo éphémère : disparition"), $model.prefs.fadeDuration, Preferences.fadeDurationRange)
                duration(tr("Laser: duration", "Laser : durée"), $model.prefs.laserDuration, Preferences.laserRange)
            }
            Section(tr("Screen", "Écran")) {
                Toggle(tr("Show a border while drawing", "Afficher un cadre pendant le dessin"), isOn: $model.prefs.showsBorder)
                Picker(tr("Pointer", "Pointeur"), selection: $model.prefs.cursor) { ForEach(CursorStyle.allCases, id: \.self) { Text(Names.cursor($0)) } }
                Toggle(tr("Clear drawings when leaving", "Effacer les dessins en quittant"), isOn: $model.prefs.clearsOnHide)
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
                Picker(tr("Orientation", "Orientation"), selection: $model.prefs.toolbarOrientation) {
                    Text(tr("Horizontal", "Horizontale")).tag(ToolbarOrientation.horizontal)
                    Text(tr("Vertical", "Verticale")).tag(ToolbarOrientation.vertical)
                }
                Toggle(tr("Hide the drawing button in pointer mode", "Masquer le bouton de dessin en mode pointeur"), isOn: $model.prefs.hidesPointerButton)
            }
            Section {
                ForEach(Tool.allCases, id: \.self) { tool in
                    Toggle(isOn: visible(tool)) { Label(tool.title, systemImage: tool.symbol) }
                }
                Toggle(isOn: $model.prefs.showsClearButton) { Label(tr("Clear", "Tout effacer"), systemImage: "trash") }
            } header: {
                Text(tr("Visible tools", "Outils visibles"))
            } footer: {
                Text(tr("At least three groups of tools stay visible.", "Au moins trois groupes d'outils restent visibles.")).foregroundStyle(.secondary)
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
                Toggle(tr("Open at login", "Ouvrir à l'ouverture de session"), isOn: Binding(get: { opensAtLogin }, set: { setLogin($0) }))
                if let loginProblem { Text(loginProblem).foregroundStyle(.red) }
                Toggle(tr("Start in the background", "Démarrer en arrière-plan"), isOn: $model.prefs.startsHidden)
                Toggle(tr("Always-on: keep drawings visible in pointer mode", "Toujours visible : garder les dessins en mode pointeur"), isOn: $model.prefs.alwaysOn)
                Picker(tr("Draw on", "Dessiner sur"), selection: Binding { model.prefs.lockedDisplay } set: { id in
                    model.prefs.lockedDisplayName = screens.first { $0.0 == id }?.1 ?? ""
                    model.prefs.lockedDisplay = id
                }) {
                    Text(tr("The screen with the pointer", "L'écran où est le pointeur")).tag("")
                    ForEach(screens, id: \.0) { Text($0.1).tag($0.0) }
                    if !model.prefs.lockedDisplay.isEmpty, !screens.contains(where: { $0.0 == model.prefs.lockedDisplay }) {
                        Text(model.prefs.lockedDisplayName + tr(" (disconnected)", " (débranché)")).tag(model.prefs.lockedDisplay)
                    }
                }
            }
            Section(tr("Screenshots", "Captures d'écran")) {
                LabeledContent(app.screenshotFolder.path(percentEncoded: false)) {
                    Button(tr("Open", "Ouvrir")) { app.openScreenshotFolder() }
                    Button(tr("Choose…", "Choisir…")) { app.chooseScreenshotFolder() }
                    if !model.prefs.screenshotFolder.isEmpty { Button(tr("Default", "Par défaut")) { model.prefs.screenshotFolder = "" } }
                }
            }
            Section {
                Button(tr("Reset all settings…", "Réinitialiser tous les réglages…")) { isConfirmingReset = true }
                    .confirmationDialog(tr("Reset all settings?", "Réinitialiser tous les réglages ?"), isPresented: $isConfirmingReset) {
                        Button(tr("Reset", "Réinitialiser"), role: .destructive) { app.resetPreferences() }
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
