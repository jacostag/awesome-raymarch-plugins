local mod = assert(dofile("plugins/obsidian/init.lua"))
local d = mod._internal

local vs = d.parse_obsidian_json('{"vaults":{"abc":{"path":"/home/me/Notes"},"def":{"path":"/home/me/Work"}}}')
assert(#vs == 2 and vs[1].name == "Notes" and vs[2].name == "Work")

local tmp = os.tmpname()
os.remove(tmp)
assert(os.execute("mkdir -p " .. tmp .. "/obsidian " .. tmp .. "/vault"))
local jf = assert(io.open(tmp .. "/obsidian/obsidian.json", "w"))
jf:write('{"vaults":{"1":{"path":"' .. tmp .. '/vault"}}}')
jf:close()

local api = { os = "linux", has_exec = function() return false end, exec = function() return "" end }
local env = { HOME = tmp, XDG_CONFIG_HOME = tmp }

local rows = mod.list("", api, env)
assert(#rows == 1 and rows[1].title == "Open Vault: vault")

local msg = mod.append_note("remember milk", api, env)
assert(msg:find("vault/", 1, true))
local note_path = tmp .. "/vault/" .. os.date("%Y-%m-%d") .. ".md"
local nf = assert(io.open(note_path, "r"))
local content = nf:read("a")
nf:close()
assert(content:find("remember milk", 1, true))

os.execute("rm -rf " .. tmp)
print("obsidian_test passed")
