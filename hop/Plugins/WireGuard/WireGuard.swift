import AppKit

/// A `wg-quick` tunnel: `/etc/wireguard/<name>.conf`.
nonisolated struct WireGuardTunnel: Sendable, Equatable {
    let name: String
    /// Stable id: the tunnel name (the bar and mode key rows by it).
    let serviceID: String
    let isConnected: Bool
    let status: String

    init(name: String, serviceID: String? = nil, isConnected: Bool, status: String) {
        self.name = name
        self.serviceID = serviceID ?? name
        self.isConnected = isConnected
        self.status = status
    }

    var flag: String { WireGuard.flag(for: name) }
    /// Connecting / Disconnecting while hop runs wg-quick.
    var isTransitioning: Bool { WireGuard.isTransitioning(status) }
    /// Activating → Activated, Deactivating → Deactivated.
    var label: String { WireGuard.label(for: status) }
}

/// Why there is no tunnel list: shown as one row in the mode, and by `hop wg list`.
nonisolated enum WireGuardProblem: Equatable, Sendable {
    case noWgQuick
    case noConfigDir
    /// /etc/wireguard cannot be listed by the user and no helper can do it.
    case unreadable
    case noConfigs

    var title: String {
        switch self {
        case .noWgQuick: "wg-quick is not installed"
        case .noConfigDir: "No /etc/wireguard"
        case .unreadable: "Cannot read /etc/wireguard"
        case .noConfigs: "No tunnels in /etc/wireguard"
        }
    }

    var hint: String {
        switch self {
        case .noWgQuick: "brew install wireguard-tools wireguard-go bash"
        case .noConfigDir, .noConfigs: "Add <name>.conf files: sudo install -m 600 -o root -g wheel *.conf /etc/wireguard/"
        case .unreadable: "sudo chmod 755 /etc/wireguard, or hop wg helper install"
        }
    }
}

nonisolated struct WireGuardScan: Sendable {
    var tunnels: [WireGuardTunnel] = []
    var problem: WireGuardProblem?
}

/// Tunnels are the configs in /etc/wireguard; one is up when wg-quick's
/// /var/run/wireguard/<name>.name points at a live utun with its socket.
nonisolated enum WireGuard {
    static let runDir = "/var/run/wireguard"

    /// Country flag from a name prefix like "us-…" or "gb09-…"; 🏴‍☠️ otherwise.
    static func flag(for name: String) -> String {
        let pirate = "🏴‍☠️"
        guard let m = name.firstMatch(of: /^(\w{2})\d*?-/) else { return pirate }
        let code = m.1.uppercased()
        guard code.unicodeScalars.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else { return pirate }
        return String(String.UnicodeScalarView(code.unicodeScalars.compactMap { Unicode.Scalar(0x1F1A5 + $0.value) }))
    }

    static func isTransitioning(_ status: String) -> Bool {
        ["Connecting", "Disconnecting"].contains(status)
    }

    static func label(for status: String) -> String {
        switch status {
        case "Connected": "Activated"
        case "Connecting": "Activating…"
        case "Disconnecting": "Deactivating…"
        case "Disconnected": "Deactivated"
        default: status
        }
    }

    /// Tunnel names from a directory listing: `<valid name>.conf`, sorted.
    static func names(fromEntries entries: [String]) -> [String] {
        entries.compactMap { e in
            guard e.hasSuffix(".conf") else { return nil }
            let n = String(e.dropLast(5))
            return WireGuardPrivilege.isValidName(n) ? n : nil
        }
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// wg-quick's own check: the name file holds a utun whose socket exists, and the interface is up.
    /// wireguard-go writes the name file 0400 root, so without root its interface comes from
    /// the socket made at the same moment (wg-quick's own ±2 s mtime match).
    static func isUp(_ name: String, runDir: String = WireGuard.runDir,
                     interfaceExists: (String) -> Bool = { if_nametoindex($0) != 0 }) -> Bool {
        let path = "\(runDir)/\(name).name", fm = FileManager.default
        guard fm.fileExists(atPath: path) else { return false }
        if let text = try? String(contentsOfFile: path, encoding: .utf8) {
            let iface = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard iface.wholeMatch(of: /utun\d+/) != nil,
                  fm.fileExists(atPath: "\(runDir)/\(iface).sock") else { return false }
            return interfaceExists(iface)
        }
        guard let nameTime = modified(path), let entries = try? fm.contentsOfDirectory(atPath: runDir) else { return false }
        return entries.contains { e in
            guard e.hasSuffix(".sock") else { return false }
            let iface = String(e.dropLast(5))
            guard iface.wholeMatch(of: /utun\d+/) != nil, let t = modified("\(runDir)/\(e)") else { return false }
            return abs(t.timeIntervalSince(nameTime)) <= 2 && interfaceExists(iface)
        }
    }

    private static func modified(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// Some name file in the run dir that only root may read.
    static func nameFilesUnreadable(_ runDir: String = WireGuard.runDir) -> Bool {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: runDir)) ?? []).contains {
            $0.hasSuffix(".name") && !fm.isReadableFile(atPath: "\(runDir)/\($0)")
        }
    }

    /// The run dir exists but the user may not look inside it.
    static func runDirUnreadable(_ runDir: String = WireGuard.runDir) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: runDir, isDirectory: &isDir) && isDir.boolValue
            && !FileManager.default.isReadableFile(atPath: runDir)
    }

    static func scan(configDir: String = WireGuardPrivilege.configDir, runDir: String = WireGuard.runDir,
                     wgQuickInstalled: Bool = WireGuardPrivilege.brewPrefix != nil || WireGuardPrivilege.helperInstalled) async -> WireGuardScan {
        #if DEBUG
        // A fake list for screenshots: one name per line, "*" in front for an active tunnel.
        if let path = UserDefaults.standard.string(forKey: "DebugWireGuardList"),
           let text = try? String(contentsOfFile: path, encoding: .utf8) {
            return WireGuardScan(tunnels: text.split(separator: "\n").map { l in
                let on = l.hasPrefix("*"), n = l.trimmingCharacters(in: CharacterSet(charactersIn: "* "))
                return WireGuardTunnel(name: n, isConnected: on, status: on ? "Connected" : "Disconnected")
            })
        }
        #endif
        guard wgQuickInstalled else { return WireGuardScan(problem: .noWgQuick) }
        let names: [String]
        if let entries = try? FileManager.default.contentsOfDirectory(atPath: configDir) {
            names = Self.names(fromEntries: entries)
        } else if FileManager.default.fileExists(atPath: configDir) {
            guard let listed = await WireGuardPrivilege.helperList() else { return WireGuardScan(problem: .unreadable) }
            names = Self.names(fromEntries: listed.map { $0 + ".conf" })
        } else {
            return WireGuardScan(problem: .noConfigDir)
        }
        guard !names.isEmpty else { return WireGuardScan(problem: .noConfigs) }
        var up: Set<String>
        if runDirUnreadable(runDir) || nameFilesUnreadable(runDir), let s = await WireGuardPrivilege.helperStatus() {
            up = Set(s)
        } else {
            up = Set(names.filter { isUp($0, runDir: runDir) })
        }
        return WireGuardScan(tunnels: names.map {
            WireGuardTunnel(name: $0, isConnected: up.contains($0), status: up.contains($0) ? "Connected" : "Disconnected")
        })
    }

    static func list() async -> [WireGuardTunnel] {
        await scan().tunnels
    }

    static func status(of tunnel: WireGuardTunnel) async -> String? {
        await list().first { $0.name == tunnel.name }?.status
    }

    /// wg-quick returns once the tunnel is up or down; this confirms it from the run dir,
    /// allowing a moment for the interface to show. Returns the last status seen.
    static func waitUntilSettled(_ tunnel: WireGuardTunnel, _ on: Bool, timeout: Duration = .seconds(5),
                                 progress: (String) async -> Void = { _ in }) async -> String? {
        let start = ContinuousClock.now
        let target = on ? "Connected" : "Disconnected"
        var last: String?
        while ContinuousClock.now - start < timeout {
            if let s = await status(of: tunnel) {
                if s != last { await progress(s) }
                last = s
                if s == target { break }
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return last
    }

    static func setConnected(_ tunnel: WireGuardTunnel, _ on: Bool) async -> WireGuardPrivilege.Outcome {
        await WireGuardPrivilege.run(on ? "up" : "down", tunnel.name)
    }

    /// Stops every connected tunnel but `keep`, one after another (wg-quick edits routes and DNS).
    /// Returns the ones stopped.
    @discardableResult
    static func stopOthers(than keep: WireGuardTunnel, in tunnels: [WireGuardTunnel]? = nil) async -> [WireGuardTunnel] {
        var all = tunnels ?? []
        if tunnels == nil { all = await list() }
        let others = all.filter { $0.serviceID != keep.serviceID && $0.isConnected }
        let results = await WireGuardPrivilege.run("down", others.map(\.name))
        return others.filter { results[$0.name] == .ok }
    }

    /// Brings every tunnel that is down up (`on`), or every one that is up down, one after
    /// another; failures do not stop the rest. Names that failed come back with their reason.
    static func setAll(_ on: Bool, in tunnels: [WireGuardTunnel]? = nil,
                       onEach: @Sendable (String, WireGuardPrivilege.Outcome) async -> Void = { _, _ in }) async -> (changed: [String], failed: [(String, String)]) {
        var all = tunnels ?? []
        if tunnels == nil { all = await list() }
        let names = all.filter { $0.isConnected != on }.map(\.name)
        guard !names.isEmpty else { return ([], []) }
        let results = await WireGuardPrivilege.run(on ? "up" : "down", names, onEach: onEach)
        let changed = names.filter { results[$0] == .ok }
        let failed = names.compactMap { n in results[n].flatMap { $0.message.map { (n, $0) } } }
        return (changed, failed)
    }

    /// "Connected 2 tunnels" / "si-home: <reason>" for a HUD or the CLI.
    static func summary(_ on: Bool, _ r: (changed: [String], failed: [(String, String)]), total: Int) -> String {
        let verb = on ? "Connected" : "Disconnected"
        if r.changed.isEmpty && r.failed.isEmpty {
            return on ? (total == 0 ? "No tunnels" : "All tunnels are already connected") : "No tunnel was connected"
        }
        var parts: [String] = []
        if !r.changed.isEmpty { parts.append("\(verb) \(r.changed.count) tunnel\(r.changed.count == 1 ? "" : "s")") }
        parts += r.failed.map { "\($0.0): \($0.1)" }
        return parts.joined(separator: " · ")
    }
}

/// Sub-mode listing tunnels; ↵ toggles one.
final class WireGuardMode: Mode {
    let title: String? = "WireGuard"
    let tint: NSColor? = Palette.wireguard
    let placeholder = "Search tunnels…"
    private let showFlags: Bool
    private let sensitivity: Sensitivity
    /// Activating one tunnel deactivates the others first.
    private let exclusive: Bool
    private var tunnels: [WireGuardTunnel] = []
    private var problem: WireGuardProblem?
    private var loaded = false
    private weak var context: LauncherContext?

    init(showFlags: Bool, sensitivity: Sensitivity, exclusive: Bool = true) {
        self.showFlags = showFlags
        self.exclusive = exclusive
        self.sensitivity = sensitivity
    }

    func didEnter(_ context: LauncherContext) {
        self.context = context
        refresh()
    }

    private func refresh(after delay: Duration? = nil) {
        Task {
            if let delay { try? await Task.sleep(for: delay) }
            context?.setLoading(true)
            let scan = await WireGuard.scan()
            tunnels = scan.tunnels
            problem = scan.problem
            loaded = true
            context?.setLoading(false)
            context?.reload()
        }
    }

    private func chip(for t: WireGuardTunnel) -> Chip? {
        if t.isTransitioning { return Chip(text: t.label, tone: .warn) }
        return t.isConnected ? Chip(text: t.label, tone: .good) : nil
    }

    private func setStatus(_ status: String, of t: WireGuardTunnel) {
        guard let i = tunnels.firstIndex(where: { $0.serviceID == t.serviceID }) else { return }
        tunnels[i] = WireGuardTunnel(name: t.name, serviceID: t.serviceID, isConnected: status == "Connected", status: status)
        context?.reload()
    }

    /// Confirms the new state from the run dir, then reports it.
    private func track(_ t: WireGuardTunnel, _ on: Bool) {
        Task {
            let last = await WireGuard.waitUntilSettled(t, on) { [weak self] s in
                if WireGuard.isTransitioning(s) || s == (on ? "Connected" : "Disconnected") { self?.setStatus(s, of: t) }
            }
            refresh()
            switch last {
            case (on ? "Connected" : "Disconnected"):
                context?.showHUD("\(t.name) \(on ? "activated" : "deactivated")")
            default:
                context?.showHUD("\(t.name) did not \(on ? "activate" : "deactivate")")
            }
        }
    }

    func sections(for query: String) -> [ResultSection] {
        var list = tunnels
        if !query.isEmpty {
            let cands = list.map { RankCandidate(id: $0.serviceID, title: $0.name, typeWeight: 1) }
            list = RootRanker.rank(cands, query: SearchQuery(query), sensitivity: sensitivity).map { list[$0] }
        }
        if loaded && tunnels.isEmpty {
            let p = problem ?? .noConfigs
            return [ResultSection(title: nil, items: [Item(
                id: "wg.none", title: p.title, subtitle: p.hint,
                icon: .symbol("exclamationmark.triangle"),
                actions: [Action(title: "Copy Command") {
                    Pasteboard.copy(p.hint.replacingOccurrences(of: "Add <name>.conf files: ", with: ""))
                    return .stayWithHUD("Copied")
                }],
                tracksFrecency: false)])]
        }
        let items = list.map { t in
            Item(id: "wg." + t.serviceID, title: showFlags ? "\(t.flag) \(t.name)" : t.name, subtitle: t.label,
                 icon: .tile(t.isTransitioning ? "shield.lefthalf.filled" : t.isConnected ? "lock.shield.fill" : "shield.slash.fill",
                             t.isTransitioning ? Theme.warn : t.isConnected ? Theme.good : Palette.neutral),
                 accessory: t.isConnected || t.isTransitioning ? nil : "Deactivated",
                 actions: t.isTransitioning ? [] : [Action(title: t.isConnected ? "Deactivate" : "Activate") { [weak self] in
                     let on = !t.isConnected
                     if on && self?.exclusive == true {
                         let others = self?.tunnels.filter { $0.isConnected && $0.serviceID != t.serviceID } ?? []
                         others.forEach { self?.setStatus("Disconnecting", of: $0) }
                         await WireGuard.stopOthers(than: t, in: others)
                     }
                     self?.setStatus(on ? "Connecting" : "Disconnecting", of: t)
                     let outcome = await WireGuard.setConnected(t, on)
                     if let message = outcome.message {
                         self?.refresh()
                         return .failWithHUD("\(t.name): \(message)")
                     }
                     self?.track(t, on)
                     await WireGuardHelperOffer.afterToggle()
                     return .stay
                 }], tracksFrecency: false, chip: chip(for: t))
        }
        return [ResultSection(title: "Tunnels", items: items)]
    }
}

enum WireGuardCommands {
    static func items(_ services: Services) -> [Item] {
        let config = services.settings.data
        guard config.wireguard.enabled else { return [] }
        return [
            Item(id: "wireguard.tunnels", title: "WireGuard", subtitle: "Connect or disconnect tunnels",
                 icon: .tile("network.badge.shield.half.filled", Palette.wireguard), accessory: "Command",
                 actions: [Action(title: "Show Tunnels") {
                     .push(WireGuardMode(showFlags: config.wireguard.showFlags, sensitivity: config.general.sensitivity,
                                         exclusive: config.wireguard.exclusive))
                 }], pushesMode: true),
            Item(id: "wireguard.connectAll", title: "Connect All WireGuard Tunnels",
                 icon: .tile("network", Palette.wireguard), accessory: "Command",
                 actions: [Action(title: "Connect All") {
                     let all = await WireGuard.list()
                     let r = await WireGuard.setAll(true, in: all)
                     let text = WireGuard.summary(true, r, total: all.count)
                     if !r.changed.isEmpty { await WireGuardHelperOffer.afterToggle() }
                     return r.failed.isEmpty ? .dismissWithHUD(text) : .failWithHUD(text)
                 }]),
            Item(id: "wireguard.disconnectAll", title: "Disconnect All WireGuard Tunnels",
                 icon: .tile("network.slash", Palette.wireguard), accessory: "Command",
                 actions: [Action(title: "Disconnect All") {
                     let all = await WireGuard.list()
                     let r = await WireGuard.setAll(false, in: all)
                     let text = WireGuard.summary(false, r, total: all.count)
                     if !r.changed.isEmpty { await WireGuardHelperOffer.afterToggle() }
                     return r.failed.isEmpty ? .dismissWithHUD(text) : .failWithHUD(text)
                 }]),
            helperItem(),
        ]
    }
}

extension WireGuardCommands {
    static let helperID = "wireguard.helper"

    /// Installs the password-free helper, or removes it when it is there.
    static func helperItem() -> Item {
        let installed = WireGuardPrivilege.helperInstalled
        return Item(id: helperID, title: installed ? "Remove WireGuard Helper" : "Install WireGuard Helper",
                    subtitle: installed ? "Toggle tunnels with the administrator prompt again"
                        : "Toggle tunnels without a password (one administrator prompt now)",
                    icon: .tile("lock.shield", Palette.wireguard), accessory: "Command",
                    actions: [Action(title: installed ? "Remove" : "Install", style: installed ? .destructive : .normal) {
                        let outcome = installed ? await WireGuardPrivilege.uninstallHelper() : await WireGuardPrivilege.installHelper()
                        switch outcome {
                        case .ok: return .dismissWithHUD(installed ? "WireGuard helper removed" : "WireGuard helper installed")
                        case .cancelled: return .warnWithHUD("Cancelled")
                        case .failed(let m): return .failWithHUD(m)
                        }
                    }])
    }
}
