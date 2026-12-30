--[[raymarch
name = "Listening Ports"
description = "List listening TCP ports"
symbol = "network"

[commands.list]
name = "Ports: List"
description = "List local listening TCP ports"
output = "items"
]]
-- Read lsof -F0fpcPn records, collapse duplicate local listeners and search the sorted list.
local function parse(input)
    local rows, seen = {}, {}
    local pid, name
    for record in input.raw:gmatch("[^\n]+") do
        local first = record:match("[^%z]+")
        local kind = first and first:sub(1, 1)
        if kind == "p" then
            pid = tonumber(first:match("^p(%+?%d+)$") or "")
            name = record:match("%zc([^%z]*)")
        elseif kind == "f" and pid and pid > 0 and pid <= 2147483647 and name and name ~= "" then
            local transport = record:match("%zP([^%z]*)")
            local endpoint = record:match("%zn([^%z]*)")
            local port = endpoint and tonumber(endpoint:match(":(%+?%d+)$") or "")
            if (transport == "TCP" or transport == "UDP") and port and port > 0 and port <= 65535
                and not endpoint:find("->", 1, true) then
                local key = table.concat({pid, transport, port, name}, ":")
                if not seen[key] then
                    seen[key] = true
                    rows[#rows + 1] = {pid = pid, name = name, transport = transport, port = port}
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.port ~= b.port then return a.port < b.port end
        if a.transport ~= b.transport then return a.transport < b.transport end
        if a.pid ~= b.pid then return a.pid < b.pid end
        return a.name < b.name
    end)
    return rows
end

local function filter(input)
    local indices, query = {}, input.query
    local number = query:match("^%+?%d+$") and tonumber(query)
    for i, row in ipairs(input.rows) do
        local match
        if number and number <= 65535 then
            match = row.port == number
        else
            match = row.name:find(query, 1, true) or row.transport:lower():find(query, 1, true)
        end
        if match then indices[#indices + 1] = i end
    end
    return indices
end

local function list_items(query, api)
    -- -F0fpcPn ensures Linux lsof emits the f<fd> field that parse() expects.
    local raw, err = api.exec({"env", "LC_ALL=C", "lsof", "-nP", "-iTCP", "-sTCP:LISTEN", "-F0fpcPn"})
    if not raw then error(err or "lsof failed") end
    local rows = parse({raw = raw})
    local q = (query or ""):match("^%s*(.-)%s*$")
    local indices = q ~= "" and filter({rows = rows, query = q}) or nil
    local out = {}
    local function push(row)
        local p = tostring(row.port)
        local pid = tostring(row.pid)
        out[#out + 1] = {
            title = row.name .. ":" .. p,
            detail = row.transport .. " · PID " .. pid,
            actions = {
                { title = "Copy Port", copy = p },
                { title = "Copy PID", copy = pid },
            }
        }
    end
    if indices then
        for _, i in ipairs(indices) do push(rows[i]) end
    else
        for _, row in ipairs(rows) do push(row) end
    end
    return out
end

return {parse = parse, filter = filter, list = list_items}
