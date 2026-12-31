--[[raymarch
name = "Obsidian"
description = "Fuzzy-search Obsidian vaults and notes, create notes, and append to today's daily note"
symbol = "note.text"

[commands.list]
name = "Obsidian: Vaults & Notes"
description = "Browse and filter all vaults and markdown notes"
output = "items"

[commands.search]
name = "Obsidian: Search Notes"
description = "Fuzzy-search notes across all vaults using fd + fzf"
argument = "Search query"
output = "items"

[commands.browse_vault]
name = "Obsidian: Browse Vault Notes"
output = "items"
hidden = true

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

local function find_fd(api)
    if has_exec("fd", api) then return "fd" end
    if has_exec("fdfind", api) then return "fdfind" end
    return nil
end

local function sanitize_query(s)
    return trim((s or ""):gsub("[%c]", " "))
end

local function list_notes(vaults, api, query)
    if #vaults == 0 then return {} end
    local q = sanitize_query(query)
    local fd = find_fd(api)
    local use_fzf = fd ~= nil and q ~= "" and has_exec("fzf", api)
    local raw_lines = {}

    if fd then
        -- Single batched fd call across all vaults; silence stderr for stale/missing vault paths.
        local argv
        if use_fzf then
            -- Use strict POSIX sh (shift twice) so vault paths with spaces pass cleanly via "$@".
            argv = {"sh", "-c", 'q="$1"; fd="$2"; shift 2; "$fd" --no-ignore -e md -t f . "$@" 2>/dev/null | fzf --filter="$q" 2>/dev/null; true', "_", q, fd}
        else
            argv = {"sh", "-c", 'fd="$1"; shift; "$fd" --no-ignore -e md -t f . "$@" 2>/dev/null; true', "_", fd}
        end
        for _, v in ipairs(vaults) do argv[#argv + 1] = v.path end
        local out = api.exec(argv)
        if out and out ~= "" then
            for line in out:gmatch("[^\r\n]+") do
                local p = trim(line)
                if p ~= "" then raw_lines[#raw_lines + 1] = p end
            end
        end
    else
        for _, v in ipairs(vaults) do
            local out = api.exec({"sh", "-c", '[ -d "$1" ] && find "$1" -not -path "*/.*" -type f -name "*.md" 2>/dev/null; true', "_", v.path})
            if out and out ~= "" then
                for line in out:gmatch("[^\r\n]+") do
                    local p = trim(line)
                    if p ~= "" then raw_lines[#raw_lines + 1] = p end
                end
            end
        end
    end

    -- Match each note to its longest vault prefix so nested vaults attribute cleanly.
    local prefixes = {}
    for _, v in ipairs(vaults) do
        prefixes[#prefixes + 1] = { name = v.name, prefix = v.path:gsub("/+$", "") .. "/" }
    end
    table.sort(prefixes, function(a, b) return #a.prefix > #b.prefix end)

    local notes = {}
    for _, path in ipairs(raw_lines) do
        local vault_name, rel = vaults[1].name, path
        for _, p in ipairs(prefixes) do
            if path:sub(1, #p.prefix) == p.prefix then
                vault_name = p.name
                rel = path:sub(#p.prefix + 1)
                break
            end
        end
        local title = (rel:match("([^/]+)$") or rel):gsub("%.md$", "")
        notes[#notes + 1] = {
            vault = vault_name,
            path = path,
            rel = rel,
            title = title,
        }
    end

    if not use_fzf then
        table.sort(notes, function(a, b)
            local ta, tb = a.title:lower(), b.title:lower()
            if ta ~= tb then return ta < tb end
            return a.rel:lower() < b.rel:lower()
        end)
    end
    return notes, use_fzf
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
        if path ~= "" and not seen[path] and os.rename(path, path) then
            seen[path] = true
            vaults[#vaults + 1] = { name = name, path = path }
        end
    end

    -- Read user config first so vaults listed in obsidian.conf become the default (vaults[1]).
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

    local json_path = is_macos(api)
        and (home .. "/Library/Application Support/obsidian/obsidian.json")
        or (xdg .. "/obsidian/obsidian.json")
    local f = io.open(json_path, "r")
    if f then
        local raw = f:read("a") or ""
        f:close()
        for _, v in ipairs(parse_obsidian_json(raw)) do add(v.name, v.path) end
    end
    return vaults
end

local function resolve_vault_and_arg(raw, vaults)
    local prefix, rest = raw:match("^([^:]+):%s*(.+)$")
    if prefix and rest then
        local lp = trim(prefix):lower()
        for _, v in ipairs(vaults) do
            if v.name:lower() == lp then
                return v, trim(rest)
            end
        end
    end
    return vaults[1], raw
end

local function daily_note_path(vault, now_ts)
    local folder, fmt = "", "YYYY-MM-DD"
    local cfg = io.open(vault.path .. "/.obsidian/daily-notes.json", "r")
    if cfg then
        local raw = cfg:read("a") or ""
        cfg:close()
        local f_val = raw:match('"folder"%s*:%s*"([^"\\]*)"')
        if f_val and f_val ~= "" and not f_val:find("[%c]") and not f_val:match("^/") and not f_val:find("..", 1, true) then
            folder = f_val:gsub("/+$", "")
        end
        local fmt_val = raw:match('"format"%s*:%s*"([^"\\]*)"')
        if fmt_val and fmt_val ~= "" and not fmt_val:find("[%c]") and not fmt_val:match("^/") and not fmt_val:find("..", 1, true) then
            fmt = fmt_val
        end
    end
    local strftime_fmt = fmt:gsub("%%", "%%%%"):gsub("YYYY", "%%Y"):gsub("MM", "%%m"):gsub("DD", "%%d")
    local date_name = os.date(strftime_fmt, now_ts)
    if not date_name:match("%.md$") then date_name = date_name .. ".md" end
    local dir = (folder ~= "") and (vault.path .. "/" .. folder) or vault.path
    return dir .. "/" .. date_name, dir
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
    local raw = trim(query)
    assert(raw ~= "" and not raw:find("[%c]"), "Enter a note title")
    local vaults = load_vaults(api, env)
    local vault, title = resolve_vault_and_arg(raw, vaults)
    assert(title ~= "", "Enter a note title")
    local uri
    if vault then
        uri = "obsidian://new?vault=" .. url_encode(vault.name) .. "&name=" .. url_encode(title)
    else
        uri = "obsidian://new?name=" .. url_encode(title)
    end
    launch_uri(uri, api)
    return ""
end

local function append_note(query, api, env)
    local raw = trim(query)
    assert(raw ~= "" and not raw:find("[%c]"), "Enter single-line text without control characters")
    local vaults = load_vaults(api, env)
    assert(vaults[1], "No Obsidian vault found (configure ~/.config/raymarch/obsidian.conf)")
    local vault, text = resolve_vault_and_arg(raw, vaults)
    assert(text ~= "", "Enter text to append")
    local stamp = os.date("%H:%M")
    local note_path, note_dir = daily_note_path(vault)
    local parent = note_path:match("^(.*)/[^/]+$") or note_dir
    if parent and parent ~= "" then
        assert(os.execute("mkdir -p -- " .. shell_quote(parent)), "Failed to create " .. parent)
    end
    local f = assert(io.open(note_path, "a"), "Failed to open " .. note_path)
    f:write("- [", stamp, "] ", text, "\n")
    f:close()
    local rel = note_path:sub(#vault.path + 2)
    return "Appended to " .. vault.name .. "/" .. rel
end

local function note_row(n)
    return {
        title = n.title,
        detail = n.vault .. " · " .. n.rel,
        symbol = "note.text",
        actions = {
            { title = "Open Note", command = "plugin:obsidian:open_note", query = n.path },
            { title = "Copy Path", copy = n.path },
            { title = "Open Vault", command = "plugin:obsidian:open_vault", query = n.vault },
        },
    }
end

local function browse_vault(query, api, env)
    local path = trim(query)
    assert(path ~= "" and not path:find("[%c]"), "Invalid vault path")
    local vaults = load_vaults(api, env)
    local vault
    for _, v in ipairs(vaults) do
        if v.path == path then vault = v; break end
    end
    vault = vault or { name = path:match("([^/]+)/*$") or path, path = path }
    local notes = list_notes({ vault }, api, "")
    local rows = {}
    local limit = math.min(#notes, 5000)
    for i = 1, limit do rows[i] = note_row(notes[i]) end
    if #rows == 0 then
        return { { title = "No notes found in " .. vault.name, detail = vault.path, symbol = "note.text" } }
    end
    return rows
end

local function list_items(query, api, env)
    local q = sanitize_query(query)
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
                        { title = "Browse Notes", command = "plugin:obsidian:browse_vault", query = v.path },
                        { title = "Copy Path", copy = v.path },
                    },
                },
            }
        end
    end

    local notes, used_fzf = list_notes(vaults, api, q)
    for idx, n in ipairs(notes) do
        local s
        if used_fzf then
            -- Preserve fzf's relevance ordering while keeping exact vault matches competitive.
            s = math.max(1, 150 - idx)
        else
            s = fuzzy_score(q, n.title .. " " .. n.rel .. " " .. n.vault)
        end
        if s then
            scored[#scored + 1] = {
                score = s,
                sort = n.title:lower(),
                row = note_row(n),
            }
        end
    end

    table.sort(scored, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.sort < b.sort
    end)

    local rows = {}
    local limit = math.min(#scored, 5000)
    for i = 1, limit do rows[i] = scored[i].row end
    return rows
end

return {
    list = list_items,
    search = list_items,
    browse_vault = browse_vault,
    open_vault = open_vault,
    open_note = open_note,
    new_note = new_note,
    append_note = append_note,
    _internal = {
        parse_obsidian_json = parse_obsidian_json,
        fuzzy_score = fuzzy_score,
        list_notes = list_notes,
        sanitize_query = sanitize_query,
        resolve_vault_and_arg = resolve_vault_and_arg,
        daily_note_path = daily_note_path,
    },
}
