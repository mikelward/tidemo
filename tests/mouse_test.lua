local t = require("t")
local mouse = require("tide.mouse")

local F = { x = 100, y = 100, w = 400, h = 300 }

t.test("a move drag follows the pointer", function()
    local d = mouse.grab("move", F, 150, 150)
    t.eq(mouse.update(d, 250, 120), { x = 200, y = 70, w = 400, h = 300 })
end)

t.test("a resize moves the edges nearest where it started", function()
    local d = mouse.grab("resize", F, 450, 380) -- bottom right
    t.eq(mouse.update(d, 500, 400), { x = 100, y = 100, w = 450, h = 320 })
    d = mouse.grab("resize", F, 120, 120) -- top left
    t.eq(mouse.update(d, 100, 90), { x = 80, y = 70, w = 420, h = 330 })
end)

t.test("a resize never goes below the minimum size", function()
    local d = mouse.grab("resize", F, 450, 380)
    local b = mouse.update(d, -1000, -1000)
    t.eq(b.w, mouse.MIN)
    t.eq(b.h, mouse.MIN)
    d = mouse.grab("resize", F, 120, 120)
    b = mouse.update(d, 2000, 2000)
    t.eq(b, { x = 400, y = 300, w = 100, h = 100 }, "the far edges stay put")
end)

local AREA = { x = 0, y = 0, w = 1000, h = 800 }

t.test("in tile, dragging the master's right edge sets the split", function()
    local old = { x = 0, y = 0, w = 550, h = 800 }
    local new = { x = 0, y = 0, w = 600, h = 800 }
    t.eq(mouse.mfact_for("tile", { nmaster = 1 }, 1, 3, AREA, old, new), 0.6)
end)

t.test("in tile, dragging a stack window's left edge sets the split", function()
    local old = { x = 550, y = 0, w = 450, h = 400 }
    local new = { x = 500, y = 0, w = 500, h = 400 }
    t.eq(mouse.mfact_for("tile", { nmaster = 1 }, 2, 3, AREA, old, new), 0.5)
end)

t.test("an edge the split doesn't control changes nothing", function()
    local old = { x = 550, y = 0, w = 450, h = 400 }
    local new = { x = 550, y = 0, w = 450, h = 450 }
    t.eq(mouse.mfact_for("tile", { nmaster = 1 }, 2, 3, AREA, old, new), nil)
    t.eq(mouse.mfact_for("monocle", {}, 1, 3, AREA, old, new), nil)
end)

t.test("in threecol, a master or side width sets the split", function()
    local old = { x = 250, y = 0, w = 500, h = 800 }
    t.eq(mouse.mfact_for("threecol", { nmaster = 1 }, 1, 3, AREA, old, { x = 200, y = 0, w = 600, h = 800 }), 0.6)
    t.eq(mouse.mfact_for("threecol", { nmaster = 1 }, 2, 3, AREA, { x = 750, y = 0, w = 250, h = 800 },
        { x = 700, y = 0, w = 300, h = 800 }), 0.4)
end)

t.test("in threecol, a dragged master edge lands where it was dropped", function()
    -- A master spanning 250..750 whose right edge goes to 800, the left
    -- staying put: recentered at 0.6, its right edge is at 800.
    local old = { x = 250, y = 0, w = 500, h = 800 }
    local new = { x = 250, y = 0, w = 550, h = 800 }
    t.eq(mouse.mfact_for("threecol", { nmaster = 1 }, 1, 3, AREA, old, new), 0.6)
    new = { x = 150, y = 0, w = 600, h = 800 }
    t.eq(mouse.mfact_for("threecol", { nmaster = 1 }, 1, 3, AREA, old, new), 0.7, "left edge to 150")
end)

t.test("in threecol, a left-hand stack window's inner edge is its right", function()
    local old = { x = 0, y = 0, w = 250, h = 800 }
    local new = { x = 0, y = 0, w = 200, h = 800 }
    t.eq(mouse.mfact_for("threecol", { nmaster = 1 }, 3, 3, AREA, old, new), 0.6)
end)

t.test("in threecol, dragging a side stack window's inner edge past center still sets the split", function()
    -- Right-hand stack window (750..1000) dragged all the way to x = 0 (center 500 = cx).
    local old_r = { x = 750, y = 0, w = 250, h = 800 }
    local new_r = { x = 0, y = 0, w = 1000, h = 800 }
    t.eq(mouse.mfact_for("threecol", { nmaster = 1 }, 2, 3, AREA, old_r, new_r), -1.0)
    -- Left-hand stack window (0..250) dragged all the way to x+w = 1000 (center 500 = cx).
    local old_l = { x = 0, y = 0, w = 250, h = 800 }
    local new_l = { x = 0, y = 0, w = 1000, h = 800 }
    t.eq(mouse.mfact_for("threecol", { nmaster = 1 }, 3, 3, AREA, old_l, new_l), -1.0)
end)

t.test("in twocol, the last master's right edge sets the split", function()
    local old = { x = 360, y = 0, w = 360, h = 800 }
    local new = { x = 360, y = 0, w = 440, h = 800 }
    t.eq(mouse.mfact_for("twocol", { nmaster = 2 }, 2, 3, AREA, old, new), 0.8)
end)

t.test("in twocol, a later master's left edge sets the split too", function()
    -- Two masters at 0.72: the second spans 360..720. Its left edge to 350
    -- puts the boundary at 0.70 / 2.
    local old = { x = 360, y = 0, w = 360, h = 800 }
    local new = { x = 350, y = 0, w = 370, h = 800 }
    t.eq(mouse.mfact_for("twocol", { nmaster = 2 }, 2, 3, AREA, old, new), 0.7)
end)

t.test("three columns with no stack: dragging a master's edge sets no split", function()
    local area = { x = 0, y = 0, w = 1000, h = 800 }
    local old = { x = 0, y = 0, w = 1000, h = 400 }
    local new = { x = 0, y = 0, w = 900, h = 400 }
    t.eq(mouse.mfact_for("threecol", { nmaster = 2 }, 1, 2, area, old, new), nil)
end)

t.test("dragging a lone window's edge sets its width, kept centered", function()
    local area = { x = 0, y = 0, w = 1000, h = 800 }
    local old = { x = 0, y = 0, w = 1000, h = 800 }
    t.eq(mouse.single_width_for(area, old, { x = 0, y = 0, w = 800, h = 800 }), 0.6)
    t.eq(mouse.single_width_for(area, old, { x = 150, y = 0, w = 850, h = 800 }), 0.7)
    t.eq(mouse.single_width_for(area, old, { x = 0, y = 10, w = 1000, h = 700 }), nil)
end)

local function approx(a, b, msg)
    t.eq(math.abs(a - b) < 1e-6, true, msg or (tostring(a) .. " ~= " .. tostring(b)))
end

t.test("cols_for drags each twocol boundary independently", function()
    local o = { nmaster = 2, mfact = 0.5 }
    -- Second master (250..500): dragging its left edge to 300 moves only col 1/2
    local w1, mf1 = mouse.cols_for("twocol", o, 2, 3, AREA,
        { x = 250, y = 0, w = 250, h = 800 }, { x = 300, y = 0, w = 200, h = 800 })
    approx(w1[1], 0.3, "first master grows to 0.3")
    approx(w1[2], 0.2, "second master shrinks to 0.2")
    approx(w1[3], 0.5, "stack stays at 0.5")
    approx(mf1, 0.5, "mfact stays sum of masters")
    -- Dragging its right edge to 600 moves only col 2/3
    local o2 = { nmaster = 2, mfact = 0.5, col_w = w1 }
    local w2, mf2 = mouse.cols_for("twocol", o2, 2, 3, AREA,
        { x = 300, y = 0, w = 200, h = 800 }, { x = 300, y = 0, w = 300, h = 800 })
    approx(w2[1], 0.3, "first master stays at 0.3")
    approx(w2[2], 0.3, "second master grows to 0.3")
    approx(w2[3], 0.4, "stack shrinks to 0.4")
    approx(mf2, 0.6, "mfact updates to 0.6")
    -- Two masters with no stack drag the seam between them
    local wno = mouse.cols_for("twocol", { nmaster = 2, mfact = 0.72 }, 2, 2, AREA,
        { x = 500, y = 0, w = 500, h = 800 }, { x = 600, y = 0, w = 400, h = 800 })
    approx(wno[1], 0.6)
    approx(wno[2], 0.4)
    -- Outer screen edges return nil
    t.eq(mouse.cols_for("twocol", o, 1, 3, AREA,
        { x = 0, y = 0, w = 250, h = 800 }, { x = 50, y = 0, w = 200, h = 800 }), nil)
    t.eq(mouse.cols_for("twocol", o, 3, 3, AREA,
        { x = 500, y = 0, w = 500, h = 800 }, { x = 500, y = 0, w = 450, h = 800 }), nil)
end)

t.test("cols_for drags narrow twocol columns without jumping", function()
    local o = { nmaster = 2, mfact = 0.1 }
    local w1 = mouse.cols_for("twocol", o, 2, 3, AREA,
        { x = 50, y = 0, w = 50, h = 800 }, { x = 60, y = 0, w = 40, h = 800 })
    approx(w1[1], 0.06)
    approx(w1[2], 0.04)
    approx(w1[3], 0.9)
    local w2 = mouse.cols_for("twocol", { nmaster = 2, mfact = 0.1, col_w = w1 }, 2, 3, AREA,
        { x = 60, y = 0, w = 40, h = 800 }, { x = 60, y = 0, w = 44, h = 800 })
    approx(w2[1], 0.06)
    approx(w2[2], 0.044)
    approx(w2[3], 0.896)
end)

t.test("cols_for drags each threecol boundary independently", function()
    local o = { nmaster = 1, mfact = 0.5 }
    -- Master's left edge moves only left stack/master; right stack stays 0.25
    local w1, mf1 = mouse.cols_for("threecol", o, 1, 3, AREA,
        { x = 250, y = 0, w = 500, h = 800 }, { x = 200, y = 0, w = 550, h = 800 })
    approx(w1[1], 0.2)
    approx(w1[2], 0.55)
    approx(w1[3], 0.25)
    approx(mf1, 0.55)
    -- Right stack's left edge moves only master/right stack; left stack stays 0.2
    local o2 = { nmaster = 1, mfact = mf1, col_w = w1 }
    local w2, mf2 = mouse.cols_for("threecol", o2, 2, 3, AREA,
        { x = 750, y = 0, w = 250, h = 800 }, { x = 700, y = 0, w = 300, h = 800 })
    approx(w2[1], 0.2)
    approx(w2[2], 0.5)
    approx(w2[3], 0.3)
    approx(mf2, 0.5)
    -- Outer screen edges of left/right stacks return nil
    t.eq(mouse.cols_for("threecol", o, 3, 3, AREA,
        { x = 0, y = 0, w = 250, h = 800 }, { x = 50, y = 0, w = 200, h = 800 }), nil)
    t.eq(mouse.cols_for("threecol", o, 2, 3, AREA,
        { x = 750, y = 0, w = 250, h = 800 }, { x = 750, y = 0, w = 200, h = 800 }), nil)
end)

t.done("mouse")
