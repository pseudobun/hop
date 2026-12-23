import AppKit

/// Recognises a shake: the pointer swinging left and right a few times in quick
/// succession. Only swings of at least `minTravel` points count, so ordinary wobble
/// while dragging does not.
nonisolated struct ShakeDetector: Sendable {
    nonisolated enum Sensitivity: String, Decodable, Equatable, Sendable, CaseIterable {
        case low, medium, high

        /// Direction changes needed, the shortest swing that counts and the time they must fit in.
        var parameters: (reversals: Int, minTravel: CGFloat, window: TimeInterval) {
            switch self {
            case .low: (4, 60, 0.7)
            case .medium: (3, 40, 0.65)
            case .high: (2, 28, 0.6)
            }
        }
    }

    var sensitivity: Sensitivity = .medium

    private var anchorX: CGFloat?
    private var direction: CGFloat = 0
    private var reversals: [TimeInterval] = []

    init(sensitivity: Sensitivity = .medium) { self.sensitivity = sensitivity }

    mutating func reset() {
        anchorX = nil
        direction = 0
        reversals = []
    }

    /// Feed one pointer position; true once a shake is complete (and the detector resets).
    mutating func add(x: CGFloat, time: TimeInterval) -> Bool {
        let p = sensitivity.parameters
        guard let anchor = anchorX else {
            anchorX = x
            return false
        }
        let delta = x - anchor
        if direction == 0 {
            // The first swing sets the direction once it is long enough.
            if abs(delta) >= p.minTravel {
                direction = delta > 0 ? 1 : -1
                anchorX = x
            }
            return false
        }
        if delta * direction > 0 {
            anchorX = x // still going the same way: follow the extreme
        } else if abs(delta) >= p.minTravel {
            direction = -direction
            anchorX = x
            reversals.append(time)
            reversals.removeAll { time - $0 > p.window }
            if reversals.count >= p.reversals {
                reset()
                return true
            }
        }
        return false
    }
}

/// Turns "is the modifier down" into presses: true once each time it goes down.
nonisolated struct PressDetector: Sendable {
    private var down = false

    mutating func update(_ held: Bool) -> Bool {
        defer { down = held }
        return held && !down
    }
}

/// Eases a point after a moving goal: covers the same share of the way per unit of time,
/// whatever the tick rate.
nonisolated struct Trail: Sendable {
    /// Seconds in which about two thirds of the distance is covered.
    static let lag: TimeInterval = 0.06
    private(set) var position: CGPoint

    init(at position: CGPoint) { self.position = position }

    mutating func step(toward goal: CGPoint, elapsed: TimeInterval) {
        let share = 1 - exp(-max(0, elapsed) / Self.lag)
        position.x += (goal.x - position.x) * share
        position.y += (goal.y - position.y) * share
    }
}

/// Watches system-wide drags (another app's drag session) without Accessibility:
/// global mouse monitors see the pointer, and the drag pasteboard's change count tells
/// a real drag of content apart from moving a window or selecting text.
final class DragWatcher {
    nonisolated struct Config: Equatable {
        var shake = true
        var sensitivity: ShakeDetector.Sensitivity = .medium
        /// Holding exactly these modifiers while dragging opens a shelf; empty is off.
        var modifiers: NSEvent.ModifierFlags = [.shift]
        /// Bundle identifiers whose drags never open a shelf.
        var ignoreApps: Set<String> = []
    }

    /// A shake or a press of the modifier during a drag, each time: open a shelf at this
    /// screen point or bring the open one there.
    var onActivate: ((NSPoint) -> Void)?
    /// The modifier held and a shake without dragging: bring the open shelf to this screen point.
    var onSummon: ((NSPoint) -> Void)?
    /// The mouse button went up after a drag of content.
    var onDragEnd: (() -> Void)?

    var config = Config() {
        didSet {
            shake.sensitivity = config.sensitivity
            summonShake.sensitivity = config.sensitivity
            updateMoveMonitor()
        }
    }

    /// A shelf is open. Pointer moves are only watched while this is true.
    var canSummon = false {
        didSet { if canSummon != oldValue { updateMoveMonitor() } }
    }

    private(set) var isDragging = false
    private var monitors: [Any] = []
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var startCount = 0
    private var press = PressDetector()
    /// Polls the modifier during a drag: a press with the pointer still sends no drag event,
    /// and seeing key events would need Accessibility.
    private var pressPoll: Timer?
    private var ignored = false
    private var shake = ShakeDetector()
    private var moveMonitor: Any?
    private var summonShake = ShakeDetector()
    /// When the drag pasteboard was last asked (event time).
    private var lastPoll: TimeInterval = 0
    /// Selecting text or moving a window sends 60–120 drag events a second and none of
    /// them is a drag of content; asking the pasteboard server at most this often is enough.
    nonisolated static let pollInterval: TimeInterval = 0.05

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        let add = { (mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) in
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler) { self.monitors.append(m) }
        }
        add(.leftMouseDown) { [weak self] _ in self?.mouseDown() }
        add(.leftMouseDragged) { [weak self] event in self?.dragged(event) }
        add(.leftMouseUp) { [weak self] _ in self?.mouseUp() }
        updateMoveMonitor()
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        isDragging = false
        stopPressPoll()
        updateMoveMonitor()
    }

    private func updateMoveMonitor() {
        let wanted = isRunning && canSummon && config.shake && !config.modifiers.isEmpty
        if wanted, moveMonitor == nil {
            summonShake.reset()
            moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] in self?.moved($0) }
        } else if !wanted, let monitor = moveMonitor {
            NSEvent.removeMonitor(monitor)
            moveMonitor = nil
        }
    }

    private func moved(_ event: NSEvent) {
        guard holdsModifiers(event.modifierFlags) else { return summonShake.reset() }
        let point = NSEvent.mouseLocation
        if summonShake.add(x: point.x, time: event.timestamp) { onSummon?(point) }
    }

    var modifierHeld: Bool { holdsModifiers(NSEvent.modifierFlags) }

    /// Exactly the configured modifiers are down.
    private func holdsModifiers(_ flags: NSEvent.ModifierFlags) -> Bool {
        !config.modifiers.isEmpty
            && flags.intersection([.shift, .control, .option, .command]) == config.modifiers
    }

    private func mouseDown() {
        startCount = dragPasteboard.changeCount
        isDragging = false
        press = PressDetector()
        stopPressPoll()
        ignored = false
        lastPoll = 0
        shake.reset()
    }

    private func dragged(_ event: NSEvent) {
        if !isDragging {
            guard event.timestamp - lastPoll >= Self.pollInterval else { return }
            lastPoll = event.timestamp
            guard dragPasteboard.changeCount != startCount else { return }
            isDragging = true
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            ignored = front.map(config.ignoreApps.contains) ?? false
            if !ignored, !config.modifiers.isEmpty { startPressPoll() }
        }
        guard !ignored else { return }
        let point = NSEvent.mouseLocation
        let pressed = press.update(modifierHeld)
        let shook = config.shake && shake.add(x: point.x, time: event.timestamp)
        if pressed || shook { onActivate?(point) }
    }

    private func startPressPoll() {
        stopPressPoll()
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollPress() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pressPoll = timer
    }

    private func stopPressPoll() {
        pressPoll?.invalidate()
        pressPoll = nil
    }

    private func pollPress() {
        // The mouse-up of another app's drag does not always arrive.
        guard isDragging, NSEvent.pressedMouseButtons & 1 != 0 else { return stopPressPoll() }
        if press.update(modifierHeld) { onActivate?(NSEvent.mouseLocation) }
    }

    private func mouseUp() {
        stopPressPoll()
        guard isDragging else { return }
        isDragging = false
        onDragEnd?()
    }

    /// `"shift"`, `"alt+shift"`, `""` → modifier flags; nil when a part is unknown.
    static func modifiers(_ text: String) -> NSEvent.ModifierFlags? {
        var flags: NSEvent.ModifierFlags = []
        for part in text.lowercased().split(separator: "+") {
            switch part.trimmingCharacters(in: .whitespaces) {
            case "shift": flags.insert(.shift)
            case "ctrl", "control": flags.insert(.control)
            case "alt", "opt", "option": flags.insert(.option)
            case "cmd", "command": flags.insert(.command)
            case "", "none", "off": break
            default: return nil
            }
        }
        return flags
    }
}
