local log = require("leetcode.logger")
local t = require("leetcode.translator")
local collection_picker = require("leetcode.picker.collection")

local picker = require("snacks.picker")

return function(collections, cb)
    local items = collection_picker.items(collections)
    local finder_items = {}
    local completed = false

    for _, item in ipairs(items) do
        table.insert(finder_items, {
            text = collection_picker.ordinal(item.value),
            item = item,
        })
    end

    picker.pick({
        items = finder_items,
        format = function(item)
            local ret = {}
            vim.tbl_map(function(col)
                if type(col) == "table" then
                    ret[#ret + 1] = col
                else
                    ret[#ret + 1] = { col }
                end
                ret[#ret + 1] = { " " }
            end, item.item.entry)
            return ret
        end,
        title = t("Select a Collection"),
        layout = {
            preset = "select",
            preview = false,
            layout = {
                height = collection_picker.height,
                width = collection_picker.width,
            },
        },
        actions = {
            confirm = function(p, item)
                if completed then
                    return
                end
                completed = true
                p:close()
                vim.schedule(function()
                    cb(item.item.value)
                end)
            end,
        },
        on_close = function()
            if completed then
                return
            end
            completed = true
            log.warn("No selection")
        end,
    })
end
