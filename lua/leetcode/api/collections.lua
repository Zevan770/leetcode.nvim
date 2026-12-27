local utils = require("leetcode.api.utils")
local queries = require("leetcode.api.queries")

---@class lc.api.collections
local Collections = {}

local PAGE_SIZE = 100

---@param res any
---@param field string
---@return lc.err
local function graphql_err(res, field)
    local msg = "failed to fetch " .. field

    if type(res) == "table" and type(res.errors) == "table" then
        local messages = {}
        for _, e in ipairs(res.errors) do
            if e.message then
                table.insert(messages, e.message)
            end
        end
        if not vim.tbl_isempty(messages) then
            msg = table.concat(messages, "\n")
        end
    end

    return { msg = msg }
end

---@param cb fun(plans: { slug: string, name: string, finished: integer, total: integer }[]|nil, err: lc.err?)
function Collections.joined_studyplans(cb)
    local results = {}

    local function load(offset)
        utils.query(queries.studyplan_user_progresses, {
            progressType = "ON_GOING",
            offset = offset,
            limit = PAGE_SIZE,
        }, {
            callback = function(res, err)
                if err then
                    return cb(nil, err)
                end

                local data = type(res) == "table"
                    and type(res.data) == "table"
                    and res.data.studyPlanV2UserProgresses
                if type(data) ~= "table" then
                    return cb(nil, graphql_err(res, "study plans"))
                end

                local progresses = data.planUserProgresses or {}
                for _, p in ipairs(progresses) do
                    local plan = p.plan
                    if plan and plan.slug then
                        table.insert(results, {
                            slug = plan.slug,
                            name = plan.name or plan.slug,
                            finished = p.finishedQuestionNum or 0,
                            total = plan.questionNum or 0,
                        })
                    end
                end

                if data.hasMore and #progresses > 0 then
                    load(offset + #progresses)
                else
                    cb(results)
                end
            end,
        })
    end

    load(0)
end

---@param slug string
---@param cb fun(data: { slug: string, name: string, total: integer, groups: table[] }|nil, err: lc.err?)
function Collections.studyplan_detail(slug, cb)
    utils.query(queries.studyplan_detail, {
        planSlug = slug,
    }, {
        callback = function(res, err)
            if err then
                return cb(nil, err)
            end

            local data = type(res) == "table"
                and type(res.data) == "table"
                and res.data.studyPlanV2Detail
            if type(data) ~= "table" then
                return cb(nil, graphql_err(res, "study plan detail"))
            end

            local groups = {}
            for _, group in ipairs(data.planSubGroups or {}) do
                local questions = {}
                for _, q in ipairs(group.questions or {}) do
                    if q.titleSlug then
                        table.insert(questions, q.titleSlug)
                    end
                end

                table.insert(groups, {
                    name = group.name or "",
                    slug = group.slug or "",
                    questions = questions,
                })
            end

            cb({
                slug = slug,
                name = data.name or slug,
                total = data.questionNum or 0,
                groups = groups,
            })
        end,
    })
end

---@param slug string
---@param cb fun(data: { slug: string, questions: string[] }|nil, err: lc.err?)
function Collections.problem_list(slug, cb)
    local questions = {}
    local seen = {}
    local total = nil

    local function load(skip)
        utils.query(queries.problem_list, {
            favoriteSlug = slug,
            limit = PAGE_SIZE,
            skip = skip,
            sortBy = {
                sortField = "CUSTOM",
                sortOrder = "ASCENDING",
            },
        }, {
            callback = function(res, err)
                if err then
                    return cb(nil, err)
                end

                local data = type(res) == "table"
                    and type(res.data) == "table"
                    and res.data.favoriteQuestionList
                if type(data) ~= "table" then
                    return cb(nil, graphql_err(res, "problem list"))
                end

                if total == nil then
                    total = data.totalLength or 0
                end

                local page = data.questions or {}
                for _, q in ipairs(page) do
                    if q.titleSlug and not seen[q.titleSlug] then
                        seen[q.titleSlug] = true
                        table.insert(questions, q.titleSlug)
                    end
                end

                local next_skip = skip + #page
                local can_continue = data.hasMore
                    and #page > 0
                    and next_skip > skip
                    and (total == 0 or next_skip < total)

                if can_continue then
                    load(next_skip)
                else
                    cb({
                        slug = slug,
                        questions = questions,
                    })
                end
            end,
        })
    end

    load(0)
end

return Collections
