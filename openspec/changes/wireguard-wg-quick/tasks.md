# Tasks

## 1. Privileged helper

- [x] 1.1 Add the helper script (embedded in `WireGuardPrivilege.swift`, checked by `scripts/test-wg-helper.sh`) accepting only `up|down|list|status` and a valid name with a root-owned, non-symlink, non-writable `/etc/wireguard/<name>.conf`; verify with a shell test that `up ../x`, `up a;b`, a 16-char name and a missing config exit non-zero without running wg-quick
- [x] 1.2 Add `WireGuardPrivilege` in Swift: `sudo -n` helper call, fallback to the administrator prompt, cancel → distinct result; verify with unit tests on argument quoting and name validation
- [ ] 1.3 Add helper install/uninstall/status (temp files → one admin prompt → `visudo -cf` → `install -o root`); verify on olympus that `hop wg helper install` then `sudo -n -l <helper>` shows `NOPASSWD`, and uninstall removes both files
- [x] 1.4 Document the grant in SECURITY.md and verify it names the helper path, sudoers file and what is trusted

## 2. wg-quick backend

- [x] 2.1 Check on a real Mac (olympus, with a test config) whether `/var/run/wireguard/*.name` and `*.sock` are readable without root; record the result in design.md
- [x] 2.2 Replace the scutil code in `WireGuard.swift` with: list from `/etc/wireguard`, status from `/var/run/wireguard` + `ifconfig -l` (helper `status` fallback), `setConnected` via `WireGuardPrivilege`; keep `WireGuardTunnel`'s shape (id = name); verify with unit tests on parsing fixture dirs (up, down, stale name file)
- [x] 2.3 Setup rows for missing `wg-quick`, unreadable or empty `/etc/wireguard`; verify each with a fixture test
- [x] 2.4 Update `hopTests/Plugins/WireGuardTests.swift` (drop scutil parsing tests, keep flags/barOrder/barConfig) and verify `just test` passes

## 3. Several at once and connect all

- [x] 3.1 Change `exclusive` default to `false` in `WireGuardConfig.swift` and the template in `hop/Core/Settings.swift`; verify the config test decodes the new default
- [x] 3.2 Add `connectAll()` (sequential, collects failures) and the "Connect All WireGuard Tunnels" command; verify with a fake backend test that one failure does not stop the rest
- [ ] 3.3 Add `wireguard.keys.connectAll` (default `cmd+shift+k`) to config, Settings and the bar; verify the key brings up every inactive tunnel in the running app
- [x] 3.4 CLI: `hop wg up --all`, `hop wg helper install|uninstall|status`, updated usage text; verify `hop wg up --all` exit code is non-zero when one tunnel fails
- [ ] 3.5 Settings: helper status + Install/Remove button in the WireGuard section; verify it reflects `hop wg helper status`
- [x] 3.6 README: WireGuard bullet, `hop wg` usage, migration steps from WireGuard.app, `AllowedIPs`/DNS caveat; BREAKING noted in the commit for release-please; verify README commands match `hop wg --help`

## 4. Integration

- [ ] 4.1 On olympus with two split test configs: toggle both from the bar with and without the helper, run Connect All / Disconnect All, start one with `sudo wg-quick up` outside hop and verify hop shows it active
