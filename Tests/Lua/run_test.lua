local mod = assert(dofile("plugins/run/init.lua"))
local d = mod._internal

-- Validation: reject empty, control bytes, ESC, CR/LF, C1 controls, BiDi/zero-width Unicode.
assert(d.validate_command("echo hello") == "echo hello")
assert(not d.validate_command(""))
assert(not d.validate_command("   "))
assert(not d.validate_command("echo hi\nrm -rf /"))
assert(not d.validate_command("echo hi\rls"))
assert(not d.validate_command("echo \27[31mred\27[0m"))
assert(not d.validate_command("echo \0id"))
assert(not d.validate_command("echo \xC2\x9B31m")) -- C1 CSI U+009B
assert(not d.validate_command("echo \226\128\174abc")) -- BiDi RLO U+202E
assert(not d.validate_command("echo \226\128\139abc")) -- ZWSP U+200B

-- Sanitize output: strip ANSI CSI/OSC and control chars, truncate.
assert(d.sanitize_output("\27[32mok\27[0m\n") == "ok")
assert(d.sanitize_output("\27]52;c;abcd\7done") == "done")
assert(d.sanitize_output(string.rep("a", 600), 10) == "aaaaaaaaaa…")

-- Terminal argv uses positional parameter (never interpolates cmd into shell syntax).
local api = {
    os = "linux",
    has_exec = function(n) return n == "kitty" or n == "timeout" end,
    exec = function() return "\27[33mhi\27[0m\n" end,
}
local argv = d.terminal_argv("echo 'a;b' $(date)", api)
assert(argv[1] == "kitty" and argv[2] == "sh" and argv[3] == "-c")
assert(argv[6] == "echo 'a;b' $(date)")
assert(not argv[4]:find("echo", 1, true))

-- macOS AppleScript passes command via argv instead of string interpolation.
local mac_api = { os = "macos", has_exec = function() return false end, exec = function() return "" end }
local mac_argv = d.terminal_argv('echo "hi"', mac_api)
assert(mac_argv[1] == "osascript" and mac_argv[3]:find("on run argv", 1, true))
assert(mac_argv[4] == "--" and mac_argv[5] == 'echo "hi"')

-- $TERMINAL override & validation.
local all_api = { os = "linux", has_exec = function() return true end, exec = function() return "" end }
local t_foot = d.terminal_argv("ls", all_api, { TERMINAL = "foot" })
assert(t_foot[1] == "foot" and t_foot[2] == "-e" and t_foot[3] == "sh")
local t_kitty = d.terminal_argv("ls", all_api, { TERMINAL = "/usr/bin/kitty" })
assert(t_kitty[1] == "/usr/bin/kitty" and t_kitty[2] == "sh")
local t_wez = d.terminal_argv("ls", all_api, { TERMINAL = "wezterm" })
assert(t_wez[1] == "wezterm" and t_wez[2] == "start" and t_wez[3] == "--")
local t_bad = d.terminal_argv("ls", api, { TERMINAL = "-bad" })
assert(t_bad[1] == "kitty")
local t_bad2 = d.terminal_argv("ls", api, { TERMINAL = "foo;id" })
assert(t_bad2[1] == "kitty")

-- Menu rows & background exec sanitization.
local tmp = assert(io.popen("mktemp -d", "r")):read("l")
local env = { XDG_STATE_HOME = tmp }

local rows = mod.run("ls -la", api)
assert(#rows == 2 and rows[1].actions[1].command == "plugin:run:terminal")
assert(rows[2].actions[1].command == "plugin:run:exec")
assert(mod.exec("echo hi", api, env) == "hi")

-- Preserve stderr on non-zero exit & handle SIGPIPE truncation (exit 141).
local fail_api = {
    os = "linux",
    has_exec = function() return true end,
    exec = function() return nil, "exit 1", "\27[31mnot found\27[0m" end,
}
assert(mod.exec("ls /nope", fail_api, env) == "[exit 1] not found")

local pipe_api = {
    os = "linux",
    has_exec = function() return true end,
    exec = function() return nil, "exit 141", "y\ny\n" end,
}
assert(mod.exec("yes", pipe_api, env) == "y\ny [truncated]")

-- History: most recent first, deduplicated, capped at 30.
for i = 1, 35 do d.save_history("cmd " .. i, env) end
d.save_history("cmd 10", env)
local hist = d.read_history(env)
assert(#hist == 30 and hist[1] == "cmd 10" and hist[2] == "cmd 35")
local recent_rows = mod.recent("cmd 10", api, env)
assert(#recent_rows == 1 and recent_rows[1].title == "cmd 10")
assert(os.execute("rm -rf '" .. tmp .. "'"))

-- Bad input rejected.
assert(not pcall(mod.terminal, "echo \27]0;x\7", api))
assert(not pcall(mod.exec, "bad\ncmd", api))

print("run_test passed")
