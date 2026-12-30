--[[raymarch
name = "Taildrop"
description = "List Taildrop targets from Tailscale"
symbol = "paperplane"

[commands.list]
name = "Taildrop: Devices"
description = "List Taildrop-capable Tailscale devices"
output = "items"
]]
-- Parse Taildrop destinations in online-first order and prepare Tailscale file transfers.
local function trim(s)
    return s:match("^%s*(.-)%s*$")
end

local function targets(raw)
    local online, offline = {}, {}
    for line in raw:gmatch("[^\r\n]+") do
        local address, name, note = line:match("^([^\t]*)\t([^\t]*)\t?([^\t]*)")
        if address then
            address, name, note = trim(address), trim(name), trim(note)
            if address ~= "" and not address:find(" ") and name ~= "" then
                local available = not note:match("^offline")
                local group = available and online or offline
                group[#group+1] = {address = address, name = name, note = note, online = available}
            end
        end
    end
    for _, device in ipairs(offline) do online[#online+1] = device end
    return online
end

local function send(input)
    if #input.paths == 0 or input.name == "" or input.name:match("^%-") then return {} end
    local args = {"file", "cp", "--update-interval=0"}
    for _, path in ipairs(input.paths) do args[#args+1] = path end
    args[#args+1] = input.name .. ":"
    return args
end

local function reason(input)
    local last
    for line in (input.stderr .. "\n" .. input.stdout):gmatch("[^\r\n]+") do
        local text = trim(line)
        if text ~= "" and not text:match("^Warning: client version") then last = text end
    end
    return last or "tailscale exited with " .. input.code
end

local function list_devices(_, api)
    local argv = {"tailscale"}
    for _, a in ipairs({"file", "cp", "--targets"}) do argv[#argv + 1] = a end
    local out, err, partial = api.exec(argv)
    if not out then
        local code = tostring(err or ""):match("(%d+)$") or "1"
        error(reason({stdout = partial or "", stderr = tostring(err or ""), code = code}))
    end
    local devices = targets(out)
    local rows = {}
    for _, d in ipairs(devices) do
        local parts = {d.online and "online" or "offline", d.address}
        if d.note ~= "" and d.note ~= "offline" then parts[#parts + 1] = d.note end
        rows[#rows + 1] = {
            title = d.name,
            detail = table.concat(parts, " · "),
            actions = {
                { title = "Copy Address", copy = d.address },
                { title = "Copy Name", copy = d.name },
            }
        }
    end
    return rows
end

return {
    targets = targets, send = send, reason = reason,
    listing = function(_) return {"file", "cp", "--targets"} end,
    list = list_devices,
}
