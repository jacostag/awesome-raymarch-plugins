--[[raymarch
name = "Zoxide"
description = "Navigate to folders from zoxide history (file manager, terminal, copy, editor)"
symbol = "folder"

[commands.list]
name = "Zoxide: Folders"
description = "Search folders tracked by zoxide"
output = "items"

[commands.open_dir]
name = "Zoxide: Open Folder"
output = "hide"
hidden = true

[commands.open_terminal]
name = "Zoxide: Open in Terminal"
output = "hide"
hidden = true

[commands.open_editor]
name = "Zoxide: Open in Editor"
output = "hide"
hidden = true
]]

local MAX_ITEMS = 50
local TUI_EDITORS = { nvim = true, vim = true, vi = true, nano = true, hx = true, helix = true, emacs = true }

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

local function valid_dir_path(path)
    return type(path) == "string"
        and path ~= ""
        and path:sub(1, 1) == "/"
        and not path:find("[%c]")
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function launch_detached(argv, api)
    local parts = {}
    for i, a in ipairs(argv) do parts[i] = shell_quote(a) end
    local has_setsid = has_exec("setsid", api)
    local cmd = has_setsid
        and ("setsid -f " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1")
        or ("nohup " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1 &")
    assert(os.execute(cmd), "Failed to launch " .. argv[1])
end

local function assert_dir(query, api)
    local dir = trim(query)
    assert(valid_dir_path(dir), "Invalid folder path")
    assert(api.exec({"test", "-d", "--", dir}) ~= nil, "Folder does not exist: " .. dir)
    return dir
end

local function query_argv(query)
    local argv = {"zoxide", "query", "-l"}
    local q = trim(query)
    if q ~= "" then
        argv[#argv + 1] = "--"
        for tok in q:gmatch("%S+") do
            if not tok:find("[%c]") then argv[#argv + 1] = tok end
        end
    end
    return argv
end

local function terminal_argv(dir, api, env)
    if is_macos(api) then
        return {"open", "-a", "Terminal", "--", dir}
    end
    local custom = trim(env_get(env, "TERMINAL"))
    if custom ~= "" and custom:match("^[A-Za-z0-9_./%-]+$") and has_exec(custom, api) then
        return {"sh", "-c", 'cd -- "$1" && exec "$2"', "_", dir, custom}
    end
    local specs = {
        { "konsole",   function(d) return {"konsole", "--workdir", d} end },
        { "alacritty", function(d) return {"alacritty", "--working-directory", d} end },
        { "kitty",     function(d) return {"kitty", "--directory", d} end },
        { "wezterm",   function(d) return {"wezterm", "start", "--cwd", d} end },
        { "ghostty",   function(d) return {"ghostty", "--working-directory=" .. d} end },
        { "xterm",     function(d) return {"xterm", "-e", "sh", "-c", 'cd -- "$1" && exec "${SHELL:-/bin/sh}"', "_", d} end },
    }
    for _, s in ipairs(specs) do
        if has_exec(s[1], api) then return s[2](dir) end
    end
    return nil, "No terminal emulator found"
end

local function editor_argv(dir, api, env)
    local candidates = {}
    for _, k in ipairs({"VISUAL", "EDITOR"}) do
        local v = trim(env_get(env, k)):match("^(%S+)")
        if v and v:match("^[A-Za-z0-9_./%-]+$") then candidates[#candidates + 1] = v end
    end
    for _, name in ipairs({"code", "zed", "nvim"}) do candidates[#candidates + 1] = name end

    for _, ed in ipairs(candidates) do
        if has_exec(ed, api) then
            local base = ed:match("([^/]+)$") or ed
            if TUI_EDITORS[base] then
                if is_macos(api) then
                    local script = 'tell application "Terminal" to do script "cd ' .. shell_quote(dir) .. ' && ' .. shell_quote(ed) .. ' ."'
                    return {"osascript", "-e", script}
                end
                local tspecs = {
                    { "konsole",   {"konsole", "--workdir", dir, "-e", ed, "--", dir} },
                    { "alacritty", {"alacritty", "--working-directory", dir, "-e", ed, "--", dir} },
                    { "kitty",     {"kitty", "--directory", dir, ed, "--", dir} },
                    { "wezterm",   {"wezterm", "start", "--cwd", dir, "--", ed, "--", dir} },
                    { "ghostty",   {"ghostty", "--working-directory=" .. dir, "-e", ed, "--", dir} },
                    { "xterm",     {"xterm", "-e", "sh", "-c", 'cd -- "$1" && exec "$2" -- "$1"', "_", dir, ed} },
                }
                for _, s in ipairs(tspecs) do
                    if has_exec(s[1], api) then return s[2] end
                end
                return nil, "Found " .. ed .. " but no terminal emulator to run it"
            end
            return {ed, "--", dir}
        end
    end
    return nil, "No editor found (checked VISUAL, EDITOR, code, zed, nvim)"
end

local function list_folders(query, api)
    if not has_exec("zoxide", api) then
        return { {
            title = "zoxide not found",
            detail = "Install zoxide to browse frequent folders",
            symbol = "folder",
        } }
    end
    local raw = api.exec(query_argv(query)) or ""
    local rows = {}
    for line in raw:gmatch("[^\r\n]+") do
        if valid_dir_path(line) then
            local base = line:match("([^/]+)/?$") or line
            rows[#rows + 1] = {
                title = base,
                detail = line,
                symbol = "folder",
                actions = {
                    { title = "Open Folder", command = "plugin:zoxide:open_dir", query = line },
                    { title = "Open in Terminal", command = "plugin:zoxide:open_terminal", query = line },
                    { title = "Copy Path", copy = line },
                    { title = "Open in Editor", command = "plugin:zoxide:open_editor", query = line },
                },
            }
            if #rows >= MAX_ITEMS then break end
        end
    end
    return rows
end

local function open_dir(query, api)
    local dir = assert_dir(query, api)
    local opener = is_macos(api) and "open" or "xdg-open"
    launch_detached({opener, "--", dir}, api)
    return ""
end

local function open_terminal(query, api, env)
    local dir = assert_dir(query, api)
    local argv, err = terminal_argv(dir, api, env)
    assert(argv, err)
    launch_detached(argv, api)
    return ""
end

local function open_editor(query, api, env)
    local dir = assert_dir(query, api)
    local argv, err = editor_argv(dir, api, env)
    assert(argv, err)
    launch_detached(argv, api)
    return ""
end

return {
    list = list_folders,
    open_dir = open_dir,
    open_terminal = open_terminal,
    open_editor = open_editor,
    _internal = {
        valid_dir_path = valid_dir_path,
        query_argv = query_argv,
        terminal_argv = terminal_argv,
        editor_argv = editor_argv,
    },
}
