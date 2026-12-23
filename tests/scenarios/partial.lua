-- Auctionator notes when a full scan starts, once for every realm and
-- faction. After an alt's scan elsewhere, or one cut short by closing the
-- AH, that day holds only a few of this AH's items, so the plan goes back
-- to the day that saw most of them.
local function plan()
	pb("all") run()
	return NS.ui.header.text, tonumber(CHECKED:match("(%d+) items"))
end
local status = NS.status
NS.status = function(msg)
	if msg:find("^checking") then CHECKED = msg end
	return status(msg)
end
local _, full = plan()
assert(full > 100, full)

-- Everything was seen yesterday, and one item again today.
MOCK_TODAY = MOCK_TODAY + 1
local zero = time() - MOCK_TODAY * 86400 - 3600
local today = zero + MOCK_TODAY * 86400
Auctionator.Constants = { SCAN_DAY_0 = zero }
MOCK[6240].h[MOCK_TODAY], MOCK[6240].a[MOCK_TODAY] = 300, 30
Auctionator.SavedState = { TimeOfLastBrowseScan = today + 60 }
local header, checked = plan()
assert(checked == full, checked .. " of " .. full .. " items")
assert(header:find("1%-day%-old AH scan"), header)

-- With no full scan on record the same goes for a search by hand.
Auctionator.SavedState = {}
header, checked = plan()
assert(checked == full and header:find("1%-day%-old AH scan"), header)

-- A finished scan counts even when some items weren't listed any more.
Auctionator.SavedState = { TimeOfLastBrowseScan = today + 60 }
local n = 0
for id, m in pairs(MOCK) do
	n = n + 1
	if n % 5 > 0 then m.h[MOCK_TODAY], m.a[MOCK_TODAY] = m.m, 1 end
end
header, checked = plan()
assert(checked < full and header:find("today's AH scan"), header)
