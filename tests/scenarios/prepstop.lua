-- Stopping a suffix scan, or an error, while it's still picking its items.
local errors = {}
geterrorhandler = function()
	return function(e) errors[#errors + 1] = tostring(e) end
end
fire("AUCTION_HOUSE_SHOW") run()
pb("scan") pb("stop")
local text = NS.ui.status.text
assert(text == "Suffix scan stopped while preparing (cancelled).", text)
run()
assert(not NS.scanning(), "the stopped scan began")
-- Loading item data throws: the scan ends and the error is reported.
local cached = C_Item.IsItemDataCachedByID
C_Item.IsItemDataCachedByID = function() return false end
local request = C_Item.RequestLoadItemDataByID
C_Item.RequestLoadItemDataByID = function() error("no item data") end
pb("scan")
assert(not NS.scanning(), "scan still marked as running")
assert(#errors > 0 and errors[1]:find("no item data"), "error not reported")
text = NS.ui.status.text
assert(text == "Suffix scan stopped while preparing (Lua error).", text)
-- With loading back, a new scan runs to the end.
C_Item.IsItemDataCachedByID = cached
C_Item.RequestLoadItemDataByID = request
pb("scan") run()
assert(NS.ui.status.text:find("[Ss]uffix scan done"), NS.ui.status.text)
assert(#errors == 1, errors[#errors])

-- A stopped scan stops reading items, and an error left over from it
-- doesn't end the scan that replaced it.
PawnBrokerDB.suffix = nil
local verdict, reads = NS.verdict, 0
NS.verdict = function(...)
	reads = reads + 1
	return verdict(...)
end
pb("scan") pb("stop")
reads = 0
run()
assert(reads == 0, reads .. " items read after the stop")
PawnBrokerDB.suffix = nil
local each, fail = NS.each, nil
NS.each = function(ids, work, done, failed)
	fail = fail or failed
	return each(ids, work, done, failed)
end
pb("scan") pb("stop")
pb("scan") fail()
assert(NS.scanning(), "the old scan's error ended the new one")
run()
assert(NS.ui.status.text:find("[Ss]uffix scan done"), NS.ui.status.text)
