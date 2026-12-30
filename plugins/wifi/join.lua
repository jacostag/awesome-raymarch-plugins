--[[raymarch
name = "Wi-Fi"
description = "List and connect to Wi-Fi networks"
symbol = "wifi"

[commands.networks]
name = "Wi-Fi: List"
description = "List nearby Wi-Fi networks via NetworkManager"
output = "items"

[commands.connect]
name = "Wi-Fi: Connect"
output = "notify"
hidden = true
]]
-- Select the strongest access point per SSID and order networks for the join panel.
local function list(networks)
    local best, order = {}, {}
    for i, network in ipairs(networks) do
        local name = network.ssid
        if name ~= "" then
            local previous = best[name]
            if not previous or network.rssi > networks[previous].rssi then
                best[name] = i
            end
        end
    end
    for _, i in pairs(best) do
        order[#order + 1] = i
    end
    table.sort(order, function(i, j)
        local a, b = networks[i], networks[j]
        if a.current ~= b.current then return a.current end
        if a.known ~= b.known then return a.known end
        -- Group by 10 dBm so small signal fluctuations don't shuffle the rows.
        local x, y = a.rssi // 10, b.rssi // 10
        if x ~= y then return x > y end
        return a.nameOrder < b.nameOrder
    end)
    return order
end

local function split_nmcli(line)
    local placeholder = "\0"
    local escaped = line:gsub("\\:", placeholder)
    local fields = {}
    local start = 1
    while true do
        local pos = escaped:find(":", start, true)
        if not pos then
            fields[#fields + 1] = escaped:sub(start):gsub(placeholder, ":")
            break
        end
        fields[#fields + 1] = escaped:sub(start, pos - 1):gsub(placeholder, ":")
        start = pos + 1
    end
    return fields
end

local function list_networks(_, api)
    local known = {}
    local conn_raw = api.exec({"nmcli", "-t", "-f", "NAME,TYPE", "connection", "show"}) or ""
    for line in conn_raw:gmatch("[^\r\n]+") do
        local f = split_nmcli(line)
        if f[1] and f[2] and f[2]:find("wireless", 1, true) then
            known[f[1]] = true
        end
    end
    local wifi_raw, err = api.exec({"nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list"})
    if not wifi_raw then error(err or "nmcli failed") end
    local networks = {}
    for line in wifi_raw:gmatch("[^\r\n]+") do
        local f = split_nmcli(line)
        local in_use, ssid, sig_s, sec = f[1] or "", f[2] or "", f[3] or "0", f[4] or ""
        if ssid ~= "" then
            local sig = tonumber(sig_s) or 0
            local rssi = math.floor(sig / 2) - 100
            networks[#networks + 1] = {
                ssid = ssid,
                signal = sig,
                rssi = rssi,
                security = sec ~= "" and sec or "open",
                current = in_use == "*",
                known = known[ssid] == true,
                nameOrder = ssid:lower(),
            }
        end
    end
    local order = list(networks)
    local rows = {}
    for i, idx in ipairs(order) do
        local n = networks[idx]
        local tags = {}
        if n.current then tags[#tags + 1] = "connected"
        elseif n.known then tags[#tags + 1] = "saved" end
        tags[#tags + 1] = tostring(n.signal) .. "%"
        tags[#tags + 1] = n.security
        rows[i] = {
            title = n.ssid,
            detail = table.concat(tags, " · "),
            actions = {
                { title = "Connect", command = "plugin:wifi-join:connect", query = n.ssid },
                { title = "Copy SSID", copy = n.ssid },
            }
        }
    end
    return rows
end

local function connect(query, api)
    local ssid = (query or ""):match("^%s*(.-)%s*$")
    assert(ssid ~= "" and not ssid:match("^%-") and not ssid:find("[%c]"), "Invalid SSID")
    local _, err = api.exec({"nmcli", "dev", "wifi", "connect", "--", ssid})
    if err then error("Failed to connect to " .. ssid .. ": " .. err) end
    return "Connected to " .. ssid
end

return { list = list, networks = list_networks, connect = connect }
