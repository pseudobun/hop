import Foundation
import Testing
@testable import hop

struct WireGuardTests {
    static let sample = [
        WireGuardTunnel(name: "si-home", isConnected: true, status: "Connected"),
        WireGuardTunnel(name: "Office", isConnected: false, status: "Disconnected"),
        WireGuardTunnel(name: "gb09-london", isConnected: false, status: "Disconnected"),
    ]

    @Test func namesFromConfigDir() {
        let entries = ["si-home.conf", "Office.conf", "notes.txt", "bad name.conf", "waytoolongtunnelname.conf", ".conf", "gb09-london.conf"]
        #expect(WireGuard.names(fromEntries: entries) == ["gb09-london", "Office", "si-home"])
    }

    @Test func validNames() {
        #expect(WireGuardPrivilege.isValidName("si-home") && WireGuardPrivilege.isValidName("a_b=c+d.e"))
        for bad in ["", "../x", "a/b", "a;b", "a b", "$(id)", "1234567890123456"] {
            #expect(!WireGuardPrivilege.isValidName(bad))
        }
    }

    @Test func upFromRunDir() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func write(_ name: String, _ text: String) throws { try text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        try write("si-home.name", "utun7\n")
        try write("utun7.sock", "")
        try write("stale.name", "utun9\n") // no socket: wg-quick died
        try write("odd.name", "en0\n")
        try write("en0.sock", "")
        let live: (String) -> Bool = { $0 == "utun7" || $0 == "en0" }
        #expect(WireGuard.isUp("si-home", runDir: dir.path, interfaceExists: live))
        #expect(!WireGuard.isUp("si-home", runDir: dir.path, interfaceExists: { _ in false }))
        #expect(!WireGuard.isUp("stale", runDir: dir.path, interfaceExists: live))
        #expect(!WireGuard.isUp("odd", runDir: dir.path, interfaceExists: live))
        #expect(!WireGuard.isUp("missing", runDir: dir.path, interfaceExists: live))
    }

    /// wireguard-go leaves the name file 0400 root: match the socket by mtime instead.
    @Test func upFromUnreadableNameFile() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("wg-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        func write(_ name: String, at date: Date, mode: Int = 0o644) throws {
            let p = dir.appendingPathComponent(name).path
            fm.createFile(atPath: p, contents: Data("utun6\n".utf8))
            try fm.setAttributes([.modificationDate: date, .posixPermissions: mode], ofItemAtPath: p)
        }
        let now = Date()
        try write("zeus.name", at: now, mode: 0o000)
        try write("utun6.sock", at: now.addingTimeInterval(1))
        try write("old.name", at: now.addingTimeInterval(-60), mode: 0o000)
        let live: (String) -> Bool = { $0 == "utun6" }
        #expect(WireGuard.nameFilesUnreadable(dir.path))
        #expect(WireGuard.isUp("zeus", runDir: dir.path, interfaceExists: live))
        #expect(!WireGuard.isUp("zeus", runDir: dir.path, interfaceExists: { _ in false }))
        #expect(!WireGuard.isUp("old", runDir: dir.path, interfaceExists: live))
    }

    @Test func scanProblems() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wg-\(UUID().uuidString)")
        #expect(await WireGuard.scan(configDir: dir.path, wgQuickInstalled: false).problem == .noWgQuick)
        #expect(await WireGuard.scan(configDir: dir.path, wgQuickInstalled: true).problem == .noConfigDir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(await WireGuard.scan(configDir: dir.path, wgQuickInstalled: true).problem == .noConfigs)
        try "".write(to: dir.appendingPathComponent("bclab.conf"), atomically: true, encoding: .utf8)
        let s = await WireGuard.scan(configDir: dir.path, runDir: dir.path, wgQuickInstalled: true)
        #expect(s.problem == nil && s.tunnels.map(\.name) == ["bclab"] && !s.tunnels[0].isConnected)
    }

    @Test func batchScriptAndResults() {
        let script = WireGuardPrivilege.batchScript("up", ["a'b", "si-home"], brew: "/opt/homebrew")
        #expect(script.contains("'/private/etc/wireguard/a'\\''b.conf'"))
        #expect(script.contains("'/opt/homebrew/opt/bash/bin/bash' '/opt/homebrew/bin/wg-quick' up"))
        let r = WireGuardPrivilege.parseBatch("ok\tsi-home\rfail\tbclab\twg-quick: `bclab' already exists\r", names: ["si-home", "bclab", "x"])
        #expect(r["si-home"] == .ok)
        #expect(r["bclab"] == .failed("wg-quick: `bclab' already exists"))
        #expect(r["x"] == .failed("no result"))
    }

    @Test func summaries() {
        #expect(WireGuard.summary(true, (["a", "b"], []), total: 2) == "Connected 2 tunnels")
        #expect(WireGuard.summary(true, (["a"], [("b", "boom")]), total: 2) == "Connected 1 tunnel · b: boom")
        #expect(WireGuard.summary(true, ([], []), total: 2) == "All tunnels are already connected")
        #expect(WireGuard.summary(false, ([], []), total: 2) == "No tunnel was connected")
        #expect(WireGuardPrivilege.version(in: "wireguard-tools v1.0.20250521 - https://git.zx2c4.com/wireguard-tools/") == "1.0.20250521")
    }

    @Test func statusLabels() {
        #expect(WireGuard.label(for: "Connecting") == "Activating…")
        #expect(WireGuard.label(for: "Connected") == "Activated")
        #expect(WireGuard.label(for: "Disconnecting") == "Deactivating…")
        #expect(WireGuard.label(for: "Disconnected") == "Deactivated")
        #expect(WireGuard.isTransitioning("Connecting") && !WireGuard.isTransitioning("Connected"))
    }

    @Test func flags() {
        #expect(WireGuard.flag(for: "si-home") == "🇸🇮")
        #expect(WireGuard.flag(for: "gb09-london") == "🇬🇧")
        #expect(WireGuard.flag(for: "Office") == "🏴‍☠️")
        #expect(WireGuard.flag(for: "12-x") == "🏴‍☠️")
    }

    @Test func barOrder() {
        let t = Self.sample
        // Stable by name, not connected-first, so ⌃N keeps meaning the same tunnel.
        #expect(WireGuard.barOrder(t, pinned: []).map(\.name) == ["gb09-london", "Office", "si-home"])
        #expect(WireGuard.barOrder(t, pinned: ["office", "si-home", "missing"]).map(\.name) == ["Office", "si-home"])
    }

    @Test func barConfig() throws {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        let c = try decoder.decode(HopConfig.self, from: Data("{ wireguard: { bar: false, barTunnels: ['si-home'] } }".utf8))
        let template = try decoder.decode(HopConfig.self, from: Data(AppSettings.template.utf8))
        #expect(template.wireguard.bar && template.wireguard.barTunnels.isEmpty)
        #expect(template.wireguard.keys == HopConfig.WireGuard.Keys())
        #expect(!template.wireguard.exclusive && !HopConfig().wireguard.exclusive)
        let k = try decoder.decode(HopConfig.self, from: Data("{ wireguard: { keys: { focus: 'alt+w', direct: 'alt+cmd' } } }".utf8))
        #expect(k.wireguard.keys.focus == "alt+w" && k.wireguard.keys.direct == "alt+cmd" && k.wireguard.keys.disconnectAll == "cmd+shift+j"
                && k.wireguard.keys.connectAll == "cmd+shift+k")
        #expect(HotkeySpec.parse("cmd+j")?.display == "⌘J" && HotkeySpec.parse("alt+cmd+1")?.display == "⌥⌘1")
        #expect(!c.wireguard.bar && c.wireguard.barTunnels == ["si-home"])
        #expect(HopConfig().wireguard.bar && HopConfig().wireguard.barTunnels.isEmpty)
    }

    @MainActor @Test func helperOffer() {
        #expect(WireGuardHelperOffer.shouldOffer(helperInstalled: false, declined: false, askedThisLaunch: false))
        #expect(!WireGuardHelperOffer.shouldOffer(helperInstalled: true, declined: false, askedThisLaunch: false))
        #expect(!WireGuardHelperOffer.shouldOffer(helperInstalled: false, declined: true, askedThisLaunch: false))
        #expect(!WireGuardHelperOffer.shouldOffer(helperInstalled: false, declined: false, askedThisLaunch: true))
    }
}
