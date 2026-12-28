#if DEBUG
import AppKit
import Carbon.HIToolbox
import SwiftUI
import GribouyCore

/// Drives the real app with real events: `Gribouy --self-test [folder for pictures]`.
/// Uses its own settings and exits with status 1 when a check fails.
final class SelfTest {
    static let isRequested = CommandLine.arguments.contains("--self-test") || drawsWindows || reopened != nil
    /// `--windows [folder]` draws the settings without showing them, to check each language:
    /// `Gribouy --windows /tmp -AppleLanguages "(es)"`.
    static let drawsWindows = CommandLine.arguments.contains("--windows")
    static let model: Model = {
        let suite = "io.github.kiru42.Gribouy.self-test"
        UserDefaults().removePersistentDomain(forName: suite)
        return Model(defaults: UserDefaults(suiteName: suite)!)
    }()

    /// `--reopened [folder] [count]`: opens the drawings a first run left there, adds one and quits.
    private static let reopened = CommandLine.arguments.firstIndex(of: "--reopened")
    static let store: DrawingStore = {
        if let i = reopened { return DrawingStore(folder: URL(filePath: CommandLine.arguments[i + 1], directoryHint: .isDirectory)) }
        return DrawingStore(folder: FileManager.default.temporaryDirectory.appending(path: "Gribouy self-test \(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory))
    }()

    private let app: AppController
    private var failures = 0, skipped = 0
    private var folder: URL? {
        guard let i = CommandLine.arguments.firstIndex(where: { $0 == "--self-test" || $0 == "--windows" }), CommandLine.arguments.indices.contains(i + 1) else { return nil }
        return URL(filePath: CommandLine.arguments[i + 1], directoryHint: .isDirectory)
    }

    init(app: AppController) { self.app = app }

    private func check(_ ok: Bool, _ name: String) {
        print(ok ? "ok   " : "FAIL ", name)
        if !ok { failures += 1 }
    }

    /// Checks that need a screen that is on and an unlocked session.
    private let hasScreen: Bool = {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return CGDisplayIsAsleep(CGMainDisplayID()) == 0 && session?["CGSSessionScreenIsLocked"] == nil
    }()

    private func checkOnScreen(_ ok: Bool, _ name: String) {
        if hasScreen { check(ok, name) } else { print("SKIP ", name, "(screen locked or asleep)"); skipped += 1 }
    }

    private func wait(_ ms: Int = 60) async { try? await Task.sleep(for: .milliseconds(ms)) }

    private func mouse(_ type: NSEvent.EventType, _ p: CGPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) {
        let q = CGPoint(x: p.x, y: app.panel.frame.height - p.y)
        guard let e = NSEvent.mouseEvent(with: type, location: q, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.panel.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) else { return }
        NSApp.postEvent(e, atStart: false)
    }

    private func drag(_ points: [CGPoint], flags: NSEvent.ModifierFlags = []) async {
        mouse(.leftMouseDown, points[0], flags: flags)
        for p in points.dropFirst() { mouse(.leftMouseDragged, p, flags: flags); if points.count < 200 { await wait(4) } }
        mouse(.leftMouseUp, points[points.count - 1], flags: flags)
        await wait()
    }

    private func key(_ key: String, _ flags: NSEvent.ModifierFlags = [], text: String? = nil) async {
        guard let code = Keyboard.code(for: key) else { check(false, "no key code for \(key)"); return }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.panel.windowNumber, context: nil, characters: text ?? key.lowercased(), charactersIgnoringModifiers: text ?? key.lowercased(), isARepeat: false, keyCode: code) else { continue }
            NSApp.postEvent(e, atStart: false)
        }
        await wait()
    }

    private func picture(_ name: String) {
        guard let folder, let view = app.panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
    }

    static var footprint: Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Double(info.phys_footprint) / 1_048_576
    }

    static var cpuTime: Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }

    func run() {
        setvbuf(stdout, nil, _IOLBF, 0)
        Task {
            if let i = Self.reopened {
                app.setDrawing(true)
                await wait(200)
                guard app.engine.figures.count == Int(CommandLine.arguments[i + 2]) else { exit(1) }
                await drag([CGPoint(x: 300, y: 700), CGPoint(x: 350, y: 720), CGPoint(x: 400, y: 700)])
                app.quit()
                return
            }
            await steps()
            await reopen()
            try? FileManager.default.removeItem(at: Self.store.folder)
            print("\(failures) failed, \(skipped) skipped")
            fflush(stdout)
            exit(failures == 0 ? 0 : 1)
        }
    }

    /// Drags over an area with real events. Taking the picture itself needs a permission this copy does not have.
    private func pickArea() async {
        let picker = app.areaPicker, screen = app.panel.screen ?? NSScreen.screens[0], height = screen.frame.height
        func send(_ type: NSEvent.EventType, _ p: CGPoint) {
            guard let e = NSEvent.mouseEvent(with: type, location: CGPoint(x: p.x, y: height - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: picker.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(e, atStart: false)
        }
        func send(_ key: String) {
            guard let code = Keyboard.code(for: key), let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: picker.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) else { return }
            NSApp.postEvent(e, atStart: false)
        }
        func pick(_ act: @escaping () async -> Void) async -> CGRect? {
            Task { await wait(200); await act() }
            return await picker.pick(on: screen)
        }
        let front = NSWorkspace.shared.frontmostApplication, full = CGRect(origin: .zero, size: screen.frame.size)
        let dragged = await pick { [self] in
            send(.leftMouseDown, CGPoint(x: 500, y: 420))
            for i in 1...20 { send(.leftMouseDragged, CGPoint(x: 500 - i * 10, y: 420 - i * 8)); await wait(8) }
            if let folder, let view = picker.window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "6-area.png"))
            }
            send(.leftMouseUp, CGPoint(x: 300, y: 260))
        }
        check(dragged == CGRect(x: 300, y: 260, width: 200, height: 160), "area: a drag picks it (\(dragged as Any))")
        check(await pick { send(.leftMouseDown, CGPoint(x: 400, y: 400)); send(.leftMouseUp, CGPoint(x: 401, y: 400)) } == full, "area: a click takes the whole screen")
        check(await pick { send(Key.enter) } == full, "area: ⏎ takes the whole screen")
        check(await pick { send(Key.escape) } == nil, "area: Esc cancels")
        check(await pick { send(.rightMouseDown, CGPoint(x: 400, y: 400)) } == nil, "area: a right click cancels")
        check(await pick { self.app.panel.makeKey() } == nil, "area: another window cancels")
        check(!picker.isPicking && !picker.window.isVisible && NSWorkspace.shared.frontmostApplication == front, "area: the app in use stays in front")
    }

    /// Copies nothing over what the user has in the clipboard: only files are checked.
    private func exportDrawings() async {
        app.model.prefs.captureOutput = .save
        app.model.prefs.screenshotFolder = Self.store.folder.appending(path: "Pictures").path(percentEncoded: false)
        app.clear()
        app.exportDrawings()
        app.pick(tool: .rectangle)
        await wait(100)
        let none = (try? FileManager.default.contentsOfDirectory(atPath: app.screenshotFolder.path)) ?? []
        await drag([CGPoint(x: 400, y: 400), CGPoint(x: 460, y: 450), CGPoint(x: 600, y: 550)])
        let board = NSPasteboard.general.changeCount
        app.exportDrawings()
        let files = (try? FileManager.default.contentsOfDirectory(atPath: app.screenshotFolder.path)) ?? []
        let rep = files.first.flatMap { NSBitmapImageRep(data: (try? Data(contentsOf: app.screenshotFolder.appending(path: $0))) ?? Data()) }
        check(none.isEmpty && files.count == 1 && (rep?.pixelsWide ?? 0) > 400 && rep?.colorAt(x: rep!.pixelsWide / 2, y: rep!.pixelsHigh / 2)?.alphaComponent == 0, "the drawings alone are saved, on a transparent background")
        check(NSPasteboard.general.changeCount == board, "the clipboard is left alone when only saving")
        app.model.prefs = Preferences()
    }

    /// Sends what macOS sends when a global shortcut is pressed.
    private func checkHotKeys() async {
        func press(_ id: UInt32) {
            var event: EventRef?
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
            var key = EventHotKeyID(signature: HotKeys.signature, id: id)
            SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &key)
            SendEventToEventTarget(event, GetApplicationEventTarget())
        }
        // Installed last, so it answers before the app: no screenshot is taken.
        var pressed: [GlobalAction] = []
        let keys = HotKeys { pressed.append($0) }
        for action in GlobalAction.allCases { press(action.rawValue) }
        press(99)
        check(pressed == GlobalAction.allCases, "each global shortcut runs its own action")
        let free = Shortcut("Y", [.control, .option, .command, .shift])
        check(keys.register(free, for: .zoom) && keys.register(nil, for: .zoom), "a free shortcut is accepted")
        check(!keys.register(Shortcut("4", [.command, .shift]), for: .zoom), "a shortcut of macOS is reported")
        _ = keys.register(nil, for: .zoom)
        check(app.model.refusedHotKeys.isEmpty, "the default global shortcuts are free (\(app.model.refusedHotKeys))")
        keys.uninstall()
        press(GlobalAction.toggle.rawValue)
        await wait(100)
        check(!app.isDrawing, "the global shortcut leaves drawing")
        press(GlobalAction.toggle.rawValue)
        await wait(100)
        check(app.isDrawing, "the global shortcut draws again")
    }

    /// Pages keep their own drawings, apart from the ones made over the apps, and end up in a PDF.
    private func checkPages() async {
        let engine = app.engine, over = engine.figures
        func count() -> Int { engine.figures.count }
        func stroke(_ y: CGFloat) async { await drag([CGPoint(x: 400, y: y), CGPoint(x: 450, y: y + 30), CGPoint(x: 500, y: y)]) }
        app.pick(tool: .brush)
        await key("E", .command)
        check(count() == 0 && app.model.boardPages.count == 1, "pages: the board does not show what is over the apps")
        await key(Key.pageDown)
        check(app.model.boardPages.count == 1, "pages: no second page while the first is blank")
        await stroke(300)
        await key(Key.pageDown)
        check(count() == 0 && app.model.boardPages.current == 1 && app.model.boardPages.count == 2, "pages: a new page")
        await stroke(300); await stroke(400)
        await wait(150)
        picture("10-pages")
        await key(Key.pageUp)
        check(count() == 1, "pages: the first page kept its drawing")
        await key("E", .command)
        check(engine.figures == over, "pages: hiding the board shows what is over the apps")
        await key("E", .command)
        check(count() == 1 && app.model.boardPages.count == 2, "pages: the board comes back")
        app.model.prefs.screenshotFolder = Self.store.folder.appending(path: "Pictures").path(percentEncoded: false)
        app.exportPages()
        let file = (try? FileManager.default.contentsOfDirectory(at: app.screenshotFolder, includingPropertiesForKeys: nil))?.first { $0.pathExtension == "pdf" }
        check(file.flatMap { CGPDFDocument($0 as CFURL) }?.numberOfPages == 2, "pages: a PDF with two pages")
        if let folder, let file { try? FileManager.default.removeItem(at: folder.appending(path: "pages.pdf")); try? FileManager.default.copyItem(at: file, to: folder.appending(path: "pages.pdf")) }
        await key(Key.pageDown)
        app.clear()
        await key(Key.pageUp)
        app.clear()
        check(app.model.boardPages.count == 1, "pages: a last page left blank goes away")
        app.model.prefs = Preferences()
        await wait(100)
        check(engine.figures == over, "pages: resetting the settings loses nothing")
    }

    /// What another app copied, and what was copied here: the last one wins.
    private func checkPaste() async {
        let board = NSPasteboard.withUniqueName(), engine = app.engine, count = engine.figures.count
        app.pasteboard = board
        defer { app.pasteboard = .general; board.releaseGlobally() }
        board.clearContents()
        board.setString("Bonjour\r\nà tous", forType: .string)
        await key("V", .command)
        check(engine.figures.count == count + 1 && engine.figures.last?.text == "Bonjour\nà tous", "paste: text of another app")
        await key("C", .command)
        await key("V", .command)
        check(engine.figures.count == count + 2 && engine.figures.last?.kind == .text, "paste: what was copied here")
        let picture = NSImage(size: CGSize(width: 300, height: 200), flipped: false) { r in NSColor.orange.setFill(); r.fill(); NSColor.blue.setFill(); CGRect(x: 0, y: 0, width: 150, height: 100).fill(); return true }
        board.clearContents()
        board.writeObjects([picture])
        await key("V", .command)
        let image = engine.figures.last
        check(engine.figures.count == count + 3 && image?.kind == .image && app.panel.contentView?.bounds.contains(image?.bounds ?? .null) == true && app.model.selection.count == 1, "paste: a picture, selected and on screen")
        await wait(150)
        self.picture("9-paste")
        for _ in 0..<3 { await key("Z", .command) }
        check(engine.figures.count == count, "paste: undo")
    }

    /// Follows the pointer, takes the wheel, lets one draw, and gives the app in use back.
    private func checkSpotlight() async {
        app.setDrawing(false)
        app.toggleSpotlight()
        await wait(200)
        check(app.isDrawing && app.model.isSpotlightOn && !app.spotlight.isHidden, "spotlight: starts from another app")
        app.canvasPointerMoved(to: CGPoint(x: 600, y: 420))
        let radius = app.spotlight.radius
        app.canvasScroll(40, time: 0)
        check(app.spotlight.center == CGPoint(x: 600, y: 420) && app.spotlight.radius > radius, "spotlight: follows the pointer, the wheel resizes it")
        await wait(150)
        picture("8-spotlight")
        let count = app.engine.figures.count
        app.pick(tool: .brush)
        await drag([CGPoint(x: 900, y: 700), CGPoint(x: 940, y: 720), CGPoint(x: 980, y: 700)])
        check(app.engine.figures.count == count + 1 && app.spotlight.center == CGPoint(x: 980, y: 700), "spotlight: one can draw with it")
        await key("Z", .command)
        let frames = FrameCounter(view: app.canvas), cpu = Self.cpuTime, start = ProcessInfo.processInfo.systemUptime
        for i in 0..<400 { app.canvasPointerMoved(to: CGPoint(x: 600 + 300 * cos(CGFloat(i) / 30), y: 400 + 200 * sin(CGFloat(i) / 30))); await wait(6) }
        print(String(format: "spotlight moving: %.0f %% CPU, %@", (Self.cpuTime - cpu) / (ProcessInfo.processInfo.systemUptime - start) * 100, frames.stop()))
        await key(Key.escape)
        check(!app.model.isSpotlightOn && app.spotlight.isHidden && !app.isDrawing && app.model.prefs.spotlightRadius > radius, "spotlight: Esc leaves and the size is kept")
        app.setDrawing(true)
        await wait(100)
        app.toggleSpotlight()
        await key(Key.escape)
        check(app.isDrawing && !app.model.isSpotlightOn, "spotlight: started while drawing, Esc goes back to drawing")
    }

    /// The first launch shows the welcome card. Every way to close it, and only once.
    private func closeWelcome() async {
        func opened(_ name: String) { check(app.model.isWelcomeOpen && !app.welcomeHost.isHidden, "welcome: \(name)") }
        func closed(_ name: String) { check(!app.model.isWelcomeOpen && app.welcomeHost.isHidden && app.isDrawing && app.engine.figures.isEmpty, "welcome: \(name)") }
        func open() async { app.model.isWelcomeOpen = true; app.setDrawing(false); app.model.isWelcomeOpen = true; app.setDrawing(true); await wait(150) }
        opened("shown on the first launch")
        picture("0-welcome")
        let card = app.welcomeHost.frame
        await click(CGPoint(x: card.midX, y: card.maxY - 24 - 19))
        closed("the button closes it")
        await open()
        await click(CGPoint(x: card.minX - 40, y: card.midY))
        closed("a click next to it closes it without drawing")
        for k in [Key.escape, Key.enter, Key.space] {
            await open()
            await key(k)
            closed("\(k) closes it")
        }
        await open()
        app.setDrawing(false)
        check(!app.model.isWelcomeOpen, "welcome: leaving closes it")
        app.setDrawing(true)
        await wait(100)
        closed("not shown again")

        let suite = "io.github.kiru42.Gribouy.first-launch", defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let first = Model(defaults: defaults)
        first.save()
        check(first.isFirstLaunch && !Model(defaults: defaults).isFirstLaunch, "welcome: only before settings exist")
        defaults.removePersistentDomain(forName: suite)
    }

    /// Quits and opens the app again, for real.
    private func reopen() async {
        app.model.prefs = Preferences()
        app.setDrawing(true)
        app.clear()
        await wait(200)
        await drag([CGPoint(x: 300, y: 300), CGPoint(x: 350, y: 380), CGPoint(x: 400, y: 300)])
        app.pick(tool: .rectangle)
        await drag([CGPoint(x: 500, y: 300), CGPoint(x: 560, y: 350), CGPoint(x: 620, y: 380)])
        let count = app.engine.figures.count
        await wait(1500)
        app.setDrawing(false)
        Self.store.finish()
        let screens = NSScreen.screens.map(\.uuid)
        let before = screens.map { Self.store.load(display: $0).count }
        check(count == 2 && before.contains(2), "drawings are saved on their own (\(count), \(before))")

        let next = Process()
        next.executableURL = Bundle.main.executableURL
        next.arguments = ["--reopened", Self.store.folder.path(percentEncoded: false), "\(count)"]
        guard (try? next.run()) != nil else { check(false, "the app opens again"); return }
        for _ in 0..<100 where next.isRunning { await wait(100) }
        if next.isRunning { next.terminate(); check(false, "the app opened again quits"); return }
        check(next.terminationStatus == 0, "drawings are back after opening the app again")
        let after = screens.map { Self.store.load(display: $0).count }
        check(after.reduce(0, +) == before.reduce(0, +) + 1, "quitting saves the last stroke (\(before), \(after))")

        app.model.prefs.clearsOnHide = true
        Self.store.finish()
        check(!FileManager.default.fileExists(atPath: Self.store.folder.path(percentEncoded: false)), "nothing is kept when drawings are cleared on leaving")
    }

    /// Waits until every event posted so far has been handled.
    private func drainEvents() async {
        let start = ProcessInfo.processInfo.systemUptime
        var isDone = false
        while !isDone, ProcessInfo.processInfo.systemUptime - start < 10 {
            await wait(20)
            isDone = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: false) == nil
        }
        print(String(format: "events drained in %.2f s, still drawing: %@", ProcessInfo.processInfo.systemUptime - start, app.isDrawing ? "yes" : "no"))
        check(isDone, "all simulated events were handled")
        await wait(50)
    }

    /// Every action the app offers, except those that open another app or ask for a permission.
    private func randomUse() async {
        // Random copies must not read what the user copied.
        let board = NSPasteboard.withUniqueName()
        app.pasteboard = board
        defer { app.pasteboard = .general; board.releaseGlobally() }
        let commands: [KeyCommand] = Tool.allCases.map { .select($0) } + (1...9).map { .number($0, backwards: Bool.random()) }
            + [.cyclePen, .cycleArrow, .swapColor, .thinner, .thicker, .undo, .undo, .redo, .copy, .cut, .paste, .duplicate, .delete, .selectAll, .editText,
               .escape, .nudge(dx: 9, dy: -9), .toggleToolbar, .toggleBoard, .clear, .closeWindow, .previousPage, .nextPage, .nextPage]
        func point() -> CGPoint { CGPoint(x: .random(in: 0...app.panel.frame.width), y: .random(in: 0...app.panel.frame.height)) }
        for i in 0..<4000 {
            switch Int.random(in: 0..<16) {
            case 0...4: app.setDrawing(true); app.perform(commands.randomElement()!)
            case 5...6: mouse(.leftMouseDown, point(), clicks: .random(in: 1...2), flags: [[], [], .shift, .command].randomElement()!)
            case 7...10: mouse(.leftMouseDragged, point(), flags: Bool.random() ? .shift : [])
            case 11...12: mouse(.leftMouseUp, point())
            case 13: app.editor?.insertText("é ü\n漢字 ", replacementRange: NSRange(location: NSNotFound, length: 0))
            case 14:
                app.model.prefs.toolbarOrientation = .allCases.randomElement()!
                app.model.prefs.toolbarCollapsed = .random()
                app.toolbarDragBegan(point()); app.toolbarDragMoved(point()); app.toolbarDragEnded()
                app.model.isBoardPanelOpen = .random()
                app.toggleBoardResizing()
            case 15 where i % 3 == 0: app.toggleSpotlight(); app.canvasScroll(.random(in: -90...90), time: 0)
            default: app.model.prefs.alwaysOn = .random(); app.toggleDrawing(); mouse(.rightMouseDown, point())
            }
            if i % 4 == 0 { await wait(1) }
        }
        await drainEvents()
        app.setDrawing(false)
        app.model.prefs = Preferences()
        check(true, "4000 random actions without a crash")
    }

    private func click(_ p: CGPoint) async {
        mouse(.leftMouseDown, p); mouse(.leftMouseUp, p)
        await wait(120)
    }

    /// Real clicks on the toolbar and its menus.
    private func clickToolbar() async {
        for orientation in ToolbarOrientation.allCases {
            app.model.prefs = Preferences()
            app.model.prefs.toolbarOrientation = orientation
            (app.model.prefs.toolbarX, app.model.prefs.toolbarY) = (300, 200)
            app.clear()
            await wait(120)
            let horizontal = orientation == .horizontal, bar = app.toolbarHost.frame, layout = ToolbarLayout(preferences: app.model.prefs)
            let step = ToolbarLayout.item + ToolbarLayout.spacing, half = ToolbarLayout.item / 2, middle = ToolbarLayout.thickness / 2
            func point(_ along: CGFloat, _ across: CGFloat) -> CGPoint { horizontal ? CGPoint(x: bar.minX + along, y: bar.minY + across) : CGPoint(x: bar.minX + across, y: bar.minY + along) }
            let first = (horizontal ? layout.head.width : layout.head.height) + ToolbarLayout.padding + half
            func inMenu(_ entry: Int, of item: Int, count: Int, separators: Int) -> CGPoint {
                point(layout.menuOffset(index: item, count: count, separatorsBefore: separators) + ToolbarLayout.padding + half + CGFloat(entry) * step, ToolbarLayout.thickness + ToolbarLayout.menuGap + middle)
            }
            await click(point(first + step, middle))
            check(app.model.prefs.tool == .arrow && app.model.slide == .main, "\(orientation) bar: a click picks the arrow")
            await click(point(first + step, middle))
            check(app.model.slide == .shapes, "\(orientation) bar: a second click opens the shapes")
            await click(inMenu(2, of: 1, count: 7, separators: 0))
            check(app.model.prefs.tool == .rectangle && app.model.slide == .main, "\(orientation) bar: the rectangle is picked in the menu")
            let color = first + 6 * step + 1 + ToolbarLayout.spacing
            await click(point(color, middle))
            check(app.model.slide == .colors, "\(orientation) bar: the colors open")
            await click(inMenu(4, of: 6, count: 7, separators: 1))
            check(app.model.prefs.colorIndex == 4 && app.model.slide == .main, "\(orientation) bar: a color is picked")
            await click(point(color + step, middle))
            // Next to the open menu, between the bar and the edge of its area: the canvas gets the drag.
            let a = point(30, ToolbarLayout.thickness + ToolbarLayout.menuGap + 10), b = point(110, ToolbarLayout.thickness + ToolbarLayout.menuGap + 60)
            await drag([a, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), b])
            check(app.engine.figures.count == 1 && app.model.slide == .main, "\(orientation) bar: drawing next to an open menu closes it")
            app.engine.deselect(); app.engineChanged()
            await click(point(color + 2 * step + 1 + ToolbarLayout.spacing, middle))
            check(app.engine.figures.isEmpty && !app.model.canUndo == !app.engine.canUndo, "\(orientation) bar: undo")
        }
        app.model.prefs = Preferences()
    }

    /// Each screen is covered in full and keeps its own drawings.
    private func everyScreen() async {
        let screens = NSScreen.screens
        guard screens.count > 1 else { print("SKIP  several screens (only one connected)"); skipped += 1; return }
        for (i, screen) in screens.enumerated() {
            app.model.prefs.lockedDisplay = screen.uuid
            await wait(200)
            check(app.panel.frame == screen.frame, "screen \(i + 1) is covered")
            app.clear()
            await key("B")
            for n in 0...i { await drag([CGPoint(x: 300, y: 300 + CGFloat(n) * 60), CGPoint(x: 400, y: 320 + CGFloat(n) * 60), CGPoint(x: 500, y: 300 + CGFloat(n) * 60)]) }
            check(app.engine.figures.count == i + 1, "screen \(i + 1) takes drawings (\(app.engine.figures.count), tool \(app.engine.tool), drawing \(app.isDrawing), key \(app.panel.isKeyWindow))")
        }
        for (i, screen) in screens.enumerated() {
            app.model.prefs.lockedDisplay = screen.uuid
            await wait(150)
            check(app.engine.figures.count == i + 1, "screen \(i + 1) kept its own drawings (\(app.engine.figures.count))")
        }
        app.model.prefs.lockedDisplay = ""
        await wait(150)
    }

    func drawWindows() {
        Task {
            app.model.isBoardPanelOpen = true
            var views = (0..<4).map { ("settings-\($0)", AnyView(SettingsView(app: app, tab: $0))) }
            views.append(("board", AnyView(BoardPanel(app: app).padding())))
            app.model.selection = [Figure(kind: .rectangle, points: [.zero, CGPoint(x: 9, y: 9)])]
            views.append(("figure-fill", AnyView(FigureBar(app: app, menu: .fill).frame(width: 420, height: 100))))
            views.append(("figure-group", AnyView(GroupBarPreview(app: app))))
            for scheme in [ColorScheme.light, .dark] {
                views.append(("welcome-\(scheme)", AnyView(WelcomeView(app: app).padding(24).background(scheme == .dark ? Color(white: 0.25) : Color(red: 0.75, green: 0.84, blue: 0.93)).environment(\.colorScheme, scheme))))
            }
            for (name, content) in views {
                let window = NSWindow(contentViewController: NSHostingController(rootView: content))
                window.appearance = NSAppearance(named: name.hasSuffix("dark") ? .darkAqua : .aqua)
                window.layoutIfNeeded()
                await wait(300)
                guard let folder, let view = window.contentView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
            }
            await drawToolbars()
            if let folder, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 192, pixelsHigh: 192, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
                let logo = LogoButton(app: app)
                rep.size = logo.bounds.size
                logo.cacheDisplay(in: logo.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "logo.png"))
            }
            exit(0)
        }
    }

    /// Every state of the toolbar on one picture, light then dark.
    private func drawToolbars() async {
        guard let folder else { return }
        for dark in [false, true] {
            var pictures: [(NSImage, CGSize)] = []
            func add(_ change: (Model) -> Void) async {
                app.model.slide = .main; app.model.hintsShowLetters = nil; app.model.menuOpensBefore = false; app.model.canUndo = true
                app.model.prefs = Preferences()
                change(app.model)
                let host = NSHostingView(rootView: ToolbarView(app: app).padding(20).background(dark ? Color(white: 0.25) : Color(red: 0.75, green: 0.84, blue: 0.93)).environment(\.colorScheme, dark ? .dark : .light))
                host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                host.frame.size = host.fittingSize
                await wait(80)
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
                host.cacheDisplay(in: host.bounds, to: rep)
                let image = NSImage(size: host.bounds.size); image.addRepresentation(rep)
                pictures.append((image, host.bounds.size))
            }
            await add { _ in }
            await add { $0.prefs.tool = .rectangle; $0.prefs.lastShape = .rectangle; $0.canUndo = false }
            for slide in [Slide.brushes, .shapes, .colors, .widths] { await add { $0.slide = slide } }
            await add { $0.slide = .shapes; $0.menuOpensBefore = true; $0.prefs.toolbarReversed = true }
            await add { $0.hintsShowLetters = true }
            await add { $0.prefs.toolbarCollapsed = true }
            await add { $0.prefs.toolbarOrientation = .vertical }
            await add { $0.prefs.toolbarOrientation = .vertical; $0.slide = .colors; $0.prefs.tool = .laser }
            await add { $0.prefs.toolbarOrientation = .vertical; $0.prefs.toolbarReversed = true; $0.prefs.toolbarCollapsed = true }
            // Wide ones in two columns, then the vertical ones side by side.
            let width: CGFloat = 1060
            var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, places: [CGRect] = []
            for (_, size) in pictures {
                if x + size.width > width { x = 0; y += line; line = 0 }
                places.append(CGRect(x: x, y: y, width: size.width, height: size.height)); x += size.width; line = max(line, size.height)
            }
            let height = y + line
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * 2), pixelsHigh: Int(height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            rep.size = CGSize(width: width, height: height)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            (dark ? NSColor(white: 0.25, alpha: 1) : NSColor(srgbRed: 0.75, green: 0.84, blue: 0.93, alpha: 1)).setFill()
            CGRect(x: 0, y: 0, width: width, height: height).fill()
            for ((image, _), place) in zip(pictures, places) { image.draw(in: CGRect(x: place.minX, y: height - place.maxY, width: place.width, height: place.height)) }
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: dark ? "toolbar-dark.png" : "toolbar-light.png"))
        }
    }

    private func pictureOfSettings() async {
        app.openSettings()
        await wait(500)
        if let folder, let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }), let view = window.contentView?.superview,
           let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "5-settings.png"))
            window.close()
        } else if folder != nil { check(false, "settings window opens") }
        await wait(100)
    }

    private func steps() async {
        let engine = app.engine
        let symbols = Tool.allCases.map(\.symbol) + StampMark.allCases.map(\.symbol) + BoardPattern.allCases.map(\.symbol)
            + ["cursorarrow", Tool.numberSymbol, "trash", "plus.square.on.square", "character.cursor.ibeam", "slider.horizontal.3"]
        for s in symbols where NSImage(systemSymbolName: s, accessibilityDescription: nil) == nil { check(false, "missing symbol \(s)") }
        let frontBefore = NSWorkspace.shared.frontmostApplication
        app.begin()
        await wait(400)
        await closeWelcome()
        checkOnScreen(app.panel.isVisible && app.panel.isKeyWindow, "draw mode shows a window that has the keyboard")
        check(app.panel.frame == app.panel.screen?.frame, "the window covers the screen, menu bar included")
        // isActive is true as soon as the panel has the keyboard, so only the frontmost app tells.
        check(NSWorkspace.shared.frontmostApplication == frontBefore, "the app in use stays in front")

        await key("B")
        await drag((0..<60).map { CGPoint(x: 300 + CGFloat($0) * 6, y: 300 + 60 * sin(CGFloat($0) / 6)) })
        check(engine.figures.count == 1 && engine.figures[0].kind == .brush, "brush stroke")
        await key("R")
        await drag([CGPoint(x: 300, y: 450), CGPoint(x: 400, y: 500), CGPoint(x: 520, y: 580)])
        await key("O")
        await drag([CGPoint(x: 560, y: 450), CGPoint(x: 700, y: 500), CGPoint(x: 720, y: 560)], flags: .shift)
        check(engine.figures.last.map { abs($0.bounds.width - $0.bounds.height) < 0.5 } == true, "⇧ draws a circle")
        await key("A")
        await drag([CGPoint(x: 800, y: 300), CGPoint(x: 900, y: 350), CGPoint(x: 1000, y: 420)])
        await key("S")
        await drag([CGPoint(x: 850, y: 520), CGPoint(x: 900, y: 520), CGPoint(x: 950, y: 500)])
        check(engine.figures.count == 5, "five figures")

        await key("T")
        mouse(.leftMouseDown, CGPoint(x: 300, y: 660)); mouse(.leftMouseUp, CGPoint(x: 300, y: 660))
        await wait()
        check(app.editor != nil && app.panel.firstResponder === app.editor, "text editor opens")
        app.editor?.insertText("Été à la plage", replacementRange: NSRange(location: NSNotFound, length: 0))
        await key("B", text: "b")
        check(app.editor?.string == "Été à la plageb" && app.model.prefs.tool == .text, "letters are typed, not used as shortcuts")
        picture("1-editing")
        await key(Key.escape)
        check(app.editor == nil && engine.figures.last?.text == "Été à la plageb", "Esc keeps the text")

        await key("R")
        mouse(.leftMouseDown, CGPoint(x: 400, y: 450)); mouse(.leftMouseUp, CGPoint(x: 400, y: 450))
        await wait(150)
        check(app.model.selection.map(\.kind) == [.rectangle], "a click on a shape selects it")
        picture("2-selection")
        await key("D", .command)
        check(engine.figures.count == 7, "⌘D duplicates")
        await key(Key.right, .shift)
        await key(Key.delete)
        check(engine.figures.count == 6, "delete")
        await key("Z", .command); await key("Z", .command); await key("Z", .command)
        check(engine.figures.count == 6, "⌘Z three times")
        await key("Z", [.command, .shift])
        check(engine.figures.count == 7, "⇧⌘Z")
        await key("Z", .command)

        await key("E")
        await drag([CGPoint(x: 800, y: 480), CGPoint(x: 850, y: 520), CGPoint(x: 860, y: 540)])
        check(engine.figures.count == 5, "eraser")
        await key("L")
        await drag((0..<40).map { CGPoint(x: 300 + CGFloat($0) * 8, y: 740) })
        check(!engine.lasers.isEmpty, "laser is visible")
        await wait(2400)
        checkOnScreen(engine.lasers.isEmpty && !engine.needsTick, "laser disappears and animation stops")

        await key("3"); check(app.model.prefs.tool == .text, "3 picks the third tool")
        await key("1"); check(app.model.prefs.tool == .brush, "1 picks the brush")
        await key("1"); check(app.model.prefs.tool == .pen, "1 again picks the next one")
        await key("X"); check(app.model.prefs.colorIndex == 2, "X swaps the color")
        await key("]"); check(app.model.prefs.widthIndex == 3, "] is thicker")

        await key("E", .command)
        await wait(100)
        check(app.model.prefs.showsBoard, "whiteboard")
        app.model.prefs.boardPattern = .grid
        app.model.isBoardPanelOpen = true
        await wait(200)
        picture("3-board")
        app.toggleBoardResizing()
        await wait()
        app.toggleBoardResizing()
        app.model.isBoardPanelOpen = false
        await key("E", .command)
        check(!app.model.prefs.showsBoard, "whiteboard hidden")
        for orientation in ToolbarOrientation.allCases {
            for slide in [Slide.main, .brushes, .shapes, .colors, .widths] {
                app.model.prefs.toolbarOrientation = orientation
                app.model.slide = slide
                app.model.hintsShowLetters = slide == .main ? true : false
                await wait(80)
                picture("4-toolbar-\(orientation)-\(slide)")
            }
        }
        app.model.slide = .main
        app.model.hintsShowLetters = nil
        app.model.prefs.toolbarOrientation = .horizontal

        app.model.prefs.alwaysOn = true
        app.setDrawing(false)
        await wait(150)
        check(app.panel.isVisible && app.panel.ignoresMouseEvents && !app.panel.isKeyWindow, "always-on: visible, clicks go through")
        let logo = NSApp.windows.first { $0.isVisible && $0.contentView is LogoButton }
        check(logo != nil && NSImage(named: "Logo") != nil, "always-on: the logo is on screen")
        _ = logo?.contentView?.accessibilityPerformPress()
        await wait(100)
        checkOnScreen(app.panel.isKeyWindow && !app.panel.ignoresMouseEvents, "the logo draws again")
        check(logo?.isVisible == false, "the logo leaves while drawing")
        app.model.prefs.alwaysOn = false

        await key(Key.escape); await key(Key.escape)
        check(!app.isDrawing && !app.panel.isVisible, "Esc twice leaves")
        check(NSWorkspace.shared.frontmostApplication == frontBefore, "the app in use has the focus back")

        for _ in 0..<60 { app.toggleDrawing(); await wait(8) }
        check(!app.isDrawing, "sixty quick switches")
        app.setDrawing(true)
        await wait(200)
        check(engine.figures.count == 5, "drawings are kept")

        await key("A", .command)
        check(app.model.selection.count == 5, "⌘A selects everything")
        picture("7-group")
        let bounds = engine.selectedBounds
        await drag([CGPoint(x: bounds.midX, y: bounds.midY), CGPoint(x: bounds.midX + 30, y: bounds.midY), CGPoint(x: bounds.midX + 60, y: bounds.midY + 20)])
        check(abs(engine.selectedBounds.minX - bounds.minX - 60) < 0.01 && engine.figures.count == 5, "the group moves together")
        await key("Z", .command)
        await key("B")
        await drag([CGPoint(x: 250, y: 200), CGPoint(x: 400, y: 300), CGPoint(x: 740, y: 600)], flags: .command)
        check(app.model.selection.count >= 2 && engine.figures.count == 5, "⌘ drag selects in a frame without drawing (\(app.model.selection.count))")
        await key(Key.escape)
        check(!engine.hasSelection && app.isDrawing, "Esc leaves the selection")
        await key("N")
        for x in [700, 760, 820] as [CGFloat] { await click(CGPoint(x: x, y: 640)) }
        check(engine.figures.suffix(3).map(\.stampNumber) == [1, 2, 3] && engine.figures.last?.stampMark == .number, "N: each click places the next number")
        await key("S")
        check(app.model.prefs.tool == .stamp && engine.stampMark == .cross, "S goes back to the marks")
        for _ in 0..<3 { await key("Z", .command) }

        await checkHotKeys()
        await checkSpotlight()
        await checkPaste()
        await checkPages()
        await pickArea()
        await exportDrawings()
        app.panel.makeKey()
        await clickToolbar()
        await everyScreen()
        await randomUse()
        app.setDrawing(true)
        await wait(100)

        // ROUNDS=8 repeats the random actions, to catch what fails only now and then.
        await everyScreen()
        for _ in 1..<max(1, Int(ProcessInfo.processInfo.environment["ROUNDS"] ?? "") ?? 1) {
            await randomUse()
            app.setDrawing(true)
            await wait(100)
            await everyScreen()
        }

        // Performance.
        check(app.isDrawing, "still drawing after the random actions")
        await key("K", .command)
        check(engine.figures.isEmpty, "⌘K clears")
        print(String(format: "memory after the checks: %.0f MB", Self.footprint))
        for r in 0..<10 {
            for tool in [Tool.brush, .pen, .rectangle, .arrow] {
                app.pick(tool: tool)
                let y = 80 + CGFloat(r) * 70
                engine.pointerDown(at: CGPoint(x: 200, y: y), time: 0)
                for i in 0..<200 { engine.pointerDragged(to: CGPoint(x: 200 + CGFloat(i) * 5, y: y + 30 * sin(CGFloat(i) / 9)), time: 0) }
                engine.pointerUp(at: CGPoint(x: 1200, y: y), time: 0)
            }
        }
        await key("B")
        await wait(300)
        let frames = FrameCounter(view: app.canvas)
        let cpu = Self.cpuTime, start = ProcessInfo.processInfo.systemUptime
        mouse(.leftMouseDown, CGPoint(x: 200, y: 400))
        for i in 0..<1500 {
            let a = CGFloat(i) / 40
            mouse(.leftMouseDragged, CGPoint(x: 700 + 400 * cos(a) * (1 - CGFloat(i) / 3000), y: 450 + 300 * sin(a * 1.3)))
            await wait(2)
        }
        mouse(.leftMouseUp, CGPoint(x: 700, y: 450))
        await wait()
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        print(String(format: "long stroke over 40 figures: %.0f %% CPU, %@", (Self.cpuTime - cpu) / elapsed * 100, frames.stop()))
        let idle = Self.cpuTime
        await wait(3000)
        print(String(format: "idle in draw mode: %.2f %% CPU, %.0f MB", (Self.cpuTime - idle) / 3 * 100, Self.footprint))
        app.setDrawing(false)
        await pictureOfSettings()
        let hidden = Self.cpuTime
        await wait(3000)
        print(String(format: "hidden: %.2f %% CPU, %.0f MB", (Self.cpuTime - hidden) / 3 * 100, Self.footprint))
    }
}

/// A rectangle and a stroke, which have only the color and the size in common.
private struct GroupBarPreview: View {
    let app: AppController
    var body: some View {
        FigureBar(app: app, menu: .color).frame(width: 420, height: 100)
            .onAppear { app.model.selection = [Figure(kind: .rectangle, points: [.zero, CGPoint(x: 9, y: 9)]), Figure(kind: .brush, points: [.zero])] }
    }
}

/// Counts late frames on the main thread.
private final class FrameCounter: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var intervals: [Double] = []

    init(view: NSView) {
        super.init()
        link = view.displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if last > 0 { intervals.append((now - last) * 1000) }
        last = now
    }

    func stop() -> String {
        link?.invalidate()
        let sorted = intervals.sorted()
        guard !sorted.isEmpty else { return "no frames" }
        return String(format: "%d frames, median %.1f ms, 99%% under %.1f ms, worst %.1f ms", sorted.count, sorted[sorted.count / 2], sorted[sorted.count * 99 / 100], sorted[sorted.count - 1])
    }
}
#endif
