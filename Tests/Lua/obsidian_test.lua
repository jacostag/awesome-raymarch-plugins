local mod = assert(dofile("plugins/obsidian/init.lua"))
local d = mod._internal

local vs = d.parse_obsidian_json('{"vaults":{"abc":{"path":"/home/me/Notes"},"def":{"path":"/home/me/Work"}}}')
assert(#vs == 2 and vs[1].name == "Notes" and vs[2].name == "Work")

local tmp = os.tmpname()
os.remove(tmp)
assert(os.execute("mkdir -p " .. tmp .. "/obsidian " .. tmp .. "/vault/Projects " .. tmp .. "/vault/.obsidian"))
local jf = assert(io.open(tmp .. "/obsidian/obsidian.json", "w"))
jf:write('{"vaults":{"1":{"path":"' .. tmp .. '/vault"}}}')
jf:close()

local api = {
    os = "linux",
    has_exec = function() return false end,
    exec = function(argv)
        if argv[1] == "sh" or argv[1] == "find" then
            return tmp .. "/vault/Projects/Meeting Notes.md\n" .. tmp .. "/vault/Daily.md\n"
        end
        return ""
    end,
}
local env = { HOME = tmp, XDG_CONFIG_HOME = tmp }

assert(d.fuzzy_score("mtn", "Meeting Notes") ~= nil)
assert(d.fuzzy_score("xyz", "Meeting Notes") == nil)
assert(d.fuzzy_score("Meet", "Meeting Notes") > d.fuzzy_score("mtn", "Meeting Notes"))

local rows = mod.list("", api, env)
assert(#rows == 3)
assert(rows[1].title == "Open Vault: vault")
assert(rows[2].title == "Daily")
assert(rows[3].title == "Meeting Notes")
assert(rows[3].actions[1].command == "plugin:obsidian:open_note")

local frows = mod.list("mtn", api, env)
assert(#frows == 1 and frows[1].title == "Meeting Notes")

local vrows = mod.list("vlt", api, env)
assert(#vrows >= 1 and vrows[1].title == "Open Vault: vault")

assert(not pcall(mod.open_note, "", api))
assert(not pcall(mod.open_note, "bad\npath", api))

local msg = mod.append_note("remember milk", api, env)
assert(msg:find("vault/", 1, true))
local note_path = tmp .. "/vault/" .. os.date("%Y-%m-%d") .. ".md"
local nf = assert(io.open(note_path, "r"))
local content = nf:read("a")
nf:close()
assert(content:find("remember milk", 1, true))

os.execute("rm -rf " .. tmp)
print("obsidian_test passed")
