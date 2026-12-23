-- Auctionator's own full scan prices every version of random-suffix items,
-- without a search of the addon's own.
local ME, MARKET = "Tester-Test Realm", "Test Realm Alliance"
local function cached()
	local out = {}
	for id, entry in pairs((PawnBrokerDB.suffix or {})[MARKET] or {}) do
		for _, v in ipairs(entry.variants) do
			out[id .. v.link:match("%[(.-)%]")] = v.price .. "x" .. v.count
		end
	end
	return out
end
local function count(t)
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n
end
-- The mock AH lists nothing for these, so its scan wouldn't have seen them.
for id in pairs(MOCK) do
	if id % 7 == 0 then Auctionator.Database.db[tostring(id)] = nil end
end
fire("AUCTION_HOUSE_SHOW") run()
NS.ui.budget:SetText("") NS.ui.ahead:SetText("")
pb("scan") run()
local searched = cached()
assert(count(searched) > 100, count(searched))

-- The same versions at the same prices, plus the levels /pb scan skips.
PawnBrokerDB.suffix, PawnBrokerDB.scans, STATS.sends = nil, nil, 0
browseScan() run()
local read = cached()
assert(STATS.sends == 0, STATS.sends .. " searches sent")
for name, price in pairs(searched) do
	assert(read[name] == price, name .. " " .. tostring(read[name])
		.. " not " .. price)
end
assert(count(read) > count(searched), "no more than a suffix scan")
assert(NS.ui.status.text:find("^Priced %d+ versions of %d+ random"),
	NS.ui.status.text)
assert(not NS.ui.notes.text:find("priced yet"), NS.ui.notes.text)
assert(PawnBrokerDB.scans[ME].browse and not NS.suffixNotice())
LEVEL = 25
assert(not NS.suffixNotice(), "asked for a scan after levelling")
LEVEL = nil

-- With the window closed it stays closed and says nothing.
local said, real = 0, print
print = function() said = said + 1 end
NS.ui:Hide()
browseScan() run()
print = real
assert(said == 0 and not NS.ui:IsShown())

-- Links can take a while to load.
PawnBrokerDB.suffix = nil
for id in pairs(MOCK) do NO_SAMPLE[id] = clock() + 1.5 end
browseScan() run()
assert(count(cached()) == count(read), "gave up on late links")

-- An item with a link that never comes keeps its old prices, and the scan
-- doesn't count as having seen everything.
local id = next(PawnBrokerDB.suffix[MARKET])
local before = PawnBrokerDB.suffix[MARKET][id]
NO_SAMPLE = { [id] = math.huge }
advanceClock(60)
browseScan() run()
assert(PawnBrokerDB.suffix[MARKET][id] == before, "old prices dropped")
assert(PawnBrokerDB.scans[ME].failed == 1 and not NS.sawAllSuffixes())
NO_SAMPLE = {}

-- Plain armour looks like it's missing a suffix. After a scan that saw
-- every version it's priced like anything else.
local PLAINROBE = 6240	-- Blue Linen Vest
NO_RANDOM_LINE = true
PLAIN[PLAINROBE] = true
MOCK[PLAINROBE].stats, MOCK[PLAINROBE].lvl = { ARMOR = 5000 }, 1
PawnBrokerDB.suffix, PawnBrokerDB.scans = nil, nil
local function planned(name)
	pb("all") run()
	for _, r in ipairs(NS.ui.rows) do
		if r.shown and r.option and r.option.name == name then
			return true
		end
	end
end
assert(not planned("Blue Linen Vest"), "priced before it was known")
browseScan() run()
assert(planned("Blue Linen Vest"), "plain armour left out")

-- An AH that lists an item's versions as one row gives nothing to read, so
-- prices from /pb scan stay and so does the reminder without them.
NO_SUFFIX_KEYS = true
local kept = count(cached())
browseScan() run()
assert(count(cached()) == kept)
PawnBrokerDB.suffix, PawnBrokerDB.scans = nil, nil
browseScan() run()
assert(NS.suffixNotice():find("isn't priced yet"))
NO_SUFFIX_KEYS = nil

-- An error goes to the error handler, not to Auctionator, and the next
-- scan is still read.
local errors = {}
geterrorhandler = function()
	return function(e) errors[#errors + 1] = tostring(e) end
end
local sample = C_AuctionHouse.GetItemKeySampleLink
C_AuctionHouse.GetItemKeySampleLink = function() error("no sample") end
browseScan() run()
assert(#errors == 1 and errors[1]:find("no sample"), #errors)
C_AuctionHouse.GetItemKeySampleLink = sample
browseScan() run()
assert(count(cached()) > 0 and #errors == 1)
