import AppKit
import GribouyCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let app: AppController
    private var statusItem: NSStatusItem?

    override init() {
        #if DEBUG
        app = AppController(model: SelfTest.isRequested ? SelfTest.model : Model(), store: SelfTest.isRequested ? SelfTest.store : .standard)
        #else
        app = AppController(model: Model())
        #endif
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if SelfTest.drawsWindows { SelfTest(app: app).drawWindows(); return }
        let isTesting = SelfTest.isRequested
        #else
        let isTesting = false
        #endif
        if !isTesting, let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            // A second copy hands over to the first one.
            if let url = other.bundleURL { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
            exit(0)
        }
        if let font = Bundle.main.url(forResource: "Excalifont-Regular", withExtension: "woff2") { TextFont.register(font) }
        NSApp.mainMenu = makeMainMenu()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(named: "trayIconTemplate") ?? NSImage(systemSymbolName: "pencil.tip", accessibilityDescription: nil)
        icon?.size = CGSize(width: 16, height: 16)
        icon?.isTemplate = true
        item.button?.image = icon
        item.button?.setAccessibilityLabel("Gribouy")
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item

        app.start()
        #if DEBUG
        if SelfTest.isRequested { SelfTest(app: app).run(); return }
        #endif
        app.begin()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        app.setDrawing(true)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { app.willQuit() }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: Menus

    func menuNeedsUpdate(_ menu: NSMenu) {
        let p = app.model.prefs
        menu.removeAllItems()
        add(menu, app.isDrawing ? tr("Use the Pointer", "Utiliser le pointeur", "Usar el puntero") : tr("Draw", "Dessiner", "Dibujar"), p.toggleShortcut) { $0.toggleDrawing() }
        menu.addItem(.separator())
        add(menu, p.showsToolbar ? tr("Hide Toolbar", "Masquer la barre d'outils", "Ocultar la barra de herramientas") : tr("Show Toolbar", "Afficher la barre d'outils", "Mostrar la barra de herramientas"), p.toolbarShortcut) { $0.toggleToolbar() }
        add(menu, p.showsBoard ? tr("Hide Whiteboard", "Masquer le tableau blanc", "Ocultar la pizarra") : tr("Show Whiteboard", "Afficher le tableau blanc", "Mostrar la pizarra"), p.boardShortcut) { $0.toggleBoard() }
        add(menu, tr("Clear Everything", "Tout effacer", "Borrar todo"), p.clearShortcut) { $0.clear() }
        add(menu, tr("Keep Drawings Visible", "Garder les dessins visibles", "Mantener los dibujos visibles"), nil, isOn: p.alwaysOn) { $0.model.prefs.alwaysOn.toggle() }
        menu.addItem(.separator())
        add(menu, tr("Capture the Screen", "Capturer l'écran", "Capturar la pantalla"), p.screenshotShortcut) { $0.takeScreenshot() }
        add(menu, tr("Export the Drawings Alone", "Exporter le dessin seul", "Exportar solo el dibujo"), nil) { $0.exportDrawings() }
        menu.items.last?.isEnabled = app.hasDrawings
        add(menu, tr("Export the Whiteboard as a PDF", "Exporter le tableau blanc en PDF", "Exportar la pizarra en PDF"), nil) { $0.exportPages() }
        add(menu, app.model.isZooming ? tr("Leave Zoom", "Quitter le zoom", "Salir del zoom") : tr("Zoom", "Zoomer", "Zoom"), p.zoomShortcut) { $0.toggleZoom() }
        add(menu, tr("Spotlight", "Projecteur", "Foco"), p.spotlightShortcut, isOn: app.model.isSpotlightOn) { $0.toggleSpotlight() }
        menu.addItem(.separator())
        add(menu, tr("Settings…", "Réglages…", "Ajustes…"), .settings) { $0.openSettings() }
        let update = app.model.newVersion.map { tr("Download Gribouy \($0)…", "Télécharger Gribouy \($0)…", "Descargar Gribouy \($0)…") } ?? tr("Check for Updates…", "Rechercher les mises à jour…", "Buscar actualizaciones…")
        add(menu, update, nil) { $0.checkForUpdates() }
        add(menu, tr("About Gribouy", "À propos de Gribouy", "Acerca de Gribouy"), nil) { app in
            app.setDrawing(false)
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(nil)
        }
        add(menu, tr("Quit Gribouy", "Quitter Gribouy", "Salir de Gribouy"), Shortcut("Q", .command)) { $0.quit() }
    }

    private final class Action: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    private func add(_ menu: NSMenu, _ title: String, _ shortcut: Shortcut?, isOn: Bool = false, action: @escaping (AppController) -> Void) {
        let item = NSMenuItem(title: title, action: #selector(runItem), keyEquivalent: shortcut?.key.lowercased() ?? "")
        if let m = shortcut?.modifiers {
            var flags: NSEvent.ModifierFlags = []
            if m.contains(.command) { flags.insert(.command) }
            if m.contains(.shift) { flags.insert(.shift) }
            if m.contains(.option) { flags.insert(.option) }
            if m.contains(.control) { flags.insert(.control) }
            item.keyEquivalentModifierMask = flags
        }
        item.state = isOn ? .on : .off
        item.target = self
        item.representedObject = Action { [app] in action(app) }
        menu.addItem(item)
    }

    @objc private func runItem(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? Action else { return }
        // Runs once the menu has closed and given the keyboard back.
        DispatchQueue.main.async { action.run() }
    }

    /// Never visible, but it makes ⌘C, ⌘V, ⌘W… work in the settings window.
    private func makeMainMenu() -> NSMenu {
        func submenu(_ title: String, _ items: [(String, Selector, String)]) -> NSMenuItem {
            let menu = NSMenu(title: title)
            for (title, action, key) in items { menu.addItem(withTitle: title, action: action, keyEquivalent: key) }
            let item = NSMenuItem()
            item.submenu = menu
            return item
        }
        let main = NSMenu()
        main.addItem(submenu("Gribouy", [(tr("Quit Gribouy", "Quitter Gribouy", "Salir de Gribouy"), #selector(NSApplication.terminate), "q")]))
        main.addItem(submenu(tr("Edit", "Édition", "Edición"), [
            (tr("Undo", "Annuler", "Deshacer"), Selector(("undo:")), "z"), (tr("Redo", "Rétablir", "Rehacer"), Selector(("redo:")), "Z"),
            (tr("Cut", "Couper", "Cortar"), #selector(NSText.cut), "x"), (tr("Copy", "Copier", "Copiar"), #selector(NSText.copy), "c"),
            (tr("Paste", "Coller", "Pegar"), #selector(NSText.paste), "v"), (tr("Select All", "Tout sélectionner", "Seleccionar todo"), #selector(NSText.selectAll), "a"),
        ]))
        main.addItem(submenu(tr("Window", "Fenêtre", "Ventana"), [(tr("Close", "Fermer", "Cerrar"), #selector(NSWindow.performClose), "w")]))
        return main
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let delegate = AppDelegate()
application.delegate = delegate
application.run()
