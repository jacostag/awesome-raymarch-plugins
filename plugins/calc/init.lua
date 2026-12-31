--[[raymarch
name = "Calculator"
description = "Math evaluator, unit converter, and live currency converter"
symbol = "equal.square"

[commands.eval]
name = "Calculator: Evaluate"
description = "Evaluate math, convert units, or convert currencies (e.g. '2*(3+4)', '5 mi to km', '100 USD to EUR')"
argument = "Expression"
output = "items"
]]

local CACHE_TTL = 43200 -- 12 hours

local FALLBACK_FX = {
    USD = 1.0, EUR = 0.92, GBP = 0.79, JPY = 155.0, CAD = 1.40, AUD = 1.54,
    CHF = 0.88, CNY = 7.25, MXN = 20.1, BRL = 5.8, INR = 84.5, COP = 4350.0,
}

local UNITS = {
    -- length (base: meter)
    m = { group = "len", factor = 1 }, mm = { group = "len", factor = 0.001 },
    cm = { group = "len", factor = 0.01 }, km = { group = "len", factor = 1000 },
    ["in"] = { group = "len", factor = 0.0254 }, ft = { group = "len", factor = 0.3048 },
    yd = { group = "len", factor = 0.9144 }, mi = { group = "len", factor = 1609.344 },
    -- mass (base: gram)
    g = { group = "mass", factor = 1 }, mg = { group = "mass", factor = 0.001 },
    kg = { group = "mass", factor = 1000 }, oz = { group = "mass", factor = 28.349523125 },
    lb = { group = "mass", factor = 453.59237 }, lbs = { group = "mass", factor = 453.59237 },
    -- data (base: byte, SI/binary standard)
    b = { group = "data", factor = 1 }, kb = { group = "data", factor = 1024 },
    mb = { group = "data", factor = 1024 ^ 2 }, gb = { group = "data", factor = 1024 ^ 3 },
    tb = { group = "data", factor = 1024 ^ 4 },
    -- time (base: second)
    s = { group = "time", factor = 1 }, sec = { group = "time", factor = 1 },
    min = { group = "time", factor = 60 }, h = { group = "time", factor = 3600 },
    hr = { group = "time", factor = 3600 }, d = { group = "time", factor = 86400 },
    day = { group = "time", factor = 86400 },
    -- volume (base: liter)
    l = { group = "vol", factor = 1 }, ml = { group = "vol", factor = 0.001 },
    gal = { group = "vol", factor = 3.785411784 }, qt = { group = "vol", factor = 0.946352946 },
    cup = { group = "vol", factor = 0.2365882365 }, floz = { group = "vol", factor = 0.0295735296 },
}

local FUNCS = {
    sqrt = math.sqrt, abs = math.abs, floor = math.floor, ceil = math.ceil,
    round = function(x) return math.floor(x + 0.5) end,
    sin = math.sin, cos = math.cos, tan = math.tan,
    log = math.log10 or function(x) return math.log(x, 10) end,
    ln = math.log,
}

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

local function fmt_num(n)
    if n == math.floor(n) and math.abs(n) < 1e15 then
        return tostring(math.tointeger(n) or string.format("%.0f", n))
    end
    local s = string.format("%.6f", n):gsub("0+$", ""):gsub("%.$", "")
    return s
end

-- Safe recursive-descent arithmetic evaluator (never uses load/loadstring).
local function eval_math(expr)
    local s = trim(expr):gsub(",", "")
    -- Support "15% of 240"
    local pct, base = s:match("^([%d%.]+)%%%s+of%s+([%d%.]+)$")
    if pct and base then
        return tonumber(pct) * 0.01 * tonumber(base)
    end
    local pos, len = 1, #s
    local function skip()
        while pos <= len and s:sub(pos, pos):match("%s") do pos = pos + 1 end
    end
    local parse_expr
    local function parse_primary()
        skip()
        local ch = s:sub(pos, pos)
        if ch == "(" then
            pos = pos + 1
            local v = parse_expr()
            skip()
            if s:sub(pos, pos) ~= ")" then error("Missing closing ')'") end
            pos = pos + 1
            return v
        end
        local ident = s:match("^([A-Za-z_][A-Za-z0-9_]*)", pos)
        if ident then
            local low = ident:lower()
            pos = pos + #ident
            if low == "pi" then return math.pi end
            if low == "e" then return math.exp(1) end
            local fn = FUNCS[low]
            if not fn then error("Unknown function: " .. ident) end
            skip()
            if s:sub(pos, pos) ~= "(" then error("Expected '(' after " .. ident) end
            pos = pos + 1
            local arg = parse_expr()
            skip()
            if s:sub(pos, pos) ~= ")" then error("Missing closing ')'") end
            pos = pos + 1
            return fn(arg)
        end
        local num = s:match("^(%d+%.?%d*)", pos) or s:match("^(%.%d+)", pos)
        if not num then error("Expected number at position " .. pos) end
        pos = pos + #num
        local v = tonumber(num)
        skip()
        if s:sub(pos, pos) == "%" then
            pos = pos + 1
            v = v * 0.01
        end
        return v
    end
    local function parse_unary()
        skip()
        local ch = s:sub(pos, pos)
        if ch == "-" then pos = pos + 1; return -parse_unary() end
        if ch == "+" then pos = pos + 1; return parse_unary() end
        return parse_primary()
    end
    local function parse_power()
        local left = parse_unary()
        skip()
        if s:sub(pos, pos) == "^" then
            pos = pos + 1
            return left ^ parse_power()
        end
        return left
    end
    local function parse_term()
        local left = parse_power()
        while true do
            skip()
            local ch = s:sub(pos, pos)
            if ch == "*" then pos = pos + 1; left = left * parse_power()
            elseif ch == "/" then
                pos = pos + 1
                local r = parse_power()
                if r == 0 then error("Division by zero") end
                left = left / r
            elseif ch == "%" then pos = pos + 1; left = left % parse_power()
            else break end
        end
        return left
    end
    parse_expr = function()
        local left = parse_term()
        while true do
            skip()
            local ch = s:sub(pos, pos)
            if ch == "+" then pos = pos + 1; left = left + parse_term()
            elseif ch == "-" then pos = pos + 1; left = left - parse_term()
            else break end
        end
        return left
    end
    local val = parse_expr()
    skip()
    if pos <= len then error("Unexpected token at: " .. s:sub(pos)) end
    return val
end

local function convert_temp(val, from, to)
    local c
    if from == "c" then c = val
    elseif from == "f" then c = (val - 32) * 5 / 9
    elseif from == "k" then c = val - 273.15
    else return nil end
    if to == "c" then return c
    elseif to == "f" then return c * 9 / 5 + 32
    elseif to == "k" then return c + 273.15 end
    return nil
end

local function convert_unit(val, from, to)
    from, to = from:lower(), to:lower()
    if (from == "c" or from == "f" or from == "k") and (to == "c" or to == "f" or to == "k") then
        return convert_temp(val, from, to)
    end
    local u1, u2 = UNITS[from], UNITS[to]
    if u1 and u2 and u1.group == u2.group then
        return val * u1.factor / u2.factor
    end
    return nil
end

local function parse_fx_rates(raw)
    local rates = { USD = 1.0 }
    local count = 0
    local block = (raw or ""):match('"rates"%s*:%s*(%b{})')
    if not block then return nil end
    for code, rate in block:gmatch('"([A-Z][A-Z][A-Z])"%s*:%s*([%d%.]+)') do
        rates[code] = tonumber(rate)
        count = count + 1
    end
    return count > 0 and rates or nil
end

local function cache_path(env)
    local home = env_get(env, "HOME") or ""
    local cache = env_get(env, "XDG_CACHE_HOME")
    if not cache or cache == "" then cache = home .. "/.cache" end
    return cache .. "/raymarch/fx-rates.json"
end

local function load_fx(api, env)
    local path = cache_path(env)
    local now = os.time()
    local f = io.open(path, "r")
    if f then
        local raw = f:read("a") or ""
        f:close()
        local ts, body = raw:match("^(%d+)\n(.*)$")
        if ts and now - tonumber(ts) < CACHE_TTL then
            local rates = parse_fx_rates(body)
            if rates then return rates, "cached frankfurter.app" end
        end
    end
    if has_exec("curl", api) then
        local raw = api.exec({"curl", "-fsSL", "--max-time", "4", "--max-filesize", "1048576", "--", "https://api.frankfurter.app/latest?from=USD"})
        local rates = parse_fx_rates(raw)
        if rates then
            local dir = path:match("^(.*)/[^/]+$")
            if dir then os.execute("mkdir -p -- " .. "'" .. dir:gsub("'", "'\\''") .. "'") end
            local wf = io.open(path, "w")
            if wf then
                wf:write(tostring(now), "\n", raw)
                wf:close()
            end
            return rates, "live frankfurter.app"
        end
    end
    return FALLBACK_FX, "offline approx."
end

local function eval_cmd(query, api, env)
    local q = trim(query)
    if q == "" then
        return {
            {
                title = "Type an expression or conversion",
                detail = "Examples: 2*(3+4)^2 · 15% of 240 · 5 mi to km · 100 USD to EUR",
                symbol = "equal.square",
            },
        }
    end

    local num_s, from, to = q:match("^([%-]?%d+%.?%d*)%s*([A-Za-z]+)%s+[tTiI][oOnN]%s+([A-Za-z]+)$")
    if num_s and from and to then
        local val = tonumber(num_s)
        local u_res = convert_unit(val, from, to)
        if u_res then
            local out = fmt_num(u_res)
            return {
                {
                    title = out .. " " .. to,
                    detail = q,
                    symbol = "equal.square",
                    actions = { { title = "Copy Result", copy = out } },
                },
            }
        end
        local c1, c2 = from:upper(), to:upper()
        if #c1 == 3 and #c2 == 3 then
            local rates, source = load_fx(api, env)
            if rates[c1] and rates[c2] then
                local conv = (val / rates[c1]) * rates[c2]
                local out = string.format("%.2f", conv)
                return {
                    {
                        title = out .. " " .. c2,
                        detail = string.format("%s %s = %s %s (%s)", num_s, c1, out, c2, source),
                        symbol = "dollarsign.circle",
                        actions = { { title = "Copy Result", copy = out } },
                    },
                }
            end
        end
    end

    local ok, res = pcall(eval_math, q)
    assert(ok, "Could not evaluate: " .. tostring(res))
    local out = fmt_num(res)
    return {
        {
            title = out,
            detail = q,
            symbol = "equal.square",
            actions = { { title = "Copy Result", copy = out } },
        },
    }
end

return {
    eval = eval_cmd,
    _internal = {
        eval_math = eval_math,
        convert_unit = convert_unit,
        parse_fx_rates = parse_fx_rates,
    },
}
