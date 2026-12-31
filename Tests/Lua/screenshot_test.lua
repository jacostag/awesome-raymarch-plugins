-- Lua 5.4 tests for plugins/screenshot/init.lua.
local plugin = assert(dofile("plugins/screenshot/init.lua"))
local internal = plugin._internal

local dir, file = internal.output_path({ HOME = "/home/u" }, 1700000000)
assert(dir == "/home/u/Pictures/Screenshots" and file:match("^/home/u/Pictures/Screenshots/screenshot%-%d+-%d+%.png$"))

local kde_cmd = internal.build_shell_command("area", "/tmp/s.png",
    { os = "linux", has_exec = function(n) return n == "spectacle" end, exec = function() return "" end },
    { XDG_CURRENT_DESKTOP = "KDE" })
assert(kde_cmd:find("spectacle -r -b -n -c -o", 1, true))

local grim_cmd = internal.build_shell_command("area", "/tmp/s.png",
    { os = "linux", has_exec = function(n) return n == "grim" or n == "slurp" or n == "wl-copy" end, exec = function() return "" end },
    {})
assert(grim_cmd:find("slurp", 1, true) and grim_cmd:find("grim -g", 1, true) and grim_cmd:find("wl-copy", 1, true))

local gnome_cmd = internal.build_shell_command("window", "/tmp/s.png",
    { os = "linux", has_exec = function(n) return n == "gnome-screenshot" or n == "xclip" end, exec = function() return "" end },
    {})
assert(gnome_cmd:find("gnome-screenshot -w", 1, true) and gnome_cmd:find("xclip", 1, true))

local mac_cmd = internal.build_shell_command("fullscreen", '/tmp/s"q.png',
    { os = "macos", has_exec = function(n) return n == "screencapture" end, exec = function() return "" end },
    {})
assert(mac_cmd:find("screencapture", 1, true) and mac_cmd:find("on run argv", 1, true) and mac_cmd:find(" -- ", 1, true))

assert(not internal.build_shell_command("bogus", "/tmp/s.png", { os = "linux", has_exec = function() return true end, exec = function() return "" end }, {}))
assert(not internal.build_shell_command("area", "/tmp/s.png", { os = "linux", has_exec = function() return false end, exec = function() return "" end }, {}))

assert(os.execute("RAYMARCH_LUA_FILE='plugins/screenshot/init.lua' RAYMARCH_COMMAND_ID='plugin:screenshot:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/screenshot/init.lua"))
print("screenshot_test.lua: ok")
