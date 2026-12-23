import AppKit
import os

/// Every open shelf, how they open (a shake or the modifier while dragging, hotkeys,
/// commands, `hop shelf`) and the recently closed ones you can bring back.
final class ShelfController {
    private static let recentLimit = 10

    private let settings: AppSettings
    private var config: HopConfig.Shelf { settings.data.shelf }
    private let watcher = DragWatcher()
    private(set) var shelves: [Shelf] = [] {
        didSet { watcher.canSummon = !shelves.isEmpty }
    }
    /// Closed shelves' contents, newest first.
    private(set) var recent: [[ShelfItem]] = []
    private let store = JSONStore<[[ShelfItem]]>(url: AppPaths.file("shelves.json"))
    private var dropCheck: Timer?
    private var follow: Timer?
    /// A shelf opened or closed (root commands depend on it).
    var onChange: (() -> Void)?

    init(settings: AppSettings) {
        self.settings = settings
        recent = store.load() ?? []
        watcher.onActivate = { [weak self] point in self?.dragActivated(at: point) }
        watcher.onSummon = { [weak self] point in
            guard let self, self.follow == nil else { return }
            self.summon(to: point)
            self.followPointer(dragging: false)
        }
        watcher.onDragEnd = { [weak self] in self?.dragEnded() }
        ShelfItem.pruneDrops(olderThan: 7, keeping: Set(recent.flatMap { $0.map(\.value) }))
    }

    /// Starts or stops watching drags to match the config.
    func apply(_ config: HopConfig.Shelf) {
        var c = DragWatcher.Config()
        c.shake = config.shake
        c.sensitivity = config.shakeSensitivity
        c.modifiers = DragWatcher.modifiers(config.modifier) ?? []
        c.ignoreApps = Set(config.ignoreApps)
        watcher.config = c
        if DragWatcher.modifiers(config.modifier) == nil {
            Log.app.error("shelf.modifier: unknown \(config.modifier, privacy: .public), modifier activation off")
        }
        let watch = config.enabled && (c.shake || !c.modifiers.isEmpty)
        if watch { watcher.start() } else { watcher.stop() }
        if !config.enabled { closeAll() }
    }

    // MARK: - Opening

    @discardableResult
    func newShelf(_ items: [ShelfItem] = [], at point: NSPoint? = nil) -> Shelf {
        let shelf = Shelf()
        shelf.keepAfterDragOut = { [weak self] in self?.config.keepAfterDragOut ?? false }
        shelf.onClose = { [weak self] in self?.closed($0) }
        shelf.add(items)
        shelves.append(shelf)
        shelf.show(at: point ?? staggered(NSEvent.mouseLocation))
        onChange?()
        return shelf
    }

    func newShelfFromClipboard() {
        let items = ShelfItem.items(from: .general)
        guard !items.isEmpty else {
            HUD.shared.show("Nothing on the clipboard for a shelf", symbol: "exclamationmark.triangle.fill")
            return
        }
        newShelf(items)
    }

    /// Brings back the most recently closed shelf, without the files that are gone.
    func reopenLast() {
        while let items = recent.first {
            recent.removeFirst()
            let alive = items.filter(\.exists)
            if !alive.isEmpty {
                save()
                newShelf(alive)
                return
            }
        }
        save()
        HUD.shared.show("No closed shelf to reopen", symbol: "exclamationmark.triangle.fill")
    }

    func closeAll() {
        for shelf in shelves { shelf.close() }
    }

    /// A new shelf sits a little offset from one already at that spot.
    private func staggered(_ point: NSPoint) -> NSPoint {
        var p = point
        while shelves.contains(where: { $0.panel.isVisible && abs($0.panel.frame.midX - p.x) < 12 && abs($0.panel.frame.midY - p.y) < 12 }) {
            p.x += 24
            p.y -= 24
        }
        return p
    }

    /// `hop shelf <paths>` (`HopIPC`).
    func addFromCLI(_ paths: [String]) {
        let items = paths.prefix(500).map { ShelfItem.file($0) }.filter(\.exists)
        guard !items.isEmpty else { return }
        // Onto the newest visible shelf, like dropping onto it; otherwise a new one.
        if let shelf = shelves.last(where: { $0.panel.isVisible }) {
            shelf.add(items)
            shelf.panel.orderFrontRegardless()
        } else {
            newShelf(items)
        }
    }

    // MARK: - Drags

    private func dragActivated(at point: NSPoint) {
        guard config.enabled, follow == nil else { return }
        // An open shelf comes to the pointer instead of a second one opening.
        if !summon(to: point) {
            let shelf = newShelf(at: point)
            shelf.awaitingDrop = true
            startDropCheck()
        }
        followPointer(dragging: true)
    }

    /// While the modifier stays down, the newest open shelf trails the pointer; letting go
    /// (or dropping) leaves it there. A shelf already under the pointer keeps its grip.
    private func followPointer(dragging: Bool) {
        guard watcher.modifierHeld, let shelf = shelves.last(where: \.panel.isVisible) else { return }
        let start = NSEvent.mouseLocation
        let resting = shelf.restingFrame
        let grip = resting.contains(start)
            ? NSPoint(x: resting.midX - start.x, y: resting.midY - start.y) : .zero
        shelf.halt()
        var trail = Trail(at: shelf.panel.frame.origin)
        var last = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self, weak shelf] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let shelf, shelf.panel.isVisible else { return self.stopFollowing() }
                let mouse = NSEvent.mouseLocation
                let goal = shelf.frame(at: mouse, grip: grip)
                guard self.watcher.modifierHeld, !dragging || NSEvent.pressedMouseButtons & 1 != 0 else {
                    self.stopFollowing()
                    // A short tap still brings the shelf all the way.
                    shelf.move(to: goal)
                    return
                }
                let now = ProcessInfo.processInfo.systemUptime
                trail.step(toward: goal.origin, elapsed: Motion.allowed ? now - last : .infinity)
                last = now
                let origin = NSPoint(x: trail.position.x.rounded(), y: trail.position.y.rounded())
                if origin != shelf.panel.frame.origin { shelf.panel.setFrameOrigin(origin) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        follow = timer
    }

    private func stopFollowing() {
        follow?.invalidate()
        follow = nil
    }

    /// Slides the newest open shelf to the pointer, on whichever screen that is, unless one
    /// is already under it. False when no shelf is open.
    @discardableResult
    func summon(to point: NSPoint) -> Bool {
        let open = shelves.filter(\.panel.isVisible)
        guard let shelf = open.last else { return false }
        if !open.contains(where: { $0.restingFrame.contains(point) }) { shelf.move(to: shelf.frame(at: point)) }
        return true
    }

    /// An empty shelf opened for a drag closes once that drag ends elsewhere.
    private func dragEnded() {
        // The drop reaches the shelf after the mouse-up; give it a moment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.closeUnused() }
    }

    private func closeUnused() {
        for shelf in shelves where shelf.awaitingDrop && shelf.isEmpty && !shelf.pinned {
            shelf.close()
        }
        if !shelves.contains(where: \.awaitingDrop) {
            dropCheck?.invalidate()
            dropCheck = nil
        }
    }

    /// Mouse-ups during another app's drag do not always reach a global monitor, so
    /// also notice the button being released.
    private func startDropCheck() {
        guard dropCheck == nil else { return }
        dropCheck = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, NSEvent.pressedMouseButtons & 1 == 0 else { return }
                self.dropCheck?.invalidate()
                self.dropCheck = nil
                self.dragEnded()
            }
        }
    }

    // MARK: - Recent

    private func closed(_ shelf: Shelf) {
        shelves.removeAll { $0 === shelf }
        defer { onChange?() }
        guard !shelf.isEmpty else { return }
        recent.removeAll { $0 == shelf.items }
        recent.insert(shelf.items, at: 0)
        if recent.count > Self.recentLimit { recent.removeLast(recent.count - Self.recentLimit) }
        save()
    }

    private func save() { store.save(recent) }

    /// Open shelves go to the recent list so "Reopen Shelf" finds them after a restart.
    func saveNow() {
        for shelf in shelves where !shelf.isEmpty {
            recent.removeAll { $0 == shelf.items }
            recent.insert(shelf.items, at: 0)
        }
        if recent.count > Self.recentLimit { recent.removeLast(recent.count - Self.recentLimit) }
        save()
    }
}
