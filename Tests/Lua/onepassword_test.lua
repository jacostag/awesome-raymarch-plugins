-- Lua 5.4 tests for plugins/onepassword/init.lua.
local plugin = assert(dofile("plugins/onepassword/init.lua"))
local internal = plugin._internal

-- ID validation.
assert(internal.valid_id("abc123XYZ_-"))
assert(not internal.valid_id(""))
assert(not internal.valid_id("-help"))
assert(not internal.valid_id("id;whoami"))
assert(not internal.valid_id("a b"))

-- Missing op CLI.
local missing = plugin.list("", {
    has_exec = function() return false end,
    exec = function() error("should not exec") end,
})
assert(#missing == 1 and missing[1].title:find("not found", 1, true))

-- Locked / unauthenticated offers terminal signin action.
local locked = plugin.list("", {
    has_exec = function(name) return name == "op" end,
    exec = function() return nil, "not signed in" end,
})
assert(#locked == 1 and locked[1].actions[1].command == "plugin:onepassword:open_signin")

-- Item list parsing, filtering, sorting, and no leaked secrets.
local sample_list = [[
[
  {"id":"id2","title":"Zebra","category":"LOGIN","vault":{"name":"Personal"},"additional_information":"me@z.io"},
  {"id":"id1","title":"GitHub","category":"LOGIN","vault":{"name":"Work"},"additional_information":"dev"},
  {"id":"-bad","title":"Evil","category":"LOGIN"}
]
]]
local rows = plugin.list("", {
    has_exec = function(name) return name == "op" end,
    exec = function() return sample_list end,
})
assert(#rows == 2 and rows[1].title == "GitHub" and rows[2].title == "Zebra")
assert(rows[1].actions[1].command == "plugin:onepassword:copy_password" and rows[1].actions[1].query == "id1")
assert(rows[1].actions[2].command == "plugin:onepassword:copy_username" and rows[1].actions[2].query == "id1")
assert(not rows[1].actions[1].copy and not rows[1].actions[2].copy)

local filtered = plugin.list("work", {
    has_exec = function(name) return name == "op" end,
    exec = function() return sample_list end,
})
assert(#filtered == 1 and filtered[1].title == "GitHub")

-- Lazy secret copy writes to clipboard and never returns the secret.
local copied = nil
local sample_item = [[
{
  "id": "id1",
  "title": "GitHub",
  "fields": [
    {"id": "u", "label": "email", "purpose": "USERNAME", "value": "alice@example.com"},
    {"id": "p", "label": "secret", "purpose": "PASSWORD", "value": "s3cr3t!"}
  ]
}
]]
local stub_api = {
    has_exec = function(name) return name == "op" end,
    clipboard = { write = function(v) copied = v; return true end },
    exec = function(argv)
        assert(argv[1] == "op" and argv[2] == "item" and argv[3] == "get" and argv[#argv] == "id1")
        assert(argv[#argv - 1] == "--")
        return sample_item
    end,
}
local msg_pw = plugin.copy_password("id1", stub_api)
assert(copied == "s3cr3t!" and msg_pw == "Copied password for GitHub" and not msg_pw:find("s3cr3t!", 1, true))
local msg_u = plugin.copy_username("id1", stub_api)
assert(copied == "alice@example.com" and msg_u == "Copied username for GitHub")

-- Rejects invalid IDs.
assert(not pcall(plugin.copy_password, "-bad", stub_api))
assert(not pcall(plugin.copy_username, "id;rm", stub_api))

-- Runner syntax check.
assert(os.execute("RAYMARCH_LUA_FILE='plugins/onepassword/init.lua' RAYMARCH_COMMAND_ID='plugin:onepassword:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/onepassword/init.lua"))

print("onepassword_test.lua: ok")
