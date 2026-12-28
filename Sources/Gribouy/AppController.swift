import AppKit
import Carbon.HIToolbox
import GribouyCore
import QuartzCore
import SwiftUI

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class DecorationView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Connects the drawing engine, the windows, the keyboard and the settings.
final class AppController: NSObject, CanvasDelegate {
    enum Zoom { case off, capturing, following, drawing }

    let model: Model
    let engine = DrawingEngine()
    private let renderer = Renderer()

    private(set) var isDrawing = false
    private(set) var zoom = Zoom.off
    let panel = OverlayPanel()
    let canvas = CanvasView(frame: .zero)
    private let root = FlippedView()
    private let zoomView = DecorationView()
    private let border = DecorationView()
    let spotlight = SpotlightView(frame: .zero)
    private let board = BoardView(frame: .zero)
    private let boardFrame = BoardFrameView()
    private(set) var toolbarHost: ControlHost!
    private var figureBarHost: ControlHost!
    private var boardPanelHost: ControlHost!
    private(set) var welcomeHost: ControlHost!
    private var pointerPanel: PointerPanel!
    private let toast = ToastPanel()
    let areaPicker = AreaPicker()
    private(set) var editor: TextEditor?

    private var hotKeys: HotKeys!
    private var displayLink: CADisplayLink?
    private var monitor: Any?
    private var screen: NSScreen = NSScreen.main ?? NSScreen.screens.first ?? NSScreen()
    private var documents: [String: DrawingDocument] = [:]
    private var documentDisplay = ""
    /// Whose drawings the engine has: those over the apps, or one page of the whiteboard.
    private var documentKey = ""
    private var pages: [String: BoardPages] = [:]
    private var stashedDocument: DrawingDocument?
    private let store: DrawingStore
    /// What the store has under each name.
    private var savedFigures: [String: [Figure]] = [:]
    private var saveTimer: Timer?
    private var updateTimer: Timer?
    private var zoomIndex = Constants.initialZoomIndex
    private var zoomFocus = CGPoint.zero
    private var wasDrawingBeforeZoom = true
    private var wasDrawingBeforeSpotlight = true
    private var lastZoomStep: TimeInterval = 0
    private var isCapturing = false

    private var pointerShape = PointerShape.crosshair
    private var showsCursorIcon = true
    private var cursorTimer: Timer?
    private var hintTimer: Timer?
    private var nextHintShowsLetters = true
    private var lastEscape: TimeInterval = 0
    /// Replaced while testing, to leave what the user copied alone.
    var pasteboard = NSPasteboard.general
    private var copyCount = 0
    private var toolBeforeErasing: Tool?
    private var toolbarDrag: (mouse: CGPoint, origin: CGPoint)?
    private var settingsWindow: NSWindow?
    private var appBeforeSettings: NSRunningApplication?

    init(model: Model, store: DrawingStore = .standard) { (self.model, self.store) = (model, store) }

    // MARK: Start

    func start() {
        toolbarHost = ControlHost(ToolbarView(app: self))
        figureBarHost = ControlHost(FigureBar(app: self))
        boardPanelHost = ControlHost(BoardPanel(app: self))
        welcomeHost = ControlHost(WelcomeView(app: self))
        welcomeHost.isHidden = true
        pointerPanel = PointerPanel(app: self)
        canvas.delegate = self

        zoomView.wantsLayer = true
        zoomView.layerContentsRedrawPolicy = .never
        border.wantsLayer = true
        border.layer?.borderWidth = 3
        border.layer?.borderColor = CGColor(srgbRed: 0.698, green: 0.949, blue: 0.733, alpha: 1)
        for view in [zoomView, border, canvas, spotlight] { view.autoresizingMask = [.width, .height] }
        // The figure bar and the toolbar come last so that they are always reachable.
        for view in [zoomView, board, canvas, spotlight, border, boardFrame, boardPanelHost, figureBarHost, toolbarHost, welcomeHost] as [NSView] { root.addSubview(view) }
        panel.contentView = root
        zoomView.isHidden = true
        spotlight.isHidden = true
        boardFrame.isHidden = true
        boardFrame.onChange = { [weak self] frame in
            guard let self else { return }
            var p = model.prefs
            BoardLayout.store(frame, in: usableArea, to: &p)
            model.prefs = p
        }
        boardFrame.onDone = { [weak self] in self?.setBoardResizing(false) }

        engine.onFiguresChanged = { [weak self] in
            self?.canvas.figures.invalidate($0)
            self?.saveDrawingsSoon()
        }
        engine.onOverlayChanged = { [weak self] in self?.canvas.overlay.invalidate($0) }
        engine.onSelectionChanged = { [weak self] in self?.engineChanged() }
        canvas.figures.paint = { [weak self] in self?.paintFigures($0, $1) }
        canvas.overlay.paint = { [weak self] in self?.paintOverlay($0, $1) }

        model.onSlideChanged = { [weak self] in self?.layoutControls() }
        model.onPreferencesChanged = { [weak self] in self?.preferencesChanged(from: $0) }
        hotKeys = HotKeys { [weak self] in self?.hotKeyPressed($0) }
        registerHotKeys()
        applyPreferences()

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, event.window === panel || (event.window == nil && NSApp.keyWindow === panel) else { return event }
            return handle(event) ? nil : event
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(panelLostKeyboard), name: NSWindow.didResignKeyNotification, object: panel)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(keyboardLayoutChanged),
                                                            name: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, suspensionBehavior: .deliverImmediately)
    }

    /// The first thing on screen when the app opens.
    func begin() {
        model.isWelcomeOpen = model.isFirstLaunch
        if model.prefs.startsHidden { updatePointerMode() } else { setDrawing(true) }
        checkForUpdatesIfDue()
        // The app can stay open for weeks.
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForUpdatesIfDue() }
        }
        updateTimer?.tolerance = 600
    }

    // MARK: Updates

    private func checkForUpdatesIfDue() {
        let since = Date().timeIntervalSince1970 - model.prefs.lastUpdateCheck
        guard model.prefs.checksForUpdates, model.newVersion == nil, since < 0 || since > Updates.interval else { return }
        // Even if it fails: no network is no reason to try every hour.
        model.prefs.lastUpdateCheck = Date().timeIntervalSince1970
        Task {
            guard let latest = try? await Updates.latest(), latest > Updates.current else { return }
            model.newVersion = latest
            let text = tr("Gribouy \(latest) is available", "Gribouy \(latest) est disponible", "Gribouy \(latest) está disponible")
            toast.show(text, button: tr("Download", "Télécharger", "Descargar"), on: isDrawing ? screen : preferredScreen()) { self.downloadUpdate() }
        }
    }

    /// Asked from the menu: always answers.
    func checkForUpdates() {
        if model.newVersion != nil { downloadUpdate(); return }
        setDrawing(false)
        Task {
            let alert = NSAlert()
            do {
                let latest = try await Updates.latest(), current = Updates.current
                if latest > current {
                    model.newVersion = latest
                    alert.messageText = tr("Gribouy \(latest) is available", "Gribouy \(latest) est disponible", "Gribouy \(latest) está disponible")
                    alert.informativeText = tr("You have version \(current).", "Vous avez la version \(current).", "Tiene la versión \(current).")
                    alert.addButton(withTitle: tr("Download", "Télécharger", "Descargar"))
                    alert.addButton(withTitle: tr("Later", "Plus tard", "Más tarde"))
                } else {
                    alert.messageText = tr("Gribouy is up to date", "Gribouy est à jour", "Gribouy está actualizado")
                    alert.informativeText = tr("Version \(current) is the latest one.", "La version \(current) est la plus récente.", "La versión \(current) es la más reciente.")
                }
            } catch {
                alert.messageText = tr("Could not check for updates", "Impossible de rechercher les mises à jour", "No se han podido buscar actualizaciones")
                alert.informativeText = error.localizedDescription
            }
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn, model.newVersion != nil { downloadUpdate() }
        }
    }

    private func downloadUpdate() {
        setDrawing(false)
        NSWorkspace.shared.open(Updates.downloadPage)
    }

    func closeWelcome() {
        guard model.isWelcomeOpen else { return }
        model.isWelcomeOpen = false
        // The settings now exist: the next launch is not the first one.
        model.save()
        layoutControls()
        updateCursor()
    }

    func quit() { NSApp.terminate(nil) }

    /// Also called when the Mac restarts.
    func willQuit() {
        commitText()
        model.save()
        saveDrawings()
        store.removeUnusedImages()
        store.finish()
    }

    // MARK: Saved drawings

    private func saveDrawingsSoon() {
        guard saveTimer == nil else { return }
        saveTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.saveTimer = nil
                // Not in the middle of a stroke.
                if self.engine.isBusy { self.saveDrawingsSoon() } else { self.saveDrawings() }
            }
        }
    }

    func saveDrawings() {
        saveTimer?.invalidate()
        saveTimer = nil
        if model.prefs.clearsOnHide {
            savedFigures = [:]
            store.removeAll()
            return
        }
        var current = documents.mapValues(\.figures)
        // While zooming, the engine holds the drawings made on the zoomed picture.
        if !documentKey.isEmpty { current[documentKey] = stashedDocument?.figures ?? engine.figures }
        for (key, figures) in current where figures != savedFigures[key] ?? [] {
            store.save(figures, display: key)
            savedFigures[key] = figures
        }
    }

    private func savedDocument(_ key: String) -> DrawingDocument {
        guard !model.prefs.clearsOnHide else { return DrawingDocument() }
        let figures = store.load(display: key)
        savedFigures[key] = figures
        return DrawingDocument(figures: figures)
    }

    // MARK: Preferences

    private func preferencesChanged(from old: Preferences) {
        let p = model.prefs
        if p.tool != old.tool || p.colorIndex != old.colorIndex || p.widthIndex != old.widthIndex { commitText() }
        if GlobalAction.allCases.contains(where: { p[keyPath: $0.shortcut] != old[keyPath: $0.shortcut] }) { registerHotKeys() }
        if p.showsBoard != old.showsBoard, !p.showsBoard { model.isBoardPanelOpen = false; model.isBoardResizing = false }
        applyPreferences()
        if p.palette != old.palette { redrawAll() }
        if p.showsBoard != old.showsBoard, !documentKey.isEmpty { showDrawings() }
        if p.lockedDisplay != old.lockedDisplay, isVisible { place(on: preferredScreen()) }
        if p.clearsOnHide != old.clearsOnHide { saveDrawings() }
        if p.checksForUpdates, !old.checksForUpdates { checkForUpdatesIfDue() }
        if p.alwaysOn != old.alwaysOn, !isDrawing { updatePointerMode() }
        if p.tool != old.tool || p.cursor != old.cursor || p.numbersStamps != old.numbersStamps { showCursorIcon() }
        model.saveSoon()
    }

    private func applyPreferences() {
        let p = model.prefs
        engine.select(tool: toolBeforeErasing == nil ? p.tool : .eraser)
        engine.colorIndex = p.colorIndex
        engine.widthIndex = p.widthIndex
        engine.stampMark = p.numbersStamps ? .number : p.stampMark
        engine.options.smoothing = p.smoothing
        engine.options.laserDuration = p.laserDuration
        engine.options.fadeDelay = p.fadeDelay
        engine.options.fadeDuration = p.fadeDuration
        renderer.palette = model.palette
        layoutControls()
        updateCursor()
    }

    func resetPreferences() {
        var p = Preferences()
        p.showsToolbar = true
        model.prefs = p
    }

    private func registerHotKeys() {
        model.refusedHotKeys = Set(GlobalAction.allCases.filter { !hotKeys.register(model.prefs[keyPath: $0.shortcut], for: $0) })
    }

    /// While a new shortcut is typed in the settings, the current ones must not fire.
    func suspendHotKeys(_ suspended: Bool) {
        if suspended { for action in GlobalAction.allCases { _ = hotKeys.register(nil, for: action) } } else { registerHotKeys() }
    }

    private func hotKeyPressed(_ action: GlobalAction) {
        if areaPicker.isPicking { areaPicker.cancel(); return }
        switch action {
        case .toggle: toggleDrawing()
        // Not in the middle of a stroke.
        case .screenshot: if !engine.isBusy { takeScreenshot() }
        case .zoom: if !engine.isBusy { toggleZoom() }
        case .spotlight: if !engine.isBusy { toggleSpotlight() }
        }
    }

    @objc private func keyboardLayoutChanged() {
        Keyboard.layoutChanged()
        registerHotKeys()
    }

    // MARK: Modes

    private var isVisible: Bool { isDrawing || model.prefs.alwaysOn }

    func toggleDrawing() { setDrawing(!isDrawing) }

    func setDrawing(_ on: Bool) {
        guard on != isDrawing else {
            if on { panel.makeKeyAndOrderFront(nil) }
            return
        }
        if on {
            isDrawing = true
            settingsWindow?.close()
            pointerPanel.hide()
            place(on: preferredScreen())
            panel.ignoresMouseEvents = false
            panel.takesKeyboard = true
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(canvas)
            NSEvent.isMouseCoalescingEnabled = false
            showCursorIcon()
            pointerIsAtMouse()
        } else {
            closeWelcome()
            finishGesture()
            exitZoom()
            exitSpotlight()
            setBoardResizing(false)
            model.isBoardPanelOpen = false
            model.slide = .main
            model.hintsShowLetters = nil
            engine.deselect()
            if model.prefs.clearsOnHide {
                _ = engine.exchangeDocument(DrawingDocument())
                (documents, pages) = ([:], [:])
                documentKey = ""
            }
            isDrawing = false
            NSEvent.isMouseCoalescingEnabled = true
            panel.takesKeyboard = false
            panel.orderOut(nil)
            updatePointerMode()
            NSCursor.arrow.set()
        }
        layoutControls()
        updateTicking()
    }

    /// In always-on mode drawings stay visible and clicks go to the apps below.
    func updatePointerMode() {
        guard !isDrawing else { return }
        if model.prefs.alwaysOn {
            if !panel.isVisible { place(on: documentDisplay.isEmpty ? preferredScreen() : screen) }
            panel.ignoresMouseEvents = true
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
        layoutControls()
    }

    private func finishGesture() {
        commitText()
        engine.cancelInteraction()
        restoreToolAfterErasing()
        engine.setFadePaused(false, time: CACurrentMediaTime())
        canvas.resetPointer()
        toolbarDrag = nil
    }

    @objc private func panelLostKeyboard() {
        engine.setFadePaused(false, time: CACurrentMediaTime())
        hintTimer?.invalidate()
        model.hintsShowLetters = nil
        updateTicking()
    }

    // MARK: Screens

    private func preferredScreen() -> NSScreen {
        let screens = NSScreen.screens
        if !model.prefs.lockedDisplay.isEmpty, let locked = screens.first(where: { $0.uuid == model.prefs.lockedDisplay }) { return locked }
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? screens.first ?? screen
    }

    private func place(on newScreen: NSScreen) {
        screen = newScreen
        let id = newScreen.uuid
        if id != documentDisplay || documentKey.isEmpty {
            finishGesture()
            exitZoom()
            documentDisplay = id
            showDrawings()
        }
        if panel.frame != newScreen.frame { panel.setFrame(newScreen.frame, display: true) }
        layoutControls()
        restartDisplayLink()
    }

    private var boardPages: BoardPages {
        get { pages[documentDisplay] ?? BoardPages(count: model.prefs.clearsOnHide ? 1 : store.pageCount(display: documentDisplay)) }
        set { pages[documentDisplay] = newValue }
    }

    /// Gives the engine the drawings that go with this screen, and with the whiteboard page if there is one.
    private func showDrawings() {
        finishGesture()
        exitZoom()
        let pages = boardPages
        boardPages = pages
        let key = model.prefs.showsBoard ? BoardPages.key(display: documentDisplay, page: pages.current) : documentDisplay
        if key != documentKey {
            let previous = engine.exchangeDocument(documents[key] ?? savedDocument(key))
            if !documentKey.isEmpty { documents[documentKey] = previous }
            documents[key] = nil
            documentKey = key
        }
        model.boardPages = pages
        engineChanged()
        updateCursor()
        // SwiftUI updates on the next pass; its size is only right after that.
        DispatchQueue.main.async { [weak self] in self?.layoutBoard() }
    }

    @objc private func screensChanged() {
        guard !NSScreen.screens.isEmpty else { return }
        areaPicker.cancel()
        exitZoom()
        if let same = NSScreen.screens.first(where: { $0.uuid == documentDisplay }) {
            if isVisible { place(on: same) } else { screen = same }
        } else if isVisible {
            place(on: preferredScreen())
        } else {
            screen = preferredScreen()
        }
    }

    // MARK: Layout

    /// The screen below the menu bar.
    private var usableArea: CGRect {
        let top = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        return CGRect(x: 0, y: top, width: screen.frame.width, height: max(0, screen.frame.height - top))
    }

    private var isFollowingZoom: Bool { zoom == .following }

    private func layoutControls() {
        guard toolbarHost != nil else { return }
        let p = model.prefs
        let layout = ToolbarLayout(preferences: p)
        let origin = layout.fit(CGPoint(x: p.toolbarX, y: p.toolbarY), in: usableArea)
        toolbarHost.isHidden = !isDrawing || !p.showsToolbar || isFollowingZoom || isCapturing
        let bar = layout.frame(headAt: origin)
        toolbarHost.frame = bar
        toolbarHost.solidAreas = nil
        if let menu = model.openMenu, let index = p.toolbarItems.firstIndex(of: menu.item) {
            let isBefore = layout.menuOpensBefore(bar, in: usableArea), isHorizontal = p.toolbarOrientation == .horizontal
            model.menuOpensBefore = isBefore
            let across = ToolbarLayout.menuGap + ToolbarLayout.thickness, length = ToolbarLayout.menuLength(menu.count)
            let offset = layout.menuOffset(index: index, count: menu.count, separatorsBefore: menu.item == .color || menu.item == .width ? 1 : 0)
            var frame = CGRect(x: bar.minX + offset, y: isBefore ? bar.minY - across : bar.maxY + ToolbarLayout.menuGap, width: length, height: ToolbarLayout.thickness)
            if !isHorizontal { frame = CGRect(x: isBefore ? bar.minX - across : bar.maxX + ToolbarLayout.menuGap, y: bar.minY + offset, width: ToolbarLayout.thickness, height: length) }
            let whole = bar.union(frame)
            toolbarHost.frame = whole
            // What is between the bar and its menu belongs to the canvas.
            toolbarHost.solidAreas = [bar, frame].map { $0.offsetBy(dx: -whole.minX, dy: -whole.minY) }
        }
        welcomeHost.isHidden = !isDrawing || !model.isWelcomeOpen || zoom != .off || isCapturing
        if !welcomeHost.isHidden {
            let size = welcomeHost.fittingSize, area = usableArea
            welcomeHost.frame = CGRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(), width: size.width, height: size.height)
        }
        border.isHidden = !isDrawing || !p.showsBorder || isFollowingZoom || isCapturing
        spotlight.isHidden = !isDrawing || !model.isSpotlightOn || isCapturing
        zoomView.isHidden = zoom != .following && zoom != .drawing

        if !isDrawing, p.alwaysOn, !p.hidesPointerButton, !isCapturing {
            // At the outer end of the toolbar, where the grip is.
            let size = PointerPanel.size
            let x = origin.x + (layout.isReversed ? layout.head.width - size.width : 0), y = origin.y + (layout.isReversed ? layout.head.height - size.height : 0)
            pointerPanel.show(at: CGPoint(x: screen.frame.minX + x, y: screen.frame.maxY - y - size.height))
        } else {
            pointerPanel.hide()
        }
        layoutBoard()
        layoutFigureBar()
    }

    func layoutBoard() {
        let p = model.prefs
        let isShown = p.showsBoard && zoom != .following && zoom != .drawing
        board.isHidden = !isShown
        boardFrame.isHidden = !isShown || !model.isBoardResizing || !isDrawing || isCapturing
        boardPanelHost.isHidden = !isShown || !isDrawing || isCapturing
        guard isShown else { return }
        let frame = BoardLayout.frame(p, in: usableArea).integral
        if board.frame != frame { board.frame = frame }
        board.update(p)
        boardFrame.frame = root.bounds
        boardFrame.area = usableArea
        boardFrame.board = frame
        let size = boardPanelHost.fittingSize
        boardPanelHost.frame = CGRect(x: frame.maxX - size.width - 14, y: frame.minY + 14, width: size.width, height: size.height)
    }

    func layoutFigureBar() {
        guard isDrawing, !isCapturing, editor == nil, !model.selection.isEmpty else {
            figureBarHost?.isHidden = true
            return
        }
        figureBarHost.isHidden = false
        // The submenu appears under the bar: keep room for it so that the bar never moves.
        let size = CGSize(width: figureBarHost.fittingSize.width, height: 84)
        figureBarHost.frame = CGRect(origin: FigureBarLayout.origin(for: engine.selectedBounds, bar: size, in: usableArea), size: size)
    }

    /// Call after every change made to the engine.
    func engineChanged() {
        let selection = engine.isBusy ? [] : engine.selectedFigures
        if model.selection != selection {
            model.selection = selection
            // SwiftUI updates on the next pass; its size is only right after that.
            DispatchQueue.main.async { [weak self] in self?.layoutFigureBar() }
        }
        if model.canUndo != engine.canUndo { model.canUndo = engine.canUndo }
        if model.isPageBlank != engine.figures.isEmpty { model.isPageBlank = engine.figures.isEmpty }
        layoutFigureBar()
        updateTicking()
        if renderer.cachedCount > engine.figures.count + 60 { renderer.trimCache(keeping: Set((engine.figures + engine.fadeFigures).map(\.id))) }
    }

    // MARK: Painting

    private func paintFigures(_ ctx: CGContext, _ dirty: CGRect) {
        let edited = engine.textDraft?.figureID
        for figure in engine.figures where figure.id != edited && figure.paintedBounds.intersects(dirty) {
            renderer.draw(figure, in: ctx, erased: engine.erasing.contains(figure.id))
        }
    }

    private func paintOverlay(_ ctx: CGContext, _ dirty: CGRect) {
        for figure in engine.fadeFigures where figure.paintedBounds.intersects(dirty) {
            renderer.draw(figure, in: ctx, alpha: engine.fadeAlpha, erased: engine.erasing.contains(figure.id))
        }
        if let draft = engine.draft { renderer.draw(draft, in: ctx) }
        if let trail = engine.eraserTrail { renderer.draw(eraserTrail: trail, in: ctx) }
        for laser in engine.lasers where laser.bounds.intersects(dirty) { renderer.draw(laser: laser, in: ctx) }
        for ripple in engine.ripples { renderer.draw(ripple: ripple, at: CACurrentMediaTime(), in: ctx) }
        guard isDrawing, !isCapturing else { return }
        if let frame = engine.selectionFrame { renderer.draw(selectionFrame: frame, in: ctx) }
        if engine.selectedIDs.count > 1 { renderer.drawSelection(of: engine.selectedFigures, in: ctx) }
        if let figure = engine.selectedFigure {
            renderer.drawSelection(of: figure, hovered: engine.hoveredHandle, showsHandles: !engine.isTransforming, in: ctx)
        }
    }

    private func redrawAll() {
        canvas.figures.needsDisplay = true
        canvas.overlay.needsDisplay = true
    }

    private func restartDisplayLink() {
        displayLink?.invalidate()
        displayLink = canvas.displayLink(target: self, selector: #selector(tick))
        displayLink?.isPaused = !engine.needsTick
        displayLink?.add(to: .main, forMode: .common)
    }

    /// Nothing runs between two frames unless something is moving.
    private func updateTicking() { displayLink?.isPaused = !engine.needsTick }

    @objc private func tick() {
        engine.tick(CACurrentMediaTime())
        updateTicking()
    }

    // MARK: Pointer

    private func isOverControls(_ p: CGPoint) -> Bool {
        (!toolbarHost.isHidden && toolbarHost.covers(p)) || [figureBarHost, boardPanelHost, boardFrame, welcomeHost].contains { !$0.isHidden && $0.frame.contains(p) }
    }

    func canvasPointerDown(at p: CGPoint, pressure: CGFloat?, erases: Bool, flags: NSEvent.ModifierFlags, time: TimeInterval) {
        guard isDrawing else { return }
        hideHints()
        if !panel.isKeyWindow { panel.makeKey() }
        switch zoom {
        case .following:
            zoom = .drawing
            layoutControls()
            updateCursor()
            return
        case .capturing: return
        case .off, .drawing: break
        }
        if model.isWelcomeOpen { closeWelcome(); return }
        if model.slide != .main { model.slide = .main }
        if editor != nil { commitText(); return }
        if erases, model.prefs.tool != .eraser {
            toolBeforeErasing = model.prefs.tool
            engine.select(tool: .eraser)
        }
        engine.pointerDown(at: p, pressure: pressure, adds: flags.contains(.shift), frames: flags.contains(.command) && !erases, time: time)
        if engine.textDraft != nil { beginEditing() }
        engineChanged()
        if engine.isTransforming { NSCursor.closedHand.set() }
    }

    func canvasPointerDragged(to p: CGPoint, pressure: CGFloat?, shift: Bool, time: TimeInterval) {
        moveSpotlight(to: p)
        engine.pointerDragged(to: p, pressure: pressure, shift: shift, time: time)
    }

    func canvasPointerUp(at p: CGPoint, time: TimeInterval) {
        engine.pointerUp(at: p, time: time)
        restoreToolAfterErasing()
        engineChanged()
    }

    private func restoreToolAfterErasing() {
        guard toolBeforeErasing != nil else { return }
        toolBeforeErasing = nil
        engine.select(tool: model.prefs.tool)
    }

    func canvasPointerMoved(to p: CGPoint) {
        guard isDrawing else { return }
        moveSpotlight(to: p)
        if isOverControls(p) { NSCursor.arrow.set(); return }
        if zoom == .following { zoomFocus = p; layoutZoom() }
        if editor != nil { pointerShape = .crosshair } else { pointerShape = engine.pointerMoved(to: p) }
        canvasCursor().set()
    }

    func canvasDoubleClick(at p: CGPoint) -> Bool {
        guard zoom == .off || zoom == .drawing, engine.selectedFigure?.kind == .text, engine.selectedFigure?.isOver(p) == true else { return false }
        editSelectedText()
        return true
    }

    func canvasRightClick() {
        switch zoom {
        case .following: leaveZoom(); return
        case .drawing: resumeZoom(); return
        case .capturing: return
        case .off: break
        }
        if editor != nil { commitText(); return }
        if model.slide != .main { model.slide = .main; return }
        if engine.hasSelection { engine.deselect(); return }
        setDrawing(false)
    }

    func canvasScroll(_ delta: CGFloat, time: TimeInterval) {
        if model.isSpotlightOn, zoom == .off {
            moveSpotlight(to: spotlight.center, radius: SpotlightLayout.resized(spotlight.radius, by: delta))
            return
        }
        guard zoom == .following, delta != 0, time - lastZoomStep > 0.1 else { return }
        lastZoomStep = time
        changeZoom(by: delta > 0 ? 1 : -1)
    }

    func canvasCursor() -> NSCursor {
        guard isDrawing else { return .arrow }
        if zoom == .following {
            if #available(macOS 15, *) { return .zoomIn }
            return .pointingHand
        }
        if let shape = Cursors.shape(pointerShape) { return shape }
        let p = model.prefs
        let tool = toolBeforeErasing == nil ? p.tool : .eraser
        return Cursors.cursor(style: p.cursor, tool: tool, symbol: p.symbol(of: tool), color: renderer.palette.color(p.colorIndex, hue: 210), widthIndex: p.widthIndex, showsIcon: showsCursorIcon)
    }

    private func updateCursor() {
        guard isDrawing else { return }
        panel.invalidateCursorRects(for: canvas)
        if !isOverControls(mouseInCanvas) { canvasCursor().set() }
    }

    private var mouseInCanvas: CGPoint {
        let m = NSEvent.mouseLocation
        return CGPoint(x: m.x - screen.frame.minX, y: screen.frame.maxY - m.y)
    }

    private func pointerIsAtMouse() { canvasPointerMoved(to: mouseInCanvas) }

    private func showCursorIcon() {
        showsCursorIcon = true
        cursorTimer?.invalidate()
        updateCursor()
        guard model.prefs.cursor == .fade else { return }
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.showsCursorIcon = false
                self?.updateCursor()
            }
        }
    }

    // MARK: Text

    private func beginEditing() {
        guard editor == nil, let draft = engine.textDraft else { return }
        let f = draft.figure
        let editor = TextEditor(figure: f, color: ns(renderer.palette.color(f.colorIndex, hue: f.hue)))
        self.editor = editor
        canvas.addSubview(editor)
        panel.makeFirstResponder(editor)
        engineChanged()
    }

    private func editSelectedText() {
        engine.editSelectedText()
        beginEditing()
    }

    func commitText() {
        guard let editor else { return }
        self.editor = nil
        // An accent being composed must not be lost.
        editor.unmarkText()
        engine.commitText(editor.string)
        editor.removeFromSuperview()
        panel.makeFirstResponder(canvas)
        engineChanged()
        updateCursor()
    }

    // MARK: Keyboard

    /// Returns true when the event has been used.
    private func handle(_ event: NSEvent) -> Bool {
        if event.type == .flagsChanged { updateHints(event); return false }
        let key = Keyboard.key(for: event), modifiers = Keyboard.modifiers(event.modifierFlags)

        if editor != nil { return event.type == .keyDown && handleWhileEditing(key, modifiers, event) }
        if model.isWelcomeOpen, event.type == .keyDown {
            closeWelcome()
            if [Key.escape, Key.enter, Key.space].contains(key) { return true }
        }
        if key == Key.space {
            if !event.isARepeat { engine.setFadePaused(event.type == .keyDown, time: CACurrentMediaTime()); updateTicking() }
            return true
        }
        guard event.type == .keyDown else { return false }
        hideHints()
        guard zoom != .capturing, !isCapturing, !engine.isBusy else { return true }

        if zoom == .following {
            switch key {
            case Key.escape: leaveZoom()
            case Key.up, "+", "=": changeZoom(by: 1)
            case Key.down, "-": changeZoom(by: -1)
            default: if Shortcut(key, modifiers) == model.prefs.zoomShortcut { leaveZoom() }
            }
            return true
        }
        guard let command = KeyCommand.resolve(key: key, modifiers: modifiers, preferences: model.prefs) else { return true }
        if event.isARepeat {
            switch command {
            case .nudge, .undo, .redo, .thinner, .thicker: break
            default: return true
            }
        }
        perform(command)
        return true
    }

    private func handleWhileEditing(_ key: String, _ modifiers: Modifiers, _ event: NSEvent) -> Bool {
        guard let editor else { return false }
        if editor.hasMarkedText() { return false }
        if key == Key.escape || (key == Key.enter && modifiers == .command) { commitText(); return true }
        guard modifiers.contains(.command) else { return false }
        switch (key, modifiers) {
        case ("C", .command): editor.copy(nil)
        case ("X", .command): editor.cut(nil)
        case ("V", .command): editor.pasteAsPlainText(nil)
        case ("A", .command): editor.selectAll(nil)
        case ("Z", .command): editor.undoManager?.undo()
        case ("Z", [.command, .shift]): editor.undoManager?.redo()
        case (Key.left, _), (Key.right, _), (Key.up, _), (Key.down, _), (Key.delete, _): return false
        default: break
        }
        return true
    }

    func perform(_ command: KeyCommand) {
        guard isDrawing else { return }
        var p = model.prefs
        switch command {
        case .select(let tool): pick(tool: tool)
        case .selectStamp(let numbered):
            model.prefs.numbersStamps = numbered
            pick(tool: .stamp)
        case .cyclePen: pickNext([.pen, .fadepen], last: p.lastBrush)
        case .cycleArrow: pickNext([.arrow, .flatArrow], last: p.lastShape)
        case .number(let n, let backwards): number(n - 1, backwards: backwards)
        case .swapColor:
            guard p.tool.usesColor else { return }
            p.colorIndex = p.colorIndex == p.swapColors[0] ? p.swapColors[1] : p.swapColors[0]
            model.prefs = p
        case .thinner: model.prefs.widthIndex = max(0, p.widthIndex - 1)
        case .thicker: model.prefs.widthIndex = min(WidthSpec.all.count - 1, p.widthIndex + 1)
        case .undo: engine.undo()
        case .redo: engine.redo()
        case .copy: copySelection()
        case .cut: copySelection(); engine.deleteSelected()
        case .paste: paste()
        case .duplicate: engine.duplicateSelected()
        case .delete: engine.deleteSelected()
        case .selectAll: engine.selectAll()
        case .editText: editSelectedText()
        case .escape: escape()
        case .nudge(let dx, let dy): engine.nudgeSelected(dx: CGFloat(dx), dy: CGFloat(dy))
        case .toggleToolbar: toggleToolbar()
        case .toggleBoard: toggleBoard()
        case .clear: clear()
        case .openSettings: openSettings()
        case .screenshot: takeScreenshot()
        case .zoom: toggleZoom()
        case .spotlight: toggleSpotlight()
        case .previousPage: turnPage(forward: false)
        case .nextPage: turnPage(forward: true)
        case .quit: quit()
        case .closeWindow: setDrawing(false)
        }
        engineChanged()
    }

    private func copySelection() {
        guard engine.hasSelection else { return }
        engine.copySelected()
        copyCount = pasteboard.changeCount
    }

    /// The last thing copied, here or in another app.
    private func paste() {
        if engine.hasCopy, copyCount == pasteboard.changeCount { engine.paste(at: mouseInCanvas); return }
        switch Clipping.read(pasteboard) {
        case .image(let image):
            let k = screen.backingScaleFactor
            engine.insert(image, size: CGSize(width: image.size.width / k, height: image.size.height / k), at: mouseInCanvas, in: usableArea)
        case .text(let text): engine.insert(text: text, at: mouseInCanvas, in: usableArea)
        case nil: engine.paste(at: mouseInCanvas)
        }
    }

    private func escape() {
        if model.isBoardResizing { setBoardResizing(false); return }
        if engine.hasSelection { engine.deselect(); return }
        if model.isBoardPanelOpen { model.isBoardPanelOpen = false; return }
        if model.slide != .main { model.slide = .main; return }
        if zoom == .drawing { leaveZoom(); return }
        if model.isSpotlightOn { leaveSpotlight(); return }
        let now = CACurrentMediaTime()
        if now - lastEscape < 0.3 { lastEscape = 0; setDrawing(false) } else { lastEscape = now }
    }

    private func updateHints(_ event: NSEvent) {
        hintTimer?.invalidate()
        let onlyCommand = event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command
        guard onlyCommand, editor == nil, isDrawing, model.prefs.showsToolbar, !model.prefs.toolbarCollapsed else { hideHints(); return }
        hintTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.model.hintsShowLetters = self.nextHintShowsLetters
                self.nextHintShowsLetters.toggle()
            }
        }
    }

    private func hideHints() {
        hintTimer?.invalidate()
        if model.hintsShowLetters != nil { model.hintsShowLetters = nil }
    }

    // MARK: Tools

    func pick(tool: Tool) {
        var p = model.prefs
        p.tool = tool
        if tool.isBrush { p.lastBrush = tool }
        if tool.isShape { p.lastShape = tool }
        model.slide = .main
        model.prefs = p
        engine.deselect()
    }

    private func pickNext(_ tools: [Tool], last: Tool, backwards: Bool = false) {
        let current = model.prefs.tool
        if tools.contains(current) {
            if let next = tools.next(after: current, backwards: backwards) { pick(tool: next) }
        } else {
            pick(tool: tools.contains(last) ? last : tools[0])
        }
    }

    /// Also the mark of the next stamps.
    func pick(mark: StampMark) {
        engine.setSelectedStampMark(mark)
        var p = model.prefs
        p.numbersStamps = mark == .number
        if mark != .number { p.stampMark = mark }
        model.prefs = p
    }

    /// A first click picks the group's last used tool, a second one shows the others.
    func pickGroup(brushes: Bool) {
        let p = model.prefs
        let tools = brushes ? p.visibleBrushes : p.visibleShapes
        if tools.contains(p.tool), tools.count > 1 {
            toggle(brushes ? .brushes : .shapes)
        } else if let tool = brushes ? p.shownBrush : p.shownShape {
            pick(tool: tool)
        }
    }

    func toggle(_ slide: Slide) { model.slide = model.slide == slide ? .main : slide }

    func pick(color: Int) { model.slide = .main; model.prefs.colorIndex = color }
    func pick(width: Int) { model.slide = .main; model.prefs.widthIndex = width }

    private func number(_ i: Int, backwards: Bool) {
        let p = model.prefs, step = backwards ? -1 : 1
        func pick(from tools: [Tool]) { if tools.indices.contains(i) { self.pick(tool: tools[i]) } }
        switch model.slide {
        case .brushes: pick(from: p.visibleBrushes)
        case .shapes: pick(from: p.visibleShapes)
        case .colors: if i < Palette.count { self.pick(color: i) }
        case .widths: if i < WidthSpec.all.count { self.pick(width: i) }
        case .main:
            guard p.toolbarItems.indices.contains(i) else { return }
            switch p.toolbarItems[i] {
            case .brushes: if !p.visibleBrushes.isEmpty { pickNext(p.visibleBrushes, last: p.lastBrush, backwards: backwards) }
            case .shapes: if !p.visibleShapes.isEmpty { pickNext(p.visibleShapes, last: p.lastShape, backwards: backwards) }
            case .tool(let tool): self.pick(tool: tool)
            case .color: if p.tool.usesColor { model.prefs.colorIndex = (p.colorIndex + step + Palette.count) % Palette.count }
            case .width: model.prefs.widthIndex = (p.widthIndex + step + WidthSpec.all.count) % WidthSpec.all.count
            }
        }
    }

    func clear() {
        commitText()
        engine.clear()
        engineChanged()
    }

    // MARK: Toolbar

    func toggleToolbar() {
        model.prefs.showsToolbar.toggle()
        if model.prefs.showsToolbar { setDrawing(true) }
    }

    func toggleCollapsed() {
        model.slide = .main
        model.prefs.toolbarCollapsed.toggle()
    }

    func toolbarDragBegan(_ mouse: CGPoint) {
        let p = model.prefs
        toolbarDrag = (mouse, ToolbarLayout(preferences: p).fit(CGPoint(x: p.toolbarX, y: p.toolbarY), in: usableArea))
    }

    func toolbarDragMoved(_ mouse: CGPoint) {
        guard let toolbarDrag else { return }
        let origin = ToolbarLayout(preferences: model.prefs).snap(CGPoint(x: toolbarDrag.origin.x + mouse.x - toolbarDrag.mouse.x, y: toolbarDrag.origin.y - mouse.y + toolbarDrag.mouse.y), in: usableArea)
        var p = model.prefs
        (p.toolbarX, p.toolbarY) = (origin.x, origin.y)
        p.toolbarReversed = ToolbarLayout(preferences: p).shouldReverse(headAt: origin, in: usableArea)
        model.prefs = p
    }

    func toolbarDragEnded() { toolbarDrag = nil }

    // MARK: Whiteboard

    func toggleBoard() {
        model.prefs.showsBoard.toggle()
        if model.prefs.showsBoard { setDrawing(true) }
    }

    func turnPage(forward: Bool) {
        guard model.prefs.showsBoard, zoom == .off, !engine.isBusy else { return }
        commitText()
        let isBlank = engine.figures.isEmpty
        var pages = boardPages
        guard forward ? pages.next(isBlank: isBlank) : pages.previous(isBlank: isBlank) else { return }
        boardPages = pages
        showDrawings()
    }

    /// Every page that has something on it, in the folder of the screenshots.
    func exportPages() {
        commitText()
        guard !documentDisplay.isEmpty else { return }
        let sheets = (0..<boardPages.count).map { page in
            let key = BoardPages.key(display: documentDisplay, page: page)
            return key == documentKey ? stashedDocument?.figures ?? engine.figures : (documents[key] ?? savedDocument(key)).figures
        }.filter { !$0.isEmpty }
        let target = isDrawing ? screen : preferredScreen()
        guard !sheets.isEmpty else { toast.show(tr("The whiteboard is blank", "Le tableau blanc est vide", "La pizarra está vacía"), on: target); return }
        do {
            guard let data = renderer.pdf(of: sheets, board: BoardLayout.frame(model.prefs, in: usableArea).integral, screen: CGRect(origin: .zero, size: screen.frame.size), style: BoardStyle(model.prefs)) else { throw CocoaError(.fileWriteUnknown) }
            let url = try ScreenCapture.save(data, type: "pdf", in: screenshotFolder)
            toast.show(tr("Whiteboard saved as a PDF", "Tableau blanc enregistré en PDF", "Pizarra guardada en PDF"), button: tr("Show", "Afficher", "Mostrar"), on: target) { self.reveal(url) }
        } catch {
            toast.show(tr("The export failed: ", "L'export a échoué : ", "Error al exportar: ") + error.localizedDescription, on: target)
        }
    }

    private func reveal(_ url: URL) {
        setDrawing(false)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func toggleBoardResizing() { setBoardResizing(!model.isBoardResizing) }

    private func setBoardResizing(_ on: Bool) {
        guard model.isBoardResizing != on else { return }
        commitText()
        engine.deselect()
        model.isBoardResizing = on
        layoutBoard()
    }

    // MARK: Spotlight

    func toggleSpotlight() {
        if model.isSpotlightOn { leaveSpotlight(); return }
        guard !isCapturing, zoom != .capturing else { return }
        wasDrawingBeforeSpotlight = isDrawing
        exitZoom()
        setDrawing(true)
        closeWelcome()
        model.isSpotlightOn = true
        spotlight.frame = root.bounds
        spotlight.show(at: mouseInCanvas, radius: model.prefs.spotlightRadius)
        layoutControls()
        toast.show(tr("Scroll to resize the light, Esc to leave", "Défilez pour changer la taille du cercle, Échap pour quitter", "Desplácese para cambiar el tamaño del círculo, Esc para salir"), on: screen)
    }

    private func moveSpotlight(to p: CGPoint, radius: CGFloat? = nil) {
        if model.isSpotlightOn { spotlight.show(at: p, radius: radius ?? spotlight.radius) }
    }

    /// Back to the app in use when the spotlight was started from there.
    private func leaveSpotlight() {
        exitSpotlight()
        if !wasDrawingBeforeSpotlight { setDrawing(false) }
    }

    private func exitSpotlight() {
        guard model.isSpotlightOn else { return }
        model.isSpotlightOn = false
        model.prefs.spotlightRadius = spotlight.radius
        layoutControls()
    }

    // MARK: Zoom

    func toggleZoom() {
        switch zoom {
        case .off: startZoom()
        case .capturing: break
        case .following, .drawing: leaveZoom()
        }
    }

    /// Back to the app in use when the zoom was started from there.
    private func leaveZoom() {
        exitZoom()
        if !wasDrawingBeforeZoom { setDrawing(false) }
    }

    private func startZoom() {
        guard !isCapturing, checkCapturePermission() else { return }
        wasDrawingBeforeZoom = isDrawing && (!model.isSpotlightOn || wasDrawingBeforeSpotlight)
        exitSpotlight()
        setDrawing(true)
        finishGesture()
        setBoardResizing(false)
        zoom = .capturing
        let screen = screen
        Task {
            do {
                let image = try await ScreenCapture.image(of: screen, includesDrawings: false)
                guard zoom == .capturing, isDrawing, screen == self.screen else { if zoom == .capturing { zoom = .off }; return }
                stashedDocument = engine.exchangeDocument(DrawingDocument())
                zoomView.layer?.contents = image
                zoomView.layer?.contentsGravity = .resize
                zoomIndex = Constants.initialZoomIndex
                zoomFocus = mouseInCanvas
                zoom = .following
                model.isZooming = true
                zoomView.frame = root.bounds
                layoutControls()
                layoutZoom(animated: true)
                updateCursor()
                toast.show(tr("Click to draw, scroll to zoom, Esc to leave", "Cliquez pour dessiner, défilez pour zoomer, Échap pour quitter", "Haga clic para dibujar, desplácese para ampliar, Esc para salir"), on: screen)
            } catch {
                if zoom == .capturing { zoom = .off }
                if !wasDrawingBeforeZoom { setDrawing(false) }
                captureFailed(error)
            }
        }
    }

    private func layoutZoom(animated: Bool = false) {
        let level = Constants.zoomLevels[zoomIndex], size = screen.frame.size
        let offset = ZoomLayout.offset(focus: zoomFocus, zoom: level, viewport: size)
        let frame = CGRect(x: -offset.x, y: -offset.y, width: size.width * level, height: size.height * level)
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { zoomView.frame = frame; return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            zoomView.animator().frame = frame
        }
    }

    private func changeZoom(by step: Int) {
        let next = (zoomIndex + step).clamped(0, Constants.zoomLevels.count - 1)
        guard next != zoomIndex else { return }
        zoomIndex = next
        layoutZoom(animated: true)
    }

    private func resumeZoom() {
        finishGesture()
        _ = engine.exchangeDocument(DrawingDocument())
        zoom = .following
        zoomFocus = mouseInCanvas
        layoutControls()
        layoutZoom(animated: true)
        updateCursor()
    }

    private func exitZoom() {
        guard zoom != .off else { return }
        finishGesture()
        zoom = .off
        model.isZooming = false
        if let stashedDocument { _ = engine.exchangeDocument(stashedDocument) }
        stashedDocument = nil
        // Frees the full-size picture.
        zoomView.layer?.contents = nil
        layoutControls()
        updateCursor()
        engineChanged()
    }

    // MARK: Screenshots

    var screenshotFolder: URL {
        let path = model.prefs.screenshotFolder
        if !path.isEmpty { return URL(filePath: path, directoryHint: .isDirectory) }
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
        return pictures.appending(path: "Gribouy", directoryHint: .isDirectory)
    }

    func openScreenshotFolder() {
        try? FileManager.default.createDirectory(at: screenshotFolder, withIntermediateDirectories: true)
        if !NSWorkspace.shared.open(screenshotFolder) { NSSound.beep() }
    }

    func chooseScreenshotFolder() {
        let open = NSOpenPanel()
        open.canChooseDirectories = true
        open.canChooseFiles = false
        open.canCreateDirectories = true
        open.directoryURL = screenshotFolder
        if open.runModal() == .OK, let url = open.url { model.prefs.screenshotFolder = url.path(percentEncoded: false) }
    }

    /// Asks for an area first; a simple click takes the whole screen.
    func takeScreenshot() {
        if areaPicker.isPicking { areaPicker.cancel(); return }
        guard !isCapturing, zoom != .capturing, checkCapturePermission() else { return }
        commitText()
        isCapturing = true
        layoutControls()
        canvas.overlay.needsDisplay = true
        let screen = isDrawing ? screen : preferredScreen()
        Task {
            toast.show(tr("Drag over an area, or click to capture the whole screen. Esc to cancel.", "Tracez une zone, ou cliquez pour capturer tout l'écran. Échap pour annuler.", "Trace una zona o haga clic para capturar toda la pantalla. Esc para cancelar."), on: screen)
            let area = await areaPicker.pick(on: screen)
            toast.hide()
            defer {
                isCapturing = false
                layoutControls()
                canvas.overlay.needsDisplay = true
                if isDrawing { panel.makeKeyAndOrderFront(nil) }
            }
            guard let area else { return }
            do {
                // Lets the window server remove the toolbar and the picker from the screen.
                try await Task.sleep(for: .milliseconds(120))
                let whole = try await ScreenCapture.image(of: screen, includesDrawings: true)
                let pixels = CaptureArea.pixels(area, screen: screen.frame.size, image: CGSize(width: whole.width, height: whole.height))
                guard let image = whole.cropping(to: pixels) else { throw CocoaError(.fileWriteUnknown) }
                try deliver(image, size: area.size, on: screen)
                if screen == self.screen { flash() }
            } catch {
                captureFailed(error)
            }
        }
    }

    var hasDrawings: Bool { !engine.figures.isEmpty }

    /// The drawings of the current screen on a transparent background. Needs no permission.
    func exportDrawings() {
        commitText()
        guard let (image, area) = renderer.image(of: engine.figures, in: CGRect(origin: .zero, size: screen.frame.size), scale: max(2, screen.backingScaleFactor)) else { return }
        do { try deliver(image, size: area.size, on: isDrawing ? screen : preferredScreen()) } catch { captureFailed(error) }
    }

    /// Copies or saves, as chosen in the settings.
    private func deliver(_ image: CGImage, size: CGSize, on screen: NSScreen) throws {
        let output = model.prefs.captureOutput
        let url = output == .copy ? nil : try ScreenCapture.save(image, in: screenshotFolder)
        if output != .save {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([NSImage(cgImage: image, size: size)])
        }
        let text = switch output {
        case .both: tr("Picture saved and copied", "Image enregistrée et copiée", "Imagen guardada y copiada")
        case .copy: tr("Picture copied", "Image copiée", "Imagen copiada")
        case .save: tr("Picture saved", "Image enregistrée", "Imagen guardada")
        }
        toast.show(text, button: url == nil ? nil : tr("Show", "Afficher", "Mostrar"), on: screen) {
            if let url { self.reveal(url) }
        }
    }

    private func flash() {
        guard panel.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let view = DecorationView(frame: root.bounds)
        view.wantsLayer = true
        view.layer?.backgroundColor = .white
        view.alphaValue = 0.5
        root.addSubview(view)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            view.animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { view.removeFromSuperview() } })
    }

    private func checkCapturePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        // The system dialog must not open under the drawing window.
        setDrawing(false)
        if CGRequestScreenCaptureAccess() { return true }
        captureFailed(ScreenCapture.Failure.notAllowed)
        return false
    }

    private func captureFailed(_ error: any Error) {
        if case ScreenCapture.Failure.notAllowed = error {
            toast.show(tr("Allow Gribouy to record the screen, then open it again.", "Autorisez Gribouy à enregistrer l'écran, puis rouvrez l'app.", "Permita que Gribouy grabe la pantalla y vuelva a abrir la app."), button: tr("Settings", "Réglages", "Ajustes"), on: screen) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
            }
        } else {
            toast.show(tr("The capture failed: ", "La capture a échoué : ", "Error al capturar: ") + error.localizedDescription, on: screen)
        }
    }

    // MARK: Settings

    func openSettings() {
        setDrawing(false)
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(app: self)))
            window.title = tr("Gribouy Settings", "Réglages de Gribouy", "Ajustes de Gribouy")
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
            NotificationCenter.default.addObserver(self, selector: #selector(settingsClosed), name: NSWindow.willCloseNotification, object: window)
        }
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { appBeforeSettings = front }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func settingsClosed() {
        NSColorPanel.shared.orderOut(nil)
        model.save()
        settingsWindow?.contentViewController = nil
        settingsWindow = nil
        if NSApp.isActive { appBeforeSettings?.activate() }
        appBeforeSettings = nil
    }
}
