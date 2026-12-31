-- Lua 5.4 tests for plugins/snippets/init.lua.
local plugin = assert(dofile("plugins/snippets/init.lua"))
local internal = plugin._internal

assert(internal.valid_name("email-sig"))
assert(internal.valid_name("deploy note.md"))
assert(not internal.valid_name(""))
assert(not internal.valid_name("../evil"))
assert(not internal.valid_name(".hidden"))
assert(not internal.valid_name("a/b"))

local tmp = assert(io.popen("mktemp -d", "r")):read("l")
local sdir = tmp .. "/raymarch/snippets"
assert(os.execute("mkdir -p '" .. sdir .. "'"))
local f1 = assert(io.open(sdir .. "/greeting.txt", "w")); f1:write("Hello world!"); f1:close()
local jf = assert(io.open(sdir .. "/snippets.json", "w")); jf:write('{"sig":"Cheers, Alice"}'); jf:close()

local env = { XDG_CONFIG_HOME = tmp, HOME = tmp }
local copied = nil
local api = {
    os = "linux",
    has_exec = function() return false end,
    clipboard = { read = function() return "git status -s" end, write = function(v) copied = v; return true end },
    exec = function() return sdir .. "/greeting.txt\n" end,
}

local rows = plugin.list("", api, env)
assert(#rows == 2 and rows[1].title == "greeting" and rows[2].title == "sig")

assert(plugin.copy("file:greeting.txt", api, env) == "Copied snippet: greeting")
assert(copied == "Hello world!")
assert(plugin.copy("json:sig", api, env) == "Copied snippet: sig")
assert(copied == "Cheers, Alice")

assert(plugin.save_clipboard("git-short", api, env) == "Saved snippet: git-short.txt")
assert(not pcall(plugin.save_clipboard, "../escape", api, env))
assert(plugin.delete("git-short.txt", api, env) == "Deleted snippet: git-short.txt")
assert(not pcall(plugin.delete, "../escape.txt", api, env))

assert(os.execute("rm -rf '" .. tmp .. "'"))
assert(os.execute("RAYMARCH_LUA_FILE='plugins/snippets/init.lua' RAYMARCH_COMMAND_ID='plugin:snippets:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/snippets/init.lua"))
print("snippets_test.lua: ok")
