local t = require("t")
local dashboard = require("tide.dashboard")

local DIR = "hammerspoon/tide/dashboard/"

local function read(name)
    local f = assert(io.open(DIR .. name))
    local s = f:read("a")
    f:close()
    return s
end

t.test("the clocks are in tide's settings folder, under XDG_CONFIG_HOME if set", function()
    local env = { HOME = "/Users/me" }
    local getenv = function(k)
        return env[k]
    end
    t.eq(dashboard.clock_dir(getenv), "/Users/me/.config/tide")
    env.XDG_CONFIG_HOME = "/Users/me/cfg"
    t.eq(dashboard.clock_dir(getenv), "/Users/me/cfg/tide")
end)

t.test("each clocks file is its text, and one that isn't there is left out", function()
    local files = { ["/c/tide/clocks.local.json"] = "[]" }
    local got = dashboard.clock_files("/c/tide", function(p)
        return files[p]
    end)
    t.eq(got, { ["local"] = "[]" })
end)

-- The column tracks the page's stylesheet gives `selector`'s rows.
local function columns(html, selector)
    local rule = html:match(selector:gsub("[%-#%.]", "%%%0") .. "%s*(%b{})")
    local tracks = rule and rule:match("grid%-template%-columns:%s*([^;]+);")
    local n = 0
    for _ in (tracks or ""):gmatch("%S+") do
        n = n + 1
    end
    return n
end

t.test("each list's rows have a column for every part, so none wraps", function()
    local html = read("settings.html")
    -- settings_page.cjs checks each row has this many parts.
    t.eq(columns(html, ".settings #startup-list li"), 4, "a command, up, down and remove")
    t.eq(columns(html, ".settings #muted-list li"), 2, "an entry and Unmute")
    t.eq(columns(html, ".settings #karabiner-rules li"), 2, "a Karabiner rule and On or Off")
    t.eq(columns(html, ".settings #shortcut-list li"), 2, "a shortcut's keys and what it does")
    t.eq(columns(html, ".settings #shortcut-failed li"), 2, "a key that didn't register and why")
    t.eq(columns(html, ".settings #floating-list li"), 5, "an app, its title, up, down and remove")
    t.eq(columns(html, ".settings #floating-now li"), 3, "an app, its title and Always float")
    t.eq(columns(html, ".settings #floating-default li"), 4, "an app, its title, whose rule and Details")
    t.eq(columns(html, ".settings #ws-list-standing li"), 6, "a workspace, its edit pencil, note, up, down and remove")
    t.eq(columns(html, ".settings #ws-list-namePatterns li"), 5, "a pattern, its note, up, down and remove")
    t.eq(columns(html, ".settings .ws-start li"), 2, "an auto-started app and remove")
    t.eq(columns(html, ".settings .ws-pinned li"), 2, "a pinned app and remove")
    t.eq(columns(html, ".settings #setup-permissions li"), 3, "a permission, its state and Open")
    t.eq(columns(html, ".settings #setup-items li"), 3, "a tick, its title and Open")
    t.eq(columns(html, ".settings li"), 6, "a zone, its label, Bar, left, right and remove")
    -- A row that's also a choice is laid out as one, over .row's flex.
    t.eq(columns(html, ".settings .row.choice"), 4, "the Switcher's name, ‹, its value and ›")
end)

t.test("the Start at login files are tide's, in its settings folder", function()
    local files = { ["/c/tide/startup.json"] = '{"commands": []}' }
    local got = dashboard.startup_files("/c/tide", function(p)
        return files[p]
    end)
    t.eq(got, { shared = '{"commands": []}' })
end)

t.test("the Clipboard settings files are tide's, in its settings folder", function()
    local got = dashboard.clipboard_files("/c/tide", function(p)
        return p == "/c/tide/clipboard.local.json" and "{}" or nil
    end)
    t.eq(got, { ["local"] = "{}" })
end)

t.test("the Layouts settings files are tide's, in its settings folder", function()
    local got = dashboard.layout_files("/c/tide", function(p)
        return p == "/c/tide/layouts.json" and "{}" or nil
    end)
    t.eq(got, { shared = "{}" })
    t.eq(dashboard.LAYOUTS_LOCAL_FILE, "layouts.local.json")
end)

t.test("the Workspaces settings files are tide's, in its settings folder", function()
    local got = dashboard.workspace_files("/c/tide", function(p)
        return p == "/c/tide/workspaces.local.json" and "{}" or nil
    end)
    t.eq(got, { ["local"] = "{}" })
    t.eq(dashboard.WORKSPACES_LOCAL_FILE, "workspaces.local.json")
end)

t.test("a tide module copied unchanged finds another by tide's name for it", function()
    local js = dashboard.bundle({
        ["tide-clocks.js"] = "export const X = 1;",
        ["tide-startup.js"] = 'import { X } from "./clocks.mjs";\nexport const Y = X;',
    }, { "tide-clocks.js", "tide-startup.js" })
    t.eq(js:find('modules["./clocks.mjs"] = modules["./tide-clocks.js"];', 1, true) ~= nil, true)
    t.eq(js:find('modules["./clocks.mjs"]', 1, true) < js:find("const Y", 1, true), true, "registered before it's needed")
end)

t.test("every page in the sidebar, and every icon button, has its icon drawn", function()
    local html = read("settings.html")
    local js = read("settings-page.js")
    local drawn = {}
    for name in html:gmatch('%[data%-icon="([%w_-]+)"%]%s*{%s*%-%-icon:') do
        -- One rule each: a second would draw over a page's own.
        t.eq(drawn[name], nil, "a second icon named " .. name)
        drawn[name] = true
    end
    for _, sec in ipairs(require("tide.launcher").SETTINGS_SECTIONS) do
        if not sec.page then
            t.eq(drawn[sec.id], true, "the sidebar's " .. sec.id)
        end
    end
    local glyphs = js:match("const ICONS = (%b{})")
    t.eq(glyphs ~= nil, true, "settings-page.js's ICONS")
    for name in glyphs:gmatch('"([%w_-]+)"') do
        if not name:match("^%W") then
            t.eq(drawn[name], true, "a button's " .. name)
        end
    end
    for name in html:gmatch('<[^>]- data%-icon="([%w_-]+)"') do
        t.eq(drawn[name], true, "the page's " .. name)
    end
    t.eq(drawn.open, true, "a section's buttons")
end)

t.test("the settings page builds, and changes the clocks as tide's page does", function()
    local sources = {}
    for _, name in ipairs(dashboard.SETTINGS_MODULES) do
        sources[name] = read(name)
    end
    local html = dashboard.page(read("settings.html"), read("launcher.css"), sources, dashboard.SETTINGS_MODULES)
    t.eq(html:find("/*TIDE_", 1, true), nil)
    t.eq(html:find('id="add-zone"', 1, true) ~= nil, true)
    t.eq(html:find('id="add-command"', 1, true) ~= nil, true)
    t.eq(html:find('id="clipboard-history"', 1, true) ~= nil, true)
    for _, id in ipairs({ "clocks", "layouts", "workspaces", "startup", "clipboard", "muted", "floating" }) do
        t.eq(html:find('<h1 id="' .. id .. '"', 1, true) ~= nil, true, "a section to reveal: " .. id)
    end
    local node = io.popen("command -v node"):read("l")
    if not node then
        if os.getenv("TIDE_NEED_NODE") then
            error("node is needed to check the settings page")
        end
        print("SKIP the settings page's changes: no node")
        return
    end
    local path = os.tmpname()
    local f = assert(io.open(path, "w"))
    f:write(dashboard.bundle(sources, dashboard.SETTINGS_MODULES))
    f:close()
    local p = io.popen("TZ=Europe/Dublin node tests/settings_page.cjs " .. path .. " 2>&1")
    local out = p:read("a")
    local ok = p:close()
    os.remove(path)
    if not ok then
        error(out)
    end
end)

t.test("a launcher switch that fails says why, and the log keeps it", function()
    local settings_hs = require("tide.settings_hs")
    local logged = {}
    local tide = {
        adapter = {
            log = function(line)
                logged[#logged + 1] = line
            end,
        },
        set_launcher = function()
            return nil, "can't read the dashboard launcher's launcherpage.html"
        end,
    }
    local ok, why = settings_hs.switch_launcher(tide, "dashboard")
    t.eq(ok, nil)
    t.eq(why, "can't read the dashboard launcher's launcherpage.html")
    t.eq(logged, { "settings: couldn't switch the launcher to dashboard: can't read the dashboard launcher's launcherpage.html" })
    tide.set_launcher = nil
    ok, why = settings_hs.switch_launcher(tide, "dashboard")
    t.eq(why, "this tide can't switch launchers")
    tide.set_launcher = function()
        return true
    end
    t.eq(settings_hs.switch_launcher(tide, "chooser"), true)
    t.eq(#logged, 2)
end)

-- The Super key: tide binds its keys again at once, not at the next
-- Karabiner check, and a choice that fails says why and changes nothing.
t.test("a Super key choice rebinds tide's keys at once, and a failed one says why", function()
    local settings_hs = require("tide.settings_hs")
    local logged, rechecks, asked = {}, 0, {}
    local tide = {
        adapter = {
            log = function(line)
                logged[#logged + 1] = line
            end,
        },
        karabiner_rules = {
            set_super = function(value)
                asked[#asked + 1] = value
                if value == "capslock" then
                    return nil, "there's no Super key called capslock"
                end
                return true
            end,
        },
        recheck_super = function()
            rechecks = rechecks + 1
        end,
    }
    t.eq(settings_hs.choose_super(tide, "none"), true)
    t.eq(rechecks, 1)
    local ok, why = settings_hs.choose_super(tide, "capslock")
    t.eq(ok, nil)
    t.eq(why, "there's no Super key called capslock")
    t.eq(rechecks, 1, "a failed choice binds nothing again")
    t.eq(logged, { "settings: couldn't make capslock the Super key: there's no Super key called capslock" })
    t.eq(asked, { "none", "capslock" })
    tide.karabiner_rules = nil
    ok, why = settings_hs.choose_super(tide, "win")
    t.eq(why, "tide can't switch Karabiner's rules on this Mac")
end)

-- The Bar page's Position row: kept in hs.settings, and the bars and windows follow at
-- once, with no reload.
t.test("a Bar choice is kept and places the bars and tiles again at once", function()
    local settings_hs = require("tide.settings_hs")
    local bar = require("tide.bar")
    local checklist = require("tide.checklist")
    local stored, did, logged, said = {}, {}, {}, {}
    local dock = { side = "bottom", hides = false }
    local tide = {
        adapter = {
            log = function(line)
                logged[#logged + 1] = line
            end,
            notify = function(text)
                said[#said + 1] = text
            end,
            dock = function()
                return dock
            end,
        },
        wm = {
            bar_position = "top",
            bar_floor = { A = 68 },
            retile = function()
                did[#did + 1] = "retile"
            end,
        },
        bar = {
            update = function()
                did[#did + 1] = "place"
            end,
        },
    }
    local store = {
        set = function(k, v)
            stored[k] = v
        end,
    }
    t.eq(settings_hs.choose_bar_position(tide, "bottom", store), true)
    t.eq(stored[bar.POSITION_KEY], "bottom")
    t.eq(tide.bar_position, "bottom")
    t.eq(tide.wm.bar_position, "bottom")
    t.eq(tide.wm.bar_floor, {}, "a floor is for the top")
    t.eq(did, { "place", "retile" })
    t.eq(said, {}, "a Dock shown at the bottom is fine")
    dock.hides = true
    settings_hs.choose_bar_position(tide, "bottom", store)
    t.eq(said, { checklist.DOCK_NOTICE }, "one that hides there slides over the bar")
    local ok, why = settings_hs.choose_bar_position(tide, "left", store)
    t.eq(ok, nil)
    t.eq(why, "the bar can't go along left")
    t.eq(stored[bar.POSITION_KEY], "bottom", "nothing changed")
    t.eq(logged, { "settings: the bar can't go along left" })
    -- Menu bar swaps the bar for the menu bar item, at once.
    did, said = {}, {}
    function tide:sync_menubar_item()
        did[#did + 1] = "menu bar item for " .. self.bar_position
    end
    t.eq(settings_hs.choose_bar_position(tide, "menubar", store), true)
    t.eq(stored[bar.POSITION_KEY], "menubar")
    t.eq(tide.wm.bar_position, "menubar")
    t.eq(did, { "place", "menu bar item for menubar", "retile" })
    t.eq(said, {}, "a Dock that hides at the bottom covers nothing of tide's")
end)

t.test("the Bar page's icons are kept whole and drawn at once", function()
    local settings_hs = require("tide.settings_hs")
    local bar = require("tide.bar")
    local stored, logged, drawn = {}, {}, 0
    local tide = {
        adapter = {
            log = function(text)
                logged[#logged + 1] = text
            end,
        },
        bar = {
            update = function()
                drawn = drawn + 1
            end,
        },
    }
    local store = {
        set = function(k, v)
            stored[k] = v
        end,
    }
    t.eq(settings_hs.choose_bar_icons(tide, { { id = "tray", shown = true }, { id = "bogus" } }, store), true)
    local kept = stored[bar.ICONS_KEY]
    t.eq(#kept, #bar.ICONS, "every icon, once")
    local want = {}
    for i, e in ipairs(bar.icon_list({ { id = "tray", shown = true } })) do
        want[i] = { id = e.id, shown = e.shown }
    end
    t.eq(kept, want, "made whole as the bar makes it, other apps' icons on")
    t.eq(tide.bar_icons, kept)
    t.eq(drawn, 1)
    local ok, why = settings_hs.choose_bar_icons(tide, "battery", store)
    t.eq(ok, nil)
    t.eq(why, "the bar's icons aren't a list: battery")
    t.eq(stored[bar.ICONS_KEY], kept, "nothing changed")
    t.eq(logged, { "settings: the bar's icons aren't a list: battery" })
end)

t.test("changing the icons keeps clocks turned off when they were an icon", function()
    local settings_hs = require("tide.settings_hs")
    local bar = require("tide.bar")
    local stored = {}
    local tide = {
        adapter = { log = function() end },
        bar_icons = { { id = "clock", shown = false }, { id = "battery", shown = true } },
    }
    local store = {
        set = function(k, v)
            stored[k] = v
        end,
    }
    t.eq(settings_hs.choose_bar_icons(tide, { { id = "battery", shown = false } }, store), true)
    t.eq(stored[bar.LAYOUT_KEY][5], { id = "clocks", zone = "right", shown = false }, "the layout kept first, clocks off")
    t.eq(tide.bar_layout, stored[bar.LAYOUT_KEY])
    -- With a layout already kept, the icons change alone.
    stored = {}
    settings_hs.choose_bar_icons(tide, { { id = "battery", shown = true } }, store)
    t.eq(stored[bar.LAYOUT_KEY], nil)
    -- A layout kept before the clocks were an item doesn't name them: it's
    -- kept again, its own choices and the old clocks' both.
    stored = {}
    tide.bar_layout = { { id = "title", zone = "left", shown = true } }
    tide.bar_icons = { { id = "clock", shown = false } }
    settings_hs.choose_bar_icons(tide, { { id = "battery", shown = true } }, store)
    local kept = stored[bar.LAYOUT_KEY]
    t.eq(kept[3], { id = "title", zone = "left", shown = true })
    t.eq(kept[5], { id = "clocks", zone = "right", shown = false })
end)

t.test("the Bar page's layout is kept whole and drawn at once", function()
    local settings_hs = require("tide.settings_hs")
    local bar = require("tide.bar")
    local stored, logged, drawn = {}, {}, 0
    local tide = {
        adapter = {
            log = function(text)
                logged[#logged + 1] = text
            end,
        },
        bar = {
            update = function()
                drawn = drawn + 1
            end,
        },
    }
    local store = {
        set = function(k, v)
            stored[k] = v
        end,
    }
    t.eq(settings_hs.choose_bar_layout(tide, { { id = "workspaces", zone = "center", shown = true } }, store), true)
    local kept = stored[bar.LAYOUT_KEY]
    t.eq(kept, {
        { id = "logo", zone = "left", shown = true },
        { id = "workspaces", zone = "center", shown = true },
        { id = "title", zone = "center", shown = true },
        { id = "icons", zone = "right", shown = true },
        { id = "clocks", zone = "right", shown = true },
    })
    t.eq(tide.bar_layout, kept)
    t.eq(drawn, 1)
    local ok, why = settings_hs.choose_bar_layout(tide, { { id = "logo", zone = "up", shown = true } }, store)
    t.eq(ok, nil)
    t.eq(why:find(bar.LAYOUT_KEY, 1, true) ~= nil, true)
    t.eq(stored[bar.LAYOUT_KEY], kept, "nothing changed")
    t.eq(drawn, 1)
    t.eq(#logged, 1)
end)

t.test("Light and Dark background set the bar's colors, keep them, and draw them at once", function()
    local settings_hs = require("tide.settings_hs")
    local bar = require("tide.bar")
    local stored, drawn, logged = {}, 0, {}
    local store = {
        set = function(k, v)
            stored[k] = v
        end,
    }
    local tide = {
        adapter = { log = function(m) logged[#logged + 1] = m end },
        bar = { update = function() drawn = drawn + 1 end },
    }
    t.eq(settings_hs.choose_bar_color(tide, "dark", "#13303A", store), true)
    t.eq(stored[bar.COLORS_KEY], { dark = "#13303a" })
    t.eq(settings_hs.choose_bar_color(tide, "light", "#dfe3ee", store), true)
    t.eq(stored[bar.COLORS_KEY], { light = "#dfe3ee", dark = "#13303a" }, "each mode's kept")
    t.eq(drawn, 2)
    local ok, why = settings_hs.choose_bar_color(tide, "dark", "#ffffff", store)
    t.eq(ok, nil)
    t.eq(why, bar.COLORS_KEY .. ".dark is too light for the bar's text; choose a darker color")
    t.eq(stored[bar.COLORS_KEY], { light = "#dfe3ee", dark = "#13303a" }, "nothing changed")
    t.eq(drawn, 2)
    t.eq(#logged, 1)
    -- Default: the bar's own again.
    t.eq(settings_hs.choose_bar_color(tide, "dark", nil, store), true)
    t.eq(stored[bar.COLORS_KEY], { light = "#dfe3ee" })
    t.eq(settings_hs.choose_bar_color(tide, "sepia", "#fff", store), nil)
end)

t.test("the wallpaper grid reaches the page with its lists as lists, empty or not", function()
    local settings_hs = require("tide.settings_hs")
    local json = require("json")
    local was = _G.hs
    _G.hs = { json = { encode = json.encode } }
    local text = settings_hs.encode_gallery({ images = {}, screens = { { width = 1512, height = 982 } },
        problems = { 'couldn\'t read "x"' } })
    _G.hs = was
    t.eq(json.decode(text), { images = {}, screens = { { width = 1512, height = 982 } }, problems = { 'couldn\'t read "x"' } })
    t.eq(text:find('"images":[]', 1, true) ~= nil, true, text)
end)

t.test("closing Tide Settings with Esc stops the Bluetooth and network pollers and wallpaper grid", function()
    local was = _G.hs
    local bt_watching, np_watching, gallery_closed, keys_stopped, own_cleared, deleted = nil, nil, 0, 0, 0, 0
    local msg_cb, nav_cb
    local json = require("json")
    _G.hs = {
        json = { encode = json.encode, decode = json.decode },
        inspect = tostring,
        settings = { get = function() return nil end, set = function() end },
        drawing = { windowLevels = { floating = 3 } },
        keycodes = { layouts = function() return {} end, methods = function() return {} end,
            currentMethod = function() return nil end, currentLayout = function() return "US" end },
        webview = {
            usercontent = {
                new = function()
                    return { setCallback = function(_, fn) msg_cb = fn end }
                end,
            },
            new = function()
                return {
                    windowStyle = function() end,
                    level = function() end,
                    windowTitle = function() end,
                    allowTextEntry = function() end,
                    navigationCallback = function(_, fn) nav_cb = fn end,
                    windowCallback = function() end,
                    html = function() end,
                    show = function() end,
                    hswindow = function() return nil end,
                    evaluateJavaScript = function() end,
                    delete = function() deleted = deleted + 1 end,
                }
            end,
        },
    }
    local saved_bt = package.loaded["tide.bluetooth_hs"]
    local saved_np = package.loaded["tide.netpower_hs"]
    local saved_sound = package.loaded["tide.sound_hs"]
    local saved_disp = package.loaded["tide.displays_hs"]
    package.loaded["tide.bluetooth_hs"] = {
        new = function()
            return {
                state = function() return {} end,
                handle = function() return false end,
                watch = function(on) bt_watching = on end,
            }
        end,
    }
    package.loaded["tide.netpower_hs"] = {
        new = function()
            return {
                state = function() return {} end,
                handle = function() return false end,
                watch = function(on) np_watching = on end,
            }
        end,
    }
    package.loaded["tide.sound_hs"] = {
        new = function() return { state = function() return {} end, handle = function() return false end } end,
    }
    package.loaded["tide.displays_hs"] = {
        new = function()
            return { state = function() return {} end, handle = function() return false end, read_ddc = function() end }
        end,
    }
    package.loaded["tide.settings_hs"] = nil
    local settings_hs = require("tide.settings_hs")
    local s = settings_hs.new({
        adapter = {
            log = function() end,
            after = function(_, fn) fn() end,
        },
        wm = {
            muted = { list = {} },
            current_screen = function() return "A" end,
            screen_by_uuid = function() return { area = { x = 0, y = 0, w = 1920, h = 1080 } } end,
            own_window = function(_, _, f) if f == nil then own_cleared = own_cleared + 1 end end,
            floating_now = function() return {} end,
        },
        keys_hs = { stop = function() keys_stopped = keys_stopped + 1 end, page = function() return { rows = {}, presets = {} } end },
        wallpaper = { gallery_closed = function() gallery_closed = gallery_closed + 1 end },
    })
    s.show()
    nav_cb("didFinishNavigation")
    t.eq(bt_watching, true)
    t.eq(np_watching, true)
    msg_cb({ body = { close = true } })
    _G.hs = was
    package.loaded["tide.bluetooth_hs"] = saved_bt
    package.loaded["tide.netpower_hs"] = saved_np
    package.loaded["tide.sound_hs"] = saved_sound
    package.loaded["tide.displays_hs"] = saved_disp
    package.loaded["tide.settings_hs"] = nil
    t.eq(deleted, 1)
    t.eq(keys_stopped, 1)
    t.eq(own_cleared, 1)
    t.eq(bt_watching, false, "Bluetooth polling stopped on Esc close")
    t.eq(np_watching, false, "network/power polling stopped on Esc close")
    t.eq(gallery_closed, 1, "wallpaper gallery stopped on Esc close")
end)

t.test("settings_hs.rename_workspace refuses live ad-hoc collisions before writing, and renames live on success", function()
    local fake = require("fake")
    local json = require("json")
    local wm_mod = require("tide.wm")
    local settings_hs = require("tide.settings_hs")
    local was_hs = _G.hs
    _G.hs = { json = { encode = json.encode } }
    local a = fake.new()
    a.add(1, {})
    a.add(2, {})
    a.add(3, {})
    local wm = wm_mod.new(a, {
        workspaces = { "in", "re" },
        workspace_settings = { pinned = { askForName = true, pinnedApps = { "Notes" } } },
    })
    wm:sync()
    wm:show("scratch", nil, true)
    wm:send(2, "scratch")
    wm:show("pinned", nil, true)
    wm:send(3, "pinned")
    wm:show("in")
    local files = {}
    local writes = 0
    local tide = {
        clock_dir = "/tmp/tide-test",
        wm = wm,
        workspace_base = {
            standing = { "in", "re" },
            inApps = {},
            workspaceSettings = { pinned = { askForName = true, pinnedApps = { "Notes" } } },
        },
        adapter = {
            log = function() end,
            read = function(p) return files[p] end,
            decode = json.decode,
            write_file = function(p, text)
                writes = writes + 1
                files[p] = text
                return true
            end,
        },
    }
    -- Colliding with an open ad-hoc workspace refuses without writing.
    local ok, why = settings_hs.rename_workspace(tide, {
        from = "in",
        to = "SCRATCH",
        text = '{"standing": ["SCRATCH", "re"]}\n',
    })
    t.eq(ok, nil)
    t.eq(why, "scratch already exists")
    t.eq(writes, 0)
    -- Valid rename writes workspaces.local.json and updates the live workspace.
    ok, why = settings_hs.rename_workspace(tide, {
        from = "in",
        to = "home",
        text = '{"standing": ["home", "re"]}\n',
    })
    t.eq(ok, true, why)
    t.eq(writes, 1)
    t.eq(wm.home, "home")
    t.eq(wm.current, "home")
    t.eq(wm.standing, { "home", "re" })
    -- Ad-hoc workspace without workspaceSettings updates live state without writing workspaces.local.json.
    ok, why = settings_hs.rename_workspace(tide, {
        from = "scratch",
        to = "notes",
    })
    t.eq(ok, true, why)
    t.eq(writes, 1)
    -- Ad-hoc workspace with workspaceSettings migrates and persists its entry to workspaces.local.json.
    ok, why = settings_hs.rename_workspace(tide, {
        from = "pinned",
        to = "kept",
    })
    _G.hs = was_hs
    t.eq(ok, true, why)
    t.eq(writes, 2)
    local saved = json.decode(files["/tmp/tide-test/workspaces.local.json"])
    t.eq(saved.standing, { "home", "re" })
    t.eq(saved.workspaceSettings.kept, { askForName = true, pinnedApps = { "Notes" } })
    t.eq(saved.workspaceSettings.pinned, nil)
    t.eq(tide.workspace_files["local"], files["/tmp/tide-test/workspaces.local.json"])
    local listed = wm:listed()
    t.eq(listed, { "home", "re", "notes", "kept" })
end)

t.test("settings.workspaces_changed pushes open workspaces only when open and the list changed", function()
    local was = _G.hs
    local nav_cb, msg_cb
    local evals = {}
    local json = require("json")
    _G.hs = {
        json = { encode = json.encode, decode = json.decode },
        inspect = tostring,
        settings = { get = function() return nil end, set = function() end },
        drawing = { windowLevels = { floating = 3 } },
        keycodes = { layouts = function() return {} end, methods = function() return {} end,
            currentMethod = function() return nil end, currentLayout = function() return "US" end },
        webview = {
            usercontent = {
                new = function()
                    return { setCallback = function(_, fn) msg_cb = fn end }
                end,
            },
            new = function()
                return {
                    windowStyle = function() end,
                    level = function() end,
                    windowTitle = function() end,
                    allowTextEntry = function() end,
                    navigationCallback = function(_, fn) nav_cb = fn end,
                    windowCallback = function() end,
                    html = function() end,
                    show = function() end,
                    hswindow = function() return nil end,
                    evaluateJavaScript = function(_, js) evals[#evals + 1] = js end,
                    delete = function() end,
                }
            end,
        },
    }
    local saved_bt = package.loaded["tide.bluetooth_hs"]
    local saved_np = package.loaded["tide.netpower_hs"]
    local saved_sound = package.loaded["tide.sound_hs"]
    local saved_disp = package.loaded["tide.displays_hs"]
    package.loaded["tide.bluetooth_hs"] = {
        new = function()
            return { state = function() return {} end, handle = function() return false end, watch = function() end }
        end,
    }
    package.loaded["tide.netpower_hs"] = {
        new = function()
            return { state = function() return {} end, handle = function() return false end, watch = function() end }
        end,
    }
    package.loaded["tide.sound_hs"] = {
        new = function() return { state = function() return {} end, handle = function() return false end } end,
    }
    package.loaded["tide.displays_hs"] = {
        new = function()
            return { state = function() return {} end, handle = function() return false end, read_ddc = function() end }
        end,
    }
    package.loaded["tide.settings_hs"] = nil
    local settings_hs = require("tide.settings_hs")
    local open = { "in", "re" }
    local s = settings_hs.new({
        adapter = {
            log = function() end,
            after = function(_, fn) fn() end,
        },
        wm = {
            muted = { list = {} },
            current_screen = function() return "A" end,
            screen_by_uuid = function() return { area = { x = 0, y = 0, w = 1920, h = 1080 } } end,
            own_window = function() end,
            floating_now = function() return {} end,
            listed = function() return open end,
        },
    })
    -- Closed: sends nothing.
    s.workspaces_changed()
    t.eq(#evals, 0)
    -- Open and load: push() sends initial state, unchanged workspaces_changed sends nothing.
    s.show()
    nav_cb("didFinishNavigation")
    evals = {}
    s.workspaces_changed()
    t.eq(#evals, 0)
    -- Adding an ad-hoc workspace pushes tide.openWorkspaces once.
    open = { "in", "re", "scratch" }
    s.workspaces_changed()
    t.eq(evals, { 'tide.openWorkspaces(["in", "re", "scratch"])' })
    s.workspaces_changed()
    t.eq(#evals, 1, "same list doesn't push again")
    -- Pruning pushes the shrunk list.
    open = { "in", "re" }
    s.workspaces_changed()
    t.eq(evals[2], 'tide.openWorkspaces(["in", "re"])')
    -- Closing stops updates.
    msg_cb({ body = { close = true } })
    open = { "in", "re", "later" }
    s.workspaces_changed()
    t.eq(#evals, 2)
    _G.hs = was
    package.loaded["tide.bluetooth_hs"] = saved_bt
    package.loaded["tide.netpower_hs"] = saved_np
    package.loaded["tide.sound_hs"] = saved_sound
    package.loaded["tide.displays_hs"] = saved_disp
    package.loaded["tide.settings_hs"] = nil
end)

t.done("settings")
