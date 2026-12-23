# Changelog

All notable changes to hop. Versions follow [Semantic Versioning](https://semver.org); entries
come from [Conventional Commits](https://www.conventionalcommits.org) via release-please.

## [0.1.0](https://github.com/pseudobun/hop/compare/v0.1.0-beta.6...v0.1.0) (2026-12-23)


### Features

* add custom themes from json5 files ([#18](https://github.com/pseudobun/hop/issues/18)) ([95d36df](https://github.com/pseudobun/hop/commit/95d36df6080c7bf04b3932661b0013e6761156cd))
* **calculator:** calculate with currency amounts such as "23,98 €/ 2" ([97a6a47](https://github.com/pseudobun/hop/commit/97a6a4705751f46f252bde160e7066402d41b15a))
* **calculator:** calculate with money, units and clock times in one evaluator ([50fa057](https://github.com/pseudobun/hop/commit/50fa057899a98a3ad1c9847fd6c39571d75db498))
* **calculator:** calculate with units such as "5 km / 2" and "5 km + 300 m" ([f011ab3](https://github.com/pseudobun/hop/commit/f011ab3c946badc7f8adaaab7c1fe60f929bb361))
* **calculator:** read percentages, discounts, fractions and operators written in words ([33c8b63](https://github.com/pseudobun/hop/commit/33c8b630e46a0e30c42e35f3136543c09baeb1a6))
* **calculator:** understand far more dates, plus number bases, percentages and VAT ([01031b9](https://github.com/pseudobun/hop/commit/01031b91f82e8e14e0c10ea25d958c67569a9894))
* **emoji:** add remove from recently used to the picker ([#67](https://github.com/pseudobun/hop/issues/67)) ([2fa6be1](https://github.com/pseudobun/hop/commit/2fa6be180c0458f5377c8183f0aed1006bd91755))
* **emoji:** remember the skin tone of recently used emoji ([#85](https://github.com/pseudobun/hop/issues/85)) ([6986c96](https://github.com/pseudobun/hop/commit/6986c96ad01abcb352838128824f70dbb9476b6a))
* **notes:** add task ticking, bracket wrap, link paste and rename ([#70](https://github.com/pseudobun/hop/issues/70)) ([56d68ca](https://github.com/pseudobun/hop/commit/56d68caf8aceb56805b477bdade40489cb5f0a67))
* **settings:** add an app picker to app list fields ([#64](https://github.com/pseudobun/hop/issues/64)) ([3278dc1](https://github.com/pseudobun/hop/commit/3278dc1c3007484f288a29995387dee0aa54344e))
* **settings:** check field values as you type and refuse ones that are wrong ([#32](https://github.com/pseudobun/hop/issues/32)) ([b997fc7](https://github.com/pseudobun/hop/commit/b997fc7fe150f5b463a44707199f93f4a2d49310))
* **settings:** one Plugins group, verified checks and a sortable plugin list ([#36](https://github.com/pseudobun/hop/issues/36)) ([a9a4967](https://github.com/pseudobun/hop/commit/a9a496779f2cbfbe3c1ecd7d430f4de3790bb513))
* **shelf:** bring an open shelf to the pointer with ⇧ and a shake ([b5ce418](https://github.com/pseudobun/hop/commit/b5ce4183ff966d0be850112a2f23cc0e73452cde))
* **shelf:** follow the pointer while the modifier stays down ([581420e](https://github.com/pseudobun/hop/commit/581420e2d63c5be0c88c4671be6bd2a5d064a2b5))
* **shelf:** keep the shelf next to the pointer instead of under it ([dcc00d2](https://github.com/pseudobun/hop/commit/dcc00d25a9c9e20112881344a5d21ca385c1643c))
* **shelf:** slide the open shelf to the pointer on every press of the modifier ([64a1525](https://github.com/pseudobun/hop/commit/64a15250d54eaae8c38687b9b9500bcec3167ffb))
* split hop into core and plugins, with installable plugins and SDKs ([#25](https://github.com/pseudobun/hop/issues/25)) ([d29d658](https://github.com/pseudobun/hop/commit/d29d658fd5f095b0721ecdcdfc3e9def4595d385))
* **ui:** add an optional animated background blur behind the launcher ([#76](https://github.com/pseudobun/hop/issues/76)) ([c214b9b](https://github.com/pseudobun/hop/commit/c214b9bd5522df990f39716cafb79a961e5a50e0))
* **ui:** add liquid glass design and a real entrance fade ([#52](https://github.com/pseudobun/hop/issues/52)) ([58cada4](https://github.com/pseudobun/hop/commit/58cada49e61eb47fd6d17ba824c8b472ed84c937))
* **ui:** animate wireguard switching and notes navigation ([#55](https://github.com/pseudobun/hop/issues/55)) ([1d7d04b](https://github.com/pseudobun/hop/commit/1d7d04b9a165b517edb12b0cdb75e1d21e48ee2f))
* **ui:** fade the launcher in and glide the selection between rows ([#42](https://github.com/pseudobun/hop/issues/42)) ([de8edbb](https://github.com/pseudobun/hop/commit/de8edbbfb7769f9e9103655663489d66b2bd851b))
* **ui:** make liquid glass more see-through and configurable ([#58](https://github.com/pseudobun/hop/issues/58)) ([1d133f5](https://github.com/pseudobun/hop/commit/1d133f5a02a12a7dc8c813a50693f5bd54a14337))
* **ui:** soften the launcher shadow and make motion configurable ([#73](https://github.com/pseudobun/hop/issues/73)) ([6314968](https://github.com/pseudobun/hop/commit/6314968a45c334966ef171013fdc514ff5d07e63))
* **updates:** add a beta channel and release betas from a beta branch ([#20](https://github.com/pseudobun/hop/issues/20)) ([6a8e9fb](https://github.com/pseudobun/hop/commit/6a8e9fb8038feb4d800fd175a7eec823cece8eb8))
* **updates:** add Update hop and Update Channel commands to the launcher ([#30](https://github.com/pseudobun/hop/issues/30)) ([1c36a00](https://github.com/pseudobun/hop/commit/1c36a002e9dc3546f1d613e3fa50033fa38f2abe))


### Bug Fixes

* apply config changes live and bring settings to front ([#59](https://github.com/pseudobun/hop/issues/59)) ([569f8e5](https://github.com/pseudobun/hop/commit/569f8e567b2e45ab272cb0117b3c71464c0ac841))
* **cask:** name the conflicting cask with its tap ([#46](https://github.com/pseudobun/hop/issues/46)) ([18a4680](https://github.com/pseudobun/hop/commit/18a4680a067a8927aeb6baa272de7dc0a6adf558))
* **cask:** name the conflicting cask with its tap ([#47](https://github.com/pseudobun/hop/issues/47)) ([51a5ac0](https://github.com/pseudobun/hop/commit/51a5ac0910e9b51bd32a3fb0d7cc583e058eb3bd))
* **cask:** use the current depends_on macos syntax ([e4ca387](https://github.com/pseudobun/hop/commit/e4ca3876bebadaaf02dd671561f3fa6a6b76c620))
* **cask:** use the current depends_on macos syntax ([#28](https://github.com/pseudobun/hop/issues/28)) ([cd2bde2](https://github.com/pseudobun/hop/commit/cd2bde2cfaf89084b809a566bcbb79f851e27f4b))
* **login:** keep dev builds out of login items ([#39](https://github.com/pseudobun/hop/issues/39)) ([e9bc463](https://github.com/pseudobun/hop/commit/e9bc46394d47f364d22e27879eea07a0b18466c3))
* **settings:** offer only the beta channel until a stable version exists ([#22](https://github.com/pseudobun/hop/issues/22)) ([d56a5f6](https://github.com/pseudobun/hop/commit/d56a5f65a8af23d8b5f250bcf6e963e1353001be))
* **settings:** offer only the beta channel until a stable version exists ([#24](https://github.com/pseudobun/hop/issues/24)) ([26407e4](https://github.com/pseudobun/hop/commit/26407e41e3d1f78273ca90b7b20a64db8c093f92))
* **ui:** fade the background blur instead of turning it on at each open ([#79](https://github.com/pseudobun/hop/issues/79)) ([6dbff6f](https://github.com/pseudobun/hop/commit/6dbff6f93ef4a38aeaa1de2b3fd3695724ca5368))
* **ui:** fade the launcher in instead of popping it up ([#49](https://github.com/pseudobun/hop/issues/49)) ([de18cff](https://github.com/pseudobun/hop/commit/de18cffb95de99c8db972395891d0afd0ed2696f))
* **ui:** remove the background blur ([#82](https://github.com/pseudobun/hop/issues/82)) ([90a09c8](https://github.com/pseudobun/hop/commit/90a09c8edf3fee1aecd870aab393d02a611b0ed0))

## [0.1.0-beta.6](https://github.com/pseudobun/hop/compare/v0.1.0-beta.5...v0.1.0-beta.6) (2026-11-11)


### ⚠ BREAKING CHANGES

* remove rings from main (kept on the experimental branch) ([#14](https://github.com/pseudobun/hop/issues/14))

### Performance

* cut memory and main-thread work in the launcher, clipboard and background tasks ([#15](https://github.com/pseudobun/hop/issues/15)) ([5b6874a](https://github.com/pseudobun/hop/commit/5b6874a481c0164848b1c2f2152d1d0d5cdf6f1c))


### Refactoring

* remove rings from main (kept on the experimental branch) ([#14](https://github.com/pseudobun/hop/issues/14)) ([b46fab6](https://github.com/pseudobun/hop/commit/b46fab60ea1cf1c134267d6086b1e3742d03c00c))

## [0.1.0-beta.5](https://github.com/pseudobun/hop/compare/v0.1.0-beta.4...v0.1.0-beta.5) (2026-11-11)


### Features

* **rings:** add radial gesture menus with built-in actions and app rings ([512c332](https://github.com/pseudobun/hop/commit/512c3320bad3310713edeef3db1b1cc5abc82de7))


### Bug Fixes

* **rings:** build on the CI toolchain and allow preset keystrokes in gitleaks ([49b5ba0](https://github.com/pseudobun/hop/commit/49b5ba097ed84ca79b72703b68a4bbfa0ddcacff))
* **security:** authenticate the CLI channel and gate code-running ring actions ([08ec786](https://github.com/pseudobun/hop/commit/08ec78644f5aa811ac343be8611a3fcd42fd2bd7))

## [0.1.0-beta.4](https://github.com/pseudobun/hop/compare/v0.1.0-beta.3...v0.1.0-beta.4) (2026-11-10)


### Features

* **dev:** build from source as hop Dev, next to the release hop ([#8](https://github.com/pseudobun/hop/issues/8)) ([a3f0603](https://github.com/pseudobun/hop/commit/a3f060386d755985fc75c0e1591ec1d7856ea047))

## [0.1.0-beta.3](https://github.com/pseudobun/hop/compare/v0.1.0-beta.2...v0.1.0-beta.3) (2026-11-10)


### Features

* **updates:** update silently and offer hop's and paw's updates in the launcher ([#5](https://github.com/pseudobun/hop/issues/5)) ([ad710a7](https://github.com/pseudobun/hop/commit/ad710a7129f66c05813595ebb3eab5b930f1a5fd))

## [0.1.0-beta.2](https://github.com/pseudobun/hop/compare/v0.1.0-beta.1...v0.1.0-beta.2) (2026-11-10)


### Features

* **updates:** install updates with Sparkle, as paw does ([#3](https://github.com/pseudobun/hop/issues/3)) ([1d2b0e2](https://github.com/pseudobun/hop/commit/1d2b0e2f24637a8f835e7d6e3c52d38eca932fe6))

## [0.1.0-beta.1](https://github.com/pseudobun/hop/releases/tag/v0.1.0-beta.1) (2026-11-10)

First public beta.

### Added

- App launcher on ⌘Space with frecency ranking, fallbacks (ChatGPT, Google, GitHub or any URL)
  and an action panel on ⌘K
- Inline answers: calculator, units, currencies, time zones, dates and colours
- Clipboard history, snippets with Raycast-compatible placeholders, and keyword expansion
- Notes over a folder of Markdown files (an Obsidian vault works as is)
- File search on Spotlight's index, shelves for dragging files around, emoji picker
- KeePassXC, WireGuard, Calendar, one-time codes from Messages, OCR and translation
- Uninstall apps with their leftovers, kill processes, clear Downloads, empty the Trash
- Caps Lock as a hyper key, global hotkeys for any command or app
- A Settings window that edits the commented `config.json5` in place, `${NAME}` values from
  a `.env` beside it
- A `hop` CLI for scripts and agents
- Signed and notarized release builds, a Homebrew cask (`brew install --cask pseudobun/tap/hop`)
  and a daily check for new releases (`updates.check`, `hop update`)
