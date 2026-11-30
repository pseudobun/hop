# wireguard-tunnels Specification

## Purpose

How hop lists WireGuard tunnels configured for `wg-quick`, shows their state, and brings one, several or
all of them up and down from the launcher, the bar and the `hop wg` CLI.

## Requirements

### Requirement: Tunnels come from /etc/wireguard
hop SHALL list one tunnel per `*.conf` file in `/etc/wireguard`, named by the file name without `.conf`,
and SHALL NOT list WireGuard.app tunnels.

#### Scenario: Configs present
- **WHEN** `/etc/wireguard` contains `bclab.conf` and `si-home.conf`
- **THEN** the WireGuard mode, the bar and `hop wg list` show the tunnels `bclab` and `si-home`

#### Scenario: Nothing set up
- **WHEN** `wg-quick` is not installed, or `/etc/wireguard` has no `*.conf`
- **THEN** the WireGuard mode shows one row saying what is missing and how to set it up, and `hop wg list` exits non-zero with the same message

### Requirement: State reflects running interfaces
A tunnel SHALL show as active when its `wg-quick` interface is up, regardless of whether hop started it.

#### Scenario: Started outside hop
- **WHEN** the user runs `sudo wg-quick up bclab` in a terminal and opens the WireGuard mode
- **THEN** `bclab` shows as activated

#### Scenario: Transition shown
- **WHEN** the user toggles a tunnel
- **THEN** its row or pill shows Activating… / Deactivating… until the interface is up or gone, then a HUD reports the result

### Requirement: Several tunnels at once
With `wireguard.exclusive: false` (the default), activating a tunnel SHALL leave the other active tunnels
up. With `wireguard.exclusive: true`, hop SHALL take the other active tunnels down first.

#### Scenario: Second tunnel
- **WHEN** `bclab` is active and the user activates `si-home` with `exclusive: false`
- **THEN** both `bclab` and `si-home` are active

#### Scenario: Exclusive
- **WHEN** `bclab` is active and the user activates `si-home` with `exclusive: true`
- **THEN** `bclab` goes down before `si-home` comes up

#### Scenario: CLI keep
- **WHEN** `exclusive: true` and the user runs `hop wg up si-home --keep`
- **THEN** other active tunnels stay up

### Requirement: Connect all and disconnect all
hop SHALL offer connect-all and disconnect-all as launcher commands, bar keys (`wireguard.keys.connectAll`,
`wireguard.keys.disconnectAll`) and CLI (`hop wg up --all`, `hop wg down-all`). Each SHALL act on every
tunnel that needs it, continue past failures, and report which tunnels failed. Connect-all SHALL ignore
`exclusive`.

#### Scenario: One fails
- **WHEN** the user runs `hop wg up --all` and `si-home.conf` is invalid
- **THEN** the other tunnels come up, the output names `si-home` with its error, and the exit code is non-zero

#### Scenario: Nothing to do
- **WHEN** every tunnel is already active and the user runs Connect All
- **THEN** hop reports that all tunnels are already connected and runs nothing

### Requirement: Root through helper or administrator prompt
hop SHALL run `wg-quick up|down` as root through the installed privileged helper without asking for a
password, and SHALL fall back to the macOS administrator prompt when the helper is not installed or
refuses. The helper SHALL only run `up` or `down` on a name that has a root-owned config in
`/etc/wireguard`, and SHALL reject any other argument.

#### Scenario: Helper installed
- **WHEN** the helper is installed and the user toggles a tunnel
- **THEN** the tunnel toggles without any password prompt

#### Scenario: No helper
- **WHEN** the helper is not installed and the user toggles a tunnel
- **THEN** macOS shows the administrator prompt; on cancel the tunnel stays as it was and hop shows "cancelled"

#### Scenario: Name outside /etc/wireguard
- **WHEN** anything calls the helper with `up ../../tmp/x` or a name with no root-owned `/etc/wireguard/<name>.conf`
- **THEN** the helper exits non-zero without running `wg-quick`

### Requirement: Helper install and removal
`hop wg helper install` and a Settings button SHALL install the helper after one administrator prompt;
`hop wg helper uninstall` SHALL remove it and its sudoers rule; `hop wg helper status` SHALL report whether
it is installed and working. The sudoers rule SHALL grant only the installing user and only the helper.

#### Scenario: Install
- **WHEN** the user runs `hop wg helper install` and approves the prompt
- **THEN** `hop wg helper status` reports installed and later toggles need no password

#### Scenario: Uninstall
- **WHEN** the user runs `hop wg helper uninstall --yes` and approves the prompt
- **THEN** the helper and its sudoers rule are gone and toggles fall back to the administrator prompt
