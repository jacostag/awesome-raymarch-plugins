--[[raymarch
name = "Git Repos"
description = "Search local git repositories and open in terminal, editor, or file manager"
symbol = "chevron.left.forwardslash.chevron.right"

[commands.list]
name = "Repos: Search"
description = "List local git repositories with branch and dirty status"
output = "items"

[commands.open_terminal]
name = "Repos: Open in Terminal"
output = "hide"
hidden = true

[commands.open_editor]
name = "Repos: Open in Editor"
output = "hide"
hidden = true

[commands.open_dir]
name = "Repos: Open Folder"
output = "hide"
hidden = true
]]

local MAX_ITEMS = 60
local TUI_EDITORS = { nvim = true, vim = true, vi = true, nano = true, hx = true, helix = true, emacs = true }

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function env_get(env, key)
    if env then return env[key] end
    return os.getenv(key)
end

local function has_exec(name, api)
    if api and api.has_exec then return api.has_exec(name) end
    return api.exec({"sh", "-c", 'command -v -- "$1" >/dev/null 2>&1', "_", name}) ~= nil
end

local function is_macos(api)
    if api and api.os then return api.os == "macos" end
    return trim(api.exec({"uname", "-s"})) == "Darwin"
end

local function valid_dir(path)
    return type(path) == "string" and path ~= "" and path:sub(1, 1) == "/" and not path:find("[%c]")
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function expand_home(path, env)
    local home = env_get(env, "HOME") or ""
    if path:sub(1, 2) == "~/" and home ~= "" then return home .. path:sub(2) end
    return path
end

local function repo_roots(env)
    local dirs = {}
    local from_env = env_get(env, "RAYMARCH_REPO_DIRS")
    if from_env and from_env ~= "" then
        for d in from_env:gmatch("[^:]+") do
            local t = expand_home(trim(d), env)
            if t ~= "" then dirs[#dirs + 1] = t end
        end
        if #dirs > 0 then return dirs end
    end
    local home = env_get(env, "HOME") or ""
    local xdg = env_get(env, "XDG_CONFIG_HOME")
    if not xdg or xdg == "" then xdg = home .. "/.config" end
    local conf = io.open(xdg .. "/raymarch/repos.conf", "r")
    if conf then
        for line in conf:lines() do
            local t = expand_home(trim(line), env)
            if t ~= "" and not t:match("^#") then dirs[#dirs + 1] = t end
        end
        conf:close()
        if #dirs > 0 then return dirs end
    end
    if home ~= "" then
        for _, sub in ipairs({"git", "Projects", "Code", "src", "antigravity"}) do
            dirs[#dirs + 1] = home .. "/" .. sub
        end
    end
    return dirs
end

local function launch_detached(argv, api)
    local parts = {}
    for i, a in ipairs(argv) do parts[i] = shell_quote(a) end
    local cmd = has_exec("setsid", api)
        and ("setsid -f " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1")
        or ("nohup " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1 &")
    assert(os.execute(cmd), "Failed to launch " .. argv[1])
end

local function terminal_argv(dir, api, env)
    if is_macos(api) then return {"open", "-a", "Terminal", "--", dir} end
    local custom = trim(env_get(env, "TERMINAL"))
    if custom ~= "" and custom:match("^[A-Za-z0-9_./%-]+$") and has_exec(custom, api) then
        return {"sh", "-c", 'cd -- "$1" && exec "$2"', "_", dir, custom}
    end
    local specs = {
        { "konsole",   {"konsole", "--workdir", dir} },
        { "alacritty", {"alacritty", "--working-directory", dir} },
        { "kitty",     {"kitty", "--directory", dir} },
        { "wezterm",   {"wezterm", "start", "--cwd", dir} },
        { "ghostty",   {"ghostty", "--working-directory=" .. dir} },
        { "xterm",     {"xterm", "-e", "sh", "-c", 'cd -- "$1" && exec "${SHELL:-/bin/sh}"', "_", dir} },
    }
    for _, s in ipairs(specs) do
        if has_exec(s[1], api) then return s[2] end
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
                return nil, "No terminal emulator found for " .. ed
            end
            return {ed, "--", dir}
        end
    end
    return nil, "No editor found"
end

local function scan_repos(api, env)
    local roots = repo_roots(env)
    local argv = {
        "sh", "-c",
        'for d in "$@"; do [ -d "$d" ] && find "$d" -maxdepth 3 \\( -name node_modules -o -name .cache \\) -prune -o -name .git -print; done; true',
        "_",
    }
    for _, d in ipairs(roots) do argv[#argv + 1] = d end
    local raw = api.exec(argv) or ""
    local repos, seen = {}, {}
    for line in raw:gmatch("[^\r\n]+") do
        local dir = line:gsub("/%.git$", "")
        if valid_dir(dir) and not seen[dir] then
            seen[dir] = true
            repos[#repos + 1] = dir
        end
    end
    table.sort(repos, function(a, b)
        local ba = (a:match("([^/]+)$") or a):lower()
        local bb = (b:match("([^/]+)$") or b):lower()
        if ba ~= bb then return ba < bb end
        return a < b
    end)
    return repos
end

local function git_detail(dir, api)
    if not has_exec("git", api) then return dir end
    local branch = trim(api.exec({"git", "-C", dir, "rev-parse", "--abbrev-ref", "HEAD"}))
    if branch == "" then return dir end
    local dirty = trim(api.exec({"git", "-C", dir, "status", "--porcelain"})) ~= ""
    return branch .. (dirty and " *dirty" or "") .. " · " .. dir
end

local function list_repos(query, api, env)
    local q = trim(query):lower()
    local rows = {}
    for _, dir in ipairs(scan_repos(api, env)) do
        local name = dir:match("([^/]+)$") or dir
        if q == "" or name:lower():find(q, 1, true) or dir:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = name,
                detail = git_detail(dir, api),
                symbol = "chevron.left.forwardslash.chevron.right",
                actions = {
                    { title = "Open in Terminal", command = "plugin:repos:open_terminal", query = dir },
                    { title = "Open in Editor", command = "plugin:repos:open_editor", query = dir },
                    { title = "Open Folder", command = "plugin:repos:open_dir", query = dir },
                    { title = "Copy Path", copy = dir },
                },
            }
            if #rows >= MAX_ITEMS then break end
        end
    end
    return rows
end

local function assert_dir(query, api)
    local dir = trim(query)
    assert(valid_dir(dir), "Invalid repository path")
    assert(api.exec({"test", "-d", "--", dir}) ~= nil, "Repository directory not found: " .. dir)
    return dir
end

return {
    list = list_repos,
    open_terminal = function(q, api, env)
        local dir = assert_dir(q, api)
        local argv, err = terminal_argv(dir, api, env)
        assert(argv, err)
        launch_detached(argv, api)
        return ""
    end,
    open_editor = function(q, api, env)
        local dir = assert_dir(q, api)
        local argv, err = editor_argv(dir, api, env)
        assert(argv, err)
        launch_detached(argv, api)
        return ""
    end,
    open_dir = function(q, api)
        local dir = assert_dir(q, api)
        launch_detached({is_macos(api) and "open" or "xdg-open", "--", dir}, api)
        return ""
    end,
    _internal = {
        valid_dir = valid_dir,
        repo_roots = repo_roots,
        scan_repos = scan_repos,
        git_detail = git_detail,
        terminal_argv = terminal_argv,
        editor_argv = editor_argv,
    },
}
