-- volume_hs.lua against a stand-in hs: opening Sound Settings doesn't refocus
-- the previous window, and unencodable device state doesn't throw during push.

local t = require("t")
local fake = require("fake")
local json = require("json")
local wm_mod = require("tide.wm")

local function world()
    local w = {
        logs = {},
        scripts = {},
        settings_opened = 0,
        refocused = 0,
        state = { name = "Speakers", volume = 50, muted = false, live = true, can_mute = true, outputs = {} },
    }
    local a = fake.new()
    a.screens_ = {
        {
            uuid = "A",
            area = { x = 0, y = 36, w = 1440, h = 864 },
            full = { x = 0, y = 0, w = 1440, h = 900 },
        },
    }
    a.add(1, { title = "Notes", app = "com.apple.Notes" })
    a.log = function(msg)
        w.logs[#w.logs + 1] = msg
    end
    a.after = function(_, fn)
        fn()
    end

    local wm = wm_mod.new(a, { workspaces = { "in" } })
    wm:sync()
    wm:reconcile()
    wm:focus_window(1)
    wm:focused(1)
    local orig_focus = wm.focus_unburied
    function wm:focus_unburied(id, ...)
        w.refocused = w.refocused + 1
        return orig_focus(self, id, ...)
    end

    _G.hs = {
        inspect = tostring,
        json = {
            encode = function(v)
                if w.encode_fail then
                    error("cannot encode NaN")
                end
                return json.encode(v)
            end,
        },
        drawing = {
            windowBehaviors = { canJoinAllSpaces = 1, transient = 8 },
            windowLevels = { floating = 3, modalPanel = 8, mainMenu = 24, status = 25, popUpMenu = 101 },
        },
        timer = {
            secondsSinceEpoch = function()
                return 0
            end,
        },
        eventtap = {
            event = { types = { leftMouseDown = 1, rightMouseDown = 3, otherMouseDown = 25 } },
            new = function()
                return { start = function() end, stop = function() end }
            end,
        },
        webview = {
            usercontent = {
                new = function()
                    local u = {}
                    function u:setCallback(fn)
                        w.send = function(body)
                            fn({ body = body })
                        end
                    end
                    return u
                end,
            },
            new = function(frame)
                local v = { frame_ = frame, deleted = false }
                function v:windowStyle() end
                function v:transparent() end
                function v:windowTitle() end
                function v:level() end
                function v:allowTextEntry() end
                function v:behavior() end
                function v:navigationCallback(fn)
                    v.nav_cb = fn
                end
                function v:windowCallback(fn)
                    v.win_cb = fn
                end
                function v:html() end
                function v:show() end
                function v:hswindow() end
                function v:delete()
                    v.deleted = true
                end
                function v:evaluateJavaScript(code, cb)
                    w.scripts[#w.scripts + 1] = code
                    if cb then
                        cb(nil, nil)
                    end
                end
                w.view = v
                return v
            end,
        },
    }

    local tide = { wm = wm, adapter = a }
    local ops = {
        state = function()
            return w.state
        end,
        set_volume = function() end,
        set_mute = function() end,
        use = function() end,
        settings = function()
            w.settings_opened = w.settings_opened + 1
        end,
    }
    package.loaded["tide.volume_hs"] = nil
    local volume_hs = require("tide.volume_hs")
    w.pop = volume_hs.new(tide, ops)
    w.pop.toggle({ x = 0, y = 0, w = 1440, h = 36 }, 1300, "top")
    w.view.nav_cb("didFinishNavigation")
    return w
end

t.test("Sound Settings closes the popover without refocusing the previous window", function()
    local w = world()
    w.send({ settings = true })
    t.eq(w.pop.shown(), false, "popover closed")
    t.eq(w.settings_opened, 1, "Sound Settings opened")
    t.eq(w.refocused, 0, "didn't pull focus back to the previous window before System Settings opens")
end)

t.test("Esc still refocuses the previous window", function()
    local w = world()
    w.send({ close = true })
    t.eq(w.pop.shown(), false)
    t.eq(w.refocused, 1)
end)

t.test("push catches unencodable audio state via jsonsafe without throwing", function()
    local w = world()
    w.state = { name = "Bad", volume = 0 / 0, outputs = {} }
    w.encode_fail = true
    local ok, err = pcall(w.pop.refresh)
    t.eq(ok, true, "refresh didn't throw: " .. tostring(err))
    t.eq(#w.logs > 0, true, "logged the encoding failure")
end)

t.done("volume_hs")
