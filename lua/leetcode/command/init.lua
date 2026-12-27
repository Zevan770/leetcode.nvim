local log = require("leetcode.logger")
local arguments = require("leetcode.command.arguments")
local config = require("leetcode.config")
local event = require("nui.utils.autocmd").event
local api = vim.api

local t = require("leetcode.translator")

---@class lc.Commands
local cmd = {}

---@param old_name string
---@param new_name string
function cmd.deprecate(old_name, new_name)
    log.warn(("`%s` is deprecated, use `%s` instead."):format(old_name, new_name))
end

function cmd.cache_update()
    require("leetcode.utils").auth_guard()

    require("leetcode.cache").update()
end

---@param options table<string, string[]>
function cmd.problems(options)
    require("leetcode.utils").auth_guard()

    local p = require("leetcode.cache.problemlist").get()
    local picker = require("leetcode.picker")
    picker.question(p, options)
end

---@param cb? function
function cmd.cookie_prompt(cb)
    local cookie = require("leetcode.cache.cookie")

    local popup_options = {
        relative = "editor",
        position = {
            row = "50%",
            col = "50%",
        },
        size = 40,
        border = {
            style = "rounded",
            text = {
                top = (" %s "):format(t("Enter cookie")),
                top_align = "left",
            },
        },
        win_options = {
            winhighlight = "Normal:Normal",
        },
    }

    local NuiInput = require("nui.input")
    local input = NuiInput(popup_options, {
        prompt = " 󰆘 ",
        on_submit = function(value)
            local err = cookie.set(value)

            if not err then
                log.info("Sign-in successful")
                cmd.start_user_session()
            else
                log.error("Sign-in failed: " .. err)
            end

            pcall(cb, not err and true or false)
        end,
    })

    input:mount()

    local keys = config.user.keys
    input:map("n", keys.toggle, function()
        input:unmount()
    end)
    input:on(event.BufLeave, function()
        input:unmount()
    end)
end

function cmd.sign_out()
    cmd.menu()

    log.warn("You're now signed out")
    cmd.delete_cookie()
    cmd.set_menu_page("signin")
end

---Sign out
function cmd.delete_cookie()
    config.auth = {}
    local cookie = require("leetcode.cache.cookie")
    cookie.delete()
end

cmd.q_close_all = function()
    local utils = require("leetcode.utils")
    local qs = utils.question_tabs()

    for _, tabp in ipairs(qs) do
        tabp.question:unmount()
    end
end

function cmd.exit()
    local leetcode = require("leetcode")
    leetcode.stop()
end

cmd.expire = vim.schedule_wrap(function()
    local tabp = api.nvim_get_current_tabpage()
    cmd.menu()

    cmd.cookie_prompt(function(success)
        if success then
            if api.nvim_tabpage_is_valid(tabp) then
                api.nvim_set_current_tabpage(tabp)
            end
            log.info("Successful re-login")
        else
            cmd.sign_out()
        end
    end)
end)

function cmd.qot()
    require("leetcode.utils").auth_guard()

    local problems = require("leetcode.api.problems")
    local Question = require("leetcode-ui.question")

    problems.question_of_today(function(qot, err)
        if err then
            return log.err(err)
        end
        local problemlist = require("leetcode.cache.problemlist")
        Question(problemlist.get_by_title_slug(qot.title_slug)):mount()
    end)
end

function cmd.random_question(opts)
    require("leetcode.utils").auth_guard()

    local problems = require("leetcode.cache.problemlist")
    local question = require("leetcode.api.question")

    if opts and opts.difficulty then
        opts.difficulty = opts.difficulty[1]:upper()
    end
    if opts and opts.status then
        opts.status = ({
            ac = "AC",
            notac = "TRIED",
            todo = "NOT_STARTED",
        })[opts.status[1]]
    end

    local q, err = question.random(opts)
    if err then
        return log.err(err)
    end

    local item = problems.get_by_title_slug(q.title_slug) or {}
    local Question = require("leetcode-ui.question")
    Question(item):mount()
end

function cmd.start_with_cmd()
    local leetcode = require("leetcode")
    if leetcode.start(false) then
        cmd.menu()
    end
end

function cmd.menu()
    local winid, bufnr = _Lc_state.menu.winid, _Lc_state.menu.bufnr
    local ok, tabp = pcall(api.nvim_win_get_tabpage, winid)
    local ui = require("leetcode-ui.utils")

    if ok then
        api.nvim_set_current_tabpage(tabp)
        ui.win_set_buf(winid, bufnr)
    else
        _Lc_state.menu:remount()
    end
end

function cmd.yank()
    local utils = require("leetcode.utils")
    local q = utils.curr_question()
    if not q then
        return
    end

    q:editor_yank_code()
end

---@param page lc-menu.page
function cmd.set_menu_page(page)
    _Lc_state.menu:set_page(page)
end

function cmd.problems_page()
    cmd.set_menu_page("problems")

    require("leetcode.collection").refresh_joined(function(_, err)
        if err then
            log.err(err)
        end

        local menu = _Lc_state.menu
        if menu and menu.page_name == "problems" then
            menu:set_page("problems")
        end
    end)
end

function cmd.open_collection_picker(collection)
    local problemlist = require("leetcode.cache.problemlist")
    local picker = require("leetcode.picker")
    local collection_module = require("leetcode.collection")

    local order = {}
    for i, slug in ipairs(collection.questions or {}) do
        order[slug] = i
    end

    local questions = vim.tbl_filter(function(q)
        return order[q.title_slug] ~= nil
    end, problemlist.get())

    if #questions == 0 then
        return log.warn(("No cached questions found for `%s`"):format(collection.name))
    end

    table.sort(questions, function(a, b)
        return order[a.title_slug] < order[b.title_slug]
    end)

    picker.question(questions, {
        title = collection_module.title(collection),
    })
end

function cmd.open_collection(item)
    require("leetcode.utils").auth_guard()

    local collections = require("leetcode.collection")
    collections.load_detail(item, function(collection, err)
        if err then
            return log.err(err)
        end

        collections.set_current(collection)
        cmd.open_collection_picker(collection)
    end)
end

function cmd.start_user_session() --
    cmd.set_menu_page("menu")
    config.stats.update()
    require("leetcode.collection").refresh_joined(function(_, err)
        if err then
            log.err(err)
        end
    end)
end

function cmd.studyplan()
    require("leetcode.utils").auth_guard()

    local collections = require("leetcode.collection")
    local current = collections.current()
    if current then
        return cmd.open_collection_picker(current)
    end

    local function choose(items)
        if vim.tbl_isempty(items) then
            return log.warn(
                "No study plans or problem lists available. Join a study plan on the website or add a problem list in config."
            )
        end

        local picker = require("leetcode.picker")
        picker.collection(items, function(item)
            if not item then
                return
            end
            cmd.open_collection(item)
        end)
    end

    collections.refresh_joined(function(_, err)
        if err then
            log.err(err)
        end
        choose(collections.dashboard_items())
    end)
end

---@param old_question lc.ui.Question
---@param item lc.cache.Question
local function open_reusing_tab(old_question, item)
    local api = vim.api
    local old_tab = api.nvim_get_current_tabpage()
    local old_num = api.nvim_tabpage_get_number(old_tab)
    local tabs_before = {}
    for _, tab in ipairs(api.nvim_list_tabpages()) do
        tabs_before[tab] = true
    end

    local Question = require("leetcode-ui.question")
    local next_question = Question(item)
    local loaded = next_question:mount()

    local new_tab = api.nvim_get_current_tabpage()
    if not new_tab or new_tab == old_tab then
        return loaded
    end

    if not api.nvim_tabpage_is_valid(old_tab) then
        return loaded
    end

    if not tabs_before[new_tab] then
        local new_num = api.nvim_tabpage_get_number(new_tab)
        local target_num = old_num
        if new_num < target_num then
            target_num = target_num - 1
        end
        if new_num ~= target_num then
            vim.cmd(("tabmove %d"):format(math.max(target_num - 1, 0)))
        end
    end

    if api.nvim_tabpage_is_valid(old_tab) then
        old_question:unmount()
    end

    if api.nvim_tabpage_is_valid(new_tab) then
        api.nvim_set_current_tabpage(new_tab)
    end

    return loaded
end

---@param delta integer
---@param reuse boolean
function cmd.navigate(delta, reuse)
    local utils = require("leetcode.utils")
    utils.auth_guard()

    local collections = require("leetcode.collection")
    local current = collections.current()
    if not current then
        return log.warn("No current study plan. Open one from the menu or run `:Leet studyplan`.")
    end

    local question = utils.curr_question()
    if not question then
        return
    end

    local title_slug = question.cache and question.cache.title_slug
        or (question.q and question.q.title_slug)
    local target_slug, err = collections.adjacent(current, title_slug, delta)
    if err then
        return log.warn(err)
    end

    local problemlist = require("leetcode.cache.problemlist")
    local ok, item = pcall(problemlist.get_by_title_slug, target_slug)
    if not ok or not item then
        return log.warn(("Problem `%s` not found. Try updating cache?"):format(target_slug))
    end

    if item.paid_only and not config.auth.is_premium then
        return log.warn("Question is for premium users only")
    end

    if reuse then
        open_reusing_tab(question, item)
    else
        local Question = require("leetcode-ui.question")
        Question(item):mount()
    end
end

---@param options? table
function cmd.next(options)
    cmd.navigate(1, options and options.reuse == true)
end

---@param options? table
function cmd.prev(options)
    cmd.navigate(-1, options and options.reuse == true)
end

function cmd.question_tabs()
    local picker = require("leetcode.picker")
    picker.tabs()
end

function cmd.change_lang()
    local utils = require("leetcode.utils")
    local q = utils.curr_question()
    if q then
        local picker = require("leetcode.picker")
        picker.language(q)
    end
end

function cmd.desc_toggle()
    local utils = require("leetcode.utils")
    local q = utils.curr_question()
    if q then
        q.description:toggle()
    end
end

function cmd.desc_toggle_stats()
    local utils = require("leetcode.utils")
    local q = utils.curr_question()
    if q then
        q.description:toggle_stats()
    end
end

function cmd.console()
    local utils = require("leetcode.utils")
    local q = utils.curr_question()
    if q then
        q.console:toggle()
    end
end

function cmd.info()
    local utils = require("leetcode.utils")
    local q = utils.curr_question()
    if q then
        q.info:toggle()
    end
end

function cmd.hints()
    -- cmd.deprecate("Leet hints", "Leet info")
    cmd.info()
end

function cmd.q_run()
    local utils = require("leetcode.utils")
    utils.auth_guard()
    local q = utils.curr_question()
    if q then
        q.console:run()
    end
end

function cmd.q_submit()
    local utils = require("leetcode.utils")
    utils.auth_guard()
    local q = utils.curr_question()
    if q then
        q.console:run(true)
    end
end

function cmd.ui_skills()
    if config.is_cn then
        return
    end
    local skills = require("leetcode-ui.popup.skills")
    skills:show()
end

function cmd.ui_languages()
    local languages = require("leetcode-ui.popup.languages")
    languages:show()
end

function cmd.open()
    local utils = require("leetcode.utils")
    utils.auth_guard()
    local q = utils.curr_question()

    if q then
        if vim.ui.open then
            vim.ui.open(q.cache.link)
        else
            local command
            local os_name = vim.loop.os_uname().sysname

            if os_name == "Linux" then
                command = string.format("xdg-open '%s'", q.cache.link)
            elseif os_name == "Darwin" then
                command = string.format("open '%s'", q.cache.link)
            else
                -- Fallback to Windows if uname is not available or does not match Linux/Darwin.
                command = string.format("start \"\" \"%s\"", q.cache.link)
            end

            vim.fn.jobstart(command, { detach = true })
        end
    end
end

function cmd.reset()
    local utils = require("leetcode.utils")
    utils.auth_guard()
    local q = utils.curr_question()
    if not q then
        return
    end

    q:editor_reset_code()
end

function cmd.last_submit()
    local utils = require("leetcode.utils")
    utils.auth_guard()
    local q = utils.curr_question()
    if not q then
        return
    end

    local question_api = require("leetcode.api.question")
    question_api.latest_submission(q.q.id, q.lang, function(res, err) --
        if err then
            if err.status == 404 then
                log.error("You haven't submitted any code!")
            else
                log.err(err)
            end

            return
        end

        if type(res) == "table" and res.code then
            ---@type string
            local lines = res.code
            q:editor_section_replace(lines, "code")
        else
            log.error("Something went wrong")
        end
    end)
end

function cmd.restore()
    local utils = require("leetcode.utils")
    local ui = require("leetcode-ui.utils")
    local q = utils.curr_question()
    if not q then
        return
    end

    if
        (q.winid and api.nvim_win_is_valid(q.winid))
        and (q.bufnr and api.nvim_buf_is_valid(q.bufnr))
    then
        ui.win_set_buf(q.winid, q.bufnr)
    end

    q.description:show()
    local winid, bufnr = q.description.winid, q.description.bufnr

    if
        (winid and api.nvim_win_is_valid(winid)) --
        and (bufnr and api.nvim_buf_is_valid(bufnr))
    then
        ui.win_set_buf(q.winid, q.bufnr)
    end
end

function cmd.inject()
    local utils = require("leetcode.utils")
    local q = utils.curr_question()
    if not q then
        return
    end

    if q.bufnr and api.nvim_buf_is_valid(q.bufnr) then
        local range = q:editor_section_range("code")

        if not range:is_valid_or_log() then
            return
        end

        local lines = table.concat(range.lines, "\n", range.start_i, range.end_i)

        q:editor_reset()
        q:editor_section_replace(lines, "code")
    end
end

function cmd.fold()
    local utils = require("leetcode.utils")
    local q = utils.curr_question()
    if not q then
        return
    end

    q:editor_fold_imports(true)
end

function cmd.get_active_session()
    local sessions = config.sessions.all
    return vim.tbl_filter(function(s)
        return s.is_active
    end, sessions)[1]
end

function cmd.get_session_by_name(name)
    local sessions = config.sessions.all

    name = name:lower()
    if name == config.sessions.default then
        name = ""
    end
    return vim.tbl_filter(function(s)
        return s.name:lower() == name
    end, sessions)[1]
end

function cmd.change_session(opts)
    require("leetcode.utils").auth_guard()

    local name = opts.name[1] or config.sessions.default

    local session = cmd.get_session_by_name(name)
    if not session then
        return log.error("Session not found")
    end

    local stats_api = require("leetcode.api.statistics")
    stats_api.change_session(session.id, function(_, err)
        if err then
            return log.err(err)
        end
        log.info(("Session changed to `%s`"):format(name))
        config.stats.update()
    end)
end

function cmd.create_session(opts)
    require("leetcode.utils").auth_guard()

    local name = opts.name[1]
    if not name then
        return log.error("Session name not provided")
    end

    local stats_api = require("leetcode.api.statistics")
    stats_api.create_session(name, function(_, err)
        if err then
            return log.err(err)
        end
        log.info(("session `%s` created"):format(name))
    end)
end

function cmd.update_sessions()
    require("leetcode.utils").auth_guard()

    config.stats.update_sessions()
end

function cmd.fix()
    require("leetcode.cache.cookie").delete()
    require("leetcode.cache.problemlist").delete()
    vim.cmd("qa!")
end

---@return string[], string[]
function cmd.parse(args)
    local parts = vim.split(vim.trim(args), "%s+")
    if args:sub(-1) == " " then
        parts[#parts + 1] = ""
    end

    local options = {}
    for _, part in ipairs(parts) do
        local opt = part:match("(.-)=.-")
        if opt then
            table.insert(options, opt)
        end
    end

    return parts, options
end

---@param tbl table
local function cmds_keys(tbl)
    return vim.tbl_filter(function(key)
        if type(key) ~= "string" then
            return false
        end
        if key:sub(1, 1) == "_" then
            return false
        end
        if tbl[key]._private then
            return false
        end

        return true
    end, vim.tbl_keys(tbl))
end

---@param _ string
---@param line string
---
---@return string[]
function cmd.complete(_, line)
    local args, options = cmd.parse(line:gsub("Leet%s", ""))
    return cmd.rec_complete(args, options, cmd.commands)
end

---@param args string[]
---@param options string[]
---@param cmds table<string,any>
---
---@return string[]
function cmd.rec_complete(args, options, cmds)
    if not cmds or vim.tbl_isempty(args) then
        return {}
    end

    if not cmds._args and cmds[args[1]] then
        return cmd.rec_complete(args, options, cmds[table.remove(args, 1)])
    end

    local txt, keys = args[#args], cmds_keys(cmds)
    if cmds._args then
        local option_keys = cmds_keys(cmds._args)
        option_keys = vim.tbl_filter(function(key)
            return not vim.tbl_contains(options, key)
        end, option_keys)
        option_keys = vim.tbl_map(function(key)
            return ("%s="):format(key)
        end, option_keys)
        keys = vim.tbl_extend("force", keys, option_keys)

        local s = vim.split(txt, "=")
        if s[2] and cmds._args[s[1]] then
            local vals = vim.split(s[2], ",")
            return vim.tbl_filter(function(key)
                return not vim.tbl_contains(vals, key) and key:find(vals[#vals], 1, true) == 1
            end, cmds._args[s[1]])
        end
    end

    return vim.tbl_filter(function(key)
        return not vim.tbl_contains(args, key) and key:find(txt, 1, true) == 1
    end, keys)
end

function cmd.exec(args)
    local cmds = cmd.commands
    local options = vim.empty_dict()
    local reuse = args.bang == true

    for s in vim.gsplit(args.args:lower(), "%s+", { trimempty = true }) do
        if s:sub(-1) == "!" then
            reuse = true
            s = s:sub(1, -2)
        end

        local opt = vim.split(s, "=")

        if opt[2] then
            options[opt[1]] = vim.split(opt[2], ",", { trimempty = true })
        elseif cmds then
            cmds = cmds[s]
        else
            break
        end
    end

    if reuse then
        options.reuse = true
    end

    if cmds and type(cmds[1]) == "function" then
        cmds[1](options) ---@diagnostic disable-line
    else
        log.error(("Invalid command: `%s %s`"):format(args.name, args.args))
    end
end

function cmd.setup()
    api.nvim_create_user_command("Leet", cmd.exec, {
        bar = true,
        bang = true,
        nargs = "?",
        desc = "Leet",
        complete = cmd.complete,
    })
end

cmd.commands = {
    cmd.menu,

    menu = { cmd.menu },
    exit = { cmd.exit },
    console = { cmd.console },
    info = { cmd.info },
    hints = { cmd.hints },
    tabs = { cmd.question_tabs },
    lang = { cmd.change_lang },
    run = { cmd.q_run },
    test = { cmd.q_run },
    submit = { cmd.q_submit },
    daily = { cmd.qot },
    studyplan = { cmd.studyplan },
    next = { cmd.next },
    prev = { cmd.prev },
    yank = { cmd.yank },
    open = { cmd.open },
    reset = { cmd.reset },
    last_submit = { cmd.last_submit },
    restore = { cmd.restore },
    inject = { cmd.inject },
    fold = { cmd.fold },
    -- session = {
    --     change = {
    --         cmd.change_session,
    --         _args = arguments.session_change,
    --     },
    --     create = {
    --         cmd.create_session,
    --         _args = arguments.session_create,
    --     },
    --     update = { cmd.update_sessions },
    -- },
    list = {
        cmd.problems,
        _args = arguments.list,
    },
    random = {
        cmd.random_question,
        _args = arguments.random,
    },
    desc = {
        cmd.desc_toggle,

        stats = { cmd.desc_toggle_stats },
        toggle = { cmd.desc_toggle },
    },
    cookie = {
        update = { cmd.cookie_prompt },
        delete = { cmd.sign_out },
    },
    cache = {
        update = { cmd.cache_update },
    },
    fix = {
        cmd.fix,
        _private = true,
    },
}

return cmd
