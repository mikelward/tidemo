-- The standing workspaces, home's apps and each workspace's own settings
-- from tide's files (SPEC.md §6.1, §6.2, §15): `standing`, `inApps` and
-- `workspaceSettings` in workspaces.json and workspaces.local.json, checked
-- as tide checks them (tide SPEC.md §6.5, §16). The .local file's of each
-- replaces the shared one's whole. Pure Lua: reading and JSON come from the
-- caller.

local names = require("tide.names")

local M = {}

M.FILE = "workspaces.json"
M.LOCAL_FILE = "workspaces.local.json"
-- tide's longest name, in characters.
M.MAX_NAME = 32

-- Each setting tide reads, by its key in the files.
M.KEYS = { "standing", "inApps", "workspaceSettings" }

-- Whether `v` decoded from a JSON array: keys 1 to n and nothing else.
local function is_list(v)
    if type(v) ~= "table" then
        return false
    end
    local n = 0
    for k in pairs(v) do
        if math.type(k) ~= "integer" or k < 1 then
            return false
        end
        n = n + 1
    end
    return n == #v
end

-- `name` folded for comparing ignoring case, as the workspaces are (wm.lua).
-- As the window manager compares names: spaces collapsed, case ignored, so
-- a list it would refuse as naming one twice is refused here, at load.
local function fold(name)
    local wm = require("tide.wm")
    return wm.fold(wm.clean_name(name) or name)
end

local function quoted(v)
    return string.format("%q", tostring(v))
end

-- What's wrong with `v` as a workspace's name, or nil: said after the name,
-- as tide says it.
local function name_problem(v)
    if not v:find("%S") then
        return ": a workspace needs a name"
    elseif v:find("[\n\r]") then
        return ": a workspace's name is one line"
    elseif names.unsafe(v) then
        return ": a workspace's name can't have quotes, backslashes, @ or control characters"
    elseif (utf8.len(v) or #v) > M.MAX_NAME then
        return string.format(": a workspace's name is at most %d characters", M.MAX_NAME)
    elseif v:match("^%s") or v:match("%s$") then
        return " has space around it"
    end
    return nil
end

local problem

-- Whether `v` decoded from a JSON object. A decoder can't tell `{}` from
-- `[]`, so an empty table is either.
local function is_object(v)
    return type(v) == "table" and (next(v) == nil or not is_list(v))
end

-- Why `value`, read as workspaceSettings (`key`, start()'s
-- `workspace_settings` for one set there), can't be taken, or nil, as tide's
-- workspaceSettingsError says it: an object whose keys are workspaces'
-- names, each once ignoring case, and whose values set only askForName,
-- true or false, and startApps / pinnedApps, lists of text (with no app
-- listed in two workspaces' startApps).
function M.settings_problem(value, key)
    key = key or "workspaceSettings"
    if not is_object(value) then
        return key .. " must be an object, each key a workspace's name"
    end
    local keys = {}
    for k in pairs(value) do
        if type(k) ~= "string" then
            return key .. " must be an object, each key a workspace's name"
        end
        keys[#keys + 1] = k
    end
    -- In one order, so the same file always says the same.
    table.sort(keys)
    local seen = {}
    local seen_start = {}
    for _, name in ipairs(keys) do
        local named = key .. ": " .. quoted(name)
        local why = name_problem(name)
        if why then
            return named .. why
        end
        local f = fold(name)
        if seen[f] then
            return key .. " names " .. quoted(seen[f]) .. " twice"
        end
        seen[f] = name
        local v = value[name]
        if not is_object(v) then
            return named .. " must be an object, with askForName, startApps or pinnedApps"
        end
        for field in pairs(v) do
            if field ~= "askForName" and field ~= "startApps" and field ~= "pinnedApps" then
                return named .. ": " .. tostring(field) .. " isn't a setting (askForName, startApps or pinnedApps)"
            end
        end
        if v.askForName ~= nil and type(v.askForName) ~= "boolean" then
            return named .. ": askForName must be true or false, not "
                .. (type(v.askForName) == "string" and quoted(v.askForName) or tostring(v.askForName))
        end
        if v.startApps ~= nil then
            why = problem(named .. ": startApps", v.startApps)
            if why then
                return why
            end
            for _, app in ipairs(v.startApps) do
                local app_k = M.start_app_key(app)
                if seen_start[app_k] and fold(seen_start[app_k]) ~= f then
                    return named .. ": startApps lists " .. quoted(app) .. ", which is already on " .. quoted(seen_start[app_k])
                end
                seen_start[app_k] = name
            end
        end
        if v.pinnedApps ~= nil then
            why = problem(named .. ": pinnedApps", v.pinnedApps)
            if why then
                return why
            end
        end
    end
    return nil
end

-- Each workspace's settings in effect (tide SPEC.md §6.5): `all`, as a file
-- or start() set them, or, with neither setting any, none, so no workspace
-- asks for a name and nothing is pinned.
function M.settings_of(all)
    if all == nil then
        return {}
    end
    return all
end

-- One workspace's settings, { askForName, startApps, pinnedApps }, as tide's
-- workspaceSetting has them: its entry's, the name matched ignoring case.
-- When `home` and `in_apps` are given and `name` is home with no explicit
-- startApps, startApps falls back to `in_apps` excluding any app claimed by
-- another workspace's startApps.
function M.setting(all, name, home, in_apps)
    local want = name and fold(name)
    local ws_all = M.settings_of(all)
    local found
    for k, v in pairs(ws_all) do
        if want and fold(k) == want then
            found = v
            break
        end
    end
    local start_apps
    if found and found.startApps ~= nil then
        start_apps = found.startApps
    elseif want and home and want == fold(home) and type(in_apps) == "table" then
        local claimed = {}
        local home_fold = fold(home)
        for other, ov in pairs(ws_all) do
            if fold(other) ~= home_fold and type(ov.startApps) == "table" then
                for _, a in ipairs(ov.startApps) do
                    claimed[M.start_app_key(a)] = true
                end
            end
        end
        start_apps = {}
        for _, a in ipairs(in_apps) do
            if not claimed[M.start_app_key(a)] then
                start_apps[#start_apps + 1] = a
            end
        end
    else
        start_apps = {}
    end
    return {
        askForName = found ~= nil and found.askForName == true,
        startApps = start_apps,
        pinnedApps = (found and found.pinnedApps) or {},
    }
end

-- Every workspace that has apps configured to start and open there, in
-- standing order followed by sorted extra workspaceSettings keys:
-- {{ workspace = name, apps = list }, ...}. Home falls back to `in_apps`
-- when its own startApps isn't set.
function M.workspace_start_apps(standing_list, all, in_apps)
    local out, seen = {}, {}
    local home = standing_list and standing_list[1]
    local function add(ws)
        if not ws or ws == "" then
            return
        end
        local f = fold(ws)
        if seen[f] then
            return
        end
        seen[f] = true
        local apps = M.setting(all, ws, home, in_apps).startApps
        if #apps > 0 then
            out[#out + 1] = { workspace = ws, apps = apps }
        end
    end
    for _, ws in ipairs(standing_list or {}) do
        add(ws)
    end
    local extra = {}
    for k in pairs(M.settings_of(all)) do
        extra[#extra + 1] = k
    end
    table.sort(extra)
    for _, ws in ipairs(extra) do
        add(ws)
    end
    return out
end

-- `all`, workspaceSettings, as JSON for the settings page: an object even
-- when empty, and each startApps / pinnedApps a list, which an encoder can't
-- tell from an empty object. `quote` makes a JSON string (mute.quote).
function M.encode_settings(all, quote)
    local keys = {}
    for k in pairs(all) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do
        local v, fields = all[k], {}
        if v.askForName ~= nil then
            fields[#fields + 1] = '"askForName": ' .. tostring(v.askForName == true)
        end
        if v.startApps ~= nil then
            local apps = {}
            for i, a in ipairs(v.startApps) do
                apps[i] = quote(a)
            end
            fields[#fields + 1] = '"startApps": [' .. table.concat(apps, ", ") .. "]"
        end
        if v.pinnedApps ~= nil then
            local apps = {}
            for i, a in ipairs(v.pinnedApps) do
                apps[i] = quote(a)
            end
            fields[#fields + 1] = '"pinnedApps": [' .. table.concat(apps, ", ") .. "]"
        end
        out[#out + 1] = quote(k) .. ": {" .. table.concat(fields, ", ") .. "}"
    end
    return "{" .. table.concat(out, ", ") .. "}"
end

-- `all`, workspaceSettings, with workspace `from`'s entry moved to `to`
-- (matching ignoring case). Returns `all` unchanged when nil or absent.
function M.rename_settings(all, from, to)
    if all == nil then
        return nil
    end
    local want = fold(from)
    local old_key
    for k in pairs(all) do
        if fold(k) == want then
            old_key = k
            break
        end
    end
    if not old_key or old_key == to then
        return all
    end
    local target_fold = fold(to)
    local out = {}
    for k, v in pairs(all) do
        if k == old_key then
            out[to] = v
        elseif fold(k) ~= target_fold then
            out[k] = v
        end
    end
    return out
end

local STANDING_PLACEHOLDER = "__tide_standing__"
local SETTINGS_PLACEHOLDER = "__tide_ws_settings__"

-- Rename workspace `from` to `to` in workspaces.local.json: updates
-- `standing` when `from` is a standing workspace, migrates any
-- `workspaceSettings` entry (for standing or ad-hoc workspaces), and keeps
-- every other key in the file. Returns true if written, false if neither
-- `standing` nor `workspaceSettings` changed, or nil and an error.
function M.rename(dir, base, from, to, read, decode, encode, write)
    local mute = require("tide.mute")
    local loaded, errs = M.load(dir, read, decode)
    if not loaded then
        return nil, table.concat(errs, "; ")
    end
    local list = loaded.standing or (base and base.standing) or {}
    local idx
    local want = fold(from)
    for i, n in ipairs(list) do
        if fold(n) == want then
            idx = i
            break
        end
    end
    local write_standing = idx ~= nil and list[idx] ~= to
    local effective_ws = loaded.workspaceSettings or (base and base.workspaceSettings)
    local moved_ws = M.rename_settings(effective_ws, from, to)
    local write_ws = moved_ws ~= effective_ws
    if not write_standing and not write_ws then
        return false
    end
    local next_list
    if write_standing then
        next_list = {}
        for i, n in ipairs(list) do
            next_list[i] = i == idx and to or n
        end
        local why = problem("standing", next_list)
        if why then
            return nil, why
        end
    end
    if write_ws then
        local why = M.settings_problem(moved_ws)
        if why then
            return nil, why
        end
    end
    local path = dir .. "/" .. M.LOCAL_FILE
    local obj = {}
    local text = read(path)
    if text then
        obj = decode(text)
        if not is_object(obj) then
            return nil, M.LOCAL_FILE .. ": not a JSON object"
        end
    end
    local slots = {}
    local function reserve(key, token, encoded)
        obj[key] = token
        slots[#slots + 1] = { token = '"' .. token .. '"', encoded = encoded }
    end
    if write_standing then
        reserve("standing", STANDING_PLACEHOLDER, mute.encode_list(next_list))
    end
    if write_ws then
        reserve("workspaceSettings", SETTINGS_PLACEHOLDER, M.encode_settings(moved_ws, mute.quote))
    elseif is_object(obj.workspaceSettings) and not M.settings_problem(obj.workspaceSettings) then
        reserve("workspaceSettings", SETTINGS_PLACEHOLDER, M.encode_settings(obj.workspaceSettings, mute.quote))
    end
    for _, key in ipairs({ "standing", "muted", "inApps", "namePatterns" }) do
        if (key ~= "standing" or not write_standing) and type(obj[key]) == "table" and mute.is_list(obj[key]) then
            local all_strings = true
            for _, v in ipairs(obj[key]) do
                if type(v) ~= "string" then
                    all_strings = false
                    break
                end
            end
            if all_strings then
                reserve(key, "__tide_" .. key .. "__", mute.encode_list(obj[key]))
            end
        end
    end
    local json = encode(obj)
    if not json then
        return nil, "couldn't write " .. M.LOCAL_FILE .. ": the JSON encoder failed"
    end
    for _, slot in ipairs(slots) do
        local at = json:find(slot.token, 1, true)
        if not at then
            return nil, "couldn't write " .. M.LOCAL_FILE .. ": the JSON encoder failed"
        end
        json = json:sub(1, at - 1) .. slot.encoded .. json:sub(at + #slot.token)
    end
    local ok, werr = write(path, json .. (json:sub(-1) == "\n" and "" or "\n"))
    if not ok then
        return nil, "couldn't write " .. path .. ": " .. tostring(werr)
    end
    return true
end

-- Why `list`, read as `key`, can't be taken, or nil.
function problem(key, list)
    if key == "workspaceSettings" then
        return M.settings_problem(list)
    end
    if not is_list(list) then
        return key .. " must be a list"
    end
    for i, v in ipairs(list) do
        if type(v) ~= "string" or not v:find("%S") then
            return string.format("%s must list text, not %s at %d", key, type(v) == "string" and quoted(v) or tostring(v), i)
        end
    end
    if key ~= "standing" then
        return nil
    end
    if #list == 0 then
        return "standing must name at least one workspace, the first being home"
    end
    local seen = {}
    for _, v in ipairs(list) do
        local why = name_problem(v)
        if why then
            return "standing: " .. quoted(v) .. why
        end
        local f = fold(v)
        if seen[f] then
            return "standing names " .. quoted(v) .. " twice"
        end
        seen[f] = true
    end
    return nil
end

-- The settings tide's files set: { standing = list or nil, inApps = list or
-- nil, workspaceSettings = table or nil, from = { key = file } }, each the
-- .local file's if it sets it, else
-- the shared one's. A key neither sets is nil, for the caller's fallback.
-- Returns nil and the errors, each naming the file and the setting, for a
-- file that can't be read as settings or a list that isn't one tide would
-- take. `read(path)` gives a file's text or nil; `decode(text)` a table or
-- nil.
function M.load(dir, read, decode)
    local out, errors = { from = {} }, {}
    for _, name in ipairs({ M.LOCAL_FILE, M.FILE }) do
        local text = read(dir .. "/" .. name)
        if text then
            local v = decode(text)
            if type(v) ~= "table" or (next(v) ~= nil and is_list(v)) then
                errors[#errors + 1] = name .. ": not a JSON object"
            else
                for _, key in ipairs(M.KEYS) do
                    -- Each file is checked whole, as tide checks it, even
                    -- where the .local file's list takes the place of its.
                    if v[key] ~= nil then
                        local why = problem(key, v[key])
                        if why then
                            errors[#errors + 1] = name .. ": " .. why
                        elseif out[key] == nil then
                            out[key] = v[key]
                            out.from[key] = name
                        end
                    end
                end
            end
        end
    end
    if #errors > 0 then
        return nil, errors
    end
    return out, {}
end

-- An app's name as home's apps compare it: ignoring case, and with spaces,
-- hyphens and underscores alike, so tide's `google-calendar` names the Mac's
-- Google Calendar app too.
function M.app_key(name)
    local s = fold(tostring(name or "")):gsub("[%s_%-]+", "-")
    return (s:gsub("^%-", ""):gsub("%-$", ""))
end

-- Whether an `inApps` entry is a web address, which tide starts as a Chrome
-- --app window and tide can't tell from a browser's (SPEC.md §6.2).
function M.is_url(entry)
    return tostring(entry or ""):match("^[Hh][Tt][Tt][Pp][Ss]?://") ~= nil
end

-- Normalized ownership key for a startApps / inApps entry: web addresses by
-- lowercase host, app IDs/names with any `.desktop` suffix stripped and case,
-- spaces, hyphens and underscores folded (app_key).
function M.start_app_key(entry)
    local s = tostring(entry or ""):match("^%s*(.-)%s*$")
    local authority = s:match("^[Hh][Tt][Tt][Pp][Ss]?://([^/?#%s]+)")
    if authority then
        local host = authority:gsub("^.*@", ""):gsub(":%d+$", "")
        if host ~= "" then
            return host:lower()
        end
    end
    local stripped = s:gsub("%.[Dd][Ee][Ss][Kk][Tt][Oo][Pp]$", "")
    local k = M.app_key(stripped)
    return k ~= "" and k or s:lower()
end

-- The names an `inApps` entry may have as a Mac app's bundle, to look for at
-- login: as written, and with hyphens as spaces. None for a web address.
function M.app_candidates(entry)
    entry = tostring(entry or ""):match("^%s*(.-)%s*$")
    if entry == "" or M.is_url(entry) or entry:find("/") then
        return {}
    end
    local out = { entry }
    local spaced = entry:gsub("[_%-]+", " ")
    if spaced ~= entry then
        out[2] = spaced
    end
    return out
end

-- Where a Mac app's bundle may be, for `home` the home folder: the
-- system's and your Applications folders, and Chrome's installed web apps'.
function M.app_folders(home)
    return {
        "/Applications",
        "/System/Applications",
        home .. "/Applications",
        home .. "/Applications/Chrome Apps.localized",
    }
end

-- Each path an `inApps` entry's app may be at, in the order to try them.
function M.app_paths(entry, home)
    local out = {}
    for _, name in ipairs(M.app_candidates(entry)) do
        for _, dir in ipairs(M.app_folders(home)) do
            out[#out + 1] = dir .. "/" .. name .. ".app"
        end
    end
    return out
end

return M
