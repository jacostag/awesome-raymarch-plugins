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
assert(vrows[1].actions[2].title == "Browse Notes")
assert(vrows[1].actions[2].command == "plugin:obsidian:browse_vault")

-- Browse Notes scoped to a single vault.
local browsed = mod.browse_vault(tmp .. "/vault", api, env)
assert(#browsed == 2 and browsed[1].title == "Daily" and browsed[2].title == "Meeting Notes")
assert(not pcall(mod.browse_vault, "", api, env))

-- fd + fzf batched path (strict POSIX sh, query passed as positional arg $1).
local fd_argv
local fd_api = {
    os = "linux",
    has_exec = function(n) return n == "fd" or n == "fzf" end,
    exec = function(argv)
        fd_argv = argv
        return tmp .. "/vault/Projects/Meeting Notes.md\n"
    end,
}
local fd_rows = mod.search("mtn", fd_api, env)
assert(fd_argv[1] == "sh" and fd_argv[5] == "mtn" and fd_argv[6] == "fd")
assert(fd_argv[7] == tmp .. "/vault")
assert(#fd_rows == 1 and fd_rows[1].title == "Meeting Notes")

-- Non-existent vault in obsidian.json is skipped cleanly.
local jf2 = assert(io.open(tmp .. "/obsidian/obsidian.json", "w"))
jf2:write('{"vaults":{"1":{"path":"' .. tmp .. '/vault"},"2":{"path":"' .. tmp .. '/missing"}}}')
jf2:close()
local rows_skip = mod.list("", api, env)
assert(#rows_skip == 3)

-- obsidian.conf takes precedence over obsidian.json as default vault (vaults[1]).
assert(os.execute("mkdir -p " .. tmp .. "/preferred/.obsidian " .. tmp .. "/raymarch"))
local cf = assert(io.open(tmp .. "/raymarch/obsidian.conf", "w"))
cf:write(tmp .. "/preferred\n")
cf:close()
local pref_rows = mod.list("", api, env)
assert(pref_rows[1].title == "Open Vault: preferred")

-- resolve_vault_and_arg
local sample_vaults = { { name = "preferred", path = tmp .. "/preferred" }, { name = "vault", path = tmp .. "/vault" } }
local rv, rtxt = d.resolve_vault_and_arg("vault: hello world", sample_vaults)
assert(rv.name == "vault" and rtxt == "hello world")
local rv2, rtxt2 = d.resolve_vault_and_arg("plain note", sample_vaults)
assert(rv2.name == "preferred" and rtxt2 == "plain note")

-- daily_note_path default vs .obsidian/daily-notes.json
local ts = os.time({ year = 2026, month = 12, day = 30, hour = 12 })
local dp_def = d.daily_note_path({ name = "vault", path = tmp .. "/vault" }, ts)
assert(dp_def == tmp .. "/vault/2026-12-30.md")
local dnf = assert(io.open(tmp .. "/preferred/.obsidian/daily-notes.json", "w"))
dnf:write('{"folder":"Daily Notes","format":"YYYY/MM/YYYY-MM-DD"}')
dnf:close()
local dp_cfg = d.daily_note_path({ name = "preferred", path = tmp .. "/preferred" }, ts)
assert(dp_cfg == tmp .. "/preferred/Daily Notes/2026/12/2026-12-30.md")
local dnf_pct = assert(io.open(tmp .. "/preferred/.obsidian/daily-notes.json", "w"))
dnf_pct:write('{"folder":"Daily Notes","format":"YYYY-MM-DD-%H"}')
dnf_pct:close()
local dp_pct = d.daily_note_path({ name = "preferred", path = tmp .. "/preferred" }, ts)
assert(dp_pct == tmp .. "/preferred/Daily Notes/2026-12-30-%H.md", dp_pct)
local dnf_restore = assert(io.open(tmp .. "/preferred/.obsidian/daily-notes.json", "w"))
dnf_restore:write('{"folder":"Daily Notes","format":"YYYY/MM/YYYY-MM-DD"}')
dnf_restore:close()

assert(not pcall(mod.open_note, "", api))
assert(not pcall(mod.open_note, "bad\npath", api))
assert(not pcall(mod.append_note, "bad\nline", api, env))

-- append_note writes into preferred vault's configured subfolder.
local msg = mod.append_note("remember milk", api, env)
assert(msg:find("preferred/Daily Notes/", 1, true), msg)
local expected_path = d.daily_note_path({ name = "preferred", path = tmp .. "/preferred" })
local nf = assert(io.open(expected_path, "r"))
local content = nf:read("a")
nf:close()
assert(content:find("remember milk", 1, true))

-- Explicit vault prefix in append_note targets the named vault.
local msg2 = mod.append_note("vault: side note", api, env)
assert(msg2:find("vault/", 1, true), msg2)

os.execute("rm -rf " .. tmp)
print("obsidian_test passed")
