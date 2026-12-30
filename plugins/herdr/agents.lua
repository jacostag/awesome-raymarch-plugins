--[[raymarch
name = "Herdr"
description = "List and focus live Herdr coding agents"
symbol = "terminal"

[commands.browse]
name = "Herdr: Agents"
description = "List live Herdr agents"
output = "items"

[commands.focus_agent]
name = "Herdr: Focus Agent"
output = "hide"
hidden = true
]]
-- Select and prioritize live Herdr agents and prepare hc and herdr-app commands.
local function rank(status)
    return ({blocked = 0, done = 1, working = 2})[status] or 3
end

local function stringValue(value)
    if type(value) == "string" then return value end
end

local function agents(list)
    local out = {}
    for _, t in ipairs(type(list.terminals) == "table" and list.terminals or {}) do
        if type(t) == "table" and stringValue(t.address) and (stringValue(t.state) or "live") == "live" then
            local status = stringValue(t.status) or (type(t.status) == "table" and stringValue(t.status.state))
            if status then
                out[#out+1] = {
                    address = t.address, app = stringValue(t.agent) or "agent", status = status,
                    place = stringValue(t.where) or "", cwd = stringValue(t.cwd),
                }
            end
        end
    end
    table.sort(out, function(a, b)
        if rank(a.status) ~= rank(b.status) then return rank(a.status) < rank(b.status) end
        if a.place ~= b.place then return a.place < b.place end
        return a.address < b.address
    end)
    return out
end

local function decode_json(src)
    local pos, len = 1, #src
    local function skip_ws() pos = src:find("[^ \t\r\n]", pos) or (len + 1) end
    local function parse_string()
        pos = pos + 1
        local out = {}
        while pos <= len do
            local ch = src:sub(pos, pos)
            if ch == '"' then pos = pos + 1; return table.concat(out)
            elseif ch == "\\" then
                pos = pos + 1
                local esc = src:sub(pos, pos); pos = pos + 1
                if esc == "u" then
                    local code = tonumber(src:sub(pos, pos + 3), 16)
                    assert(code, "bad unicode escape"); pos = pos + 4
                    out[#out + 1] = utf8.char(code)
                else
                    local map = {['"']='"',['\\']='\\',['/']='/',b='\b',f='\f',n='\n',r='\r',t='\t'}
                    out[#out + 1] = assert(map[esc], "bad escape")
                end
            else
                local n = src:find('["\\]', pos) or (len + 1)
                out[#out + 1] = src:sub(pos, n - 1); pos = n
            end
        end
        error("unterminated string")
    end
    local parse_value
    parse_value = function()
        skip_ws()
        local ch = src:sub(pos, pos)
        if ch == '"' then return parse_string()
        elseif ch == "{" then
            pos = pos + 1; local obj = {}; skip_ws()
            if src:sub(pos, pos) == "}" then pos = pos + 1; return obj end
            while true do
                skip_ws(); local k = parse_string(); skip_ws()
                assert(src:sub(pos, pos) == ":", "expected :"); pos = pos + 1
                obj[k] = parse_value(); skip_ws()
                local sep = src:sub(pos, pos); pos = pos + 1
                if sep == "}" then return obj end
                assert(sep == ",", "expected ,")
            end
        elseif ch == "[" then
            pos = pos + 1; local arr = {}; skip_ws()
            if src:sub(pos, pos) == "]" then pos = pos + 1; return arr end
            while true do
                arr[#arr + 1] = parse_value(); skip_ws()
                local sep = src:sub(pos, pos); pos = pos + 1
                if sep == "]" then return arr end
                assert(sep == ",", "expected ,")
            end
        elseif src:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif src:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif src:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else
            local num = src:match("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
            assert(num and #num > 0, "invalid JSON at " .. pos)
            pos = pos + #num; return tonumber(num)
        end
    end
    local val = parse_value(); skip_ws()
    assert(pos > len, "trailing JSON at " .. pos)
    return val
end

local function browse(_, api)
    if api.exec({"sh", "-c", "command -v hc >/dev/null 2>&1"}) == nil then
        error("hc (Herdr CLI) not found in PATH")
    end
    local raw, err = api.exec({"hc", "ls", "--json"})
    if not raw or raw == "" then error(err or "hc ls --json failed") end
    local rows = {}
    for i, a in ipairs(agents(decode_json(raw))) do
        local title = a.app .. (a.place ~= "" and (" · " .. a.place) or "")
        local detail = a.status .. (a.cwd and (" · " .. a.cwd) or "")
        rows[i] = {
            title = title,
            detail = detail,
            actions = {
                { title = "Focus", command = "plugin:herdr-agents:focus_agent", query = a.address },
                { title = "Copy Address", copy = a.address },
            }
        }
    end
    return rows
end

local function focus_agent(query, api)
    local addr = (query or ""):match("^%s*(.-)%s*$")
    assert(addr ~= "" and not addr:match("^%-"), "Invalid agent address")
    if api.exec({"sh", "-c", "command -v herdr-app >/dev/null 2>&1"}) == nil then
        error("herdr-app not found in PATH")
    end
    local _, err = api.exec({"herdr-app", "do", "agent.focus", "--terminal", addr})
    if err then error("Failed to focus " .. addr .. ": " .. err) end
    return ""
end

return {
    agents = agents,
    rank = rank,
    list = function(_) return {"ls", "--json"} end,
    get = function(t) return {"get", t.address, "--json"} end,
    read = function(t) return {"read", t.address} end,
    send = function(t) return {"send", t.address, t.text} end,
    focus = function(t) return {"do", "agent.focus", "--terminal", t.address} end,
    browse = browse,
    focus_agent = focus_agent,
}
