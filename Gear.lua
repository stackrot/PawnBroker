-- What you already have, worn or in your bags, and so what an item from
-- the AH has to beat. Each piece is { value, link, bag } plus, for hand-held
-- ones, the hands it can go in: main, off or two.

local _, ns = ...

local WORN = {
	[1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest",
	[6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist",
	[10] = "Hands", [11] = "Finger", [12] = "Finger", [13] = "Trinket",
	[14] = "Trinket", [15] = "Back", [16] = "Weapon", [17] = "Weapon",
	[18] = "Ranged",
}
local OFF = 17	-- the off hand's slot
local LAST_BAG = 4	-- the backpack is 0, then four bags

ns.PAIRED = { Finger = true, Trinket = true }	-- groups with two slots

-- Pawn's unenchanted score, the figure its own upgrade arrows compare.
function ns.score(item, scale)
	local _, value = PawnGetSingleValueFromItem(item, scale)
	return value or 0
end

-- nil while the slot holds an item Pawn hasn't read yet. Pawn also gives
-- nothing for an item without stats, which once loaded scores 0.
local function slotScore(slot, scale)
	local item, had = PawnGetItemDataForInventorySlot(slot, true)
	if item then
		return ns.score(item, scale)
	end
	local link = had and GetInventoryItemLink("player", slot)
	if link and not C_Item.GetItemInfo(link) then
		return nil
	end
	return 0
end

-- Which hands an item of this equip location can go in.
local function hands(loc)
	return {
		main = loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND",
		off = ns.OFF_HAND[loc]
			or (loc == "INVTYPE_WEAPON" and CanDualWield()) or false,
		two = loc == "INVTYPE_2HWEAPON",
	}
end

-- The same for what's in your hands, which goes where it already is.
local function wornHands(slot, link)
	local hold = hands(select(4, C_Item.GetItemInfoInstant(link)))
	if slot == OFF then
		hold.off = true
	elseif not hold.two then
		hold.main = true
	end
	return hold
end

local function add(base, group, value, link, bag, hold)
	local piece = { value = value, link = link, bag = bag }
	if hold then
		piece.main, piece.off, piece.two = hold.main, hold.off, hold.two
	end
	base.owned[group] = base.owned[group] or {}
	table.insert(base.owned[group], piece)
end

-- The gear you wear. A slot Pawn can't read counts as empty and its item
-- goes in unread.
function ns.readWorn(scale)
	local base = { unread = {}, owned = {} }
	for slot, group in pairs(WORN) do
		local link = GetInventoryItemLink("player", slot)
		local value = link and slotScore(slot, scale)
		if value then
			add(base, group, value, link, false,
				group == "Weapon" and wornHands(slot, link))
		elseif link then
			table.insert(base.unread, link)
		end
	end
	return base
end

-- Links of the gear in your bags. The bank and mail can't be read from
-- wherever you plan.
function ns.bagGear()
	local links = {}
	for bag = 0, LAST_BAG do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local link = C_Container.GetContainerItemLink(bag, slot)
			local loc = link and select(4, C_Item.GetItemInfoInstant(link))
			if loc and ns.GROUPS[loc] then
				links[#links + 1] = link
			end
		end
	end
	return links
end

-- Adds an item from your bags if you could wear it by maxLevel. False when
-- the client has no data for it yet.
function ns.addBagged(base, link, scale, maxLevel)
	local _, _, quality, _, level, _, _, _, loc = C_Item.GetItemInfo(link)
	if not loc then
		return false
	end
	if (level or 0) > maxLevel then
		return true
	end
	local _, unusable = ns.verdict(link, quality)
	local item = not unusable and PawnGetItemData(link)
	if item and PawnIsArmorBestTypeForPlayer(item) then
		local group = ns.GROUPS[loc]
		add(base, group, ns.score(item, scale), link, true,
			group == "Weapon" and hands(loc))
	end
	return true
end

-- Best first, and what you wear ahead of a match in your bags.
local function byValue(a, b)
	if a.value ~= b.value then
		return a.value > b.value
	end
	return not a.bag and b.bag
end

-- The best you can hold with what you own: a two-hander, or the best pair.
-- An off hand on its own only counts with nothing to go beside it.
local function bestHeld(pieces)
	local best = { value = 0 }
	local pair = { value = 0 }
	local function try(set, a, b)
		local value = a.value + (b and b.value or 0)
		if value > set.value then
			set.value, set[1], set[2] = value, a, b
		end
	end
	local alone = true
	for _, a in ipairs(pieces) do
		if a.two then
			try(best, a)
		elseif a.main then
			try(pair, a)
			for _, b in ipairs(pieces) do
				if b.off and b ~= a then
					try(pair, a, b)
				end
			end
		end
		alone = alone and not (a.two or a.main)
	end
	for _, a in ipairs(alone and pieces or {}) do
		try(pair, a)
	end
	return pair.value >= best.value and pair or best
end

local function strongest(pieces, hand)
	for _, piece in ipairs(pieces) do
		if piece[hand] then
			return piece.value
		end
	end
end

-- Works out what you'd wear at best from what you own. held is the value
-- of your best weapon set, main and off the best piece for each hand, and
-- better lists the items in your bags that beat what you wear.
function ns.settle(base)
	base.better, base.slots = {}, {}
	for group, pieces in pairs(base.owned) do
		table.sort(pieces, byValue)
		local set = group == "Weapon" and bestHeld(pieces)
			or { pieces[1], ns.PAIRED[group] and pieces[2] or nil }
		base.slots[group] = set
		for i = 1, 2 do
			if set[i] and set[i].bag and set[i].value > 0 then
				table.insert(base.better, set[i].link)
			end
		end
	end
	local weapons = base.owned.Weapon or {}
	base.held = base.slots.Weapon and base.slots.Weapon.value or 0
	base.main = strongest(weapons, "main")
	base.off = strongest(weapons, "off")
	base.two = strongest(weapons, "two")
end

local function slotValue(base, group, i)
	local set = base.slots[group]
	return set and set[i] and set[i].value or 0
end

-- The best weapon set an item worth value makes with what you own, or nil
-- for an off hand with nothing to go beside it but a two-hander.
local function heldWith(base, hold, value)
	if hold.two then
		return value
	end
	local best
	if hold.main then
		best = value + (base.off or 0)
	end
	if hold.off and (base.main or not base.two) then
		best = math.max(best or 0, value + (base.main or 0))
	end
	return best
end

-- What buying an item of this equip location, worth value, adds to what
-- you own, and the value of what it replaces. nil when it can't be used
-- with your weapons.
function ns.gain(base, loc, value)
	local group = ns.GROUPS[loc]
	if group ~= "Weapon" then
		local beat = slotValue(base, group, ns.PAIRED[group] and 2 or 1)
		return value - beat, beat
	end
	local held = heldWith(base, hands(loc), value)
	if held then
		return held - base.held, base.held - (held - value)
	end
end
