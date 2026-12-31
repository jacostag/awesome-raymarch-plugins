--[[raymarch
name = "Define"
description = "Look up word definitions via dictionaryapi.dev"
symbol = "book"

[commands.search]
name = "Define: Word"
description = "Look up definitions for an English word"
argument = "Word"
output = "items"
]]

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function has_exec(name, api)
    if api and api.has_exec then return api.has_exec(name) end
    return api.exec({"sh", "-c", 'command -v -- "$1" >/dev/null 2>&1', "_", name}) ~= nil
end

local function url_encode(s)
    return (s:gsub("[^A-Za-z0-9%-_%.~]", function(c)
        return string.format("%%%02X", c:byte())
    end))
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
                local esc = src:sub(pos + 1, pos + 1)
                if esc == "u" then
                    local hex = src:sub(pos + 2, pos + 5)
                    local cp = tonumber(hex, 16)
                    if cp then out[#out + 1] = utf8.char(cp) end
                    pos = pos + 6
                else
                    local map = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
                    out[#out + 1] = map[esc] or esc
                    pos = pos + 2
                end
            else
                out[#out + 1] = ch
                pos = pos + 1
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
        while pos <= len do
            arr[#arr + 1] = parse_value()
            skip_ws()
            local ch = src:sub(pos, pos)
            if ch == "]" then pos = pos + 1; return arr end
            if ch ~= "," then fail("expected , or ]") end
            pos = pos + 1
        end
        fail("unterminated array")
    end
    local function parse_object()
        pos = pos + 1
        local obj = {}
        skip_ws()
        if src:sub(pos, pos) == "}" then pos = pos + 1; return obj end
        while pos <= len do
            skip_ws()
            if src:sub(pos, pos) ~= '"' then fail("expected key") end
            local k = parse_string()
            skip_ws()
            if src:sub(pos, pos) ~= ":" then fail("expected :") end
            pos = pos + 1
            obj[k] = parse_value()
            skip_ws()
            local ch = src:sub(pos, pos)
            if ch == "}" then pos = pos + 1; return obj end
            if ch ~= "," then fail("expected , or }") end
            pos = pos + 1
        end
        fail("unterminated object")
    end
    parse_value = function()
        skip_ws()
        local ch = src:sub(pos, pos)
        if ch == '"' then return parse_string()
        elseif ch == "{" then return parse_object()
        elseif ch == "[" then return parse_array()
        elseif src:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif src:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif src:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else
            local num = src:match("^%-?%d+%.?%d*[eE]?[%+%-]?%d*", pos)
            if num and num ~= "" then pos = pos + #num; return tonumber(num) end
            fail("unexpected token")
        end
    end
    return parse_value()
end

local function parse_definitions(raw)
    local ok, data = pcall(decode_json, raw or "")
    if not ok or type(data) ~= "table" or type(data[1]) ~= "table" then return {} end
    local rows = {}
    for _, entry in ipairs(data) do
        local phonetic = entry.phonetic or ""
        if phonetic == "" and type(entry.phonetics) == "table" then
            for _, p in ipairs(entry.phonetics) do
                if type(p) == "table" and p.text and p.text ~= "" then
                    phonetic = p.text
                    break
                end
            end
        end
        if type(entry.meanings) == "table" then
            for _, m in ipairs(entry.meanings) do
                local pos = m.partOfSpeech or ""
                if type(m.definitions) == "table" then
                    for _, d in ipairs(m.definitions) do
                        if d.definition and d.definition ~= "" then
                            local detail = pos
                            if phonetic ~= "" then detail = detail .. " · " .. phonetic end
                            if d.example and d.example ~= "" then
                                detail = detail .. ' · "' .. d.example .. '"'
                            end
                            rows[#rows + 1] = {
                                title = d.definition,
                                detail = detail,
                            }
                            if #rows >= 25 then return rows end
                        end
                    end
                end
            end
        end
    end
    return rows
end

local function search_cmd(query, api)
    local word = trim(query)
    assert(word ~= "" and not word:match("^%-") and not word:find("[%c]"), "Enter a word to define")
    local encoded = url_encode(word)
    local browser_url = "https://en.wiktionary.org/wiki/" .. encoded
    if not has_exec("curl", api) then
        return {
            {
                title = "Open \"" .. word .. "\" in Wiktionary",
                detail = "Install curl for inline definitions",
                symbol = "book",
                url = browser_url,
                actions = { { title = "Open in Browser", url = browser_url } },
            },
        }
    end
    local raw = api.exec({"curl", "-fsSL", "--max-time", "5", "--max-filesize", "1048576", "--", "https://api.dictionaryapi.dev/api/v2/entries/en/" .. encoded})
    local defs = parse_definitions(raw)
    if #defs == 0 then
        return {
            {
                title = "No definition found for \"" .. word .. "\"",
                detail = "Open in Wiktionary",
                symbol = "book",
                url = browser_url,
                actions = { { title = "Open in Wiktionary", url = browser_url } },
            },
        }
    end
    local out = {}
    for _, d in ipairs(defs) do
        out[#out + 1] = {
            title = d.title,
            detail = d.detail,
            symbol = "book",
            actions = {
                { title = "Copy Definition", copy = d.title },
                { title = "Open in Wiktionary", url = browser_url },
            },
        }
    end
    return out
end

return {
    search = search_cmd,
    _internal = { parse_definitions = parse_definitions },
}
