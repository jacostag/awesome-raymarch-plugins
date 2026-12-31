--[[raymarch
name = "Snippets"
description = "Search, copy, save, and delete reusable text snippets"
symbol = "doc.text"

[commands.list]
name = "Snippets: Search"
description = "Browse saved text snippets (.txt, .md, snippets.json)"
output = "items"

[commands.save_clipboard]
name = "Snippets: Save Clipboard as Snippet"
description = "Save current clipboard text as a new snippet"
argument = "Snippet name"
output = "notify"

[commands.copy]
name = "Snippets: Copy"
output = "notify"
hidden = true

[commands.delete]
name = "Snippets: Delete"
output = "notify"
confirm = true
hidden = true
]]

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

local function valid_name(name)
    return type(name) == "string"
        and name ~= ""
        and not name:match("^%.")
        and not name:find("[/\\\\%c]")
        and name:match("^[A-Za-z0-9_.%-%s]+$") ~= nil
end

local function snippets_dir(api, env)
    local xdg = env_get(env, "XDG_CONFIG_HOME")
    if xdg and xdg ~= "" then return xdg .. "/raymarch/snippets" end
    local home = env_get(env, "HOME") or ""
    if is_macos(api) then return home .. "/Library/Application Support/raymarch/snippets" end
    return home .. "/.config/raymarch/snippets"
end

-- Minimal stdlib-only JSON decoder.
local function decode_json(src)
    local pos, len = 1, #src
    local function skip_ws() pos = src:find("[^ \t\r\n]", pos) or (len + 1) end
    local function fail(msg) error("invalid JSON at " .. pos .. ": " .. msg) end
    local function parse_string()
        pos = pos + 1
        local out = {}
        while pos <= len do
            local ch = src:sub(pos, pos)
            if ch == '"' then
                pos = pos + 1
                return table.concat(out)
            elseif ch == "\\" then
                pos = pos + 1
                local esc = src:sub(pos, pos)
                pos = pos + 1
                if esc == "u" then
                    local hex = src:sub(pos, pos + 3)
                    local code = tonumber(hex, 16)
                    if not code or #hex ~= 4 then fail("bad unicode escape") end
                    pos = pos + 4
                    if code >= 0xD800 and code <= 0xDBFF and src:sub(pos, pos + 1) == "\\u" then
                        local low = tonumber(src:sub(pos + 2, pos + 5), 16)
                        if low and low >= 0xDC00 and low <= 0xDFFF then
                            code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
                            pos = pos + 6
                        end
                    end
                    out[#out + 1] = utf8.char(code)
                else
                    local map = {['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t'}
                    if not map[esc] then fail("bad escape \\" .. esc) end
                    out[#out + 1] = map[esc]
                end
            else
                local next_special = src:find('["\\]', pos) or (len + 1)
                out[#out + 1] = src:sub(pos, next_special - 1)
                pos = next_special
            end
        end
        fail("unterminated string")
    end
    local parse_value
    local function parse_array()
        pos = pos + 1
        local arr = {}
        skip_ws()
        if src:sub(pos, pos) == "]" then pos = pos + 1; return arr end
        while true do
            arr[#arr + 1] = parse_value()
            skip_ws()
            local ch = src:sub(pos, pos)
            if ch == "]" then pos = pos + 1; return arr end
            if ch ~= "," then fail("expected ',' or ']'") end
            pos = pos + 1
            skip_ws()
        end
    end
    local function parse_object()
        pos = pos + 1
        local obj = {}
        skip_ws()
        if src:sub(pos, pos) == "}" then pos = pos + 1; return obj end
        while true do
            if src:sub(pos, pos) ~= '"' then fail("expected string key") end
            local key = parse_string()
            skip_ws()
            if src:sub(pos, pos) ~= ":" then fail("expected ':'") end
            pos = pos + 1
            skip_ws()
            obj[key] = parse_value()
            skip_ws()
            local ch = src:sub(pos, pos)
            if ch == "}" then pos = pos + 1; return obj end
            if ch ~= "," then fail("expected ',' or '}'") end
            pos = pos + 1
            skip_ws()
        end
    end
    parse_value = function()
        skip_ws()
        local ch = src:sub(pos, pos)
        if ch == '"' then return parse_string()
        elseif ch == "[" then return parse_array()
        elseif ch == "{" then return parse_object()
        elseif src:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif src:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif src:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else
            local num = src:match("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
            if not num or num == "" then fail("unexpected token") end
            local val = tonumber(num)
            if val == nil then fail("invalid number") end
            pos = pos + #num
            return val
        end
    end
    local result = parse_value()
    skip_ws()
    if pos <= len then fail("trailing content") end
    return result
end

local function read_clipboard(api, env)
    if api and api.clipboard and api.clipboard.read then
        local ok, v = pcall(api.clipboard.read)
        if ok and type(v) == "string" then return v end
    end
    if is_macos(api) and has_exec("pbpaste", api) then return api.exec({"pbpaste"}) end
    if (env_get(env, "WAYLAND_DISPLAY") or "") ~= "" and has_exec("wl-paste", api) then
        return api.exec({"wl-paste", "--no-newline"})
    end
    if has_exec("xclip", api) then return api.exec({"xclip", "-selection", "clipboard", "-o"}) end
    return nil
end

local function write_clipboard(text, api, env)
    if api and api.clipboard and api.clipboard.write then
        assert(api.clipboard.write(text), "Failed to write clipboard")
        return
    end
    local cmd = is_macos(api) and "pbcopy"
        or ((env_get(env, "WAYLAND_DISPLAY") or "") ~= "" and "wl-copy" or "xclip -selection clipboard")
    local h = assert(io.popen(cmd, "w"), "Failed to open " .. cmd)
    assert(h:write(text))
    assert(h:close(), "Clipboard command failed: " .. cmd)
end

local function load_snippets(api, env)
    local dir = snippets_dir(api, env)
    local items = {}
    local raw_files = api.exec({"sh", "-c", '[ -d "$1" ] && find "$1" -maxdepth 1 -type f \\( -name "*.txt" -o -name "*.md" \\); true', "_", dir}) or ""
    for path in raw_files:gmatch("[^\r\n]+") do
        local fname = path:match("([^/]+)$")
        local f = io.open(path, "r")
        if f and fname then
            local body = f:read("a")
            f:close()
            local title = fname:gsub("%.[^.]+$", "")
            items[#items + 1] = { id = "file:" .. fname, title = title, body = body, file = fname, deletable = true }
        end
    end
    local json_path = dir .. "/snippets.json"
    local jf = io.open(json_path, "r")
    if jf then
        local raw = jf:read("a")
        jf:close()
        local ok, data = pcall(decode_json, raw or "")
        if ok and type(data) == "table" then
            if #data > 0 then
                for _, entry in ipairs(data) do
                    if type(entry) == "table" and entry.name and entry.text then
                        items[#items + 1] = { id = "json:" .. entry.name, title = entry.name, body = entry.text, deletable = false }
                    end
                end
            else
                for k, v in pairs(data) do
                    if type(k) == "string" and type(v) == "string" then
                        items[#items + 1] = { id = "json:" .. k, title = k, body = v, deletable = false }
                    end
                end
            end
        end
    end
    table.sort(items, function(a, b) return a.title:lower() < b.title:lower() end)
    return items
end

local function preview(text)
    local s = trim((text or ""):gsub("[%c]+", " "):gsub("%s+", " "))
    if #s > 64 then s = s:sub(1, 61) .. "..." end
    return s
end

local function list_snippets(query, api, env)
    local q = trim(query):lower()
    local items = load_snippets(api, env)
    local rows = {}
    for _, sn in ipairs(items) do
        local prev = preview(sn.body)
        if q == "" or sn.title:lower():find(q, 1, true) or sn.body:lower():find(q, 1, true) then
            local actions = {
                { title = "Copy Snippet", command = "plugin:snippets:copy", query = sn.id },
            }
            if sn.deletable then
                actions[#actions + 1] = { title = "Delete Snippet", command = "plugin:snippets:delete", query = sn.file }
            end
            rows[#rows + 1] = {
                title = sn.title,
                detail = prev ~= "" and prev or "(empty)",
                symbol = "doc.text",
                actions = actions,
            }
        end
    end
    return rows
end

local function copy_snippet(query, api, env)
    local id = trim(query)
    for _, sn in ipairs(load_snippets(api, env)) do
        if sn.id == id then
            write_clipboard(sn.body, api, env)
            return "Copied snippet: " .. sn.title
        end
    end
    error("Snippet not found: " .. id)
end

local function save_clipboard(query, api, env)
    local name = trim(query)
    assert(valid_name(name), "Invalid snippet name")
    local text = read_clipboard(api, env)
    assert(text and text ~= "", "Clipboard is empty")
    local dir = snippets_dir(api, env)
    local qdir = "'" .. dir:gsub("'", "'\\''") .. "'"
    assert(os.execute("mkdir -p -- " .. qdir), "Failed to create snippets directory")
    local fname = name:match("%.[Mm][Dd]$") and name or (name:match("%.[Tt][Xx][Tt]$") and name or (name .. ".txt"))
    local path = dir .. "/" .. fname
    local f = assert(io.open(path, "w"), "Cannot write " .. path)
    assert(f:write(text))
    f:close()
    return "Saved snippet: " .. fname
end

local function delete_snippet(query, api, env)
    local fname = trim(query)
    assert(valid_name(fname), "Invalid snippet filename")
    assert(fname:match("%.[Tt][Xx][Tt]$") or fname:match("%.[Mm][Dd]$"), "Only .txt/.md snippet files can be deleted")
    local path = snippets_dir(api, env) .. "/" .. fname
    assert(os.remove(path), "Failed to delete " .. fname)
    return "Deleted snippet: " .. fname
end

return {
    list = list_snippets,
    copy = copy_snippet,
    save_clipboard = save_clipboard,
    delete = delete_snippet,
    _internal = {
        valid_name = valid_name,
        snippets_dir = snippets_dir,
        load_snippets = load_snippets,
    },
}
