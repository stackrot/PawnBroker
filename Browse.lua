-- Suffix prices from Auctionator's own full scan. The AH lists each version
-- of a random-suffix item as a row of its own with its own lowest price,
-- but Auctionator keeps one price per item. It hands the rows to anything
-- listening once its scan is done, so the versions are read from those
-- without another search.

local _, ns = ...

local ASK_EVERY = 0.4	-- seconds between tries for links still missing
local STALL = 3	-- seconds with no link arriving before giving up

local job	-- the scan being read; a newer one replaces it

local function failed(j)
	return function()
		if job == j then
			job = nil
		end
	end
end

-- Rows for a version of gear the class can wear, by item ID. One that's
-- partly your own auctions may have your price, so addListing leaves it out.
local function pick(j, row)
	local key = row.itemKey
	if key.itemSuffix == 0 then
		return
	end
	j.versioned[key.itemID] = true
	if row.minPrice == 0 or not j.wears(key.itemID) then
		return
	end
	local listing = { key = key, buyoutAmount = row.minPrice,
		totalQuantity = row.totalQuantity,
		containsOwnerItem = row.containsOwnerItem }
	j.items[key.itemID] = j.items[key.itemID] or {}
	table.insert(j.items[key.itemID], listing)
	table.insert(j.missing, listing)
end

-- An item with a version whose link never came keeps the prices it had, if
-- any, rather than leaving that version out unseen.
local function save(j)
	local items, versions, incomplete = 0, 0, 0
	for id, listings in pairs(j.items) do
		local complete = true
		for _, listing in ipairs(listings) do
			complete = complete and listing.itemLink ~= nil
		end
		if complete then
			items = items + 1
			versions = versions + ns.saveListings(id, listings)
		else
			incomplete = incomplete + 1
		end
	end
	job = nil
	if items == 0 then
		return
	end
	ns.pruneListings(j.versioned)
	-- When most didn't load it's as good as no scan, so the reminders stay.
	if incomplete <= items then
		ns.recordScan({ items = items, versions = versions,
			failed = incomplete, browse = time(), versioned = j.versioned })
	end
	if ns.ui:IsShown() then
		local note = string.format("Priced %d versions of %d random-suffix items from Auctionator's scan.", versions, items)
		if incomplete > 0 then
			note = note .. " " .. incomplete .. " more didn't load."
		end
		ns.ui:Plan(note)
	end
end

-- A link to one of the key's listings, or nil while the client still has
-- to load the item, which can also give one without a name.
local function sampleLink(key)
	local link = C_AuctionHouse.GetItemKeySampleLink(key)
	if link and not link:find("[]", 1, true) then
		return link
	end
end

-- The row's key doesn't say which stats the suffix gives, so each version
-- needs a link, which the client has once it has loaded the item. Asking
-- for the key's info covers a link that comes later than that.
local function readLinks(j)
	local left = {}
	ns.each(j.missing, function(listing)
		if job ~= j then
			return
		end
		listing.itemLink = sampleLink(listing.key)
		if not listing.itemLink then
			left[#left + 1] = listing
			C_AuctionHouse.GetItemKeyInfo(listing.key)
		end
	end, function()
		if job ~= j then
			return
		end
		if #left < #j.missing then
			j.missing, j.arrived = left, GetTime()
		end
		if #left == 0 or GetTime() - j.arrived >= STALL then
			return save(j)
		end
		C_Timer.After(ASK_EVERY, function() readLinks(j) end)
	end, failed(j))
end

local function read(rows)
	local scale = not ns.missing() and ns.pickScale()
	if not scale or type(rows) ~= "table" then
		return
	end
	local j = { wears = ns.wearer(scale), items = {}, versioned = {},
		missing = {}, arrived = GetTime() }
	job = j
	ns.each(rows, function(row) pick(j, row) end, function()
		if job ~= j then
			return
		end
		local ids = {}
		for id in pairs(j.items) do
			ids[#ids + 1] = id
		end
		ns.loadItems(ids, function()
			j.arrived = GetTime()
			readLinks(j)
		end)
	end, failed(j))
end

-- This is Auctionator's internal message bus, not its API, so without it
-- the suffix scan is still there. An error must not reach Auctionator.
local events = Auctionator and Auctionator.IncrementalScan
	and Auctionator.IncrementalScan.Events
local bus = Auctionator and Auctionator.EventBus
if type(bus) == "table" and bus.Register and events and events.ScanComplete then
	bus:Register({ ReceiveEvent = function(_, _, rows)
		local ok, err = pcall(read, rows)
		if not ok then
			geterrorhandler()(err)
		end
	end }, { events.ScanComplete })
end
