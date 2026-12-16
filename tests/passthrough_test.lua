-- passthrough.lua: which focused app and window title pass keys through
-- untouched to a remote desktop.

local t = require("t")
local passthrough = require("tide.passthrough")

t.test("Chrome Remote Desktop in any browser matches only an active session", function()
    for _, bundle in ipairs({
        "com.google.Chrome",
        "com.brave.Browser",
        "com.apple.Safari",
        "org.mozilla.firefox",
        "com.microsoft.edgemac",
        "company.thebrowser.Browser",
        "com.vivaldi.Vivaldi",
    }) do
        t.eq(passthrough.needs_title(bundle), true, bundle)
        t.eq(passthrough.target(bundle, "workstation - Chrome Remote Desktop"), "Chrome Remote Desktop", bundle)
        -- The host list page has no "<host> - " prefix and keeps normal browser keys.
        t.eq(passthrough.target(bundle, "Chrome Remote Desktop"), nil, bundle .. " host list")
        t.eq(passthrough.target(bundle, " - Chrome Remote Desktop"), nil, bundle .. " empty host")
        t.eq(passthrough.target(bundle, "Inbox - Gmail"), nil, bundle .. " other tab")
    end
end)

t.test("Firefox's own title suffix is stripped before matching", function()
    t.eq(passthrough.target("org.mozilla.firefox", "box - Chrome Remote Desktop — Mozilla Firefox"),
        "Chrome Remote Desktop")
    t.eq(passthrough.target("org.mozilla.firefox", "box - Chrome Remote Desktop - Mozilla Firefox"),
        "Chrome Remote Desktop")
    t.eq(passthrough.target("org.mozilla.firefox", "Chrome Remote Desktop — Mozilla Firefox"), nil)
end)

t.test("Chrome, Brave and Edge PWAs match by title", function()
    local pwa = "com.google.Chrome.app.inomeogfingihgjfjlpeplalcfajhgai"
    t.eq(passthrough.needs_title(pwa), true)
    t.eq(passthrough.target(pwa, "devbox - Chrome Remote Desktop"), "Chrome Remote Desktop")
    t.eq(passthrough.target(pwa, "Chrome Remote Desktop"), nil)
    t.eq(passthrough.target("com.brave.Browser.app.abcdef", "devbox - Chrome Remote Desktop"), "Chrome Remote Desktop")
    t.eq(passthrough.target("com.microsoft.edgemac.app.abcdef", "devbox - Chrome Remote Desktop"), "Chrome Remote Desktop")
    -- Prefix alone without an app id doesn't match.
    t.eq(passthrough.needs_title("com.google.Chrome.app."), false)
    t.eq(passthrough.target("com.google.Chrome.app.", "devbox - Chrome Remote Desktop"), nil)
end)

t.test("native remote desktop apps match by bundle without reading the title", function()
    for bundle, label in pairs({
        ["com.microsoft.rdc.macos"] = "Windows App",
        ["com.apple.ScreenSharing"] = "Screen Sharing",
        ["com.realvnc.vncviewer"] = "VNC Viewer",
        ["com.tigervnc.tigervnc"] = "TigerVNC",
        ["com.rustdesk.RustDesk"] = "RustDesk",
        ["com.edovia.screens.mac"] = "Screens",
        ["com.edovia.screens5.mac"] = "Screens",
    }) do
        t.eq(passthrough.needs_title(bundle), false, bundle)
        t.eq(passthrough.target(bundle, nil), label, bundle)
    end
end)

t.test("unrelated apps and missing inputs never match", function()
    t.eq(passthrough.needs_title("com.apple.TextEdit"), false)
    t.eq(passthrough.needs_title("net.kovidgoyal.kitty"), false)
    t.eq(passthrough.target("com.apple.TextEdit", "box - Chrome Remote Desktop"), nil)
    t.eq(passthrough.target("net.kovidgoyal.kitty", "box - Chrome Remote Desktop"), nil)
    t.eq(passthrough.target("com.google.Chrome", nil), nil)
    t.eq(passthrough.target(nil, "box - Chrome Remote Desktop"), nil)
    t.eq(passthrough.needs_title(nil), false)
end)

t.done("passthrough")
