-- The client keeps the callback of an item load that never answers until
-- you log out. Once loading gives up waiting, the run that asked for the
-- items must not be kept alive by it.
local kept = {}
Item = { CreateFromItemID = function()
	return { ContinueOnItemLoad = function(_, f)
		kept[#kept + 1] = f
	end }
end }
C_Item.IsItemDataCachedByID = function() return false end
local weak = setmetatable({}, { __mode = "v" })
local called = false
do
	local job = {}
	weak.job = job
	NS.loadItems({ 1, 2 }, function() called = job ~= nil end)
end
run()
collectgarbage()
collectgarbage()
assert(called, "done wasn't called")
assert(#kept == 2, #kept .. " callbacks kept")
assert(weak.job == nil, "a finished load still holds its run")
