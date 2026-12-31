--[[raymarch
name = "Obsidian"
description = "Fuzzy-search Obsidian vaults and notes, create notes, and append to today's daily note"
symbol = "note.text"

[commands.list]
name = "Obsidian: Vaults & Notes"
description = "Fuzzy-search vaults and markdown notes"
output = "items"

[commands.open_vault]
name = "Obsidian: Open Vault"
output = "hide"
hidden = true

[commands.open_note]
name = "Obsidian: Open Note"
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

local function fuzzy_score(query, text)
    local q = trim(query):lower()
    if q == "" then return 1 end
    local t = (text or ""):lower()
    local sub_pos = t:find(q, 1, true)
    if sub_pos then
        local bonus = (sub_pos == 1) and 50 or (t:sub(sub_pos - 1, sub_pos - 1):match("[%s%p]") and 30 or 10)
        return 100 + bonus - math.min(sub_pos, 40)
    end
    local qi, qlen, score, last = 1, #q, 0, 0
    for ti = 1, #t do
        if t:sub(ti, ti) == q:sub(qi, qi) then
            score = score + 10
            if ti == last + 1 then score = score + 15 end
            if ti == 1 or t:sub(ti - 1, ti - 1):match("[%s%p]") then score = score + 12 end
            last = ti
            qi = qi + 1
            if qi > qlen then return score end
        end
    end
    return nil
end

local function list_notes(vaults, api)
    local notes = {}
    for _, v in ipairs(vaults) do
        local out = api.exec({"sh", "-c", '[ -d "$1" ] && find "$1" -not -path "*/.*" -type f -name "*.md" 2>/dev/null; true', "_", v.path})
        if out and out ~= "" then
            local prefix = v.path:gsub("/+$", "") .. "/"
            for line in out:gmatch("[^\r\n]+") do
                local path = trim(line)
                if path ~= "" then
                    local rel = path:sub(1, #prefix) == prefix and path:sub(#prefix + 1) or path
                    local title = (rel:match("([^/]+)$") or rel):gsub("%.md$", "")
                    notes[#notes + 1] = {
                        vault = v.name,
                        path = path,
                        rel = rel,
                        title = title,
                    }
                end
            end
        end
    end
    table.sort(notes, function(a, b)
        local ta, tb = a.title:lower(), b.title:lower()
        if ta ~= tb then return ta < tb end
        return a.rel:lower() < b.rel:lower()
    end)
    return notes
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

local function open_note(query, api)
    local path = trim(query)
    assert(path ~= "" and not path:find("[%c]"), "Invalid note path")
    launch_uri("obsidian://open?path=" .. url_encode(path), api)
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
    local q = trim(query)
    local vaults = load_vaults(api, env)
    if #vaults == 0 then
        return {
            {
                title = "No Obsidian vaults found",
                detail = "Open Obsidian once or add vault paths to ~/.config/raymarch/obsidian.conf",
                symbol = "note.text",
            },
        }
    end

    local scored = {}
    for _, v in ipairs(vaults) do
        local s = fuzzy_score(q, v.name .. " " .. v.path)
        if s then
            scored[#scored + 1] = {
                score = (q == "") and 200 or s,
                sort = v.name:lower(),
                row = {
                    title = "Open Vault: " .. v.name,
                    detail = v.path,
                    symbol = "folder",
                    actions = {
                        { title = "Open Vault", command = "plugin:obsidian:open_vault", query = v.name },
                        { title = "Copy Path", copy = v.path },
                    },
                },
            }
        end
    end

    for _, n in ipairs(list_notes(vaults, api)) do
        local s = fuzzy_score(q, n.title .. " " .. n.rel .. " " .. n.vault)
        if s then
            scored[#scored + 1] = {
                score = s,
                sort = n.title:lower(),
                row = {
                    title = n.title,
                    detail = n.vault .. " · " .. n.rel,
                    symbol = "note.text",
                    actions = {
                        { title = "Open Note", command = "plugin:obsidian:open_note", query = n.path },
                        { title = "Copy Path", copy = n.path },
                        { title = "Open Vault", command = "plugin:obsidian:open_vault", query = n.vault },
                    },
                },
            }
        end
    end

    table.sort(scored, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.sort < b.sort
    end)

    local rows = {}
    local limit = math.min(#scored, 200)
    for i = 1, limit do rows[i] = scored[i].row end
    return rows
end

return {
    list = list_items,
    open_vault = open_vault,
    open_note = open_note,
    new_note = new_note,
    append_note = append_note,
    _internal = {
        parse_obsidian_json = parse_obsidian_json,
        fuzzy_score = fuzzy_score,
        list_notes = list_notes,
    },
}
