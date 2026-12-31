--[[raymarch
name = "Clipboard"
description = "Browse, copy, favorite, and delete clipboard history (KDE Klipper, cliphist, or local history)"
symbol = "doc.on.clipboard"

[commands.list]
name = "Clipboard: History"
description = "Browse clipboard history with favorites pinned at top"
output = "items"

[commands.copy]
name = "Clipboard: Copy Entry"
output = "notify"
hidden = true

[commands.favorite]
name = "Clipboard: Toggle Favorite"
output = "notify"
hidden = true

[commands.delete]
name = "Clipboard: Delete Entry"
output = "notify"
confirm = true
hidden = true

[commands.clear]
name = "Clipboard: Clear History"
description = "Clear non-favorite clipboard history"
output = "notify"
confirm = true
]]

local MAX_KLIPPER_ITEMS = 50
local MAX_LOCAL_ITEMS = 100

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

local function is_kde(env)
    local raw = env_get(env, "XDG_CURRENT_DESKTOP") or ""
    for part in raw:gmatch("[^:]+") do
        if trim(part):lower() == "kde" then return true end
    end
    local flag = env_get(env, "KDE_FULL_SESSION")
    return flag ~= nil and trim(flag):lower() == "true"
end

local function valid_id(s)
    return type(s) == "string" and s ~= "" and s:match("^[A-Za-z0-9_%-]+$") ~= nil
end

-- Deterministic FNV-1a 32-bit hex + byte length for safe, shell-free entry IDs.
local function entry_id(text)
    local h = 0x811c9dc5
    for i = 1, #text do
        h = (h ~ text:byte(i)) & 0xffffffff
        h = (h * 0x01000193) & 0xffffffff
    end
    return string.format("%08x_%d", h, #text)
end

local function preview_text(text)
    local one = (text or ""):gsub("[%c]+", " "):gsub("%s+", " ")
    one = trim(one)
    if one == "" then return "(whitespace)" end
    if #one <= 76 then return one end
    -- Step back from UTF-8 continuation bytes so truncation stays valid.
    local cut = 76
    while cut > 1 and (one:byte(cut) & 0xc0) == 0x80 do cut = cut - 1 end
    return one:sub(1, cut - 1) .. "…"
end

-- Minimal stdlib-only JSON encoder/decoder for local favorites/history files.
local function encode_json(val)
    local t = type(val)
    if val == nil then return "null"
    elseif t == "boolean" then return val and "true" or "false"
    elseif t == "number" then return tostring(val)
    elseif t == "string" then
        return '"' .. val:gsub('[%c"\\]', function(c)
            return string.format("\\u%04x", c:byte())
        end) .. '"'
    elseif t == "table" then
        local is_arr = true
        local max_i = 0
        for k in pairs(val) do
            if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then is_arr = false; break end
            if k > max_i then max_i = k end
        end
        if is_arr and max_i == #val then
            local parts = {}
            for i = 1, #val do parts[i] = encode_json(val[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local parts = {}
        for k, v in pairs(val) do
            parts[#parts + 1] = encode_json(tostring(k)) .. ":" .. encode_json(v)
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    error("unsupported JSON type: " .. t)
end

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

local function data_dir(api, env)
    local xdg = env_get(env, "XDG_DATA_HOME")
    if xdg and xdg ~= "" then return xdg .. "/raymarch" end
    local home = env_get(env, "HOME") or ""
    if is_macos(api) then
        return home .. "/Library/Application Support/raymarch"
    end
    return home .. "/.local/share/raymarch"
end

local function read_json_list(path)
    local f = io.open(path, "r")
    if not f then return {} end
    local raw = f:read("a")
    f:close()
    if not raw or trim(raw) == "" then return {} end
    local ok, data = pcall(decode_json, raw)
    if ok and type(data) == "table" then return data end
    return {}
end

local function write_json_list(path, list)
    local dir = path:match("^(.*)/[^/]+$")
    if dir and dir ~= "" then
        local q = "'" .. dir:gsub("'", "'\\''") .. "'"
        os.execute("mkdir -p -m 700 -- " .. q)
    end
    local tmp = path .. ".tmp"
    local f = assert(io.open(tmp, "w"), "Cannot write " .. tmp)
    assert(f:write(encode_json(list)))
    f:close()
    os.execute("chmod 600 -- '" .. tmp:gsub("'", "'\\''") .. "'")
    assert(os.rename(tmp, path))
end

local function read_clipboard(api, env)
    if api and api.clipboard and api.clipboard.read then
        local ok, v = pcall(api.clipboard.read)
        if ok and type(v) == "string" then return v end
    end
    if is_macos(api) and has_exec("pbpaste", api) then
        return api.exec({"pbpaste"})
    end
    if (env_get(env, "WAYLAND_DISPLAY") or "") ~= "" and has_exec("wl-paste", api) then
        return api.exec({"wl-paste", "--no-newline"})
    end
    if has_exec("xclip", api) then
        return api.exec({"xclip", "-selection", "clipboard", "-o"})
    end
    return nil
end

local function write_clipboard(text, api, env)
    if api and api.clipboard and api.clipboard.write then
        assert(api.clipboard.write(text), "Failed to write clipboard")
        return
    end
    local cmd
    if is_macos(api) then
        cmd = "pbcopy"
    elseif (env_get(env, "WAYLAND_DISPLAY") or "") ~= "" and has_exec("wl-copy", api) then
        cmd = "wl-copy"
    else
        cmd = "xclip -selection clipboard"
    end
    local h = assert(io.popen(cmd, "w"), "Failed to open " .. cmd)
    assert(h:write(text))
    assert(h:close(), "Clipboard command failed: " .. cmd)
end

local function find_qdbus(api)
    if has_exec("qdbus6", api) then return "qdbus6" end
    if has_exec("qdbus", api) then return "qdbus" end
    return nil
end

local function detect_backend(api, env)
    if is_macos(api) then return "local" end
    if is_kde(env) and find_qdbus(api) then return "klipper" end
    if has_exec("cliphist", api) then return "cliphist" end
    return "local"
end

-- Klipper history reader (Plasma 6 exposes indexed getClipboardHistoryItem).
local function klipper_history(api)
    local qdbus = find_qdbus(api)
    if not qdbus then return {} end
    local menu = api.exec({qdbus, "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.getClipboardHistoryMenu"}) or ""
    local count = 0
    for line in menu:gmatch("[^\n]+") do
        if line ~= "" then count = count + 1 end
    end
    if count > MAX_KLIPPER_ITEMS then count = MAX_KLIPPER_ITEMS end
    local items, seen = {}, {}
    for i = 0, count - 1 do
        local text = api.exec({qdbus, "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.getClipboardHistoryItem", tostring(i)})
        -- qdbus6 appends one trailing newline to QString stdout.
        if text then text = text:gsub("\n$", "") end
        if text and text ~= "" and not seen[text] then
            seen[text] = true
            items[#items + 1] = { id = entry_id(text), text = text, index = i }
        end
    end
    return items
end

local function parse_cliphist_list(raw)
    local items = {}
    for line in (raw or ""):gmatch("[^\r\n]+") do
        local cid, preview = line:match("^(%d+)\t(.*)$")
        if cid then
            items[#items + 1] = { id = "ch_" .. cid, cliphist_id = cid, raw_line = line, preview = preview }
        end
    end
    return items
end

local function cliphist_decode(cliphist_id, api)
    if not cliphist_id or not cliphist_id:match("^%d+$") then return nil end
    local out = api.exec({"cliphist", "decode", cliphist_id})
    return out
end

local function load_store(api, env)
    local dir = data_dir(api, env)
    local fav_path = dir .. "/clipboard-favorites.json"
    local hist_path = dir .. "/clipboard-history.json"
    return fav_path, hist_path, read_json_list(fav_path), read_json_list(hist_path)
end

local function dedup_prepend(list, text, max_n)
    local id = entry_id(text)
    local out = { { id = id, text = text } }
    for _, item in ipairs(list) do
        if type(item) == "table" and item.text and item.text ~= text then
            out[#out + 1] = { id = item.id or entry_id(item.text), text = item.text }
            if #out >= max_n then break end
        end
    end
    return out
end

local function get_entries(api, env, backend)
    backend = backend or detect_backend(api, env)
    local fav_path, hist_path, favs, local_hist = load_store(api, env)
    local fav_map = {}
    for _, f in ipairs(favs) do
        if type(f) == "table" and f.id and f.text then fav_map[f.id] = f end
    end

    local recent = {}
    if backend == "klipper" then
        recent = klipper_history(api)
    elseif backend == "cliphist" then
        local raw = api.exec({"cliphist", "list"}) or ""
        local parsed = parse_cliphist_list(raw)
        for i, p in ipairs(parsed) do
            if i > MAX_LOCAL_ITEMS then break end
            recent[#recent + 1] = { id = p.id, text = p.preview, preview_only = true, cliphist_id = p.cliphist_id }
        end
    else
        local current = read_clipboard(api, env)
        if current and current ~= "" then
            local updated = dedup_prepend(local_hist, current, MAX_LOCAL_ITEMS)
            if #updated ~= #local_hist or (local_hist[1] and local_hist[1].text ~= current) then
                pcall(write_json_list, hist_path, updated)
            end
            local_hist = updated
        end
        for _, h in ipairs(local_hist) do
            if type(h) == "table" and h.text then
                recent[#recent + 1] = { id = h.id or entry_id(h.text), text = h.text }
            end
        end
    end

    -- Pin favorites first, then non-favorite recent items.
    local entries, seen = {}, {}
    for _, f in ipairs(favs) do
        if type(f) == "table" and f.id and f.text and not seen[f.id] then
            seen[f.id] = true
            entries[#entries + 1] = { id = f.id, text = f.text, fav = true, backend = backend }
        end
    end
    for _, r in ipairs(recent) do
        if not seen[r.id] then
            seen[r.id] = true
            entries[#entries + 1] = {
                id = r.id,
                text = r.text,
                preview_only = r.preview_only,
                cliphist_id = r.cliphist_id,
                fav = fav_map[r.id] ~= nil,
                backend = backend,
            }
        end
    end
    return entries, fav_path, hist_path, favs, local_hist
end

local function list_items(query, api, env)
    local q = trim(query):lower()
    local backend = detect_backend(api, env)
    local entries = get_entries(api, env, backend)
    local rows = {}
    for _, e in ipairs(entries) do
        local preview = preview_text(e.text)
        local tag = e.fav and ("★ favorite · " .. backend) or backend
        if q == "" or e.text:lower():find(q, 1, true) or preview:lower():find(q, 1, true) or tag:find(q, 1, true) then
            local title = (e.fav and "★ " or "") .. preview
            rows[#rows + 1] = {
                title = title,
                detail = tag .. " · " .. tostring(#e.text) .. " chars",
                symbol = "doc.on.clipboard",
                actions = {
                    { title = "Copy", command = "plugin:clipboard:copy", query = e.id },
                    { title = e.fav and "Unfavorite" or "Favorite", command = "plugin:clipboard:favorite", query = e.id },
                    { title = "Delete", command = "plugin:clipboard:delete", query = e.id },
                },
            }
        end
    end
    return rows
end

local function resolve_entry_text(id, api, env, backend)
    local entries, fav_path, hist_path, favs, local_hist = get_entries(api, env, backend)
    for _, e in ipairs(entries) do
        if e.id == id then
            local text = e.text
            if e.preview_only and e.cliphist_id then
                text = cliphist_decode(e.cliphist_id, api) or e.text
            end
            return text, e, fav_path, hist_path, favs, local_hist
        end
    end
    return nil, nil, fav_path, hist_path, favs, local_hist
end

local function copy_entry(query, api, env)
    local id = trim(query)
    assert(valid_id(id), "Invalid clipboard entry ID")
    local backend = detect_backend(api, env)
    local text = resolve_entry_text(id, api, env, backend)
    assert(text ~= nil, "Clipboard entry no longer exists")
    if backend == "klipper" then
        local qdbus = find_qdbus(api)
        -- shortcut: Qt qdbus6 passes the string directly after method name; switch to dbus-send/busctl if leading '-' breaks an older build.
        assert(api.exec({qdbus, "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.setClipboardContents", text}), "Klipper copy failed")
    else
        write_clipboard(text, api, env)
    end
    return "Copied: " .. preview_text(text)
end

local function toggle_favorite(query, api, env)
    local id = trim(query)
    assert(valid_id(id), "Invalid clipboard entry ID")
    local backend = detect_backend(api, env)
    local text, _, fav_path, _, favs = resolve_entry_text(id, api, env, backend)
    local kept = {}
    local removed = false
    for _, f in ipairs(favs) do
        if f.id == id then
            removed = true
        else
            kept[#kept + 1] = f
        end
    end
    if removed then
        write_json_list(fav_path, kept)
        return "Removed favorite"
    end
    assert(text ~= nil, "Clipboard entry no longer exists")
    kept[#kept + 1] = { id = id, text = text }
    write_json_list(fav_path, kept)
    return "Pinned favorite: " .. preview_text(text)
end

local function delete_entry(query, api, env)
    local id = trim(query)
    assert(valid_id(id), "Invalid clipboard entry ID")
    local backend = detect_backend(api, env)
    local _, entry, fav_path, hist_path, favs, local_hist = resolve_entry_text(id, api, env, backend)

    -- Remove from favorites if present.
    local new_favs, fav_changed = {}, false
    for _, f in ipairs(favs) do
        if f.id == id then fav_changed = true else new_favs[#new_favs + 1] = f end
    end
    if fav_changed then write_json_list(fav_path, new_favs) end

    if backend == "klipper" then
        local qdbus = find_qdbus(api)
        local hist = klipper_history(api)
        local remaining, found = {}, false
        for _, h in ipairs(hist) do
            if h.id == id then found = true else remaining[#remaining + 1] = h.text end
        end
        if found then
            -- Plasma 6 Klipper D-Bus has no removeItem; clear and replay remaining entries in reverse order.
            assert(api.exec({qdbus, "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.clearClipboardHistory"}), "Failed to clear Klipper history")
            for i = #remaining, 1, -1 do
                api.exec({qdbus, "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.setClipboardContents", remaining[i]})
            end
            if #remaining == 0 then
                api.exec({qdbus, "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.clearClipboardContents"})
            end
            api.exec({qdbus, "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.saveClipboardHistory"})
        end
    elseif backend == "cliphist" then
        if entry and entry.cliphist_id then
            local raw = api.exec({"cliphist", "list"}) or ""
            for _, p in ipairs(parse_cliphist_list(raw)) do
                if p.cliphist_id == entry.cliphist_id then
                    local h = assert(io.popen("cliphist delete", "w"))
                    h:write(p.raw_line .. "\n")
                    h:close()
                    break
                end
            end
        end
    else
        local kept = {}
        for _, h in ipairs(local_hist) do
            if (h.id or entry_id(h.text or "")) ~= id then kept[#kept + 1] = h end
        end
        write_json_list(hist_path, kept)
    end
    return "Deleted clipboard entry"
end

local function clear_history(_, api, env)
    local backend = detect_backend(api, env)
    if backend == "klipper" then
        local qdbus = find_qdbus(api)
        assert(api.exec({qdbus, "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.clearClipboardHistory"}), "Failed to clear Klipper history")
        api.exec({qdbus, "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.saveClipboardHistory"})
    elseif backend == "cliphist" then
        assert(api.exec({"cliphist", "wipe"}), "Failed to wipe cliphist history")
    else
        local _, hist_path = load_store(api, env)
        write_json_list(hist_path, {})
    end
    return "Cleared clipboard history (favorites kept)"
end

return {
    list = list_items,
    copy = copy_entry,
    favorite = toggle_favorite,
    delete = delete_entry,
    clear = clear_history,
    _internal = {
        entry_id = entry_id,
        preview_text = preview_text,
        detect_backend = detect_backend,
        parse_cliphist_list = parse_cliphist_list,
        dedup_prepend = dedup_prepend,
        encode_json = encode_json,
        decode_json = decode_json,
    },
}
