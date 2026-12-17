-- Karabiner's rules, switched by tide (karabiner.lua, dashboard/karabiner.js),
-- with node standing in for JavaScriptCore.

local t = require("t")
local json = require("json")
local karabiner = require("tide.karabiner")

local function node_runner()
    local node = io.popen("command -v node"):read("l")
    if not node then
        if os.getenv("TIDE_NEED_NODE") then
            error("node is needed to switch Karabiner's rules")
        end
        return nil
    end
    return function(source)
        local path = os.tmpname()
        local f = assert(io.open(path, "w"))
        f:write("process.stdout.write(String(" .. source .. "));")
        f:close()
        local p = io.popen("node " .. path .. " 2>&1")
        local out = p:read("a")
        local ok = p:close()
        os.remove(path)
        return ok == true, out
    end
end

local run_node = node_runner()
if not run_node then
    print("SKIP Karabiner's rules: no node")
    return
end

local function read_file(path)
    local f = assert(io.open(path))
    local s = f:read("a")
    f:close()
    return s
end

local SOURCE = read_file("hammerspoon/tide/dashboard/karabiner.js")
local HOME = "/Users/me"
local CONFIG = HOME .. karabiner.CONFIG
local ASSETS = HOME .. karabiner.ASSETS

-- conf's four rules, each with one manipulator saying which it is.
local function rule_file(title, description, key)
    return '{"title": "' .. title .. '", "rules": [{"description": "' .. description
        .. '", "manipulators": [{"type": "basic", "from": {"key_code": "' .. key .. '"}}]}]}'
end

local TAB = "Ctrl+Tab goes to the next tab, not the application switcher (PC muscle memory)"
local ARROWS = "Ctrl+Left/Right moves by word, Win+Left/Right switches Spaces (PC muscle memory)"
local TERMINAL = "Ctrl is Control and Alt is Meta in kitty and Ghostty (PC muscle memory)"
local TIDE = "tide: Win+key sends Ctrl+Option+Command"

local function conf_assets()
    return {
        ["pc-alt-tab.json"] = rule_file("PC keyboard Ctrl+Tab", TAB, "tab"),
        ["pc-arrows.json"] = rule_file("PC keyboard arrows", ARROWS, "left_arrow"),
        ["pc-terminal.json"] = rule_file("PC keyboard terminals", TERMINAL, "u"),
        ["tide.json"] = rule_file("tide", TIDE, "left_command"),
    }
end

local EMPTY_CONFIG = '{"global": {"show_in_menu_bar": true}, "profiles": [{"name": "Default", "selected": true,'
    .. ' "simple_modifications": [], "complex_modifications": {"parameters": {"basic.to_if_alone_timeout_milliseconds": 1000}, "rules": []}}]}'

-- A Mac with these files, Karabiner running unless `running` is false.
local function machine(files, opts)
    opts = opts or {}
    local m = { files = files, settings = opts.settings or {}, notices = {}, logs = {}, writes = {}, runs = 0, running = opts.running ~= false }
    local deps = {
        home = HOME,
        source = SOURCE,
        read = function(path)
            return m.files[path]
        end,
        list = function(dir)
            if dir ~= ASSETS then
                return nil
            end
            local out = {}
            for path in pairs(m.files) do
                local name = path:match("^" .. ASSETS:gsub("%p", "%%%0") .. "/([^/]+)$")
                if name then
                    out[#out + 1] = name
                end
            end
            return out
        end,
        run_js = function(source)
            m.runs = m.runs + 1
            return run_node(source)
        end,
        decode = json.decode,
        write = function(path, text)
            if m.fail_write then
                return nil, "disk full"
            end
            m.writes[#m.writes + 1] = path
            m.files[path] = text
            return true
        end,
        resolve = function(path)
            return (opts.links or {})[path] or path
        end,
        remove = function(path)
            m.removed = (m.removed or 0) + 1
            if opts.links then
                opts.links[path] = nil
            end
            m.files[path] = nil
            return true
        end,
        running = function()
            return m.running
        end,
        get = function(k)
            return m.settings[k]
        end,
        set = function(k, v)
            m.settings[k] = v
        end,
        notify = function(text)
            m.notices[#m.notices + 1] = text
        end,
        log = function(text)
            m.logs[#m.logs + 1] = text
        end,
    }
    m.k = karabiner.new(deps)
    return m
end

local function with_assets(config, assets)
    local files = { [CONFIG] = config }
    for name, text in pairs(assets or conf_assets()) do
        files[ASSETS .. "/" .. name] = text
    end
    return files
end

-- The selected profile's rule descriptions, top first, from the file.
local function enabled(m, path)
    local config = json.decode(m.files[path or CONFIG])
    local out = {}
    for _, r in ipairs(config.profiles[1].complex_modifications.rules or {}) do
        out[#out + 1] = r.description
    end
    return out
end

local function on_of(state)
    local out = {}
    for _, r in ipairs(state.rules) do
        out[r.label] = r.on
    end
    return out
end

t.test("the first check turns conf's rules on, tide's and the terminal's above the arrow rule", function()
    local m = machine(with_assets(EMPTY_CONFIG))
    local s = m.k.check()
    t.eq(enabled(m), { TIDE, TERMINAL, TAB, ARROWS })
    t.eq(#m.writes, 1)
    t.eq(s.problem, "")
    t.eq(on_of(s), {
        ["Ctrl+Tab goes to the next tab, not the application switcher"] = true,
        ["Ctrl+Left/Right moves by word, Win+Left/Right switches Spaces"] = true,
        ["Ctrl is Control and Alt is Meta in kitty and Ghostty"] = true,
        ["tide: Win+key sends Ctrl+Option+Command"] = true,
    })
    t.eq(#m.notices, 1)
    t.eq(m.notices[1]:find("tide turned on conf's Karabiner rules", 1, true) ~= nil, true, m.notices[1])
    t.eq(m.notices[1]:find("under Keyboard in tide's settings", 1, true) ~= nil, true, m.notices[1])
end)

t.test("the rest of karabiner.json stays as it was", function()
    local m = machine(with_assets(EMPTY_CONFIG))
    m.k.check()
    local text = m.files[CONFIG]
    t.eq(text:find('"simple_modifications": []', 1, true) ~= nil, true, "an empty list stays a list: " .. text)
    local config = json.decode(text)
    t.eq(config.global.show_in_menu_bar, true)
    t.eq(config.profiles[1].complex_modifications.parameters["basic.to_if_alone_timeout_milliseconds"], 1000)
    t.eq(config.profiles[1].name, "Default")
end)

t.test("a rule you turn off stays off", function()
    local m = machine(with_assets(EMPTY_CONFIG))
    m.k.check()
    t.eq(m.k.set(TAB, false), true)
    t.eq(enabled(m), { TIDE, TERMINAL, ARROWS })
    local writes = #m.writes
    local s = m.k.check(true)
    t.eq(#m.writes, writes, "nothing turned on again")
    t.eq(on_of(s)["Ctrl+Tab goes to the next tab, not the application switcher"], false)
end)

t.test("a rule turned back on goes in its place", function()
    local m = machine(with_assets(EMPTY_CONFIG))
    m.k.check()
    m.k.set(TERMINAL, false)
    t.eq(m.k.set(TERMINAL, true), true)
    t.eq(enabled(m), { TIDE, TERMINAL, TAB, ARROWS })
end)

t.test("a rule already on stays where you put it", function()
    local config = '{"profiles": [{"selected": true, "complex_modifications": {"rules": ['
        .. '{"description": "' .. ARROWS .. '", "manipulators": [{"type": "basic", "from": {"key_code": "left_arrow"}}]},'
        .. '{"description": "my own rule", "manipulators": []}]}}]}'
    local m = machine(with_assets(config))
    m.k.check()
    -- The new ones go above the arrow rule; your own rule stays below it.
    t.eq(enabled(m), { TIDE, TERMINAL, TAB, ARROWS, "my own rule" })
end)

t.test("a copy that differs from conf's file is brought up to date in its place", function()
    local config = '{"profiles": [{"selected": true, "complex_modifications": {"rules": ['
        .. '{"description": "' .. TAB .. '", "enabled": false, "manipulators": [{"type": "basic", "from": {"key_code": "q"}}]}]}}]}'
    local m = machine(with_assets(config))
    m.settings[karabiner.SEEN_KEY] = { TAB, ARROWS, TERMINAL, TIDE }
    local s = m.k.check()
    local rule = json.decode(m.files[CONFIG]).profiles[1].complex_modifications.rules[1]
    t.eq(rule.description, TAB)
    t.eq(rule.manipulators[1].from.key_code, "tab")
    t.eq(rule.enabled, false, "turned off in Karabiner's window, it stays off")
    t.eq(on_of(s)["Ctrl+Tab goes to the next tab, not the application switcher"], false)
    t.eq(m.notices[1]:find("up to date with conf", 1, true) ~= nil, true, m.notices[1] or "no notice")
end)

-- Karabiner writes its file with each object's keys sorted, so a copy it
-- rewrote has conf's rule in another order, which is the same rule.
t.test("a copy whose keys Karabiner sorted is the same rule", function()
    local config = '{"profiles": [{"selected": true, "complex_modifications": {"rules": ['
        .. '{"description": "' .. TAB .. '", "manipulators": [{"from": {"key_code": "tab"}, "type": "basic"}]}]}}]}'
    local m = machine(with_assets(config))
    m.settings[karabiner.SEEN_KEY] = { TAB, ARROWS, TERMINAL, TIDE }
    local s = m.k.check()
    t.eq(#m.writes, 0)
    t.eq(#m.notices, 0)
    t.eq(on_of(s)["Ctrl+Tab goes to the next tab, not the application switcher"], true)
end)

t.test("nothing changed, nothing runs", function()
    local m = machine(with_assets(EMPTY_CONFIG))
    m.k.check()
    m.k.check()
    local runs = m.runs
    m.k.check()
    t.eq(m.runs, runs)
end)

t.test("without karabiner.json, nothing's written and the rules wait to be turned on", function()
    local files = with_assets(EMPTY_CONFIG)
    files[CONFIG] = nil
    local m = machine(files)
    local s = m.k.check()
    t.eq(#m.writes, 0)
    t.eq(s.problem, karabiner.NO_CONFIG)
    t.eq(m.settings[karabiner.SEEN_KEY], nil)
    m.files[CONFIG] = EMPTY_CONFIG
    m.k.check()
    t.eq(enabled(m), { TIDE, TERMINAL, TAB, ARROWS })
end)

t.test("a karabiner.json that isn't JSON is left alone and named", function()
    local m = machine(with_assets("{not json"))
    local s = m.k.check()
    t.eq(#m.writes, 0)
    t.eq(s.problem:find("karabiner.json isn't JSON", 1, true) ~= nil, true, s.problem)
    t.eq(m.k.set(TAB, true), nil)
end)

t.test("no rule files says to run confinst", function()
    local m = machine({ [CONFIG] = EMPTY_CONFIG })
    local s = m.k.check()
    t.eq(s.problem, karabiner.NO_RULES)
    t.eq(#m.writes, 0)
end)

t.test("a rule file that isn't JSON is named, and the rest still switch", function()
    local assets = conf_assets()
    assets["pc-arrows.json"] = "{oops"
    local m = machine(with_assets(EMPTY_CONFIG, assets))
    local s = m.k.check()
    t.eq(s.problem:find("pc-arrows.json isn't JSON", 1, true) ~= nil, true, s.problem)
    t.eq(enabled(m), { TIDE, TERMINAL, TAB })
end)

t.test("Karabiner not running is said, and the rules still switch", function()
    local m = machine(with_assets(EMPTY_CONFIG), { running = false })
    local s = m.k.check()
    t.eq(s.problem, karabiner.NOT_RUNNING)
    t.eq(#enabled(m), 4)
end)

t.test("a symlinked karabiner.json is written where it points", function()
    local real = "/Users/me/conf/karabiner.json"
    local m = machine(with_assets(EMPTY_CONFIG), { links = { [CONFIG] = real } })
    m.k.check()
    t.eq(m.writes, { real })
end)

t.test("a failed save is said, shows what's in the file, and is tried again at the next check", function()
    local m = machine(with_assets(EMPTY_CONFIG))
    m.fail_write = true
    local s = m.k.check()
    t.eq(m.notices[1]:find("Couldn't save Karabiner's rules", 1, true) ~= nil, true, m.notices[1])
    t.eq(m.settings[karabiner.SEEN_KEY], nil)
    -- Nothing was saved, so nothing shows as on.
    for _, r in ipairs(s.rules) do
        t.eq(r.on, false, r.label)
    end
    -- The timer's check, unforced, with no file changed since.
    m.fail_write = false
    m.k.check()
    t.eq(enabled(m), { TIDE, TERMINAL, TAB, ARROWS })
end)

t.test("the doctor names conf's rules that are off, not other rules", function()
    local assets = conf_assets()
    assets["other.json"] = rule_file("Someone else's", "Caps Lock is Escape", "caps_lock")
    local m = machine(with_assets(EMPTY_CONFIG, assets))
    m.k.check()
    m.k.set(TAB, false)
    m.k.set("Caps Lock is Escape", false)
    local lines = m.k.doctor()
    t.eq(#lines, 1)
    t.eq(lines[1], "conf's Karabiner rules that are off: Ctrl+Tab goes to the next tab, not the application switcher."
        .. " Turn them on under Keyboard in tide's settings.")
end)

-- conf's lock screen rule (pc-lock.json): turned on at the top, above
-- tide's, which would take a Mac keyboard's Command+U there as Super+U,
-- and named in the doctor when it's off, as conf's others are.
local LOCK = "Ctrl+U clears the password at the lock screen, as on Linux (PC muscle memory)"

t.test("conf's lock screen rule goes on above tide's, and the doctor names it when it's off", function()
    local assets = conf_assets()
    assets["pc-lock.json"] = rule_file("PC keyboard lock screen", LOCK, "u")
    local m = machine(with_assets(EMPTY_CONFIG, assets))
    m.k.check()
    t.eq(enabled(m), { LOCK, TIDE, TERMINAL, TAB, ARROWS })
    m.k.set(LOCK, false)
    m.k.set(LOCK, true)
    t.eq(enabled(m), { LOCK, TIDE, TERMINAL, TAB, ARROWS }, "turned back on in its place")
    m.k.set(LOCK, false)
    local lines = m.k.doctor()
    t.eq(#lines, 1)
    t.eq(lines[1]:match("^conf's Karabiner rules that are off: Ctrl%+U clears the password at the lock screen") ~= nil, true,
        lines[1])
end)

-- conf's newer rule files, pc-nav.json and pc-apps.json: the doctor names
-- one of their rules when it's off, as it does conf's others.
for _, f in ipairs({
    { "pc-nav.json", "PC keyboard navigation", "Caps Lock or Fn with the arrows is Home, End, Page Up and Page Down (PC muscle memory)", "left_arrow" },
    { "pc-apps.json", "PC keyboard apps", "Ctrl+J opens Downloads and Ctrl+H History in Chrome and Brave (PC muscle memory)", "j" },
}) do
    t.test("the doctor names a rule of conf's " .. f[1] .. " when it's off", function()
        local assets = conf_assets()
        assets[f[1]] = rule_file(f[2], f[3], f[4])
        local m = machine(with_assets(EMPTY_CONFIG, assets))
        m.k.check()
        m.k.set(f[3], false)
        local lines = m.k.doctor()
        t.eq(#lines, 1)
        -- The label leaves out the description's "(PC muscle memory)".
        local label = f[3]:gsub(" %(PC muscle memory%)$", "")
        t.eq(lines[1], "conf's Karabiner rules that are off: " .. label .. ". Turn them on under Keyboard in tide's settings.")
    end)
end

-- The Super key: tide's two rules, as installed beside karabiner.lua.
local OPTION_RULE = read_file("hammerspoon/tide/karabiner/tide-option.json")
local WIN_RULE = read_file("hammerspoon/tide/karabiner/tide.json")
local OPTION = json.decode(OPTION_RULE).rules[1].description
local WIN = json.decode(WIN_RULE).rules[1].description

local function super_machine(opts)
    local assets = conf_assets()
    assets["tide.json"] = WIN_RULE
    local files = with_assets(EMPTY_CONFIG, assets)
    files[karabiner.SUPER_DIR .. "/tide-option.json"] = OPTION_RULE
    files[karabiner.SUPER_DIR .. "/tide.json"] = WIN_RULE
    local m = machine(files, opts)
    m.k.check()
    return m
end

local function has(list, x)
    for _, v in ipairs(list) do
        if v == x then
            return true
        end
    end
    return false
end

t.test("the Super key in use is the tide rule that's on", function()
    local m = super_machine()
    t.eq(m.k.super(), "win")
    t.eq(m.k.set(WIN, false), true)
    t.eq(m.k.super(), "none")
end)

t.test("choosing left Option puts its rule in Karabiner's folder, on, and the Win rule off", function()
    local m = super_machine()
    t.eq(m.k.set_super("option"), true)
    t.eq(m.files[ASSETS .. "/tide.json"], OPTION_RULE)
    t.eq(m.k.super(), "option")
    t.eq(has(enabled(m), OPTION), true)
    t.eq(has(enabled(m), WIN), false)
    -- And back.
    t.eq(m.k.set_super("win"), true)
    t.eq(m.k.super(), "win")
    t.eq(has(enabled(m), OPTION), false)
end)

t.test("choosing plain Option turns tide's rule off and leaves its file", function()
    local m = super_machine()
    t.eq(m.k.set_super("none"), true)
    t.eq(m.k.super(), "none")
    t.eq(has(enabled(m), WIN), false)
    t.eq(m.files[ASSETS .. "/tide.json"], WIN_RULE)
    -- Off stays off: a later check doesn't turn it on again.
    m.k.check(true)
    t.eq(m.k.super(), "none")
end)

-- The Apple keyboard reorder rule an older tide put in: Karabiner's swap
-- for each Apple keyboard does its work now, so it goes, copy and file.
t.test("an older tide's Apple keyboard reorder rule is taken out, copy and file", function()
    local rule = json.encode({ title = "tide: Mac keyboards", rules = { {
        description = karabiner.MAC_KEYBOARDS_DESCRIPTION,
        manipulators = { { type = "basic", from = { key_code = "left_option" }, to = { { key_code = "left_command" } } } },
    } } })
    local m = super_machine()
    local path = ASSETS .. "/" .. karabiner.MAC_KEYBOARDS_FILE
    m.files[path] = rule
    m.k.set(karabiner.MAC_KEYBOARDS_DESCRIPTION, true)
    t.eq(has(enabled(m), karabiner.MAC_KEYBOARDS_DESCRIPTION), true)
    t.eq(m.k.remove_mac_keyboards(), true)
    t.eq(has(enabled(m), karabiner.MAC_KEYBOARDS_DESCRIPTION), false)
    t.eq(m.files[path], nil)
    t.eq(m.k.super(), "win", "the Super rule stays")
    local writes = #m.writes
    t.eq(m.k.remove_mac_keyboards(), true)
    t.eq(#m.writes, writes, "again: nothing to do")
end)

t.test("a copy with no file left goes too", function()
    local m = super_machine()
    local config = json.decode(m.files[CONFIG])
    table.insert(config.profiles[1].complex_modifications.rules, { description = karabiner.MAC_KEYBOARDS_DESCRIPTION, manipulators = {} })
    m.files[CONFIG] = json.encode(config)
    t.eq(m.k.remove_mac_keyboards(), true)
    t.eq(has(enabled(m), karabiner.MAC_KEYBOARDS_DESCRIPTION), false)
end)

t.test("a linked rule is replaced, not written through", function()
    local target = "/Users/me/conf/config/karabiner/assets/complex_modifications/tide.json"
    local m = super_machine({ links = { [ASSETS .. "/tide.json"] = target } })
    t.eq(m.k.set_super("option"), true)
    t.eq(m.removed, 1)
    t.eq(m.files[target], nil)
    t.eq(m.files[ASSETS .. "/tide.json"], OPTION_RULE)
end)

-- The installer run again with another --super swaps tide.json under
-- tide: the rule it replaced, still on, goes, and the new one goes on,
-- though turned off before, so only one key is Super.
t.test("a Super rule swapped under tide replaces the one that was on", function()
    local m = super_machine()
    t.eq(m.k.super(), "win")
    m.settings[karabiner.SEEN_KEY] = { OPTION, WIN, TAB, ARROWS, TERMINAL }
    m.notices = {}
    m.files[ASSETS .. "/tide.json"] = OPTION_RULE
    m.k.check()
    t.eq(has(enabled(m), WIN), false)
    t.eq(has(enabled(m), OPTION), true)
    t.eq(m.k.super(), "option")
    t.eq(#m.notices, 1, table.concat(m.notices, " | "))
    t.eq(m.notices[1]:find("tide's Super key rule is now \"tide: left Option+key", 1, true) ~= nil, true, m.notices[1])
    t.eq(m.notices[1]:find("in place of \"tide: Win+key", 1, true) ~= nil, true, m.notices[1])
    -- And it stays as it is: nothing more to do at the next check.
    local writes = #m.writes
    m.k.check(true)
    t.eq(#m.writes, writes)
end)

-- The installer's --super none removes tide.json: the rule it was, still
-- on, goes, so Super is plain Option.
t.test("a Super rule whose file is gone goes off", function()
    local m = super_machine()
    t.eq(m.k.super(), "win")
    m.notices = {}
    m.files[ASSETS .. "/tide.json"] = nil
    m.k.check()
    t.eq(has(enabled(m), WIN), false)
    t.eq(m.k.super(), "none")
    t.eq(#m.notices, 1, table.concat(m.notices, " | "))
    t.eq(m.notices[1]:find("whose file is gone, so Super is plain Option", 1, true) ~= nil, true, m.notices[1])
end)

-- An old conf checkout's tilemo.json is the Win rule too: the Keyboard
-- page shows it, and choosing another key turns it off.
t.test("an old tilemo.json rule is the Super key in use, and a choice turns it off", function()
    local OLD = "tilemo: Win+key sends Ctrl+Option+Command"
    local assets = conf_assets()
    assets["tide.json"] = nil
    assets["tilemo.json"] = rule_file("tilemo", OLD, "left_command")
    local files = with_assets(EMPTY_CONFIG, assets)
    files[karabiner.SUPER_DIR .. "/tide-option.json"] = OPTION_RULE
    local m = machine(files)
    m.k.check()
    t.eq(has(enabled(m), OLD), true)
    t.eq(m.k.super(), "win")
    t.eq(m.k.set_super("option"), true)
    t.eq(has(enabled(m), OLD), false)
    t.eq(m.k.super(), "option")
    m.k.check(true)
    t.eq(has(enabled(m), OLD), false, "it stays off")
    t.eq(m.k.set_super("none"), true)
    t.eq(m.k.super(), "none")
end)

-- A rule file caught mid-write isn't a file gone: its rule stays on, and
-- the Super key with it, once the file is whole again.
t.test("a Super rule whose file can't be read stays on", function()
    local m = super_machine()
    m.files[ASSETS .. "/tide.json"] = '{"title": "tide", "rules": ['
    local s = m.k.check()
    t.eq(has(enabled(m), WIN), true)
    t.eq(s.problem:find("tide.json isn't JSON", 1, true) ~= nil, true, s.problem)
    m.files[ASSETS .. "/tide.json"] = WIN_RULE
    m.k.check()
    t.eq(m.k.super(), "win")
end)

-- Another rule of yours stays, tide's Super rule or not.
t.test("only tide's own rules are replaced", function()
    local m = super_machine()
    local config = json.decode(m.files[CONFIG])
    table.insert(config.profiles[1].complex_modifications.rules, { description = "Mine: Caps Lock is Escape", manipulators = {} })
    m.files[CONFIG] = json.encode(config)
    m.files[ASSETS .. "/tide.json"] = OPTION_RULE
    m.k.check()
    t.eq(has(enabled(m), "Mine: Caps Lock is Escape"), true)
    t.eq(has(enabled(m), WIN), false)
end)

t.test("an unknown Super key, or a missing rule file, says why", function()
    local m = super_machine()
    local ok, why = m.k.set_super("capslock")
    t.eq(ok, nil)
    t.eq(why, "there's no Super key called capslock")
    m.files[karabiner.SUPER_DIR .. "/tide-option.json"] = nil
    ok, why = m.k.set_super("option")
    t.eq(ok, nil)
    t.eq(why:find("install tide again", 1, true) ~= nil, true, why)
    t.eq(m.k.super(), "win", "the rule in use stays on")
end)

-- The PC keyboard type's modifier swap, in Karabiner (SPEC.md §7.1): it
-- runs before every rule, for every keyboard, Apple's each by its own spots.

-- A rule as conf writes it: the Ctrl spot's key, as a PC keyboard sends it,
-- with U, sends Option+U, which macOS's mapping made Control+U; the Win
-- spot's alone taps Super; Alt with Tab. And generic and one-key modifiers.
local SWAP_RULE = json.encode({ title = "PC keyboard terminals", rules = { {
    description = TERMINAL,
    manipulators = {
        { type = "basic", from = { key_code = "u", modifiers = { mandatory = { "left_control" }, optional = { "shift" } } },
            to = { { key_code = "u", modifiers = { "left_option" } } } },
        { type = "basic", from = { key_code = "left_command", modifiers = { optional = { "any" } } },
            to = { { key_code = "left_command" } },
            to_if_alone = { { key_code = "f20", modifiers = { "left_option", "left_command", "left_control" } } } },
        { type = "basic", from = { key_code = "tab", modifiers = { mandatory = { "option" } } },
            to = { { key_code = "tab", modifiers = "right_control" } } },
    },
} } })

local function swap_machine(settings)
    return machine(with_assets(EMPTY_CONFIG, { ["pc-terminal.json"] = SWAP_RULE }), { settings = settings })
end

local function profile(m)
    return json.decode(m.files[CONFIG]).profiles[1]
end

local function swaps_of(list)
    local out = {}
    for _, e in ipairs(list or {}) do
        out[e.from.key_code] = e.to[1].key_code
    end
    return out
end

local PC_SWAP = {
    left_control = "left_command", left_command = "left_option", left_option = "left_control",
    right_control = "right_command", right_command = "right_option", right_option = "right_control",
}
local APPLE = {
    left_control = "left_command", left_option = "left_option", left_command = "left_control",
    right_control = "right_command", right_option = "right_option", right_command = "right_control",
}

t.test("the swap goes in Karabiner for every keyboard, and each Apple keyboard gets its own", function()
    local m = swap_machine()
    m.k.check()
    t.eq(m.k.set_swaps({ swap = true, compose = true, apple = { { vendor_id = 1452, product_id = 832 } } }), true)
    local p = profile(m)
    local want = { caps_lock = "f18" }
    for k, v in pairs(PC_SWAP) do
        want[k] = v
    end
    t.eq(swaps_of(p.simple_modifications), want)
    t.eq(#p.devices, 1)
    t.eq(p.devices[1].identifiers, { is_keyboard = true, product_id = 832, vendor_id = 1452 })
    t.eq(swaps_of(p.devices[1].simple_modifications), APPLE, "its option stays Option: it sits where Win does")
    local writes = #m.writes
    t.eq(m.k.set_swaps({ swap = true, compose = true, apple = { { vendor_id = 1452, product_id = 832 } } }), true)
    t.eq(#m.writes, writes, "again: nothing to write")
end)

t.test("a rule's copy names the keys as Karabiner hands them on, after its swap", function()
    local m = swap_machine()
    m.k.check()
    t.eq(m.k.set_swaps({ swap = true, apple = {} }), true)
    local ms = profile(m).complex_modifications.rules[1].manipulators
    -- The Ctrl spot is Command to the rule, and it sends Control+U itself.
    t.eq(ms[1].from.modifiers, { mandatory = { "left_command" }, optional = { "shift" } })
    t.eq(ms[1].to, { { key_code = "u", modifiers = { "left_control" } } })
    -- The Win spot is Option; Super's tap, all three, is as it was.
    t.eq(ms[2].from.key_code, "left_option")
    t.eq(ms[2].to, { { key_code = "left_option" } })
    local tap = ms[2].to_if_alone[1]
    table.sort(tap.modifiers)
    t.eq(tap, { key_code = "f20", modifiers = { "left_command", "left_control", "left_option" } })
    -- The Alt spot is Control, either side.
    t.eq(ms[3].from.modifiers, { mandatory = { "control" } })
    t.eq(ms[3].to[1].modifiers, "right_command")
    t.eq(m.notices[#m.notices]:find("up to date", 1, true), nil, "the move isn't news")
    -- The rule file itself still names the keys a PC keyboard sends.
    t.eq(m.files[ASSETS .. "/pc-terminal.json"], SWAP_RULE)
    t.eq(m.k.check(true).rules[1].on, true)
end)

t.test("back on macOS's mapping, the rules are as their files say again, and tide's swaps go", function()
    local m = swap_machine()
    m.k.check()
    m.k.set_swaps({ swap = true, compose = true, apple = { { vendor_id = 1452, product_id = 832 } } })
    t.eq(m.k.set_swaps({ swap = false, compose = false, apple = { { vendor_id = 1452, product_id = 832 } } }), true)
    local p = profile(m)
    t.eq(swaps_of(p.simple_modifications), {})
    t.eq(swaps_of(p.devices[1].simple_modifications), {})
    t.eq(p.complex_modifications.rules[1].manipulators, json.decode(SWAP_RULE).rules[1].manipulators)
end)

t.test("a swap of yours stays, and only the keys it leaves are tide's", function()
    local config = json.decode(EMPTY_CONFIG)
    config.profiles[1].simple_modifications = { { from = { key_code = "caps_lock" }, to = { { key_code = "escape" } } } }
    local m = machine(with_assets(json.encode(config)))
    t.eq(m.k.set_swaps({ swap = true, compose = true, apple = {} }), true)
    t.eq(swaps_of(profile(m).simple_modifications).caps_lock, "escape")
    t.eq(m.k.set_swaps({ swap = false, compose = false, apple = {} }), true)
    t.eq(swaps_of(profile(m).simple_modifications), { caps_lock = "escape" }, "yours, left alone")
end)

t.test("the swap's place is kept, so the rules aren't rewritten at each start", function()
    local m = swap_machine({ [karabiner.SWAP_KEY] = true })
    m.k.check()
    t.eq(profile(m).complex_modifications.rules[1].manipulators[1].from.modifiers.mandatory, { "left_command" })
end)

t.test("without Karabiner's settings there's nowhere to swap", function()
    local m = machine({})
    t.eq(m.k.has_config(), false)
    local ok, why = m.k.set_swaps({ swap = true })
    t.eq(ok, nil)
    t.eq(why, karabiner.NO_CONFIG)
end)

-- karabiner_cli --list-connected-devices, trimmed.
local DEVICES = json.encode({
    { device_identifiers = { vendor_id = 1452, product_id = 832, is_keyboard = true }, is_apple = true, is_built_in_keyboard = true },
    { device_identifiers = { vendor_id = 1452, product_id = 832, is_pointing_device = true }, is_apple = true },
    { device_identifiers = { vendor_id = 1133, product_id = 50503, is_keyboard = true } },
    { device_identifiers = { vendor_id = 76, product_id = 615, is_keyboard = true }, is_apple = true },
    { device_identifiers = { vendor_id = 5824, product_id = 10203, is_keyboard = true, is_virtual_device = true } },
})

t.test("Apple's keyboards are picked from Karabiner's list and kept while they're away", function()
    local m = machine({})
    t.eq(m.k.apple_keyboards(DEVICES), {
        { vendor_id = 1452, product_id = 832 },
        { vendor_id = 76, product_id = 615 },
    })
    local later = json.encode({ { device_identifiers = { vendor_id = 1452, product_id = 641, is_keyboard = true }, is_apple = true } })
    t.eq(#m.k.apple_keyboards(later), 3)
    t.eq(#m.k.apple_keyboards(nil), 3, "no list: the ones seen")
    t.eq(#m.k.apple_keyboards("list-connected-devices error:"), 3)
    t.eq(#m.logs > 0, true, "said")
end)

-- A MacBook's built-in keyboard on the SPI bus (transport FIFO) has no
-- vendor or product ID; Karabiner reads both as 0 and names it that way.
local BUILT_IN = json.encode({
    { device_id = 4294971320, device_identifiers = { is_keyboard = true }, is_apple = true,
        is_built_in_keyboard = true, location_id = 165, manufacturer = "Apple",
        product = "Apple Internal Keyboard / Trackpad", transport = "FIFO" },
    { device_id = 4294971321, device_identifiers = { is_pointing_device = true }, is_apple = true,
        location_id = 165, manufacturer = "Apple", transport = "FIFO" },
})

t.test("a MacBook's built-in keyboard, which has no IDs, counts as an Apple keyboard", function()
    local m = machine({})
    t.eq(m.k.apple_keyboards(BUILT_IN), { { vendor_id = 0, product_id = 0 } })
end)

t.test("the built-in keyboard gets its own swap, in the entry Karabiner keeps for it", function()
    local m = swap_machine()
    m.k.check()
    local apple = m.k.apple_keyboards(BUILT_IN)
    t.eq(m.k.set_swaps({ swap = true, apple = apple }), true)
    local p = profile(m)
    t.eq(#p.devices, 1)
    t.eq(swaps_of(p.devices[1].simple_modifications), APPLE, "its command acts as Alt")
    t.eq(p.devices[1].identifiers, { is_keyboard = true, product_id = 0, vendor_id = 0 })
end)

t.test("the built-in keyboard's swap goes in the entry Karabiner already has for it", function()
    -- Karabiner writes the keyboard's entry without the zero IDs.
    local config = EMPTY_CONFIG:gsub('"selected": true,', '"selected": true, "devices": [{"identifiers": {"is_keyboard": true},'
        .. ' "ignore": false}],', 1)
    local m = machine(with_assets(config, { ["pc-terminal.json"] = SWAP_RULE }))
    m.k.check()
    t.eq(m.k.set_swaps({ swap = true, apple = m.k.apple_keyboards(BUILT_IN) }), true)
    local p = profile(m)
    t.eq(#p.devices, 1, "no second entry")
    t.eq(p.devices[1].identifiers, { is_keyboard = true })
    t.eq(swaps_of(p.devices[1].simple_modifications), APPLE)
end)

t.test("the built-in trackpad sharing 0:0 with the keyboard keeps its own simple_modifications", function()
    local config = EMPTY_CONFIG:gsub('"selected": true,', '"selected": true, "devices": ['
        .. '{"identifiers": {"is_keyboard": true}},'
        .. '{"identifiers": {"is_pointing_device": true}, "simple_modifications": [{"from": {"key_code": "left_command"}, "to": [{"key_code": "left_option"}]}]}'
        .. '],', 1)
    local m = machine(with_assets(config, { ["pc-terminal.json"] = SWAP_RULE }))
    m.k.check()
    local apple = m.k.apple_keyboards(BUILT_IN)
    t.eq(m.k.set_swaps({ swap = true, apple = apple }), true)
    -- A second run with owned already recording device:0:0:* must not strip the trackpad.
    t.eq(m.k.set_swaps({ swap = true, apple = apple }), true)
    local p = profile(m)
    t.eq(#p.devices, 2)
    t.eq(swaps_of(p.devices[2].simple_modifications), { left_command = "left_option" },
        "pointing device simple_modifications untouched")
end)

t.test("tide's own rule, copied for Karabiner's swap, still reads as complete", function()
    local keys = require("tide.keys")
    local file = read_file("hammerspoon/tide/karabiner/tide.json")
    local m = machine(with_assets(EMPTY_CONFIG, { ["tide.json"] = file }))
    m.k.check()
    t.eq(m.k.set_swaps({ swap = true, apple = {} }), true)
    local read = function(path)
        return m.files[path]
    end
    t.eq(keys.rule_gaps(read, HOME, json.decode, true), {})
    local copy = profile(m).complex_modifications.rules[1]
    t.eq(keys.unswap(copy).manipulators, json.decode(file).rules[1].manipulators, "the file's rule again")
end)

-- Karabiner runs the selected profile, and you can switch: tide's swaps
-- follow it, and another profile's own swaps stay yours. The config is
-- switched as text: the tests' JSON would turn empty lists into objects.
local TWO_PROFILES = '{"profiles": [{"name": "A", "selected": true, "simple_modifications": [],'
    .. ' "complex_modifications": {"rules": []}}, {"name": "B", "selected": false,'
    .. ' "simple_modifications": [{"from": {"key_code": "left_control"}, "to": [{"key_code": "escape"}]}]}]}'

local function switch(m)
    m.files[CONFIG] = m.files[CONFIG]:gsub('"selected": true', "SEL"):gsub('"selected": false', '"selected": true')
        :gsub("SEL", '"selected": false')
end

local function swaps_in(m, i)
    return swaps_of(json.decode(m.files[CONFIG]).profiles[i].simple_modifications)
end

t.test("a profile you switch to keeps its own swaps, and tide's stay in the first", function()
    local m = machine(with_assets(TWO_PROFILES, { ["pc-terminal.json"] = SWAP_RULE }))
    t.eq(m.k.set_swaps({ swap = true, apple = {} }), true)
    switch(m)
    t.eq(m.k.set_swaps({ swap = true, apple = {} }), true)
    t.eq(swaps_in(m, 2).left_control, "escape", "yours, in B")
    t.eq(swaps_in(m, 2).left_command, "left_option", "tide's, where B has none")
    t.eq(swaps_in(m, 1), PC_SWAP, "A's, as they were")
    -- Back on A, and off: only A's are tide's to take out there.
    switch(m)
    t.eq(m.k.set_swaps({ swap = false, apple = {} }), true)
    t.eq(swaps_in(m, 1), {})
    t.eq(swaps_in(m, 2).left_control, "escape")
end)

t.test("a profile you switch to gets the swaps at the next check", function()
    local m = machine(with_assets(TWO_PROFILES, { ["pc-terminal.json"] = SWAP_RULE }))
    t.eq(m.k.set_swaps({ swap = true, compose = true, apple = {} }), true)
    switch(m)
    m.k.check()
    t.eq(swaps_in(m, 2).left_command, "left_option")
    t.eq(swaps_in(m, 2).caps_lock, "f18")
    t.eq(swaps_in(m, 2).left_control, "escape", "yours stays")
end)

t.test("a profile you rename keeps tide's swaps as tide's", function()
    local m = machine(with_assets(TWO_PROFILES, { ["pc-terminal.json"] = SWAP_RULE }))
    t.eq(m.k.set_swaps({ swap = true, compose = true, apple = {} }), true)
    m.files[CONFIG] = m.files[CONFIG]:gsub('"name": "A"', '"name": "Work"')
    t.eq(m.k.set_swaps({ swap = false, compose = false, apple = {} }), true)
    t.eq(swaps_in(m, 1), {}, "taken out under its new name")
    t.eq(m.settings[karabiner.SWAP_OWNED_KEY].A, nil, "the old name's gone")
end)

t.test("a profile you rename keeps the built-in keyboard's swap as tide's", function()
    -- Karabiner's entry for it has no IDs.
    local config = EMPTY_CONFIG:gsub('"selected": true,', '"selected": true, "devices": [{"identifiers": {"is_keyboard": true}}],', 1)
    local m = machine(with_assets(config, { ["pc-terminal.json"] = SWAP_RULE }))
    m.k.check()
    local apple = m.k.apple_keyboards(BUILT_IN)
    t.eq(m.k.set_swaps({ swap = true, apple = apple }), true)
    m.files[CONFIG] = m.files[CONFIG]:gsub('"name": "Default"', '"name": "Work"')
    t.eq(m.k.set_swaps({ swap = false, apple = apple }), true)
    t.eq(swaps_of(profile(m).devices[1].simple_modifications), {}, "taken out under its new name")
end)

t.test("a profile you delete leaves its swaps behind, not on the profile selected next", function()
    local m = machine(with_assets(TWO_PROFILES, { ["pc-terminal.json"] = SWAP_RULE }))
    t.eq(m.k.set_swaps({ swap = true, apple = {} }), true)
    -- A goes, and B, with your own Ctrl swap, is selected.
    local config = m.files[CONFIG]
    local b = config:find('{%s*"name": "B"')
    local text = '{"profiles": [' .. config:sub(b):gsub('"selected": false', '"selected": true')
    m.files[CONFIG] = text
    t.eq(m.k.set_swaps({ swap = true, apple = {} }), true)
    t.eq(swaps_in(m, 1).left_control, "escape", "yours stays")
    t.eq(m.k.set_swaps({ swap = false, apple = {} }), true)
    t.eq(swaps_in(m, 1).left_control, "escape", "yours stays when the swap goes")
end)

t.test("a failed set_swaps leaves self.swap, self.want and the saved setting unchanged", function()
    local m = machine(with_assets("{bad json", { ["pc-terminal.json"] = SWAP_RULE }))
    t.eq(m.k.swap, false)
    local ok, err = m.k.set_swaps({ swap = true, apple = {} })
    t.eq(ok, nil)
    t.eq(type(err), "string")
    t.eq(m.k.swap, false, "swap stays false when check failed")
    t.eq(m.k.want, nil, "want rolled back when check failed")
    t.eq(m.settings[karabiner.SWAP_KEY], nil, "setting not flipped on failure")
    -- After repairing karabiner.json, a periodic check() must not install
    -- the failed swaps while self.swap is still false.
    m.files[CONFIG] = EMPTY_CONFIG
    m.k.check()
    t.eq(swaps_in(m, 1), {}, "no mismatched swaps installed on later check")
end)

local function selected_profile(m)
    local cfg = json.decode(m.files[CONFIG])
    for _, p in ipairs(cfg.profiles or {}) do
        if p.selected then
            return p, cfg
        end
    end
    return nil, cfg
end

t.test("set_passthrough creates and selects a clean profile, then restores the previous one", function()
    local config = EMPTY_CONFIG:gsub('"selected": true,',
        '"selected": true, "virtual_hid_keyboard": {"keyboard_type_v2": "ansi"},', 1)
    local m = machine(with_assets(config))
    m.k.check()
    t.eq(m.k.set_swaps({ swap = true, apple = {} }), true)

    -- Enter passthrough: creates clean "tide passthrough" profile and selects it.
    t.eq(m.k.set_passthrough(true), true)
    t.eq(m.k.return_profile(), "Default")
    local sel, cfg = selected_profile(m)
    t.eq(sel.name, karabiner.PASSTHROUGH_PROFILE)
    t.eq(sel.simple_modifications, {})
    t.eq(sel.complex_modifications.rules, {})
    t.eq(sel.devices, {})
    t.eq(sel.virtual_hid_keyboard.keyboard_type_v2, "ansi")
    t.eq(cfg.profiles[1].selected, false)

    -- While passthrough is active, check() and set() target the normal profile
    -- and never write rules or swaps into "tide passthrough".
    t.eq(m.k.set(TAB, false), true)
    sel, cfg = selected_profile(m)
    t.eq(sel.name, karabiner.PASSTHROUGH_PROFILE, "stays in passthrough")
    t.eq(sel.simple_modifications, {})
    t.eq(sel.complex_modifications.rules, {})
    t.eq(enabled(m), { TIDE, TERMINAL, ARROWS }, "normal profile updated")

    -- Leave passthrough: restores Default and clears the saved return profile.
    t.eq(m.k.set_passthrough(false), true)
    t.eq(m.k.return_profile(), nil)
    sel = selected_profile(m)
    t.eq(sel.name, "Default")

    -- Calling set_passthrough(false) again is a no-op with zero writes.
    local writes = #m.writes
    t.eq(m.k.set_passthrough(false), true)
    t.eq(#m.writes, writes)
end)

t.test("set_passthrough returns to the active non-default profile and recovers after a crash", function()
    local two = '{"profiles": ['
        .. '{"name": "A", "selected": false, "simple_modifications": [], "complex_modifications": {"rules": []}},'
        .. '{"name": "B", "selected": true, "simple_modifications": [], "complex_modifications": {"rules": []}}'
        .. ']}'
    local m = machine(with_assets(two))
    t.eq(m.k.set_passthrough(true), true)
    t.eq(m.k.return_profile(), "B")
    t.eq(selected_profile(m).name, karabiner.PASSTHROUGH_PROFILE)
    t.eq(m.k.set_passthrough(false), true)
    t.eq(selected_profile(m).name, "B", "returns to B, not A")

    -- Crash recovery: if karabiner.json was left in passthrough and the saved
    -- profile name is missing, set_passthrough(false) falls back to the first
    -- non-passthrough profile.
    t.eq(m.k.set_passthrough(true), true)
    m.settings[karabiner.RETURN_PROFILE_KEY] = "Deleted"
    t.eq(m.k.set_passthrough(false), true)
    t.eq(selected_profile(m).name, "A")
    t.eq(m.k.return_profile(), nil)
end)

t.test("set_passthrough cleans any rules or swaps manually added to the passthrough profile", function()
    local dirty = '{"profiles": ['
        .. '{"name": "Default", "selected": true, "simple_modifications": [], "complex_modifications": {"rules": []}},'
        .. '{"name": "' .. karabiner.PASSTHROUGH_PROFILE .. '", "selected": false,'
        .. ' "simple_modifications": [{"from": {"key_code": "a"}, "to": [{"key_code": "b"}]}],'
        .. ' "complex_modifications": {"rules": [{"description": "stray", "manipulators": []}]},'
        .. ' "devices": [{"identifiers": {"is_keyboard": true}}]}'
        .. ']}'
    local m = machine(with_assets(dirty))
    t.eq(m.k.set_passthrough(true), true)
    local sel = selected_profile(m)
    t.eq(sel.name, karabiner.PASSTHROUGH_PROFILE)
    t.eq(sel.simple_modifications, {})
    t.eq(sel.complex_modifications.rules, {})
    t.eq(sel.devices, {})
end)

t.test("a failed write on set_passthrough(true) or (false) recovers cleanly on retry", function()
    local two = '{"profiles": ['
        .. '{"name": "A", "selected": false, "simple_modifications": [], "complex_modifications": {"rules": []}},'
        .. '{"name": "B", "selected": true, "simple_modifications": [], "complex_modifications": {"rules": []}}'
        .. ']}'
    local m = machine(with_assets(two))

    m.fail_write = true
    local ok, err = m.k.set_passthrough(true)
    t.eq(ok, nil)
    t.eq(type(err), "string")
    t.eq(selected_profile(m).name, "B", "failed enter leaves B selected")

    m.fail_write = false
    t.eq(m.k.set_passthrough(true), true)
    t.eq(selected_profile(m).name, karabiner.PASSTHROUGH_PROFILE, "retry enters passthrough")
    t.eq(m.k.return_profile(), "B")

    m.fail_write = true
    ok, err = m.k.set_passthrough(false)
    t.eq(ok, nil)
    t.eq(type(err), "string")
    t.eq(m.k.return_profile(), "B", "return profile kept on write failure")
    t.eq(selected_profile(m).name, karabiner.PASSTHROUGH_PROFILE)

    m.fail_write = false
    t.eq(m.k.set_passthrough(false), true)
    t.eq(selected_profile(m).name, "B", "retry restores B")
    t.eq(m.k.return_profile(), nil)
end)

t.test("set_swaps skips JavaScript when nothing changed, and still runs on changes or after an error", function()
    local m = machine(with_assets(EMPTY_CONFIG, { ["pc-terminal.json"] = SWAP_RULE }))
    t.eq(m.k.set_swaps({ swap = true, compose = false, apple = {} }), true)
    -- One check after writing caches the steady-state config.
    m.k.check()
    local runs = m.runs

    -- Repeating the same set_swaps (e.g. on wake or unlock) runs no JS.
    t.eq(m.k.set_swaps({ swap = true, compose = false, apple = {} }), true)
    t.eq(m.runs, runs, "unchanged set_swaps skips JavaScript")

    -- A newly connected Apple keyboard changes want, so JS runs and updates swaps.
    t.eq(m.k.set_swaps({ swap = true, compose = false, apple = { { vendor_id = 1452, product_id = 628 } } }), true)
    t.eq(m.runs > runs, true, "new Apple keyboard runs JavaScript")
    t.eq(#profile(m).devices, 1)

    -- A failed write clears the cache so the next identical set_swaps retries and succeeds.
    m.k.check()
    m.fail_write = true
    local ok, err = m.k.set_swaps({ swap = false, compose = false, apple = {} })
    t.eq(ok, nil)
    t.eq(type(err), "string")
    m.fail_write = false
    local before_retry = m.runs
    t.eq(m.k.set_swaps({ swap = false, compose = false, apple = {} }), true)
    t.eq(m.runs > before_retry, true, "retry after failure runs JavaScript")
    t.eq(swaps_of(profile(m).simple_modifications), {})
end)

t.done("karabiner")
