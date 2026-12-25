-- An AH search during Auctionator's full scan makes it report only the
-- search's results as the whole scan. Those don't replace the prices of
-- the last one, or count as a new one.
local ME, MARKET = "Tester-Test Realm", "Test Realm Alliance"
local function cached()
	local n, ids = 0, {}
	for id in pairs(PawnBrokerDB.suffix and PawnBrokerDB.suffix[MARKET] or {}) do
		n = n + 1
		ids[n] = id
	end
	return n, ids
end
NS.ui:Show()
browseScan() run()
local before, ids = cached()
assert(before > 50, before)
local entry = PawnBrokerDB.suffix[MARKET][ids[1]]

advanceClock(30 * 3600)
browseScan(ids[1]) run()
assert(cached() == before, cached() .. " of " .. before .. " items left")
assert(PawnBrokerDB.suffix[MARKET][ids[1]] == entry)
assert(NS.suffixNotice():find("30h old"), tostring(NS.suffixNotice()))
assert(NS.ui.status.text:find("cut Auctionator's scan short"),
	NS.ui.status.text)

-- Nothing is said or changed with the window closed.
NS.ui:Hide()
NS.ui:SetStatus("")
browseScan(ids[1]) run()
assert(NS.ui.status.text == "" and cached() == before)

-- A search late in a scan leaves most of the AH in it, but not all.
startScan()
browseResults(1, 2)
moreResults()
browseResults(1, 2)
moreResults()
browseScan() run()
assert(NS.suffixNotice():find("30h old"), "a scan with holes was read")

-- A broad search in place of the scan's first results can list most too.
startScan()
browseResults(1, 2)
browseResults(3, 4)
moreResults()
browseScan() run()
assert(NS.suffixNotice():find("30h old"), "a search was read as a scan")

-- The next full scan is read as usual. The rest of an earlier search
-- arriving first doesn't matter, or a refresh of the first results.
startScan()
moreResults()
browseResults(1, 2)
browseResults(1, 2)
moreResults()
browseScan() run()
assert(not NS.suffixNotice() and cached() == before)
