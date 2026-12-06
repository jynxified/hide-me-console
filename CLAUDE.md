# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

hide.me/console: an interactive Bash console for the hide.me VPN for Linux CLI (`/opt/hide.me`), plus a
system tray status indicator and an installer. Pure Bash, no build step. Licensed CC BY-NC-ND 4.0.

## Checks

There is no build and no test suite. Validate changes with:

```bash
bash -n hide-me-console.sh hide-me-status-indicator.sh install.sh
shellcheck hide-me-console.sh hide-me-status-indicator.sh install.sh
```

Real behavior can only be verified on a host with the hide.me CLI installed, a valid
`/opt/hide.me/accessToken.txt`, systemd, and (for the tray icon) `yad` in a graphical session.

## Architecture

Three independent scripts; there is no shared library, so helpers are **duplicated** between them
(e.g. `getCurrentVpn`, `getWanIpInformation`, color constants). A fix in one copy usually needs to
be applied to the other.

- `hide-me-console.sh`: interactive REPL. On start it checks the access token, prints the status, and
  scrapes the location list from `https://hide.me/en/network` (`getVpnList`: grep on `aria-label=` /
  `ServerMap`, diacritics stripped, sorted) into the global array `HIDEME_LOC_LIST`. Location IDs shown
  to the user are 1-based indexes into that array. The main `while` loop dispatches actions by
  matching the input (`c|connect`, `p|pconnect`, `d|disconnect`, `s|shuffle`, `n|next`, `i|info`,
  `l|locations`, `h|help`, `e|exit`, `x|dexit`); help texts live in `helpForAction`.
- VPN control is done entirely through the systemd template unit `hide.me@<location>.service`:
  - connect = `systemctl start`, persistent connect additionally `systemctl enable`;
    disconnect = `systemctl stop` + `disable`.
  - The current location is derived from the running unit name and must be decoded with
    `systemd-escape --unescape --instance`; names passed to `systemctl` must be encoded with
    `systemd-escape`. Location names can contain special characters, so keep this round-trip intact
    and keep user input quoted.
  - Location matching is case-insensitive substring matching (`grep -zi`); more than one hit is
    rejected as ambiguous.
- `hide-me-status-indicator.sh`: background tray icon. Kills any previous `yad` instance, writes SVG
  icons to `/tmp`, runs `yad --notification --listen` as a `coproc`, and every 2 s writes
  `icon:`/`tooltip:` commands to it from `refreshTrayIcon`. State is tracked in `LAST_VPN_STATE`
  (-1 unknown, 0 disconnected, 1 connected, 2 WAN IP lookup failed) and `LAST_VPN_NAME`; the WAN IP
  (scraped from ipinfo.io) is only re-fetched when state or location changes. Logs go to
  `~/.local/state/hide-me-status-indicator/` with a line-count cap.
- `install.sh`: downloads the repo zip from GitHub into `/tmp`, copies the console to
  `~/.local/bin/hide-me-console/`, patches `TimeoutStartSec`/`TimeoutStopSec` into
  `/opt/hide.me/hide.me@.service` via `sudo` (with `.bak` backup + `daemon-reload`), installs `yad`
  via `apt`, and creates an autostart `.desktop` launcher in `~/.config/autostart`.

Both the location scraping and the WAN IP lookup depend on third-party HTML layouts and break when
those pages change.

## Conventions

- On a release, bump the version in all places together: the history block in the header of
  `hide-me-console.sh`, the banner `Version x.y.z` in its main section, the ASCII banner and
  "What's new" section in `README.md`, and the `## History` list at the end of `README.md`.
