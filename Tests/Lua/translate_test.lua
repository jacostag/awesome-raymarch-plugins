local mod = assert(dofile("plugins/translate/init.lua"))
local d = mod._internal

local sl, tl, text = d.parse_query("es: hello world", "en")
assert(sl == "auto" and tl == "es" and text == "hello world")

sl, tl, text = d.parse_query("en>fr good morning", "en")
assert(sl == "en" and tl == "fr" and text == "good morning")

sl, tl, text = d.parse_query("bonjour", "en")
assert(sl == "auto" and tl == "en" and text == "bonjour")

local tr, det = d.parse_response('[[["hola mundo","hello world",null,null,1]],null,"en"]')
assert(tr == "hola mundo" and det == "en")

local api = {
    has_exec = function(n) return n == "curl" end,
    exec = function() return '[[["bonjour","hello",null,null,1]],null,"en"]' end,
}
local rows = mod.translate("fr: hello", api, { HOME = "/tmp" })
assert(#rows == 1 and rows[1].title == "bonjour" and rows[1].actions[1].copy == "bonjour")

print("translate_test passed")
