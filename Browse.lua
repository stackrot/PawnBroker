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

-- Rows for a version of gear the class can wear, by item ID.
local function pick(j, row)
	local key = row.itemKey
	if key.itemSuffix == 0 or row.minPrice == 0 or not j.wears(key.itemID) then
		return
	end
	local listing = { key = key, buyoutAmount = row.minPrice,
		totalQuantity = row.totalQuantity }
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
	ns.recordScan({ items = items, versions = versions,
		failed = incomplete, browse = incomplete == 0 and time() or nil })
	if ns.ui:IsShown() then
		ns.ui:Plan(string.format("Priced %d versions of %d random-suffix items from Auctionator's scan.", versions, items))
	end
end

-- The row's key doesn't say which stats the suffix gives, but the AH has a
-- link to one of its listings. The client may have to load the item first,
-- and asking for the key's info has it do that.
local function readLinks(j)
	local left = {}
	ns.each(j.missing, function(listing)
		if job ~= j then
			return
		end
		listing.itemLink = C_AuctionHouse.GetItemKeySampleLink(listing.key)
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
	local j = { wears = ns.wearer(scale), items = {}, missing = {},
		arrived = GetTime() }
	job = j
	ns.each(rows, function(row) pick(j, row) end, function()
		if job == j then
			readLinks(j)
		end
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
