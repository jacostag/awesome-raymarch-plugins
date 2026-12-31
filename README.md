# awesome-raymarch-plugins

[![CI](https://github.com/jacostag/awesome-raymarch-plugins/actions/workflows/ci.yml/badge.svg)](https://github.com/jacostag/awesome-raymarch-plugins/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Lua 5.4](https://img.shields.io/badge/Lua-5.4-blue.svg)](https://www.lua.org/)
[![Platforms](https://img.shields.io/badge/Platforms-Linux%20%7C%20macOS-informational.svg)](#plugins-by-category)

A community collection of Lua plugins for the [Raymarch](https://github.com/SylvanFranklin/raymarch) keyboard launcher — built to work on both the **Linux Blood port** and the **macOS Swift app**. Inspired by [`bergercookie/awesome-albert-plugins`](https://github.com/bergercookie/awesome-albert-plugins).

> **Thanks to [`@SylvanFranklin`](https://github.com/SylvanFranklin)** for creating [Raymarch](https://github.com/SylvanFranklin/raymarch) and the original bundled plugins.

---

## Preview

![Raymarch plugins demo](docs/demo.gif)

| All plugins (`plugin:`) | Plugin manager (`plugins`) |
| :---: | :---: |
| ![All plugins](docs/screenshots/all-plugins.png) | ![Plugins manager](docs/screenshots/plugins.png) |
| **Obsidian (`obsidian:`)** | **Windows (`windows:`)** |
| ![Obsidian plugin](docs/screenshots/obsidian.png) | ![Windows plugin](docs/screenshots/window.png) |
| **Run Command (`run: command`)** | **Calculator (`calculator:`)** |
| ![Run plugin](docs/screenshots/run.png) | ![Calculator plugin](docs/screenshots/calc.png) |
| **Power actions (`power`)** | **KDE Settings (`kde settings`)** |
| ![Power plugin](docs/screenshots/power.png) | ![KDE Settings plugin](docs/screenshots/kde-settings.png) |
| **Taskwarrior (`tasks`)** | **Recent Downloads (`downloads`)** |
| ![Taskwarrior plugin](docs/screenshots/tasks.png) | ![Downloads plugin](docs/screenshots/downloads.png) |
| **Listening Ports (`ports`)** | **Wi-Fi (`wifi`)** |
| ![Ports plugin](docs/screenshots/ports.png) | ![Wi-Fi plugin](docs/screenshots/wifi.png) |

---

## Quick Start

### Linux

Already have [Raymarch (Blood port)](#getting-raymarch-blood--wgpu) installed? Clone this repo and copy the plugins in:

```sh
git clone https://github.com/jacostag/awesome-raymarch-plugins.git
mkdir -p ~/.local/share/raymarch/plugins
cp -r awesome-raymarch-plugins/plugins/* ~/.local/share/raymarch/plugins/
raymarch --check
```

To update later:

```sh
cd awesome-raymarch-plugins && git pull
cp -r plugins/* ~/.local/share/raymarch/plugins/
raymarch --check
```

Files without a `--[[raymarch` header (macOS-only and partial helpers) are safely ignored by Linux Raymarch.

### macOS

Get upstream Raymarch from [`SylvanFranklin/raymarch`](https://github.com/SylvanFranklin/raymarch). All macOS built-in and dual-mode plugins are already bundled inside `Raymarch.app`.

---

## Plugins by Category

Platform labels:

- **Both** — works on Linux (Blood launcher) and macOS (Swift app).
- **Linux** — Linux-only plugin for the Blood launcher.
- **Partial** — helper logic exists, no Linux `--[[raymarch` header yet.
- **macOS** — bundled macOS-only native helper.

Jump to: [Productivity & Notes](#1-productivity--notes) · [System & Window Control](#2-system--window-control) · [Developer & Terminal](#3-developer--terminal) · [Media & Audio](#4-media--audio) · [Passwords & Clipboard](#5-passwords--clipboard) · [Web & Communication](#6-web--communication) · [Reference & Utilities](#7-reference--utilities) · [Partial & macOS-only](#partial--macos-only-helpers)

### 1. Productivity & Notes

| Plugin | What it does | Platforms | Requirements |
| --- | --- | --- | --- |
| [`obsidian`](plugins/obsidian/init.lua) | Browse/fuzzy-search vaults and Markdown notes, browse a single vault, create notes, and append timestamped lines to today's daily note | **Both** | Obsidian app (optional: `fd`, `fzf`) |
| [`taskwarrior`](plugins/taskwarrior/init.lua) | List, add, complete, and delete Taskwarrior tasks | **Linux** | `task` |
| [`calendar`](plugins/calendar/init.lua) | Show your next 3 upcoming calendar events | **Both** | Linux: `khal` or `.ics` files · macOS: Calendar.app / `icalBuddy` |
| [`snippets`](plugins/snippets/init.lua) | Search, copy, save from clipboard, and delete reusable text snippets | **Both** | None (`wl-paste`/`xclip`/`pbpaste` to save/copy) |
| [`timer`](plugins/timer/init.lua) | Start preset (5m/15m/25m/45m) or custom countdown timers and cancel running ones | **Both** | Linux: `notify-send` · macOS: `osascript` |
| [`downloads/show_last.lua`](plugins/downloads/show_last.lua) | Open your latest completed download or browse recent downloads | **Both** | Linux: `xdg-user-dir`, `xdg-open` |
| [`downloads/show_last_media.lua`](plugins/downloads/show_last_media.lua) | Browse recent images and videos in Downloads | **Both** | Linux: `xdg-user-dir`, `xdg-open` |
| [`pdf/open.lua`](plugins/pdf/open.lua) | Browse and open recent PDFs from Documents and Downloads | **Both** | Linux: `xdg-open` |

<details>
<summary>Commands & configuration</summary>

- **`obsidian`**
  - Commands: `Obsidian: Vaults & Notes`, `Obsidian: Search Notes <Search query>`, `Obsidian: Write New Note <Note title>`, `Obsidian: Append to Daily Note <Text>`
  - Vault actions: **Open Vault**, **Browse Notes** (opens a vault-scoped note picker), **Copy Path**
  - Note actions: **Open Note**, **Copy Path**, **Open Vault**
  - Uses one batched `fd --no-ignore -e md` call (plus `fzf --filter` on `Search Notes`), falling back to `find` + Lua fuzzy scoring. Skips missing vault folders automatically.
  - Put preferred vault paths in `~/.config/raymarch/obsidian.conf` (one per line) to override the default vault used by `Write New Note` and `Append to Daily Note`.
  - Prefix text with `VaultName: ` (for example `Work: follow up with Alex`) to target a specific vault.
  - Respects each vault's `.obsidian/daily-notes.json` (`folder` and `YYYY`/`MM`/`DD` `format`, escaping literal `%`).
- **`taskwarrior`**
  - Commands: `Tasks: List`, `Tasks: Add <Task description>`, `Tasks: Done`, `Tasks: Delete [confirm]`
- **`calendar`**
  - Commands: `Calendar: Next 3 Events`
  - Reads `RAYMARCH_CALENDAR_ICS` or `~/.config/raymarch/calendar.conf` plus KOrganizer folders on Linux/KDE.
- **`snippets`**
  - Commands: `Snippets: Search`, `Snippets: Save Clipboard as Snippet <Snippet name>`
  - Stores `.txt`/`.md` files and reads `snippets.json` under `~/.config/raymarch/snippets/`. Deleting asks for confirmation.
- **`timer`**
  - Commands: `Timer: Start / Manage`, `Timer: Custom Duration <Duration (e.g. 90s, 10m, 1h)>`
  - Stores PID files under `$XDG_RUNTIME_DIR/raymarch-timers` (or `$XDG_STATE_HOME` / `~/.local/state`, mode `0700`) and verifies the process name before canceling.
- **`downloads/show_last.lua`** — `Downloads: Latest`, `Downloads: Recent`
- **`downloads/show_last_media.lua`** — `Downloads: Recent Media`
- **`pdf/open.lua`** — `PDF: Open`

</details>

### 2. System & Window Control

| Plugin | What it does | Platforms | Requirements |
| --- | --- | --- | --- |
| [`window`](plugins/window/init.lua) | Fuzzy-search open windows, virtual desktops/workspaces, and saved workspace sessions | **Both** | KDE: `gdbus` · Hyprland/Niri: socket (`python3`/CLI) · X11: `wmctrl` · macOS: `osascript` (JXA) |
| [`power`](plugins/power/init.lua) | Lock screen, log out, reboot, or power off | **Linux** | `qdbus6`/`qdbus`, `loginctl`, or `xdg-screensaver` |
| [`caffeinate`](plugins/caffeinate/init.lua) | Keep your computer awake for 15m, 30m, 1h, 2h, or indefinitely | **Both** | Linux: `systemd-inhibit` · macOS: `caffeinate` |
| [`screenshot`](plugins/screenshot/init.lua) | Capture an area, active window, or full screen (saves PNG + copies to clipboard) | **Both** | KDE: `spectacle` · Wayland: `grim`+`slurp` · GNOME: `gnome-screenshot` · macOS: `screencapture` |
| [`wallpaper`](plugins/wallpaper/init.lua) | Browse wallpapers, set a direct image path, or pick a random wallpaper | **Both** | KDE: `plasma-apply-wallpaperimage` · GNOME: `gsettings` · `swww`/`hyprctl`/`feh` · macOS: `osascript` |
| [`kde-settings`](plugins/kde-settings/init.lua) | Search and open KDE System Settings modules directly | **Linux** | `kcmshell6`, `systemsettings` (KDE Plasma 6) |
| [`wifi/join.lua`](plugins/wifi/join.lua) | List nearby Wi-Fi networks and connect to one | **Both** | Linux: `nmcli` · macOS: built-in |
| [`plugins`](plugins/plugins/init.lua) | List installed plugins and turn them on or off | **Linux** | None |

<details>
<summary>Commands & configuration</summary>

- **`window`**
  - Commands: `Windows: Switch Window, Desktop or Session`, `Windows: Switch Workspace`, `Windows: Save Current Session <Session name>`
  - On KDE Plasma 6 Wayland, talks directly to KWin's `/WindowsRunner` and `/VirtualDesktopManager` over D-Bus (no extension required).
  - On Hyprland and Niri, connects straight to the compositor's Unix socket (falling back to `hyprctl` / `niri msg`).
  - On macOS, uses CoreGraphics/AXUIElement via JXA (`osascript -l JavaScript`) passing PID and title via `argv`.
  - Saved sessions live in `~/.config/raymarch/window-sessions.conf` (`Name | desk:2 | optional command`). Restoring a session always reads the action from disk and asks for confirmation.
- **`power`**
  - Commands: `Power: Actions`, `Power: Lock`, `Power: Log Out [confirm]`, `Power: Reboot [confirm]`, `Power: Power Off [confirm]`
- **`caffeinate`**
  - Commands: `Caffeinate: Keep Awake`, `Caffeinate: Stop`, `Caffeinate: Toggle`
  - PID file stored in a private `0700` dir (`$XDG_RUNTIME_DIR/raymarch/caffeinate.pid`, falling back to `$XDG_STATE_HOME` / `~/.local/state` / `~/Library/Caches`), never bare `/tmp`. Verifies process name before stopping.
- **`screenshot`**
  - Commands: `Screenshot: Capture`, `Screenshot: Area`, `Screenshot: Active Window`, `Screenshot: Full Screen`
  - Saves PNGs to `~/Pictures/Screenshots/`.
- **`wallpaper`**
  - Commands: `Wallpaper: Choose`, `Wallpaper: Random`
  - Extra folders via `RAYMARCH_WALLPAPER_DIRS` or `~/.config/raymarch/wallpapers.conf`.
- **`kde-settings`** — `KDE Settings: List`
- **`wifi/join.lua`** — `Wi-Fi: List`
- **`plugins`** — `Plugins: List`, `Plugins: Enable`, `Plugins: Disable` (writes `disabled-plugins.txt`)

</details>

### 3. Developer & Terminal

| Plugin | What it does | Platforms | Requirements |
| --- | --- | --- | --- |
| [`run`](plugins/run/init.lua) | Run a shell command in a visible terminal window or in the background (with history) | **Both** | Terminal emulator on Linux / Terminal.app on macOS (`timeout` optional) |
| [`repos`](plugins/repos/init.lua) | Search local Git repos with branch/dirty status; open in terminal, editor, or folder | **Both** | `git` + terminal/editor |
| [`zoxide`](plugins/zoxide/init.lua) | Jump to frecent folders from `zoxide query -l` | **Both** | `zoxide` + terminal/editor/`xdg-open` |
| [`ssh`](plugins/ssh/init.lua) | Search `~/.ssh/config` and `known_hosts` and connect in a terminal | **Both** | `ssh` + terminal emulator |
| [`docker`](plugins/docker/init.lua) | List containers; start, stop, restart, follow logs, or copy container ID | **Both** | `docker` or `podman` |
| [`macos/ports.lua`](plugins/macos/ports.lua) | List local listening TCP ports and copy the port number | **Both** | `lsof` |
| [`macos/procs.lua`](plugins/macos/procs.lua) | List processes sorted by CPU usage; copy PID, `SIGTERM`, or `SIGKILL` | **Both** | `ps`, `kill` |
| [`herdr/agents.lua`](plugins/herdr/agents.lua) | List and focus live Herdr coding agents | **Both** | `hc`, `herdr-app` |
| [`taildrop/send.lua`](plugins/taildrop/send.lua) | List Taildrop-capable Tailscale devices | **Both** | `tailscale` |

<details>
<summary>Commands & configuration</summary>

- **`run`**
  - Commands: `Run: Command <Command>`, `Run: Recent Commands`, `Run: Command in Terminal <Command> [confirm]`, `Run: Command in Background <Command> [confirm]`
  - Respects `$TERMINAL` (validated) and `$SHELL`, keeps the terminal open showing the exit code until you press Enter, and passes commands via positional `$1` (never interpolated into shell wrapper syntax).
  - Background runs time out after 10s, cap output at 8 KB inside the shell (plus 500-char notification preview), strip ANSI escape codes, and keep stderr + real exit code on failure.
  - Rejects control bytes (`ESC`, `CR`, `LF`, `NUL`), C1 controls, and BiDi/zero-width Unicode.
  - History is saved in `$XDG_STATE_HOME/raymarch/run-history` (mode `0600`, last 30 commands).
- **`repos`**
  - Commands: `Repos: Search`
  - Configure scan directories via `RAYMARCH_REPO_DIRS` or `~/.config/raymarch/repos.conf`.
- **`zoxide`** — `Zoxide: Folders` (Open Folder, Open in Terminal, Open in Editor, Copy Path; respects `$TERMINAL`, `$VISUAL`, `$EDITOR`)
- **`ssh`** — `SSH: Hosts` (skips wildcards and hashed `known_hosts`; respects `$TERMINAL`)
- **`docker`** — `Containers: List` (Start, Stop [confirm], Restart, View Logs, Copy ID; respects `$TERMINAL`)
- **`macos/ports.lua`** — `Ports: List` (Linux uses `lsof -F0fpcPn`)
- **`macos/procs.lua`** — `Processes: List` (up to 1,000 rows; `Kill Process` and `Force Kill (SIGKILL)` both ask for confirmation)
- **`herdr/agents.lua`** — `Herdr: Agents`
- **`taildrop/send.lua`** — `Taildrop: Devices`

</details>

### 4. Media & Audio

| Plugin | What it does | Platforms | Requirements |
| --- | --- | --- | --- |
| [`audio`](plugins/audio/init.lua) | Switch speakers/outputs and microphone inputs, toggle output/mic mute, adjust volume ±5% | **Both** | Linux: `wpctl` or `pactl` · macOS: `SwitchAudioSource` / `osascript` |
| [`media`](plugins/media/init.lua) | Control any media player (play, pause, stop, rewind/forward 10s, next, previous) | **Both** | Linux: `playerctl` or MPRIS (`busctl`/`gdbus`/`qdbus6`) · macOS: `nowplaying-cli` / `osascript` |
| [`spotify`](plugins/spotify/init.lua) | Control Spotify playback, seek, adjust volume ±10%, and show the current track | **Both** | Linux: `playerctl` or MPRIS (`qdbus6`/`qdbus`) · macOS: `osascript` |

<details>
<summary>Commands & configuration</summary>

- **`audio`** — `Audio: Outputs & Controls`, `Audio: Toggle Mute`, `Audio: Toggle Mic Mute`, `Audio: Volume +5%`, `Audio: Volume -5%`
- **`media`** — `Media: Controls`, `Media: Play / Pause`, `Media: Play`, `Media: Pause`, `Media: Stop`, `Media: Rewind 10s`, `Media: Forward 10s`, `Media: Skip Next`, `Media: Skip Back`
- **`spotify`** — `Spotify: Controls`, `Spotify: Play / Pause`, `Spotify: Play`, `Spotify: Pause`, `Spotify: Next Track`, `Spotify: Previous Track`, `Spotify: Rewind 10s`, `Spotify: Forward 10s`, `Spotify: Volume +10%`, `Spotify: Volume -10%` (leaves macOS [`spotify/play_pause.lua`](plugins/spotify/play_pause.lua) intact)

</details>

### 5. Passwords & Clipboard

| Plugin | What it does | Platforms | Requirements |
| --- | --- | --- | --- |
| [`bitwarden`](plugins/bitwarden/init.lua) | Search Bitwarden logins and copy username or password on demand | **Both** | `bw` (Bitwarden CLI) |
| [`onepassword`](plugins/onepassword/init.lua) | Search 1Password items and copy username or password on demand | **Both** | `op` (1Password CLI) |
| [`clipboard`](plugins/clipboard/init.lua) | Browse, copy, favorite/pin, delete, and clear clipboard history | **Both** | KDE: `qdbus6`/`qdbus` (Klipper) · Other Linux: `cliphist` or `wl-paste`/`xclip` · macOS: `pbpaste`/`pbcopy` |

<details>
<summary>Commands & configuration</summary>

- **`bitwarden`** — `Bitwarden: Items`
  - Reads `BW_SESSION` or `~/.config/raymarch/bw-session` (mode `0600`) inside `sh` — never passes the token on argv.
  - Password copies use `wl-copy --sensitive` (when available) and auto-clear after 45s if the clipboard SHA-256 hash still matches.
  - Offers one-click terminal login/unlock if locked.
- **`onepassword`** — `1Password: Items`
  - Never embeds secrets in list JSON; password copies use `wl-copy --sensitive` (when available) and auto-clear after 45s if the SHA-256 hash still matches.
  - Opens a terminal running `op signin` when locked.
- **`clipboard`** — `Clipboard: History`, `Clipboard: Clear History [confirm]`
  - Works with KDE Klipper, `cliphist`, local `wl-paste`/`xclip` history, and macOS `pbpaste`/`pbcopy`.
  - Favorites and local history are saved with `0700` dir / `0600` file permissions.

</details>

### 6. Web & Communication

| Plugin | What it does | Platforms | Requirements |
| --- | --- | --- | --- |
| [`bookmarks`](plugins/bookmarks/init.lua) | Search browser bookmarks, recent history, and open tabs (Chrome, Brave, Chromium, Firefox, Zen) | **Both** | `sqlite3` (Firefox/history) · `curl` (CDP tabs) · `xdg-open` / `open` |
| [`slack`](plugins/slack/init.lua) | Quick-jump to Slack channels, DMs, unreads, and search | **Both** | `xdg-open` / `open` |
| [`teams`](plugins/teams/init.lua) | Quick-jump to Microsoft Teams chats, calendar, activity, and calls | **Both** | `xdg-open` / `open` |

<details>
<summary>Commands & configuration</summary>

- **`bookmarks`** — `Bookmarks: Search` (up to 2,000 items), `Bookmarks: History`, `Bookmarks: Open Tabs`
  - Copies live SQLite databases (plus WAL/SHM) to a private temp dir before querying read-only.
  - Open Tabs uses AppleScript on macOS or Chromium CDP on `http://127.0.0.1:9222/json/list` (start your browser with `--remote-debugging-port=9222`). Redirects are disabled on localhost CDP.
- **`slack`** — `Slack: Quick-Jump`
  - Add favorites in `~/.config/raymarch/slack.conf` using `Name | slack://...` (or `https://...`).
- **`teams`** — `Teams: Quick-Jump`
  - Add favorites in `~/.config/raymarch/teams.conf` using `Name | msteams://...` (or `https://...`).

</details>

### 7. Reference & Utilities

| Plugin | What it does | Platforms | Requirements |
| --- | --- | --- | --- |
| [`calc`](plugins/calc/init.lua) | Safe pure-Lua math evaluator, unit converter, and live currency converter | **Both** | None (`curl` optional for live FX rates) |
| [`translate`](plugins/translate/init.lua) | Translate text with inline language syntax (`es: hello`, `en>fr hi`) | **Both** | `curl` (optional; falls back to browser) |
| [`define`](plugins/define/init.lua) | English word definitions with phonetics and examples | **Both** | `curl` (optional; falls back to Wiktionary) |
| [`words/synonym_search.lua`](plugins/words/synonym_search.lua) | Look up synonyms via WordNet, `dict`, or Datamuse API | **Both** | `wn`, `dict`, or `curl` (optional; falls back to Thesaurus.com) |

<details>
<summary>Commands & configuration</summary>

- **`calc`** — `Calculator: Evaluate <Expression>`
  - No `load`/`loadstring` — uses a pure-Lua recursive-descent parser.
  - Caches `frankfurter.app` FX rates for 12h with offline fallback rates.
- **`translate`** — `Translate: Text <Text>`
  - Set default target language in `~/.config/raymarch/translate.conf` (defaults to `en`).
- **`define`** — `Define: Word <Word>` (uses `api.dictionaryapi.dev`)
- **`words/synonym_search.lua`** — `Synonyms: Search <Word>` (tries `wn` → `dict` → Datamuse API → browser)

</details>

### Partial & macOS-only Helpers

<details>
<summary>View bundled macOS-only and partial helpers</summary>

| Plugin | Platform | What it does |
| --- | --- | --- |
| [`bluetooth/devices.lua`](plugins/bluetooth/devices.lua) | **Partial** | Ranks paired Bluetooth devices; battery parser expects macOS `system_profiler` output |
| [`rex/agents.lua`](plugins/rex/agents.lua) | **Partial** | Rex session/terminal/agent helpers (filters `platform == "macos"`) |
| [`clipboard/typewrite.lua`](plugins/clipboard/typewrite.lua) | **Partial** | Keystroke planner emitting macOS virtual keycodes (kept alongside unified `clipboard/init.lua`) |
| [`brew`](plugins/brew/) | **macOS** | Homebrew install, uninstall, and upgrade helpers |
| [`macos`](plugins/macos/) (`caffeinate`, `empty_trash`, `restart`, `shut_down`, `sleep`) | **macOS** | Native Apple Events / AppleScript system actions |
| [`spotify/play_pause.lua`](plugins/spotify/play_pause.lua) | **macOS** | Start Spotify if needed and toggle playback via AppleScript |

</details>

---

## Configuration Reference

All user config files live in `~/.config/raymarch/` (or `$XDG_CONFIG_HOME/raymarch/`):

| File / folder | Used by | Format / example |
| --- | --- | --- |
| `obsidian.conf` | `obsidian` | One vault path per line; listed vaults take priority as the default for new/daily notes |
| `window-sessions.conf` | `window` | `Coding \| desk:2 \| kitty` (desktop number and/or launch command) |
| `slack.conf` | `slack` | `#eng \| slack://channel?team=T123&id=C456` |
| `teams.conf` | `teams` | `Standup \| msteams://teams.microsoft.com/l/...` |
| `snippets/` | `snippets` | `.txt`/`.md` files or `snippets.json` |
| `calendar.conf` | `calendar` | Paths to `.ics` files or folders (also honors `RAYMARCH_CALENDAR_ICS`) |
| `wallpapers.conf` | `wallpaper` | Extra wallpaper directories (also honors `RAYMARCH_WALLPAPER_DIRS`) |
| `repos.conf` | `repos` | Directories scanned for Git repos (also honors `RAYMARCH_REPO_DIRS`) |
| `translate.conf` | `translate` | Single target language code (for example `es` or `fr`) |
| `bw-session` | `bitwarden` | Mode `0600` file holding the `bw unlock --raw` session token |
| `disabled-plugins.txt` | `plugins` | Managed automatically by `Plugins: Enable` / `Disable` |

---

## Security & Privacy

> Only install plugins you trust. Raymarch plugins run with your user account's permissions.

- **Confirmations on risky actions:** Destructive and shell-execution commands require confirmation (`confirm = true`), including `run:terminal`, `run:exec`, `window:run_session`, `power` (log out / reboot / power off), `macos/procs` (kill / force kill), `docker:stop`, `clipboard:delete/clear`, and `snippets:delete`.
- **No secret leaks on argv or disk:** `bitwarden` reads `bw-session` inside `sh` into `BW_SESSION` (never `--session <token>` on argv). Neither `bitwarden` nor `onepassword` puts passwords in list JSON.
- **Clipboard protection:** Password copies use `wl-copy --sensitive` when available and schedule a detached 45-second auto-clear that only clears if the clipboard SHA-256 hash still matches.
- **Private state permissions:** History, favorites, timer, caffeinate, and session files use `0700` directories and `0600` files under XDG/user paths (never bare `/tmp/raymarch-caffeinate.pid`).
- **PID-reuse checks:** `caffeinate` and `timer` verify the process name via `ps` before sending `SIGTERM`.
- **Safe command & IPC handling:** `run` rejects ASCII/C1 control and BiDi/zero-width Unicode, isolates commands via positional `$1`, caps background output at 8 KB / 10s, and strips ANSI escapes. `window:run_session` loads actions from disk instead of trusting row query strings. macOS AppleScript/JXA calls pass dynamic values through `argv` instead of string interpolation.
- **Bounded network calls:** `translate`, `define`, `calc`, `words/synonym_search.lua`, and `bookmarks` (CDP) use no API keys, enforce `--max-time` and `--max-filesize 1048576`, and disable redirects on localhost CDP.

---

## Optional Dependencies

None of these are required to load Raymarch, but installing them enables specific plugins:

| Tool | Used by | Arch Linux | Debian / Ubuntu | macOS (Homebrew) |
| --- | --- | --- | --- | --- |
| `fd`, `fzf` | `obsidian` (fast batched search) | `sudo pacman -S fd fzf` | `sudo apt install fd-find fzf` | `brew install fd fzf` |
| `sqlite3` | `bookmarks` (Firefox/history) | `sudo pacman -S sqlite` | `sudo apt install sqlite3` | built-in |
| `curl` | `translate`, `define`, `calc` FX, `synonyms`, `bookmarks` tabs | `sudo pacman -S curl` | `sudo apt install curl` | built-in |
| `wl-clipboard` / `xclip` | `clipboard`, `snippets`, `bitwarden`, `onepassword`, `screenshot` | `sudo pacman -S wl-clipboard` | `sudo apt install wl-clipboard` | built-in (`pbcopy`/`pbpaste`) |
| `playerctl` | `media`, `spotify` | `sudo pacman -S playerctl` | `sudo apt install playerctl` | `brew install nowplaying-cli` |
| `wpctl` / `pactl` | `audio` | PipeWire (`wireplumber`) | `pipewire-pulse` | `brew install switchaudio-osx` |
| `spectacle` / `grim`+`slurp` | `screenshot` | `spectacle` or `grim slurp` | `gnome-screenshot` / `grim slurp` | built-in (`screencapture`) |
| `zoxide` | `zoxide` | `sudo pacman -S zoxide` | `sudo apt install zoxide` | `brew install zoxide` |
| `bw` / `op` | `bitwarden` / `onepassword` | `bitwarden-cli` / `1password-cli` | npm / 1Password repo | `brew install bitwarden-cli` / `1password-cli` |
| `docker` / `podman` | `docker` | `sudo pacman -S docker` | `sudo apt install docker.io` | Docker Desktop / `podman` |
| `systemd-inhibit` | `caffeinate` | built-in (systemd) | built-in (systemd) | built-in (`caffeinate`) |

---

## Troubleshooting / FAQ

- **A plugin isn't showing up in search:** Run `raymarch --check` to confirm it loaded cleanly, and check `~/.config/raymarch/disabled-plugins.txt` (or run `Plugins: Enable`). Dual-mode plugins must keep their parent folder (e.g. `plugins/wifi/join.lua`).
- **Obsidian creates/appends notes in the wrong vault:** By default Obsidian vaults are sorted alphabetically. Add your main vault path to `~/.config/raymarch/obsidian.conf` to make it the default, or prefix your input with `VaultName: `.
- **Wrong terminal emulator opens from `run` / `ssh` / `repos` / `zoxide` / `docker`:** Set `TERMINAL=kitty` (or `alacritty`, `wezterm`, `konsole`, `foot`, etc.) in your session environment. Raymarch forwards `TERMINAL`, `SHELL`, and `SSH_AUTH_SOCK`.
- **Bitwarden or 1Password shows locked:** Select the **Unlock / Sign In** row to open a terminal and authenticate. Bitwarden saves the session token to `~/.config/raymarch/bw-session` with mode `0600`.
- **Browser Open Tabs is empty on Linux:** Launch Chromium/Chrome/Brave with `--remote-debugging-port=9222` so the plugin can query `127.0.0.1:9222/json/list`.
- **Clipboard or window switching doesn't work on Wayland:** Ensure `DBUS_SESSION_BUS_ADDRESS` and `WAYLAND_DISPLAY` are set (KDE Plasma 6 KWin D-Bus works out of the box; Hyprland/Niri use `HYPRLAND_INSTANCE_SIGNATURE` / `NIRI_SOCKET`).

---

## Getting Raymarch, Blood & wgpu

### Linux (Blood port)

The Linux launcher lives in [`jacostag/raymarch`](https://github.com/jacostag/raymarch) on the **[`port/linux-blood`](https://github.com/jacostag/raymarch/tree/port/linux-blood)** branch.

#### 1. Install Blood (`v0.0.28`)

```sh
curl -fL https://raw.githubusercontent.com/anomalyco/blood/v0.0.28/tools/install/install.sh \
  -o /tmp/install-blood.sh && sh /tmp/install-blood.sh --version 0.0.28
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

#### 2. Install `wgpu-native` and system dependencies

**Arch Linux (AUR):**

```sh
yay -S wgpu-native
# or:
paru -S wgpu-native
```

Or build manually:

```sh
git clone https://aur.archlinux.org/wgpu-native.git
cd wgpu-native
makepkg -si
```

**Debian / Ubuntu / other Linux:**

```sh
sudo apt-get update
sudo apt-get install git ca-certificates curl unzip clang lld pkg-config \
  libglib2.0-dev libpango1.0-dev libcairo2-dev libwayland-dev libxkbcommon-dev \
  libxcb1-dev libxcb-randr0-dev libfreetype-dev libharfbuzz-dev libfontconfig-dev \
  libvulkan1 mesa-vulkan-drivers fonts-dejavu-core fonts-noto-color-emoji
```

Then install [`gfx-rs/wgpu-native` `v29.0.1.1`](https://github.com/gfx-rs/wgpu-native/releases/tag/v29.0.1.1) into `/usr/local`:

```sh
(
  set -eu
  arch=$(uname -m)
  case "$arch" in
    aarch64) digest=015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a ;;
    x86_64)  digest=95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a ;;
    *) exit 1 ;;
  esac
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  cd "$tmp"
  curl -fL -o wgpu.zip "https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-$arch-release.zip"
  echo "$digest  wgpu.zip" | sha256sum --check
  unzip -q wgpu.zip
  sudo install -d /usr/local/include/webgpu /usr/local/lib
  sudo install -m 644 include/webgpu/*.h /usr/local/include/webgpu/
  sudo install -m 755 lib/libwgpu_native.so /usr/local/lib/
  sudo ldconfig
)
```

#### 3. Build and install Raymarch

```sh
git clone -b port/linux-blood https://github.com/jacostag/raymarch.git
cd raymarch
blood pkg fetch
blood build --release -o ./raymarch
./raymarch --check
install -Dm755 ./raymarch "$HOME/.local/bin/raymarch"
"$HOME/.local/bin/raymarch" --show
```

---

## Development & Testing

Requires **Lua 5.4** (`lua5.4`). Run all syntax, header, runner, and unit tests:

```sh
./.github/scripts/check-plugins.sh
```

Or run an individual test file:

```sh
lua5.4 Tests/Lua/cross_platform_test.lua
lua5.4 Tests/Lua/obsidian_test.lua
lua5.4 Tests/Lua/run_test.lua
lua5.4 Tests/Lua/window_test.lua
lua5.4 Tests/Lua/bitwarden_test.lua
lua5.4 Tests/Lua/caffeinate_test.lua
lua5.4 Tests/Lua/timer_test.lua
lua5.4 Tests/Lua/clipboard_test.lua
lua5.4 Tests/Lua/screenshot_test.lua
# ...and any other Tests/Lua/*_test.lua file
```

## AI Agent Skills

This repository bundles the skills used to write plugins and Blood code:

- **[`raymarch-plugins`](.agents/skills/raymarch-plugins/SKILL.md)** — plugin layouts, TOML headers, dual-mode macOS/Linux rules, runtime/security rules, and testing checklist.
- **[`blood`](.agents/skills/blood/SKILL.md)** — Blood language syntax, references, and examples (`v0.0.28`).

## Contributing

Contributions are welcome! See **[`CONTRIBUTING.md`](CONTRIBUTING.md)** for test, screenshot, compatibility, and dependency guidelines.

## License & Credits

- Licensed under the [MIT License](LICENSE).
- Thanks to [`@SylvanFranklin`](https://github.com/SylvanFranklin) for creating [Raymarch](https://github.com/SylvanFranklin/raymarch) and the original bundled plugins.
