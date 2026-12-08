# Dia Simplified Chinese Patch

An unofficial Simplified Chinese localization patch for Dia on Apple Silicon
Macs. `v0.1.0-rc.2` is a pre-release; full WebUI coverage is verified only for
Dia `1.41.1` (Build `84131`) on macOS 14+. Core mode has also been tested on
Dia `1.44.1` (Build `85212`).

The current source also fixes core-mode startup on Dia `1.58.2` (Build `91529`)
and adds native UI translations. These changes are not in the published rc.2 ZIP.
The signer strips restricted APNs entitlements, so official APNs push capability
is unavailable while patched. The menu library clears its own loader environment
after loading so nested helpers do not inherit an invalid relative library path.
Existing groups named exactly `Imported Tabs` also display in Chinese in Dia
1.58.2's native group headers and group chat actions. This changes presentation
only: saved names, rename fields, custom names and page titles stay intact.
A custom group with that exact default name receives the same display translation;
unrecognized view hierarchies are left unchanged. Group context actions such as
Add Icon, Separate Tabs, Copy All Links and Move to Bookmark Bar are also covered.

Download the macOS arm64 ZIP from GitHub Releases, verify its SHA-256 file,
quit Dia, then double-click `dia-zh.command`. The stable commands are `apply`,
`audit`, `status`, and `restore`.

The installer distinguishes `full`, `core`, and `incompatible` coverage.
Passing the structural checks for an unknown build does not give installation
permission: the current branch checks matching runtime evidence first. Unknown
builds never receive old WebUI replacements. Set `DIA_ZH_MODE=core` to
skip WebUI patching on a known build.

The patch preserves Dia's automatic updater. After an official update, stale
patch state is superseded and an older backup will never overwrite the newer
build.

This repository contains patch source, translations, tests, and hash
manifests only. It does not distribute Dia, official JS/HTML, user data,
backups, reports, or official binaries. The arm64 menu library is built by
GitHub Actions for Release archives.

See the [Chinese README](README.md) for installation, Code 6 troubleshooting,
signing details, recovery, and development instructions.

## Development branch for 1.60.1 (92169)

Runtime acceptance includes visible Chinese menus, a local page, the context menu, tab switching and restoration. The optional follower checks signed records and uses a per-app macOS language preference only on a verified official build. A core-only result never activates this preference. Run `./dia-zh.command match`, `follow-on` or `follow-off`.

The companion menu bar app is independent of native localization. It matches the current official Dia menu each time it opens. Renamed commands require a matching group, label and shortcut. It can refresh validated alias data in the background without reinstalling the app; offline or rejected updates leave the last usable catalog in place. The menu companion leaves settings, sidebar and Chat in Dia's own language.

On macOS 15 and 26, the stock Dia 1.60.1 menu stayed in English after the
per-app language preference was applied. The native UI patch did not pass
acceptance; same-build restoration did.

The separate menu-bar companion is a candidate that re-reads fixed commands
from the running, officially signed Dia each time it opens. It skips unknown
or ambiguous entries, requires one-time macOS Accessibility approval, and
does not change the browser, its preferences, or its updater. It can launch
at login. It translates its own menu, not the browser's settings or chat
interface. Build it on Apple Silicon with `./scripts/build-companion.zsh`.
