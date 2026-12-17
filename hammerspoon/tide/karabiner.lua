-- Karabiner-Elements' rules, on and off from tide's settings (SPEC.md §15):
-- the rule files conf links into Karabiner's assets folder, and the copies
-- Karabiner runs in karabiner.json. tide turns each on and off itself,
-- keeps the copies up to date with their files, and turns a rule it hasn't
-- seen before on once. dashboard/karabiner.js does the editing, in
-- JavaScriptCore, so the rest of karabiner.json stays as it was; Karabiner
-- reloads the file when it changes. Pure Lua: files, the JavaScript and the
-- settings come from `deps`.

local dashboard = require("tide.dashboard")
local keys = require("tide.keys")
local names = require("tide.names")

local M = {}

M.CONFIG = "/.config/karabiner/karabiner.json"
M.ASSETS = "/.config/karabiner/assets/complex_modifications"
-- conf's rules, top first, as each description starts: Karabiner uses the
-- first rule that matches a key, so tide's and the terminal rule must sit
-- above the arrow rule, which wants the same keys (conf's
-- config/karabiner/README.md). A rule not here goes at the top.
M.ORDER = {
    -- Above tide's, which would take a Mac keyboard's Command+U as
    -- Super+U at the lock screen too.
    "Ctrl+U clears the password at the lock screen",
    "tide:",
    "tilemo:",
    "timo:",
    "Ctrl is Control and Alt is Meta",
    "Ctrl+Tab goes to the next tab",
    "Alt+Tab switches applications",
    "Ctrl+Left/Right moves by word",
}
-- conf's rule files: one of their rules off is a doctor line.
M.CONF_FILES = {
    ["pc-alt-tab.json"] = true,
    ["pc-apps.json"] = true,
    ["pc-arrows.json"] = true,
    ["pc-lock.json"] = true,
    ["pc-nav.json"] = true,
    ["pc-terminal.json"] = true,
    ["tide.json"] = true,
    ["tilemo.json"] = true,
}
-- The rules tide has seen, by description, in hs.settings: one it hasn't
-- is turned on once, and one you turn off stays off.
M.SEEN_KEY = "tide.karabiner_seen"
-- tide's key swaps in karabiner.json (SPEC.md §7.1), in hs.settings: whether
-- the modifier swap is Karabiner's, so its rules are written for it from
-- the start; the entries tide added, so it takes out only those; and the
-- Apple keyboards seen, so each keeps its own swap while it's away.
M.SWAP_KEY = "tide.karabiner_swap"
M.SWAP_OWNED_KEY = "tide.karabiner_swap_owned"
M.APPLE_KEY = "tide.apple_keyboards"
-- The clean Karabiner profile tide switches to while a remote desktop window
-- has focus, and the normal profile to return to, kept in hs.settings so a
-- crash or reload still restores it.
M.PASSTHROUGH_PROFILE = "tide passthrough"
M.RETURN_PROFILE_KEY = "tide.karabiner_return_profile"
-- Karabiner's command line, which lists the keyboards connected.
M.CLI = "/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli"
-- dashboard/karabiner.js, beside this file.
local HERE = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
M.SOURCE_PATH = HERE .. "/dashboard/karabiner.js"

-- The Super key (SPEC.md §7.1): tide's rule for each, in karabiner/ beside
-- this file, installed in Karabiner's folder as M.SUPER_FILE; "none" is
-- plain Option, with tide's rule off. In the settings window's order.
M.SUPER_DIR = HERE .. "/karabiner"
M.SUPER_FILE = "tide.json"
M.SUPER_CHOICES = {
    { value = "option", label = "Left Option", file = "tide-option.json" },
    { value = "win", label = "Win, with the PC keyboard rotation", file = "tide.json" },
    { value = "none", label = "Option, without Karabiner" },
}
-- The Apple keyboard reorder rule an older tide put in Karabiner's folder,
-- for the PC keyboard type, which swapped an Apple keyboard's option and
-- command. Only its rule saw that, so Karabiner's own swap for each Apple
-- keyboard took its place (set_swaps), and tide takes it out.
M.MAC_KEYBOARDS_FILE = "tide-mac-keyboards.json"
M.MAC_KEYBOARDS_DESCRIPTION = "Mac keyboards: option and command swap, so control, option and command act as a PC keyboard's Ctrl, Win and Alt (tide's PC keyboard type)"

-- The left Option rule's description starts so; any other tide rule is the
-- Win key's.
M.OPTION_PREFIX = "tide: left Option"

local js = names.js_string

local function js_list(items, each)
    local out = {}
    for i, v in ipairs(items) do
        out[i] = each(v)
    end
    return "[" .. table.concat(out, ",") .. "]"
end

-- What to say, in the section and the doctor, when the rules can't be
-- switched.
M.NO_CONFIG = "Karabiner-Elements hasn't written its settings yet: open it once, and allow what its Setup page lists."
M.NO_RULES = "There are no Karabiner rules to switch: run tide's installer, install/tide-setup, which adds tide's rule to Karabiner's folder."
M.NOT_RUNNING = "Karabiner-Elements isn't running, so these rules do nothing: open it, and allow what its Setup page lists."

-- `deps`: home; read(path) -> text or nil; list(dir) -> file names or nil;
-- run_js(source) -> ok, result; decode(json) -> table or nil;
-- write(path, text) -> true or nil, why; resolve(path) -> the path a
-- symlink names, or the path; running() -> whether Karabiner's service
-- runs; get(key) and set(key, value), for M.SEEN_KEY; notify(text); log(text);
-- source, karabiner.js's text.
function M.new(deps)
    local self = { state = { rules = {}, problem = "" } }
    local bundle = dashboard.bundle({ ["karabiner.js"] = deps.source }, { "karabiner.js" })
    local config_path = (deps.home or "") .. M.CONFIG
    local assets = (deps.home or "") .. M.ASSETS
    local last
    -- Whether the modifier swap is Karabiner's, so each rule is copied as
    -- Karabiner runs it after the swap (karabiner.js's swapRule).
    self.swap = deps.get(M.SWAP_KEY) == true

    -- The rule files, sorted by name, as { name, text }.
    local function files()
        local list = {}
        for _, name in ipairs(deps.list(assets) or {}) do
            if name:match("%.json$") then
                local text = deps.read(assets .. "/" .. name)
                if text then
                    list[#list + 1] = { name = name, text = text }
                end
            end
        end
        table.sort(list, function(a, b)
            return a.name < b.name
        end)
        return list
    end

    -- Runs `body`, JavaScript with K the module, FILES the files and the
    -- rest as `bind` names them, and gives back what it returns.
    local function run(body, file_list, bind)
        local vars = {
            "const K = modules[\"./karabiner.js\"];",
            "const FILES = " .. js_list(file_list, function(f)
                return "{name:" .. js(f.name) .. ",text:" .. js(f.text) .. "}"
            end) .. ";",
            "const ORDER = " .. js_list(M.ORDER, js) .. ";",
            "const SWAP = " .. (self.swap and "true" or "false") .. ";",
            "const RETURN_PROFILE = " .. js(type(deps.get(M.RETURN_PROFILE_KEY)) == "string" and deps.get(M.RETURN_PROFILE_KEY) or "") .. ";",
        }
        for name, value in pairs(bind or {}) do
            vars[#vars + 1] = "const " .. name .. " = " .. value .. ";"
        end
        local source = "(function(){" .. bundle .. table.concat(vars, "\n")
            .. "\nreturn JSON.stringify((function(){" .. body .. "})());})()"
        local ok, out = deps.run_js(source)
        if not ok then
            return nil, "couldn't run the Karabiner rules' JavaScript: " .. tostring(out)
        end
        local v = deps.decode(out)
        if type(v) ~= "table" then
            return nil, "the Karabiner rules' JavaScript gave back " .. tostring(out)
        end
        return v
    end

    local function seen()
        local s = deps.get(M.SEEN_KEY)
        return type(s) == "table" and s or {}
    end

    local function remember(rules)
        local set, list = {}, {}
        for _, d in ipairs(seen()) do
            if not set[d] then
                set[d] = true
                list[#list + 1] = d
            end
        end
        for _, r in ipairs(rules) do
            if not set[r.description] then
                set[r.description] = true
                list[#list + 1] = r.description
            end
        end
        deps.set(M.SEEN_KEY, list)
    end

    local function save(text)
        local ok, err = deps.write(deps.resolve(config_path), text)
        if not ok then
            local why = "Couldn't save Karabiner's rules to " .. config_path .. ": " .. tostring(err)
            deps.log(why)
            deps.notify(why)
            return false
        end
        return true
    end

    local function labels(list, by)
        local out = {}
        for _, d in ipairs(list or {}) do
            out[#out + 1] = by[d] or d
        end
        return table.concat(out, "; ")
    end

    -- tide's swap entries, by Karabiner profile name, as karabiner.js's
    -- withSwaps takes them; an older tide's list stays a list.
    local function owned_js()
        local owned = deps.get(M.SWAP_OWNED_KEY)
        if type(owned) ~= "table" or next(owned) == nil then
            return "{}"
        end
        if owned[1] ~= nil then
            return js_list(owned, js)
        end
        local parts = {}
        for name, list in pairs(owned) do
            if type(name) == "string" and type(list) == "table" then
                parts[#parts + 1] = js(name) .. ":" .. js_list(list, js)
            end
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end

    local function want_js()
        local w = self.want
        if not w then
            return "null"
        end
        local list = {}
        for _, k in ipairs(w.apple or {}) do
            list[#list + 1] = "{vendor_id:" .. math.tointeger(k.vendor_id) .. ",product_id:" .. math.tointeger(k.product_id) .. "}"
        end
        return "{swap:" .. tostring(w.swap == true) .. ",compose:" .. tostring(w.compose == true)
            .. ",apple:[" .. table.concat(list, ",") .. "]}"
    end

    local function remember_owned(profile, list, renamed)
        local owned = deps.get(M.SWAP_OWNED_KEY)
        if type(owned) ~= "table" or owned[1] ~= nil then
            owned = {}
        end
        local copy = {}
        for k, v in pairs(owned) do
            copy[k] = v
        end
        for _, old in ipairs(renamed or {}) do
            copy[old] = nil
        end
        copy[profile] = list
        deps.set(M.SWAP_OWNED_KEY, copy)
    end

    -- Read the files again, bring karabiner.json up to date with them, and
    -- give the state the section shows: { rules = { { description, label,
    -- file, on } }, problem }. The selected profile's key swaps come first,
    -- once set_swaps has said what they are, so a profile you switch to
    -- gets them before rules copied for them. Nothing runs when nothing changed, unless
    -- `force`. `quiet` says nothing of copies brought up to date, as when
    -- the swap moves and every copy changes with it.
    function self.check(force, quiet)
        local config = deps.read(config_path)
        local list = files()
        local key = (config or "") .. "\0"
        for _, f in ipairs(list) do
            key = key .. f.name .. "\0" .. f.text .. "\0"
        end
        local want = want_js()
        key = key .. tostring(deps.running()) .. tostring(self.swap) .. want .. "\0" .. (self.return_profile() or "")
        if key == last and not force then
            return self.state
        end
        last = key
        local v, err = run([[
            const a = K.assetRules(FILES, SWAP);
            const rules = a.rules;
            const view = (states) => rules.map((r, i) => ({
                description: r.description, label: r.label, file: r.file, on: states ? states[i].on : false,
            }));
            if (CONFIG === null) return { rules: view(null), errors: a.errors, missing: true };
            const sw = WANT === null ? null : K.withSwaps(CONFIG, WANT, OWNED, RETURN_PROFILE);
            if (sw && sw.error) return { rules: view(null), errors: a.errors, error: sw.error, swapError: sw.error };
            const config = (sw && sw.text) ?? CONFIG;
            const s = K.synced(config, rules, SEEN, ORDER, SUPER_FILE, SUPER_PREFIXES, a.errors.length > 0, RETURN_PROFILE);
            if (s.error) return { rules: view(null), errors: a.errors, error: s.error };
            const st = K.ruleStates(s.text ?? config, rules, RETURN_PROFILE);
            // No text, not a null one, when nothing changed: a JSON null
            // needn't come back to Lua as nil. `before` is the rules as the
            // file has them now, for when the new text can't be saved.
            return {
                rules: view(st.states), before: view(K.ruleStates(CONFIG, rules, RETURN_PROFILE).states), errors: a.errors,
                text: s.text ?? (sw && sw.text) ?? undefined, updated: s.updated, enabled: s.enabled, replaced: s.replaced, super: s.super,
                swaps: sw ? { profile: sw.profile, owned: sw.owned, renamed: sw.renamed } : undefined,
            };
        ]], list, {
            CONFIG = config and js(config) or "null",
            SEEN = js_list(seen(), js),
            SUPER_FILE = js(M.SUPER_FILE),
            SUPER_PREFIXES = js_list(keys.RULE_PREFIXES, js),
            WANT = want,
            OWNED = owned_js(),
        })
        self.swap_error = nil
        if not v then
            self.swap_error = self.want and err or nil
            deps.log(err)
            self.state = { rules = {}, problem = err }
            return self.state
        end
        local rules = v.rules or {}
        local by = {}
        for _, r in ipairs(rules) do
            by[r.description] = r.label
        end
        local problems = {}
        if v.missing then
            problems[#problems + 1] = M.NO_CONFIG
        elseif v.error then
            problems[#problems + 1] = "Can't switch Karabiner's rules: " .. v.error
                .. ". Fix karabiner.json, or open Karabiner-Elements, which writes it again."
        elseif #rules == 0 then
            problems[#problems + 1] = M.NO_RULES
        elseif not deps.running() then
            problems[#problems + 1] = M.NOT_RUNNING
        end
        for _, e in ipairs(v.errors or {}) do
            problems[#problems + 1] = "Karabiner's " .. e .. "."
        end
        self.swap_error = v.swapError
        local saved = true
        if type(v.text) == "string" then
            saved = save(v.text)
            if not saved and self.want then
                self.swap_error = "couldn't save karabiner.json"
            end
            if saved then
                if #(v.enabled or {}) > 0 then
                    deps.notify("tide turned on conf's Karabiner rules: " .. labels(v.enabled, by)
                        .. ". Switch them under Keyboard in tide's settings.")
                end
                if #(v.replaced or {}) > 0 then
                    local old = "\"" .. table.concat(v.replaced, "\", \"") .. "\""
                    deps.notify((v.super and ("tide's Super key rule is now \"" .. v.super .. "\", in place of " .. old .. ", which it turned off.")
                        or ("tide turned off " .. old .. ", whose file is gone, so Super is plain Option."))
                        .. " Choose the Super key under Keyboard in tide's settings.")
                end
                if #(v.updated or {}) > 0 and not quiet then
                    deps.notify("tide brought Karabiner's copy up to date with conf: " .. labels(v.updated, by) .. ".")
                end
                -- What's in the file now, not what was.
                last = nil
            else
                -- Not saved: show the file as it is, and try again at the
                -- next check, though nothing changed.
                rules = v.before or {}
                last = nil
            end
        end
        -- Only once what they say is in the file, or there was nothing to
        -- write: one not saved is turned on again next time.
        if saved and not v.missing and not v.error then
            remember(rules)
            if v.swaps then
                remember_owned(v.swaps.profile, v.swaps.owned or {}, v.swaps.renamed)
            end
        end
        self.state = { rules = rules, problem = table.concat(problems, " ") }
        return self.state
    end

    -- Turn the rule named `description` on or off. Returns true, or nil and
    -- why.
    function self.set(description, on)
        local config = deps.read(config_path)
        if not config then
            return nil, M.NO_CONFIG
        end
        local list = files()
        local v, err = run("return K.withRule(CONFIG, K.assetRules(FILES, SWAP).rules, DESC, ON, ORDER, RETURN_PROFILE);", list, {
            CONFIG = js(config),
            DESC = js(description),
            ON = on and "true" or "false",
        })
        if not v then
            return nil, err
        end
        if v.error then
            return nil, v.error
        end
        if not save(v.text) then
            return nil, "couldn't save karabiner.json"
        end
        remember({ { description = description } })
        self.check(true)
        return true
    end

    -- The Super key in use, as an M.SUPER_CHOICES value: which tide rule
    -- is on, from the last check.
    -- A tide rule, by its description, whatever its file: an old conf
    -- checkout's tilemo.json is one too.
    local function is_tide(description)
        for _, prefix in ipairs(keys.RULE_PREFIXES) do
            if description:sub(1, #prefix) == prefix then
                return true
            end
        end
        return false
    end

    function self.super()
        for _, r in ipairs(self.state.rules) do
            if is_tide(r.description) and r.on then
                return r.description:sub(1, #M.OPTION_PREFIX) == M.OPTION_PREFIX and "option" or "win"
            end
        end
        return "none"
    end

    -- Make `value`, an M.SUPER_CHOICES value, the Super key: the rule in use
    -- goes off, and the chosen one goes into Karabiner's folder, on. A link
    -- there, as an old conf checkout made, is replaced, not written through.
    -- Returns true, or nil and why.
    function self.set_super(value)
        local choice
        for _, c in ipairs(M.SUPER_CHOICES) do
            if c.value == value then
                choice = c
            end
        end
        if not choice then
            return nil, "there's no Super key called " .. tostring(value)
        end
        -- The chosen rule is read first, so a missing one changes nothing.
        local text, description
        if choice.file then
            text = deps.read(M.SUPER_DIR .. "/" .. choice.file)
            local rule = text and deps.decode(text)
            description = type(rule) == "table" and type(rule.rules) == "table" and rule.rules[1]
                and rule.rules[1].description
            if type(description) ~= "string" then
                return nil, "couldn't read tide's rule " .. M.SUPER_DIR .. "/" .. choice.file .. ": install tide again"
            end
        end
        self.check(true)
        for _, r in ipairs(self.state.rules) do
            if is_tide(r.description) and r.on then
                local ok, err = self.set(r.description, false)
                if not ok then
                    return nil, err
                end
            end
        end
        if not choice.file then
            return true
        end
        local path = assets .. "/" .. M.SUPER_FILE
        if deps.resolve(path) ~= path then
            local ok, err = (deps.remove or os.remove)(path)
            if not ok then
                return nil, "couldn't replace the link " .. path .. ": " .. tostring(err)
            end
        end
        local ok, err = deps.write(path, text)
        if not ok then
            return nil, "couldn't write " .. path .. ": " .. tostring(err)
        end
        return self.set(description, true)
    end

    -- Take out the Apple keyboard reorder rule an older tide put in, copy
    -- and file: Karabiner's own swap for each Apple keyboard does its work
    -- now (set_swaps), where every rule sees it. Returns true, or nil and
    -- why.
    function self.remove_mac_keyboards()
        local changed = false
        local config = deps.read(config_path)
        if config and config:find(M.MAC_KEYBOARDS_DESCRIPTION, 1, true) then
            local v, err = run("return K.withoutRule(CONFIG, DESC, RETURN_PROFILE);", {}, {
                CONFIG = js(config),
                DESC = js(M.MAC_KEYBOARDS_DESCRIPTION),
            })
            if not v then
                return nil, err
            end
            if v.error then
                return nil, v.error
            end
            if type(v.text) == "string" then
                if not save(v.text) then
                    return nil, "couldn't save karabiner.json"
                end
                changed = true
            end
        end
        local path = assets .. "/" .. M.MAC_KEYBOARDS_FILE
        if deps.read(path) ~= nil then
            local ok, err = (deps.remove or os.remove)(path)
            if not ok then
                return nil, "couldn't remove " .. path .. ": " .. tostring(err)
            end
            changed = true
        end
        if changed then
            self.check(true)
        end
        return true
    end

    -- Whether Karabiner has written its settings, so tide can put its key
    -- swaps there.
    function self.has_config()
        return deps.read(config_path) ~= nil
    end

    -- The Apple keyboards `out`, `karabiner_cli --list-connected-devices`'s
    -- output, names, added to those seen before, which are kept in
    -- hs.settings: each { vendor_id, product_id }. nil out reads as none.
    function self.apple_keyboards(out)
        local seen_list = deps.get(M.APPLE_KEY)
        seen_list = type(seen_list) == "table" and seen_list or {}
        if type(out) ~= "string" or out:match("^%s*$") then
            return seen_list
        end
        local v, err = run("return K.appleKeyboards(JSON.parse(OUT));", {}, { OUT = js(out) })
        if not v then
            deps.log("keyboards: couldn't read Karabiner's list of keyboards: " .. tostring(err))
            return seen_list
        end
        local list, added = {}, false
        for _, k in ipairs(seen_list) do
            list[#list + 1] = k
        end
        for _, k in ipairs(v) do
            local known = false
            for _, s in ipairs(list) do
                if s.vendor_id == k.vendor_id and s.product_id == k.product_id then
                    known = true
                end
            end
            if not known then
                list[#list + 1] = { vendor_id = k.vendor_id, product_id = k.product_id }
                added = true
            end
        end
        if added then
            deps.set(M.APPLE_KEY, list)
        end
        return list
    end

    -- tide's key swaps in karabiner.json brought to `want`: { swap, compose,
    -- apple } (karabiner.js's withSwaps), and the rules' copies with them.
    -- Kept, so each later check brings a profile you select to them too
    -- before its rules. Returns true, or nil and why.
    function self.set_swaps(want)
        if not deps.read(config_path) then
            return nil, M.NO_CONFIG
        end
        local prev_want = self.want
        local prev = self.swap
        self.want = want
        local swap = want.swap == true
        local moved = swap ~= prev
        self.swap = swap
        self.check(self.swap_error ~= nil, moved)
        if self.swap_error then
            last = nil
            self.want = prev_want
            self.swap = prev
            return nil, self.swap_error
        end
        deps.set(M.SWAP_KEY, swap)
        return true
    end

    -- The profile tide will return to once passthrough ends, or nil.
    function self.return_profile()
        local name = deps.get(M.RETURN_PROFILE_KEY)
        return type(name) == "string" and name ~= "" and name or nil
    end

    -- Switch Karabiner into or out of M.PASSTHROUGH_PROFILE (SPEC.md §7.2):
    -- `on` creates (or cleans) the empty passthrough profile, remembers the
    -- active profile in hs.settings, and selects passthrough; false switches
    -- back and clears the saved name. A no-op when karabiner.json isn't there
    -- (Karabiner isn't set up) or when leaving while already on a normal
    -- profile. Returns true, or nil and why.
    function self.set_passthrough(on)
        local config = deps.read(config_path)
        if not config then
            if not on and deps.get(M.RETURN_PROFILE_KEY) ~= nil then
                deps.set(M.RETURN_PROFILE_KEY, nil)
            end
            return true
        end
        local v, err = run("return K.withPassthrough(CONFIG, ON, RETURN_PROFILE);", {}, {
            CONFIG = js(config),
            ON = on and "true" or "false",
        })
        if not v then
            deps.log("passthrough: " .. tostring(err))
            return nil, err
        end
        if v.error then
            deps.log("passthrough: " .. tostring(v.error))
            return nil, v.error
        end
        if on then
            if type(v.returnProfile) == "string" and v.returnProfile ~= "" then
                deps.set(M.RETURN_PROFILE_KEY, v.returnProfile)
            end
            if type(v.text) == "string" then
                if not save(v.text) then
                    return nil, "couldn't save karabiner.json"
                end
                last = nil
            end
            return true
        end
        if type(v.text) == "string" then
            if not save(v.text) then
                return nil, "couldn't save karabiner.json"
            end
            last = nil
        end
        if deps.get(M.RETURN_PROFILE_KEY) ~= nil then
            deps.set(M.RETURN_PROFILE_KEY, nil)
        end
        return true
    end

    -- tide doctor's lines: what's wrong, and conf's rules that are off.
    function self.doctor()
        local lines = {}
        local s = self.state
        if s.problem ~= "" then
            lines[#lines + 1] = s.problem
        end
        local off = {}
        for _, r in ipairs(s.rules) do
            if M.CONF_FILES[r.file] and not r.on then
                off[#off + 1] = r.label
            end
        end
        if #off > 0 then
            lines[#lines + 1] = "conf's Karabiner rules that are off: " .. table.concat(off, "; ")
                .. ". Turn them on under Keyboard in tide's settings."
        end
        return lines
    end

    return self
end

return M
