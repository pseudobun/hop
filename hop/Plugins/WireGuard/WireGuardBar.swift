import AppKit
import Carbon.HIToolbox

/// A row under the root search field that the launcher shows when it has something in it.
protocol LauncherStrip: NSView {
    /// Hidden while false (nothing to show, or the feature is off).
    var hasContent: Bool { get }
    /// Keys go to the strip (a selector in it) instead of the results.
    var isFocused: Bool { get }
    /// What ↵ does to the selected element while focused, for the footer.
    var focusedActionTitle: String? { get }
    /// Called when `hasContent` or `isFocused` changes, so the launcher can update the row and footer.
    var onContentChange: (() -> Void)? { get set }
    /// Keys the strip owns while the root search is in front; true consumes the event.
    func handle(_ event: NSEvent) -> Bool
    func launcherDidShow()
    func launcherDidHide()
}

extension HotkeySpec {
    /// Same key (by key code, so any keyboard layout) and exactly the same modifiers.
    func matches(_ event: NSEvent) -> Bool {
        var mods: UInt32 = 0
        let flags = event.modifierFlags.intersection(KeyCombo.relevant)
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        return UInt32(event.keyCode) == keyCode && mods == modifiers
    }

    /// "⌃⌥⇧⌘J" for a keycap.
    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        let name = Self.keyCodes.first { $0.value == Int(keyCode) && $0.key != "enter" }?.key ?? "?"
        return s + (name.count == 1 ? name.uppercased() : name.capitalized)
    }
}

nonisolated extension WireGuard {
    /// Bar order: `pinned` names first in their order (only those, when any are given),
    /// otherwise every tunnel by name. Stable, so ⌃1…⌃9 always mean the same tunnel.
    static func barOrder(_ tunnels: [WireGuardTunnel], pinned: [String]) -> [WireGuardTunnel] {
        if !pinned.isEmpty {
            return pinned.compactMap { name in
                tunnels.first { $0.name == name } ?? tunnels.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            }
        }
        return tunnels.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Tunnels as pills under the search field: status at a glance, click to toggle, or
/// `wireguard.keys.focus` to select one with ←→ and toggle it with ↵.
/// Reads tunnel state only while the launcher is open.
final class WireGuardBar: NSView, LauncherStrip {
    var onContentChange: (() -> Void)?
    /// Opens the full tunnel list (the "+N" pill).
    var onShowAll: (() -> Void)?
    var config: () -> HopConfig.WireGuard = { HopConfig.WireGuard() }

    private(set) var hasContent = false {
        didSet { if hasContent != oldValue { onContentChange?() } }
    }

    /// Selected pill while the bar has the keys; nil when the search field has them.
    private var selected: Int? {
        didSet {
            guard selected != oldValue else { return }
            updateSelection()
            onContentChange?()
        }
    }

    var isFocused: Bool { selected != nil }

    var focusedActionTitle: String? {
        guard let i = selected, i < tunnels.count else { return nil }
        let t = tunnels[i]
        return t.isTransitioning ? nil : t.isConnected ? "Deactivate \(t.name)" : "Activate \(t.name)"
    }

    private var keys: HopConfig.WireGuard.Keys { config().keys }

    private var tunnels: [WireGuardTunnel] = []
    /// Tunnels being started or stopped from here: polling leaves their state alone.
    private var tracking: Set<String> = []
    private var poll: Task<Void, Never>?
    private let icon = NSImageView()
    private let stack = NSStackView()
    private var more = WireGuardPill()
    private let hint = NSTextField(labelWithString: "")
    private var pills: [WireGuardPill] = []
    private var fittedWidth: CGFloat = -1

    override init(frame: NSRect) {
        super.init(frame: frame)
        icon.image = NSImage(systemSymbolName: "network.badge.shield.half.filled", accessibilityDescription: "WireGuard")
        icon.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.detachesHiddenViews = true
        more.onClick = { [weak self] in self?.onShowAll?() }
        hint.font = Theme.mono(10, 500)
        hint.textColor = Theme.mutedForeground
        for v in [icon, stack, hint] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            hint.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            hint.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Pills, hint and icon again in the current Theme.
    func retheme() {
        more = WireGuardPill()
        more.onClick = { [weak self] in self?.onShowAll?() }
        hint.font = Theme.mono(10, 500)
        hint.textColor = Theme.mutedForeground
        rebuild()
    }

    // MARK: - LauncherStrip

    func launcherDidShow() {
        guard config().enabled && config().bar else {
            stop()
            show([])
            return
        }
        poll?.cancel()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                let list = await WireGuard.list()
                guard !Task.isCancelled else { return }
                self?.merge(list)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func launcherDidHide() {
        stop()
        selected = nil
    }

    /// `wireguard` changed in the config: turned off (or the bar is), the bar empties and stops
    /// polling at once; otherwise the pills take the new flags and key labels, and a bar turned
    /// on while the launcher is open starts polling.
    func configDidChange() {
        guard config().enabled && config().bar else {
            stop()
            selected = nil
            show([])
            return
        }
        rebuild()
        if poll == nil, window?.isVisible == true { launcherDidShow() }
    }

    private func stop() {
        poll?.cancel()
        poll = nil
    }

    func handle(_ event: NSEvent) -> Bool {
        guard hasContent else { return false }
        let keys = keys
        if let spec = HotkeySpec.parse(keys.focus), spec.matches(event) {
            selected = selected == nil ? firstSelection : nil
            return true
        }
        if let spec = HotkeySpec.parse(keys.connectAll), spec.matches(event) {
            setAll(true)
            return true
        }
        if let spec = HotkeySpec.parse(keys.disconnectAll), spec.matches(event) {
            setAll(false)
            return true
        }
        if !keys.direct.isEmpty {
            for n in 1...min(9, tunnels.count) {
                if let spec = HotkeySpec.parse("\(keys.direct)+\(n)"), spec.matches(event) {
                    toggle(tunnels[n - 1])
                    return true
                }
            }
        }
        guard let i = selected else { return false }
        let bare = event.modifierFlags.intersection(KeyCombo.relevant).isEmpty
        let shift = event.modifierFlags.intersection(KeyCombo.relevant) == .shift
        switch event.keyCode {
        case 123 where bare, 48 where shift: selected = step(from: i, by: -1) // ←, ⇧Tab
        case 124 where bare, 48 where bare: selected = step(from: i, by: 1) // →, Tab
        case 36 where bare, 76 where bare, 49 where bare: // ↵, Space
            if i < tunnels.count { toggle(tunnels[i]) } else { onShowAll?() }
        case 53, 125, 126: selected = nil // Esc, ↓, ↑: back to the results
        default:
            // Anything else is typing: hand the keys back to the search field.
            selected = nil
            return false
        }
        return true
    }

    /// Visible pills (and "+N") in order, as indices into `tunnels`; `tunnels.count` is "+N".
    private var selectable: [Int] {
        pills.indices.filter { !pills[$0].isHidden } + (more.isHidden ? [] : [tunnels.count])
    }

    /// The active tunnel, else the first.
    private var firstSelection: Int? {
        let s = selectable
        return s.first { $0 < tunnels.count && tunnels[$0].isConnected } ?? s.first
    }

    private func step(from i: Int, by d: Int) -> Int {
        let s = selectable
        guard let at = s.firstIndex(of: i) else { return s.first ?? i }
        return s[(at + d + s.count) % s.count]
    }

    #if DEBUG
    func debugFocus() { selected = firstSelection }
    #endif

    /// Every tunnel up (or down), one after another: wg-quick runs edit routes and DNS.
    private func setAll(_ on: Bool) {
        let targets = tunnels.filter { $0.isConnected != on && !$0.isTransitioning && !tracking.contains($0.serviceID) }
        guard !targets.isEmpty else {
            HUD.shared.warn(on ? "All tunnels are already connected" : "No tunnel was connected")
            return
        }
        for t in targets {
            tracking.insert(t.serviceID)
            setStatus(on ? "Connecting" : "Disconnecting", of: t)
        }
        Task {
            // Each pill settles as its tunnel finishes, not when the last one does.
            let r = await WireGuard.setAll(on, in: targets) { [weak self] name, outcome in
                await MainActor.run {
                    guard let self, let t = targets.first(where: { $0.name == name }) else { return }
                    self.tracking.remove(t.serviceID)
                    self.setStatus(outcome == .ok ? (on ? "Connected" : "Disconnected") : (on ? "Disconnected" : "Connected"), of: t)
                }
            }
            for t in targets { tracking.remove(t.serviceID) }
            merge(await WireGuard.list())
            let text = WireGuard.summary(on, r, total: targets.count)
            if r.failed.isEmpty { HUD.shared.show(text) } else { HUD.shared.fail(text) }
            if !r.changed.isEmpty { WireGuardHelperOffer.afterToggle() }
        }
    }

    // MARK: - State

    private func merge(_ list: [WireGuardTunnel]) {
        let fresh = list.map { t in tracking.contains(t.serviceID) ? tunnels.first { $0.serviceID == t.serviceID } ?? t : t }
        show(WireGuard.barOrder(fresh, pinned: config().barTunnels))
    }

    private func show(_ list: [WireGuardTunnel]) {
        if list != tunnels || stack.arrangedSubviews.isEmpty != list.isEmpty {
            // Same tunnels, new states: the pills change in place and animate; otherwise rebuild.
            let same = list.map(\.serviceID) == tunnels.map(\.serviceID) && pills.count == list.count && window != nil
            tunnels = list
            if same { restate() } else { rebuild() }
        }
        hasContent = !tunnels.isEmpty
    }

    private func setStatus(_ status: String, of t: WireGuardTunnel) {
        guard let i = tunnels.firstIndex(where: { $0.serviceID == t.serviceID }) else { return }
        tunnels[i] = WireGuardTunnel(name: t.name, serviceID: t.serviceID, isConnected: status == "Connected", status: status)
        if pills.count == tunnels.count { restate() } else { rebuild() }
    }

    private func toggle(_ t: WireGuardTunnel) {
        guard let current = tunnels.first(where: { $0.serviceID == t.serviceID }), !current.isTransitioning else { return }
        let on = !current.isConnected
        // Exclusive: the tunnels that are up go down first, then this one comes up.
        let others = on && config().exclusive
            ? tunnels.filter { $0.isConnected && $0.serviceID != t.serviceID && !tracking.contains($0.serviceID) } : []
        tracking.insert(t.serviceID)
        setStatus(on ? "Connecting" : "Disconnecting", of: t)
        for o in others {
            tracking.insert(o.serviceID)
            setStatus("Disconnecting", of: o)
        }
        Task {
            defer { tracking.remove(t.serviceID) }
            if !others.isEmpty {
                let stopped = await WireGuard.stopOthers(than: t, in: others)
                for o in others {
                    tracking.remove(o.serviceID)
                    setStatus(stopped.contains(o) ? "Disconnected" : "Connected", of: o)
                }
            }
            if let message = await WireGuard.setConnected(t, on).message {
                if message == "cancelled" { HUD.shared.warn("Cancelled") } else { HUD.shared.fail("\(t.name): \(message)") }
                setStatus(on ? "Disconnected" : "Connected", of: t)
                return
            }
            let target = on ? "Connected" : "Disconnected"
            let last = await WireGuard.waitUntilSettled(t, on) { [weak self] s in
                if WireGuard.isTransitioning(s) || s == target { self?.setStatus(s, of: t) }
            }
            if let last { setStatus(last, of: t) }
            if last != target { HUD.shared.warn("\(t.name) did not \(on ? "activate" : "deactivate")") }
            WireGuardHelperOffer.afterToggle()
        }
    }

    // MARK: - Views

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        pills = []
        for (i, t) in tunnels.enumerated() {
            let pill = WireGuardPill()
            configure(pill, i, t, animated: false)
            stack.addArrangedSubview(pill)
            pills.append(pill)
        }
        more.configure(title: "+0", state: .off, key: nil, status: false)
        more.toolTip = "All WireGuard tunnels"
        stack.addArrangedSubview(more)
        hint.stringValue = HotkeySpec.parse(keys.focus)?.display ?? ""
        fittedWidth = -1
        needsLayout = true
        tintIcon(animated: false)
    }

    /// New states on the same pills: colours cross-fade, a tunnel coming up pops its dot, and
    /// the bar refits (an active tunnel is always shown).
    private func restate() {
        for (i, t) in tunnels.enumerated() { configure(pills[i], i, t, animated: true) }
        tintIcon(animated: true)
        fittedWidth = -1
        needsLayout = true
    }

    private func configure(_ pill: WireGuardPill, _ i: Int, _ t: WireGuardTunnel, animated: Bool) {
        let direct = keys.direct.isEmpty || i >= 9 ? nil : HotkeySpec.parse("\(keys.direct)+\(i + 1)")?.display
        pill.configure(title: config().showFlags ? "\(t.flag) \(t.name)" : t.name,
                       state: t.isTransitioning ? .busy : t.isConnected ? .on : .off,
                       key: direct, status: true, animated: animated)
        pill.toolTip = "\(t.name): \(t.label)"
        pill.onClick = { [weak self] in self?.toggle(t) }
    }

    private func tintIcon(animated: Bool) {
        let anyOn = tunnels.contains { $0.isConnected }
        let anyBusy = tunnels.contains { $0.isTransitioning }
        let tint = anyBusy ? Theme.warn : anyOn ? Theme.good : Theme.mutedForeground
        guard tint != icon.contentTintColor else { return }
        if animated { WireGuardPill.crossfade(icon) }
        icon.contentTintColor = tint
    }

    override func layout() {
        super.layout()
        if bounds.width != fittedWidth { fit() }
    }

    /// Shows the pills that fit: active tunnels always, then the rest in order, "+N" for what is left.
    private func fit() {
        fittedWidth = bounds.width
        // Leading inset, icon, gap; trailing inset.
        let available = bounds.width - (22 + icon.fittingSize.width + 10) - 18 - (hint.stringValue.isEmpty ? 0 : hint.fittingSize.width + 12)
        let gap = stack.spacing
        let widths = pills.map(\.fittingSize.width)
        var shown = Set(tunnels.indices.filter { tunnels[$0].isConnected || tunnels[$0].isTransitioning })
        var used = shown.reduce(0) { $0 + widths[$1] + gap }
        more.configure(title: "+\(pills.count)", state: .off, key: nil, status: false)
        let moreWidth = more.fittingSize.width + gap
        let all = widths.reduce(0) { $0 + $1 + gap }
        // In order, stopping at the first that does not fit, with room left for "+N".
        for i in pills.indices where !shown.contains(i) {
            guard used + widths[i] + gap + (all <= available ? 0 : moreWidth) <= available else { break }
            shown.insert(i)
            used += widths[i] + gap
        }
        for (i, pill) in pills.enumerated() { pill.isHidden = !shown.contains(i) }
        let hidden = pills.count - shown.count
        more.configure(title: "+\(hidden)", state: .off, key: nil, status: false)
        more.isHidden = hidden == 0
        if let i = selected, !selectable.contains(i) { selected = firstSelection }
        updateSelection()
    }

    private func updateSelection() {
        for (i, pill) in pills.enumerated() { pill.isSelected = selected == i }
        more.isSelected = selected == tunnels.count
        let tone = selected == nil ? Theme.mutedForeground : Theme.info
        if hint.textColor != tone {
            WireGuardPill.crossfade(hint)
            hint.textColor = tone
        }
    }

}

/// One tunnel: status dot, name, and its ⌃N key.
final class WireGuardPill: NSView {
    enum State { case on, off, busy }

    var onClick: (() -> Void)?
    private(set) var title = ""
    private let dot = NSView()
    private let label = NSTextField(labelWithString: "")
    private let keyLabel = NSTextField(labelWithString: "")
    private var state = State.off
    private var tone = Theme.mutedForeground

    /// Keyboard selection in the bar: an info-coloured ring.
    var isSelected = false {
        didSet { if isSelected != oldValue { applyColors(animated: window != nil) } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.borderWidth = 0.5
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3
        label.font = Theme.sans(12, 500)
        label.lineBreakMode = .byTruncatingTail
        keyLabel.font = Theme.mono(10, 500)
        keyLabel.textColor = Theme.mutedForeground
        let row = NSStackView(views: [dot, label, keyLabel])
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, state: State, key: String?, status: Bool, animated: Bool = false) {
        let animated = animated && Motion.allowed && window != nil && !isHidden
        let previous = self.state
        self.title = title
        self.state = state
        label.stringValue = title
        keyLabel.stringValue = key ?? ""
        keyLabel.isHidden = key == nil
        tone = switch state {
        case .on: Theme.good
        case .busy: Theme.warn
        case .off: Theme.mutedForeground
        }
        dot.isHidden = !status // the "+N" pill has no status
        if let dotLayer = dot.layer {
            let color = (state == .off ? Theme.mutedForeground.withAlphaComponent(0.5) : tone).cgColor
            Self.change(dotLayer, "backgroundColor", to: color, animated: animated && previous != state)
        }
        applyColors(animated: animated && previous != state)
        if animated && state == .on && previous != .on { pop() }
        dot.layer?.removeAnimation(forKey: "pulse")
        if state == .busy {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.25
            pulse.duration = 0.6
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            dot.layer?.add(pulse, forKey: "pulse")
        }
    }

    private func applyColors(animated: Bool = false) {
        let animated = animated && Motion.allowed
        let text = state == .off && !isSelected ? Theme.mutedForeground : Theme.foreground
        if label.textColor != text {
            if animated { Self.crossfade(label) }
            label.textColor = text
        }
        guard let layer else { return }
        Self.change(layer, "backgroundColor", to: (state == .off ? Theme.foreground.withAlphaComponent(isSelected ? 0.10 : 0.05)
            : tone.withAlphaComponent(isSelected ? 0.22 : 0.14)).cgColor, animated: animated)
        Self.change(layer, "borderColor", to: (isSelected ? Theme.info : state == .off ? Theme.border
            : tone.withAlphaComponent(0.35)).cgColor, animated: animated)
        Self.change(layer, "borderWidth", to: isSelected ? 1.5 : 0.5, animated: animated)
    }

    // MARK: - Motion

    /// How long a pill takes to change colour: as long as the selection glide, on the same curve.
    private static let duration: CFTimeInterval = 0.18

    /// Sets a layer property, animating from what is on screen now (so quick changes chain).
    private static func change(_ layer: CALayer, _ key: String, to value: Any, animated: Bool) {
        let from = animated ? (layer.presentation() ?? layer).value(forKeyPath: key) : nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setValue(value, forKeyPath: key)
        CATransaction.commit()
        guard let from else { return }
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = from
        a.toValue = value
        a.duration = duration
        a.timingFunction = Motion.glideTiming
        layer.add(a, forKey: key)
    }

    /// Cross-fades a view's next redraw (a text or tint colour, which has no animatable property).
    static func crossfade(_ view: NSView) {
        guard Motion.allowed, view.window != nil, let layer = view.layer else { return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = duration
        fade.timingFunction = Motion.glideTiming
        layer.add(fade, forKey: "crossfade")
    }

    /// A tunnel came up: its dot springs in from small, as windows settle into place.
    private func pop() {
        guard let layer = dot.layer else { return }
        let b = layer.bounds
        var t = CATransform3DMakeTranslation(b.width / 2, b.height / 2, 0)
        t = CATransform3DScale(t, 0.4, 0.4, 1)
        t = CATransform3DTranslate(t, -b.width / 2, -b.height / 2, 0)
        let spring = CASpringAnimation(perceptualDuration: 0.3, bounce: 0.35)
        spring.keyPath = "transform"
        spring.fromValue = NSValue(caTransform3D: t)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.duration = spring.settlingDuration
        layer.add(spring, forKey: "pop")
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}
