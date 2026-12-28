import CoreGraphics
import Foundation
import Testing
@testable import GribouyCore

struct PreferencesTests {
    @Test func roundTrip() throws {
        var p = Preferences()
        p.tool = .stamp
        p.clearShortcut = nil
        p.toggleShortcut = Shortcut("é", [.control])
        p.boardOpacity = 0.4
        p.visibleTools = [.pen, .arrow, .text]
        let copy = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p))
        #expect(copy == p)
    }

    @Test func damagedValuesFallBack() throws {
        let json = #"{"tool":"nope","colorIndex":99,"palette":["zzz"],"swapColors":[1],"boardWidth":-4,"laserDuration":"x","lastBrush":"text","visibleTools":[],"toggleShortcut":5,"toolbarX":1e99}"#
        let p = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        #expect(p.tool == .brush && p.colorIndex == 6 && p.palette == Palette.defaults && p.swapColors == [1, 2])
        #expect(p.boardWidth == 0.1 && p.laserDuration == 2 && p.lastBrush == .brush && p.toggleShortcut == .defaultToggle)
        #expect(p.visibleTools == Tool.allCases && p.toolbarX == 20_000)
        #expect(try JSONDecoder().decode(Preferences.self, from: Data("[]".utf8)) == Preferences())
    }

    @Test func toolbarKeepsThreeGroups() {
        var p = Preferences()
        #expect(p.toolbarItems.count == 8)
        for tools in [Tool.brushes, [.text], [.laser]] {
            let done = p.setVisible(false, tools: tools)
            #expect(done)
        }
        let refused = !p.setVisible(false, tools: [.eraser])
        #expect(refused)
        #expect(p.toolbarItems == [.shapes, .tool(.highlighter), .tool(.eraser), .color, .width])
        _ = p.setVisible(false, tools: [.arrow])
        #expect(p.shownShape == .flatArrow)
    }

    @Test func spotlightCoversTheScreenOnce() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        for center in [pt(700.4, 400.7), pt(0, 0), pt(1512, 982), pt(-3000, 50), pt(20, 5000)] {
            for radius in [50, 160.3, 600] as [CGFloat] {
                let layout = SpotlightLayout(center: center, radius: radius, screen: screen)
                let parts = layout.sides + [layout.hole.intersection(screen)].filter { !$0.isNull }
                #expect(parts.allSatisfy { $0.width >= 0 && $0.height >= 0 && screen.contains($0) || $0.isEmpty })
                #expect(parts.reduce(0) { $0 + $1.width * $1.height } == screen.width * screen.height)
                #expect(layout.hole.width == layout.hole.height)
            }
        }
        #expect(SpotlightLayout.resized(160, by: 10) > 160 && SpotlightLayout.resized(160, by: -10) < 160)
        #expect(SpotlightLayout.resized(600, by: 1e9) == 600 && SpotlightLayout.resized(50, by: -.infinity) == 50)
    }

    @Test func versionsAreCompared() throws {
        func v(_ s: String) throws -> Version { try #require(Version(s)) }
        #expect(try v("v1.10.0") > v("1.9.9") && v("1.6") == v("1.6.0") && v("1.6.0") < v("1.6.0.1") && v("v2").description == "2")
        for bad in ["", "v", "1..2", "1.2-beta", "1.2.3.4.5", "-1", "1.٣", "99999999999"] { #expect(Version(bad) == nil, "\(bad)") }
        #expect(Version.latest(fromRelease: Data(#"{"tag_name":"v1.7.0","draft":false}"#.utf8)) == (try v("1.7.0")))
        for bad in ["", "{}", #"{"tag_name":3}"#, #"{"message":"rate limit"}"#] { #expect(Version.latest(fromRelease: Data(bad.utf8)) == nil) }
        #expect(!Preferences().checksForUpdates)
    }

    @Test func captureAreaBecomesPixels() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(CaptureArea.between(pt(300, 200), pt(100, 50), in: screen) == CGRect(x: 100, y: 50, width: 200, height: 150))
        #expect(CaptureArea.between(pt(100, 50), pt(102, 400), in: screen) == nil)
        #expect(CaptureArea.between(pt(1500, 900), pt(9999, 9999), in: screen) == CGRect(x: 1500, y: 900, width: 12, height: 82))
        let image = CGSize(width: 3024, height: 1964)
        #expect(CaptureArea.pixels(CGRect(x: 100, y: 50, width: 200, height: 150), screen: screen.size, image: image) == CGRect(x: 200, y: 100, width: 400, height: 300))
        #expect(CaptureArea.pixels(screen, screen: screen.size, image: image) == CGRect(origin: .zero, size: image))
    }

    @Test func newGlobalShortcutsRespectOlderSettings() throws {
        func decoded(_ change: (inout Preferences) -> Void, without keys: [String]) throws -> Preferences {
            var p = Preferences()
            change(&p)
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any])
            for key in keys { json[key] = nil }
            return try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let new = ["screenshotShortcut", "zoomShortcut"]
        let old = try decoded({ _ in }, without: new)
        #expect(old.screenshotShortcut == .defaultScreenshot && old.zoomShortcut == .defaultZoom)
        let taken = try decoded({ $0.clearShortcut = .defaultZoom }, without: new)
        #expect(taken.clearShortcut == .defaultZoom && taken.zoomShortcut == nil && taken.screenshotShortcut == .defaultScreenshot)
        let removed = try decoded({ $0.zoomShortcut = nil; $0.screenshotShortcut = Shortcut("5", [.command, .option]) }, without: [])
        #expect(removed.zoomShortcut == nil && removed.screenshotShortcut == Shortcut("5", [.command, .option]))
        #expect(KeyCommand.resolve(key: "5", modifiers: [.command, .option], preferences: removed) == .screenshot)
        #expect(KeyCommand.resolve(key: "M", modifiers: [.control, .option], preferences: Preferences()) == .zoom)
        #expect(Preferences().otherShortcuts(than: \.zoomShortcut).count == 6)
        #expect(!Preferences().otherShortcuts(than: \.zoomShortcut).contains(.defaultZoom))
    }

    @Test func shortcuts() {
        let p = Preferences()
        func resolve(_ k: String, _ m: Modifiers = []) -> KeyCommand? { .resolve(key: k, modifiers: m, preferences: p) }
        #expect(resolve("a") == .cycleArrow && resolve("k", .command) == .clear && resolve("z", [.command, .shift]) == .redo)
        #expect(resolve("3") == .number(3, backwards: false) && resolve("3", .shift) == .number(3, backwards: true))
        #expect(resolve("0") == nil && resolve("j") == nil && resolve("b", .command) == nil && resolve("b", .option) == nil)
        #expect(Shortcut("G", []).problem(others: []) == .needsModifier)
        #expect(Shortcut("G", .shift).problem(others: []) == .needsModifier)
        #expect(Shortcut("C", .command).problem(others: []) == .reserved)
        #expect(Shortcut("K", .command).problem(others: [.defaultClear]) == .alreadyUsed)
        #expect(Shortcut("G", .command).problem(others: [nil]) == nil)
        #expect(Shortcut.defaultToggle.label == "⇧⌘A")
    }

    @Test func toolbarStaysOnScreen() {
        let area = CGRect(x: 0, y: 30, width: 1440, height: 800)
        for orientation in ToolbarOrientation.allCases {
            for reversed in [false, true] {
                for collapsed in [false, true] {
                    var p = Preferences()
                    (p.toolbarOrientation, p.toolbarReversed, p.toolbarCollapsed) = (orientation, reversed, collapsed)
                    let layout = ToolbarLayout(preferences: p)
                    for origin in [pt(-500, -500), pt(5000, 5000), pt(700, 400)] {
                        #expect(area.contains(layout.frame(headAt: layout.fit(origin, in: area))))
                    }
                    let tiny = CGRect(x: 0, y: 0, width: 120, height: 100)
                    #expect(tiny.contains(CGRect(origin: layout.fit(pt(900, 900), in: tiny), size: layout.head)))
                }
            }
        }
        var layout = ToolbarLayout(preferences: Preferences())
        #expect(layout.shouldReverse(headAt: pt(1300, 100), in: area) && !layout.shouldReverse(headAt: pt(20, 100), in: area))
        layout.isReversed = true
        #expect(layout.shouldReverse(headAt: pt(700, 100), in: area))
        #expect(layout.snap(pt(12, 40), in: area) == pt(10, 40))
    }
    @Test func toolbarMenusStayAlongTheBar() {
        for orientation in ToolbarOrientation.allCases {
            for reversed in [false, true] {
                var p = Preferences()
                (p.toolbarOrientation, p.toolbarReversed) = (orientation, reversed)
                for tools in [[], Tool.brushes, [.text], [.laser]] as [[Tool]] {
                    _ = p.setVisible(false, tools: tools)
                    let layout = ToolbarLayout(preferences: p), length = max(layout.size.width, layout.size.height)
                    for (index, count) in [(0, 3), (1, 7), (p.toolbarItems.count - 2, Palette.count), (p.toolbarItems.count - 1, 5)] {
                        let offset = layout.menuOffset(index: index, count: count, separatorsBefore: 1)
                        #expect(offset >= 0 && offset + ToolbarLayout.menuLength(count) <= length)
                    }
                }
            }
        }
        let layout = ToolbarLayout(preferences: Preferences()), area = CGRect(x: 0, y: 30, width: 1440, height: 800)
        #expect(!layout.menuOpensBefore(CGRect(x: 10, y: 40, width: 400, height: 48), in: area))
        #expect(layout.menuOpensBefore(CGRect(x: 10, y: 772, width: 400, height: 48), in: area))
    }

    @Test func boardStaysOnScreen() {
        let area = CGRect(x: 100, y: 50, width: 1000, height: 700)
        for ex in -1...1 { for ey in -1...1 { for d in [pt(-5000, -5000), pt(5000, 5000), pt(30, -20)] {
            let r = BoardLayout.resize(CGRect(x: 200, y: 100, width: 500, height: 400), edgeX: ex, edgeY: ey, by: d, in: area)
            #expect(area.insetBy(dx: -0.01, dy: -0.01).contains(r) && r.width >= 349.9 && r.height >= 349.9)
        } } }
        let small = CGRect(x: 0, y: 0, width: 200, height: 200)
        #expect(BoardLayout.frame(Preferences(), in: small) == small)
        var p = Preferences()
        BoardLayout.store(CGRect(x: 300, y: 100, width: 500, height: 400), in: area, to: &p)
        #expect(abs(BoardLayout.frame(p, in: area).minX - 300) < 0.01)
    }

    @Test func zoomStaysInsideTheImage() {
        let v = CGSize(width: 1000, height: 600)
        for zoom in Constants.zoomLevels + [1] {
            for f in [pt(0, 0), pt(1000, 600), pt(500, 300), pt(-50, 900)] {
                let o = ZoomLayout.offset(focus: f, zoom: zoom, viewport: v)
                #expect(o.x >= 0 && o.y >= 0 && o.x <= 1000 * (zoom - 1) + 0.01 && o.y <= 600 * (zoom - 1) + 0.01)
            }
        }
        #expect(ZoomLayout.offset(focus: pt(500, 300), zoom: 2, viewport: v) == pt(500, 300))
    }

    @Test func textWrapping() {
        let lines = fakeMeasure.lines("un deux trois", widthIndex: 0, wrappedTo: 70)
        #expect(lines == ["un deux", "trois"])
        #expect(fakeMeasure.lines("abcdefghij", widthIndex: 0, wrappedTo: 40) == ["abcd", "efgh", "ij"])
        #expect(fakeMeasure.lines("a\n\nb", widthIndex: 0, wrappedTo: 40) == ["a", "", "b"])
        #expect(fakeMeasure.lines("abc", widthIndex: 0, wrappedTo: 0) == ["a", "b", "c"])
        #expect(fakeMeasure.size("", widthIndex: 0).height == 25)
    }

    @Test func colors() {
        #expect(RGB(hex: "#529BE0")?.hex == "#529BE0" && RGB(hex: "12345") == nil && RGB(hex: "#GG0000") == nil)
        #expect(RGB(1, 1, 1).isLight && !RGB(0, 0, 0).isLight)
        for h in stride(from: -720.0, through: 720, by: 7) {
            let c = RGB.rainbow(h)
            #expect([c.r, c.g, c.b].allSatisfy { (0.31...0.89).contains($0) })
        }
    }
}
