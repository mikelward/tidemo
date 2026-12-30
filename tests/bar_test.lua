local t = require("t")
local fake = require("fake")
local wm_mod = require("tide.wm")
local ffm_mod = require("tide.ffm")
local dashboard = require("tide.dashboard")
local bar = require("tide.bar")

t.test("the menu bar names each workspace, the one showing marked", function()
    t.eq(bar.title({
        { name = "in", here = true },
        { name = "docs", occupied = true },
        { name = "web" },
        { name = "chat", occupied = true, urgent = true },
    }), "[in] docs web chat!")
end)

t.test("a long name is cut at 16 characters with an ellipsis", function()
    t.eq(bar.short("ABC-123 fix the login page"), "ABC-123 fix the …")
    t.eq(bar.short("sixteen chars ok"), "sixteen chars ok")
    t.eq(bar.short("ééééééééééééééééé"), "éééééééééééééééé…", "by character, not byte")
    t.eq(bar.title({ { name = "a much longer name than that", here = true } }), "[a much longer na…]")
end)

local function two_displays(top)
    local a = fake.new()
    a.screens_[2] = { uuid = "B", area = { x = 1920, y = 25, w = 1920, h = 1055 }, full = { x = 1920, y = 0, w = 1920, h = 1080 } }
    a.add(1, { title = "Notes" })
    local wm = wm_mod.new(a, { top = top or bar.HEIGHT, workspaces = { "in" } })
    wm:sync()
    wm:reconcile()
    wm:retile()
    return a, wm
end

t.test("the strip sits along the top of the area, and tiling starts below it", function()
    local area = { x = 0, y = 25, w = 1920, h = 1055 }
    t.eq(bar.strip(area, 36), { x = 0, y = 25, w = 1920, h = 36 })
    t.eq(bar.below(area, 36), { x = 0, y = 61, w = 1920, h = 1019 })
end)

t.test("on a display with a notch, the bar goes up to the top of the screen", function()
    -- A 14-inch MacBook Pro's display, the menu bar hidden: macOS still
    -- keeps the notch's 32 px at the top.
    local notched = { area = { x = 0, y = 32, w = 1512, h = 950 }, full = { x = 0, y = 0, w = 1512, h = 982 }, notch = true }
    local strip, below = bar.place(notched, 36)
    t.eq(strip, { x = 0, y = 0, w = 1512, h = 36 }, "over the notch, its own height")
    t.eq(below, { x = 0, y = 36, w = 1512, h = 946 }, "windows start under the bar")
    local tall = { area = { x = 0, y = 38, w = 1728, h = 1079 }, full = { x = 0, y = 0, w = 1728, h = 1117 }, notch = true }
    strip, below = bar.place(tall, 36)
    t.eq(strip, { x = 0, y = 0, w = 1728, h = 38 }, "a notch taller than the bar: the notch's height")
    t.eq(below, { x = 0, y = 38, w = 1728, h = 1079 })
end)

t.test("without a notch, the bar sits at the top of the area as before", function()
    local plain = { area = { x = 0, y = 25, w = 1920, h = 1055 }, full = { x = 0, y = 0, w = 1920, h = 1080 } }
    local strip, below = bar.place(plain, 36)
    t.eq(strip, bar.strip(plain.area, 36), "a visible menu bar's room stays the menu bar's")
    t.eq(below, bar.below(plain.area, 36))
    plain.notch = true
    plain.area.y, plain.area.h = 0, 1080
    strip = bar.place(plain, 36)
    t.eq(strip.y, 0, "a notch flag with no room kept is just the top")
end)

t.test("a bar over a menu bar macOS keeps showing covers it, from the top of the screen", function()
    t.eq(bar.level({ menu_bar = true }), "status", "just above the menu bar's level")
    local shown = { area = { x = 0, y = 24, w = 1920, h = 1056 }, full = { x = 0, y = 0, w = 1920, h = 1080 }, menu_bar = true }
    local strip, below = bar.place(shown, 36)
    t.eq(strip, { x = 0, y = 0, w = 1920, h = 36 }, "over the 24 px menu bar, and on past it")
    t.eq(below, { x = 0, y = 36, w = 1920, h = 1044 })
    local notch = { area = { x = 0, y = 38, w = 1512, h = 944 }, full = { x = 0, y = 0, w = 1512, h = 982 }, menu_bar = true }
    strip, below = bar.place(notch, 36)
    t.eq(strip, { x = 0, y = 0, w = 1512, h = 38 }, "as tall as a notched Mac's menu bar")
    t.eq(below.y, 38)
end)

t.test("the room at the top is a notch, a menu bar that shows, or both", function()
    local full = { x = 0, y = 0, w = 1512, h = 982 }
    local function room(y, hidden)
        local notch, menu_bar = bar.top_room({ x = 0, y = y, w = 1512, h = 982 - y }, full, hidden)
        return { notch = notch, menu_bar = menu_bar }
    end
    t.eq(room(38, true), { notch = true, menu_bar = false }, "hidden: only a notch keeps room")
    t.eq(room(0, true), { notch = false, menu_bar = false })
    t.eq(room(38, false), { notch = true, menu_bar = true }, "a notched display's menu bar, shown, still keeps the title clear")
    t.eq(room(25, false), { notch = false, menu_bar = true }, "a plain display's")
    t.eq(room(0, false), { notch = false, menu_bar = true },
        "a menu bar that shows is covered even where macOS keeps no room for it")
end)

t.test("what macOS says about a notch beats the room it keeps", function()
    local full = { x = 1512, y = -200, w = 2560, h = 1440 }
    local area = { x = 1512, y = -167, w = 2560, h = 1407 }
    t.eq({ bar.top_room(area, full, false) }, { true, true }, "an external display's 33 px menu bar looks like a notch's")
    t.eq({ bar.top_room(area, full, false, false) }, { false, true }, "but macOS says it has none")
    t.eq({ bar.top_room(area, full, true, false) }, { false, false }, "hidden too")
    t.eq({ bar.top_room({ x = 0, y = 0, w = 1512, h = 982 }, { x = 0, y = 0, w = 1512, h = 982 }, false, true) },
        { true, true }, "and has one, even with no room kept")
end)

t.test("macOS's notch areas are matched to a display by its full frame", function()
    local external = { x = 1512, y = -200, w = 2560, h = 1440 }
    local builtin = { x = 0, y = 0, w = 1512, h = 982 }
    local areas = {
        { x = 0, y = 0, w = 1512, left = 662, right = 662 },
        { x = 1512, y = -200, w = 2560, left = 0, right = 0 },
    }
    t.eq(bar.notch_in(builtin, areas), true)
    t.eq(bar.notch_in(external, areas), false)
    t.eq(bar.notch_in({ x = 0, y = -982, w = 1512, h = 982 }, areas), nil, "a display stacked above, sharing x and width")
    t.eq(bar.notch_in(builtin, { { x = 0, y = 0, w = 1512 } }), nil, "no widths: guessed")
    t.eq(bar.notch_in(builtin, nil), nil, "couldn't read them: guessed")
    t.eq(bar.notch_in(builtin, "oops"), nil)
end)

t.test("with no room kept for a menu bar that shows, the bar covers it from the top, above its level", function()
    local s = { area = { x = 0, y = 0, w = 1920, h = 1080 }, full = { x = 0, y = 0, w = 1920, h = 1080 } }
    s.notch, s.menu_bar = bar.top_room(s.area, s.full, false)
    t.eq(bar.level(s), "status", "not floating, which the menu bar draws over")
    local strip, below = bar.place(s, 36)
    t.eq(strip, { x = 0, y = 0, w = 1920, h = 36 })
    t.eq(below.y, 36)
end)

-- A bar along the bottom (SPEC.md §8): the bottom of hs.screen's frame,
-- above a Dock that shows, with the menu bar and any notch left alone.
t.test("the position is top unless it's bottom", function()
    t.eq(bar.position("bottom"), "bottom")
    t.eq(bar.position("top"), "top")
    t.eq(bar.position(nil), "top", "unset")
    t.eq(bar.position("left"), "top", "anything else")
    t.eq(bar.position("menubar"), "menubar")
    t.eq(bar.position("menubar-middle"), "menubar-middle")
end)

-- Position: Menu bar (SPEC.md §8): no bar, and windows tile under macOS's
-- menu bar, which keeps the app's menus and every status item.
t.test("with Position: Menu bar there's no bar, and windows take macOS's whole frame", function()
    t.eq(bar.drawn("menubar"), false)
    t.eq(bar.drawn("top"), true)
    t.eq(bar.drawn("bottom"), true)
    t.eq(bar.drawn("menubar-middle"), false)
    t.eq(bar.place({ area = { x = 0, y = 24, w = 100, h = 50 } }, 36, nil, "menubar-middle").h, 0, "no strip in the middle either")
    t.eq(bar.keeps_off_top(true, true, "menubar"), false, "a hidden menu bar slides in over nothing of tide's")
    local s = { area = { x = 0, y = 24, w = 1920, h = 1056 }, full = { x = 0, y = 0, w = 1920, h = 1080 }, menu_bar = true }
    local strip, area = bar.place(s, 36, 68, "menubar")
    t.eq(strip.h, 0, "no strip")
    t.eq(area, s.area, "under the menu bar, with no floor")
    local a = fake.new()
    a.screens_[1] = { uuid = "A", area = { x = 0, y = 32, w = 1512, h = 950 }, full = { x = 0, y = 0, w = 1512, h = 982 }, notch = true }
    a.add(1, { title = "Notes" })
    local wm = wm_mod.new(a, { top = bar.HEIGHT, bar_position = "menubar", workspaces = { "in" } })
    wm:sync()
    wm:reconcile()
    wm:retile()
    t.eq(a.wins[1].frame.y, 32, "from just under the menu bar")
    t.eq(a.wins[1].frame.y + a.wins[1].frame.h, 32 + 950, "to the bottom of macOS's frame")
end)

t.test("a bar along the bottom takes the bottom of the area, and windows tile above it", function()
    -- The menu bar shown (24 px) and a Dock shown at the bottom (70 px):
    -- macOS's frame already leaves both out.
    local shown = { area = { x = 0, y = 24, w = 1920, h = 986 }, full = { x = 0, y = 0, w = 1920, h = 1080 }, menu_bar = true }
    local strip, area = bar.place(shown, 36, nil, "bottom")
    t.eq(strip, { x = 0, y = 24 + 986 - 36, w = 1920, h = 36 }, "just above the Dock, not over the menu bar")
    t.eq(area, { x = 0, y = 24, w = 1920, h = 950 }, "from under the menu bar down to the bar")
    local notched = { area = { x = 0, y = 32, w = 1512, h = 950 }, full = { x = 0, y = 0, w = 1512, h = 982 }, notch = true }
    strip, area = bar.place(notched, 36, 68, "bottom")
    t.eq(strip, { x = 0, y = 32 + 950 - 36, w = 1512, h = 36 }, "the notch's strip is left alone")
    t.eq(area, { x = 0, y = 32, w = 1512, h = 914 }, "and a floor, which is for the top, changes nothing")
    t.eq(bar.place({ area = { x = 0, y = 0, w = 100, h = 20 } }, 36, nil, "bottom"),
        { x = 0, y = 0, w = 100, h = 20 }, "a display shorter than the bar")
end)

t.test("a bar along the bottom floats, below the Dock's level, whatever is at the top", function()
    t.eq(bar.level({ menu_bar = true }, "bottom"), "floating", "not over the menu bar")
    t.eq(bar.level({ notch = true }, "bottom"), "floating")
    t.eq(bar.level({}, "bottom"), "floating")
    t.eq(bar.level({ menu_bar = true }, "top"), "status", "the top as before")
end)

t.test("a bar along the bottom never keeps the pointer off the top row", function()
    t.eq(bar.keeps_off_top(true, true, "bottom"), false, "a hidden menu bar slides in over nothing of tide's")
    t.eq(bar.keeps_off_top(true, true, "top"), true)
end)

t.test("windows tile above a bar along the bottom, and a notched display keeps its title", function()
    local a = fake.new()
    a.screens_[1] = { uuid = "A", area = { x = 0, y = 32, w = 1512, h = 950 }, full = { x = 0, y = 0, w = 1512, h = 982 }, notch = true }
    a.add(1, { title = "Notes" })
    local wm = wm_mod.new(a, { top = bar.HEIGHT, bar_position = "bottom", workspaces = { "in" } })
    wm:sync()
    wm:reconcile()
    wm:retile()
    t.eq(a.wins[1].frame.y, 32, "from the top of macOS's frame")
    t.eq(a.wins[1].frame.y + a.wins[1].frame.h, 32 + 950 - bar.HEIGHT, "down to the bar")
    t.eq(bar.state(wm, "A", "Notes", {}).notch, false, "the bar is away from the notch")
    t.eq(bar.state(wm, "A", "Notes", {}).title, "Notes")
    wm.bar_position = "top"
    wm:retile()
    t.eq(a.wins[1].frame.y, bar.HEIGHT, "back under a bar at the top, at once")
    t.eq(bar.state(wm, "A", "Notes", {}).notch, true)
end)

t.test("a bar's tip opens above a bar along the bottom", function()
    local frame = { x = 1920, y = 1000, w = 1920, h = 36 }
    t.eq(bar.tip_frame(frame, 960, 400, 26, "bottom"), { x = 1920 + 760, y = 1000 - 6 - 26, w = 400, h = 26 })
    t.eq(bar.tip_frame(frame, 50, 400, 26, "bottom").x, 1920 + 6, "held off the left edge")
end)

t.test("the bar's menus open under a bar at the top and above one along the bottom", function()
    local menu = { { title = "Lock" }, { title = "-" }, { title = "Sleep" } }
    t.eq(bar.menu_height(menu), bar.MENU_PAD + 2 * bar.MENU_ROW + bar.MENU_SEPARATOR)
    local top = { x = 0, y = 0, w = 1920, h = 36 }
    t.eq(bar.menu_point(top, 100, menu), { x = 100, y = 36 })
    local bottom = { x = 0, y = 1044, w = 1920, h = 36 }
    t.eq(bar.menu_point(bottom, 100, menu, "bottom"), { x = 100, y = 1044 - bar.menu_height(menu) },
        "its bottom on the bar's top")
end)

t.test("a bar along the bottom leaves banners where macOS puts them", function()
    local notices = require("tide.notices")
    local bars = { A = { x = 0, y = 1044, w = 1920, h = 36 } }
    t.eq(notices.clearance({ x = 1500, y = 30, w = 400, h = 80 }, bars), 0)
end)

t.test("Show Menu Bar ends on Esc or a click below the bars, not on the menu bar", function()
    local frames = { A = { x = 0, y = 0, w = 1920, h = 36 }, B = { x = 1920, y = 0, w = 1280, h = 36 } }
    t.eq(bar.reveal_done(frames, "key", "escape", 0, 0), true)
    t.eq(bar.reveal_done(frames, "key", "a", 0, 0), false, "typing in a menu keeps it")
    t.eq(bar.reveal_done(frames, "mouse", nil, 100, 10), false, "a menu's title")
    t.eq(bar.reveal_done(frames, "mouse", nil, 2000, 10), false, "on the other display's")
    t.eq(bar.reveal_done(frames, "mouse", nil, 100, 200), true, "a menu item, or anywhere else")
    t.eq(bar.reveal_done(frames, "key", "return", 0, 0), true, "choosing an item by key")
end)

t.test("Show Menu Bar ends when a menu's item is chosen by dragging from its title", function()
    local frames = { A = { x = 0, y = 0, w = 1920, h = 36 } }
    local watched = {}
    for _, name in ipairs(bar.REVEAL_EVENTS) do
        watched[name] = true
    end
    t.eq(watched.leftMouseUp and watched.rightMouseUp, true, "the release is watched")
    t.eq(bar.reveal_done(frames, "mouse", nil, 100, 10), false, "the press on the title")
    t.eq(bar.reveal_done(frames, "mouse", nil, 120, 140), true, "the release on the item")
end)

t.test("a bar over a notch sits at the main menu's level, the lowest macOS leaves there", function()
    t.eq(bar.level({ notch = true }), "mainMenu")
    t.eq(bar.level({}), "floating", "elsewhere, below the menu bar, which shows over it")
end)

t.test("windows tile below where the bar really is, when macOS moved it down", function()
    local notched = { area = { x = 0, y = 32, w = 1512, h = 950 }, full = { x = 0, y = 0, w = 1512, h = 982 }, notch = true }
    local strip, below = bar.place(notched, 36, 68)
    t.eq(strip, { x = 0, y = 0, w = 1512, h = 36 }, "still asked for at the top")
    t.eq(below, { x = 0, y = 68, w = 1512, h = 914 }, "but windows start under the bar's real bottom")
    _, below = bar.place(notched, 36, 30)
    t.eq(below.y, 36, "a floor above the strip's bottom changes nothing")
    local a = fake.new()
    a.screens_[1] = notched
    notched.uuid = "A"
    a.add(1, { title = "Notes" })
    local wm = wm_mod.new(a, { top = bar.HEIGHT, workspaces = { "in" } })
    wm:sync()
    wm:reconcile()
    wm.bar_floor.A = 68
    wm:retile()
    t.eq(a.wins[1].frame.y, 68)
    t.eq(a.wins[1].frame.h, 914)
end)

t.test("a display with a notch tiles under the raised bar, and sends its title for the page to place", function()
    local a = fake.new()
    a.screens_[1] = { uuid = "A", area = { x = 0, y = 32, w = 1512, h = 950 }, full = { x = 0, y = 0, w = 1512, h = 982 }, notch = true }
    a.add(1, { title = "Notes" })
    local wm = wm_mod.new(a, { top = bar.HEIGHT, workspaces = { "in" } })
    wm:sync()
    wm:reconcile()
    wm:retile()
    t.eq(a.wins[1].frame.y, 36)
    t.eq(a.wins[1].frame.h, 946)
    a.focus_ = 1
    t.eq(bar.state(wm, "A", "Notes", {}).title, "Notes", "the page shows it beside the notch, if centered")
    t.eq(bar.state(wm, "A", "Notes", {}).notch, true, "the page keeps the middle clear")
    local opened
    bar.handle(wm, { uuid = "A", workspaces = true }, { workspaces = function(uuid) opened = uuid end })
    t.eq(opened, "A", "the +n chip opens the switcher's Workspaces")
end)

t.test("the Bar page lists every icon once, in the order you chose", function()
    local ids = function(list)
        local out = {}
        for i, e in ipairs(list) do
            out[i] = e.id .. (e.shown and "" or "-")
        end
        return table.concat(out, " ")
    end
    t.eq(ids(bar.icon_list(nil)),
        "source awake camera mic bluetooth headphones volume network battery sysmon tray- session",
        "the bar's own order, other apps' icons off")
    t.eq(ids(bar.icon_list({
        { id = "battery", shown = true },
        { id = "source", shown = false },
        { id = "nonsense", shown = true },
        { id = "battery", shown = false },
        "junk",
    })),
        "battery sysmon tray- session source- awake camera mic bluetooth headphones volume network",
        "unknown and repeated ids are dropped; a missing one goes in after the icon it follows")
    t.eq(ids(bar.icon_list({ { id = "session" }, { id = "mic", shown = "yes" } })),
        "source awake camera session mic bluetooth headphones volume network battery sysmon tray-",
        "a missing or odd shown is the icon's own")
    t.eq(ids(bar.icon_list("top")), ids(bar.icon_list(nil)), "anything but a list is the default")
    t.eq(bar.icon_list(nil)[1].label, "Keyboard")
    -- The clocks were an icon once; a list from then has them dropped,
    -- since they're the layout's now.
    t.eq(ids(bar.icon_list({ { id = "clock", shown = false } })), ids(bar.icon_list(nil)), "no clock among the icons")
end)

t.test("the Bar page's layout lists every item once, in its zone", function()
    local ids = function(list)
        local out = {}
        for i, e in ipairs(list) do
            out[i] = e.id .. ":" .. e.zone .. (e.shown and "" or "-")
        end
        return table.concat(out, " ")
    end
    t.eq(ids(bar.layout_list(nil)), "logo:left workspaces:left title:center icons:right clocks:right",
        "unless set, the bar as it's always been, the clocks after the icons")
    t.eq(ids(bar.layout_list({
        { id = "icons", zone = "left", shown = true },
        { id = "nonsense", zone = "left", shown = true },
        { id = "title", zone = "middle", shown = false },
        { id = "icons", zone = "right", shown = false },
        "junk",
    })), "logo:left workspaces:left icons:left clocks:right title:center-",
        "unknown and repeated ids dropped, an unknown zone the item's own, a missing item after the one it follows")
    t.eq(ids(bar.layout_list({ { id = "workspaces", zone = "center" } })),
        "logo:left workspaces:center title:center icons:right clocks:right", "a missing shown is the item's own")
    t.eq(ids(bar.layout_list("top")), ids(bar.layout_list(nil)), "anything but a list is the default")
    t.eq(bar.layout_list(nil)[3].label, "Window title")
    t.eq(bar.stored_layout({ { id = "title", zone = "left", shown = true } }), {
        { id = "logo", zone = "left", shown = true },
        { id = "workspaces", zone = "left", shown = true },
        { id = "title", zone = "left", shown = true },
        { id = "icons", zone = "right", shown = true },
        { id = "clocks", zone = "right", shown = true },
    }, "kept whole, without labels")
    -- Clocks turned off when they were an icon stay off, until the layout
    -- says otherwise.
    local old_icons = { { id = "clock", shown = false }, { id = "battery", shown = true } }
    t.eq(ids(bar.layout_list(nil, old_icons)), "logo:left workspaces:left title:center icons:right clocks:right-")
    t.eq(ids(bar.layout_list({ { id = "clocks", zone = "center", shown = true } }, old_icons)),
        "logo:left workspaces:left title:center icons:right clocks:center", "the layout's own choice wins")
    t.eq(bar.stored_layout(nil, old_icons)[5], { id = "clocks", zone = "right", shown = false })
end)

t.test("a bad layout fails at load, naming the setting, and the default stands", function()
    t.eq(bar.check_layout(nil), true)
    t.eq(bar.check_layout({}), true)
    t.eq(bar.check_layout({ { id = "workspaces", zone = "center", shown = true }, { id = "newer", zone = "left", shown = false } }), true,
        "an id this bar doesn't know is dropped later, not an error")
    for _, bad in ipairs({
        "top",
        { { id = "workspaces", zone = "middle", shown = true } },
        { { id = "workspaces", zone = "center" } },
        { { id = "workspaces", zone = "center", shown = "yes" } },
        { { id = "Workspaces", zone = "center", shown = true } },
        { { id = "workspaces", zone = "center", shown = true, extra = 1 } },
        { key = { id = "workspaces", zone = "center", shown = true } },
        { "workspaces" },
    }) do
        local ok, why = bar.check_layout(bad)
        t.eq(ok, nil)
        t.eq(why:find(bar.LAYOUT_KEY, 1, true) ~= nil, true, why)
    end
    local logged = {}
    local log = function(s)
        logged[#logged + 1] = s
    end
    t.eq(bar.loaded_layout("top", log), nil)
    t.eq(logged, { "bar: " .. bar.LAYOUT_KEY
        .. ' must be a list like [{"id": "workspaces", "zone": "center", "shown": true}]; using the default layout' })
    local good = { { id = "title", zone = "left", shown = true } }
    t.eq(bar.loaded_layout(good, log), good)
    t.eq(#logged, 1, "a good one says nothing")
end)

t.test("the bar draws the shown icons, other apps' only at the top", function()
    local stored = {}
    for i, e in ipairs(bar.icon_list(nil)) do
        stored[i] = { id = e.id, shown = e.id == "tray" or (e.id ~= "mic" and e.id ~= "session" and e.shown) }
    end
    table.insert(stored, 1, table.remove(stored, 11))
    t.eq(bar.shown_icons(stored, "top"),
        { "tray", "source", "awake", "camera", "bluetooth", "headphones", "volume", "network", "battery", "sysmon" })
    t.eq(bar.shown_icons(stored, "bottom"),
        { "source", "awake", "camera", "bluetooth", "headphones", "volume", "network", "battery", "sysmon" },
        "along the bottom macOS's menu bar already shows them")
end)

t.test("the tray icon shows the menu bar on its display", function()
    local _, wm = two_displays()
    local on
    bar.handle(wm, { uuid = "B", tray = true }, { tray = function(uuid) on = uuid end })
    t.eq(on, "B")
end)

t.test("a right-click opens its item's settings page, or the first", function()
    local _, wm = two_displays()
    local shown = {}
    local act = { settings = function(page) shown[#shown + 1] = page end }
    bar.handle(wm, { uuid = "A", settings = "clocks" }, act)
    bar.handle(wm, { uuid = "A", settings = "" }, act)
    bar.handle(wm, { uuid = "A", settings = 3 }, act)
    -- "" goes on as it is, so an open window turns to its first page too.
    t.eq(shown, { "clocks", "" }, "a page that isn't a name opens nothing")
end)

t.test("with the bar on, windows tile below it and maximize stops at it", function()
    local a, wm = two_displays()
    a.add(2, {})
    wm:sync()
    wm:retile()
    t.eq(a.wins[1].frame.y, 61)
    t.eq(a.wins[2].frame.y, 61)
    t.eq(a.wins[1].frame.h, 1019)
    a.focus_ = 1
    wm:act("maximize")
    t.eq(a.wins[1].frame, { x = 0, y = 61, w = 1920, h = 1019 })
end)

t.test("with the bar off, tiling has the whole area", function()
    local a = two_displays(0)
    t.eq(a.wins[1].frame.y, 25)
end)

t.test("focus follows mouse pauses over the bar, as over the menu bar", function()
    local _, wm = two_displays()
    local ffm = ffm_mod.new(wm, wm.a, {})
    t.eq(ffm:paused(100, 40, false), true)
    t.eq(ffm:paused(100, 80, false), false)
end)

t.test("every display's bar marks the one workspace showing, and the title shows on the focused one", function()
    local a, wm = two_displays()
    a.focus_ = 1
    wm:ensure_ws("2")
    local sa = bar.state(wm, "A", "Notes", {})
    local sb = bar.state(wm, "B", "Notes", {})
    t.eq(sa.workspaces[1], {
        n = "in",
        current = true,
        occupied = true,
        urgent = false,
        apps = {},
        wins = {},
        more = 0,
    })
    t.eq(sb.workspaces[1].current, true, "B shows it too")
    t.eq(sa.workspaces[2].n, "2")
    t.eq(sa.workspaces[2].current, false)
    t.eq(sb.workspaces[2].current, false)
    t.eq(sa.title, "Notes")
    t.eq(sb.title, "")
    t.eq(sb.uuid, "B")
end)

t.test("the title follows the focused window, not where the keys act", function()
    local a, wm = two_displays()
    a.focus_ = 1
    -- Super+Right onto B, which has nothing of this workspace: the keys
    -- go there, focus stays on window 1 on A.
    wm:act("select", 1)
    t.eq(wm:current_screen(), "B")
    t.eq(bar.state(wm, "A", "Notes", {}).title, "Notes")
    t.eq(bar.state(wm, "B", "Notes", {}).title, "")
end)

t.test("a bar's messages act on its own display, not where the keys are", function()
    local a, wm = two_displays()
    a.focus_ = 1
    t.eq(wm:current_screen(), "A")
    local opened, dash = {}, {}
    local act = {
        open = function(url)
            opened[#opened + 1] = url
        end,
        dashboard = function(uuid)
            dash[#dash + 1] = uuid
        end,
    }
    bar.handle(wm, { uuid = "B", dashboard = true }, act)
    t.eq(dash, { "B" })
    -- tide's logo: the switcher, opened or closed by Hammerspoon.
    local switched = {}
    act.switcher = function(uuid)
        switched[#switched + 1] = uuid
    end
    bar.handle(wm, { uuid = "B", switcher = true }, act)
    t.eq(switched, { "B" })
    t.eq(dash, { "B" }, "the logo isn't the clocks")
    wm:ensure_ws("4")
    bar.handle(wm, { uuid = "B", show = "4" }, act)
    t.eq(wm.current, "4")
    t.eq(wm:current_screen(), "B", "nothing to focus there, so the keys stay on B")
    bar.handle(wm, { uuid = "B", show = "nothing" }, act)
    t.eq(wm.current, "4", "a name with no workspace does nothing")
    bar.handle(wm, { uuid = "B", step = -1 }, act)
    t.eq(wm.current, "in")
    bar.handle(wm, { uuid = "B", open = "wifi" }, act)
    bar.handle(wm, { uuid = "B", open = "nothing" }, act)
    t.eq(opened, { bar.PANES.wifi })
end)

t.test("a bar's toggles, volume steps and volume popover go to Hammerspoon", function()
    local _, wm = two_displays()
    local got = {}
    local act = {
        toggle = function(what)
            got[#got + 1] = "toggle " .. what
        end,
        volume = function(d)
            got[#got + 1] = "volume " .. d
        end,
    }
    act.sound = function(uuid, at)
        got[#got + 1] = "sound " .. uuid .. " " .. tostring(at.right)
    end
    bar.handle(wm, { uuid = "B", toggle = "mic" }, act)
    bar.handle(wm, { uuid = "B", volume = -1 }, act)
    bar.handle(wm, { uuid = "B", sound = { right = 1730 } }, act)
    bar.handle(wm, { uuid = "B", sound = "junk" }, act)
    t.eq(got, { "toggle mic", "volume -1", "sound B 1730" })
end)

t.test("a bar's clocks, kept while a file is wrong, go to Hammerspoon", function()
    local _, wm = two_displays()
    local kept
    bar.handle(wm, { uuid = "B", goodClocks = { { zone = "Asia/Tokyo", label = "TYO" } } }, {
        good_clocks = function(c)
            kept = c
        end,
    })
    t.eq(kept, { { zone = "Asia/Tokyo", label = "TYO" } })
end)

t.test("hovering a bar's title or an item with a tip asks Hammerspoon for it, naming the display", function()
    local _, wm = two_displays()
    local got = {}
    local act = {
        tip = function(uuid, tip)
            got[#got + 1] = { uuid, tip.text, tip.x }
        end,
    }
    bar.handle(wm, { uuid = "B", tip = { text = "A long title", x = 500 } }, act)
    bar.handle(wm, { uuid = "B", tip = { text = "" } }, act)
    bar.handle(wm, { uuid = "B", tip = { text = "Microphone", x = 1800 } }, act)
    t.eq(got, { { "B", "A long title", 500 }, { "B", "" }, { "B", "Microphone", 1800 } })
end)

t.test("a tip sits below the bar, centered on its item, on its display", function()
    local frame = { x = 1920, y = 25, w = 1920, h = 30 }
    t.eq(bar.tip_frame(frame, 960, 400, 26), { x = 1920 + 760, y = 25 + 30 + 6, w = 400, h = 26 })
    t.eq(bar.tip_frame(frame, 50, 400, 26).x, 1920 + 6, "held off the left edge")
    t.eq(bar.tip_frame(frame, 1900, 400, 26).x, 1920 + 1920 - 6 - 400, "and the right")
end)

t.test("the title's tip goes with its bar: hidden, removed or moved", function()
    local frame = { x = 0, y = 25, w = 1920, h = 30 }
    local views = { A = { frame = { x = 0, y = 25, w = 1920, h = 30 } } }
    t.eq(bar.tip_orphaned("A", frame, views), false, "still there")
    views.A.hidden = true
    t.eq(bar.tip_orphaned("A", frame, views), true, "hidden for a full-screen window")
    views.A.hidden = false
    t.eq(bar.tip_orphaned("A", frame, views), false, "shown again")
    views.A.frame = { x = 0, y = 25, w = 1440, h = 30 }
    t.eq(bar.tip_orphaned("A", frame, views), true, "its display changed size")
    t.eq(bar.tip_orphaned("B", frame, views), true, "its display was removed")
end)

t.test("the title's tip is as wide as the title, wrapping a long one", function()
    t.eq({ bar.tip_size(200.4, 15, 600) }, { 219, 25 })
    t.eq({ bar.tip_size(1500, 15, 600) }, { 618, 15 * 4 + 10 }, "three lines' worth, and one to spare")
end)

t.test("a chip shows no app icons for windows that don't want attention", function()
    local a, wm = two_displays()
    for id = 2, 4 do
        a.add(id, { app = "app" .. id })
    end
    wm:sync()
    local asked = 0
    local s = bar.state(wm, "A", "", {}, function()
        asked = asked + 1
        return "data:x"
    end)
    t.eq(s.workspaces[1].occupied, true)
    t.eq(s.workspaces[1].apps, {})
    t.eq(s.workspaces[1].more, 0)
    t.eq(asked, 0, "no icon is made for a chip that shows none")
    t.eq(s.app_icons, {})
end)

t.test("a chip names its windows wanting attention, in layout order, up to five, then how many more", function()
    local a, wm = two_displays()
    for id = 2, 8 do
        a.add(id, { app = "app" .. id })
    end
    a.add(9, { app = "float", frame = { x = 300, y = 300, w = 200, h = 200 } })
    wm:sync()
    wm.windows[9].floating = true
    wm:retile()
    -- All but window 3 want attention, marked in no particular order.
    for _, id in ipairs({ 9, 5, 1, 2, 8, 4, 7, 6 }) do
        wm.attention:activated(id, wm.windows[id].app)
    end
    local seen = {}
    local s = bar.state(wm, "A", "", {}, function(app)
        seen[#seen + 1] = app
        return app ~= "app4" and ("data:" .. app) or nil
    end)
    local wins, apps = {}, {}
    for _, id in ipairs(wm:part("in", "A").order) do
        if id ~= 3 and #wins < bar.CHIP_APPS then
            wins[#wins + 1] = id
            apps[#apps + 1] = wm.windows[id].app
        end
    end
    t.eq(s.workspaces[1].wins, wins)
    t.eq(s.workspaces[1].apps, apps)
    t.eq(s.workspaces[1].more, 3, "two more tiles and the float")
    t.eq(s.workspaces[2], nil, "B has no workspace of its own")
    -- Icons only for the apps shown, each asked for once.
    t.eq(#seen, 5)
    for _, app in ipairs(apps) do
        t.eq(s.app_icons[app], app ~= "app4" and ("data:" .. app) or false)
    end
    t.eq(s.app_icons.float, nil)
end)

t.test("a notifying app's icon shows on the chip of its last used window", function()
    local a, wm = two_displays()
    a.add(2, { app = "chat" })
    wm:sync()
    wm.attention:notified("chat")
    local s = bar.state(wm, "A", "", {})
    t.eq(s.workspaces[1].apps, { "chat" })
    t.eq(s.workspaces[1].wins, { 2 })
end)

t.test("floats follow a workspace's tiles in its chip", function()
    local a, wm = two_displays()
    a.add(2, { app = "float" })
    wm:sync()
    wm.windows[2].floating = true
    wm.attention:activated(2, "float")
    wm.attention:activated(1, "com.example.app")
    t.eq(bar.state(wm, "A", "", {}).workspaces[1].apps, { "com.example.app", "float" })
end)

t.test("clicking an attention icon focuses its window, bringing its hidden workspace to every display", function()
    local a, wm = two_displays()
    a.focus_ = 1
    wm:send(1, "web")
    wm:sync()
    wm:reconcile()
    t.eq(wm:shown("web"), false)
    wm.attention:activated(1, "com.example.app")
    -- From JSON, the id may come back as a float.
    bar.handle(wm, { uuid = "B", focus = 1.0 }, {})
    t.eq(wm.current, "web")
    t.eq(wm.windows[1].screen, "A", "it stays on its own display")
    t.eq(a.focus_, 1)
end)

t.test("clicking an attention icon on the workspace showing only focuses it", function()
    local a, wm = two_displays()
    a.add(2, { app = "chat" })
    wm:sync()
    wm:reconcile()
    a.focus_ = 1
    bar.handle(wm, { uuid = "B", focus = 2 }, {})
    t.eq(wm.current, "in")
    t.eq(a.focus_, 2)
    -- A window that's gone does nothing.
    bar.handle(wm, { uuid = "B", focus = 99 }, {})
    t.eq(a.focus_, 2)
end)

t.test("the bar hides on a display while a window there is in tide's full screen", function()
    local a, wm = two_displays()
    a.focus_ = 1
    t.eq(bar.hidden(wm, "A"), false)
    wm:act("fullscreen")
    t.eq(bar.hidden(wm, "A"), true)
    t.eq(bar.hidden(wm, "B"), false)
    -- Maximized stops at the bar, so the bar stays.
    wm:act("maximize")
    t.eq(bar.hidden(wm, "A"), false)
    wm:act("fullscreen")
    a.wins[1].minimized = true
    t.eq(bar.hidden(wm, "A"), false, "a minimized window covers nothing")
    a.wins[1].minimized = false
    wm:act("restore")
    t.eq(bar.hidden(wm, "A"), false, "and it comes back after")
end)

t.test("the bar hides on a display while the focused window is in macOS's full screen there", function()
    local a, wm = two_displays()
    a.focus_ = 1
    a.wins[1].fullscreen = true
    a.wins[1].frame = { x = 0, y = 0, w = 1920, h = 1080 }
    t.eq(bar.hidden(wm, "A"), true)
    t.eq(bar.hidden(wm, "B"), false)
    a.wins[1].frame = { x = 1920, y = 0, w = 1920, h = 1080 }
    t.eq(bar.hidden(wm, "A"), false)
    t.eq(bar.hidden(wm, "B"), true)
    a.wins[1].fullscreen = false
    t.eq(bar.hidden(wm, "B"), false)
end)

t.test("double-clicking a bar's title maximizes the focused window on that display only", function()
    local a, wm = two_displays()
    a.focus_ = 1
    bar.handle(wm, { uuid = "B", maximize = true }, {})
    t.eq(wm.windows[1].big, nil, "the title isn't on B")
    bar.handle(wm, { uuid = "A", maximize = true }, {})
    t.eq(wm.windows[1].big, "max")
    t.eq(a.wins[1].frame, { x = 0, y = 61, w = 1920, h = 1019 })
    bar.handle(wm, { uuid = "A", maximize = true }, {})
    t.eq(wm.windows[1].big, nil, "again puts it back")
end)

t.test("scrolling on any display's bar steps from the workspace showing, stopping at the first and last", function()
    local _, wm = two_displays()
    wm:ensure_ws("3")
    t.eq(bar.step(wm, "B", 1), "3")
    t.eq(bar.step(wm, "A", 1), "3")
    t.eq(bar.step(wm, "B", -1), "in")
    wm:show("3")
    t.eq(bar.step(wm, "B", 1), "3")
    t.eq(bar.step(wm, "A", -1), "in")
end)

t.test("the battery shows its rounded percentage and whether it's charging", function()
    t.eq(bar.icons({ battery = { percent = 83.6, charging = true } }).battery,
        { percent = 84, charging = true, text = "84%", tip = "Battery 84%, charging" })
    t.eq(bar.icons({}).battery, nil)
end)

-- A Mac mini has no battery, and Hammerspoon says its percentage is NaN
-- rather than nil: the bar showed "nan%".
t.test("a Mac with no battery shows no battery, though macOS says NaN", function()
    t.eq(bar.icons({ battery = { percent = 0 / 0 } }).battery, nil)
    t.eq(bar.icons({ battery = { percent = math.huge } }).battery, nil)
    t.eq(bar.icons({ battery = { percent = -1 } }).battery, nil)
end)

t.test("the battery's tip says how long until full or empty, when macOS knows", function()
    local tip = function(b)
        b.percent = b.percent or 50
        return bar.icons({ battery = b }).battery.tip
    end
    t.eq(tip({ charging = true, to_full = 65 }), "Battery 50%, charging, full in 1:05")
    t.eq(tip({ charging = true, to_full = -1 }), "Battery 50%, charging")
    t.eq(tip({ remaining = 192 }), "Battery 50%, 3:12 left")
    t.eq(tip({ remaining = -1 }), "Battery 50%")
    t.eq(tip({ percent = 100, charged = true, remaining = -2 }), "Battery 100%, charged")
end)

t.test("a fractional time estimate still shows as hours and minutes", function()
    t.eq(bar.icons({ battery = { percent = 50, remaining = 192.6 } }).battery.tip, "Battery 50%, 3:12 left")
    t.eq(bar.icons({ battery = { percent = 50, charging = true, to_full = 64.9 } }).battery.tip,
        "Battery 50%, charging, full in 1:04")
end)

t.test("one reading that makes no sense drops that item, not the bar", function()
    local errs = {}
    local icons = bar.icons({ battery = { percent = "lots" }, mic = { muted = true }, awake = true }, function(name, err)
        errs[#errs + 1] = name .. ": " .. tostring(err)
    end)
    t.eq(icons.battery, nil)
    t.eq(icons.mic, { muted = true })
    t.eq(icons.awake, { on = true })
    t.eq(#errs, 1)
    t.eq(errs[1]:find("^battery: ") ~= nil, true)
end)

t.test("the microphone shows muted or not, and no in-use light", function()
    t.eq(bar.icons({ mic = { muted = true } }).mic, { muted = true })
    t.eq(bar.icons({ mic = {} }).mic, { muted = false })
    -- Hammerspoon's in-use reading is the whole device's, so even if a
    -- reader passed it along, the bar wouldn't show it.
    t.eq(bar.icons({ mic = { muted = false, in_use = true } }).mic, { muted = false })
    t.eq(bar.icons({}).mic, nil)
end)

t.test("the camera shows only while something has it on", function()
    t.eq(bar.icons({ camera = { in_use = true } }).camera, { in_use = true })
    t.eq(bar.icons({ camera = { in_use = false } }).camera, nil)
    t.eq(bar.icons({}).camera, nil)
end)

t.test("the input source shows only with more than one, as a short label", function()
    local one = { current = "U.S.", list = { { name = "U.S." } } }
    local two = { current = "Dvorak", list = { { name = "U.S." }, { name = "Dvorak" } } }
    t.eq(bar.icons({ source = one }).source, nil)
    t.eq(bar.icons({ source = two }).source, { label = "DVO", name = "Dvorak" })
    t.eq(bar.source_label("U.S."), "US")
    t.eq(bar.source_label("Pinyin - Simplified"), "PIN")
end)

t.test("a click on the input source goes to the next one, wrapping", function()
    local list = { { name = "U.S." }, { name = "Dvorak" }, { name = "Pinyin", method = true } }
    t.eq(bar.next_source(list, "U.S.").name, "Dvorak")
    t.eq(bar.next_source(list, "Pinyin").name, "U.S.")
    t.eq(bar.next_source(list, "gone").name, "U.S.")
end)

t.test("keep awake shows whether it's on", function()
    t.eq(bar.icons({ awake = true }).awake, { on = true })
    t.eq(bar.icons({ awake = false }).awake, { on = false })
    t.eq(bar.icons({}).awake, nil)
end)

t.test("keep awake says when presenter mode is on, whatever the assertion reads", function()
    t.eq(bar.icons({ awake = true, presenting = true }).awake, { on = true, presenting = true })
    t.eq(bar.icons({ awake = false, presenting = true }).awake, { on = true, presenting = true })
    t.eq(bar.icons({ presenting = true }).awake, { on = true, presenting = true })
    t.eq(bar.icons({ awake = true, presenting = false }).awake, { on = true })
end)

t.test("Super+S keeps awake and Super+P turns on presenter mode", function()
    local keys = require("tide.keys")
    local found = {}
    for _, b in ipairs(keys.map) do
        if not b.shift and (b.key == "s" or b.key == "p") then
            found[b.key] = b.action
        end
    end
    t.eq(found, { s = "keep_awake", p = "presenter" })
    local _, wm = two_displays()
    local calls = {}
    wm.toggle_keep_awake = function()
        calls[#calls + 1] = "awake"
    end
    wm.toggle_presenter = function()
        calls[#calls + 1] = "presenter"
    end
    wm:act("keep_awake")
    wm:act("presenter")
    t.eq(calls, { "awake", "presenter" })
end)

t.test("a VPN's interfaces are its tunnels, not a link", function()
    for _, name in ipairs({ "utun0", "utun12", "ipsec0", "ppp0", "tun3", "tap1" }) do
        t.eq(bar.is_vpn(name), true, name)
    end
    for _, name in ipairs({ "en0", "en7", "bridge0", "awdl0", "utun", "lo0", "", false }) do
        t.eq(bar.is_vpn(name), false, tostring(name))
    end
end)

t.test("a VPN carrying all traffic shows the link under it, with the lock", function()
    local joined = { power = true, rssi = -55, ssid = "home", interface = "en0" }
    t.eq(bar.icons({ wifi = joined, network = { primary = "utun4" } }).network, { kind = "wifi", vpn = true })
    t.eq(bar.icons({ wifi = { power = true, rssi = 0, interface = "en0" }, network = { primary = "utun4" } }).network,
        { kind = "wired", vpn = true }, "Wi-Fi on but not joined: the VPN runs over a wire")
    t.eq(bar.icons({ network = { primary = "ppp0" } }).network, { kind = "wired", vpn = true })
end)

t.test("a VPN carrying only some traffic still shows the lock", function()
    local wifi = { power = true, rssi = -55, interface = "en0" }
    local en0 = { interface = "en0", type = "IEEE80211" }
    local function network(svc)
        return bar.icons({ wifi = wifi, network = { primary = "en0", services = { en0, svc } } }).network
    end
    t.eq(network({ interface = "utun3", type = "VPN", subtype = "com.wireguard.macos" }), { kind = "wifi", vpn = true })
    t.eq(network({ interface = "ipsec0", type = "IPSec" }), { kind = "wifi", vpn = true })
    t.eq(network({ interface = "ppp0", type = "PPP", subtype = "L2TP" }), { kind = "wifi", vpn = true })
    t.eq(network({ interface = "en7", type = "Ethernet" }), { kind = "wifi" }, "no tunnel, no lock")
end)

t.test("a tunnel with no VPN service behind it isn't a VPN", function()
    local wifi = { power = true, rssi = -55, interface = "en0" }
    local function network(svc)
        return bar.icons({ wifi = wifi, network = { primary = "en0", services = { svc } } }).network
    end
    t.eq(network({ interface = "utun2" }), { kind = "wifi" }, "macOS's own utun, with no Setup: interface")
    t.eq(network({ interface = "utun5", type = "Ethernet" }), { kind = "wifi" }, "not a VPN's type")
    t.eq(network({ interface = "ppp0", type = "PPP", subtype = "PPPoE" }), { kind = "wifi" }, "PPPoE is a link")
    t.eq(network("utun3"), { kind = "wifi" }, "a bare name is no service")
end)

t.test("the CPU's share is busy ticks over all ticks between readings", function()
    t.eq(bar.cpu_share({ active = 100, idle = 300 }, { active = 130, idle = 370 }), 0.3)
    t.eq(bar.cpu_share(nil, { active = 130, idle = 370 }), nil, "the first reading has nothing to compare")
    t.eq(bar.cpu_share({ active = 100, idle = 300 }, { active = 100, idle = 300 }), nil, "no time passed")
    t.eq(bar.cpu_share({ active = 500, idle = 900 }, { active = 10, idle = 20 }), nil, "the counters went back")
end)

t.test("memory in use is wired, active and compressed pages", function()
    local vm = { pageSize = 16384, memSize = 16384 * 1000, pagesWiredDown = 200, pagesActive = 300, pagesUsedByVMCompressor = 100 }
    t.eq(bar.memory(vm), { used = 600 * 16384, total = 16384 * 1000 })
    vm.pagesUsedByVMCompressor = nil
    t.eq(bar.memory(vm), nil, "a missing count: no reading")
    t.eq(bar.memory(nil), nil)
end)

t.test("the system monitor shows CPU %, colored as tide's when hot, throttling or short of memory", function()
    local mem = { used = 5, total = 10 }
    t.eq(bar.icons({ sysmon = { cpu = 0.234, memory = mem, thermal = "nominal" } }).sysmon,
        { text = "23%", tone = "normal", tip = "CPU 23%" })
    t.eq(bar.icons({ sysmon = { cpu = 0.2, thermal = "fair" } }).sysmon.tone, "normal", "fair is only warm")
    t.eq(bar.icons({ sysmon = { cpu = 0.2, thermal = "serious" } }).sysmon,
        { text = "20%", tone = "warn", tip = "CPU 20%, hot" })
    t.eq(bar.icons({ sysmon = { cpu = 0.2, thermal = "critical" } }).sysmon,
        { text = "20%", tone = "danger", tip = "CPU 20%, throttling" })
    t.eq(bar.icons({ sysmon = { cpu = 0.2, memory = { used = 9, total = 10 } } }).sysmon,
        { text = "20%", tone = "warn", tip = "CPU 20%, memory nearly full" })
    t.eq(bar.icons({ sysmon = { cpu = 0.2, memory = { used = 9.5, total = 10 }, thermal = "critical" } }).sysmon,
        { text = "20%", tone = "danger", tip = "CPU 20%, throttling, memory nearly full" })
    t.eq(bar.icons({ sysmon = {} }).sysmon, { text = "–", tone = "normal", tip = "CPU" }, "before a second reading")
    t.eq(bar.icons({}).sysmon, nil)
end)

t.test("the session menu locks, logs out, sleeps, restarts and shuts down, in the Apple menu's groups", function()
    local ran = {}
    local menu = bar.session_menu(function(id)
        ran[#ran + 1] = id
    end)
    local titles = {}
    for _, item in ipairs(menu) do
        titles[#titles + 1] = item.title
        if item.fn then
            item.fn()
        end
    end
    t.eq(titles, { "Lock", "Log Out", "-", "Sleep", "Restart", "Shut Down" })
    t.eq(ran, { "lock", "logout", "sleep", "restart", "shutdown" })
end)

-- Only a hidden menu bar slides in at the top edge: with it shown, as the
-- installer sets it, the pointer is left alone there.
t.test("the pointer is kept off the top row only while the menu bar hides", function()
    t.eq(bar.keeps_off_top(nil, true), true)
    t.eq(bar.keeps_off_top(true, true), true)
    t.eq(bar.keeps_off_top(true, false), false, "menu bar shown")
    t.eq(bar.keeps_off_top(false, true), false, "Hidden menu bar stays hidden, off")
end)

-- The pointer's moves reach the page at most so often, ending where the
-- pointer stopped.
t.test("pointer moves are rate-limited and the last one always lands", function()
    local clock, timers, sent = 0, {}, {}
    local function after(s, fn)
        timers[#timers + 1] = { at = clock + s, fn = fn }
    end
    local function run_due()
        local due = {}
        for i = #timers, 1, -1 do
            if timers[i].at <= clock then
                due[#due + 1] = table.remove(timers, i).fn
            end
        end
        for _, fn in ipairs(due) do
            fn()
        end
    end
    local move = bar.throttle(after, function()
        return clock
    end, 0.03, function(x, y)
        sent[#sent + 1] = x .. "," .. y
    end)
    move(1, 1)
    t.eq(sent, { "1,1" }, "the first at once")
    clock = 0.01
    move(2, 1)
    clock = 0.02
    move(3, 1)
    t.eq(sent, { "1,1" }, "held back")
    t.eq(#timers, 1, "one wait, not one per move")
    clock = 0.03
    run_due()
    t.eq(sent, { "1,1", "3,1" }, "then the latest")
    clock = 0.1
    move(4, 2)
    t.eq(sent, { "1,1", "3,1", "4,2" }, "at once again after a pause")
end)

t.test("the pointer is kept off a bar's top row, so the hidden menu bar stays hidden", function()
    local frames = { A = { x = 0, y = 0, w = 1512, h = 36 }, B = { x = 1512, y = 0, w = 1920, h = 36, hidden = true } }
    t.eq(bar.off_top(frames, 100, 0), 1, "one point down")
    t.eq(bar.off_top(frames, 100, 0.4), 1)
    t.eq(bar.off_top(frames, 100, 1), nil, "already off it")
    t.eq(bar.off_top(frames, 100, 20), nil)
    t.eq(bar.off_top(frames, 1600, 0), nil, "a hidden bar, under a full-screen window, leaves the menu bar to show")
    t.eq(bar.off_top({ C = { x = 0, y = -1080, w = 1920, h = 36 } }, 100, -1080), -1079, "a display above another")
    t.eq(bar.off_top(frames, 2000, 500), nil)
end)

t.test("the Apple logo's menu has no Show Menu Bar for a bar along the bottom", function()
    local titles = {}
    for _, item in ipairs(bar.apple_menu(function() end, function() end, "bottom")) do
        titles[#titles + 1] = item.title
    end
    t.eq(titles[1], "About This Mac", "nor the separator after it")
    for _, title in ipairs(titles) do
        t.eq(title ~= "Show Menu Bar", true)
    end
    t.eq(#titles, #bar.APPLE - 2)
end)

t.test("the Apple logo's menu is the Apple menu's entries, each opening or doing the real thing", function()
    local opened, ran, titles = {}, {}, {}
    for _, item in ipairs(bar.apple_menu(function(target)
        opened[#opened + 1] = target
    end, function(id)
        ran[#ran + 1] = id
    end)) do
        titles[#titles + 1] = item.title
        if item.fn then
            item.fn()
        end
    end
    t.eq(titles, { "Show Menu Bar", "-", "About This Mac", "-", "System Settings…", "App Store…", "-", "Sleep", "Restart…", "Shut Down…", "-", "Lock Screen", "Log Out…" })
    t.eq(opened, {
        "x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension",
        "/System/Applications/System Settings.app",
        "/System/Applications/App Store.app",
    })
    t.eq(ran, { "menubar", "sleep", "restart", "shutdown", "lock", "logout" }, "Show Menu Bar, then the session menu's own actions")
end)

t.test("the Apple logo opens the Apple menu, from its own bar, under itself", function()
    local got
    bar.handle(nil, { uuid = "B", menubar = { x = 900 } }, {
        menubar = function(uuid, where)
            got = { uuid, where.x }
        end,
    })
    t.eq(got, { "B", 900 })
    -- Moved to the center, the menu opens there; without an x, at the left.
    t.eq(bar.apple_x({ x = 1440 }, { x = 900 }), 2340)
    t.eq(bar.apple_x({ x = 1440 }, {}), 1444)
    bar.handle(nil, { uuid = "B", menubar = true }, {
        menubar = function(uuid, where)
            got = { uuid, where.x }
        end,
    })
    t.eq(got, { "B", nil })
end)

t.test("the session icon opens the menu under itself, on its own bar", function()
    local got
    bar.handle(nil, { uuid = "B", session = { x = 1880 } }, {
        session = function(uuid, at)
            got = { uuid, at.x }
        end,
    })
    t.eq(got, { "B", 1880 })
end)

t.test("the system monitor's click opens Activity Monitor", function()
    local opened = {}
    bar.handle(nil, { uuid = "B", open = "sysmon" }, { open = function(u) opened[#opened + 1] = u end })
    t.eq(opened, { "/System/Applications/Utilities/Activity Monitor.app" })
end)

t.test("the network is Wi-Fi, a wire, or none, by the interface carrying traffic", function()
    local wifi = { power = true, rssi = -55, interface = "en0" }
    t.eq(bar.icons({ wifi = wifi, network = { primary = "en0" } }).network, { kind = "wifi" })
    t.eq(bar.icons({ wifi = wifi, network = { primary = "en7" } }).network, { kind = "wired" })
    t.eq(bar.icons({ wifi = wifi, network = {} }).network, { kind = "none" })
    t.eq(bar.icons({ network = { primary = "en5" } }).network, { kind = "wired" })
    -- Without the primary interface, Wi-Fi being on stands in.
    t.eq(bar.icons({ wifi = wifi }).network, { kind = "wifi" })
    t.eq(bar.icons({}).network, { kind = "none" })
end)

t.test("scrolling on the speaker steps the volume 5%, and up unmutes", function()
    t.eq({ bar.volume_step(50, false, 1) }, { 55, false })
    t.eq({ bar.volume_step(3, false, -1) }, { 0, false })
    t.eq({ bar.volume_step(98.4, false, 1) }, { 100, false })
    t.eq({ bar.volume_step(50, true, 1) }, { 55, true })
    t.eq({ bar.volume_step(50, true, -1) }, { 45, false })
end)

t.test("the volume keys are tide's only for a monitor it reads over DDC", function()
    t.eq(bar.volume_key("SOUND_UP", true), 1)
    t.eq(bar.volume_key("SOUND_DOWN", true), -1)
    t.eq(bar.volume_key("MUTE", true), 0)
    t.eq(bar.volume_key("BRIGHTNESS_UP", true), nil, "other media keys stay macOS's")
    t.eq(bar.volume_key("SOUND_UP", false), nil, "an output macOS has a volume for stays macOS's")
end)

t.test("the volume keys' sign says the level or muted", function()
    t.eq(bar.volume_sign(45, false), "Sound 45%")
    t.eq(bar.volume_sign(44.6, nil), "Sound 45%")
    t.eq(bar.volume_sign(45, true), "Sound muted")
    t.eq(bar.volume_sign(nil, false), "Sound 0%")
end)

t.test("Super+Shift+M mutes the microphone", function()
    local keys = require("tide.keys")
    local found
    for _, b in ipairs(keys.map) do
        if b.key == "m" and b.shift then
            found = b.action
        end
    end
    t.eq(found, "mic_mute")
    local _, wm = two_displays()
    local toggled = 0
    wm.toggle_mic = function()
        toggled = toggled + 1
    end
    wm:act("mic_mute")
    t.eq(toggled, 1)
end)

t.test("each connected Bluetooth audio device gets an icon, named once, in order", function()
    t.eq(bar.icons({}).headphones, nil)
    t.eq(bar.icons({ bluetooth_audio = {} }).headphones, nil, "none connected: no icon")
    t.eq(bar.icons({ bluetooth_audio = { "Buds", "Car", "Buds", "" } }).headphones, { devices = { { name = "Buds" }, { name = "Car" } } },
        "a headset is an output and an input: one icon; a nameless one is left out")
end)

t.test("a headphones click opens Bluetooth settings", function()
    t.eq(bar.PANES.bluetooth, "x-apple.systempreferences:com.apple.BluetoothSettings")
end)

t.test("the volume shows its level, or mute", function()
    t.eq(bar.icons({ audio = { volume = 20 } }).volume.level, "low")
    t.eq(bar.icons({ audio = { volume = 50 } }).volume.level, "mid")
    t.eq(bar.icons({ audio = { volume = 90 } }).volume.level, "high")
    t.eq(bar.icons({ audio = { volume = 90, muted = true } }).volume, { level = "mute", muted = true, text = "90%", tip = "Sound muted" })
    t.eq(bar.icons({ audio = { volume = 0 } }).volume.level, "mute")
end)

t.test("the volume says its level as a %, as tide's", function()
    t.eq(bar.icons({ audio = { volume = 39.6, muted = false } }).volume, { level = "mid", muted = false, text = "40%", tip = "Sound 40%" })
end)

t.test("an output with no volume control, as a monitor's speakers, still shows", function()
    t.eq(bar.icons({ audio = { name = "LG HDR 4K", muted = false } }).volume,
        { level = "fixed", muted = false, fixed = true, can_mute = true, tip = "Sound: LG HDR 4K has no volume control" })
    t.eq(bar.icons({ audio = { name = "LG HDR 4K", muted = true } }).volume,
        { level = "mute", muted = true, fixed = true, can_mute = true, tip = "Sound muted" })
    t.eq(bar.icons({ audio = { name = "LG HDR 4K" } }).volume,
        { level = "fixed", muted = false, fixed = true, can_mute = false, tip = "Sound: LG HDR 4K has no volume control" },
        "nor any mute: a click opens Sound settings")
    t.eq(bar.icons({ audio = {} }).volume.tip, "Sound: this output has no volume control")
    t.eq(bar.icons({}).volume, nil, "no output device: no icon")
end)

t.test("Wi-Fi shows signal bars, and the name only when macOS gives it", function()
    t.eq(bar.icons({ wifi = { power = true, rssi = -55, ssid = "home" } }).wifi, { on = true, bars = 3, name = "home" })
    t.eq(bar.icons({ wifi = { power = true, rssi = -75 } }).wifi, { on = true, bars = 1 })
    t.eq(bar.icons({ wifi = { power = false, rssi = -55, ssid = "home" } }).wifi, { on = false, bars = 0 })
    t.eq(bar.icons({}).wifi, nil)
end)

t.test("every icon opens a settings pane", function()
    for _, k in ipairs({ "battery", "volume", "wifi", "network" }) do
        t.eq(bar.PANES[k]:find("^x%-apple%.systempreferences:") ~= nil, true)
    end
end)

local DIR = "hammerspoon/tide/dashboard/"

local function read(name)
    local f = assert(io.open(DIR .. name))
    local s = f:read("a")
    f:close()
    return s
end

t.test("the pointer over a bar is told to that bar, in its page's coordinates", function()
    local frames = {
        A = { x = 0, y = 25, w = 1920, h = 36 },
        B = { x = 1920, y = 0, w = 1920, h = 36 },
        C = { x = 3840, y = 0, w = 1920, h = 36, hidden = true },
    }
    local uuid, x, y = bar.pointer_at(frames, 100, 30)
    t.eq({ uuid, x, y }, { "A", 100, 5 })
    uuid, x, y = bar.pointer_at(frames, 1920, 35)
    t.eq({ uuid, x, y }, { "B", 0, 35 })
    t.eq(bar.pointer_at(frames, 100, 61), nil, "just below the bar")
    t.eq(bar.pointer_at(frames, 3900, 10), nil, "a hidden bar")
end)

t.test("a page's script failing is told from Hammerspoon's empty error", function()
    -- hs.webview passes { code = 0 } when the script ran.
    t.eq(dashboard.js_failed({ code = 0 }), false)
    t.eq(dashboard.js_failed(nil), false)
    t.eq(dashboard.js_failed({ code = 4, localizedDescription = "A JavaScript exception occurred" }), true)
end)

t.test("the bar's page carries tileco's stylesheet and its own script", function()
    local sources = {}
    for _, name in ipairs(dashboard.BAR_MODULES) do
        sources[name] = read(name)
    end
    local html = dashboard.page(read("bar.html"), read("launcher.css"), sources, dashboard.BAR_MODULES)
    t.eq(html:find("TIDE_", 1, true), nil)
    t.eq(html:find('modules["./bar.js"]', 1, true) ~= nil, true)
    t.eq(html:find('modules["./dashboard.js"]', 1, true), nil)
    -- The page reports its own errors, from a script that runs first.
    local onerror = html:find("window.onerror", 1, true)
    t.eq(onerror ~= nil and onerror < html:find('modules["./bar.js"]', 1, true), true)
end)

t.test("the bar's own stylesheet neutralizes latched :hover when .hover isn't set", function()
    local bar_html = read("bar.html")
    local launcher_css = read("launcher.css")
    -- Every :hover::after selector from launcher.css that targets an element
    -- present in bar.html must be canceled by a :hover:not(.hover)::after rule.
    for _, sel in ipairs({ "#logo", "nav button", "#clocks" }) do
        assert(launcher_css:find(sel .. ":hover::after", 1, true), "launcher.css still styles " .. sel .. ":hover::after")
        assert(bar_html:find(sel .. ":hover:not(.hover)::after", 1, true),
            "bar.html must cancel " .. sel .. ":hover::after when .hover isn't set")
    end
    -- bar.html's own <style> block must not introduce bare :hover rules that
    -- apply without :not(.hover) (clicking in a non-key WKWebView latches :hover).
    local style = bar_html:match("<style>%s*/%*TIDE_CSS%*/%s*</style>%s*<style>(.-)</style>")
    assert(style, "bar.html has its own style block")
    -- Strip comments so prose mentioning :hover doesn't trip the check.
    local bare = style:gsub("/%*.-%*/", "")
    for line in bare:gmatch("[^\n]+") do
        if line:find(":hover", 1, true) then
            assert(line:find(":hover:not(.hover)", 1, true),
                "bar.html has bare :hover rule: " .. line)
        end
    end
end)

t.test("the bar disables text selection so double-clicking the title or dragging clocks leaves no highlight", function()
    local bar_html = read("bar.html")
    local style = bar_html:match("<style>%s*/%*TIDE_CSS%*/%s*</style>%s*<style>(.-)</style>")
    assert(style, "bar.html has its own style block")
    assert(style:find("user%-select:%s*none"), "bar.html sets user-select: none")
    assert(style:find("%-webkit%-user%-select:%s*none"), "bar.html sets -webkit-user-select: none")
end)

t.test("the bar's page draws the chips, title, clocks and icons", function()
    local node = io.popen("command -v node"):read("l")
    if not node then
        if os.getenv("TIDE_NEED_NODE") then
            error("node is needed to check the bar's page")
        end
        print("SKIP the bar's page draws the chips, title, clocks and icons: no node")
        return
    end
    local sources = {}
    for _, name in ipairs(dashboard.BAR_MODULES) do
        sources[name] = read(name)
    end
    local path = os.tmpname()
    local f = assert(io.open(path, "w"))
    f:write(dashboard.bundle(sources, dashboard.BAR_MODULES))
    f:close()
    local p = io.popen("TZ=Europe/Dublin node tests/bar_page.cjs " .. path .. " 2>&1")
    local out = p:read("a")
    local ok = p:close()
    os.remove(path)
    if not ok then
        error(out)
    end
end)

t.test("the bar's zones in a browser: a wide side keeps its width, the center clears it", function()
    if not io.popen("command -v node"):read("l") then
        print("SKIP the bar's zones in a browser: no node")
        return
    end
    local sources = {}
    for _, name in ipairs(dashboard.BAR_MODULES) do
        sources[name] = read(name)
    end
    -- As .html, so the browser reads it as a page.
    local base = os.tmpname()
    local path = base .. ".html"
    local f = assert(io.open(path, "w"))
    f:write(dashboard.page(read("bar.html"), read("launcher.css"), sources, dashboard.BAR_MODULES))
    f:close()
    -- Playwright, where it's installed globally; tests/bar_render.cjs
    -- skips with a note without it.
    local p = io.popen('NODE_PATH="$(npm root -g 2>/dev/null)" node tests/bar_render.cjs ' .. path .. " 2>&1")
    local out = p:read("a")
    local ok = p:close()
    os.remove(path)
    os.remove(base)
    if not ok then
        error(out)
    end
    if out:find("SKIP", 1, true) then
        io.write(out)
    end
end)

t.test("the bar's colors are #rrggbb the mode's text reads on, or the bar's own", function()
    t.eq(bar.hex_color("#1aF"), "#11aaff")
    t.eq(bar.hex_color("#DFE3EE"), "#dfe3ee")
    t.eq(bar.hex_color("blue"), nil)
    t.eq(bar.contrast("#000000", "#ffffff"), 21.0)
    t.eq(bar.check_colors(nil), {})
    t.eq(bar.check_colors({ light = "#DFE3EE", dark = "#13303a" }), { light = "#dfe3ee", dark = "#13303a" })
    local _, why = bar.check_colors({ light = "#000" })
    t.eq(why, bar.COLORS_KEY .. ".light is too dark for the bar's text; choose a lighter color")
    _, why = bar.check_colors({ dusk = "#000" })
    t.eq(why:find("not light or dark", 1, true) ~= nil, true, why)
    _, why = bar.check_colors("#000")
    t.eq(why:find(bar.COLORS_KEY .. " must be a table", 1, true) ~= nil, true, why)
    local logged = {}
    t.eq(bar.loaded_colors({ dark = "#fff" }, function(m) logged[#logged + 1] = m end), {})
    t.eq(logged[1], "bar: " .. bar.COLORS_KEY .. ".dark is too light for the bar's text; choose a darker color; using the bar's own colors")
    t.eq(bar.page_colors({ dark = "#13303a" }), { darkBarColor = "#13303a" })
    t.eq(bar.page_colors(nil), {})
end)

t.done("bar")
