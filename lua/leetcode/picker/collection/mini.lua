local log = require("leetcode.logger")
local t = require("leetcode.translator")
local collection_picker = require("leetcode.picker.collection")

local picker = require("mini.pick")

return function(collections, cb)
    local collection_items = collection_picker.items(collections)
    local ns_id = vim.api.nvim_create_namespace("MiniPick LeetCode Collections Picker")
    local finder_items = {}
    local completed = false
    local items_reflect = {}

    for _, item in ipairs(collection_items) do
        items_reflect[item.value.key] = item.value
        table.insert(finder_items, {
            entry = item.entry,
            text = collection_picker.ordinal(item.value),
            item = item.value.key,
        })
    end

    local res = picker.start({
        source = {
            items = finder_items,
            name = t("Select a Collection"),
            choose = function(item)
                if completed then
                    return
                end
                completed = true
                vim.schedule(function()
                    cb(items_reflect[item.item])
                end)
            end,
            show = function(buf_id, items)
                require("leetcode.picker.mini_pick_utils").show_items(buf_id, ns_id, items)
            end,
        },
        window = {
            config = {
                width = collection_picker.width,
                height = collection_picker.height,
            },
        },
    })

    if res == nil then
        if completed then
            return
        end
        completed = true
        log.warn("No selection")
    end
end
