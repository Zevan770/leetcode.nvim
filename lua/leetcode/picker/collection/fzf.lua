local fzf = require("fzf-lua")
local t = require("leetcode.translator")
local collection_picker = require("leetcode.picker.collection")
local Picker = require("leetcode.picker")

local deli = "\t"

return function(collections, cb)
    local items = collection_picker.items(collections)
    local by_key = {}

    for i, item in ipairs(items) do
        by_key[item.value.key] = item.value
        items[i] = Picker.normalize({ item })[1] .. deli .. item.value.key
    end

    fzf.fzf_exec(items, {
        prompt = t("Select a Collection") .. "> ",
        winopts = {
            height = collection_picker.height,
            width = collection_picker.width,
        },
        fzf_opts = {
            ["--delimiter"] = deli,
            ["--nth"] = "1",
            ["--with-nth"] = "1",
        },
        actions = {
            ["default"] = function(selected)
                local key = Picker.hidden_field(selected[1], deli)
                if by_key[key] then
                    cb(by_key[key])
                end
            end,
        },
    })
end
