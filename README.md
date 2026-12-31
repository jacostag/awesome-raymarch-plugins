# awesome-raymarch-plugins

[![CI](https://github.com/jacostag/awesome-raymarch-plugins/actions/workflows/ci.yml/badge.svg)](https://github.com/jacostag/awesome-raymarch-plugins/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Lua 5.4](https://img.shields.io/badge/Lua-5.4-blue.svg)](https://www.lua.org/)
[![Platforms](https://img.shields.io/badge/Platforms-Linux%20%7C%20macOS-informational.svg)](#plugin-compatibility)

A community-curated collection of Lua plugins for the [Raymarch](https://github.com/SylvanFranklin/raymarch) keyboard launcher, covering both the **Linux Blood port** and **macOS Swift app**. Inspired by [`bergercookie/awesome-albert-plugins`](https://github.com/bergercookie/awesome-albert-plugins).

> **Big thanks to [`@SylvanFranklin`](https://github.com/SylvanFranklin)** for creating [Raymarch](https://github.com/SylvanFranklin/raymarch) and the original bundled plugins!

## Demo

![Raymarch plugins demo](docs/demo.gif)

| All plugins (`plugin:`) | Plugin manager (`plugins`) |
| :---: | :---: |
| ![All plugins](docs/screenshots/all-plugins.png) | ![Plugins manager](docs/screenshots/plugins.png) |
| **Power actions (`power`)** | **KDE Settings (`kde settings`)** |
| ![Power plugin](docs/screenshots/power.png) | ![KDE Settings plugin](docs/screenshots/kde-settings.png) |
| **Taskwarrior (`tasks`)** | **Recent Downloads (`downloads`)** |
| ![Taskwarrior plugin](docs/screenshots/tasks.png) | ![Downloads plugin](docs/screenshots/downloads.png) |
| **Listening Ports (`ports`)** | **Wi-Fi (`wifi`)** |
| ![Ports plugin](docs/screenshots/ports.png) | ![Wi-Fi plugin](docs/screenshots/wifi.png) |

---

## Plugin Compatibility

Each plugin is clearly marked by where it runs:

- **Linux** — standalone multi-command plugin for the Linux Blood launcher.
- **Both** — dual-mode plugin that works in **macOS** (Swift helper API) and **Linux** (Blood `--[[raymarch` commands).
- **Partial** — pure Lua helper logic exists, but has no Linux `--[[raymarch` header yet (Linux Blood ignores it).
- **macOS** — bundled macOS-only native helper (Apple Events, AppleScript, Homebrew, SF Symbols).

| Plugin | Platform | What it does | External tools | Desktop / notes |
| --- | --- | --- | --- | --- |
| [`taskwarrior`](plugins/taskwarrior/init.lua) | **Linux** | List, add, complete, and delete Taskwarrior tasks (delete asks for confirmation) | `task` | Any Linux DE |
| [`kde-settings`](plugins/kde-settings/init.lua) | **Linux** | Search and open KDE System Settings modules directly | `kcmshell6`, `systemsettings` | **KDE Plasma 6** (lists modules with `QT_QPA_PLATFORM=offscreen`) |
| [`plugins`](plugins/plugins/init.lua) | **Linux** | List discovered plugins and enable or disable them via `disabled-plugins.txt` | `mkdir` | Any Linux DE |
| [`power`](plugins/power/init.lua) | **Linux** | Lock screen, log out, reboot, or power off (destructive actions ask for confirmation) | `qdbus6`/`qdbus`, `loginctl`, or `xdg-screensaver` | Best on **KDE Plasma**; falls back to systemd/`loginctl` and `xdg-screensaver` |
| [`media`](plugins/media/init.lua) | **Both** | Control media playback (play, pause, play/pause, stop, rewind/forward 10s, next, previous) | Linux: `playerctl` or MPRIS D-Bus (`busctl`/`gdbus`/`qdbus6`) · macOS: `nowplaying-cli` / `osascript` | Runtime OS dispatch via `lua/runner.lua` |
| [`onepassword`](plugins/onepassword/init.lua) | **Both** | List 1Password items and copy username or password on demand (never leaks secrets in list JSON) | `op` (1Password CLI) | Relies on desktop biometric/CLI session; opens terminal `op signin` if locked |
| [`clipboard`](plugins/clipboard/init.lua) | **Both** | Browse, copy, favorite/pin, delete, and clear clipboard history | Linux KDE: `qdbus6`/`qdbus` (Klipper) · Linux other: `cliphist` or `wl-paste`/`xclip` · macOS: `pbpaste`/`pbcopy` | Favorites stored in `clipboard-favorites.json`; retains existing [`typewrite.lua`](plugins/clipboard/typewrite.lua) helper |
| [`bitwarden`](plugins/bitwarden/init.lua) | **Both** | List Bitwarden logins and copy username or password on demand | `bw` (Bitwarden CLI) | Reads `BW_SESSION` or `~/.config/raymarch/bw-session` (mode `600`); opens terminal `bw login`/`unlock` |
| [`calendar`](plugins/calendar/init.lua) | **Both** | Show the next 3 upcoming calendar events | macOS: `osascript` (Calendar.app) or `icalBuddy` · Linux/KDE: `khal` or `.ics` files | Reads `RAYMARCH_CALENDAR_ICS` or `~/.config/raymarch/calendar.conf` plus KOrganizer dirs |
| [`wallpaper`](plugins/wallpaper/init.lua) | **Both** | Browse wallpapers, set a direct image path, or pick a random wallpaper | KDE: `plasma-apply-wallpaperimage` · GNOME: `gsettings` · Wayland: `swww`/`hyprctl` · X11: `feh` · macOS: `osascript` | Reads `RAYMARCH_WALLPAPER_DIRS` or `~/.config/raymarch/wallpapers.conf` |
| [`zoxide`](plugins/zoxide/init.lua) | **Both** | Search folders from `zoxide query -l`; open in file manager, terminal, copy path, or editor | `zoxide` · Linux: `xdg-open` + terminal/editor · macOS: `open` | Checks `TERMINAL`/`VISUAL`/`EDITOR` then installed defaults |
| [`bookmarks`](plugins/bookmarks/init.lua) | **Both** | Search and open browser bookmarks, recent history, and open tabs (Chrome, Brave, Chromium, Firefox, Zen) | `sqlite3` (history/Firefox) · `curl` (CDP tabs) · Linux: `xdg-open` · macOS: `open`/`osascript` | Copies live SQLite DB to temp before reading |
| [`ssh`](plugins/ssh/init.lua) | **Both** | Search `~/.ssh/config` and `known_hosts` and connect in a terminal | `ssh` + terminal emulator | Skips wildcards and hashed `known_hosts` entries |
| [`snippets`](plugins/snippets/init.lua) | **Both** | Search, copy, save from clipboard, and delete text snippets | None required (`wl-paste`/`xclip`/`pbpaste` for clipboard) | Reads `~/.config/raymarch/snippets/*.{txt,md}` and `snippets.json` |
| [`audio`](plugins/audio/init.lua) | **Both** | Switch audio outputs and microphone inputs, toggle output/mic mute, and adjust volume ±5% | Linux: `wpctl` or `pactl` · macOS: `SwitchAudioSource` / `osascript` | Runtime OS dispatch |
| [`timer`](plugins/timer/init.lua) | **Both** | Start preset or custom countdown/Pomodoro timers and cancel active ones | Linux: `notify-send` · macOS: `osascript` | PID state files in `$XDG_RUNTIME_DIR/raymarch-timers` |
| [`repos`](plugins/repos/init.lua) | **Both** | Search local git repos with branch/dirty status; open in terminal, editor, or folder | `git` + terminal/editor | Reads `RAYMARCH_REPO_DIRS` or `~/.config/raymarch/repos.conf` |
| [`docker`](plugins/docker/init.lua) | **Both** | List containers; start, stop, restart, view logs, or copy ID | `docker` or `podman` | Auto-detects `docker` then `podman` |
| [`screenshot`](plugins/screenshot/init.lua) | **Both** | Capture area, active window, or full screen (saves PNG and copies to clipboard) | KDE: `spectacle` · Wayland: `grim`+`slurp` · GNOME: `gnome-screenshot` · macOS: `screencapture` | Saves to `~/Pictures/Screenshots/` |
| [`caffeinate`](plugins/caffeinate/init.lua) | **Both** | Prevent system sleep or idle for 15m/30m/1h/2h or indefinitely | Linux: `systemd-inhibit` · macOS: `caffeinate` | PID state in `$XDG_RUNTIME_DIR/raymarch-caffeinate.pid` |
| [`window`](plugins/window/init.lua) | **Both** | Fuzzy-search open windows, virtual desktops, and saved workspace sessions | KDE: `gdbus` (`/WindowsRunner` + `/VirtualDesktopManager`) · Hyprland/Niri: Unix socket IPC (`python3`/CLI) · X11: `wmctrl` · macOS: JXA `CoreGraphics`/`AXUIElement` | Saves sessions in `~/.config/raymarch/window-sessions.conf` |
| [`spotify`](plugins/spotify/init.lua) | **Both** | Control Spotify playback (play/pause, skip, seek, volume) and show now playing | Linux: `playerctl` or MPRIS `qdbus6`/`qdbus` · macOS: `osascript` | Leaves macOS [`play_pause.lua`](plugins/spotify/play_pause.lua) untouched |
| [`translate`](plugins/translate/init.lua) | **Both** | Translate text via Google Translate with inline target syntax (`es: hello`, `en>fr hi`) | `curl` (optional; falls back to browser) | Default target in `~/.config/raymarch/translate.conf` (fallback `en`) |
| [`define`](plugins/define/init.lua) | **Both** | Look up English word definitions with phonetics and examples | `curl` (optional; falls back to Wiktionary) | Uses `api.dictionaryapi.dev` |
| [`calc`](plugins/calc/init.lua) | **Both** | Safe pure-Lua math evaluator, unit converter, and live currency converter | `curl` (optional for FX) | Caches `frankfurter.app` rates 12h with offline fallback |
| [`obsidian`](plugins/obsidian/init.lua) | **Both** | Open Obsidian vaults, create new notes, and append timestamped lines to today's daily note | Obsidian app | Reads `obsidian.json` and optional `~/.config/raymarch/obsidian.conf` |
| [`slack`](plugins/slack/init.lua) | **Both** | Quick-jump to Slack channels, DMs, unreads, and search | Linux: `xdg-open` · macOS: `open` | Favorites in `~/.config/raymarch/slack.conf` (`Name \| slack://...`) |
| [`teams`](plugins/teams/init.lua) | **Both** | Quick-jump to Microsoft Teams chats, calendar, activity, and calls | Linux: `xdg-open` · macOS: `open` | Favorites in `~/.config/raymarch/teams.conf` (`Name \| msteams://...`) |
| [`downloads/show_last.lua`](plugins/downloads/show_last.lua) | **Both** | Open your newest completed download or browse recent downloads | Linux: `xdg-user-dir`, `find`, `xdg-open` · macOS: built-in | Dual-mode |
| [`downloads/show_last_media.lua`](plugins/downloads/show_last_media.lua) | **Both** | Browse recent images and videos in Downloads | Linux: `xdg-user-dir`, `find`, `xdg-open` · macOS: built-in | Dual-mode |
| [`pdf/open.lua`](plugins/pdf/open.lua) | **Both** | Browse and open recent PDFs from Documents and Downloads | Linux: `find`, `xdg-open` · macOS: built-in | Dual-mode |
| [`wifi/join.lua`](plugins/wifi/join.lua) | **Both** | List nearby Wi-Fi networks and connect to one | Linux: `nmcli` (NetworkManager) · macOS: built-in | Dual-mode |
| [`words/synonym_search.lua`](plugins/words/synonym_search.lua) | **Both** | Look up synonyms for a word | Linux: `wn`, `dict`, or `curl` (Datamuse API fallback) · macOS: built-in | Dual-mode |
| [`herdr/agents.lua`](plugins/herdr/agents.lua) | **Both** | List and focus live Herdr coding agents | `hc`, `herdr-app` | Dual-mode |
| [`macos/ports.lua`](plugins/macos/ports.lua) | **Both** | List local listening TCP ports and copy the port number | `lsof` | Dual-mode (Linux uses `lsof -F0fpcPn`) |
| [`macos/procs.lua`](plugins/macos/procs.lua) | **Both** | List running processes sorted by CPU usage; copy PID, `SIGTERM`, or `SIGKILL` with confirmation | `ps`, `kill` | Dual-mode |
| [`taildrop/send.lua`](plugins/taildrop/send.lua) | **Both** | List Taildrop-capable Tailscale devices | `tailscale` | Dual-mode |
| [`bluetooth/devices.lua`](plugins/bluetooth/devices.lua) | **Partial** | Ranks paired Bluetooth devices; battery parser expects macOS output | macOS: `system_profiler` | No Linux header yet; `list()` logic is pure Lua |
| [`rex/agents.lua`](plugins/rex/agents.lua) | **Partial** | Rex session/terminal/agent helpers | `rex` | No Linux header yet; `client()` filters `platform == "macos"` |
| [`clipboard/typewrite.lua`](plugins/clipboard/typewrite.lua) | **Partial** | Plans keystrokes per grapheme | macOS Accessibility | Standalone helper alongside unified [`clipboard/init.lua`](plugins/clipboard/init.lua); emits macOS virtual keycodes |
| [`brew`](plugins/brew/) | **macOS** | Homebrew install, uninstall, and upgrade helpers | `brew` | Bundled in `Raymarch.app` |
| [`macos`](plugins/macos/) (`caffeinate`, `empty_trash`, `restart`, `shut_down`, `sleep`) | **macOS** | Power assertions, empty Trash, restart, shut down, and sleep | Finder / `loginwindow` | Apple Events / AppleScript; bundled in `Raymarch.app` |
| [`spotify/play_pause.lua`](plugins/spotify/play_pause.lua) | **macOS** | Start Spotify if needed and toggle playback | Spotify app | AppleScript; bundled in `Raymarch.app` |

---

## Getting Raymarch, Blood & wgpu

### macOS

Get upstream Raymarch from [`SylvanFranklin/raymarch`](https://github.com/SylvanFranklin/raymarch). All macOS built-in and dual-mode plugins are already bundled inside `Raymarch.app` — no manual copy needed.

### Linux (Blood port)

The Linux launcher with full plugin support lives in the [`jacostag/raymarch` fork](https://github.com/jacostag/raymarch) on the **[`port/linux-blood`](https://github.com/jacostag/raymarch/tree/port/linux-blood)** branch (which includes all current Linux plugins and dual-mode loader support).

#### 1. Install Blood

Install the [Blood](https://github.com/anomalyco/blood) compiler using the official installer script (this repo's bundled skill and plugin checks target Blood **`v0.0.28`**):

```sh
curl -fL https://raw.githubusercontent.com/anomalyco/blood/v0.0.28/tools/install/install.sh \
  -o /tmp/install-blood.sh && sh /tmp/install-blood.sh --version 0.0.28
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

> If you want the latest snapshot or need Windows instructions, see [`anomalyco/blood`](https://github.com/anomalyco/blood) and the bundled [`.agents/skills/blood/SKILL.md`](.agents/skills/blood/SKILL.md).

#### 2. Install `wgpu-native` and system dependencies

**Arch Linux (AUR):**

Install [`wgpu-native`](https://aur.archlinux.org/packages/wgpu-native) from the AUR:

```sh
yay -S wgpu-native
# or:
paru -S wgpu-native
```

Or build manually without an AUR helper:

```sh
git clone https://aur.archlinux.org/wgpu-native.git
cd wgpu-native
makepkg -si
```

**Debian / Ubuntu / other Linux:**

Install the graphics and desktop dev libraries (Debian 13 package names shown):

```sh
sudo apt-get update
sudo apt-get install git ca-certificates curl unzip clang lld pkg-config \
  libglib2.0-dev libpango1.0-dev libcairo2-dev libwayland-dev libxkbcommon-dev \
  libxcb1-dev libxcb-randr0-dev libfreetype-dev libharfbuzz-dev libfontconfig-dev \
  libvulkan1 mesa-vulkan-drivers fonts-dejavu-core fonts-noto-color-emoji
```

Then install the upstream [`gfx-rs/wgpu-native` `v29.0.1.1`](https://github.com/gfx-rs/wgpu-native/releases/tag/v29.0.1.1) release into `/usr/local`:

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

## Installing Plugins (Linux)

> **Safety note:** Only install plugins you trust. Raymarch plugins run with your user account's permissions.

Raymarch discovers plugins in `RAYMARCH_PLUGINS_DIR`, `<config-dir>/plugins`, `~/.local/share/raymarch/plugins`, and `./plugins`.

### Install one standalone plugin

```sh
mkdir -p ~/.local/share/raymarch/plugins
cp -r plugins/taskwarrior ~/.local/share/raymarch/plugins/taskwarrior
```

### Install one dual-mode plugin

Keep its parent directory name so the plugin ID (`<dir>-<file>`) matches:

```sh
mkdir -p ~/.local/share/raymarch/plugins/wifi
cp plugins/wifi/join.lua ~/.local/share/raymarch/plugins/wifi/join.lua
```

### Install all plugins from a clone

```sh
git clone https://github.com/jacostag/awesome-raymarch-plugins.git
cp -r awesome-raymarch-plugins/plugins/* ~/.local/share/raymarch/plugins/
```

Files without a `--[[raymarch` header (macOS-only and partial helpers) are safely ignored by the Linux loader.

---

## Development & Testing

Requires **Lua 5.4** (`lua5.4`). Run the full syntax, header, runner, and unit test suite locally:

```sh
./.github/scripts/check-plugins.sh
```

Or run an individual test file:

```sh
lua5.4 Tests/Lua/cross_platform_test.lua
lua5.4 Tests/Lua/taskwarrior_test.lua
lua5.4 Tests/Lua/kde_settings_test.lua
lua5.4 Tests/Lua/plugins_test.lua
lua5.4 Tests/Lua/power_test.lua
lua5.4 Tests/Lua/media_test.lua
lua5.4 Tests/Lua/onepassword_test.lua
lua5.4 Tests/Lua/clipboard_test.lua
lua5.4 Tests/Lua/bitwarden_test.lua
lua5.4 Tests/Lua/calendar_test.lua
lua5.4 Tests/Lua/wallpaper_test.lua
lua5.4 Tests/Lua/zoxide_test.lua
lua5.4 Tests/Lua/bookmarks_test.lua
lua5.4 Tests/Lua/ssh_test.lua
lua5.4 Tests/Lua/snippets_test.lua
lua5.4 Tests/Lua/audio_test.lua
lua5.4 Tests/Lua/timer_test.lua
lua5.4 Tests/Lua/repos_test.lua
lua5.4 Tests/Lua/docker_test.lua
lua5.4 Tests/Lua/screenshot_test.lua
lua5.4 Tests/Lua/caffeinate_test.lua
lua5.4 Tests/Lua/window_test.lua
lua5.4 Tests/Lua/spotify_test.lua
lua5.4 Tests/Lua/translate_test.lua
lua5.4 Tests/Lua/define_test.lua
lua5.4 Tests/Lua/calc_test.lua
lua5.4 Tests/Lua/obsidian_test.lua
lua5.4 Tests/Lua/slack_test.lua
lua5.4 Tests/Lua/teams_test.lua
```

## AI Agent Skills

This repository bundles the full agent skills used to write plugins and Blood code:

- **[`raymarch-plugins`](.agents/skills/raymarch-plugins/SKILL.md)** — plugin layouts, TOML headers, dual-mode macOS/Linux rules, runtime/security rules, and testing checklist.
- **[`blood`](.agents/skills/blood/SKILL.md)** — Blood language syntax, references, and examples (targeting the `v0.0.28` snapshot).

## Contributing

Contributions are welcome! Please read **[`CONTRIBUTING.md`](CONTRIBUTING.md)** for requirements around tests, screenshots, platform compatibility, Blood/Lua versions, external tools, and desktop environments.

## License & Credits

- Licensed under the [MIT License](LICENSE).
- Special thanks to [`@SylvanFranklin`](https://github.com/SylvanFranklin) for creating [Raymarch](https://github.com/SylvanFranklin/raymarch) and the original bundled plugins.
