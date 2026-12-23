import AppKit
import Testing
@testable import hop

struct ShelfTests {
    /// Swings between two x positions, `step` points per sample, 10 ms apart.
    private func swing(_ detector: inout ShakeDetector, amplitude: CGFloat, swings: Int, step: CGFloat = 8,
                       start: TimeInterval = 0, interval: TimeInterval = 0.01) -> Bool {
        var x: CGFloat = 500, t = start, dir: CGFloat = 1
        if detector.add(x: x, time: t) { return true }
        for _ in 0..<swings {
            var moved: CGFloat = 0
            while moved < amplitude {
                x += dir * step
                moved += step
                t += interval
                if detector.add(x: x, time: t) { return true }
            }
            dir = -dir
        }
        return false
    }

    @Test func quickShakeFiresAndResets() {
        var d = ShakeDetector(sensitivity: .medium)
        let r1 = swing(&d, amplitude: 80, swings: 5)
        #expect(r1)
        // Reset after firing: a single small move does not fire again.
        let again = d.add(x: 10, time: 10)
        #expect(!again)
    }

    @Test func steadyDragAndSmallWobbleDoNotShake() {
        var straight = ShakeDetector(sensitivity: .high)
        let r2 = swing(&straight, amplitude: 2000, swings: 1)
        #expect(!r2)
        var wobble = ShakeDetector(sensitivity: .medium)
        let r3 = swing(&wobble, amplitude: 16, swings: 20, step: 4)
        #expect(!r3)
    }

    @Test func slowSwingsDoNotShake() {
        var d = ShakeDetector(sensitivity: .medium)
        // 80 pt swings at 8 pt per 100 ms: one reversal per second, outside the window.
        let r4 = swing(&d, amplitude: 80, swings: 8, interval: 0.1)
        #expect(!r4)
    }

    @Test func sensitivityChangesHowMuchCounts() {
        var high = ShakeDetector(sensitivity: .high)
        let r5 = swing(&high, amplitude: 32, swings: 3, step: 4)
        #expect(r5)
        var low = ShakeDetector(sensitivity: .low)
        let r6 = swing(&low, amplitude: 32, swings: 6, step: 4)
        #expect(!r6)
    }

    @Test func modifierSpecs() {
        #expect(DragWatcher.modifiers("shift") == [.shift])
        #expect(DragWatcher.modifiers("ctrl+Alt") == [.control, .option])
        #expect(DragWatcher.modifiers("") == [])
        #expect(DragWatcher.modifiers("none") == [])
        #expect(DragWatcher.modifiers("shift+banana") == nil)
    }

    @Test func textBecomesLinkOnlyWhenItIsOneWebURL() {
        #expect(ShelfItem.classify("https://example.com/a?b=1").kind == .link)
        #expect(ShelfItem.classify("  http://x.org  ").value == "http://x.org")
        #expect(ShelfItem.classify("see https://example.com").kind == .text)
        #expect(ShelfItem.classify("mailto:me@example.com").kind == .text)
        #expect(ShelfItem.classify("hello").kind == .text)
    }

    @Test func titlesAndSummary() {
        #expect(ShelfItem.link("https://github.com/example/hop").title == "github.com/example/hop")
        #expect(ShelfItem.link("https://example.com/").title == "example.com")
        #expect(ShelfItem.text("\n  first line \nsecond").title == "first line")
        let items: [ShelfItem] = [.file("/a"), .file("/b"), .link("https://x.org"), .text("t")]
        #expect(ShelfStackTile.summary(items) == "2 files · 1 link · 1 text")
        #expect(ShelfItem.file("/a").sameContent(as: .file("/a")))
        #expect(!ShelfItem.file("/a").sameContent(as: .text("/a")))
    }

    @Test func readsFilesBeforeTextFromAPasteboard() {
        let pb = NSPasteboard(name: .init("hop.tests.shelf"))
        pb.clearContents()
        pb.writeObjects([URL(fileURLWithPath: "/tmp") as NSURL])
        #expect(ShelfItem.items(from: pb).map(\.kind) == [.file])
        pb.clearContents()
        pb.setString("https://example.com", forType: .string)
        #expect(ShelfItem.items(from: pb).map(\.kind) == [.link])
        pb.clearContents()
        pb.setString("   ", forType: .string)
        #expect(ShelfItem.items(from: pb).isEmpty)
        pb.releaseGlobally()
    }

    @MainActor @Test func summonMovesTheOpenShelfToThePointer() async throws {
        let screen = try #require(NSScreen.main).visibleFrame
        let controller = ShelfController(settings: AppSettings(url: URL(fileURLWithPath: "/nonexistent/config.json5")))
        let target = NSPoint(x: screen.maxX - 250, y: screen.midY)
        #expect(!controller.summon(to: target))
        let shelf = controller.newShelf(at: NSPoint(x: screen.minX + 200, y: screen.midY))
        defer { controller.closeAll() }
        #expect(!shelf.panel.frame.contains(target))
        #expect(controller.summon(to: target))
        #expect(shelf.restingFrame == shelf.frame(beside: target))
        #expect(controller.shelves.count == 1)
        // Already under the pointer: stays put.
        let frame = shelf.restingFrame
        #expect(controller.summon(to: NSPoint(x: shelf.restingFrame.midX, y: shelf.restingFrame.midY)))
        #expect(shelf.restingFrame == frame)
        // Called again in the middle of the slide: goes to the newer place and ends there.
        let back = NSPoint(x: screen.minX + 200, y: screen.midY)
        #expect(controller.summon(to: back))
        let end = shelf.restingFrame
        #expect(end == shelf.frame(beside: back) && end != frame)
        try await Task.sleep(for: .milliseconds(600))
        #expect(shelf.panel.frame == end)
    }

    @Test func trailCatchesUpAtAnyTickRate() {
        let goal = CGPoint(x: 1000, y: -400)
        var fast = Trail(at: .zero), slow = Trail(at: .zero)
        for _ in 0..<12 { fast.step(toward: goal, elapsed: 0.01) }
        for _ in 0..<4 { slow.step(toward: goal, elapsed: 0.03) }
        #expect(abs(fast.position.x - slow.position.x) < 0.01)
        #expect(fast.position.x > 800 && fast.position.x < 1000)
        for _ in 0..<100 { fast.step(toward: goal, elapsed: 0.01) }
        #expect(abs(fast.position.x - 1000) < 0.5 && abs(fast.position.y + 400) < 0.5)
        slow.step(toward: goal, elapsed: .infinity)
        #expect(slow.position == goal)
    }

    @Test func travelsNextToThePointerInsideTheScreen() {
        let screen = NSRect(x: -1000, y: 100, width: 1000, height: 800), size = NSSize(width: 272, height: 160)
        let frame = { Shelf.frame(beside: $0, size: size, in: screen) }
        let middle = NSPoint(x: -600, y: 500)
        #expect(frame(middle).minX == -576 && frame(middle).maxY == 524)
        // No room on the right: the other side.
        #expect(frame(NSPoint(x: -100, y: 500)).maxX == -124)
        for x in stride(from: -999.0, through: -1, by: 37) {
            for y in stride(from: 101.0, through: 899, by: 37) {
                let point = NSPoint(x: x, y: y)
                #expect(screen.contains(frame(point)) && !frame(point).contains(point))
            }
        }
    }

    @Test func everyPressOfTheModifierCountsOnce() {
        var press = PressDetector()
        let fired = [true, true, false, false, true, true, false, true].map { press.update($0) }
        #expect(fired == [true, false, false, false, true, false, false, true])
    }

    @Test func configDefaultsAndOverrides() throws {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        let defaults = try decoder.decode(HopConfig.self, from: Data("{}".utf8)).shelf
        #expect(defaults.enabled && defaults.shake && defaults.modifier == "shift" && defaults.shakeSensitivity == .medium)
        let custom = try decoder.decode(HopConfig.self, from: Data("{shelf: {shake: false, shakeSensitivity: 'high', modifier: '', hotkey: 'hyper+d'}}".utf8)).shelf
        #expect(!custom.shake && custom.shakeSensitivity == .high && custom.modifier.isEmpty && custom.hotkey == "hyper+d")
        // The template parses and keeps the defaults.
        #expect(try decoder.decode(HopConfig.self, from: Data(AppSettings.template.utf8)).shelf == HopConfig.Shelf())
    }
}
