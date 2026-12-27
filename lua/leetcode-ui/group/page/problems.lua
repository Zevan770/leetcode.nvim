local cmd = require("leetcode.command")
local Collection = require("leetcode.collection")

local Title = require("leetcode-ui.lines.title")
local Button = require("leetcode-ui.lines.button.menu")
local BackButton = require("leetcode-ui.lines.button.menu.back")
local Buttons = require("leetcode-ui.group.buttons.menu")
local Page = require("leetcode-ui.group.page")

local footer = require("leetcode-ui.lines.footer")
local header = require("leetcode-ui.lines.menu-header")

---@param text string
---@param max_width integer
---@return string
local function truncate(text, max_width)
    if vim.api.nvim_strwidth(text) <= max_width then
        return text
    end

    local len = vim.fn.strchars(text)
    while len > 0 do
        len = len - 1
        local trimmed = vim.fn.strcharpart(text, 0, len) .. "…"
        if vim.api.nvim_strwidth(trimmed) <= max_width then
            return trimmed
        end
    end

    return "…"
end

---@param item lc.Collection.Summary
---@return string
local function collection_label(item)
    local suffix = ""
    if item.kind == "studyplan" and item.progress and (item.progress.total or 0) > 0 then
        suffix = (" (%d/%d)"):format(item.progress.finished or 0, item.progress.total)
    end

    local max_name = math.max(38 - vim.api.nvim_strwidth(suffix), 8)
    return truncate(item.name or item.slug, max_name) .. suffix
end

return function()
    local page = Page()

    page:insert(header)

    page:insert(Title({ "Menu" }, "Problems"))

    local buttons = {}

    local list = Button("List", {
        icon = "",
        sc = "p",
        on_press = cmd.problems,
    })
    table.insert(buttons, list)

    local random = Button("Random", {
        icon = "",
        sc = "r",
        on_press = cmd.random_question,
    })
    table.insert(buttons, random)

    local daily = Button("Daily", {
        icon = "󰃭",
        sc = "d",
        on_press = cmd.qot,
    })
    table.insert(buttons, daily)

    for _, item in ipairs(Collection.dashboard_items()) do
        table.insert(
            buttons,
            Button(collection_label(item), {
                icon = item.kind == "studyplan" and "󱐋" or "",
                on_press = function()
                    cmd.open_collection(item)
                end,
            })
        )
    end

    table.insert(buttons, BackButton("menu"))

    page:insert(Buttons(buttons))

    page:insert(footer)

    return page
end
