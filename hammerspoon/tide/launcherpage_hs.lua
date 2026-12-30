-- The dashboard launcher on Hammerspoon (SPEC.md §9.2): tileco's launcher
-- page, with launcherpage.lua's stand-ins for Chrome, in a borderless
-- hs.webview over the display you're on, in place of the hs.chooser
-- switcher. It runs only with start()'s `launcher = "dashboard"`. Its rows
-- are the switcher's (launcher_hs.collector), and choosing one runs it as
-- the switcher does (launcher_hs.run). The page is made once and loaded as
-- tide starts, then shown and hidden: making a webview and loading the
-- page on each key took most of the time it took to open. Not runnable
-- outside Hammerspoon.

local brand = require("tide.brand")
local clickaway = require("tide.clickaway_hs")
local dashboard = require("tide.dashboard")
local launcher_hs = require("tide.launcher_hs")
local launcherpage = require("tide.launcherpage")
local jsonsafe = require("tide.jsonsafe")
local names = require("tide.names")
local saved = require("tide.saved")
local wm_mod = require("tide.wm")

local M = {}

local DIR = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") .. "/dashboard/"

local function read(name)
    local f, err = io.open(DIR .. name)
    if not f then
        error("tide: can't read the dashboard launcher's " .. name .. ": " .. tostring(err))
    end
    local text = f:read("a")
    f:close()
    return text
end

-- Built once at start, so a missing or unreadable file is an error then,
-- not on the first press of a key.
local function build()
    local sources = {}
    for _, name in ipairs(launcherpage.MODULES) do
        sources[name] = read(name)
    end
    return dashboard.page(read("launcherpage.html"), read("launcher.css"), sources, launcherpage.MODULES)
end

-- `tide` is the started tide module: its wm and adapter. The same
-- interface as launcher_hs.new's: show(tab), toggle(), is_open(), scope(),
-- set_scope(), row(), cancel().
function M.new(tide)
    local self = { tide = tide, recency = saved.get(hs.settings, launcher_hs.RECENCY_KEY, launcher_hs.OLD_RECENCY_KEY) or {} }
    local page = build()
    local view, before, uuid, scope
    local away = clickaway.new(hs, clickaway.deps(hs, tide))
    -- The page has started, so tide.open can fill it; it's showing; and
    -- what to do once it has started, when a key came first.
    local loaded, visible, pending = false, false, nil
    -- Esc, which tide takes while it's open, and whether there's anything
    -- in the search, as the page last said.
    local esc_key, typed = nil, false
    local by_id, collect, found_tabs = {}, nil, {}
    -- The feed as JSON, a value JSON can't hold left out and logged
    -- (jsonsafe.lua) rather than the page left empty. "{}" if even that
    -- fails, which the page reads as nothing found.
    local safe = jsonsafe.encoder(function(v)
        return hs.json.encode(v)
    end, tide.adapter.log, "launcher page")
    local function encode(v)
        return safe(v) or "{}"
    end

    local function log_js(what)
        return function(_, err)
            if dashboard.js_failed(err) then
                tide.adapter.log("dashboard launcher: " .. what .. ": " .. hs.inspect(err))
            end
        end
    end

    -- `fn(...)`, an error logged with `what` rather than raised, so one
    -- step failing can't leave the launcher over the screen, taking Esc,
    -- with no way to close it. Whether it ran.
    local function try(what, fn, ...)
        local ok, err = xpcall(fn, debug.traceback, ...)
        if not ok then
            tide.adapter.log("dashboard launcher: " .. what .. ": " .. tostring(err))
        end
        return ok
    end

    -- Hidden, not deleted: the next open shows it again. Each step on its
    -- own (try), so it's hidden and Esc given back whatever fails.
    local function close(refocus)
        if not visible then
            return
        end
        visible = false
        away.stop()
        pending = nil
        self.opened = nil
        if esc_key then
            try("giving back Esc", esc_key.delete, esc_key)
            esc_key = nil
        end
        try("letting focus follow the mouse again", tide.wm.hold, tide.wm, "launcher", false)
        try("saying its window is gone", tide.wm.own_window, tide.wm, "launcher", nil)
        if view then
            try("hiding it", view.hide, view)
        end
        if refocus and before then
            try("going back to the window you were in", tide.wm.focus_unburied, tide.wm, before, nil,
                "dashboard launcher closed: back to the window you were in")
        end
    end

    -- The page's feed: the rows found so far, with what's around them.
    local function feed()
        local items = collect(found_tabs)
        by_id = {}
        for _, item in ipairs(items) do
            by_id[item.id] = item
        end
        return encode(launcherpage.feed(items, {
            recency = self.recency,
            view = launcherpage.view(tide.wm, uuid),
            keep_awake = hs.caffeinate.get("displayIdle") and true or false,
            clock_files = tide.clock_files,
            good_clocks = tide.good_clocks,
        }))
    end

    local function push(call)
        if view and loaded then
            view:evaluateJavaScript(call, log_js(call:match("^[%w.]+")))
        end
    end

    local function handle(body)
        local m = launcherpage.message(body)
        if m.kind == "row" then
            local item = by_id[m.value]
            -- Out of the page before the row runs: it may focus a window.
            close(false)
            if item then
                launcher_hs.run(tide, self.recency, item, false)
            else
                tide.adapter.log("dashboard launcher: no row " .. m.value)
            end
        elseif m.kind == "workspace" then
            local name = m.value
            if names.unsafe(wm_mod.clean_name(name) or "") then
                tide.adapter.notify(names.UNSAFE_MESSAGE)
                return
            end
            local n = tide.wm:canonical(name)
            if n and not tide.wm:shown(n) then
                local on = uuid
                close(false)
                -- Made if it's new, as the name prompt makes one.
                tide.wm:show(n, on, true, "dashboard launcher: a workspace")
            else
                close(true)
            end
        elseif m.kind == "rename_workspace" then
            local ok, err = tide.rename_workspace(m.value.from, m.value.to)
            if ok then
                close(true)
            else
                tide.adapter.notify("Couldn't rename workspace: " .. tostring(err))
            end
        elseif m.kind == "settings" then
            close(false)
            tide.wm:act("settings", m.value, "dashboard launcher: a settings section")
        elseif m.kind == "keep_awake" then
            -- The bar's cup: the page stays open, and shows it.
            tide.presenter.toggle_keep_awake()
            if visible then
                push("tide.update(" .. feed() .. ")")
            end
        elseif m.kind == "browser" then
            close(false)
            local b = launcherpage.browser_key()
            if b then
                tide.wm:act("app", b.spec, "dashboard launcher: an app")
            end
        elseif m.kind == "reload" then
            hs.reload()
        elseif m.kind == "close" then
            close(true)
        elseif m.kind == "typed" then
            typed = m.value
        elseif m.kind == "clock_errors" then
            tide.report_clock_errors(m.value)
        elseif m.kind == "good_clocks" then
            tide.keep_good_clocks(m.value)
        else
            tide.adapter.log("dashboard launcher: a message it doesn't know: " .. tostring(m.value))
        end
    end

    local content = hs.webview.usercontent.new("tide")
    content:setCallback(function(msg)
        local body = msg.body or {}
        -- Out of the page's own callback before deleting the page.
        tide.adapter.after(0, function()
            -- A row or key that fails still closes it, and says why.
            if not try("handling " .. hs.inspect(body), handle, body) then
                close(false)
            end
        end)
    end)

    -- The webview, made hidden, over `frame`, with the page loading in it.
    local function make(frame)
        loaded = false
        view = hs.webview.new(frame, { developerExtrasEnabled = false }, content)
        view:windowStyle({ "borderless" })
        -- A title for the rules to see: tide leaves its own windows alone.
        view:windowTitle(brand.title("launcher"))
        view:level(hs.drawing.windowLevels.modalPanel)
        -- On the Space you're on, and over a full-screen app *(unverified on
        -- a Mac; TODO.md)*.
        local ok, err = pcall(view.behaviorAsLabels, view, { "moveToActiveSpace", "fullScreenAuxiliary" })
        if not ok then
            tide.adapter.log("dashboard launcher: its Spaces behavior: " .. tostring(err))
        end
        view:allowTextEntry(true)
        local mine = view
        view:navigationCallback(function(action, _, _, failure)
            if view ~= mine then
                return
            end
            if action == "didFinishNavigation" then
                loaded = true
                local go = pending
                pending = nil
                if go then
                    go()
                end
            elseif action == "didFailNavigation" or action == "didFailProvisionalNavigation" then
                -- Closed if a key opened it meanwhile, and made again at the
                -- next key.
                tide.adapter.log("dashboard launcher: the page didn't load: " .. hs.inspect(failure))
                close(false)
                view = nil
                loaded = false
                mine:delete()
            end
        end)
        view:windowCallback(function(action, _, focused)
            if view ~= mine then
                return
            end
            -- Clicking away closes it, as the page itself does on blur.
            if action == "focusChange" and focused == false then
                close(false)
            elseif action == "closing" then
                -- Closed from outside: made again at the next open.
                view = nil
                loaded = false
                close(false)
            end
        end)
        view:html(page)
    end

    -- Open on tab `tab` (Launch if none), as the switcher does. A switcher
    -- key pressed while it's open closes it if it's on that key's scope,
    -- and otherwise moves there (SPEC.md §9).
    function self.show(tab)
        local want = launcherpage.page_scope(tab)
        if visible then
            if not loaded then
                if want == scope then
                    close(true)
                else
                    scope = want
                end
                return
            end
            scope = want
            push(string.format("tide.press(%q)", want))
            return
        end
        -- How long each step takes, for CI's smoke test.
        local steps, last = {}, hs.timer.secondsSinceEpoch()
        local function step(name)
            local now = hs.timer.secondsSinceEpoch()
            steps[#steps + 1] = { name = name, ms = math.floor((now - last) * 1000) }
            last = now
        end
        self.steps = steps
        before = tide.adapter.focused()
        step("focused")
        uuid = tide.wm:current_screen()
        local s = tide.wm:screen_by_uuid(uuid)
        if not s then
            tide.adapter.log("dashboard launcher: no display to show it on")
            return
        end
        scope = want
        collect = launcher_hs.collector(tide)
        found_tabs = {}
        step("rows")
        if view then
            view:frame(launcherpage.frame(s.full))
        else
            make(launcherpage.frame(s.full))
        end
        step("frame")
        -- Filled now if the page has started, else as soon as it has.
        local function fill()
            push(string.format("tide.open(%s, %q)", feed(), scope))
        end
        if loaded then
            fill()
        else
            pending = fill
        end
        step("fill")
        -- Browser tabs join the windows as each browser answers.
        local opened = {}
        self.opened = opened
        launcher_hs.fetch_tabs(tide, function(list)
            if self.opened ~= opened then
                return
            end
            for _, t in ipairs(list) do
                found_tabs[#found_tabs + 1] = t
            end
            tide.wm:note_tabs(list)
            push("tide.update(" .. feed() .. ")")
        end)
        step("tabs")
        visible = true
        -- Esc closes it at once, from here: the page hears a key only once
        -- WebKit is done waking it, which can take seconds. With something
        -- typed, the page clears it, as its own Esc does.
        typed = false
        esc_key = hs.hotkey.bind({}, "escape", function()
            if typed then
                if not try("handing Esc to the page", push, "tide.escape()") then
                    close(true)
                end
            else
                close(true)
            end
        end)
        view:show()
        -- Focus follows mouse leaves it be, and a resync as it closes
        -- doesn't ask Accessibility about the page (wm.own_window).
        tide.wm:own_window("launcher", launcherpage.frame(s.full))
        step("show")
        tide.wm:hold("launcher", true)
        step("hold")
        local w = view:hswindow()
        if w then
            w:focus()
        end
        away.start({ launcherpage.frame(s.full) }, close, hs.drawing.windowLevels.modalPanel)
        step("focus")
    end

    -- The bar's logo: closes it, or opens it on Launch.
    function self.toggle()
        if visible then
            close(true)
        elseif away.reopening() then
            -- The logo's click that just closed it.
            return
        else
            self.show("launch")
        end
    end

    function self.is_open()
        return visible
    end

    -- The scope it was last asked for; Tab on the page moves without
    -- saying.
    function self.scope()
        return scope
    end

    function self.set_scope(s)
        if visible then
            scope = launcherpage.page_scope(s)
            push(string.format("tide.turn(%q)", scope))
        end
    end

    -- The page's rows aren't Lua's to read: CI's smoke test reads the
    -- chooser's.
    function self.row()
        return nil
    end

    function self.cancel()
        close(true)
    end

    -- Done with, as the settings window switches launchers: the page goes.
    function self.delete()
        close(false)
        if view then
            local v = view
            view = nil
            loaded = false
            v:delete()
        end
    end

    -- Whether the page has started, and what it answers to `js`, for CI's
    -- smoke test: done(result, err) runs after anything pushed before it.
    function self.ready()
        return loaded
    end
    function self.evaluate(js, done)
        if not (view and loaded) then
            done(nil, "the page hasn't started")
            return
        end
        view:evaluateJavaScript(js, done)
    end

    -- Made and loaded now, hidden, so the first key finds it ready.
    local s = tide.wm:screen_by_uuid(tide.wm:current_screen())
    make(launcherpage.frame(s and s.full or hs.screen.mainScreen():fullFrame()))

    return self
end

return M
