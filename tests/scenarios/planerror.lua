-- If loading item data throws, the planner doesn't stay busy: the error
-- goes to the error handler and the next /pb plans as normal.
local errors = {}
geterrorhandler = function()
	return function(e) errors[#errors + 1] = tostring(e) end
end
local cached = C_Item.IsItemDataCachedByID
local request = C_Item.RequestLoadItemDataByID
C_Item.IsItemDataCachedByID = function() return false end
C_Item.RequestLoadItemDataByID = function() error("no item data") end
pb("") run()
assert(#errors > 0 and errors[1]:find("no item data"), "error not reported")
C_Item.IsItemDataCachedByID = cached
C_Item.RequestLoadItemDataByID = request
pb("") run()
assert(NS.ui.status.text == "Plan ready.", NS.ui.status.text)
