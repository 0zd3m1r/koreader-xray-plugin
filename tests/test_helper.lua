local Helper = {}

package.path = "../xray.koplugin/?.lua;xray.koplugin/?.lua;tests/?.lua;" .. package.path

package.loaded.logger = package.loaded.logger or {
    info = function() end,
    warn = function() end,
    error = function() end,
}
package.loaded.socket = package.loaded.socket or {
    sleep = function() end,
    gettime = function() return os.time() end,
}
package.loaded["socket.http"] = package.loaded["socket.http"] or {}
package.loaded["ssl.https"] = package.loaded["ssl.https"] or {}
package.loaded.ssl = package.loaded.ssl or {}
package.loaded.ltn12 = package.loaded.ltn12 or {}
package.loaded.datastorage = package.loaded.datastorage or {
    getSettingsDir = function() return "/tmp/xray-test-settings" end,
}
package.loaded["libs/libkoreader-lfs"] = package.loaded["libs/libkoreader-lfs"] or {
    mkdir = function() return true end,
    attributes = function() return nil end,
}
package.loaded.docsettings = package.loaded.docsettings or {
    getSidecarDir = function() return "/tmp/xray-test-sidecar" end,
}
package.loaded.gettext = package.loaded.gettext or function(text) return text end
package.loaded["ui/uimanager"] = package.loaded["ui/uimanager"] or {
    show = function() end,
    close = function() end,
    scheduleIn = function(_, delay_or_callback, maybe_callback)
        local callback = maybe_callback or delay_or_callback
        callback()
    end,
}
package.loaded["ui/widget/infomessage"] = package.loaded["ui/widget/infomessage"] or {
    new = function(_, o) return o end,
}
package.loaded["ui/widget/menu"] = package.loaded["ui/widget/menu"] or {
    new = function(_, o) return o end,
}
package.loaded["ui/widget/buttondialog"] = package.loaded["ui/widget/buttondialog"] or {
    new = function(_, o) return o end,
}
package.loaded["ui/widget/textviewer"] = package.loaded["ui/widget/textviewer"] or {
    new = function(_, o) return o end,
}
package.loaded["ui/widget/container/widgetcontainer"] = package.loaded["ui/widget/container/widgetcontainer"] or {
    new = function(_, o)
        o = o or {}
        setmetatable(o, { __index = package.loaded["ui/widget/container/widgetcontainer"] })
        return o
    end,
}
package.loaded.device = package.loaded.device or {
    screen = {
        getWidth = function() return 600 end,
        getHeight = function() return 800 end,
    },
}

function Helper.assert_true(value, message)
    if not value then
        error(message or "assertion failed", 2)
    end
end

function Helper.assert_eq(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

return Helper
