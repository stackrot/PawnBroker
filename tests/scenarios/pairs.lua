-- Two items that go together are bought together: both rings or trinkets,
-- or a one-hander and an off hand that only beat a two-hander as a pair.
local function plan(cmd)
	pb(cmd) run()
	local rows = {}
	for i = 2, #NS.ui.rows do
		local r = NS.ui.rows[i]
		if not (r.shown and r.option) then break end
		rows[#rows + 1] = r
		rows[r.option.name] = r
	end
	return rows, NS.ui.rows[1].title.text
end
-- Only these are for sale, so each plan is about them.
local MAIN, OFF, RING, BAND = nil, nil, 12996, nil
for id, m in pairs(MOCK) do
	if m.loc == "INVTYPE_WEAPON" then MAIN = MAIN or id end
	if m.loc == "INVTYPE_HOLDABLE" then OFF = OFF or id end
	if m.loc == "INVTYPE_FINGER" and id ~= RING then BAND = BAND or id end
end
local db = Auctionator.Database.db
for key in pairs(db) do db[key] = nil end
local function sell(id, power, price)
	local m = MOCK[id]
	m.lvl, m.stats, m.m, m.sell = 1, { SPELL_POWER = power }, price, 0
	QUALITY[id] = 3
	db[tostring(id)] = { a = { [MOCK_TODAY] = 1 }, h = { [MOCK_TODAY] = price }, m = price }
	m.h = db[tostring(id)].h
	return m.name
end

-- The staff you wear is worth 7.08, so neither half beats it alone.
local main, off = sell(MAIN, 6, 500), sell(OFF, 5, 300)
local rows, title = plan("all")
assert(#rows == 2 and rows[main] and rows[off], title)
assert(title:find("Buy 2 for <800c>") and title:find("%+3%.9 Pawn"), title)
assert(rows[main].option.with == off and rows[off].option.with == main)
assert(rows[main].cells.gain.text == "+3.9 (pair)", rows[main].cells.gain.text)
local lines = table.concat(PawnBrokerDB.report.lines, "\n")
assert(lines:find("+3.9 Pawn with " .. off, 1, true), lines)
rows[main].scripts.OnEnter(rows[main])
-- Half a pair is no use, so a budget for one buys nothing.
rows, title = plan("7s")
assert(#rows == 0 and title == NS.NOTHING, title)
-- With the one-hander in your bags, the off hand is worth buying alone.
BAGS = { mockLink(MAIN) }
rows, title = plan("7s")
assert(#rows == 1 and rows[off] and not rows[off].option.with, title)
assert(title:find("%+3%.9 Pawn"), title)
BAGS = {}

-- Two one-handers for a dual wielder. A tank's scale rules out off-hand
-- weapons but not shields, so it keeps the shield it has instead.
db[tostring(OFF)] = nil
local second
for id, m in pairs(MOCK) do
	if m.loc == "INVTYPE_WEAPON" and id ~= MAIN then second = second or id end
end
local other = sell(second, 5, 400)
DUAL = true
rows, title = plan("all")
assert(#rows == 2 and rows[main] and rows[other], title)
local values = PawnCommon.Scales[NS.pickScale()].Values
values.IsOffHand = PawnIgnoreStatValue
rows, title = plan("all")
assert(#rows == 0, title)
values.IsShield = PawnIgnoreStatValue	-- as in Pawn's rogue scales
rows, title = plan("all")
assert(#rows == 2, title)
values.IsOffHand, values.IsShield, DUAL = nil, nil, nil
db[tostring(second)] = nil

-- Two rings, each shown with its own gain. You wear one worth nothing.
db[tostring(MAIN)], db[tostring(OFF)] = nil, nil
local ring, band = sell(RING, 4, 500), sell(BAND, 3, 300)
rows, title = plan("all")
assert(#rows == 2 and rows[ring] and rows[band], title)
assert(title:find("%+7%.0 Pawn"), title)
assert(rows[ring].option.gain == 4 and rows[band].option.gain == 3)
assert(#LIST == 2, #LIST .. " on the shopping list")
rows = plan("5s")
assert(#rows == 1 and rows[ring], "the better ring alone fits 5s")

-- A unique ring you already have isn't bought again.
MOCK[RING].unique = true
BAGS = { mockLink(RING) }
rows, title = plan("all")
assert(#rows == 1 and rows[band], title)
MOCK[RING].unique = nil
rows, title = plan("all")
assert(rows[ring], title)
