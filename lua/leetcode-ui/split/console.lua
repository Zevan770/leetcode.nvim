local Split = require("leetcode-ui.split")
local config = require("leetcode.config")

local keys = config.user.keys

---@class lc.ui.Console.SplitPanel : lc-ui.Split
---@field console lc.ui.Console
---@field border { set_highlight: fun(hl: string) }
local ConsoleSplit = Split:extend("LeetConsoleSplit")

local function border_text(opts, position)
    local text = opts.border and opts.border.text and opts.border.text[position]
    if type(text) == "table" then
        return table.concat(text, "")
    end

    return text or ""
end

local function make_winbar(title, hl)
    if title == "" then
        return ""
    end

    title = title:gsub("%%", "%%%%")
    return ("%%=%%#%s#%s%%="):format(hl, title)
end

function ConsoleSplit:update_winbar()
    if not (self.winid and vim.api.nvim_win_is_valid(self.winid)) then
        return
    end

    local winbar = make_winbar(self._console_title, self._console_hl)
    pcall(vim.api.nvim_set_option_value, "winbar", winbar, { win = self.winid })
end

function ConsoleSplit:set_border_highlight(hl)
    self._console_hl = hl
    self:update_winbar()
end

function ConsoleSplit:_open_window()
    ConsoleSplit.super._open_window(self)
    self:update_winbar()
end

function ConsoleSplit:focus()
    if self.winid and vim.api.nvim_win_is_valid(self.winid) then
        vim.api.nvim_set_current_win(self.winid)
    end
end

function ConsoleSplit:mount()
    ConsoleSplit.super.mount(self)

    self:map("n", keys.toggle, function()
        self.console:hide()
    end)
end

---@param parent lc.ui.Console
---@param opts? table
function ConsoleSplit:init(parent, opts)
    self.console = parent

    opts = opts or {}
    local top = border_text(opts, "top")
    local bottom = border_text(opts, "bottom")
    self._console_title = top
    if bottom ~= "" then
        self._console_title = top ~= "" and (top .. "  " .. bottom) or bottom
    end
    self._console_hl = "FloatBorder"

    self.border = {
        set_highlight = function(_, hl)
            self:set_border_highlight(hl)
        end,
    }

    local options = vim.tbl_deep_extend("force", {
        buf_options = {
            filetype = config.name,
        },
    }, opts)
    options.border = nil
    options.focusable = nil

    ConsoleSplit.super.init(self, options)
end

---@type fun(parent: lc.ui.Console, opts?: table): lc.ui.Console.SplitPanel
local LeetConsoleSplit = ConsoleSplit

return LeetConsoleSplit
