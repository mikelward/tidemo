-- Remote desktop keyboard passthrough (SPEC.md §7.2): which focused windows
-- should receive every key as-is — no Karabiner modifier rotation or complex
-- rules, and no tide hotkeys, Home/End, Compose, pinned close guards, or
-- Super+drag. Pure Lua: passthrough_hs.lua watches focus and switches state.

local M = {}

-- Native remote desktop clients, by bundle ID, to the label logged when
-- passthrough turns on (never a window title or hostname).
M.APPS = {
    ["com.microsoft.rdc.macos"] = "Windows App",
    ["com.apple.ScreenSharing"] = "Screen Sharing",
    ["com.realvnc.vncviewer"] = "VNC Viewer",
    ["com.tigervnc.tigervnc"] = "TigerVNC",
    ["com.rustdesk.RustDesk"] = "RustDesk",
    ["com.edovia.screens.mac"] = "Screens",
    ["com.edovia.screens5.mac"] = "Screens",
}

-- Browsers whose window titles can name a web-based remote desktop session.
M.BROWSERS = {
    ["com.google.Chrome"] = true,
    ["com.brave.Browser"] = true,
    ["com.apple.Safari"] = true,
    ["org.mozilla.firefox"] = true,
    ["com.microsoft.edgemac"] = true,
    ["company.thebrowser.Browser"] = true,
    ["com.vivaldi.Vivaldi"] = true,
}

-- Chromium web-app / PWA bundle prefixes: a Chrome Remote Desktop PWA has its
-- own app bundle ID and the same "<host> - Chrome Remote Desktop" window title.
M.PWA_PREFIXES = {
    "com.google.Chrome.app.",
    "com.brave.Browser.app.",
    "com.microsoft.edgemac.app.",
}

-- Web remote desktop sessions, told by their browser window title ending
-- (requiring a non-empty host prefix so the host-list page "Chrome Remote
-- Desktop" keeps normal browser shortcuts).
M.SITES = {
    { name = "Chrome Remote Desktop", suffix = " - Chrome Remote Desktop" },
}

-- Browser-appended window title suffixes stripped before matching M.SITES.
local BROWSER_SUFFIXES = {
    ["org.mozilla.firefox"] = { " — Mozilla Firefox", " - Mozilla Firefox" },
}

-- Whether `bundle` is a browser or Chromium PWA whose title should be checked.
function M.is_browser(bundle)
    if type(bundle) ~= "string" then
        return false
    end
    if M.BROWSERS[bundle] then
        return true
    end
    for _, prefix in ipairs(M.PWA_PREFIXES) do
        if #bundle > #prefix and bundle:sub(1, #prefix) == prefix then
            return true
        end
    end
    return false
end

-- Whether matching `bundle` needs the focused window's title. Native remote
-- desktop apps match by bundle alone, and unrelated apps need neither.
function M.needs_title(bundle)
    return M.is_browser(bundle)
end

-- The remote desktop label for `bundle` and focused window `title`, or nil
-- when normal tide and Karabiner bindings apply.
function M.target(bundle, title)
    if type(bundle) ~= "string" then
        return nil
    end
    if M.APPS[bundle] then
        return M.APPS[bundle]
    end
    if not M.is_browser(bundle) or type(title) ~= "string" then
        return nil
    end
    local clean = title
    for _, suffix in ipairs(BROWSER_SUFFIXES[bundle] or {}) do
        if #clean > #suffix and clean:sub(-#suffix) == suffix then
            clean = clean:sub(1, -#suffix - 1)
            break
        end
    end
    for _, site in ipairs(M.SITES) do
        if #clean > #site.suffix and clean:sub(-#site.suffix) == site.suffix then
            return site.name
        end
    end
    return nil
end

return M
