local mod = assert(dofile("plugins/caffeinate/init.lua"))
local d = mod._internal

assert(d.parse_duration("15m") == 900)
assert(d.parse_duration("2h") == 7200)
assert(d.parse_duration("indefinite") == 0)
assert(d.parse_duration("") == 0)
assert(d.parse_duration("abc") == nil)
assert(d.parse_duration("-5m") == nil)

local tmp = os.tmpname()
os.remove(tmp)
assert(os.execute("mkdir -p " .. tmp))
local env = { XDG_RUNTIME_DIR = tmp }

local calls = {}
local api = {
    os = "linux",
    has_exec = function(n) return n == "systemd-inhibit" or n == "setsid" end,
    exec = function(argv)
        calls[#calls + 1] = argv
        if argv[1] == "sh" then return "12345\n" end
        if argv[1] == "kill" and argv[2] == "-0" then return "" end
        if argv[1] == "ps" then return "systemd-inhibit\n" end
        return ""
    end,
}

local msg = mod.start("15m", api, env)
assert(msg:find("15m", 1, true))

local rows = mod.list("", api, env)
assert(#rows >= 5 and rows[1].title:find("Stop Caffeinate", 1, true))

assert(mod.stop("", api, env):find("Stopped", 1, true))
local rows_after = mod.list("", api, env)
assert(not rows_after[1].title:find("Stop Caffeinate", 1, true))

-- Never kill a reused PID belonging to an unrelated process.
local killed_wrong = false
local reused_api = {
    os = "linux",
    has_exec = function(n) return n == "systemd-inhibit" or n == "setsid" end,
    exec = function(argv)
        if argv[1] == "sh" then return "54321\n" end
        if argv[1] == "kill" and argv[2] == "-0" then return "" end
        if argv[1] == "ps" then return "firefox\n" end
        if argv[1] == "kill" then killed_wrong = true end
        return ""
    end,
}
mod.start("15m", reused_api, env)
mod.stop("", reused_api, env)
assert(not killed_wrong)

-- State path avoids bare /tmp/raymarch-caffeinate.pid when XDG_RUNTIME_DIR is unset.
local p_home = d.state_path({ HOME = "/home/alice" }, { os = "linux" })
assert(p_home == "/home/alice/.local/state/raymarch/caffeinate.pid")
local p_mac = d.state_path({ HOME = "/Users/alice" }, { os = "macos" })
assert(p_mac == "/Users/alice/Library/Caches/raymarch/caffeinate.pid")

-- macOS argv path
local mac_cmd
local mac_api = {
    os = "macos",
    has_exec = function(n) return n == "caffeinate" end,
    exec = function(argv)
        if argv[1] == "sh" then mac_cmd = argv[3]; return "999\n" end
        return ""
    end,
}
mod.start("30m", mac_api, env)
assert(mac_cmd and mac_cmd:find("caffeinate -di -t 1800", 1, true))
os.execute("rm -rf " .. tmp)

print("caffeinate_test passed")
