-- Self-contained Lua 5.4 tests for plugins/power/init.lua and lua/runner.lua.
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

local function same_argv(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

-- 1. Syntax check through runner.lua (RAYMARCH_CHECK=1) for all commands.
for _, cmd in ipairs({"list", "lock", "logout", "reboot", "poweroff"}) do
    local ok, out, err = run_runner({
        RAYMARCH_LUA_FILE = "plugins/power/init.lua",
        RAYMARCH_COMMAND_ID = "plugin:power:" .. cmd,
        RAYMARCH_CHECK = "1",
    }, "plugins/power/init.lua")
    assert(ok, "RAYMARCH_CHECK failed for " .. cmd .. ": " .. tostring(err))
    assert(out == "", "RAYMARCH_CHECK must not emit output")
end

-- 2. Direct unit tests for ID validation, session parsing, and command selection.
local plugin = assert(dofile("plugins/power/init.lua"))
local internal = plugin._internal

assert(internal.valid_id("3"))
assert(internal.valid_id("c2"))
assert(internal.valid_id("alice_1"))
assert(not internal.valid_id(""))
assert(not internal.valid_id("-f"))
assert(not internal.valid_id("3;id"))
assert(not internal.valid_id("a b"))

local sessions = table.concat({
    "1 1000 gosz -     992  manager -    no -",
    "2 1001 bob  seat0 1500 user    tty1 no -",
    "3 1000 gosz seat0 2182 user    tty2 no -",
    "4 1000 gosz -     2500 user    pts0 no -",
}, "\n")
assert(internal.parse_session_id(sessions, "gosz") == "3")
assert(internal.parse_session_id(sessions, "bob") == "2")
assert(internal.parse_session_id("4 1000 gosz - 2500 user pts0 no -\n", "gosz") == "4")
assert(internal.parse_session_id("1 1000 gosz - 992 manager - no -\n", "gosz") == nil)

local function make_api(avail, exec_fn)
    return {
        has_exec = function(name) return avail[name] == true end,
        exec = exec_fn or function() return "" end,
    }
end

-- KDE prefers qdbus6 (then qdbus) for graceful logout/reboot/poweroff and screen lock.
local kde_env = { XDG_CURRENT_DESKTOP = "KDE", USER = "gosz" }
local kde_api = make_api({ qdbus6 = true, qdbus = true, systemctl = true, loginctl = true })
assert(same_argv(internal.build_command("lock", kde_api, kde_env),
    {"qdbus6", "org.freedesktop.ScreenSaver", "/ScreenSaver", "Lock"}))
assert(same_argv(internal.build_command("logout", kde_api, kde_env),
    {"qdbus6", "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown.logout"}))
assert(same_argv(internal.build_command("reboot", kde_api, kde_env),
    {"qdbus6", "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown.logoutAndReboot"}))
assert(same_argv(internal.build_command("poweroff", kde_api, kde_env),
    {"qdbus6", "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown.logoutAndShutdown"}))

local kde_qdbus5_api = make_api({ qdbus = true, systemctl = true })
assert(same_argv(internal.build_command("poweroff", kde_qdbus5_api, { KDE_FULL_SESSION = "true" }),
    {"qdbus", "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown.logoutAndShutdown"}))

-- GNOME and XFCE logout helpers.
local gnome_api = make_api({ ["gnome-session-quit"] = true, loginctl = true, systemctl = true })
assert(same_argv(internal.build_command("logout", gnome_api, { XDG_CURRENT_DESKTOP = "ubuntu:GNOME" }),
    {"gnome-session-quit", "--logout", "--no-prompt"}))
local xfce_api = make_api({ ["xfce4-session-logout"] = true, loginctl = true, systemctl = true })
assert(same_argv(internal.build_command("logout", xfce_api, { XDG_CURRENT_DESKTOP = "XFCE" }),
    {"xfce4-session-logout", "--logout", "--fast"}))

-- Generic systemd/logind fallbacks.
local sysd_api = make_api({ systemctl = true, loginctl = true }, function(argv)
    if argv[1] == "loginctl" and argv[2] == "list-sessions" then return sessions end
    return ""
end)
assert(same_argv(internal.build_command("lock", sysd_api, { USER = "gosz" }),
    {"loginctl", "lock-session"}))
assert(same_argv(internal.build_command("lock", sysd_api, { USER = "gosz", XDG_SESSION_ID = "3" }),
    {"loginctl", "lock-session", "--", "3"}))
assert(same_argv(internal.build_command("lock", sysd_api, { USER = "gosz", XDG_SESSION_ID = "-bad;id" }),
    {"loginctl", "lock-session"}))
assert(same_argv(internal.build_command("logout", sysd_api, { USER = "gosz" }),
    {"loginctl", "terminate-session", "--", "3"}))
assert(same_argv(internal.build_command("logout", sysd_api, { USER = "gosz", XDG_SESSION_ID = "9" }),
    {"loginctl", "terminate-session", "--", "9"}))
assert(same_argv(internal.build_command("reboot", sysd_api, { USER = "gosz" }),
    {"systemctl", "reboot"}))
assert(same_argv(internal.build_command("poweroff", sysd_api, { USER = "gosz" }),
    {"systemctl", "poweroff"}))

-- Fallback when list-sessions returns nothing: terminate-user.
local no_sess_api = make_api({ loginctl = true }, function() return "" end)
assert(same_argv(internal.build_command("logout", no_sess_api, { USER = "gosz" }),
    {"loginctl", "terminate-user", "--", "gosz"}))
assert(same_argv(internal.build_command("reboot", no_sess_api, { USER = "gosz" }),
    {"loginctl", "reboot"}))
assert(same_argv(internal.build_command("poweroff", no_sess_api, { USER = "gosz" }),
    {"loginctl", "poweroff"}))

-- Rejects invalid USER and missing backends.
assert(not internal.build_command("logout", no_sess_api, { USER = "-root" }))
assert(not internal.build_command("lock", make_api({}), {}))
assert(same_argv(internal.build_command("lock", make_api({ ["xdg-screensaver"] = true }), {}),
    {"xdg-screensaver", "lock"}))
assert(not internal.build_command("poweroff", make_api({}), {}))

-- 3. End-to-end runner.lua execution for list items and a fake PATH execution for reboot.
local list_ok, list_out, list_err = run_runner({
    RAYMARCH_LUA_FILE = "plugins/power/init.lua",
    RAYMARCH_COMMAND_ID = "plugin:power:list",
    RAYMARCH_ITEMS = "1",
}, "plugins/power/init.lua")
assert(list_ok, "list runner failed: " .. tostring(list_err))
for _, want in ipairs({
    '"title":"Lock"', '"command":"plugin:power:lock"',
    '"title":"Log Out"', '"command":"plugin:power:logout"',
    '"title":"Reboot"', '"command":"plugin:power:reboot"',
    '"title":"Power Off"', '"command":"plugin:power:poweroff"',
}) do
    assert(list_out:find(want, 1, true), "missing " .. want .. " in " .. list_out)
end

local tmp = assert(io.popen("mktemp -d", "r")):read("l")
local log_file = tmp .. "/calls.log"
assert(os.execute("mkdir -p '" .. tmp .. "/bin'"))
local fake = assert(io.open(tmp .. "/bin/qdbus6", "w"))
fake:write("#!/bin/sh\nprintf '%s\\n' \"$*\" >> '" .. log_file .. "'\n")
fake:close()
assert(os.execute("chmod +x '" .. tmp .. "/bin/qdbus6'"))

local run_ok, run_out, run_err = run_runner({
    RAYMARCH_LUA_FILE = "plugins/power/init.lua",
    RAYMARCH_COMMAND_ID = "plugin:power:poweroff",
    RAYMARCH_ITEMS = "0",
    XDG_CURRENT_DESKTOP = "KDE",
    PATH = tmp .. "/bin:/usr/bin:/bin",
}, "plugins/power/init.lua")
assert(run_ok, "fake poweroff failed: " .. tostring(run_err))
assert(run_out == "", "expected empty output from hide command, got: " .. tostring(run_out))

local lf = assert(io.open(log_file, "r"))
local logged = lf:read("a")
lf:close()
assert(os.execute("rm -rf '" .. tmp .. "'"))
assert(logged == "org.kde.Shutdown /Shutdown org.kde.Shutdown.logoutAndShutdown\n",
    "unexpected qdbus6 args: " .. logged)

print("power_test.lua: ok")
