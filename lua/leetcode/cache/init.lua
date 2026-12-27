local Problemlist = require("leetcode.cache.problemlist")

---@class lc.Cache
local cache = {}

function cache.update()
    Problemlist.update()

    local Collection = require("leetcode.collection")
    Collection.invalidate()
    Collection.refresh_joined(function(_, err)
        if err then
            require("leetcode.logger").err(err)
        end
    end)
end

return cache
