import AppKit
import Carbon.HIToolbox
import EventKit

/// `hop` CLI commands of the WireGuard plugin.
extension WireGuardPlugin {
    static var cli: [CLICommand] {
        [
            CLICommand(names: ["wg"], usage: [
                "wg list | up <name> [--keep] | up --all | down <name> | down-all   wg-quick tunnels in /etc/wireguard (up stops the others when exclusive, unless --keep)",
                "wg helper status | install | uninstall --yes   password-free helper for wg-quick",
            ], run: CLI.wireguard),
        ]
    }
}

extension CLI {
    static let wireguardUsage = "usage: hop wg list | up <name> [--keep] | up --all | down <name> | down-all | helper status|install|uninstall"

    static func wireguard(_ a: Args) async -> Int32 {
        let sub = a.positional.first ?? "list"
        if sub == "helper" { return await wireguardHelper(a) }
        guard ["list", "up", "down", "down-all"].contains(sub) else { return Output.fail(wireguardUsage) }
        let scan = await WireGuard.scan()
        let tunnels = scan.tunnels
        let name = a.positional.dropFirst().joined(separator: " ")
        func find() -> WireGuardTunnel? {
            tunnels.first { $0.name == name } ?? tunnels.first { $0.name.lowercased().hasPrefix(name.lowercased()) }
        }
        if let p = scan.problem, sub != "down-all" {
            if a.json && sub == "list" { Output.json(["tunnels": [], "problem": p.title, "hint": p.hint]) }
            return Output.fail("\(p.title): \(p.hint)")
        }
        switch sub {
        case "list":
            if a.json {
                Output.json(tunnels.map { ["name": $0.name, "status": $0.status, "connected": $0.isConnected] })
            } else {
                for t in tunnels { print("\(t.isConnected ? "●" : "○") \(t.name)\t\(t.status)") }
            }
            return 0
        case "up" where a.flags.contains("all"):
            return report(true, await WireGuard.setAll(true, in: tunnels), total: tunnels.count)
        case "up", "down":
            guard !name.isEmpty, let t = find() else { return Output.fail("no tunnel named \(name)") }
            let on = sub == "up"
            guard t.isConnected != on else {
                print("\(t.name): already \(on ? "activated" : "deactivated")")
                return 0
            }
            if on && AppSettings().data.wireguard.exclusive && !a.flags.contains("keep") {
                for o in await WireGuard.stopOthers(than: t, in: tunnels) { print("\(o.name): deactivated") }
            }
            print("\(t.name): \(on ? "activating" : "deactivating")…")
            if let message = await WireGuard.setConnected(t, on).message { return Output.fail("\(t.name): \(message)") }
            let last = await WireGuard.waitUntilSettled(t, on)
            guard last == (on ? "Connected" : "Disconnected") else {
                return Output.fail("\(t.name): \(last.map(WireGuard.label(for:)) ?? "unknown")")
            }
            print("\(t.name): \(on ? "activated" : "deactivated")")
            return 0
        case "down-all":
            return report(false, await WireGuard.setAll(false, in: tunnels), total: tunnels.count)
        default:
            return Output.fail(wireguardUsage)
        }
    }

    private static func report(_ on: Bool, _ r: (changed: [String], failed: [(String, String)]), total: Int) -> Int32 {
        for n in r.changed { print("\(n): \(on ? "activated" : "deactivated")") }
        if r.changed.isEmpty && r.failed.isEmpty { print(WireGuard.summary(on, r, total: total)) }
        guard r.failed.isEmpty else {
            return Output.fail(r.failed.map { "\($0.0): \($0.1)" }.joined(separator: "\n"))
        }
        return 0
    }

    private static func wireguardHelper(_ a: Args) async -> Int32 {
        switch a.positional.dropFirst().first ?? "status" {
        case "status":
            let state = await WireGuardPrivilege.helperState()
            if a.json {
                Output.json(["installed": state != .notInstalled, "status": state.summary, "path": WireGuardPrivilege.control])
            } else {
                print("helper: \(state.summary)")
            }
            if case .ready = state { return 0 }
            return state == .notInstalled ? 1 : 2
        case "install":
            print("installing \(WireGuardPrivilege.helperDir) and \(WireGuardPrivilege.sudoersRule) (administrator prompt)…")
            return helperOutcome(await WireGuardPrivilege.installHelper(), done: "helper installed: wg-quick runs without a password")
        case "uninstall", "remove":
            guard WireGuardPrivilege.helperInstalled else {
                print("helper: not installed")
                return 0
            }
            print("would remove \(WireGuardPrivilege.helperDir) and \(WireGuardPrivilege.sudoersRule)")
            guard a.yes else { return Output.dryRun() }
            return helperOutcome(await WireGuardPrivilege.uninstallHelper(), done: "helper removed")
        default:
            return Output.fail(wireguardUsage)
        }
    }

    private static func helperOutcome(_ o: WireGuardPrivilege.Outcome, done: String) -> Int32 {
        switch o {
        case .ok: print(done); return 0
        case .cancelled: return Output.fail("cancelled")
        case .failed(let m): return Output.fail(m)
        }
    }
}
