-- Lua 5.4 tests for plugins/repos/init.lua.
local plugin = assert(dofile("plugins/repos/init.lua"))
local internal = plugin._internal

assert(internal.valid_dir("/home/u/git/app"))
assert(not internal.valid_dir("relative/repo"))
assert(not internal.valid_dir("/bad\nrepo"))

local api = {
    os = "linux",
    has_exec = function(n) return n == "git" or n == "konsole" or n == "code" end,
    exec = function(argv)
        if argv[1] == "sh" then return "/home/u/git/zeta/.git\n/home/u/git/alpha/.git\n" end
        if argv[1] == "git" and argv[4] == "rev-parse" then return "main\n" end
        if argv[1] == "git" and argv[4] == "status" then return " M a.lua\n" end
        return ""
    end,
}

local rows = plugin.list("", api, { HOME = "/home/u" })
assert(#rows == 2 and rows[1].title == "alpha" and rows[2].title == "zeta")
assert(rows[1].detail:find("main *dirty", 1, true))
assert(rows[1].actions[1].command == "plugin:repos:open_terminal")
assert(rows[1].actions[2].command == "plugin:repos:open_editor")
assert(rows[1].actions[3].command == "plugin:repos:open_dir")
assert(rows[1].actions[4].copy == "/home/u/git/alpha")

assert(#plugin.list("zeta", api, { HOME = "/home/u" }) == 1)
assert(not pcall(plugin.open_terminal, "relative", api))

assert(os.execute("RAYMARCH_LUA_FILE='plugins/repos/init.lua' RAYMARCH_COMMAND_ID='plugin:repos:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/repos/init.lua"))
print("repos_test.lua: ok")
