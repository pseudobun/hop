# Security policy

## Supported versions

hop is in beta. Only the latest release gets security fixes; it updates itself
(`hop update`), or run `brew upgrade --cask pseudobun/tap/hop`.

## Reporting a vulnerability

Please don't open a public issue. Report it privately:

- on GitHub: **Security → Report a vulnerability**
  (<https://github.com/pseudobun/hop/security/advisories/new>), or
- by email to **urban@bunnys.cloud**.

Include the hop version (`hop version`), your macOS version, the steps to reproduce and what
an attacker gains. You'll hear back within a few days; once a fix is released the advisory is
published with credit, unless you'd rather stay anonymous.

## Trust model

- **The CLI talks to the running hop over a Unix socket** in hop's Application Support folder
  (folder `0700`, socket `0600`). hop answers only a peer that runs as the same user and whose
  code satisfies hop's own designated requirement, i.e. the hop binary itself run as `hop`.
  Other apps and scripts can't drive the running hop.
- Requests are logged (`log show --predicate 'subsystem == "com.pseudobun.hop"' | grep ipc`) and
  more than 10 per second are refused.
- **Your config is code.** `keepass.passwordCommand` and `keepass.cli` run as you. Anything that
  can write `~/.config/hop/` (or the dotfiles repo it is linked from) can run commands through hop
  with hop's permissions. Review config changes like code changes.
- **Installed plugins are programs.** A plugin installed from GitHub (`hop plugin install`, or
  Settings → Plugins) runs as you, with your access to files and the network. hop shows its source
  and what it declares, and asks first. `plugins.install` in the config installs plugins
  without asking: the config is code. hop spawns each plugin as its own responsible process, so it does not inherit hop's
  Accessibility, Full Disk Access or other grants, but hop does not sandbox it otherwise.
  Secrets a plugin asks for live in the login Keychain and reach only that plugin.
- **WireGuard runs `wg-quick` as root.** Without the helper, each toggle asks for an administrator
  password. `hop wg helper install` (one prompt) adds `/private/etc/sudoers.d/hop-wg`, which lets
  only your user run `/Library/PrivilegedHelperTools/dev.pseudobun.hop.wg/control` as root without
  a password. That root-owned script accepts only `list`, `status`, `version`, and `up`/`down` of a
  valid tunnel name whose `/etc/wireguard/<name>.conf` is a root-owned regular file not writable by
  others, and runs its own root-owned copy of `bash`, `wg-quick`, `wg` and `wireguard-go` (Homebrew's
  prefix is writable by you, so it is never run as root). wg-quick runs `PreUp`/`PostUp` hooks from
  those configs as root: the configs are trusted. `hop wg helper uninstall --yes` removes the grant.
- hop's state files are written `0600` inside a `0700` folder; secrets (OpenAI key, KeePassXC
  master password) live in the login Keychain.
