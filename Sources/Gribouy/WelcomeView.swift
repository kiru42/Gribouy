import SwiftUI

/// Shown over the screen the first time the app opens: drawing mode takes every click, so the way out comes first.
struct WelcomeView: View {
    let app: AppController

    var body: some View {
        // Not shown when another app already has the shortcut.
        let shortcut = app.model.refusedHotKeys.contains(.toggle) ? nil : app.model.prefs.toggleShortcut?.label
        VStack(spacing: 20) {
            VStack(spacing: 10) {
                Image(nsImage: NSImage(named: "Logo") ?? NSImage()).resizable().frame(width: 72, height: 72).accessibilityHidden(true)
                Text(tr("Welcome to Gribouy", "Bienvenue dans Gribouy", "Le damos la bienvenida a Gribouy")).font(.system(size: 22, weight: .bold))
            }
            VStack(alignment: .leading, spacing: 16) {
                row(PenIcon(), tr("Draw over any app", "Dessinez par-dessus tout", "Dibuje sobre cualquier app"),
                    Text(tr("Pick a tool in the toolbar, then draw on the screen.", "Choisissez un outil dans la barre, puis tracez sur l'écran.", "Elija una herramienta en la barra y dibuje en la pantalla.")))
                row(Image(systemName: "cursorarrow"), tr("Get the pointer back", "Reprenez le pointeur", "Recupere el puntero"),
                    Text(shortcut.map { tr("Press Esc twice, right-click, or press \($0). The same shortcut starts drawing again.",
                                           "Échap deux fois, clic droit ou \($0). Le même raccourci relance le dessin.",
                                           "Pulse Esc dos veces, haga clic derecho o pulse \($0). El mismo atajo vuelve a activar el dibujo.") }
                         ?? tr("Press Esc twice or right-click.", "Échap deux fois ou clic droit.", "Pulse Esc dos veces o haga clic derecho.")))
                row(Image(nsImage: NSImage(named: "trayIconTemplate") ?? NSImage()).renderingMode(.template).resizable().frame(width: 20, height: 20), tr("Find Gribouy in the menu bar", "Retrouvez Gribouy dans la barre des menus", "Encuentre Gribouy en la barra de menús"),
                    Text(tr("Settings, zoom, screenshots and Quit are there.", "Réglages, zoom, capture et Quitter sont là.", "Ahí están los ajustes, el zoom, las capturas y Salir.")))
            }
            Button { app.closeWelcome() } label: {
                Text(tr("Start drawing", "Commencer à dessiner", "Empezar a dibujar")).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 38)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .frame(width: 400)
        .toolbarSurface(22)
    }

    private func row(_ icon: some View, _ title: String, _ detail: Text) -> some View {
        HStack(alignment: .top, spacing: 14) {
            icon.font(.system(size: 18, weight: .medium)).foregroundStyle(Color.accentColor).frame(width: 26, height: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                detail.font(.system(size: 13)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
