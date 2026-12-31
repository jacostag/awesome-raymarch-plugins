-- Lua 5.4 tests for plugins/docker/init.lua.
local plugin = assert(dofile("plugins/docker/init.lua"))
local internal = plugin._internal

assert(internal.valid_container_id("a1b2c3d4e5f6"))
assert(not internal.valid_container_id(""))
assert(not internal.valid_container_id("-f"))
assert(not internal.valid_container_id("abc;id"))

local sample = "abc123\tweb\tnginx:latest\tUp 2 hours\trunning\ndef456\tdb\tpostgres:16\tExited (0)\texited\n"
local parsed = internal.parse_ps(sample)
assert(#parsed == 2 and parsed[1].name == "web" and parsed[1].state == "running" and parsed[2].state == "exited")

local api = {
    os = "linux",
    has_exec = function(n) return n == "podman" end,
    exec = function(argv)
        if argv[2] == "ps" then return sample end
        return ""
    end,
}
assert(internal.find_runtime(api) == "podman")

local rows = plugin.list("", api)
assert(#rows == 2)
assert(rows[1].actions[1].command == "plugin:docker:stop")
assert(rows[1].actions[2].command == "plugin:docker:restart")
assert(rows[2].actions[1].command == "plugin:docker:start")

assert(plugin.stop("abc123", api) == "Stopped abc123")
assert(not pcall(plugin.stop, "-bad", api))

assert(os.execute("RAYMARCH_LUA_FILE='plugins/docker/init.lua' RAYMARCH_COMMAND_ID='plugin:docker:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/docker/init.lua"))
print("docker_test.lua: ok")
