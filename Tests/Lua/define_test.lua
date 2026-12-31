local mod = assert(dofile("plugins/define/init.lua"))
local d = mod._internal

local sample = '[{'
    .. '"word":"fast",'
    .. '"phonetic":"/fɑːst/",'
    .. '"meanings":[{"partOfSpeech":"adjective","definitions":[{"definition":"Moving quickly.","example":"A fast car."}]}]'
    .. '}]'

local defs = d.parse_definitions(sample)
assert(#defs == 1 and defs[1].title == "Moving quickly." and defs[1].detail:find("adjective", 1, true))

local api = {
    has_exec = function(n) return n == "curl" end,
    exec = function() return sample end,
}
local rows = mod.search("fast", api)
assert(#rows == 1 and rows[1].title == "Moving quickly." and rows[1].actions[1].copy == "Moving quickly.")
assert(not pcall(mod.search, "", api))

print("define_test passed")
