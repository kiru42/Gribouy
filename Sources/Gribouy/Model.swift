import GribouyCore
import Foundation
import Observation

enum Slide { case main, brushes, shapes, colors, widths }

struct ToastMessage: Equatable {
    let id = UUID()
    var text: String
    var button: String?
}

/// What the SwiftUI views show.
@Observable final class Model {
    var prefs: Preferences { didSet { if prefs != oldValue { onPreferencesChanged(oldValue) } } }
    /// The menu open next to the toolbar; `.main` when none is.
    var slide: Slide = .main { didSet { if slide != oldValue { onSlideChanged() } } }
    var menuOpensBefore = false
    var canUndo = false
    /// nil: hidden. Letters and numbers alternate each time ⌘ is held.
    var hintsShowLetters: Bool?
    var selection: [Figure] = []
    var isBoardPanelOpen = false
    var isBoardResizing = false
    var boardPages = BoardPages()
    var isPageBlank = true
    var isZooming = false
    var isSpotlightOn = false
    var isWelcomeOpen = false
    var newVersion: Version?
    /// The shortcuts that macOS keeps for itself.
    var refusedHotKeys: Set<GlobalAction> = []

    @ObservationIgnored var onPreferencesChanged: (Preferences) -> Void = { _ in }
    @ObservationIgnored var onSlideChanged: () -> Void = {}
    /// No settings were ever saved on this Mac.
    @ObservationIgnored let isFirstLaunch: Bool
    @ObservationIgnored private var saveTimer: Timer?
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "preferences"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let data = defaults.data(forKey: Self.key)
        isFirstLaunch = data == nil
        prefs = data.flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
        // A tool can have been hidden while it was selected.
        if !prefs.visibleTools.contains(prefs.tool) { prefs.tool = prefs.visibleTools[0] }
    }

    func saveSoon() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    func save() {
        saveTimer?.invalidate()
        saveTimer = nil
        if let data = try? JSONEncoder().encode(prefs) { defaults.set(data, forKey: Self.key) }
    }

    var palette: Palette { Palette(hexColors: prefs.palette) }

    /// The number key of a toolbar item.
    /// How many entries the open menu has, and the toolbar item it belongs to.
    var openMenu: (item: Preferences.ToolbarItem, count: Int)? {
        switch slide {
        case .main: nil
        case .brushes: (.brushes, prefs.visibleBrushes.count)
        case .shapes: (.shapes, prefs.visibleShapes.count)
        case .colors: (.color, Palette.count)
        case .widths: (.width, WidthSpec.all.count)
        }
    }

    func number(of item: Preferences.ToolbarItem) -> Int? { prefs.toolbarItems.firstIndex(of: item).map { $0 + 1 } }
}
