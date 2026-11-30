# Proposal

## Why

hop's WireGuard plugin drives WireGuard.app through `scutil --nc`, and macOS keeps only one WireGuard.app
tunnel active at a time, so `wireguard.exclusive: false` cannot actually hold several tunnels up. Bunny
needs several split tunnels (work, lab, home) up at once and toggled independently from the launcher.
`wg-quick` from Homebrew's `wireguard-tools` runs any number of tunnels side by side.

## What Changes

- **BREAKING**: The WireGuard plugin uses `wg-quick` only. WireGuard.app tunnels (`scutil --nc`) are no
  longer listed or controlled; their configs must be exported and placed in `/etc/wireguard` by the user.
- Tunnels are the `*.conf` files in `/etc/wireguard`; the tunnel name is the file name without `.conf`.
- Up/down runs `wg-quick up|down <name>` as root: through a password-free privileged helper when it is
  installed, otherwise through the macOS administrator prompt.
- New `hop wg helper install|uninstall|status` (and a Settings button) installs the helper with one
  administrator prompt and removes it again.
- `wireguard.exclusive` stays, default changes from `true` to `false`.
- New "Connect All WireGuard Tunnels" command, a `wireguard.keys.connectAll` bar key (default
  `cmd+shift+k`) and `hop wg up --all`. A failing tunnel does not stop the others; hop reports which failed.
- Status comes from the running interfaces, so tunnels started outside hop (e.g. `sudo wg-quick up x`)
  show as active.
- Missing `wg-quick` or an empty `/etc/wireguard` shows a row explaining the setup instead of a list.

## Capabilities

### New Capabilities
- `wireguard-tunnels`: listing, status and toggling of WireGuard tunnels in hop (launcher mode, bar,
  commands, CLI), including several at once and how hop gains root to do it.

### Modified Capabilities

## Impact

- Code: `hop/Plugins/WireGuard/*` (backend rewrite, bar, mode, commands, CLI, config), default config in
  `hop/Core/Settings.swift`, `hopTests/Plugins/WireGuardTests.swift`.
- New privileged helper (root-owned script + sudoers rule) installed outside the app bundle.
- Dependency: Homebrew `wireguard-tools` (`wg`, `wg-quick`) and `bash` ≥ 4 (wg-quick needs it).
- Docs: `README.md` WireGuard bullet and `hop wg` usage, SECURITY.md note on the sudoers grant.
- Users: must move tunnels from WireGuard.app to `/etc/wireguard/*.conf` themselves (keys never pass
  through hop) and deactivate the same tunnel in WireGuard.app.
