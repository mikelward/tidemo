-- What wants attention (SPEC.md §14.2), for Super+A and the bar. A
-- notification marks its app; a bell, or a window taking focus unasked
-- (SPEC.md §14.1), marks the window. A mark clears when you focus that
-- window or app. Pure Lua.

local M = {}
M.__index = M

function M.new()
    return setmetatable({ marks = {}, clock = 0 }, M)
end

local function remove(list, pred)
    for i = #list, 1, -1 do
        if pred(list[i]) then
            table.remove(list, i)
        end
    end
end

function M:mark(m)
    -- A muted app or site gets no mark (SPEC.md §14.2); `muted(m)` says
    -- which, set by the window manager.
    if self.muted and self.muted(m) then
        return
    end
    self.clock = self.clock + 1
    m.at = self.clock
    remove(self.marks, function(x)
        if m.kind == "app" then
            return x.kind == "app" and x.app == m.app and x.site == m.site
        end
        return x.kind == m.kind and x.app == m.app and x.id == m.id and x.site == m.site
    end)
    table.insert(self.marks, 1, m)
end

-- `app` sent a notification (SPEC.md §14.2): the app is marked, and
-- `site`, a browser notification's host or nil, says which of its windows.
-- `target`, if given, pins the mark to that window so switching workspaces
-- does not move the mark onto another window of the same app.
function M:notified(app, site, target)
    self:mark({ kind = "app", app = app, site = site, target = target })
end

-- Window `id` of `app` says it's the one wanting attention: its app's
-- marks from notifications that named no site give way to its own, as
-- tide for Linux's do (its SPEC.md §14.4). conf's kitty rings the bell in
-- the window that sent each notification, which names no window itself.
function M:window_marked(id, app)
    local m = { kind = "window", id = id, app = app }
    -- A muted window gets no mark, so it takes none of its app's away.
    if self.muted and self.muted(m) then
        return
    end
    remove(self.marks, function(x)
        return x.kind == "app" and x.app == app and not x.site
    end)
    self:mark(m)
end

-- Window `id` of `app` rang the bell.
function M:rang(id, app)
    self:window_marked(id, app)
end

-- Window `id` of `app` activated itself without a grant (SPEC.md §14.1).
function M:activated(id, app)
    self:window_marked(id, app)
end

-- The window of `app` marked for its own sake (a bell, an activation),
-- most recently, or nil.
function M:marked_window(app)
    for _, m in ipairs(self.marks) do
        if m.kind == "window" and m.app == app then
            return m.id
        end
    end
    return nil
end

-- You focused window `id` of `app`, whose front tab is on `host` (or nil):
-- its marks clear, and its app's, except a browser notification's from
-- another site, which waits for a window on that site (or an explicit focus
-- of its pinned target when its front tab isn't known).
function M:focused(id, app, host, clear_pinned)
    remove(self.marks, function(m)
        return m.id == id or (m.kind == "app" and m.app == app and (
            not m.site or m.site == host or (clear_pinned and m.target == id and host == nil)
        ))
    end)
end

function M:gone(id)
    remove(self.marks, function(m)
        return m.id == id
    end)
    for _, m in ipairs(self.marks) do
        if m.target == id then
            m.target = nil
        end
    end
end

-- Drop the marks `muted` now covers, after a mute.
function M:prune()
    remove(self.marks, function(m)
        return self.muted and self.muted(m) or false
    end)
end

-- The marks, most recent first.
function M:list()
    return self.marks
end

return M
