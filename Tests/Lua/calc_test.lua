local mod = assert(dofile("plugins/calc/init.lua"))
local d = mod._internal

assert(d.eval_math("2*(3+4)^2") == 98)
assert(d.eval_math("15% of 240") == 36)
assert(d.eval_math("sqrt(144)") == 12)
assert(d.eval_math("-5 + 10") == 5)
assert(not pcall(d.eval_math, "os.execute('id')"))

assert(math.abs(d.convert_unit(1, "mi", "km") - 1.609344) < 1e-6)
assert(math.abs(d.convert_unit(100, "c", "f") - 212) < 1e-6)
assert(d.convert_unit(1, "gb", "mb") == 1024)

local fx = d.parse_fx_rates('{"base":"USD","rates":{"EUR":0.9,"GBP":0.8}}')
assert(fx and fx.EUR == 0.9 and fx.USD == 1.0)

local tmp = os.tmpname()
os.remove(tmp)
assert(os.execute("mkdir -p " .. tmp))
local api = {
    has_exec = function(n) return n == "curl" end,
    exec = function() return '{"base":"USD","rates":{"EUR":0.9,"GBP":0.8}}' end,
}
local rows = mod.eval("100 USD to EUR", api, { HOME = tmp, XDG_CACHE_HOME = tmp })
assert(#rows == 1 and rows[1].title == "90.00 EUR")

local mrows = mod.eval("2 + 2", api, { HOME = tmp })
assert(#mrows == 1 and mrows[1].title == "4")
os.execute("rm -rf " .. tmp)

print("calc_test passed")
