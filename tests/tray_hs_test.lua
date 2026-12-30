-- tray_hs.lua against a stand-in hs: stale tooltip dismissed when its own
-- display's tray redraws or disappears, while another display's redraw leaves
-- it alone.

local t = require("t")
local fake = require("fake")
local json = require("json")
local wm_mod = require("tide.wm")

local function world()
    local w = { canvases = {}, logs = {} }
    local a = fake.new()
    a.screens_ = {
        { uuid = "A", area = { x = 0, y = 25, w = 1440, h = 875 }, full = { x = 0, y = 0, w = 1440, h = 900 } },
        { uuid = "B", area = { x = 1440, y = 25, w = 1440, h = 875 }, full = { x = 1440, y = 0, w = 1440, h = 900 } },
    }
    a.add(1, { title = "Window 1", app = "com.a" })
    a.add(2, { title = "Window 2", app = "com.b" })
    a.add(3, { title = "Window 3", app = "com.c" })
    a.log = function(msg)
        w.logs[#w.logs + 1] = msg
    end

    local wm = wm_mod.new(a, { workspaces = { "in" }, hide = "minimize" })
    wm:sync()
    wm:reconcile()
    -- Put windows 1 and 2 on display A, window 3 on display B, all minimized by user.
    wm.windows[1].screen = "A"
    wm.windows[1].mine = true
    wm.windows[2].screen = "A"
    wm.windows[2].mine = true
    wm.windows[3].screen = "B"
    wm.windows[3].mine = true

    _G.hs = {
        host = {
            interfaceStyle = function()
                return "Light"
            end,
        },
        drawing = {
            getTextDrawingSize = function(text)
                return { w = #tostring(text) * 7, h = 16 }
            end,
        },
        canvas = {
            windowBehaviors = { canJoinAllSpaces = 1, stationary = 16 },
            windowLevels = { floating = 3 },
            new = function(frame)
                local c = { frame_ = frame, shown = false, deleted = false }
                function c:level() end
                function c:behavior() end
                function c:clickActivating() end
                function c:mouseCallback(fn)
                    c.mouse_cb = fn
                end
                function c:frame(f)
                    if f then
                        c.frame_ = f
                    end
                    return c.frame_
                end
                function c:appendElements(a1, a2)
                    c.appended = { a1, a2 }
                end
                function c:replaceElements(els)
                    c.els = els
                end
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
        image = {
            imageFromAppBundle = function()
                return nil
            end,
        },
        json = {
            encode = json.encode,
        },
        distributednotifications = {
            new = function()
                return { start = function() end }
            end,
        },
    }

    package.loaded["tide.tray_hs"] = nil
    local tray_hs = require("tide.tray_hs")
    w.wm = wm
    w.a = a
    w.tray = tray_hs.new({ wm = wm, adapter = a })
    w.tray.update()
    return w
end

t.test("redrawing a display's tray hides a stale tooltip on that display", function()
    local w = world()
    local tray_a = w.tray.canvases["A"]
    t.eq(tray_a ~= nil, true)
    local before = #w.canvases
    tray_a.mouse_cb(tray_a, "mouseEnter", "icon1")
    t.eq(#w.canvases, before + 1, "tip shown on hover")
    local tip = w.canvases[#w.canvases]
    t.eq(tip.deleted, false)
    -- Window 2 unminimizes from keyboard while window 1 stays minimized: display A redraws.
    w.wm.windows[2].mine = nil
    w.tray.update()
    t.eq(tip.deleted, true, "stale tip dismissed when display A's tray redraws")
end)

t.test("redrawing another display's tray keeps the first display's tooltip", function()
    local w = world()
    local tray_a = w.tray.canvases["A"]
    local before = #w.canvases
    tray_a.mouse_cb(tray_a, "mouseEnter", "icon1")
    t.eq(#w.canvases, before + 1)
    local tip = w.canvases[#w.canvases]
    -- Display B's tray disappears while user hovers display A's tray.
    w.wm.windows[3].mine = nil
    w.tray.update()
    t.eq(tip.deleted, false, "display B disappearing keeps display A's tip")
    -- Now display A's tray disappears too.
    w.wm.windows[1].mine = nil
    w.wm.windows[2].mine = nil
    w.tray.update()
    t.eq(tip.deleted, true, "display A disappearing deletes display A's tip")
end)

t.done("tray_hs")
