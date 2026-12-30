-- bar_hs.lua against a stand-in hs: dismissing tooltips and resetting tipSent
-- on clicks, re-syncing pointer hover after modal popupMenu calls, and
-- clearing hover when a bar hides even without an active tooltip.

local t = require("t")
local fake = require("fake")
local json = require("json")
local wm_mod = require("tide.wm")

local function world()
    local w = {
        logs = {},
        canvases = {},
        views = {},
        opened = {},
        settings_shown = {},
        dashboard_shown = {},
        switcher_toggled = 0,
        workspaces_shown = 0,
        mouse = { x = 500, y = 500 },
        popup_moves_mouse_to = nil,
    }
    local a = fake.new()
    a.screens_ = {
        {
            uuid = "A",
            area = { x = 0, y = 0, w = 1440, h = 900 },
            full = { x = 0, y = 0, w = 1440, h = 900 },
        },
    }
    a.open_url = function(url)
        w.opened[#w.opened + 1] = url
    end
    a.log = function(msg)
        w.logs[#w.logs + 1] = msg
    end
    a.notify = function() end
    a.lock = function() end
    a.logout = function() end
    a.sleep = function() end
    a.restart = function() end
    a.shutdown = function() end
    a.after = function(_, fn)
        fn()
    end

    local wm = wm_mod.new(a, { workspaces = { "in", "web" } })
    wm:sync()
    wm:reconcile()

    _G.hs = {
        host = {
            interfaceStyle = function()
                return "Light"
            end,
            cpuUsageTicks = function()
                return nil
            end,
            thermalState = function()
                return nil
            end,
            vmStat = function()
                return nil
            end,
        },
        drawing = {
            getTextDrawingSize = function(text)
                return { w = #tostring(text) * 7, h = 16 }
            end,
            windowBehaviors = { canJoinAllSpaces = 1, stationary = 16 },
            windowLevels = { floating = 3, modalPanel = 8, mainMenu = 24, status = 25 },
        },
        canvas = {
            windowBehaviors = { canJoinAllSpaces = 1, stationary = 16 },
            windowLevels = { floating = 3, modalPanel = 8, mainMenu = 24, status = 25 },
            new = function(frame)
                local c = { frame_ = frame, shown = false, deleted = false }
                function c:level() end
                function c:behavior() end
                function c:clickActivating() end
                function c:appendElements() end
                function c:show()
                    c.shown = true
                end
                function c:delete()
                    c.deleted = true
                    c.shown = false
                end
                w.canvases[#w.canvases + 1] = c
                return c
            end,
        },
        webview = {
            usercontent = {
                new = function()
                    local u = {}
                    function u:setCallback(fn)
                        u.cb = fn
                    end
                    return u
                end,
            },
            new = function(frame, _, content)
                local v = {
                    frame_ = frame,
                    content = content,
                    js = {},
                    hidden = false,
                }
                function v:windowStyle() end
                function v:windowTitle() end
                function v:behavior() end
                function v:level() end
                function v:frame(f)
                    if f then
                        v.frame_ = f
                    end
                    return v.frame_
                end
                function v:navigationCallback(fn)
                    v.nav_cb = fn
                end
                function v:html(src)
                    v.html_ = src
                end
                function v:show()
                    v.hidden = false
                end
                function v:hide()
                    v.hidden = true
                end
                function v:delete()
                    v.deleted = true
                end
                function v:evaluateJavaScript(code, cb)
                    v.js[#v.js + 1] = code
                    if cb then
                        cb(nil, nil)
                    end
                end
                w.views[#w.views + 1] = v
                return v
            end,
        },
        menubar = {
            new = function()
                local m = {}
                function m:setMenu(menu)
                    m.menu = menu
                end
                function m:popupMenu(pt)
                    m.popped = pt
                    if w.popup_moves_mouse_to then
                        w.mouse = w.popup_moves_mouse_to
                    end
                end
                return m
            end,
        },
        mouse = {
            absolutePosition = function(p)
                if p then
                    w.mouse = p
                end
                return w.mouse
            end,
        },
        json = {
            encode = json.encode,
        },
        inspect = tostring,
        timer = {
            doEvery = function()
                return { stop = function() end }
            end,
            secondsSinceEpoch = function()
                return 0
            end,
        },
        fs = {
            attributes = function()
                return nil
            end,
        },
        audiodevice = {
            defaultOutputDevice = function()
                return nil
            end,
            defaultInputDevice = function()
                return nil
            end,
            watcher = {
                setCallback = function() end,
                start = function() end,
            },
        },
        camera = {
            allCameras = function()
                return {}
            end,
            setWatcherCallback = function() end,
            startWatcher = function() end,
        },
        caffeinate = {
            get = function()
                return false
            end,
            watcher = {
                systemDidWake = 1,
                new = function()
                    return { start = function() end }
                end,
            },
        },
        eventtap = {
            event = {
                types = {
                    systemDefined = 1,
                    leftMouseDown = 2,
                    leftMouseUp = 3,
                    rightMouseDown = 4,
                    rightMouseUp = 5,
                    keyDown = 6,
                },
            },
            new = function()
                return { start = function() end, stop = function() end }
            end,
        },
        network = {
            configuration = {
                open = function()
                    return nil
                end,
            },
            primaryInterfaces = function()
                return nil
            end,
        },
        wifi = {
            interfaceDetails = function()
                return nil
            end,
        },
        battery = {
            percentage = function()
                return nil
            end,
        },
        keycodes = {
            layouts = function()
                return {}
            end,
            methods = function()
                return {}
            end,
        },
        screen = {
            allScreens = function()
                return {}
            end,
        },
    }

    local tide = {
        wm = wm,
        adapter = a,
        clock_files = {},
        dashboard = {
            show = function(uuid)
                w.dashboard_shown[#w.dashboard_shown + 1] = uuid
            end,
        },
        launcher = {
            toggle = function()
                w.switcher_toggled = w.switcher_toggled + 1
            end,
            show = function()
                w.workspaces_shown = w.workspaces_shown + 1
            end,
        },
        settings = {
            show = function(page)
                w.settings_shown[#w.settings_shown + 1] = page
            end,
        },
    }

    package.loaded["tide.bar_hs"] = nil
    local bar_hs = require("tide.bar_hs")
    w.bar = bar_hs.new(tide)
    w.view = w.views[1]
    w.view.nav_cb("didFinishNavigation", w.view)
    w.send = function(body)
        w.view.content.cb({ body = body })
    end
    return w
end

local function has_js(js, want)
    for _, line in ipairs(js) do
        if line == want then
            return true
        end
    end
    return false
end

t.test("clicking a bar item that opens a window or menu hides the tooltip and resets tipSent", function()
    for _, msg in ipairs({
        { uuid = "A", open = "wifi" },
        { uuid = "A", settings = "clocks" },
        { uuid = "A", dashboard = true },
        { uuid = "A", switcher = true },
        { uuid = "A", workspaces = true },
        { uuid = "A", menubar = { x = 10 } },
        { uuid = "A", session = { x = 1400 } },
        { uuid = "A", sound = { right = 1300 } },
    }) do
        local w = world()
        w.bar.volume_popover = { toggle = function() end }
        w.send({ uuid = "A", tip = { text = "Apple menu", x = 12 } })
        t.eq(#w.canvases, 1, "tip canvas created")
        t.eq(w.canvases[1].deleted, false)
        w.view.js = {}
        w.send(msg)
        t.eq(w.canvases[1].deleted, true, "tip canvas deleted on " .. json.encode(msg))
        t.eq(has_js(w.view.js, "tide.clearTip()"), true, "bar.js tipSent reset on " .. json.encode(msg))
    end
end)

t.test("closing the Apple or session popupMenu resyncs bar hover to the pointer's new position", function()
    for _, msg in ipairs({
        { uuid = "A", menubar = { x = 10 } },
        { uuid = "A", session = { x = 1400 } },
    }) do
        local w = world()
        -- Pointer enters bar over the button.
        w.bar.tell_pointer(10, 18)
        -- User drags down into the menu and releases below the bar.
        w.popup_moves_mouse_to = { x = 10, y = 120 }
        w.view.js = {}
        w.send(msg)
        t.eq(has_js(w.view.js, "tide.pointer(null)"), true, "hover cleared when pointer left bar during " .. json.encode(msg))
        -- Pointer stays on the bar (e.g. menu dismissed with Esc): hover stays synced.
        w.bar.tell_pointer(10, 18)
        w.popup_moves_mouse_to = { x = 10, y = 18 }
        w.view.js = {}
        w.send(msg)
        t.eq(has_js(w.view.js, "tide.pointer(10, 18)"), true, "hover kept when pointer stayed on bar during " .. json.encode(msg))
    end
end)

t.test("hiding a bar clears hover even when no tooltip was showing", function()
    local w = world()
    -- Hover the clocks (no tooltip).
    w.bar.tell_pointer(1400, 18)
    t.eq(#w.canvases, 0, "no tooltip active")
    w.view.js = {}
    -- Hide the bar (as Show Menu Bar or fullscreen does).
    w.bar.revealed = true
    w.bar.update()
    t.eq(w.view.hidden, true)
    t.eq(has_js(w.view.js, "tide.pointer(null)"), true, "hover cleared when bar hides without a tip")
end)

t.test("frames reports each bar's window level so clickaway knows when a bar sits above an overlay", function()
    local w = world()
    local frames = w.bar.frames()
    t.eq(frames.A.level, "floating")
end)

t.done("bar_hs")
