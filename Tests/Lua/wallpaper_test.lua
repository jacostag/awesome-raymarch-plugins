-- Lua 5.4 tests for plugins/wallpaper/init.lua.
local function same_argv(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local plugin = assert(dofile("plugins/wallpaper/init.lua"))
local internal = plugin._internal

-- Path validation & URI encoding.
assert(internal.valid_path("/home/u/Pictures/wall.png"))
assert(internal.valid_path("/a/b/c.JPEG"))
assert(not internal.valid_path("relative/wall.png"))
assert(not internal.valid_path("/home/u/notes.txt"))
assert(not internal.valid_path("/home/u/bad\n.png"))
assert(internal.file_uri("/home/u/My Wall.png") == "file:///home/u/My%20Wall.png")

-- Backend command selection.
local function make_api(os_name, avail, exec_fn)
    return {
        os = os_name,
        has_exec = function(n) return avail[n] == true end,
        exec = exec_fn or function() return "" end,
    }
end

local kde_cmds = internal.build_apply_commands("/tmp/a.png",
    make_api("linux", { ["plasma-apply-wallpaperimage"] = true, feh = true }),
    { XDG_CURRENT_DESKTOP = "KDE" })
assert(#kde_cmds == 1 and same_argv(kde_cmds[1], {"plasma-apply-wallpaperimage", "--", "/tmp/a.png"}))

local gnome_cmds = internal.build_apply_commands("/tmp/My Wall.jpg",
    make_api("linux", { gsettings = true }),
    { XDG_CURRENT_DESKTOP = "GNOME" })
assert(#gnome_cmds == 2 and gnome_cmds[1][5] == "file:///tmp/My%20Wall.jpg" and gnome_cmds[2][4] == "picture-uri-dark")

local swww_cmds = internal.build_apply_commands("/tmp/a.webp",
    make_api("linux", { swww = true }), {})
assert(#swww_cmds == 1 and same_argv(swww_cmds[1], {"swww", "img", "--", "/tmp/a.webp"}))

local feh_cmds = internal.build_apply_commands("/tmp/a.png",
    make_api("linux", { feh = true }), {})
assert(#feh_cmds == 1 and same_argv(feh_cmds[1], {"feh", "--bg-fill", "--", "/tmp/a.png"}))

local mac_cmds = internal.build_apply_commands("/Users/a/w.heic",
    make_api("macos", { osascript = true }), {})
assert(#mac_cmds == 1 and mac_cmds[1][1] == "osascript")

assert(not internal.build_apply_commands("/tmp/a.png", make_api("linux", {}), {}))

-- Temp dir end-to-end: list, direct path, filter, set, random.
local tmp = assert(io.popen("mktemp -d", "r")):read("l")
local w1, w2 = tmp .. "/sunset.png", tmp .. "/alpine.jpg"
assert(io.open(w1, "w")):close()
assert(io.open(w2, "w")):close()

local env = { HOME = tmp, RAYMARCH_WALLPAPER_DIRS = tmp }
local applied = nil
local stub_api = make_api("linux", { ["plasma-apply-wallpaperimage"] = true }, function(argv)
    if argv[1] == "sh" then return w1 .. "\n" .. w2 .. "\n" .. tmp .. "/ignore.txt\n" end
    applied = argv
    return ""
end)
local rows = plugin.list("", stub_api, { HOME = tmp, RAYMARCH_WALLPAPER_DIRS = tmp, XDG_CURRENT_DESKTOP = "KDE" })
assert(#rows == 2 and rows[1].title == "alpine.jpg" and rows[2].title == "sunset.png")

local direct = plugin.list(w1, stub_api, { HOME = tmp, RAYMARCH_WALLPAPER_DIRS = tmp, XDG_CURRENT_DESKTOP = "KDE" })
assert(direct[1].title == "Set: sunset.png")

local msg = plugin.set(w1, stub_api, { HOME = tmp, RAYMARCH_WALLPAPER_DIRS = tmp, XDG_CURRENT_DESKTOP = "KDE" })
assert(msg == "Wallpaper set: sunset.png" and same_argv(applied, {"plasma-apply-wallpaperimage", "--", w1}))

assert(not pcall(plugin.set, tmp .. "/missing.png", stub_api, env))
assert(not pcall(plugin.set, "-bad.png", stub_api, env))

local rmsg = plugin.random("", stub_api, { HOME = tmp, RAYMARCH_WALLPAPER_DIRS = tmp, XDG_CURRENT_DESKTOP = "KDE" })
assert(rmsg:find("Wallpaper set:", 1, true))

assert(os.execute("rm -rf '" .. tmp .. "'"))
assert(os.execute("RAYMARCH_LUA_FILE='plugins/wallpaper/init.lua' RAYMARCH_COMMAND_ID='plugin:wallpaper:list' RAYMARCH_CHECK=1 lua5.4 lua/runner.lua < plugins/wallpaper/init.lua"))

print("wallpaper_test.lua: ok")
