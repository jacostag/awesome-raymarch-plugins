---
name: raymarch-plugins
description: >-
  Create, update, test, and install Lua plugins for the Raymarch Linux Blood
  launcher, including dual-mode plugins shared with the macOS Swift app.
  Use when adding or editing files under plugins/, lua/runner.lua,
  Tests/Lua/, or Sources/Palette/plugins.blood.
---

# Raymarch Lua Plugins

Guide for building minimal, safe Lua 5.4 plugins for Raymarch on Linux while
keeping dual-mode modules compatible with the macOS Swift app.

## 1. Choose the Right Layout

`discover_plugins` in `Sources/Palette/plugins.blood` recognizes three layouts
(IDs allow `[A-Za-z0-9_-]` only — no colons, dots, or spaces):

| Layout | Plugin stem | Use when |
| --- | --- | --- |
| `plugins/<id>/init.lua` | `<id>` | Standalone multi-command Linux plugin (repo convention for `taskwarrior`, `kde-settings`) |
| `plugins/<id>.lua` | `<id>` | Single-file plugin (matches upstream `plugins/README.md`) |
| `plugins/<dir>/<file>.lua` | `<dir>-<file>` | Dual-mode file also loaded by macOS `LuaPlugin.swift` (ignored on Linux if it has no `--[[raymarch` header) |

Plugin search order: `RAYMARCH_PLUGINS_DIR`, `<config-dir>/plugins`,
`<data-dir>/plugins` (`~/.local/share/raymarch/plugins`), and relative `plugins/`.

## 2. Header & Command Contract

Start the file with a TOML header block:

```lua
--[[raymarch
name = "My Plugin"
description = "Short description"
symbol = "gear"

[commands.list]
name = "My Plugin: List"
description = "Browse items"
output = "items"

[commands.open]
name = "My Plugin: Open"
output = "hide"
hidden = true

[commands.delete]
name = "My Plugin: Delete"
output = "notify"
confirm = true
picker = "list"
]]
```

Key options on the Linux Blood port:
- `output`: `"show"` | `"items"` | `"copy"` | `"notify"` | `"hide"`
  - `"notify"` sends a notification **and** reloads the active `items` page from the same plugin.
  - `"hide"` runs silently, skips notifications and reload, and hides Raymarch (use for GUI launchers / detached opens).
- `hidden = true`: keeps helper commands (invoked by item actions) out of root search.
- `picker = "<cmd>"`: opens another `output = "items"` command in the same plugin and runs this command on Enter.
- `detail` on `items` rows is indexed into `row.search`, so users can filter by description, module ID, PID, etc.
- Item JSON fields: `title`, `label`, `detail`, `url`, `symbol`, and `actions` (`title`, `url`, `copy`, `command`, `query`).

Export a table mapping each `[commands.<name>]` to `function(query, api)`.

## 3. Dual-Mode (macOS Swift + Linux Blood) Rules

When editing an existing file listed in `LuaPlugin.ids` (`Sources/RaymarchCore/LuaPlugin.swift`):
- Keep the file at its exact path and preserve every Swift-called function name and return shape.
- **Never** touch `io`, `os`, or `raymarch` at top level — Swift evaluates the file in a restricted VM containing only `base`, `math`, `string`, `table`, and `utf8`.
- Put all `os.getenv`, `io.open`, `os.execute`, and `api.exec` calls strictly inside Linux handler functions.
- Add non-colliding command names (e.g. `browse` when Swift already owns `list`).

## 4. Runtime & Security Rules

- **Detached launches:** `raymarch.exec` blocks until stdout EOF and `run_plugin` uses `own_group: true`. Launch GUI apps/files detached:
  ```lua
  local q = "'" .. target:gsub("'", "'\\''") .. "'"
  local has_setsid = api.exec({"sh", "-c", "command -v setsid >/dev/null 2>&1"}) ~= nil
  local cmd = has_setsid
      and ("setsid -f " .. prog .. " -- " .. q .. " </dev/null >/dev/null 2>&1")
      or ("nohup " .. prog .. " -- " .. q .. " </dev/null >/dev/null 2>&1 &")
  assert(os.execute(cmd), "Failed to launch " .. prog)
  ```
- **Input validation:** Trim and validate IDs/targets before invoking CLIs (reject empty strings, leading `-`, control chars, shell metacharacters). Pass `--` before user-supplied args.
- **Env allowlist:** `run_plugin` in `Sources/Palette/plugins.blood` forwards only:
  `PATH`, `HOME`, `USER`, `TASKRC`, `TASKDATA`, `WAYLAND_DISPLAY`, `DISPLAY`, `DBUS_SESSION_BUS_ADDRESS`, `XDG_RUNTIME_DIR`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_DATA_DIRS`, `XDG_CURRENT_DESKTOP`, `KDE_FULL_SESSION`, `KDE_SESSION_VERSION`, `QT_QPA_PLATFORMTHEME`, `LC_ALL`, `LANG`. Add new vars there if a plugin needs them.
- **Linux gotchas:**
  - Never pick `open` via `command -v open` on Linux (it may be `openvt`); check `uname -s == "Darwin"` for `open`, else `xdg-open`.
  - End directory loops in `sh -c` with `; true` (e.g. `for d in "$@"; do [ -d "$d" ] && find ...; done; true`) so a missing last dir doesn't discard earlier stdout.
  - Check `$XDG_CONFIG_HOME` / `$XDG_DATA_HOME` / `$XDG_DATA_DIRS` before legacy paths.
  - Qt CLI listing needs `env QT_QPA_PLATFORM=offscreen` (e.g. `kcmshell6 --list`).
  - `lsof` on Linux requires `-F0fpcPn` (not `-F0pcPn`) to emit `f<fd>` lines.
  - `nmcli -t` escapes `:` inside SSIDs as `\:`.
  - Verify real CLI subcommands with `--help` on the host (e.g. `hc` lists terminals; `herdr-app` runs `do agent.focus --terminal <addr>`).

## 5. Testing Checklist

1. **Syntax check via runner:**
   `RAYMARCH_LUA_FILE=plugins/<path> RAYMARCH_COMMAND_ID=plugin:<stem>:<cmd> RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/<path>`
2. **Lua unit tests** (`Tests/Lua/<name>_test.lua`): stub `api.exec` / `api.has_exec` / `api.launch`; test sorting, edge cases, invalid-input rejection, and temp-dir end-to-end runner output (`RAYMARCH_ITEMS=1`).
3. **Dual-mode sandbox test:** load with `loadfile(path, "t", env)` where `env` has only `assert, error, ipairs, pairs, next, pcall, select, tonumber, tostring, type, math, string, table, utf8` (add to `Tests/Lua/cross_platform_test.lua`).
4. **Blood tests (when touching `Sources/Palette/`):**
   - Use `provide { std.sys.Host, Desktop }` in tests (not raw services like `std.sys.Env`).
   - Escape Lua newlines as `\\n` inside Blood `"""..."""` strings.
   - Run `blood test`, `blood build -o .build/raymarch`, `blood check`, and `blood lint` with `v0.0.28`.
5. **Real-host smoke test:** run `~/.local/bin` tools outside any sandbox so tools like `hc`, `herdr-app`, `tailscale`, `lsof`, and `ps` are visible.

## 6. Install & Restart

1. Install runner/plugins to `~/.local/share/raymarch/` (remove old flat `.lua` files if moving to `<id>/init.lua`), and binary (if Blood changed) to `~/.local/bin/raymarch` with `install -Dm755 -s`.
2. Smoke-test from `/tmp`:
   `raymarch --check && raymarch --search "<keyword>"`
3. Check for a stale running launcher (`pgrep -af raymarch` and `ls -l /proc/<pid>/exe`); if it points to `(deleted)`, kill it and restart with `setsid -f ~/.local/bin/raymarch --background </dev/null >/dev/null 2>&1`.
4. Commit cleanly (stage specific files only) and run `graphify update .`.
