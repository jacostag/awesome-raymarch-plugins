--[[raymarch
name = "Containers"
description = "Manage Docker or Podman containers (start, stop, restart, logs)"
symbol = "shippingbox"

[commands.list]
name = "Containers: List"
description = "List Docker/Podman containers and control them"
output = "items"

[commands.start]
name = "Containers: Start"
output = "notify"
hidden = true

[commands.stop]
name = "Containers: Stop"
output = "notify"
confirm = true
hidden = true

[commands.restart]
name = "Containers: Restart"
output = "notify"
hidden = true

[commands.logs]
name = "Containers: View Logs"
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

local function valid_container_id(id)
    return type(id) == "string" and id ~= "" and id:match("^[A-Za-z0-9]+$") ~= nil
end

local function find_runtime(api)
    if has_exec("docker", api) then return "docker" end
    if has_exec("podman", api) then return "podman" end
    return nil
end

local function parse_ps(raw)
    local out = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local id, name, image, status, state = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t?(.*)$")
        if id and valid_container_id(id) then
            out[#out + 1] = {
                id = id,
                name = (name and name ~= "") and name or id,
                image = image or "",
                status = status or "",
                state = (state and state ~= "") and state:lower() or "",
            }
        end
    end
    return out
end

local function list_containers(query, api)
    local rt = find_runtime(api)
    if not rt then
        return { {
            title = "No container runtime found",
            detail = "Install docker or podman",
            symbol = "shippingbox",
        } }
    end
    local raw, err = api.exec({rt, "ps", "-a", "--format", "{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.State}}"})
    if not raw then
        return { {
            title = rt .. " is not reachable",
            detail = trim(err or "Start the daemon or check permissions"),
            symbol = "shippingbox",
        } }
    end
    local q = trim(query):lower()
    local rows = {}
    for _, c in ipairs(parse_ps(raw)) do
        local detail = table.concat({ c.state ~= "" and c.state or "unknown", c.image, c.status }, " · ")
        if q == "" or c.name:lower():find(q, 1, true) or detail:lower():find(q, 1, true) or c.id:lower():find(q, 1, true) then
            local actions = {}
            if c.state == "running" then
                actions[#actions + 1] = { title = "Stop", command = "plugin:docker:stop", query = c.id }
                actions[#actions + 1] = { title = "Restart", command = "plugin:docker:restart", query = c.id }
            else
                actions[#actions + 1] = { title = "Start", command = "plugin:docker:start", query = c.id }
            end
            actions[#actions + 1] = { title = "View Logs", command = "plugin:docker:logs", query = c.id }
            actions[#actions + 1] = { title = "Copy ID", copy = c.id }
            rows[#rows + 1] = {
                title = (c.state == "running" and "● " or "") .. c.name,
                detail = detail,
                symbol = "shippingbox",
                actions = actions,
            }
        end
    end
    return rows
end

local function run_cmd(action, query, api, label)
    local id = trim(query)
    assert(valid_container_id(id), "Invalid container ID")
    local rt = assert(find_runtime(api), "No container runtime found")
    local out, err = api.exec({rt, action, "--", id})
    assert(out ~= nil, err or ("Failed to " .. action .. " " .. id))
    return label .. " " .. id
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

local function view_logs(query, api, env)
    local id = trim(query)
    assert(valid_container_id(id), "Invalid container ID")
    local rt = assert(find_runtime(api), "No container runtime found")
    if is_macos(api) then
        assert(api.exec({"osascript", "-e", 'on run argv\ntell application "Terminal" to do script (item 1 of argv)\nend run', "--", rt .. " logs -f --tail 100 -- " .. id}), "Failed to open Terminal")
        return ""
    end
    local inner = {rt, "logs", "-f", "--tail", "100", "--", id}
    local custom = custom_terminal_argv(inner, api, env)
    if custom then
        local parts = {}
        for i, a in ipairs(custom) do parts[i] = "'" .. a:gsub("'", "'\\''") .. "'" end
        local cmd = has_exec("setsid", api)
            and ("setsid -f " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1")
            or ("nohup " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1 &")
        assert(os.execute(cmd), "Failed to launch terminal")
        return ""
    end
    local terms = {
        { "konsole",   {"konsole", "-e", table.unpack(inner)} },
        { "alacritty", {"alacritty", "-e", table.unpack(inner)} },
        { "kitty",     {"kitty", table.unpack(inner)} },
        { "wezterm",   {"wezterm", "start", "--", table.unpack(inner)} },
        { "ghostty",   {"ghostty", "-e", table.unpack(inner)} },
        { "xterm",     {"xterm", "-e", table.unpack(inner)} },
    }
    for _, t in ipairs(terms) do
        if has_exec(t[1], api) then
            local parts = {}
            for i, a in ipairs(t[2]) do parts[i] = "'" .. a:gsub("'", "'\\''") .. "'" end
            local cmd = has_exec("setsid", api)
                and ("setsid -f " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1")
                or ("nohup " .. table.concat(parts, " ") .. " </dev/null >/dev/null 2>&1 &")
            assert(os.execute(cmd), "Failed to launch terminal")
            return ""
        end
    end
    error("No terminal emulator found to view logs")
end

return {
    list = list_containers,
    start = function(q, api) return run_cmd("start", q, api, "Started") end,
    stop = function(q, api) return run_cmd("stop", q, api, "Stopped") end,
    restart = function(q, api) return run_cmd("restart", q, api, "Restarted") end,
    logs = view_logs,
    _internal = {
        valid_container_id = valid_container_id,
        find_runtime = find_runtime,
        parse_ps = parse_ps,
    },
}
