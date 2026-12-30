-- Self-contained Lua 5.4 tests for plugins/plugins/init.lua and lua/runner.lua.
local function run_runner(env, stdin_file)
    local parts = {}
    for k, v in pairs(env) do
        parts[#parts + 1] = k .. "='" .. tostring(v):gsub("'", "'\\''") .. "'"
    end
    local cmd = table.concat(parts, " ") .. " lua5.4 lua/runner.lua < '" .. stdin_file .. "'"
    local h = assert(io.popen(cmd, "r"))
    local out = h:read("a")
    local ok, reason, code = h:close()
    return ok, out, tostring(reason) .. " " .. tostring(code)
end

-- 1. Syntax check through runner.lua (RAYMARCH_CHECK=1).
local ok, out, err = run_runner({
    RAYMARCH_LUA_FILE = "plugins/plugins/init.lua",
    RAYMARCH_COMMAND_ID = "plugin:plugins:list",
    RAYMARCH_CHECK = "1",
}, "plugins/plugins/init.lua")
assert(ok, "RAYMARCH_CHECK failed: " .. tostring(err))
assert(out == "", "RAYMARCH_CHECK must not emit output")

-- 2. Direct unit tests for ID validation, TOML header parsing, layout priority, and item building.
local plugin = assert(dofile("plugins/plugins/init.lua"))
local internal = plugin._internal

assert(internal.valid_plugin_id("taskwarrior"))
assert(internal.valid_plugin_id("kde-settings"))
assert(internal.valid_plugin_id("macos_ports_2"))
for _, bad in ipairs({"", "a.b", "a:b", "a b", "../x", "foo;id"}) do
    assert(not internal.valid_plugin_id(bad), "expected invalid id: " .. bad)
end

local parsed = internal.parse_header([=[
--[[raymarch
name = "Demo Plugin"
description = "Does useful things"

[commands.list]
name = "Demo: List"
output = "items"

[commands.delete]
name = "Demo: Delete"
output = "notify"
]]
return {}
]=], "demo")
assert(parsed ~= nil)
assert(parsed.stem == "demo")
assert(parsed.name == "Demo Plugin")
assert(parsed.description == "Does useful things")
assert(#parsed.commands == 2)
assert(parsed.commands[1].id == "delete" and parsed.commands[2].id == "list")

-- Missing header or missing commands section should be ignored.
assert(internal.parse_header("return {}", "plain") == nil)
assert(internal.parse_header("--[[raymarch\nname = \"No Commands\"\n]]\nreturn {}", "empty") == nil)

-- Single-quoted and escaped strings + trailing comments.
local parsed2 = internal.parse_header([=[
--[[raymarch
name = 'Quoted Name' # comment
description = "Line \"one\""

[commands.run]
name = "Run"
]]
return {}
]=], "quoted")
assert(parsed2 ~= nil)
assert(parsed2.name == "Quoted Name")
assert(parsed2.description == 'Line "one"')

-- collect_candidates preserves flat > init.lua > nested child priority and alphabetical sorting.
local cands = internal.collect_candidates("/p", {
    "/p/zeta/b.lua",
    "/p/zeta/a.lua",
    "/p/alpha.lua",
    "/p/beta/init.lua",
    "/p/beta/ignored.lua",
    "/p/deep/sub/ignored.lua",
})
assert(#cands == 4, "expected 4 candidates, got " .. #cands)
assert(cands[1].stem == "alpha" and cands[1].path == "/p/alpha.lua")
assert(cands[2].stem == "beta" and cands[2].path == "/p/beta/init.lua")
assert(cands[3].stem == "zeta-a" and cands[3].path == "/p/zeta/a.lua")
assert(cands[4].stem == "zeta-b" and cands[4].path == "/p/zeta/b.lua")

-- build_items filters for list / list_enabled / list_disabled and protects plugins manager.
local sample_plugins = {
    { stem = "kde-settings", name = "KDE Settings", description = "System settings", commands = {{ id = "list" }} },
    { stem = "plugins", name = "Plugins", description = "Manage plugins", commands = {{ id = "list" }, { id = "enable" }} },
    { stem = "taskwarrior", name = "Taskwarrior", description = "Tasks", commands = {{ id = "list" }, { id = "add" }} },
}
local disabled = { taskwarrior = true, plugins = true }

local all_rows = internal.build_items(sample_plugins, disabled, "all")
assert(#all_rows == 3)
assert(all_rows[1].label == "Enabled" and all_rows[1].actions[1].command == "plugin:plugins:disable")
assert(all_rows[2].label == "Always on" and #all_rows[2].actions == 1 and all_rows[2].actions[1].copy == "plugins")
assert(all_rows[3].label == "Disabled" and all_rows[3].actions[1].command == "plugin:plugins:enable")
assert(all_rows[3].detail:find("2 commands", 1, true))
assert(all_rows[1].detail:find("1 command", 1, true))

local en_rows = internal.build_items(sample_plugins, disabled, "enabled")
assert(#en_rows == 1 and en_rows[1].title == "KDE Settings")

local dis_rows = internal.build_items(sample_plugins, disabled, "disabled")
assert(#dis_rows == 1 and dis_rows[1].title == "Taskwarrior")

-- 3. End-to-end runner.lua tests with temp XDG/plugins/data directories.
local tmp = assert(io.popen("mktemp -d", "r")):read("l")
local function write_file(path, text)
    local f = assert(io.open(path, "w"))
    assert(f:write(text))
    assert(f:close())
end

assert(os.execute("mkdir -p '" .. tmp .. "/plugins/alpha' '" .. tmp .. "/plugins/plugins' '" .. tmp .. "/plugins/nested' '" .. tmp .. "/override' '" .. tmp .. "/data'"))
write_file(tmp .. "/plugins/alpha/init.lua", [=[
--[[raymarch
name = "Alpha"
description = "First demo plugin"

[commands.list]
name = "Alpha: List"
output = "items"
]]
return {}
]=])
write_file(tmp .. "/plugins/plugins/init.lua", [=[
--[[raymarch
name = "Plugins"
description = "Manage plugins"

[commands.list]
name = "Plugins: List"
output = "items"
]]
return {}
]=])
write_file(tmp .. "/plugins/nested/helper.lua", [=[
--[[raymarch
name = "Nested Helper"
description = "Dual-mode helper"

[commands.run]
name = "Helper: Run"
output = "show"
]]
return {}
]=])
write_file(tmp .. "/plugins/nested/plain.lua", "return { helper = function() return 1 end }\n")
write_file(tmp .. "/override/beta.lua", [=[
--[[raymarch
name = "Beta"
description = "Override flat plugin"

[commands.run]
name = "Beta: Run"
output = "show"
]]
return {}
]=])

local base_env = {
    RAYMARCH_LUA_FILE = "plugins/plugins/init.lua",
    RAYMARCH_PLUGINS_DIR = tmp .. "/override",
    RAYMARCH_CONFIG = tmp .. "/config.toml",
    RAYMARCH_DATA_DIR = tmp .. "/data",
    HOME = tmp .. "/home",
    XDG_CONFIG_HOME = tmp .. "/missing-xdg-config",
    XDG_DATA_HOME = tmp .. "/missing-xdg-data",
    PATH = os.getenv("PATH") or "",
}
local function env_with(extra)
    local copy = {}
    for k, v in pairs(base_env) do copy[k] = v end
    for k, v in pairs(extra) do copy[k] = v end
    return copy
end

-- List shows Alpha, Beta, Nested Helper, Plugins (plain.lua without header skipped).
local ok_list, list_out, list_err = run_runner(env_with({
    RAYMARCH_COMMAND_ID = "plugin:plugins:list",
    RAYMARCH_ITEMS = "1",
}), "plugins/plugins/init.lua")
assert(ok_list, "list failed: " .. tostring(list_err))
assert(list_out:find('"title":"Alpha"', 1, true), list_out)
assert(list_out:find('"title":"Beta"', 1, true), list_out)
assert(list_out:find('"title":"Nested Helper"', 1, true), list_out)
assert(list_out:find('"copy":"nested-helper"', 1, true), list_out)
assert(list_out:find('"label":"Always on"', 1, true), list_out)
assert(not list_out:find("plain", 1, true), "plain module without header must be skipped: " .. list_out)

-- Disable alpha (works even when data dir exists and state file does not).
local ok_dis, dis_out, dis_err = run_runner(env_with({
    RAYMARCH_COMMAND_ID = "plugin:plugins:disable",
    RAYMARCH_QUERY = "alpha",
}), "plugins/plugins/init.lua")
assert(ok_dis, "disable failed: " .. tostring(dis_err))
assert(dis_out == "Disabled Alpha", "unexpected disable output: " .. dis_out)

-- Disabling again is idempotent.
local ok_dis2, dis_out2 = run_runner(env_with({
    RAYMARCH_COMMAND_ID = "plugin:plugins:disable",
    RAYMARCH_QUERY = "alpha",
}), "plugins/plugins/init.lua")
assert(ok_dis2 and dis_out2 == "Alpha is already disabled", tostring(dis_out2))

-- list_disabled shows only Alpha; list_enabled omits Alpha and Plugins.
local ok_ld, ld_out = run_runner(env_with({
    RAYMARCH_COMMAND_ID = "plugin:plugins:list_disabled",
    RAYMARCH_ITEMS = "1",
}), "plugins/plugins/init.lua")
assert(ok_ld and ld_out:find('"title":"Alpha"', 1, true) and not ld_out:find('"title":"Beta"', 1, true), tostring(ld_out))

local ok_le, le_out = run_runner(env_with({
    RAYMARCH_COMMAND_ID = "plugin:plugins:list_enabled",
    RAYMARCH_ITEMS = "1",
}), "plugins/plugins/init.lua")
assert(ok_le and le_out:find('"title":"Beta"', 1, true) and not le_out:find('"title":"Alpha"', 1, true) and not le_out:find('"title":"Plugins"', 1, true), tostring(le_out))

-- Verify disabled-plugins.txt content.
local sf = assert(io.open(tmp .. "/data/disabled-plugins.txt", "r"))
local state_text = sf:read("a")
sf:close()
assert(state_text == "alpha\n", "unexpected state file: " .. string.format("%q", state_text))

-- Reject disabling self, unknown plugin, and invalid IDs.
for _, bad in ipairs({"plugins", "nonexistent", "", "alpha;id", "../alpha"}) do
    local bad_ok = run_runner(env_with({
        RAYMARCH_COMMAND_ID = "plugin:plugins:disable",
        RAYMARCH_QUERY = bad,
    }), "plugins/plugins/init.lua")
    assert(not bad_ok, "expected failure disabling: " .. bad)
end

-- Re-enable alpha and confirm state file is empty.
local ok_en, en_out = run_runner(env_with({
    RAYMARCH_COMMAND_ID = "plugin:plugins:enable",
    RAYMARCH_QUERY = "alpha",
}), "plugins/plugins/init.lua")
assert(ok_en and en_out == "Enabled Alpha", tostring(en_out))

local sf2 = assert(io.open(tmp .. "/data/disabled-plugins.txt", "r"))
local state_text2 = sf2:read("a")
sf2:close()
assert(state_text2 == "", "expected empty state file after re-enable, got: " .. string.format("%q", state_text2))

-- Enabling again is idempotent.
local ok_en2, en_out2 = run_runner(env_with({
    RAYMARCH_COMMAND_ID = "plugin:plugins:enable",
    RAYMARCH_QUERY = "alpha",
}), "plugins/plugins/init.lua")
assert(ok_en2 and en_out2 == "Alpha is already enabled", tostring(en_out2))

assert(os.execute("rm -rf '" .. tmp .. "'"))
