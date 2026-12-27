local api = require("leetcode.api.collections")
local config = require("leetcode.config")
local log = require("leetcode.logger")

---@class lc.Collection
---@field key string
---@field kind "studyplan"|"problem_list"
---@field slug string
---@field name string
---@field questions string[]
---@field groups? lc.Collection.Group[]
---@field progress? { finished: integer, total: integer }

---@class lc.Collection.Group
---@field name string
---@field slug string
---@field questions string[]

---@class lc.Collection.Summary
---@field key string
---@field kind "studyplan"|"problem_list"
---@field slug string
---@field name string
---@field progress? { finished: integer, total: integer }

---@class lc.Collection.Plan
---@field slug string
---@field name string
---@field finished integer
---@field total integer

---@class lc.Collection.CacheEntry
---@field kind "studyplan"|"problem_list"
---@field slug string
---@field name string
---@field questions string[]
---@field groups? lc.Collection.Group[]
---@field updated_at integer

---@class lc.Collection.Cache
---@field schema integer
---@field version string
---@field updated_at integer
---@field collections table<string, lc.Collection.CacheEntry>
---@field joined? { username: string, updated_at: integer, plans: lc.Collection.Plan[] }

---@class lc.Collection
local C = {}

local CACHE_SCHEMA = 1

local memory = {
    cache = nil, ---@type lc.Collection.Cache?
    current = nil, ---@type lc.Collection?
    joined = nil, ---@type lc.Collection.Plan[]?
    joined_loaded_for = nil, ---@type string?
    joined_callbacks = nil, ---@type function[]?
    fetching = {}, ---@type table<string, function[]>
    parsed_lists = nil, ---@type { name: string, slug: string }[]?
}

---@param kind "studyplan"|"problem_list"
---@param slug string
---@return string
local function make_key(kind, slug)
    return kind .. ":" .. slug
end

---@return string
local function current_username()
    return (config.auth and config.auth.name) or ""
end

---@return string
local function cache_filename()
    return ("collections%s"):format(config.is_cn and "_cn" or "")
end

---@return Path?
local function cache_file()
    if not config.storage or not config.storage.cache then
        return nil
    end
    return config.storage.cache:joinpath(cache_filename())
end

---@return lc.Collection.Cache
local function get_cache()
    if memory.cache then
        return memory.cache
    end

    memory.cache = {
        schema = CACHE_SCHEMA,
        version = config.version,
        updated_at = os.time(),
        collections = {},
    }

    local file = cache_file()
    if file and file:exists() then
        local ok, contents = pcall(file.read, file)
        if ok and type(contents) == "string" then
            local decoded_ok, parsed = pcall(vim.json.decode, contents)
            if
                decoded_ok
                and type(parsed) == "table"
                and parsed.schema == CACHE_SCHEMA
                and parsed.version == config.version
            then
                memory.cache = {
                    schema = CACHE_SCHEMA,
                    version = config.version,
                    updated_at = parsed.updated_at or memory.cache.updated_at,
                    collections = type(parsed.collections) == "table" and parsed.collections or {},
                    joined = type(parsed.joined) == "table" and parsed.joined or nil,
                }
            end
        end
    end

    return memory.cache ---@cast memory.cache lc.Collection.Cache
end

local function write_cache()
    local data = get_cache()
    data.updated_at = os.time()

    local file = cache_file()
    if not file then
        return
    end

    pcall(function()
        file:write(vim.json.encode(data), "w")
    end)
end

---@param updated_at integer?
---@return boolean
local function is_expired(updated_at)
    local ttl = (config.user.cache and config.user.cache.update_interval) or 0
    return not updated_at or (os.time() - updated_at) > ttl
end

---@param text string
---@return string?
local function slug_from_url(text)
    return text:match("/problem%-list/([^/?#]+)")
end

---@param value string
---@return string?
local function slug_from_value(value)
    value = vim.trim(value)
    if value == "" then
        return nil
    end

    if value:match("^https?://") or value:match("^/") then
        return slug_from_url(value)
    end

    return value
end

---@param list (string|lc.ProblemList)[]
---@return { name: string, slug: string }[]
function C.parse_problem_lists(list)
    local result = {}
    local seen = {}

    for _, entry in ipairs(list or {}) do
        local name, slug
        if type(entry) == "string" then
            slug = slug_from_value(entry)
            name = slug
        elseif type(entry) == "table" then
            if type(entry.slug) == "string" then
                slug = slug_from_value(entry.slug)
            end
            if not slug and type(entry.url) == "string" then
                slug = slug_from_value(entry.url)
            end
            name = entry.name
        end

        if type(slug) == "string" and slug ~= "" and not slug:match("%s") then
            if not seen[slug] then
                seen[slug] = true
                table.insert(result, {
                    name = (type(name) == "string" and name ~= "") and name or slug,
                    slug = slug,
                })
            end
        else
            log.warn("Invalid problem list entry: " .. vim.inspect(entry))
        end
    end

    return result
end

---@return { name: string, slug: string }[]
function C.problem_lists()
    if not memory.parsed_lists then
        memory.parsed_lists = C.parse_problem_lists(config.user.problem_lists or {})
    end
    return memory.parsed_lists
end

---@return lc.Collection.Plan[]
function C.cached_joined()
    local username = current_username()

    if memory.joined_loaded_for ~= username then
        memory.joined_loaded_for = username
        local data = get_cache()
        local joined = data.joined
        if
            username ~= ""
            and type(joined) == "table"
            and joined.username == username
            and type(joined.plans) == "table"
        then
            memory.joined = joined.plans
        else
            memory.joined = {}
        end
    end

    return memory.joined or {}
end

---@param slug string
---@param fallback? { finished: integer, total: integer }
---@return { finished: integer, total: integer }?
local function progress_for(slug, fallback)
    for _, plan in ipairs(C.cached_joined()) do
        if plan.slug == slug then
            return {
                finished = plan.finished or 0,
                total = plan.total or 0,
            }
        end
    end
    return fallback
end

---@param joined lc.Collection.Plan[]
---@return lc.Collection.Summary[]
function C.dashboard_items()
    local items = {}

    for _, plan in ipairs(C.cached_joined()) do
        table.insert(items, {
            key = make_key("studyplan", plan.slug),
            kind = "studyplan",
            slug = plan.slug,
            name = plan.name or plan.slug,
            progress = {
                finished = plan.finished or 0,
                total = plan.total or 0,
            },
        })
    end

    for _, spec in ipairs(C.problem_lists()) do
        table.insert(items, {
            key = make_key("problem_list", spec.slug),
            kind = "problem_list",
            slug = spec.slug,
            name = spec.name,
        })
    end

    return items
end

---@param cb? fun(plans: lc.Collection.Plan[]|nil, err: lc.err?)
function C.refresh_joined(cb)
    cb = cb or function() end

    if not (config.auth and config.auth.is_signed_in) then
        return cb({})
    end

    if memory.joined_callbacks then
        table.insert(memory.joined_callbacks, cb)
        return
    end

    memory.joined_callbacks = { cb }

    api.joined_studyplans(function(plans, err)
        local callbacks = memory.joined_callbacks or {}
        memory.joined_callbacks = nil

        if err then
            for _, fn in ipairs(callbacks) do
                fn(nil, err)
            end
            return
        end

        local username = current_username()
        memory.joined = plans or {}
        memory.joined_loaded_for = username

        local data = get_cache()
        data.joined = {
            username = username,
            updated_at = os.time(),
            plans = memory.joined,
        }
        write_cache()

        for _, fn in ipairs(callbacks) do
            fn(memory.joined)
        end
    end)
end

---@param item lc.Collection.Summary
---@param entry lc.Collection.CacheEntry
---@return lc.Collection
local function collection_from_entry(item, entry)
    local name = entry.name or item.name or item.slug
    if item.kind == "problem_list" then
        name = item.name or entry.name or item.slug
    end

    local progress = nil
    if item.kind == "studyplan" then
        progress = progress_for(item.slug, item.progress)
    end

    return {
        key = make_key(item.kind, item.slug),
        kind = item.kind,
        slug = item.slug,
        name = name,
        questions = entry.questions,
        groups = entry.groups,
        progress = progress,
    }
end

---@param groups lc.Collection.Group[]
---@return string[]
local function flatten_groups(groups)
    local questions = {}
    local seen = {}

    for _, group in ipairs(groups) do
        for _, slug in ipairs(group.questions or {}) do
            if not seen[slug] then
                seen[slug] = true
                table.insert(questions, slug)
            end
        end
    end

    return questions
end

---@param item lc.Collection.Summary
---@param cb fun(collection: lc.Collection|nil, err: lc.err?)
---@param cached? lc.Collection
local function fetch_detail(item, cb, cached)
    local key = make_key(item.kind, item.slug)

    if memory.fetching[key] then
        table.insert(memory.fetching[key], cb)
        return
    end
    memory.fetching[key] = { cb }

    local function finish(collection, err)
        local callbacks = memory.fetching[key] or {}
        memory.fetching[key] = nil

        if err and cached then
            log.debug(err)
        end

        for _, fn in ipairs(callbacks) do
            fn(collection, err)
        end
    end

    local function save(entry)
        local data = get_cache()
        data.collections[key] = entry
        write_cache()
    end

    if item.kind == "studyplan" then
        api.studyplan_detail(item.slug, function(data, err)
            if err then
                return finish(nil, err)
            end

            local groups = data.groups or {}
            local questions = flatten_groups(groups)
            if #questions == 0 then
                return finish(nil, {
                    msg = ("Study plan `%s` is empty or does not exist"):format(item.slug),
                })
            end

            local entry = {
                kind = "studyplan",
                slug = item.slug,
                name = data.name or item.name or item.slug,
                questions = questions,
                groups = groups,
                updated_at = os.time(),
            }
            save(entry)

            local collection = {
                key = key,
                kind = "studyplan",
                slug = item.slug,
                name = entry.name,
                questions = questions,
                groups = groups,
                progress = progress_for(
                    item.slug,
                    item.progress or { finished = 0, total = data.total or #questions }
                ),
            }
            finish(collection)
        end)
    elseif item.kind == "problem_list" then
        api.problem_list(item.slug, function(data, err)
            if err then
                return finish(nil, err)
            end

            local questions = data.questions or {}
            if #questions == 0 then
                return finish(nil, {
                    msg = ("Problem list `%s` is empty or does not exist"):format(item.slug),
                })
            end

            local name = item.name or item.slug
            local entry = {
                kind = "problem_list",
                slug = item.slug,
                name = name,
                questions = questions,
                updated_at = os.time(),
            }
            save(entry)

            local collection = {
                key = key,
                kind = "problem_list",
                slug = item.slug,
                name = name,
                questions = questions,
            }
            finish(collection)
        end)
    else
        finish(nil, { msg = ("Unknown collection kind: `%s`"):format(tostring(item.kind)) })
    end
end

---@param item lc.Collection.Summary
---@param cb fun(collection: lc.Collection|nil, err: lc.err?)
function C.load_detail(item, cb)
    if type(item) ~= "table" or not item.kind or not item.slug then
        return cb(nil, { msg = "Invalid collection" })
    end

    local key = make_key(item.kind, item.slug)
    local data = get_cache()
    local entry = data.collections[key]

    if type(entry) == "table" and type(entry.questions) == "table" and #entry.questions > 0 then
        local collection = collection_from_entry(item, entry)
        if is_expired(entry.updated_at) then
            fetch_detail(item, function() end, collection)
        end
        return cb(collection)
    end

    fetch_detail(item, cb)
end

---@return lc.Collection?
function C.current()
    return memory.current
end

---@param collection lc.Collection
function C.set_current(collection)
    memory.current = collection
end

---@param collection lc.Collection
---@return string
function C.title(collection)
    if collection.kind == "studyplan" and collection.progress then
        local total = collection.progress.total or 0
        if total > 0 then
            return ("%s (%d/%d)"):format(collection.name, collection.progress.finished or 0, total)
        end
    end
    return collection.name
end

---@param collection lc.Collection
---@param title_slug string
---@param delta integer
---@return string?, string?
function C.adjacent(collection, title_slug, delta)
    if type(collection) ~= "table" or type(collection.questions) ~= "table" then
        return nil, "No current study plan"
    end

    local index
    for i, slug in ipairs(collection.questions) do
        if slug == title_slug then
            index = i
            break
        end
    end

    if not index then
        return nil,
            ("Current question is not part of `%s`"):format(collection.name or collection.slug)
    end

    local target = index + delta
    if target < 1 then
        return nil,
            ("Already at the first question in `%s`"):format(collection.name or collection.slug)
    end
    if target > #collection.questions then
        return nil,
            ("Already at the last question in `%s`"):format(collection.name or collection.slug)
    end

    return collection.questions[target]
end

function C.invalidate()
    local file = cache_file()
    if file and file:exists() then
        pcall(os.remove, file:absolute())
    end
    memory.cache = nil
    memory.joined = nil
    memory.joined_loaded_for = nil
    memory.parsed_lists = nil
end

return C
