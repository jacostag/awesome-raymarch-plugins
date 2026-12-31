-- Lua 5.4 tests for plugins/bitwarden/init.lua.
local plugin = assert(dofile("plugins/bitwarden/init.lua"))
local internal = plugin._internal

assert(internal.valid_id("1234-abcd-5678"))
assert(not internal.valid_id(""))
assert(not internal.valid_id("-x"))
assert(not internal.valid_id("a;b"))

local env = { BW_SESSION = "tok123", HOME = "/nonexistent" }

-- Missing bw CLI.
local missing = plugin.list("", { has_exec = function() return false end, exec = function() error("nope") end }, env)
assert(#missing == 1 and missing[1].title:find("not found", 1, true))

-- Unauthenticated state.
local unauth = plugin.list("", {
    has_exec = function(n) return n == "bw" end,
    exec = function() return '{"status":"unauthenticated"}' end,
}, env)
assert(#unauth == 1 and unauth[1].actions[1].query == "login")

-- Locked state.
local locked = plugin.list("", {
    has_exec = function(n) return n == "bw" end,
    exec = function() return '{"status":"locked"}' end,
}, env)
assert(#locked == 1 and locked[1].actions[1].query == "unlock")

-- Unlocked: list logins only, sort, filter, no leaked secrets.
local sample_items = [[
[
  {"id":"id-2","type":1,"name":"Stripe","login":{"username":"u@s.io","password":"secret","uris":[{"uri":"https://stripe.com"}]}},
  {"id":"id-1","type":1,"name":"GitHub","login":{"username":"alice","password":"pw","uris":[{"uri":"https://github.com"}]}},
  {"id":"id-3","type":2,"name":"Secure Note"}
]
]]
local unlocked_api = {
    has_exec = function(n) return n == "bw" end,
    exec = function(argv)
        if argv[2] == "status" then return '{"status":"unlocked"}' end
        if argv[2] == "list" then return sample_items end
        return ""
    end,
}
local rows = plugin.list("", unlocked_api, env)
assert(#rows == 2 and rows[1].title == "GitHub" and rows[2].title == "Stripe")
assert(not rows[1].actions[1].copy and not rows[1].actions[2].copy)
assert(rows[1].actions[1].command == "plugin:bitwarden:copy_password" and rows[1].actions[1].query == "id-1")
assert(#plugin.list("stripe", unlocked_api, env) == 1)

-- Lazy secret copy writes to clipboard and never returns the secret.
local copied = nil
local get_api = {
    has_exec = function(n) return n == "bw" end,
    clipboard = { write = function(v) copied = v; return true end },
    exec = function(argv)
        assert(argv[1] == "bw" and argv[2] == "get" and argv[3] == "item")
        assert(argv[#argv] == "id-1" and argv[#argv - 1] == "--")
        return '{"id":"id-1","name":"GitHub","login":{"username":"alice","password":"topsecret"}}'
    end,
}
local msg_pw = plugin.copy_password("id-1", get_api, env)
assert(copied == "topsecret" and msg_pw == "Copied password for GitHub" and not msg_pw:find("topsecret", 1, true))
local msg_u = plugin.copy_username("id-1", get_api, env)
assert(copied == "alice" and msg_u == "Copied username for GitHub")

assert(not pcall(plugin.copy_password, "-bad", get_api, env))

-- Session file is read into BW_SESSION via sh, never passed on argv as --session.
local tmp = assert(io.popen("mktemp -d", "r")):read("l")
assert(os.execute("mkdir -p -m 700 '" .. tmp .. "/raymarch'"))
local sf = assert(io.open(tmp .. "/raymarch/bw-session", "w"))
sf:write("super-secret-session-tok\n")
sf:close()
local seen_argv
local sf_api = {
    has_exec = function(n) return n == "bw" end,
    exec = function(argv)
        seen_argv = argv
        return '{"status":"locked"}'
    end,
}
plugin.list("", sf_api, { XDG_CONFIG_HOME = tmp, HOME = tmp })
assert(seen_argv and seen_argv[1] == "sh" and seen_argv[2] == "-c")
for _, a in ipairs(seen_argv) do
    assert(a ~= "--session" and not a:find("super-secret-session-tok", 1, true))
end
assert(os.execute("rm -rf '" .. tmp .. "'"))

-- Runner syntax check.
assert(os.execute("RAYMARCH_LUA_FILE='plugins/bitwarden/init.lua' RAYMARCH_COMMAND_ID='plugin:bitwarden:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/bitwarden/init.lua"))

print("bitwarden_test.lua: ok")
