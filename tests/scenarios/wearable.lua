-- Only weapon and armour types the class can use are planned: the scale
-- rules out a type, and Pawn's armour rule rules out armour the class
-- has grown out of. Pawn is asked about each armour type once, not once
-- per item.
local CLOTH, PLATE, STAFF, DAGGER = 1, 4, 10, 15
local ARMOUR = { INVTYPE_HEAD = true, INVTYPE_SHOULDER = true,
	INVTYPE_CHEST = true, INVTYPE_ROBE = true, INVTYPE_WRIST = true,
	INVTYPE_HAND = true, INVTYPE_WAIST = true, INVTYPE_LEGS = true,
	INVTYPE_FEET = true }
for _, m in pairs(MOCK) do
	if ARMOUR[m.loc] then
		m.class, m.sub = 4, CLOTH
	end
end
local types = {
	[10021] = { 4, PLATE },	-- Dreamweave Vest
	[1749] = { 4, PLATE },	-- Linked Chain Cloak: cloaks skip the rule
	[3227] = { 2, STAFF },	-- Nightbane Staff
	[2765] = { 2, DAGGER },	-- Hunting Knife
}
for id, t in pairs(types) do
	MOCK[id].class, MOCK[id].sub = t[1], t[2]
end
local plate, asked = true, 0
PawnIsArmorBestTypeForPlayer = function(item)
	local stats = item.UnenchantedStats
	if stats then
		asked = asked + 1
		return plate or not stats.IsPlate
	end
	return true
end
local function planned()
	local names = {}
	for _, r in ipairs(NS.ui.rows) do
		if r.shown and r.option then
			names[r.option.name] = true
		end
	end
	return names
end

-- While both types are wearable, the plan buys both items.
pb("all +40") run()
local names = planned()
assert(names["Dreamweave Vest"] and names["Nightbane Staff"],
	"the items under test aren't planned")

-- Plate the class has grown out of, and staves the scale ignores.
plate, asked = false, 0
local scale = NS.pickScale()
PawnCommon.Scales[scale].Values = { IsStaff = PawnIgnoreStatValue }
local fresh = {}
for _, id in ipairs(NS.freshItems(Auctionator.Database.db, scale)) do
	fresh[id] = true
end
assert(not fresh[10021], "plate kept")
assert(fresh[1749], "cloak left out")
assert(not fresh[3227], "a type the scale ignores kept")
assert(fresh[2765], "dagger left out")
assert(fresh[6240], "cloth left out")	-- Blue Linen Vest
assert(asked <= 4, "asked Pawn about armour " .. asked .. " times")
pb("all +40") run()
names = planned()
assert(not names["Dreamweave Vest"], "plate planned")
assert(not names["Nightbane Staff"], "a type the scale ignores planned")
