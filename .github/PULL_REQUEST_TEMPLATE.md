## Summary

<!-- Describe what this plugin or change does in plain English. -->

## Compatibility & Requirements

- **Platform:** <!-- Linux / macOS / Both (dual-mode) / Partial -->
- **Lua version:** <!-- e.g. 5.4.9 -->
- **Blood version (Linux):** <!-- e.g. v0.0.28 or N/A -->
- **External tools:** <!-- e.g. task, nmcli, lsof, or None -->
- **Desktop environment:** <!-- e.g. Any Linux DE, KDE Plasma 6, Wayland, or N/A -->

## Checklist

- [ ] Updated the compatibility table in `README.md` (if adding or changing a plugin)
- [ ] Added or updated Lua 5.4 tests in `Tests/Lua/` (and `cross_platform_test.lua` for dual-mode plugins)
- [ ] Ran `./.github/scripts/check-plugins.sh` and confirmed all tests pass
- [ ] Ran `shellcheck .github/scripts/*.sh` and `actionlint` (if scripts or workflows changed)
- [ ] Validated user-supplied inputs and used `confirm = true` for destructive actions
- [ ] Added screenshot under `docs/screenshots/` (checked for private data) or noted `N/A`
