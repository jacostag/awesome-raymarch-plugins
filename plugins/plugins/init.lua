--[[raymarch
name = "Plugins"
description = "List, enable, and disable Raymarch plugins"
symbol = "puzzlepiece"

[commands.list]
name = "Plugins: List"
description = "Browse discovered plugins and enable or disable them"
output = "items"

[commands.list_enabled]
name = "Plugins: List Enabled"
description = "Browse enabled plugins"
output = "items"
hidden = true

[commands.list_disabled]
name = "Plugins: List Disabled"
description = "Browse disabled plugins"
output = "items"
hidden = true

[commands.enable]
name = "Plugins: Enable"
description = "Enable a disabled plugin"
output = "notify"
picker = "list_disabled"

[commands.disable]
name = "Plugins: Disable"
description = "Disable an enabled plugin"
output = "notify"
picker = "list_enabled"
]]

local DIR_MARKER = "===RAYMARCH_DIR:"

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function valid_plugin_id(id)
    return type(id) == "string" and id ~= "" and id:match("^[A-Za-z0-9_%-]+$") ~= nil
end

local function dirname(path)
    if not path or path == "" then return nil end
    local clean = path:gsub("/+$", "")
    local parent = clean:match("^(.*)/[^/]+$")
    if not parent then return nil end
    return parent == "" and "/" or parent
end

local function plugin_dirs()
    local home = os.getenv("HOME") or ""
    local override_dir = os.getenv("RAYMARCH_PLUGINS_DIR") or ""
    local cfg_file = os.getenv("RAYMARCH_CONFIG") or ""
    local cfg_dir = nil
    if cfg_file ~= "" then
        cfg_dir = dirname(cfg_file)
    else
        local xdg_cfg = os.getenv("XDG_CONFIG_HOME")
        if not xdg_cfg or xdg_cfg == "" then
            xdg_cfg = home ~= "" and (home .. "/.config") or ""
        end
        if xdg_cfg ~= "" then cfg_dir = xdg_cfg .. "/raymarch" end
    end
    local data_dir = os.getenv("RAYMARCH_DATA_DIR") or ""
    if data_dir == "" then
        local xdg_data = os.getenv("XDG_DATA_HOME")
        if not xdg_data or xdg_data == "" then
            xdg_data = home ~= "" and (home .. "/.local/share") or ""
        end
        if xdg_data ~= "" then data_dir = xdg_data .. "/raymarch" end
    end
    local dirs = {}
    if override_dir ~= "" then dirs[#dirs + 1] = override_dir end
    if cfg_dir and cfg_dir ~= "" then dirs[#dirs + 1] = cfg_dir .. "/plugins" end
    if data_dir ~= "" then dirs[#dirs + 1] = data_dir .. "/plugins" end
    dirs[#dirs + 1] = "plugins"
    return dirs
end

local function disabled_file_path()
    local data_dir = os.getenv("RAYMARCH_DATA_DIR") or ""
    if data_dir == "" then
        local home = os.getenv("HOME") or ""
        local xdg_data = os.getenv("XDG_DATA_HOME")
        if not xdg_data or xdg_data == "" then
            xdg_data = home ~= "" and (home .. "/.local/share") or ""
        end
        assert(xdg_data ~= "", "Set HOME, XDG_DATA_HOME, or RAYMARCH_DATA_DIR")
        data_dir = xdg_data .. "/raymarch"
    end
    return data_dir:gsub("/+$", "") .. "/disabled-plugins.txt"
end

local function load_disabled(path)
    local set = {}
    local target = path or disabled_file_path()
    local f = io.open(target, "r")
    if not f then return set end
    for line in f:lines() do
        local id = trim(line)
        if id ~= "" and id:sub(1, 1) ~= "#" and id ~= "plugins" and valid_plugin_id(id) then
            set[id] = true
        end
    end
    f:close()
    return set
end

local function save_disabled(set, path, api)
    local target = path or disabled_file_path()
    local parent = dirname(target)
    if parent and parent ~= "" then
        local ok, err = api.exec({"mkdir", "-p", "--", parent})
        assert(ok ~= nil, "Failed to create " .. parent .. ": " .. tostring(err))
    end
    local ids = {}
    for id, enabled in pairs(set) do
        if enabled and id ~= "plugins" and valid_plugin_id(id) then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids)
    local content = #ids > 0 and (table.concat(ids, "\n") .. "\n") or ""
    local tmp = target .. ".tmp"
    local f, open_err = io.open(tmp, "w")
    assert(f, "Failed to write " .. tmp .. ": " .. tostring(open_err))
    local ok, write_err = f:write(content)
    local close_ok, close_err = f:close()
    if not ok or not close_ok then
        os.remove(tmp)
        error("Failed to save " .. target .. ": " .. tostring(write_err or close_err))
    end
    local renamed, rename_err = os.rename(tmp, target)
    if not renamed then
        os.remove(tmp)
        error("Failed to replace " .. target .. ": " .. tostring(rename_err))
    end
end

local function unquote_toml_string(raw)
    raw = trim(raw)
    if raw:sub(1, 1) == '"' then
        local out, i, n = {}, 2, #raw
        while i <= n do
            local ch = raw:sub(i, i)
            if ch == '"' then return table.concat(out) end
            if ch == "\\" and i < n then
                local esc = raw:sub(i + 1, i + 1)
                local map = { ['"'] = '"', ['\\'] = '\\', n = '\n', r = '\r', t = '\t' }
                out[#out + 1] = map[esc] or esc
                i = i + 2
            else
                out[#out + 1] = ch
                i = i + 1
            end
        end
        return nil
    elseif raw:sub(1, 1) == "'" then
        local close = raw:find("'", 2, true)
        if not close then return nil end
        return raw:sub(2, close - 1)
    end
    return nil
end

local function extract_header(text)
    local prefix = "--[[raymarch"
    if text:sub(1, #prefix) ~= prefix then return nil end
    local rest = text:sub(#prefix + 1)
    local start
    if rest:sub(1, 2) == "\r\n" then
        start = 3
    elseif rest:sub(1, 1) == "\n" then
        start = 2
    else
        return nil
    end
    local body = rest:sub(start)
    local finish = body:find("]]", 1, true)
    if not finish then return nil end
    return body:sub(1, finish - 1)
end

local function parse_header(text, stem)
    if not valid_plugin_id(stem) then return nil end
    local header = extract_header(text)
    if not header or header == "" then return nil end
    local name, description = nil, ""
    local current_cmd = nil
    local commands = {}
    local cmd_names = {}
    for line in (header .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local stripped = trim(line)
        if stripped ~= "" and stripped:sub(1, 1) ~= "#" then
            local section = stripped:match("^%[([%w%._%-]+)%]$")
            if section then
                local cmd = section:match("^commands%.([A-Za-z0-9_%-]+)$")
                if cmd and valid_plugin_id(cmd) then
                    current_cmd = cmd
                    if not commands[cmd] then
                        commands[cmd] = { id = cmd, name = "plugin:" .. stem .. ":" .. cmd }
                        cmd_names[#cmd_names + 1] = cmd
                    end
                else
                    current_cmd = false
                end
            else
                local key, val = stripped:match("^([A-Za-z0-9_%-]+)%s*=%s*(.+)$")
                if key and val then
                    local s = unquote_toml_string(val)
                    if s ~= nil then
                        if current_cmd == nil then
                            if key == "name" then name = s
                            elseif key == "description" then description = s
                            end
                        elseif current_cmd and key == "name" then
                            commands[current_cmd].name = s
                        end
                    end
                end
            end
        end
    end
    if #cmd_names == 0 then return nil end
    table.sort(cmd_names)
    local cmd_list = {}
    for i, c in ipairs(cmd_names) do cmd_list[i] = commands[c] end
    return {
        stem = stem,
        name = (name and name ~= "") and name or stem,
        description = description,
        commands = cmd_list,
    }
end

local function read_file(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local text = f:read("a")
    f:close()
    return text
end

local function list_dir_files(api, dirs)
    if #dirs == 0 then return {} end
    local script = 'for d in "$@"; do printf \'' .. DIR_MARKER .. '%s===\\n\' "$d"; '
        .. '[ -d "$d" ] && find "$d" -maxdepth 2 \\( -type f -o -type l \\) -name "*.lua" -print; done; true'
    local argv = {"sh", "-c", script, "_"}
    for i = 1, #dirs do argv[#argv + 1] = dirs[i] end
    local out = api.exec(argv)
    if not out or out == "" then return {} end
    local grouped = {}
    local idx = 0
    for line in out:gmatch("[^\r\n]+") do
        if line:sub(1, #DIR_MARKER) == DIR_MARKER and line:sub(-3) == "===" then
            idx = idx + 1
            grouped[idx] = {}
        elseif idx > 0 and grouped[idx] then
            grouped[idx][#grouped[idx] + 1] = line
        end
    end
    return grouped
end

local function collect_candidates(dir, paths)
    local prefix = dir:gsub("/+$", "") .. "/"
    local top_map = {}
    local entries = {}
    local function ensure_top(name)
        if not top_map[name] then
            top_map[name] = { name = name, flat = nil, init = nil, children = {} }
            entries[#entries + 1] = top_map[name]
        end
        return top_map[name]
    end
    for _, full in ipairs(paths or {}) do
        if full:sub(1, #prefix) == prefix then
            local rel = full:sub(#prefix + 1)
            local slash = rel:find("/", 1, true)
            if not slash then
                if rel:sub(-4) == ".lua" then
                    local stem = rel:sub(1, -5)
                    ensure_top(rel).flat = { stem = stem, path = full }
                end
            else
                local sub = rel:sub(1, slash - 1)
                local rest = rel:sub(slash + 1)
                if not rest:find("/", 1, true) and rest:sub(-4) == ".lua" then
                    local entry = ensure_top(sub)
                    if rest == "init.lua" then
                        entry.init = { stem = sub, path = full }
                    else
                        local cstem = rest:sub(1, -5)
                        entry.children[#entry.children + 1] = {
                            name = rest, stem = sub .. "-" .. cstem, path = full
                        }
                    end
                end
            end
        end
    end
    table.sort(entries, function(a, b) return a.name < b.name end)
    local ordered = {}
    for _, e in ipairs(entries) do
        if e.flat then
            ordered[#ordered + 1] = e.flat
        elseif e.init then
            ordered[#ordered + 1] = e.init
        else
            table.sort(e.children, function(a, b) return a.name < b.name end)
            for _, child in ipairs(e.children) do
                ordered[#ordered + 1] = { stem = child.stem, path = child.path }
            end
        end
    end
    return ordered
end

local function discover_plugins(api, dirs, reader)
    local target_dirs = dirs or plugin_dirs()
    local read = reader or read_file
    local grouped = list_dir_files(api, target_dirs)
    local seen = {}
    local plugins = {}
    for i, dir in ipairs(target_dirs) do
        local candidates = collect_candidates(dir, grouped[i])
        for _, cand in ipairs(candidates) do
            if valid_plugin_id(cand.stem) and not seen[cand.stem] then
                local text = read(cand.path)
                if text then
                    local info = parse_header(text, cand.stem)
                    if info then
                        seen[cand.stem] = true
                        info.file = cand.path
                        plugins[#plugins + 1] = info
                    end
                end
            end
        end
    end
    table.sort(plugins, function(a, b)
        local an, bn = a.name:lower(), b.name:lower()
        if an ~= bn then return an < bn end
        return a.stem:lower() < b.stem:lower()
    end)
    return plugins
end

local function build_items(plugins, disabled, filter)
    local rows = {}
    for _, p in ipairs(plugins) do
        local is_disabled = disabled[p.stem] == true and p.stem ~= "plugins"
        local include = true
        if filter == "enabled" then
            include = not is_disabled and p.stem ~= "plugins"
        elseif filter == "disabled" then
            include = is_disabled
        end
        if include then
            local status = p.stem == "plugins" and "Always on" or (is_disabled and "Disabled" or "Enabled")
            local count = #p.commands
            local parts = {
                status,
                count == 1 and "1 command" or (count .. " commands"),
                p.stem,
            }
            local detail = table.concat(parts, " · ")
            if p.description ~= "" then detail = detail .. " — " .. p.description end
            local actions = {}
            if p.stem ~= "plugins" then
                if is_disabled then
                    actions[#actions + 1] = { title = "Enable", command = "plugin:plugins:enable", query = p.stem }
                else
                    actions[#actions + 1] = { title = "Disable", command = "plugin:plugins:disable", query = p.stem }
                end
            end
            actions[#actions + 1] = { title = "Copy Plugin ID", copy = p.stem }
            rows[#rows + 1] = {
                title = p.name,
                label = status,
                detail = detail,
                symbol = "puzzlepiece",
                actions = actions,
            }
        end
    end
    return rows
end

local function find_discovered(plugins, stem)
    for _, p in ipairs(plugins) do
        if p.stem == stem then return p end
    end
    return nil
end

local function set_plugin_state(query, api, disable, opts)
    local stem = trim(query)
    if not valid_plugin_id(stem) then
        error("Invalid plugin ID: " .. stem)
    end
    if disable and stem == "plugins" then
        error("Cannot disable the plugins manager itself")
    end
    local dirs = opts and opts.dirs or nil
    local reader = opts and opts.reader or nil
    local state_path = opts and opts.state_path or disabled_file_path()
    local plugins = discover_plugins(api, dirs, reader)
    local found = find_discovered(plugins, stem)
    if not found then
        error("Unknown plugin: " .. stem)
    end
    local disabled = load_disabled(state_path)
    if disable then
        if disabled[stem] then return found.name .. " is already disabled" end
        disabled[stem] = true
        save_disabled(disabled, state_path, api)
        return "Disabled " .. found.name
    else
        if not disabled[stem] then return found.name .. " is already enabled" end
        disabled[stem] = nil
        save_disabled(disabled, state_path, api)
        return "Enabled " .. found.name
    end
end

return {
    list = function(_, api)
        return build_items(discover_plugins(api), load_disabled(), "all")
    end,
    list_enabled = function(_, api)
        return build_items(discover_plugins(api), load_disabled(), "enabled")
    end,
    list_disabled = function(_, api)
        return build_items(discover_plugins(api), load_disabled(), "disabled")
    end,
    enable = function(query, api)
        return set_plugin_state(query, api, false)
    end,
    disable = function(query, api)
        return set_plugin_state(query, api, true)
    end,
    _internal = {
        valid_plugin_id = valid_plugin_id,
        parse_header = parse_header,
        collect_candidates = collect_candidates,
        discover_plugins = discover_plugins,
        build_items = build_items,
        load_disabled = load_disabled,
        save_disabled = save_disabled,
        set_plugin_state = set_plugin_state,
    }
}
