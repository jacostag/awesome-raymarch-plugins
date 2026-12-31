--[[raymarch
name = "Processes"
description = "List running processes sorted by CPU usage"
symbol = "cpu"

[commands.list]
name = "Processes: List"
description = "List running processes sorted by CPU usage"
output = "items"

[commands.kill]
name = "Processes: Kill"
description = "Send SIGTERM to a process by PID"
output = "notify"
confirm = true
hidden = true

[commands.kill_force]
name = "Processes: Force Kill"
description = "Send SIGKILL to a process by PID"
output = "notify"
confirm = true
hidden = true
]]
-- Parse C-locale ps snapshots, rank by CPU use and search by process name or PID.
local function parse(input)
    local rows = {}
    for line in input.raw:gmatch("[^\r\n]+") do
        local pid, cpu, rss, identity = line:match("^%s*(%+?%d+)%s+(%S+)%s+(%+?%d+)%s+(.+)$")
        if identity then
            pid, cpu, rss = tonumber(pid), tonumber(cpu), tonumber(rss)
            identity = identity:gsub("%s+$", "")
            local command = identity:match("^%S+%s+%S+%s+%S+%s+%S+%s+%S+%s+(.+)$")
            local name = command and command:match("([^/]+)/*$")
            if name and pid > 0 and pid <= 2147483647 and cpu and cpu >= 0 and cpu < math.huge
                and math.type(rss) == "integer" then
                rows[#rows + 1] = {pid = pid, cpu = cpu, residentKiB = rss, identity = identity, name = name}
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.cpu == b.cpu then return a.pid < b.pid end
        return a.cpu > b.cpu
    end)
    return rows
end

local function filter(input)
    local indices = {}
    for i, row in ipairs(input.rows) do
        if row.name:find(input.query, 1, true) or tostring(row.pid):find(input.query, 1, true) then
            indices[#indices + 1] = i
        end
    end
    return indices
end

local function list_items(query, api)
    local raw, err = api.exec({"env", "LC_ALL=C", "ps", "-axo", "pid=,pcpu=,rss=,lstart=,comm="})
    if not raw then error(err or "ps failed") end
    local rows = parse({raw = raw})
    local q = (query or ""):match("^%s*(.-)%s*$")
    local indices = q ~= "" and filter({rows = rows, query = q}) or nil
    local out = {}
    local limit = 1000
    local function push(row)
        if #out >= limit then return end
        local pid = tostring(row.pid)
        out[#out + 1] = {
            title = row.name,
            detail = string.format("%.1f%% CPU · %.1f MiB · PID %s", row.cpu, row.residentKiB / 1024, pid),
            actions = {
                { title = "Copy PID", copy = pid },
                { title = "Kill Process", command = "plugin:macos-procs:kill", query = pid },
                { title = "Force Kill (SIGKILL)", command = "plugin:macos-procs:kill_force", query = pid },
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

local function parse_pid(query)
    local raw = (query or ""):match("^%s*(.-)%s*$")
    local pid = raw:match("^%d+$") and tonumber(raw) or nil
    assert(pid and pid > 0 and pid <= 2147483647, "Invalid PID: " .. raw)
    return tostring(math.tointeger(pid))
end

local function kill_pid(query, api)
    local pid = parse_pid(query)
    local _, err = api.exec({"kill", "--", pid})
    if err then error("Failed to kill PID " .. pid .. ": " .. err) end
    return "Sent SIGTERM to PID " .. pid
end

local function kill_force_pid(query, api)
    local pid = parse_pid(query)
    local _, err = api.exec({"kill", "-KILL", "--", pid})
    if err then error("Failed to force kill PID " .. pid .. ": " .. err) end
    return "Sent SIGKILL to PID " .. pid
end

return {parse = parse, filter = filter, list = list_items, kill = kill_pid, kill_force = kill_force_pid}
