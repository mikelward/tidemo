-- Remote desktop keyboard passthrough on Hammerspoon (SPEC.md §7.2): watches
-- the frontmost app and (for browsers) its window title, turning passthrough on
-- while a remote desktop session has focus and restoring normal keys as soon as
-- focus moves away or Hammerspoon shuts down. What matches is passthrough.lua's.

local passthrough = require("tide.passthrough")

local M = {}

-- `d`: front(), frontmost app bundle ID; title(), focused window title;
-- on_change(active, target), toggles Karabiner and tide's hooks (returning
-- false if switching Karabiner failed, so later checks retry);
-- restore(), optional recovery called until it stops returning false;
-- log(text).
function M.new(d)
    local self = { active = false, target = nil }
    local needs_sync = false
    local needs_restore = true

    local function current()
        local bundle = d.front()
        if not bundle then
            return nil
        end
        local title = passthrough.needs_title(bundle) and d.title() or nil
        return passthrough.target(bundle, title)
    end

    -- Check what's in front and switch passthrough on or off if it changed.
    -- On a read error, fails safe to off so keys are never trapped. Returns
    -- active, target.
    function self.check()
        local ok, target = pcall(current)
        if not ok then
            d.log("passthrough: couldn't read the window in front: " .. tostring(target))
            target = nil
        end
        local want = target ~= nil
        if want ~= self.active then
            self.active = want
            self.target = target
            d.log(want and ("passthrough: on (" .. target .. ")") or "passthrough: off")
            local changed_ok = d.on_change(want, target)
            if want then
                needs_sync = changed_ok == false
                needs_restore = false
            else
                needs_sync = false
                needs_restore = changed_ok == false
            end
        elseif self.active then
            self.target = target
            if needs_sync and d.on_change(true, target) ~= false then
                needs_sync = false
            end
        elseif needs_restore and d.restore then
            if d.restore() ~= false then
                needs_restore = false
            end
        end
        return self.active, self.target
    end

    -- Restore normal keys on Hammerspoon quit or reload.
    function self.stop()
        needs_sync = false
        if self.active then
            self.active = false
            self.target = nil
            d.log("passthrough: off (shutdown)")
            needs_restore = d.on_change(false, nil) == false
        elseif needs_restore and d.restore then
            if d.restore() ~= false then
                needs_restore = false
            end
        end
    end

    return self
end

return M
