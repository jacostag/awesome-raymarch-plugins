--[[raymarch
name = "SSH"
description = "Connect to SSH hosts from ~/.ssh/config and known_hosts"
symbol = "terminal"

[commands.list]
name = "SSH: Hosts"
description = "Search SSH hosts and open in a terminal"
output = "items"

[commands.connect]
name = "SSH: Connect"
output = "hide"
hidden = true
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

local function valid_host(h)
    return type(h) == "string"
        and h ~= ""
        and not h:match("^%-")
        and h:match("^[A-Za-z0-9_.@:%-]+$") ~= nil
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function parse_ssh_config(text)
    local hosts, seen = {}, {}
    local cur = nil
    for line in (text or ""):gmatch("[^\r\n]+") do
        local stripped = trim(line:gsub("#.*$", ""))
        local kw, rest = stripped:match("^(%S+)%s+(.+)$")
        if kw then
            local k = kw:lower()
            if k == "host" then
                cur = {}
                for tok in rest:gmatch("%S+") do
                    if not tok:find("[*?!]") and valid_host(tok) and not seen[tok] then
                        seen[tok] = true
                        local entry = { host = tok, source = "config" }
                        hosts[#hosts + 1] = entry
                        cur[#cur + 1] = entry
                    end
                end
            elseif cur and #cur > 0 then
                if k == "hostname" then
                    for _, e in ipairs(cur) do e.hostname = trim(rest) end
                elseif k == "user" then
                    for _, e in ipairs(cur) do e.user = trim(rest) end
                end
            end
        end
    end
    return hosts
end

local function parse_known_hosts(text)
    local hosts, seen = {}, {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        local stripped = trim(line)
        if stripped ~= "" and not stripped:match("^#") and not stripped:match("^@") then
            local first = stripped:match("^(%S+)")
            if first and not first:match("^|") then
                for h in first:gmatch("[^,]+") do
                    local bracket = h:match("^%[([^%]]+)%]:%d+$")
                    local host = bracket or h
                    if valid_host(host) and not seen[host] then
                        seen[host] = true
                        hosts[#hosts + 1] = { host = host, source = "known_hosts" }
                    end
                end
            end
        end
    end
    return hosts
end

local function read_file(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local raw = f:read("a")
    f:close()
    return raw
end

local function list_hosts(query, api, env)
    local home = env_get(env, "HOME") or ""
    local q = trim(query):lower()
    local merged, seen = {}, {}
    local function add(list)
        for _, h in ipairs(list) do
            if not seen[h.host] then
                seen[h.host] = true
                merged[#merged + 1] = h
            end
        end
    end
    if home ~= "" then
        add(parse_ssh_config(read_file(home .. "/.ssh/config")))
        add(parse_known_hosts(read_file(home .. "/.ssh/known_hosts")))
    end
    local rows = {}
    for _, h in ipairs(merged) do
        local detail = h.source
        if h.user and h.hostname then
            detail = h.user .. "@" .. h.hostname .. " · " .. h.source
        elseif h.hostname then
            detail = h.hostname .. " · " .. h.source
        end
        if q == "" or h.host:lower():find(q, 1, true) or detail:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = h.host,
                detail = detail,
                symbol = "terminal",
                actions = {
                    { title = "Connect", command = "plugin:ssh:connect", query = h.host },
                    { title = "Copy Command", copy = "ssh " .. h.host },
                },
            }
        end
    end
    return rows
end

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

local function connect_argv(host, api, env)
    local ssh_cmd = "ssh -- " .. shell_quote(host)
    if is_macos(api) then
        return {"osascript", "-e", 'on run argv\ntell application "Terminal" to do script (item 1 of argv)\nend run', "--", ssh_cmd}
    end
    local custom = custom_terminal_argv({"ssh", "--", host}, api, env)
    if custom then return custom end
    local terms = {
        { "konsole",   {"konsole", "-e", "ssh", "--", host} },
        { "alacritty", {"alacritty", "-e", "ssh", "--", host} },
        { "kitty",     {"kitty", "ssh", "--", host} },
        { "wezterm",   {"wezterm", "start", "--", "ssh", "--", host} },
        { "ghostty",   {"ghostty", "-e", "ssh", "--", host} },
        { "xterm",     {"xterm", "-e", "ssh", "--", host} },
    }
    for _, t in ipairs(terms) do
        if has_exec(t[1], api) then return t[2] end
    end
    return nil, "No terminal emulator found"
end

local function connect(query, api, env)
    local host = trim(query)
    assert(valid_host(host), "Invalid SSH host")
    local argv, err = connect_argv(host, api, env)
    assert(argv, err)
    local parts = {}
    for i, a in ipairs(argv) do parts[i] = shell_quote(a) end
    local has_setsid = has_exec("setsid", api)
    local cmd = has_setsid
        and ("setsid -f " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1")
        or ("nohup " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1 &")
    assert(os.execute(cmd), "Failed to launch terminal")
    return ""
end

return {
    list = list_hosts,
    connect = connect,
    _internal = {
        valid_host = valid_host,
        parse_ssh_config = parse_ssh_config,
        parse_known_hosts = parse_known_hosts,
        connect_argv = connect_argv,
    },
}
