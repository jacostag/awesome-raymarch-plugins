--[[raymarch
name = "Obsidian"
description = "Open Obsidian vaults, create notes, and append to today's daily note"
symbol = "note.text"

[commands.list]
name = "Obsidian: Vaults & Actions"
description = "Open a vault or manage daily notes"
output = "items"

[commands.open_vault]
name = "Obsidian: Open Vault"
output = "hide"
hidden = true

[commands.new_note]
name = "Obsidian: Write New Note"
description = "Create and open a new note in your default vault"
argument = "Note title"
output = "hide"

[commands.append_note]
name = "Obsidian: Append to Daily Note"
description = "Append a timestamped line to today's daily note"
argument = "Text"
output = "notify"
]]

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function has_exec(name, api)
    if api and api.has_exec then return api.has_exec(name) end
    return api.exec({"sh", "-c", 'command -v -- "$1" >/dev/null 2>&1', "_", name}) ~= nil
end

local function is_macos(api)
    if api and api.os then return api.os == "macos" end
    return trim(api.exec({"uname", "-s"})) == "Darwin"
end

local function env_get(env, key)
    if env then return env[key] end
    return os.getenv(key)
end

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function url_encode(s)
    return (s:gsub("[^A-Za-z0-9%-_%.~]", function(c)
        return string.format("%%%02X", c:byte())
    end))
end

local function parse_obsidian_json(raw)
    local vaults = {}
    for path in (raw or ""):gmatch('"path"%s*:%s*"([^"\\]+)"') do
        local name = path:match("([^/]+)/*$") or path
        vaults[#vaults + 1] = { name = name, path = path }
    end
    table.sort(vaults, function(a, b) return a.name:lower() < b.name:lower() end)
    return vaults
end

local function load_vaults(api, env)
    local home = env_get(env, "HOME") or ""
    local xdg = env_get(env, "XDG_CONFIG_HOME")
    if not xdg or xdg == "" then xdg = home .. "/.config" end
    local vaults, seen = {}, {}
    local function add(name, path)
        if path ~= "" and not seen[path] then
            seen[path] = true
            vaults[#vaults + 1] = { name = name, path = path }
        end
    end

    local json_path = is_macos(api)
        and (home .. "/Library/Application Support/obsidian/obsidian.json")
        or (xdg .. "/obsidian/obsidian.json")
    local f = io.open(json_path, "r")
    if f then
        local raw = f:read("a") or ""
        f:close()
        for _, v in ipairs(parse_obsidian_json(raw)) do add(v.name, v.path) end
    end

    local cf = io.open(xdg .. "/raymarch/obsidian.conf", "r")
    if cf then
        for line in cf:lines() do
            local p = trim(line)
            if p ~= "" and not p:match("^#") then
                add(p:match("([^/]+)/*$") or p, p)
            end
        end
        cf:close()
    end
    return vaults
end

local function launch_uri(uri, api)
    assert(uri:match("^obsidian://[^%s%c]+$"), "Invalid Obsidian URI")
    local opener = is_macos(api) and "open" or "xdg-open"
    local has_setsid = has_exec("setsid", api)
    local cmd = has_setsid
        and ("setsid -f " .. opener .. " -- " .. shell_quote(uri) .. " </dev/null >/dev/null 2>&1")
        or ("nohup " .. opener .. " -- " .. shell_quote(uri) .. " </dev/null >/dev/null 2>&1 &")
    assert(os.execute(cmd), "Failed to open Obsidian URI")
end

local function open_vault(query, api)
    local name = trim(query)
    assert(name ~= "" and not name:find("[%c]"), "Invalid vault name")
    launch_uri("obsidian://open?vault=" .. url_encode(name), api)
    return ""
end

local function new_note(query, api, env)
    local title = trim(query)
    assert(title ~= "" and not title:find("[%c]"), "Enter a note title")
    local vaults = load_vaults(api, env)
    local uri
    if vaults[1] then
        uri = "obsidian://new?vault=" .. url_encode(vaults[1].name) .. "&name=" .. url_encode(title)
    else
        uri = "obsidian://new?name=" .. url_encode(title)
    end
    launch_uri(uri, api)
    return ""
end

local function append_note(query, api, env)
    local text = trim(query)
    assert(text ~= "", "Enter text to append")
    local vaults = load_vaults(api, env)
    assert(vaults[1], "No Obsidian vault found (configure ~/.config/raymarch/obsidian.conf)")
    local vault = vaults[1]
    local date = os.date("%Y-%m-%d")
    local stamp = os.date("%H:%M")
    local note_path = vault.path .. "/" .. date .. ".md"
    local f = assert(io.open(note_path, "a"), "Failed to open " .. note_path)
    f:write("- [", stamp, "] ", text, "\n")
    f:close()
    return "Appended to " .. vault.name .. "/" .. date .. ".md"
end

local function list_items(query, api, env)
    local q = trim(query):lower()
    local vaults = load_vaults(api, env)
    local rows = {}
    if #vaults == 0 then
        return {
            {
                title = "No Obsidian vaults found",
                detail = "Open Obsidian once or add vault paths to ~/.config/raymarch/obsidian.conf",
                symbol = "note.text",
            },
        }
    end
    for _, v in ipairs(vaults) do
        if q == "" or v.name:lower():find(q, 1, true) or v.path:lower():find(q, 1, true) then
            rows[#rows + 1] = {
                title = "Open Vault: " .. v.name,
                detail = v.path,
                symbol = "folder",
                actions = {
                    { title = "Open Vault", command = "plugin:obsidian:open_vault", query = v.name },
                    { title = "Copy Path", copy = v.path },
                },
            }
        end
    end
    return rows
end

return {
    list = list_items,
    open_vault = open_vault,
    new_note = new_note,
    append_note = append_note,
    _internal = { parse_obsidian_json = parse_obsidian_json },
}
