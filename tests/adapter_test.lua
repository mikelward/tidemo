-- hs_adapter.lua can't run outside Hammerspoon, but one thing about it can
-- be checked here: its constructor defines each function once. A second
-- definition of a name replaces the first for every caller, as a helper
-- opener once took the place of the launcher's open_app(path, env).

local t = require("t")

local function definitions(path)
    local f = assert(io.open(path))
    local seen, twice = {}, {}
    local n = 0
    for line in f:lines() do
        n = n + 1
        local code = line:gsub("%-%-.*$", "")
        local name = code:match("^%s*function%s+a%.([%w_]+)%s*%(") or code:match("^%s*a%.([%w_]+)%s*=%s*function")
        if name then
            if seen[name] then
                twice[#twice + 1] = name .. " (lines " .. seen[name] .. " and " .. n .. ")"
            else
                seen[name] = n
            end
        end
    end
    f:close()
    return seen, twice
end

t.test("the adapter defines each of its functions once", function()
    local seen, twice = definitions("hammerspoon/tide/hs_adapter.lua")
    t.eq(next(seen) ~= nil, true, "found the adapter's functions")
    t.eq(twice, {})
end)

-- The window filter's events, against a stand-in hs.window.filter: a
-- stand-in window of `pid` titled `title`.
local function watched()
    local s = { changes = 0, focused = {} }
    local subs = {}
    _G.hs = {
        processInfo = { processID = 42 },
        window = {
            filter = {
                ignoreAlways = {},
                windowCreated = "created", windowDestroyed = "destroyed", windowHidden = "hidden",
                windowUnhidden = "unhidden", windowFullscreened = "fullscreened",
                windowUnfullscreened = "unfullscreened", windowFocused = "focused", windowMoved = "moved",
                windowMinimized = "minimized", windowUnminimized = "unminimized",
                windowTitleChanged = "retitled",
                new = function()
                    return {
                        setDefaultFilter = function() end,
                        subscribe = function(_, events, fn)
                            for _, e in ipairs(type(events) == "table" and events or { events }) do
                                subs[e] = fn
                            end
                        end,
                    }
                end,
            },
        },
        screen = { watcher = { new = function() return { start = function() end } end } },
    }
    package.loaded["tide.hs_adapter"] = nil
    require("tide.hs_adapter").watch(function()
        s.changes = s.changes + 1
    end, function(id)
        s.focused[#s.focused + 1] = id
    end, function() end, function() end, function() end, function() end)
    function s.fire(event, pid, title, id)
        subs[event]({
            pid = function() return pid end,
            title = function() return title end,
            id = function() return id end,
        }, "app", event)
    end
    function s.fire_nil(event)
        subs[event](nil, "app", event)
    end
    return s
end

t.test("tide's own windows showing, hiding and taking focus are no news to the window manager", function()
    local s = watched()
    s.fire("created", 42, "tide launcher", 1)
    s.fire("destroyed", 42, "tide launcher", 1)
    s.fire("focused", 42, "tide launcher", 1)
    -- The switcher is an hs.chooser, with no title.
    s.fire("focused", 42, "", 2)
    t.eq(s.changes, 0)
    t.eq(s.focused, {})
end)

t.test("the window filters never look at Hammerspoon's own windows at all", function()
    watched()
    t.eq(hs.window.filter.ignoreAlways.Hammerspoon, true)
end)

t.test("other apps' windows still are", function()
    local s = watched()
    s.fire("created", 7, "tide launcher", 4)
    s.fire("focused", 7, "Notes", 5)
    t.eq(s.changes, 1)
    t.eq(s.focused, { 5 })
end)

-- The adapter itself, against a stand-in hs: stand-in windows `ids`, which
-- the window filter watches, and `stacked`, the window server's on-screen
-- list front to back, each { id, layer, frame, pid, name } (Hammerspoon's
-- pid is 42). hs.window.orderedWindows()
-- lists only the watched windows of apps with a Dock icon, `docked` (its
-- visibleWindows() skips app:kind() 0, as Hammerspoon's own window.lua
-- does).
local function stood(ids, stacked, docked)
    local wins = {}
    for _, id in ipairs(ids) do
        wins[#wins + 1] = { id = function() return id end }
    end
    _G.hs = {
        processInfo = { processID = 42 },
        axuielement = { systemWideElement = function() return { setTimeout = function() end } end },
        task = { new = function() end },
        logger = { new = function() return { i = function() end } end },
        window = {
            filter = {
                new = function()
                    return {
                        setDefaultFilter = function() end,
                        getWindows = function() return wins end,
                    }
                end,
            },
            _orderedwinids = function()
                local out = {}
                for _, w in ipairs(stacked) do
                    out[#out + 1] = w.id
                end
                return out
            end,
            list = function()
                local out = {}
                for _, w in ipairs(stacked) do
                    local f = w.frame or { x = 0, y = 0, w = 100, h = 100 }
                    out[#out + 1] = {
                        kCGWindowNumber = w.id, kCGWindowLayer = w.layer or 0, kCGWindowAlpha = 1,
                        kCGWindowOwnerPID = w.pid or 100, kCGWindowName = w.name,
                        kCGWindowBounds = { X = f.x, Y = f.y, Width = f.w, Height = f.h },
                    }
                end
                return out
            end,
            orderedWindows = function()
                local out = {}
                for _, w in ipairs(stacked) do
                    if docked[w.id] then
                        out[#out + 1] = { id = function() return w.id end }
                    end
                end
                return out
            end,
        },
    }
    package.loaded["tide.hs_adapter"] = nil
    local a = require("tide.hs_adapter").new()
    a.windows()
    return a
end

-- A window of an app with no Dock icon (a menu bar app's settings, which
-- tiles unless a rule floats it) must still count as in front: focus
-- follows mouse reads this order to leave a tile under a float alone.
t.test("the stacking order lists the windows of apps with no Dock icon", function()
    -- 7 is a menu bar app's window, floated by a rule, in front of tile 5.
    -- 99 is the menu bar, at its own level, above the Dock's.
    local a = stood({ 5, 6, 7 }, { { id = 99, layer = 24 }, { id = 7 }, { id = 5 }, { id = 6 } },
        { [5] = true, [6] = true })
    t.eq(a.ordered(), { 7, 5, 6 })
end)

-- The window manager on the fake, with one tile, reading the stacking
-- order, and the frames of windows the fake doesn't know, through the real
-- adapter over the stand-in: `above` is the window server's list in front
-- of the tile.
local function over_tile(above)
    local fake = require("fake")
    local wm_mod = require("tide.wm")
    local a = fake.new()
    a.add(5, {})
    local wm = wm_mod.new(a, {})
    wm:sync()
    wm:retile()
    local tile = a.wins[5].frame
    local stacked = {}
    for _, w in ipairs(above(tile)) do
        stacked[#stacked + 1] = w
    end
    stacked[#stacked + 1] = { id = 5, frame = tile }
    local real = stood({ 5 }, stacked, { [5] = true })
    a.ordered = real.ordered
    local fake_state = a.state
    function a.state(id)
        return fake_state(id) or real.state(id)
    end
    return a, wm, tile
end

-- Hammerspoon's console is watched by no filter, and floats at its own
-- level. Over a tile, it's what's under the pointer, so Super+drag,
-- Super+right-drag and Super+middle-click leave the tile alone.
t.test("Hammerspoon's console over a tile stops a Super+drag from grabbing the tile", function()
    local console
    local a, wm, tile = over_tile(function(tile)
        console = { x = tile.x + 100, y = tile.y + 100, w = 400, h = 300 }
        return { { id = 77, layer = 3, pid = 42, name = "Hammerspoon Console", frame = console } }
    end)
    t.eq(a.ordered(), { 77, 5 })
    t.eq(wm:window_at(console.x + 10, console.y + 10), nil)
    t.eq(wm:grab("move", console.x + 10, console.y + 10), nil, "the drag grabs nothing")
    t.eq(wm:window_at(tile.x + 10, tile.y + 10), 5, "the tile's uncovered part is still the tile")
end)

-- tide's own drawing is click-through: the dim over the inactive
-- windows (a canvas the size of the display, with a hole where the focused
-- window is), the drag outline, the bar's tips. None of it is a window
-- over the tiles.
t.test("the dim and tide's other drawing don't stop a Super+drag from grabbing a tile", function()
    local a, wm, tile = over_tile(function(tile)
        return {
            { id = 80, layer = 1, pid = 42, frame = { x = 0, y = 0, w = 1920, h = 1080 } }, -- the dim
            { id = 81, layer = 3, pid = 42, name = "", frame = { x = tile.x, y = tile.y, w = 300, h = 300 } },
            { id = 82, layer = 0, pid = 42, name = "tide launcher", frame = tile },
        }
    end)
    t.eq(a.ordered(), { 5 })
    t.eq(wm:window_at(tile.x + 10, tile.y + 10), 5)
    local d = wm:grab("move", tile.x + 10, tile.y + 10)
    t.eq(d and d.id, 5, "the drag grabs the tile")
end)

t.test("Hammerspoon's Preferences counts as over a tile, as the console does", function()
    local a = over_tile(function(tile)
        return { { id = 78, pid = 42, name = "Hammerspoon Preferences", frame = { x = tile.x, y = tile.y, w = 300, h = 300 } } }
    end)
    t.eq(a.ordered(), { 78, 5 })
end)

-- tide's settings window, launcher and other windows of its own say
-- where they are (wm.own_window); a Super+drag over one leaves the tile
-- behind it alone.
t.test("a Super+drag over one of tide's own windows grabs nothing", function()
    local _, wm, tile = over_tile(function()
        return {}
    end)
    wm:own_window("settings", { x = tile.x, y = tile.y, w = 300, h = 300 })
    t.eq(wm:grab("move", tile.x + 10, tile.y + 10), nil)
    t.eq(wm:window_at(tile.x + 400, tile.y + 400), 5)
end)

-- A new window of a running app (the launcher's, Cmd+Return): `app`
-- records what's done to a stand-in Chrome, whose New Window works while
-- it's behind unless `menu_fails`.
local function new_window(menu_fails)
    local a = stood({}, {}, {})
    local did = {}
    local chrome = {
        findMenuItem = function() return { enabled = true } end,
        selectMenuItem = function()
            did[#did + 1] = "New Window"
            return not menu_fails
        end,
        activate = function()
            did[#did + 1] = "activate"
            return true
        end,
        bundleID = function() return "com.google.Chrome" end,
    }
    hs.application = { get = function() return chrome end }
    hs.eventtap = { keyStroke = function() did[#did + 1] = "Cmd+N" end }
    a.launch({ bundle = "com.google.Chrome" }, true, {})
    return did
end

t.test("a new window of a running app doesn't bring its other windows forward first", function()
    t.eq(new_window(false), { "New Window" })
end)

t.test("if New Window can't be chosen while it's behind, the app comes forward to choose it", function()
    t.eq(new_window(true), { "New Window", "activate", "New Window", "Cmd+N" })
end)

-- The mouse tap, against a stand-in hs.eventtap: `fire(kind, button,
-- flags, mark)` hands it an event and gives back whether it swallowed it.
local function tapped(h)
    local handler
    local saved = hs.eventtap
    local types = {}
    for _, k in ipairs({ "leftMouseDown", "leftMouseDragged", "leftMouseUp", "rightMouseDown", "rightMouseDragged",
        "rightMouseUp", "otherMouseDown", "otherMouseUp" }) do
        types[k] = k
    end
    hs.eventtap = {
        event = {
            types = types,
            properties = { mouseEventButtonNumber = "button", eventSourceUserData = "mark", mouseEventClickState = "clicks" },
        },
        new = function(_, fn)
            handler = fn
            return { start = function() end }
        end,
    }
    package.loaded["tide.hs_adapter"] = nil
    require("tide.hs_adapter").mouse(function(flags)
        return flags.alt == true
    end, h)
    hs.eventtap = saved
    return function(kind, button, flags, mark)
        local props = { button = button, mark = mark or 0, clicks = 1 }
        return handler({
            getType = function() return kind end,
            location = function() return { x = 1, y = 2 } end,
            getFlags = function() return flags or {} end,
            getProperty = function(_, k) return props[k] end,
        })
    end
end

t.test("tide's own paste click into kitty passes its mouse tap untouched", function()
    local middlepaste = require("tide.middlepaste")
    local pastes = 0
    local fire = tapped({
        paste = function()
            pastes = pastes + 1
            return true
        end,
        clicked = function() end,
    })
    t.eq(fire("otherMouseDown", 2, {}), true, "a plain middle click tide pastes is swallowed")
    t.eq(fire("otherMouseDown", 2, middlepaste.KITTY_PASTE, middlepaste.MARK), false)
    t.eq(fire("otherMouseUp", 2, middlepaste.KITTY_PASTE, middlepaste.MARK), false, "not taken for the real release")
    t.eq(fire("otherMouseUp", 2, {}), true, "the real release is still swallowed")
    t.eq(pastes, 1)
end)

t.test("a middle click tide leaves to the app says when the button comes up", function()
    local released = 0
    local fire = tapped({
        paste = function()
            return false
        end,
        released = function()
            released = released + 1
        end,
        clicked = function() end,
    })
    t.eq(fire("otherMouseDown", 2, {}), false)
    t.eq(fire("otherMouseUp", 2, {}), false)
    t.eq(released, 1)
    fire("otherMouseUp", 3, {})
    t.eq(released, 1, "another button isn't the middle one")
end)

-- What a click is on, from the window server's list, front to back.
t.test("a click says whether it's on the Dock, a notification, a menu, tide, a window or the desktop", function()
    package.loaded["tide.hs_adapter"] = nil
    local target = require("tide.hs_adapter").click_target
    local function win(n, pid, owner, layer, x, y, w, h)
        return {
            kCGWindowNumber = n, kCGWindowOwnerPID = pid, kCGWindowOwnerName = owner, kCGWindowLayer = layer,
            kCGWindowBounds = { X = x, Y = y, Width = w, Height = h },
        }
    end
    local bundles = { [10] = "com.apple.dock", [11] = "com.apple.notificationcenterui", [12] = "com.example.app" }
    local function bundle_of(pid)
        return bundles[pid]
    end
    local list = {
        win(1, 99, "Hammerspoon", 3, 0, 0, 1920, 30),
        win(2, 11, "Notification Center", 23, 1500, 40, 400, 100),
        win(3, 12, "App", 101, 200, 30, 200, 300),
        win(4, 10, "Dock", 20, 400, 1000, 1100, 80),
        win(5, 12, "App", 24, 0, 0, 1920, 25),
        win(6, 12, "App", 0, 100, 100, 800, 600),
    }
    local function at(x, y, l)
        return { target(l or list, x, y, 99, bundle_of) }
    end
    t.eq(at(10, 10), { "tide" }, "tide's bar, in front of the menu bar")
    t.eq(at(1600, 50), { "notification" })
    t.eq(at(250, 100), { "menu" }, "an open menu")
    t.eq(at(500, 1010), { "dock" })
    t.eq(at(300, 400), { "window", 6 })
    t.eq(at(1800, 900), { "desktop" })
    t.eq(at(10, 10, { list[5] }), { "menu" }, "the menu bar")
    t.eq(at(500, 1010, { win(4, 13, "Dock", 20, 400, 1000, 1100, 80) }), { "dock" }, "by name, with no bundle")
end)

t.test("window and app watchers ignore nil handles without error", function()
    local s = watched()
    s.fire_nil("focused")
    t.eq(s.focused, {})
    local app_cb
    _G.hs.application = {
        get = function() return nil end,
        applicationsForBundleID = function() return {} end,
        watcher = {
            launched = "launched",
            new = function(fn)
                app_cb = fn
                return { start = function() end }
            end,
        },
    }
    package.loaded["tide.hs_adapter"] = nil
    require("tide.hs_adapter").notifications(function() end, function() end)
    app_cb("gone", "launched", nil)
end)

t.test("a right click or release doesn't drop or overwrite an active Super+left drag", function()
    local grabs, updates, drops = 0, 0, 0
    local fire = tapped({
        clicked = function() end,
        grab = function(kind)
            grabs = grabs + 1
            return { kind = kind }
        end,
        update = function()
            updates = updates + 1
        end,
        drop = function()
            drops = drops + 1
        end,
        selected = function() end,
    })
    t.eq(fire("leftMouseDown", 0, { alt = true }), true, "starts move drag")
    t.eq(fire("rightMouseDown", 1, { alt = true }), false, "doesn't overwrite move drag")
    t.eq(fire("rightMouseDragged", 1, {}), false, "doesn't update move drag")
    t.eq(fire("rightMouseUp", 1, {}), false, "doesn't drop move drag or swallow rightMouseUp")
    t.eq(grabs, 1)
    t.eq(updates, 0)
    t.eq(drops, 0)
    t.eq(fire("leftMouseDragged", 0, {}), true)
    t.eq(fire("leftMouseUp", 0, {}), true)
    t.eq(updates, 1)
    t.eq(drops, 1)
end)

-- Stand-in hs for app launches (a.launch, a.open_app, a.open_in_background).
local function launch_stub(opts)
    opts = opts or {}
    local s = { tasks = {}, notes = {}, logs = {} }
    local on_disk = opts.on_disk or {}
    local paths = opts.paths or {}
    local fail_start = opts.fail_start or {}
    _G.hs = {
        processInfo = { processID = 42 },
        axuielement = { systemWideElement = function() return { setTimeout = function() end } end },
        window = {
            filter = {
                ignoreAlways = {},
                new = function()
                    return {
                        setDefaultFilter = function() end,
                        getWindows = function() return {} end,
                    }
                end,
            },
        },
        logger = {
            new = function()
                return {
                    i = function(msg)
                        s.logs[#s.logs + 1] = msg
                    end,
                }
            end,
        },
        timer = { secondsSinceEpoch = function() return 100 end },
        image = { imageFromPath = function() return nil end },
        notify = {
            new = function(_, attrs)
                return {
                    send = function()
                        s.notes[#s.notes + 1] = attrs.informativeText
                    end,
                }
            end,
        },
        fs = {
            attributes = function(path)
                return on_disk[path] and { mode = "directory" } or nil
            end,
        },
        application = {
            get = function() return nil end,
            pathForBundleID = function(bundle)
                return paths[bundle]
            end,
        },
        task = {
            new = function(path, done, args)
                local task = { path = path, args = args, done = done }
                function task:start()
                    if opts.start_fails or fail_start[path] then
                        return false
                    end
                    s.tasks[#s.tasks + 1] = task
                    return task
                end
                return task
            end,
        },
    }
    package.loaded["tide.hs_adapter"] = nil
    local mod = require("tide.hs_adapter")
    return s, mod.new(), mod
end

local function has_log(logs, needle)
    for _, line in ipairs(logs) do
        if line:find(needle, 1, true) then
            return true
        end
    end
    return false
end

t.test("a normal app launch through open(1) doesn't run the interactive fallback or notify", function()
    local s, a = launch_stub({ on_disk = { ["/Applications/Example.app"] = true } })
    a.launch({ bundle = "com.example.app", path = "/Applications/Example.app" }, false, { TIDE_WORKSPACE = "work" })
    t.eq(#s.tasks, 1)
    t.eq(s.tasks[1].path, "/usr/bin/open")
    t.eq(s.tasks[1].args, { "-b", "com.example.app", "--env", "TIDE_WORKSPACE=work" })
    s.tasks[1].done(0, "", "")
    t.eq(#s.tasks, 1)
    t.eq(s.notes, {})
    t.eq(has_log(s.logs, "com.example.app"), false)
end)

t.test("when open(1) fails on an installed app, tide logs it and retries interactively through NSWorkspace", function()
    local s, a = launch_stub({
        on_disk = { ["/Applications/Intel.app"] = true },
        paths = { ["com.example.intel"] = "/Applications/Intel.app" },
    })
    a.launch({ bundle = "com.example.intel" }, false, { TIDE_WORKSPACE = "games" })
    t.eq(#s.tasks, 1)
    s.tasks[1].done(1, "", "The application cannot be opened, error=Error Domain=NSOSStatusErrorDomain Code=-10661\n")
    t.eq(has_log(s.logs, "-10661"), true, "open(1) failure is logged")
    t.eq(#s.tasks, 2, "falls back to async osascript NSWorkspace launch")
    t.eq(s.tasks[2].path, "/usr/bin/osascript")
    s.tasks[2].done(0, "ok\n", "")
    t.eq(has_log(s.logs, "opened com.example.intel interactively through NSWorkspace"), true)
    t.eq(s.notes, {}, "successful interactive launch sends no failure notice")
end)

t.test("an interactive launch that fails asynchronously logs the NSWorkspace error and notifies", function()
    local s, a = launch_stub({ on_disk = { ["/Applications/Broken.app"] = true } })
    a.launch({ bundle = "com.example.broken", path = "/Applications/Broken.app" }, false, {})
    s.tasks[1].done(1, "", "error -10661\n")
    t.eq(#s.tasks, 2)
    s.tasks[2].done(0, "error:The application is damaged\n", "")
    t.eq(has_log(s.logs, "The application is damaged"), true, "async NSWorkspace error logged")
    t.eq(s.notes, { "Couldn't open com.example.broken: The application is damaged" })
end)

t.test("a canceled interactive launch is logged without sending an error notice", function()
    local s, a = launch_stub({ on_disk = { ["/Applications/Intel.app"] = true } })
    a.launch({ bundle = "com.example.intel", path = "/Applications/Intel.app" }, false, {})
    s.tasks[1].done(1, "", "error -10661\n")
    t.eq(#s.tasks, 2)
    s.tasks[2].done(0, "canceled\n", "")
    t.eq(has_log(s.logs, "was canceled"), true)
    t.eq(s.notes, {})
end)

t.test("an app key or launcher path that isn't on disk doesn't run the interactive fallback and notifies", function()
    local s, a = launch_stub({ paths = { ["com.example.missing"] = "/Applications/Gone.app" } })
    a.launch({ bundle = "com.example.missing" }, false, {})
    s.tasks[1].done(1, "", "Unable to find application with identifier com.example.missing\n")
    t.eq(has_log(s.logs, "com.example.missing"), true, "failure is logged")
    t.eq(#s.tasks, 1, "missing app doesn't invoke osascript")
    t.eq(s.notes, { "Couldn't open com.example.missing: Unable to find application with identifier com.example.missing" })
end)

t.test("if osascript exits non-zero during interactive fallback, tide logs both errors and notifies", function()
    local s, a = launch_stub({ on_disk = { ["/Applications/Intel.app"] = true } })
    a.launch({ bundle = "com.example.intel", path = "/Applications/Intel.app" }, false, {})
    s.tasks[1].done(1, "", "error -10661\n")
    t.eq(#s.tasks, 2)
    s.tasks[2].done(1, "", "AppKit unavailable\n")
    t.eq(has_log(s.logs, "-10661"), true, "open(1) error logged")
    t.eq(has_log(s.logs, "AppKit unavailable"), true, "osascript error logged")
    t.eq(s.notes, { "Couldn't open com.example.intel: error -10661" })
end)

t.test("open_app logs open(1) failures and falls back to NSWorkspace only when the app is on disk", function()
    local s, a = launch_stub({ on_disk = { ["/Applications/NoBundle.app"] = true } })
    a.open_app("/Applications/NoBundle.app", { TIDE_WORKSPACE = "ga" })
    t.eq(#s.tasks, 1)
    s.tasks[1].done(1, "", "error -10661\n")
    t.eq(has_log(s.logs, "-10661"), true)
    t.eq(#s.tasks, 2)
    t.eq(s.tasks[2].path, "/usr/bin/osascript")
    s.tasks[2].done(0, "ok\n", "")
    t.eq(s.notes, {})

    local s2, a2 = launch_stub({})
    a2.open_app("/Applications/Missing.app", {})
    s2.tasks[1].done(1, "", "The file does not exist.\n")
    t.eq(has_log(s2.logs, "/Applications/Missing.app"), true)
    t.eq(#s2.tasks, 1)
    t.eq(s2.notes, { "Couldn't open /Applications/Missing.app: The file does not exist." })
end)

t.test("open_in_background logs failures without running interactive prompts", function()
    local s, a = launch_stub({ on_disk = { ["/Applications/Home.app"] = true } })
    a.open_in_background("Home")
    s.tasks[1].done(1, "", "Unable to find application named 'Home'\n")
    t.eq(has_log(s.logs, "Unable to find application named 'Home'"), true)
    t.eq(#s.tasks, 1)
    t.eq(s.notes, { "Couldn't open Home on home: Unable to find application named 'Home'" })
end)

t.test("open_app_script configures NSWorkspace and reports ok, error, canceled, and timeout outcomes", function()
    local run_js = require("jsrun")("open_app_script")
    if not run_js then
        return
    end
    local _, _, mod = launch_stub({})
    local function run_case(script, outcome_js)
        local harness = [[
const calls = {};
globalThis.ObjC = { import: (name) => { calls.imported = name; } };
globalThis.$ = function $(v) { return v === undefined ? null : v; };
$.NSURL = { fileURLWithPath: (p) => ({ path: p }) };
$.NSDate = { dateWithTimeIntervalSinceNow: () => ({}) };
$.NSRunLoop = { currentRunLoop: { runUntilDate: () => { calls.pumped = (calls.pumped || 0) + 1; } } };
$.NSMutableDictionary = {
  get dictionary() {
    const d = {};
    return {
      entries: d,
      setObjectForKey(val, key) { d[key] = val; },
    };
  },
};
$.NSWorkspaceOpenConfiguration = {
  get configuration() { return {}; },
};
$.NSWorkspace = {
  sharedWorkspace: {
    openApplicationAtURLConfigurationCompletionHandler(url, cfg, cb) {
      calls.url = url.path;
      calls.prompts = cfg.promptsUserIfNeeded;
      calls.env = cfg.environment ? cfg.environment.entries : null;
      ]] .. outcome_js .. [[
    },
  },
};
const ret = (0, eval)(]] .. require("tide.names").js_string(script) .. [[);
JSON.stringify({ ret, calls });
]]
        local ok, out = run_js(harness)
        t.eq(ok, true, out)
        return require("json").decode(out)
    end

    local ok_script = mod.open_app_script('/Applications/My "Intel" App.app', { TIDE_WORKSPACE = "ga", EXTRA = "a\\b" })
    local got = run_case(ok_script, "cb({ isNil: () => false }, { isNil: () => true });")
    t.eq(got.ret, "ok")
    t.eq(got.calls.imported, "AppKit")
    t.eq(got.calls.url, '/Applications/My "Intel" App.app')
    t.eq(got.calls.prompts, true)
    t.eq(got.calls.env, { TIDE_WORKSPACE = "ga", EXTRA = "a\\b" })

    local err_got = run_case(mod.open_app_script("/Applications/Broken.app", {}), [[
      cb({ isNil: () => true }, {
        isNil: () => false,
        domain: { isNil: () => false, js: "NSOSStatusErrorDomain" },
        code: -10661,
        localizedDescription: { isNil: () => false, js: "Incompatible executable" },
      });
    ]])
    t.eq(err_got.ret, "error:Incompatible executable")

    local cancel_got = run_case(mod.open_app_script("/Applications/Intel.app", {}), [[
      cb({ isNil: () => true }, {
        isNil: () => false,
        domain: { isNil: () => false, js: "NSCocoaErrorDomain" },
        code: 3072,
        localizedDescription: { isNil: () => false, js: "User canceled" },
      });
    ]])
    t.eq(cancel_got.ret, "canceled")

    local timeout_got = run_case(mod.open_app_script("/Applications/Slow.app", {}, 0), "")
    t.eq(timeout_got.ret, "timeout")

    -- With no env entries, cfg.environment is left alone.
    local empty = mod.open_app_script("/Applications/Example.app", {})
    t.eq(empty:find("environment", 1, true), nil)
end)

t.test("when open(1) fails to start, tide logs and retries interactively if the app is on disk", function()
    local s, a = launch_stub({
        fail_start = { ["/usr/bin/open"] = true },
        on_disk = { ["/Applications/Example.app"] = true },
    })
    a.launch({ bundle = "com.example.app", path = "/Applications/Example.app" }, false, { TIDE_WORKSPACE = "work" })
    t.eq(has_log(s.logs, "couldn't run open for com.example.app"), true)
    t.eq(#s.tasks, 1)
    t.eq(s.tasks[1].path, "/usr/bin/osascript")
    s.tasks[1].done(0, "ok\n", "")
    t.eq(s.notes, {})

    local s2, a2 = launch_stub({ start_fails = true, on_disk = { ["/Applications/Example.app"] = true } })
    a2.launch({ bundle = "com.example.app", path = "/Applications/Example.app" }, false, {})
    t.eq(has_log(s2.logs, "couldn't run open for com.example.app"), true)
    t.eq(has_log(s2.logs, "couldn't run osascript"), true)
    t.eq(s2.tasks, {})
    t.eq(s2.notes, { "Couldn't open com.example.app" })
end)

t.done("adapter")
