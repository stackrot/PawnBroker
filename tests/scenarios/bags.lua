-- Gear in your bags counts as yours: a plan doesn't buy it again, and only
-- buys what beats it.
local GLOVES, STAFF, GOGGLES = 892, 3227, nil
local function planned()
	local out = {}
	for i = 2, #NS.ui.rows do
		local r = NS.ui.rows[i]
		if not (r.shown and r.option) then break end
		out[r.option.name] = r.option
	end
	return out
end
local function note()
	return NS.ui.notes.text:match("already in your bags: ([^\n]*)")
end
pb("all") run()
local gloves = planned()["Gnoll Casting Gloves"]
assert(gloves and not note(), NS.ui.notes.text)

BAGS = { mockLink(GLOVES) }
pb("all") run()
assert(not planned()["Gnoll Casting Gloves"], "bought the gloves again")
assert(note() and note():find("Gnoll Casting Gloves"), NS.ui.notes.text)
for _, o in pairs(planned()) do
	assert(o.group ~= "Hands" or o.gain < gloves.gain, o.name)
end

-- Selling them brings them back, even in a quick re-plan.
BAGS = {}
NS.ui.net.scripts.OnClick(NS.ui.net) run()
assert(planned()["Gnoll Casting Gloves"], "a changed bag went unnoticed")
NS.ui.net:SetChecked(false)

-- A plan waits for bag items to load, like the AH's.
BAGS = { mockLink(GLOVES) }
LOADING[GLOVES] = clock() + 2
Auctionator.Database.db[tostring(GLOVES)], gloves = nil,
	Auctionator.Database.db[tostring(GLOVES)]
pb("all") run()
assert(note() and not NS.ui.notes.text:find("didn't load"), NS.ui.notes.text)
Auctionator.Database.db[tostring(GLOVES)] = gloves

-- A staff above your level is only yours once Levels above reaches it.
BAGS = { mockLink(STAFF) }
pb("all") run()
assert(not note(), NS.ui.notes.text)
pb("all +2") run()
assert(note() and note():find("Nightbane Staff"), NS.ui.notes.text)
assert(not planned()["Nightbane Staff"], "bought the staff again")

-- Something you can't use, or worse than what you wear, changes nothing.
for id, m in pairs(MOCK) do
	if m.name:find("Goggles") then GOGGLES = id end
end
MOCK[GOGGLES].lvl = 1
MOCK[GLOVES].stats = { INTELLECT = 1 }
BAGS = { mockLink(GOGGLES), mockLink(GLOVES) }
pb("all") run()
assert(not note(), NS.ui.notes.text)

-- A bag ring takes the empty ring slot, so a bought one has to beat the
-- weaker of the two you'd wear.
local ring, band = 12996, nil	-- Band of Purification
MOCK[ring].lvl, MOCK[ring].stats = 1, { SPELL_POWER = 9 }
pb("all") run()
band = planned()["Band of Purification"]
assert(band and band.beat == 0, "the ring slot wasn't empty")
STATLESS[11] = true
BAGS = { mockLink(ring) }
pb("all") run()
assert(note() and note():find("Band of Purification"), NS.ui.notes.text)

-- A one-hander and an off hand in your bags count together against the
-- two-hander you wear.
local main, off
for id, m in pairs(MOCK) do
	if m.loc == "INVTYPE_WEAPON" and m.lvl <= 18 then main = id end
	if m.loc == "INVTYPE_HOLDABLE" and m.lvl <= 18 then off = id end
end
MOCK[main].stats, MOCK[off].stats = { SPELL_POWER = 5 }, { SPELL_POWER = 4 }
BAGS = { mockLink(main) }
pb("all") run()
assert(not (note() or ""):find(MOCK[main].name, 1, true), NS.ui.notes.text)
BAGS = { mockLink(main), mockLink(off) }
pb("all") run()
assert(note():find(MOCK[main].name, 1, true)
	and note():find(MOCK[off].name, 1, true), NS.ui.notes.text)
