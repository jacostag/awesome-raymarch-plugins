--[[raymarch
name = "Run"
description = "Run a shell command in the background or inside a terminal emulator"
symbol = "terminal"

[commands.run]
name = "Run: Command"
description = "Choose whether to run a command in a terminal or in the background"
argument = "Command"
output = "items"

[commands.recent]
name = "Run: Recent Commands"
description = "Re-run a recently executed command in a terminal or background"
output = "items"

[commands.terminal]
name = "Run: Command in Terminal"
description = "Run a command in a visible terminal window and wait for Enter"
argument = "Command"
output = "hide"
confirm = true

[commands.exec]
name = "Run: Command in Background"
description = "Run a command with timeout and show sanitized output"
argument = "Command"
output = "notify"
confirm = true
]]

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function has_exec(name, api)
    if api and api.has_exec then return api.has_exec(name) end
    return api.exec({"sh", "-c", 'command -v -- "$1" >/dev/null 2>&1', "_", name}) ~= nil
end

local function env_get(env, key)
    if env then return env[key] end
    return os.getenv(key)
end

local function is_macos(api)
    if api and api.os then return api.os == "macos" end
    return trim(api.exec({"uname", "-s"})) == "Darwin"
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

-- Reject control bytes (incl. ESC/CR/LF/NUL), C1 controls, and BiDi/zero-width Unicode
-- to block ANSI paste-jacking and Trojan Source visual spoofing.
local function has_unsafe_chars(s)
    if s:find("[%c]") then return true end
    local ok = pcall(function()
        for _, cp in utf8.codes(s) do
            if (cp >= 0x80 and cp <= 0x9F)
                or (cp >= 0x200B and cp <= 0x200F)
                or (cp >= 0x202A and cp <= 0x202E)
                or (cp >= 0x2066 and cp <= 0x2069)
                or cp == 0xFEFF then
                error("unsafe")
            end
        end
    end)
    return not ok
end

local function validate_command(raw)
    local cmd = trim(raw)
    if cmd == "" then return nil, "Enter a command" end
    if has_unsafe_chars(cmd) then
        return nil, "Rejected unsafe control or BiDi characters in command"
    end
    return cmd
end

-- Strip ANSI CSI/OSC escape sequences and remaining control chars from command output.
local function sanitize_output(s, max_len)
    if not s or s == "" then return "" end
    s = s:gsub("\27%].-\7", "")
    s = s:gsub("\27%].-\27\\", "")
    s = s:gsub("\27%[[0-9;?]*[ -/]*[@-~]", "")
    s = s:gsub("[\0-\8\11\12\14-\31\127]", "")
    s = trim(s)
    local limit = max_len or 500
    if #s > limit then s = s:sub(1, limit) .. "…" end
    return s
end

local MAX_HISTORY = 30

local function history_path(env)
    local base = env_get(env, "XDG_STATE_HOME")
    if not base or base == "" then
        local home = env_get(env, "HOME") or ""
        if home == "" then return nil end
        base = home .. "/.local/state"
    end
    return base .. "/raymarch/run-history"
end

local function read_history(env)
    local path = history_path(env)
    if not path then return {} end
    local f = io.open(path, "r")
    if not f then return {} end
    local items, seen = {}, {}
    for line in f:lines() do
        local cmd = validate_command(line)
        if cmd and not seen[cmd] then
            seen[cmd] = true
            items[#items + 1] = cmd
            if #items >= MAX_HISTORY then break end
        end
    end
    f:close()
    return items
end

local function save_history(cmd, env)
    local path = history_path(env)
    if not path then return end
    local dir = path:match("^(.*)/[^/]+$")
    if dir and dir ~= "" then
        os.execute("mkdir -p -m 700 -- " .. shell_quote(dir))
    end
    local items = { cmd }
    for _, existing in ipairs(read_history(env)) do
        if existing ~= cmd then
            items[#items + 1] = existing
            if #items >= MAX_HISTORY then break end
        end
    end
    local tmp = path .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then return end
    for _, line in ipairs(items) do f:write(line, "\n") end
    f:close()
    os.execute("chmod 600 -- " .. shell_quote(tmp))
    os.rename(tmp, path)
end

-- Wrap command via positional argument ($1) so user input is never interpolated into shell syntax.
local HOLD_SCRIPT = 's="${SHELL:-/bin/sh}"; [ -x "$s" ] || s=/bin/sh; "$s" -c -- "$1"; rc=$?; printf "\\n[exit %d] Press Enter to close... " "$rc"; read -r _'
-- Cap combined stdout/stderr bytes inside the shell while preserving the command's real exit code.
local EXEC_SCRIPT_TIMEOUT = 'f=$(mktemp) || exit 1; trap \'rm -f -- "$f"\' EXIT; (timeout 10s sh -c -- "$1" </dev/null 2>&1; printf "%s" "$?" >"$f") | head -c 8192; rc=$(cat "$f"); exit "${rc:-1}"'
local EXEC_SCRIPT_PLAIN   = 'f=$(mktemp) || exit 1; trap \'rm -f -- "$f"\' EXIT; (sh -c -- "$1" </dev/null 2>&1; printf "%s" "$?" >"$f") | head -c 8192; rc=$(cat "$f"); exit "${rc:-1}"'

local function custom_terminal_argv(cmd_argv, api, env)
    local custom = trim(env_get(env, "TERMINAL"))
    if custom == "" or custom:match("^%-") or not custom:match("^[A-Za-z0-9_./%-]+$") then
        return nil
    end
    if not has_exec(custom, api) then return nil end
    local base = custom:match("([^/]+)$") or custom
    local argv = { custom }
    if base == "wezterm" then
        argv[#argv + 1] = "start"
        argv[#argv + 1] = "--"
    elseif base ~= "kitty" then
        argv[#argv + 1] = "-e"
    end
    for _, a in ipairs(cmd_argv) do argv[#argv + 1] = a end
    return argv
end

local function terminal_argv(cmd, api, env)
    if is_macos(api) then
        return {"osascript", "-e", 'on run argv\ntell application "Terminal" to do script (item 1 of argv)\nend run', "--", cmd}
    end
    local inner = {"sh", "-c", HOLD_SCRIPT, "_", cmd}
    local custom = custom_terminal_argv(inner, api, env)
    if custom then return custom end
    local terms = {
        { "konsole",   {"konsole", "-e", table.unpack(inner)} },
        { "kitty",     {"kitty", table.unpack(inner)} },
        { "alacritty", {"alacritty", "-e", table.unpack(inner)} },
        { "wezterm",   {"wezterm", "start", "--", table.unpack(inner)} },
        { "ghostty",   {"ghostty", "-e", table.unpack(inner)} },
        { "xterm",     {"xterm", "-e", table.unpack(inner)} },
    }
    for _, t in ipairs(terms) do
        if has_exec(t[1], api) then return t[2] end
    end
    return nil, "No terminal emulator found"
end

local function recent_items(query, _, env)
    local q = trim(query):lower()
    local items = read_history(env)
    if #items == 0 then
        return { { title = "No recent commands", detail = "Run a command with Run: Command to build history", symbol = "terminal" } }
    end
    local rows = {}
    for _, cmd in ipairs(items) do
        if q == "" or cmd:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = cmd,
                detail = "Recent command (Enter opens in terminal; Actions for background)",
                symbol = "terminal",
                actions = {
                    { title = "Run in Terminal", command = "plugin:run:terminal", query = cmd },
                    { title = "Run in Background", command = "plugin:run:exec", query = cmd },
                    { title = "Copy Command", copy = cmd },
                },
            }
        end
    end
    return rows
end

local function run_items(query)
    local cmd, err = validate_command(query)
    if not cmd then
        return { { title = "Invalid command", detail = err, symbol = "terminal" } }
    end
    return {
        {
            title = "Run in Terminal: " .. cmd,
            detail = "Opens a visible terminal window and waits for Enter on exit",
            symbol = "terminal",
            actions = {
                { title = "Run in Terminal", command = "plugin:run:terminal", query = cmd },
                { title = "Copy Command", copy = cmd },
            },
        },
        {
            title = "Run in Background: " .. cmd,
            detail = "Runs with a 10s timeout and shows sanitized output",
            symbol = "bolt",
            actions = {
                { title = "Run in Background", command = "plugin:run:exec", query = cmd },
                { title = "Copy Command", copy = cmd },
            },
        },
    }
end

local function run_terminal(query, api, env)
    local cmd, err = validate_command(query)
    assert(cmd, err)
    local argv, terr = terminal_argv(cmd, api, env)
    assert(argv, terr)
    local parts = {}
    for i, a in ipairs(argv) do parts[i] = shell_quote(a) end
    local has_setsid = has_exec("setsid", api)
    local launch = has_setsid
        and ("setsid -f " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1")
        or ("nohup " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1 &")
    assert(os.execute(launch), "Failed to launch terminal")
    save_history(cmd, env)
    return ""
end

local function run_exec(query, api, env)
    local cmd, err = validate_command(query)
    assert(cmd, err)
    local script = has_exec("timeout", api) and EXEC_SCRIPT_TIMEOUT or EXEC_SCRIPT_PLAIN
    local out, exec_err, partial = api.exec({"sh", "-c", script, "_", cmd})
    save_history(cmd, env)
    if out == nil then
        local clean = sanitize_output(partial, 500)
        local err_s = tostring(exec_err or "failed")
        if err_s:match("141$") and clean ~= "" then
            return clean .. " [truncated]"
        end
        if clean ~= "" then
            return "[" .. err_s .. "] " .. clean
        end
        return "Command failed (" .. err_s .. "): " .. cmd
    end
    local clean = sanitize_output(out, 500)
    if clean == "" then return "Done: " .. cmd end
    return clean
end

return {
    run = run_items,
    recent = recent_items,
    terminal = run_terminal,
    exec = run_exec,
    _internal = {
        validate_command = validate_command,
        sanitize_output = sanitize_output,
        terminal_argv = terminal_argv,
        has_unsafe_chars = has_unsafe_chars,
        history_path = history_path,
        read_history = read_history,
        save_history = save_history,
    },
}
