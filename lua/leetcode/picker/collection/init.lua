local Collection = require("leetcode.collection")

---@class lc.picker.collection
local P = {}

P.width = 80
P.height = 15

---@param item lc.Collection.Summary
function P.entry(item)
    local icon = item.kind == "studyplan" and "󱐋" or ""
    return {
        { icon, "leetcode_list" },
        { Collection.title(item) },
    }
end

---@param item lc.Collection.Summary
function P.ordinal(item)
    return ("%s %s"):format(item.kind, Collection.title(item))
end

---@param content lc.Collection.Summary[]
function P.items(content)
    return vim.tbl_map(function(item)
        return { entry = P.entry(item), value = item }
    end, content)
end

return P
