-- Lua 5.4 tests for plugins/ssh/init.lua.
local function same_argv(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local plugin = assert(dofile("plugins/ssh/init.lua"))
local internal = plugin._internal

assert(internal.valid_host("prod-1.example.com"))
assert(internal.valid_host("user@10.0.0.1"))
assert(not internal.valid_host("-oProxyCommand=id"))
assert(not internal.valid_host("host;rm"))
assert(not internal.valid_host(""))

local cfg = [[
Host *
  ServerAliveInterval 60

Host web api-prod
  HostName 192.168.1.10
  User deploy

Host *.internal
  User root
]]
local parsed = internal.parse_ssh_config(cfg)
assert(#parsed == 2 and parsed[1].host == "web" and parsed[1].user == "deploy" and parsed[1].hostname == "192.168.1.10")
assert(parsed[2].host == "api-prod")

local kh = [[
|1|abc|def ssh-ed25519 AAAA
[git.example.com]:2222,10.0.0.5 ssh-rsa BBBB
# comment
box.local ssh-ed25519 CCCC
]]
local k_parsed = internal.parse_known_hosts(kh)
assert(#k_parsed == 3 and k_parsed[1].host == "git.example.com" and k_parsed[2].host == "10.0.0.5" and k_parsed[3].host == "box.local")

-- Temp HOME end-to-end.
local tmp = assert(io.popen("mktemp -d", "r")):read("l")
assert(os.execute("mkdir -p '" .. tmp .. "/.ssh'"))
local f = assert(io.open(tmp .. "/.ssh/config", "w"))
f:write(cfg); f:close()
local rows = plugin.list("api", { os = "linux", has_exec = function() return true end, exec = function() return "" end }, { HOME = tmp })
assert(#rows == 1 and rows[1].title == "api-prod" and rows[1].actions[2].copy == "ssh api-prod")
assert(os.execute("rm -rf '" .. tmp .. "'"))

-- Terminal command builders.
assert(same_argv(internal.connect_argv("web", { os = "linux", has_exec = function(n) return n == "kitty" end, exec = function() return "" end }),
    {"kitty", "ssh", "--", "web"}))
assert(same_argv(internal.connect_argv("web", { os = "linux", has_exec = function() return true end, exec = function() return "" end }, { TERMINAL = "foot" }),
    {"foot", "-e", "ssh", "--", "web"}))
assert(internal.connect_argv("web", { os = "macos", has_exec = function() return false end, exec = function() return "" end })[1] == "osascript")
assert(not pcall(plugin.connect, "-bad", { os = "linux", has_exec = function() return true end, exec = function() return "" end }))

assert(os.execute("RAYMARCH_LUA_FILE='plugins/ssh/init.lua' RAYMARCH_COMMAND_ID='plugin:ssh:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/ssh/init.lua"))
print("ssh_test.lua: ok")
