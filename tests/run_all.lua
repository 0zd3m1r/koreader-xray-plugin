#!/usr/bin/env lua

local tests = {
    "tests/unit_nearby_context.lua",
    "tests/smoke_ai_stability.lua",
}

for _, test_file in ipairs(tests) do
    local ok, err = pcall(function()
        dofile(test_file)
    end)
    if not ok then
        io.stderr:write(test_file .. ": failed\n" .. tostring(err) .. "\n")
        os.exit(1)
    end
end

print("all tests: ok")
