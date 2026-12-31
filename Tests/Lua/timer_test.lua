-- Lua 5.4 tests for plugins/timer/init.lua.
local plugin = assert(dofile("plugins/timer/init.lua"))
local internal = plugin._internal

assert(internal.parse_duration("90s") == 90)
assert(internal.parse_duration("10m") == 600)
assert(internal.parse_duration("1h") == 3600)
assert(internal.parse_duration("15") == 900)
assert(not internal.parse_duration("0m"))
assert(not internal.parse_duration("-5m"))
assert(not internal.parse_duration("abc"))
assert(internal.format_duration(3661) == "1h 1m 1s")
assert(internal.format_duration(90) == "1m 30s")
assert(internal.format_duration(45) == "45s")

-- Active timer parsing & expired cleanup.
local tmp = assert(io.popen("mktemp -d", "r")):read("l")
local tdir = tmp .. "/raymarch-timers"
assert(os.execute("mkdir -p '" .. tdir .. "'"))
local now = 1000000
local f1 = assert(io.open(tdir .. "/live_1.timer", "w")); f1:write("4242\n" .. (now + 120) .. "\n2m 0s\n"); f1:close()
local f2 = assert(io.open(tdir .. "/old_2.timer", "w")); f2:write("9999\n" .. (now - 10) .. "\n10s\n"); f2:close()

local env = { XDG_RUNTIME_DIR = tmp, USER = "gosz" }
local killed = nil
local api = {
    os = "linux",
    has_exec = function() return true end,
    exec = function(argv)
        if argv[1] == "sh" then return tdir .. "/live_1.timer\n" .. tdir .. "/old_2.timer\n" end
        if argv[1] == "ps" then return "sh\n" end
        if argv[1] == "kill" then killed = argv[#argv]; return "" end
        return ""
    end,
}

local rows = plugin.list("10m", api, env, now)
assert(rows[1].title == "Cancel: 2m 0s" and rows[1].detail == "2m 0s remaining")
assert(rows[2].title == "Start 10m 0s Timer")

assert(plugin.cancel("live_1", api, env) == "Canceled timer")
assert(killed == "4242")
assert(not pcall(plugin.cancel, "../bad", api, env))

-- Refuse to kill a reused PID belonging to an unrelated process.
local f3 = assert(io.open(tdir .. "/reused_3.timer", "w")); f3:write("7777\n" .. (now + 120) .. "\n2m 0s\n"); f3:close()
local killed_reused = false
local reused_api = {
    os = "linux",
    has_exec = function() return true end,
    exec = function(argv)
        if argv[1] == "ps" then return "postgres\n" end
        if argv[1] == "kill" then killed_reused = true end
        return ""
    end,
}
assert(plugin.cancel("reused_3", reused_api, env) == "Canceled timer")
assert(not killed_reused)

assert(type(plugin.custom) == "function")
assert(os.execute("rm -rf '" .. tmp .. "'"))
assert(os.execute("RAYMARCH_LUA_FILE='plugins/timer/init.lua' RAYMARCH_COMMAND_ID='plugin:timer:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/timer/init.lua"))
print("timer_test.lua: ok")
