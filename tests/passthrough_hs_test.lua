-- passthrough_hs.lua against fake focus/title readers and callbacks.

local t = require("t")
local passthrough_hs = require("tide.passthrough_hs")

local CHROME = "com.google.Chrome"

local function setup(w)
    w = w or {}
    w.changes = {}
    w.logs = {}
    w.restores = 0
    w.asked_title = 0
    local p = passthrough_hs.new({
        front = function()
            if w.front_err then
                error(w.front_err, 0)
            end
            return w.front
        end,
        title = function()
            w.asked_title = w.asked_title + 1
            return w.title
        end,
        on_change = function(active, target)
            w.changes[#w.changes + 1] = { active = active, target = target }
            if active and w.fail_change_on then
                return false
            end
            if not active and w.fail_change_off then
                return false
            end
            return true
        end,
        restore = function()
            w.restores = w.restores + 1
            if w.fail_restore then
                return false
            end
            return true
        end,
        log = function(text)
            w.logs[#w.logs + 1] = text
        end,
    })
    return p, w
end

t.test("enters and leaves passthrough as focus and browser titles change", function()
    local p, w = setup({ front = CHROME, title = "Inbox - Gmail" })
    local on, target = p.check()
    t.eq(on, false)
    t.eq(target, nil)
    t.eq(w.changes, {})
    t.eq(w.restores, 1, "first non-active check runs startup recovery once")

    -- Second non-active check does not repeat startup recovery.
    p.check()
    t.eq(w.restores, 1)

    -- Switching to a CRD session tab turns passthrough on.
    w.title = "secret-workstation - Chrome Remote Desktop"
    on, target = p.check()
    t.eq(on, true)
    t.eq(target, "Chrome Remote Desktop")
    t.eq(w.changes, { { active = true, target = "Chrome Remote Desktop" } })
    -- Repeated checks while staying in CRD don't re-fire on_change.
    p.check()
    t.eq(#w.changes, 1)

    -- Privacy: the log names the generic target, never the remote hostname.
    t.eq(w.logs, { "passthrough: on (Chrome Remote Desktop)" })
    for _, line in ipairs(w.logs) do
        t.eq(line:find("secret-workstation", 1, true), nil, "no hostname in log")
    end

    -- Switching to another tab turns passthrough off.
    w.title = "Chrome Remote Desktop"
    on, target = p.check()
    t.eq(on, false)
    t.eq(target, nil)
    t.eq(w.changes[2], { active = false, target = nil })
    t.eq(w.logs[2], "passthrough: off")
end)

t.test("native remote desktop apps and unrelated apps never read the window title", function()
    local p, w = setup({ front = "com.apple.TextEdit", title = "box - Chrome Remote Desktop" })
    p.check()
    t.eq(p.active, false)
    t.eq(w.asked_title, 0)

    w.front = "com.apple.ScreenSharing"
    p.check()
    t.eq(p.active, true)
    t.eq(p.target, "Screen Sharing")
    t.eq(w.asked_title, 0)

    w.front = "net.kovidgoyal.kitty"
    p.check()
    t.eq(p.active, false)
    t.eq(w.asked_title, 0)
end)

t.test("stop restores normal keys on shutdown whether active or pending recovery", function()
    local p, w = setup({ front = CHROME, title = "box - Chrome Remote Desktop" })
    p.check()
    t.eq(p.active, true)
    t.eq(w.restores, 0)

    p.stop()
    t.eq(p.active, false)
    t.eq(w.changes[#w.changes], { active = false, target = nil })
    t.eq(w.logs[#w.logs], "passthrough: off (shutdown)")

    -- Stopping before any check() ran still runs restore() to recover from a crash.
    local p2, w2 = setup({ front = "com.apple.TextEdit" })
    p2.stop()
    t.eq(w2.restores, 1)
end)

t.test("a failed Karabiner restore on leaving passthrough stays pending and retries until it succeeds", function()
    local p, w = setup({ front = CHROME, title = "box - Chrome Remote Desktop" })
    p.check()
    t.eq(p.active, true)

    -- Leave passthrough, but Karabiner save fails.
    w.title = "Inbox - Gmail"
    w.fail_change_off = true
    p.check()
    t.eq(p.active, false)
    t.eq(w.restores, 0)

    -- Subsequent polls retry restore() while failing, then stop once it succeeds.
    w.fail_restore = true
    p.check()
    t.eq(w.restores, 1)
    p.check()
    t.eq(w.restores, 2)

    w.fail_restore = false
    p.check()
    t.eq(w.restores, 3)
    p.check()
    t.eq(w.restores, 3, "no more restores once it succeeded")
end)

t.test("a failed startup restore keeps retrying on later checks until it succeeds", function()
    local p, w = setup({ front = "com.apple.TextEdit", fail_restore = true })
    p.check()
    t.eq(w.restores, 1)
    p.check()
    t.eq(w.restores, 2)

    w.fail_restore = false
    p.check()
    t.eq(w.restores, 3)
    p.check()
    t.eq(w.restores, 3)
end)

t.test("a failed Karabiner switch on entering passthrough stays pending and retries until it succeeds", function()
    local p, w = setup({ front = CHROME, title = "box - Chrome Remote Desktop", fail_change_on = true })
    p.check()
    t.eq(p.active, true)
    t.eq(#w.changes, 1)

    -- Subsequent checks while focused retry on_change(true) without repeating the log.
    p.check()
    t.eq(#w.changes, 2)
    t.eq(w.changes[2], { active = true, target = "Chrome Remote Desktop" })
    t.eq(#w.logs, 1)

    -- Once the write succeeds, later checks stop retrying.
    w.fail_change_on = false
    p.check()
    t.eq(#w.changes, 3)
    p.check()
    t.eq(#w.changes, 3, "no more retries once activation succeeded")

    -- Leaving before a failed activation recovers cancels the pending retry.
    w.title = "Inbox - Gmail"
    p.check()
    t.eq(p.active, false)
    w.fail_change_on = true
    w.title = "box - Chrome Remote Desktop"
    p.check()
    t.eq(#w.changes, 5)
    w.title = "Inbox - Gmail"
    p.check()
    t.eq(p.active, false)
    t.eq(w.changes[6], { active = false, target = nil })
end)

t.test("a failed focus read logs and fails safe to off", function()
    local p, w = setup({ front = CHROME, title = "box - Chrome Remote Desktop" })
    p.check()
    t.eq(p.active, true)

    w.front_err = "AX timed out"
    local on, target = p.check()
    t.eq(on, false)
    t.eq(target, nil)
    t.eq(w.changes[#w.changes], { active = false, target = nil })
    t.eq(w.logs[#w.logs - 1], "passthrough: couldn't read the window in front: AX timed out")
    t.eq(w.logs[#w.logs], "passthrough: off")
end)

t.done("passthrough_hs")
