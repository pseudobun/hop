# Design

## Context

`hop/Plugins/WireGuard/` today: `WireGuard.swift` (scutil backend + `WireGuardMode` + commands),
`WireGuardBar.swift` (pills, keys, exclusive logic), `WireGuardCommandLine.swift` (`hop wg`),
`WireGuardConfig.swift`, `WireGuardPlugin.swift` (settings UI). UI code keys tunnels by `serviceID` and
reads scutil statuses (`Connected`, `Connecting`…). Reference implementation for the privileged part:
github.com/martines3000/vpn-tunnels (`Scripts/InstallHelper.sh`). Root config dir on macOS is
`/etc/wireguard` → `/private/etc/wireguard`.

## Goals / Non-Goals

**Goals:** keep the UI (mode, bar, keys, HUDs, flags, `barTunnels`) unchanged apart from the new
connect-all key; swap the backend underneath.

**Non-Goals:** importing configs from WireGuard.app; editing configs in hop; start-on-login / on-demand
rules; detecting conflicting `AllowedIPs` between tunnels; Intel Homebrew prefix beyond a PATH lookup.

## Decisions

1. **Backend behind the same tunnel model.** `WireGuardTunnel` keeps `name`, `isConnected`, `status`;
   `serviceID` becomes the tunnel name (stable id). Statuses stay the same strings so the mode and bar
   keep their transition logic. `WireGuard.list/setConnected/waitUntilSettled/stopOthers/disconnectAll`
   keep their signatures; only the bodies change. Smallest diff to bar and mode.

2. **Listing without root.** `/etc/wireguard` is usually `root:wheel 755` with `600` files, so the user can
   list names but not read contents. hop lists `*.conf` names via `FileManager`. If the directory is not
   listable (`700`), hop asks the helper for `list`; without a helper it shows the setup row naming
   `sudo chmod 755 /etc/wireguard`. Alternative (always via helper) rejected: listing would then need a
   password without the helper.

3. **Status without root.** `wg-quick` on macOS writes `/var/run/wireguard/<name>.name` (contents:
   `utunN`) and creates `/var/run/wireguard/utunN.sock`. A tunnel is up when the name file exists, its
   `utunN` appears in `ifconfig -l`, and the socket exists. Same check wg-quick itself uses (incl. its
   ±2 s mtime tolerance). Alternative from the reference repo (`PostUp` hook writing `ifconfig desc`)
   rejected: needs editing every config. If `/var/run/wireguard` is not readable by the user, fall back
   to `helper status`.
   **Checked on sanctum (task 2.1):** `/var/run/wireguard` is `root:daemon 755`, so its entries are
   listable and `stat`-able, but wireguard-go writes `<name>.name` `0400 root` and `utunN.sock`
   `0700 root`. The name file is unreadable without root. So, without the helper, the interface is
   matched by mtime instead: a `utunN.sock` within ±2 s of the name file whose `utunN` is live (the
   same tolerance wg-quick uses). With the helper, `helper status` is used whenever a name file is
   unreadable.

4. **Privileged helper = small root-owned shell script, not a copy of hop.** Installed at
   `/Library/PrivilegedHelperTools/dev.pseudobun.hop.wg` (root:wheel 755), sudoers rule
   `/etc/sudoers.d/hop-wg`: `#<uid> ALL=(root) NOPASSWD: NOSETENV: /Library/PrivilegedHelperTools/dev.pseudobun.hop.wg`.
   The script: fixed `PATH`, accepts only `up|down|list|status` and a name matching `^[A-Za-z0-9_=+.-]{1,15}$`
   (wg-quick's own interface-name rule), requires `/etc/wireguard/<name>.conf` to be a root-owned regular
   file, not a symlink, not group/world-writable, then execs `wg-quick`. The sudoers rule names the helper
   without arguments because the allowed names change whenever configs are added; the name validation in
   the root-owned script is the boundary. Homebrew's prefix is owned by the user (checked on olympus:
   `/opt/homebrew/bin/wg-quick` is `pseudobun:admin`), so running it as root through a password-free
   grant would hand root to anything running as the user. The installer therefore copies `bash`,
   `wg-quick`, `wg`, `wireguard-go` and their `/opt/homebrew` dylibs into `<helper>/tools` (root:wheel,
   700), rewrites the dylib paths to `@loader_path` and ad-hoc signs them, as the reference repo does.
   The helper only runs that copy, with a fixed `PATH`. Reinstall after upgrading wireguard-tools.
   Alternatives: sudoers rule per tunnel name (the reference repo; needs reinstall per new tunnel),
   SMAppService/XPC helper (needs a signed blessed helper and much more code), running the Homebrew
   binaries directly (root escalation, rejected).

5. **Fallback = `AppleScript.run("do shell script … with administrator privileges")`**, the same pattern
   `Processes.swift` uses for kill. Arguments shell-quoted, name validated with the same regex in Swift
   first. Install and uninstall run through the same prompt: hop writes the script and sudoers rule to a
   temp dir, the privileged command validates with `visudo -cf`, then installs with `install -o root -m`.

6. **Choice per call.** `sudo -n <helper> …` first; exit status 1 with sudo's "a password is required"
   message (or helper missing) → administrator prompt. Other helper failures are reported, not retried
   through the prompt.

7. **Connect all.** Sequential `up` per inactive tunnel (wg-quick edits routes and DNS; parallel runs
   race), collect failures, one HUD/summary at the end. Bar key `connectAll` defaults to `cmd+shift+k`.

8. **Config.** `exclusive` default → `false` in `HopConfig.WireGuard` and the default config template;
   new `keys.connectAll`. No other new settings.

## Risks / Trade-offs

- [Overlapping `AllowedIPs` / two full tunnels fight over the default route; last `DNS =` wins] → document
  in README; not detected.
- [Sudoers grant runs `wg-quick` as root, and wg-quick runs `PostUp`/`PreUp` hooks from configs] → configs
  must be root-owned and not writable by others (checked by the helper); README/SECURITY.md say configs
  are trusted.
- [Homebrew prefix is user-writable; a user-level compromise could swap `wg-quick`] → the helper runs only
  its root-owned copy; the copy goes stale on a wireguard-tools upgrade until `hop wg helper install` runs
  again (`hop wg helper status` says so).
- [Same tunnel active in WireGuard.app] → setup row and README tell the user to remove it there.
- [Breaking for anyone using the WireGuard.app path] → CHANGELOG `BREAKING`, README migration steps.

## Migration Plan

User: WireGuard.app → Export Tunnels to Zip → `sudo install -m 600 -o root -g wheel *.conf /etc/wireguard/`
→ delete or deactivate the tunnels in WireGuard.app → `hop wg helper install` (optional). Rollback: install
the previous hop release; `hop wg helper uninstall` removes the grant.
