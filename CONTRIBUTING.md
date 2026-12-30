# Contributing to awesome-raymarch-plugins

Thanks for helping grow the Raymarch plugin ecosystem! Every plugin pull request should be easy to review, safe to run, and honest about where it works.

Before writing or editing a plugin, read the bundled skills:
- [`.agents/skills/raymarch-plugins/SKILL.md`](.agents/skills/raymarch-plugins/SKILL.md) — plugin layout, header format, dual-mode rules, security guidelines, and testing steps.
- [`.agents/skills/blood/SKILL.md`](.agents/skills/blood/SKILL.md) — Blood language reference (if your change touches or depends on the Linux Blood launcher).

---

## 1. Choose the Right Layout

Plugin and command IDs may only contain `[A-Za-z0-9_-]` (no spaces, dots, or colons).

| Layout | Plugin stem | When to use |
| --- | --- | --- |
| `plugins/<id>/init.lua` | `<id>` | Standalone multi-command Linux plugin |
| `plugins/<id>.lua` | `<id>` | Single-file plugin |
| `plugins/<dir>/<file>.lua` | `<dir>-<file>` | Dual-mode plugin shared with the macOS Swift app |

When editing a **dual-mode** plugin, keep its exact path, preserve every Swift-called function name and return shape, and **never** access `io`, `os`, or `raymarch` at top level (the macOS Swift sandbox only exposes `base`, `math`, `string`, `table`, and `utf8`).

---

## 2. Declare Compatibility & Requirements

Update the table in [`README.md`](README.md) and state all of the following in your PR description:

1. **Platform compatibility** — clearly mark your plugin as:
   - **Linux** (Linux Blood launcher only)
   - **macOS** (macOS Swift app only)
   - **Both** (dual-mode: works on both macOS and Linux)
   - **Partial** (pure helper exists, missing Linux `--[[raymarch` header or Linux backend)
2. **Lua version** — plugins must run on **Lua 5.4** (currently tested against `5.4.9`).
3. **Blood version** — if the plugin runs on Linux, state which Blood snapshot you tested it with (current baseline: **`v0.0.28`**).
4. **External tools** — list every CLI binary your plugin invokes (via `api.exec` or `os.execute`), plus any optional fallbacks (for example `wn` or `dict`). Fail gracefully with a clear error message when a required binary is missing.
5. **Desktop environment / session** — call out if the plugin depends on a specific desktop environment or daemon (for example **KDE Plasma 6**, **GNOME**, **Sway/Hyprland**, **Wayland vs X11**, **NetworkManager**, or **systemd/`loginctl`**).

---

## 3. Write Tests

Every new or modified plugin needs automated Lua 5.4 tests under `Tests/Lua/`:

- Create `Tests/Lua/<plugin>_test.lua` stubbing `api.exec`, `api.has_exec`, and/or `api.launch`.
- Cover normal results, sorting/filtering, empty output, missing tools, and invalid-input rejection (empty strings, leading `-`, control characters, shell metacharacters).
- Include an end-to-end runner check with `RAYMARCH_ITEMS=1` or `RAYMARCH_CHECK=1`.
- If the plugin is **dual-mode**, add it to `Tests/Lua/cross_platform_test.lua` to verify it loads inside the restricted macOS Swift VM sandbox.

Run the full check suite locally before opening a PR:

```sh
./.github/scripts/check-plugins.sh
shellcheck .github/scripts/*.sh
actionlint
```

> **Note:** Standard GitHub Actions runners do not include the Blood compiler, so CI validates Lua syntax, metadata headers, IDs, unit tests, dual-mode sandboxing, `shellcheck`, and `actionlint`. Test Linux launcher integration manually against your local `raymarch` binary when possible (`raymarch --check && raymarch --search "<keyword>"`).

---

## 4. Add Screenshots

Real screenshots help users immediately see what a plugin does:

```sh
raymarch --snapshot docs/screenshots/<plugin-id>.png "<search query>"
```

- Save PNGs under `docs/screenshots/` and link them in `README.md`.
- Keep individual files under ~500 KB.
- Check every image for private data (Wi-Fi SSIDs, personal filenames, emails, IPs, tokens, task contents) before committing.
- If a change is headless or only updates helper logic, note `Screenshots: N/A` in the PR description.

---

## 5. Security & Safety Checklist

- Validate and trim user-supplied arguments before calling external commands; reject leading `-`, control characters, and shell metacharacters.
- Always pass `--` before user-supplied positional arguments.
- Use `confirm = true` in the header for destructive actions (killing processes, deleting tasks, reboot/power off).
- Launch GUI apps detached (`setsid -f` with `nohup ... &` fallback) so Raymarch does not hang waiting for stdout EOF.
- Keep `XDG_CONFIG_HOME` / `XDG_DATA_HOME` / `XDG_DATA_DIRS` lookups ahead of hardcoded legacy paths.
- Never commit secrets, personal emails, or hardcoded home paths.
