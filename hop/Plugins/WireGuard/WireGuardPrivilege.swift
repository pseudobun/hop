import Foundation

/// Runs `wg-quick` as root: through the password-free helper when it is installed
/// (`hop wg helper install`), otherwise through one macOS administrator prompt.
nonisolated enum WireGuardPrivilege {
    static let helperDir = "/Library/PrivilegedHelperTools/dev.pseudobun.hop.wg"
    static var control: String { helperDir + "/control" }
    static let sudoersRule = "/private/etc/sudoers.d/hop-wg"
    static let configDir = "/private/etc/wireguard"

    enum Outcome: Equatable, Sendable {
        case ok
        /// The administrator prompt was dismissed.
        case cancelled
        case failed(String)

        var message: String? {
            switch self {
            case .ok: nil
            case .cancelled: "cancelled"
            case .failed(let m): m
            }
        }
    }

    /// wg-quick's own interface-name rule; also keeps names free of slashes and shell syntax.
    static func isValidName(_ name: String) -> Bool {
        name.wholeMatch(of: #/[A-Za-z0-9_=+.\-]{1,15}/#) != nil
    }

    /// Homebrew prefix holding `wg-quick` (`/opt/homebrew`, else `/usr/local`), nil when not installed.
    static var brewPrefix: String? {
        ["/opt/homebrew", "/usr/local"].first { FileManager.default.isExecutableFile(atPath: $0 + "/bin/wg-quick") }
    }

    static var helperInstalled: Bool { FileManager.default.fileExists(atPath: control) }

    /// Single-quoted for a POSIX shell.
    static func shellQuoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: - Running

    /// `wg-quick up|down` for each name in order; a failure does not stop the rest.
    /// The helper first; without it (or when sudo wants a password) the remaining names
    /// go through a single administrator prompt.
    /// `onEach` hears each name as it finishes (helper), or all at once after the prompt.
    static func run(_ action: String, _ names: [String],
                    onEach: @Sendable (String, Outcome) async -> Void = { _, _ in }) async -> [String: Outcome] {
        precondition(action == "up" || action == "down")
        var results: [String: Outcome] = [:]
        var rest = names.filter { name in
            guard isValidName(name) else { results[name] = .failed("invalid tunnel name"); return false }
            return true
        }
        if helperInstalled {
            while let name = rest.first {
                guard let r = try? await ProcessRunner.run("/usr/bin/sudo", ["-n", control, action, name], timeout: .seconds(30))
                else { break }
                if !r.ok && needsPassword(r.err) { break }
                let outcome: Outcome = r.ok ? .ok : .failed(lastLine(r.err, r.out) ?? "wg-quick \(action) failed")
                results[name] = outcome
                rest.removeFirst()
                await onEach(name, outcome)
            }
        }
        guard !rest.isEmpty else { return results }
        let prompted = await prompted(action, rest)
        for name in rest {
            let outcome = prompted[name] ?? .failed("not run")
            results[name] = outcome
            await onEach(name, outcome)
        }
        return results
    }

    static func run(_ action: String, _ name: String) async -> Outcome {
        await run(action, [name])[name] ?? .failed("not run")
    }

    /// Tunnel names in /etc/wireguard through the helper, when the user cannot list the directory.
    static func helperList() async -> [String]? {
        await helperLines("list")
    }

    /// Names of the tunnels that are up, through the helper, when /var/run/wireguard is not readable.
    static func helperStatus() async -> [String]? {
        await helperLines("status")
    }

    private static func helperLines(_ sub: String) async -> [String]? {
        guard helperInstalled, let r = try? await ProcessRunner.run("/usr/bin/sudo", ["-n", control, sub], timeout: .seconds(5)), r.ok
        else { return nil }
        return r.out.split(separator: "\n").map(String.init).filter(isValidName)
    }

    static func needsPassword(_ err: String) -> Bool {
        err.contains("password is required") || err.contains("a terminal is required")
    }

    static func lastLine(_ texts: String...) -> String? {
        for t in texts {
            if let l = t.split(separator: "\n").last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                return l.trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    /// One administrator prompt running wg-quick for every name; prints `ok\tname` or
    /// `fail\tname\tmessage` per name, so one failure does not hide the others.
    private static func prompted(_ action: String, _ names: [String]) async -> [String: Outcome] {
        guard let brew = brewPrefix else { return Dictionary(uniqueKeysWithValues: names.map { ($0, .failed("wg-quick is not installed")) }) }
        let script = batchScript(action, names, brew: brew)
        let source = "do shell script \(AppleScript.quoted(script)) with administrator privileges"
        guard let r = try? await AppleScript.run(source) else {
            return Dictionary(uniqueKeysWithValues: names.map { ($0, .failed("osascript did not run")) })
        }
        if !r.ok {
            let outcome: Outcome = r.err.contains("-128") || r.err.lowercased().contains("canceled") ? .cancelled
                : .failed(lastLine(r.err) ?? "administrator prompt failed")
            return Dictionary(uniqueKeysWithValues: names.map { ($0, outcome) })
        }
        return parseBatch(r.out, names: names)
    }

    static func batchScript(_ action: String, _ names: [String], brew: String) -> String {
        let bash = shellQuoted(brew + "/opt/bash/bin/bash"), wgQuick = shellQuoted(brew + "/bin/wg-quick")
        var s = "export PATH=\(shellQuoted(brew + "/bin")):/usr/bin:/bin:/usr/sbin:/sbin\n"
        for n in names {
            let q = shellQuoted(n), conf = shellQuoted("\(configDir)/\(n).conf")
            s += "if out=$(\(bash) \(wgQuick) \(action) \(conf) 2>&1); then printf 'ok\\t%s\\n' \(q); "
            s += "else printf 'fail\\t%s\\t%s\\n' \(q) \"$(printf '%s' \"$out\" | /usr/bin/grep -v '^[[:space:]]*$' | /usr/bin/tail -n 1)\"; fi\n"
        }
        return s + "exit 0"
    }

    static func parseBatch(_ out: String, names: [String]) -> [String: Outcome] {
        var results: [String: Outcome] = [:]
        // `do shell script` turns \n into \r.
        for line in out.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let f = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 2, names.contains(f[1]) else { continue }
            results[f[1]] = f[0] == "ok" ? .ok : .failed(f.count > 2 && !f[2].isEmpty ? f[2] : "wg-quick failed")
        }
        for n in names where results[n] == nil { results[n] = .failed("no result") }
        return results
    }

    // MARK: - Helper install

    enum HelperState: Equatable {
        case notInstalled
        /// Installed, but sudo asks for a password (sudoers rule missing or for another user).
        case noGrant
        /// Its copy of wireguard-tools differs from Homebrew's: install again after an upgrade.
        case stale(helper: String, brew: String)
        case ready(version: String)

        var summary: String {
            switch self {
            case .notInstalled: "not installed"
            case .noGrant: "installed, but sudo asks for a password; install again"
            case .stale(let h, let b): "installed with wireguard-tools \(h), Homebrew has \(b); install again"
            case .ready(let v): "installed (wireguard-tools \(v))"
            }
        }
    }

    static func helperState() async -> HelperState {
        guard helperInstalled else { return .notInstalled }
        guard let r = try? await ProcessRunner.run("/usr/bin/sudo", ["-n", control, "version"], timeout: .seconds(5)), r.ok else {
            return .noGrant
        }
        let helper = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
        if let brew = brewPrefix,
           let b = try? await ProcessRunner.run(brew + "/bin/wg", ["--version"], timeout: .seconds(5)), b.ok {
            let brewVersion = version(in: b.out)
            if let brewVersion, brewVersion != helper { return .stale(helper: helper, brew: brewVersion) }
        }
        return .ready(version: helper)
    }

    /// "wireguard-tools v1.0.20250521 - https://…" → "1.0.20250521".
    static func version(in text: String) -> String? {
        text.firstMatch(of: /v(\d[\w.]*)/).map { String($0.1) }
    }

    /// Copies the toolchain and the helper into place and adds the sudoers rule (one prompt).
    static func installHelper() async -> Outcome {
        guard let brew = brewPrefix else { return .failed("wg-quick is not installed (brew install wireguard-tools bash)") }
        guard FileManager.default.isExecutableFile(atPath: brew + "/opt/bash/bin/bash") else {
            return .failed("wg-quick needs bash 4 or later (brew install bash)")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hop-wg-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try controlScript.write(to: dir.appendingPathComponent("control"), atomically: true, encoding: .utf8)
            try installScript.write(to: dir.appendingPathComponent("install.sh"), atomically: true, encoding: .utf8)
        } catch {
            return .failed("could not stage the helper: \(error.localizedDescription)")
        }
        defer { try? FileManager.default.removeItem(at: dir) }
        let cmd = ["/bin/bash", dir.appendingPathComponent("install.sh").path, String(getuid()),
                   dir.appendingPathComponent("control").path, brew].map(shellQuoted).joined(separator: " ")
        return await admin(cmd)
    }

    static func uninstallHelper() async -> Outcome {
        await admin("/bin/rm -f \(shellQuoted(sudoersRule)) && /bin/rm -rf \(shellQuoted(helperDir))")
    }

    private static func admin(_ cmd: String) async -> Outcome {
        let source = "do shell script \(AppleScript.quoted(cmd + " 2>&1")) with administrator privileges"
        guard let r = try? await AppleScript.run(source) else { return .failed("osascript did not run") }
        if r.ok { return .ok }
        if r.err.contains("-128") { return .cancelled }
        return .failed(lastLine(r.err) ?? "failed")
    }

    // MARK: - Scripts

    /// The helper sudo runs as root. Only up/down on a root-owned config in /etc/wireguard,
    /// with the root-owned copy of wireguard-tools next to it.
    static let controlScript = #"""
    #!/bin/bash
    # hop WireGuard helper: wg-quick up|down for the tunnels in /etc/wireguard, as root.
    # Installed by `hop wg helper install`; removed by `hop wg helper uninstall`.
    set -u
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin
    umask 077
    here=/Library/PrivilegedHelperTools/dev.pseudobun.hop.wg
    tools="$here/tools"
    configs=/private/etc/wireguard
    names='^[A-Za-z0-9_=+.-]{1,15}$'

    fail() { printf '%s\n' "$*" >&2; exit 2; }

    unsafe() {
        local p perms
        p=$1
        [[ -e "$p" && ! -L "$p" && "$(/usr/bin/stat -f %u "$p")" == 0 ]] || return 0
        perms=$(/usr/bin/stat -f %Sp "$p")
        [[ "${perms:5:1}" == w || "${perms:8:1}" == w ]]
    }

    up_now() {
        local n=$1 iface
        [[ -f "/var/run/wireguard/$n.name" ]] || return 1
        iface=$(< "/var/run/wireguard/$n.name")
        [[ "$iface" =~ ^utun[0-9]+$ && -S "/var/run/wireguard/$iface.sock" ]]
    }

    unsafe "$configs" && fail "$configs must be owned by root and not writable by others"

    case "${1:-}" in
    list)
        [[ $# == 1 ]] || fail "usage: control list"
        for f in "$configs"/*.conf; do
            n=${f##*/}; n=${n%.conf}
            [[ -f "$f" && "$n" =~ $names ]] && printf '%s\n' "$n"
        done
        exit 0 ;;
    status)
        [[ $# == 1 ]] || fail "usage: control status"
        for f in "$configs"/*.conf; do
            n=${f##*/}; n=${n%.conf}
            [[ "$n" =~ $names ]] && up_now "$n" && printf '%s\n' "$n"
        done
        exit 0 ;;
    version)
        [[ $# == 1 ]] || fail "usage: control version"
        "$tools/wg" --version | /usr/bin/sed -nE 's/.*v([0-9][^ ]*).*/\1/p'
        exit 0 ;;
    up|down)
        [[ $# == 2 ]] || fail "usage: control up|down <name>"
        name=$2
        [[ "$name" =~ $names ]] || fail "invalid tunnel name"
        conf="$configs/$name.conf"
        [[ -f "$conf" ]] || fail "no $conf"
        unsafe "$conf" && fail "$conf must be owned by root and not writable by others"
        for t in "$tools" "$tools"/*; do unsafe "$t" && fail "unsafe helper file $t"; done
        PATH="$tools:$PATH" exec "$tools/bash" "$tools/wg-quick" "$1" "$conf" ;;
    *)
        fail "usage: control list|status|version|up <name>|down <name>" ;;
    esac
    """#

    /// Runs as root from the administrator prompt: <uid> <staged control> <brew prefix>.
    static let installScript = #"""
    #!/bin/bash
    set -euo pipefail
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin
    umask 022
    [[ $EUID == 0 && $# == 3 ]] || { echo 'usage: install.sh <uid> <control> <brew prefix>' >&2; exit 1; }
    uid=$1; control_src=$2; brew=$3
    [[ "$uid" =~ ^[1-9][0-9]*$ ]] || { echo "invalid uid $uid" >&2; exit 1; }
    [[ "$brew" == /opt/homebrew || "$brew" == /usr/local ]] || { echo "unexpected prefix $brew" >&2; exit 1; }
    parent=/Library/PrivilegedHelperTools
    dest="$parent/dev.pseudobun.hop.wg"
    rule=/private/etc/sudoers.d/hop-wg
    /usr/bin/install -d -m 755 -o root -g wheel "$parent"
    stage=$(/usr/bin/mktemp -d "$parent/.hop-wg.XXXXXXXX")
    rule_tmp=
    trap '/bin/rm -rf "$stage"; [[ -z "$rule_tmp" ]] || /bin/rm -f "$rule_tmp"' EXIT
    payload="$stage/payload"; tools="$payload/tools"
    /usr/bin/install -d -m 755 -o root -g wheel "$payload"
    /usr/bin/install -d -m 700 -o root -g wheel "$tools"
    /usr/bin/install -m 755 -o root -g wheel "$control_src" "$payload/control"

    # A root-owned copy of the toolchain: Homebrew's prefix is writable by the user.
    for b in "$brew/opt/bash/bin/bash" "$brew/bin/wg-quick" "$brew/bin/wg" "$brew/bin/wireguard-go"; do
        [[ -x "$b" ]] || { echo "missing $b (brew install wireguard-tools wireguard-go bash)" >&2; exit 1; }
        /usr/bin/install -m 700 -o root -g wheel "$(/bin/realpath "$b")" "$tools/${b##*/}"
    done

    deps() { /usr/bin/otool -L "$1" | /usr/bin/awk 'NR > 1 { print $1 }'; }

    # Pull in the Homebrew libraries they link, and the ones those link.
    changed=1
    while (( changed )); do
        changed=0
        for f in "$tools"/*; do
            [[ "${f##*/}" == wg-quick ]] && continue
            while IFS= read -r dep; do
                case "$dep" in
                "$brew"/*)
                    lib=${dep##*/}
                    if [[ ! -e "$tools/$lib" ]]; then
                        /usr/bin/install -m 700 -o root -g wheel "$(/bin/realpath "$dep")" "$tools/$lib"
                        changed=1
                    fi ;;
                /usr/lib/*|/System/Library/*) ;;
                *) echo "unexpected dependency $dep in ${f##*/}" >&2; exit 1 ;;
                esac
            done < <(deps "$f")
        done
    done

    for f in "$tools"/*; do
        [[ "${f##*/}" == wg-quick ]] && continue
        while IFS= read -r dep; do
            case "$dep" in
            "$brew"/*)
                lib=${dep##*/}
                if [[ "$lib" == "${f##*/}" ]]; then
                    /usr/bin/install_name_tool -id "@loader_path/$lib" "$f" 2>/dev/null
                else
                    /usr/bin/install_name_tool -change "$dep" "@loader_path/$lib" "$f" 2>/dev/null
                fi ;;
            esac
        done < <(deps "$f")
        /usr/bin/codesign --force --sign - "$f" 2>/dev/null
    done
    /bin/chmod -RN "$payload"
    /usr/bin/env -i "$tools/bash" --noprofile --norc -c '(( BASH_VERSINFO[0] >= 4 ))' || { echo "bash 4 or later required" >&2; exit 1; }
    "$tools/wg" --version >/dev/null

    rule_tmp=$(/usr/bin/mktemp /private/etc/sudoers.d/.hop-wg.XXXXXXXX)
    printf '#%s ALL=(root) NOPASSWD: NOSETENV: %s\n' "$uid" "$dest/control" > "$rule_tmp"
    /usr/sbin/chown root:wheel "$rule_tmp"
    /bin/chmod 440 "$rule_tmp"
    /usr/sbin/visudo -cf "$rule_tmp" >/dev/null

    [[ -L "$dest" || -L "$rule" ]] && { echo "helper path is a symbolic link" >&2; exit 1; }
    [[ -e "$dest" ]] && /bin/mv "$dest" "$stage/previous"
    /bin/mv "$payload" "$dest"
    /bin/mv -f "$rule_tmp" "$rule"
    rule_tmp=
    # Only hop's rule: a full `visudo -c` fails on unrelated files (e.g. a 0644 sudoers.d entry).
    /usr/sbin/visudo -cf "$rule" >/dev/null
    echo "installed $dest"
    """#
}
