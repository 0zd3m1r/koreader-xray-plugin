#!/usr/bin/env lua

package.path = "tests/?.lua;" .. package.path

local helper = require("test_helper")
local assert_true = helper.assert_true
local assert_eq = helper.assert_eq

local TextAnalyzer = require("textanalyzer")
local JobManager = require("jobmanager")

local function makeLargeBookData(character_count)
    local characters = {}
    for i = 1, character_count do
        table.insert(characters, {
            name = "Character " .. tostring(i),
            role = string.rep("role ", 80),
            description = string.rep("description ", 300),
        })
    end
    return {
        summary = string.rep("summary ", 1000),
        characters = characters,
        locations = {
            { name = string.rep("Place ", 80) },
        },
        themes = {
            string.rep("theme ", 80),
        },
    }
end

local plugin = dofile("xray.koplugin/main.lua")
plugin.loc = { t = function(_, key) return key end }
plugin.book_data = makeLargeBookData(120)
plugin.ai_helper = {
    settings = { context_char_limit = 777 },
    default_provider = "chatgpt",
    providers = {
        chatgpt = {
            api_key = "key",
            name = "Local API",
            model = "model",
            type = "openai_compatible",
        },
    },
}

local document_accesses = 0
plugin.ui = {
    document = {
        file = "/books/current.epub",
        getProps = function()
            return { title = "Current Book", authors = {"Author One"} }
        end,
        getPageText = function()
            document_accesses = document_accesses + 1
            error("menu entry must not extract text synchronously")
        end,
        getTextFromPositions = function()
            document_accesses = document_accesses + 1
            error("menu entry must not extract text synchronously")
        end,
        getFullText = function()
            document_accesses = document_accesses + 1
            error("menu entry must not extract full text")
        end,
    },
}
plugin.cache_manager = {
    loadCache = function()
        error("existing in-memory cache should avoid a menu-time cache reload")
    end,
}

local started_params
plugin.getJobManager = function()
    return {
        start = function(_, _, params)
            started_params = params
            return true
        end,
    }
end

local ok, err = pcall(function()
    plugin:enrichFromNearbyContext()
end)
assert_true(ok, "nearby-context menu entry should only enqueue work: " .. tostring(err))
assert_eq(document_accesses, 0, "nearby-context menu entry should not read document text")
assert_eq(started_params.analysis_mode, "nearby_context", "nearby-context menu entry should enqueue nearby mode")
assert_eq(started_params.context_char_limit, 777, "nearby-context menu entry should pass configured context length")
assert_true(started_params.existing_data == plugin.book_data, "menu entry should pass current cache without copying at callback time")

local analyzer = TextAnalyzer:new()
local page_calls = {}
local nearby_text, stats = analyzer:getNearbyContext({
    paging = { getCurrentPage = function() return 50 end },
    document = {
        file = "/books/huge.pdf",
        getPageCount = function() return 1000 end,
        getPageText = function(page)
            table.insert(page_calls, page)
            return string.rep("Alice page " .. tostring(page) .. " ", 5000)
        end,
        getFullText = function()
            error("nearby extraction must not call full text extraction")
        end,
    },
}, 500)
assert_eq(stats.method, "nearby_pages", "nearby extraction should use a bounded page window")
assert_true(#page_calls <= TextAnalyzer.max_nearby_pages, "nearby extraction should cap page calls")
assert_true(#nearby_text <= 506, "nearby extraction should return only the configured context window")

local no_text, no_text_stats = analyzer:getNearbyContext({
    paging = { getCurrentPage = function() return 1 end },
    document = {
        file = "/books/no-visible-text.epub",
        getPageCount = function() return 0 end,
        getPageText = function() return "" end,
        getTextFromPositions = function() return "" end,
        getFullText = function()
            error("nearby extraction must fail fast instead of falling back to full text")
        end,
    },
}, 500)
assert_eq(no_text, "", "nearby extraction should return empty text when bounded sources fail")
assert_eq(no_text_stats.error, "no_text", "nearby extraction should report no_text when bounded sources fail")

local jm = JobManager:new()
local save_count = 0
jm.saveState = function(self)
    save_count = save_count + 1
    assert_true(self.state.existing_data ~= nil, "start should keep compact existing data")
    assert_eq(#self.state.existing_data.characters, 40, "state should cap existing characters")
    assert_true(#self.state.existing_data.summary <= 1200, "state should trim existing summary")
    assert_true(#self.state.existing_data.characters[1].description <= 240, "state should trim character descriptions")
    return true
end
jm.processNearbyContext = function() end

local start_ok, start_err = jm:start({
    loc = { t = function(_, key) return key end },
}, {
    book_path = "/books/current.epub",
    title = "Current Book",
    author = "Author One",
    provider_id = "chatgpt",
    provider_name = "Local API",
    model = "model",
    analysis_mode = "nearby_context",
    existing_data = makeLargeBookData(120),
})
assert_true(start_ok, "job start should accept nearby-context params: " .. tostring(start_err))
assert_true(save_count >= 1, "job start should save compact state")

local async_jm = JobManager:new()
async_jm.state = {
    status = "queued",
    stage = "queued",
    book_path = "/books/current.epub",
    title = "Current Book",
    author = "Author One",
    provider_id = "chatgpt",
    provider_name = "Local API",
    model = "model",
    analysis_mode = "nearby_context",
    context_char_limit = 500,
    existing_data = makeLargeBookData(10),
}
local async_save_count = 0
async_jm.saveState = function()
    async_save_count = async_save_count + 1
    return true
end
local simple_job_request
local async_plugin = {
    ui = {
        paging = { getCurrentPage = function() return 2 end },
        document = {
            file = "/books/current.epub",
            getPageCount = function() return 10 end,
            getPageText = function(page) return "Alice appears on page " .. tostring(page) end,
        },
    },
    loc = { t = function(_, key) return key end },
    ai_helper = {
        createPrompt = function()
            return "prompt"
        end,
        getBookData = function()
            error("nearby-context AI must not run synchronously in the UI process")
        end,
    },
    startSimpleAIJob = function(_, kind, book_path, label, started_text, task, on_complete)
        simple_job_request = {
            kind = kind,
            book_path = book_path,
            label = label,
            started_text = started_text,
            task = task,
            on_complete = on_complete,
        }
        return true
    end,
}
local async_ok, async_err = pcall(function()
    async_jm:processNearbyContext(async_plugin)
end)
assert_true(async_ok, "nearby-context processing should enqueue AI asynchronously: " .. tostring(async_err))
assert_true(simple_job_request ~= nil, "nearby-context processing should use startSimpleAIJob")
assert_eq(simple_job_request.kind, "xray_nearby_context", "nearby-context AI job should have a distinct async kind")
assert_true(async_jm.state.nearby_text and #async_jm.state.nearby_text > 0, "nearby-context job should capture bounded text before async AI")
assert_true(async_save_count >= 2, "nearby-context job should checkpoint before async AI")

print("unit_nearby_context: ok")
