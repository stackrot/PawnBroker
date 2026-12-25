-- Suffix prices from Auctionator's own full scan. The AH lists each version
-- of a random-suffix item as a row of its own with its own lowest price.
-- Auctionator hands the rows to anything listening once its scan is done,
-- so the versions are read from those without another search. Auctionator
-- 360 also stores a price per version, as "gr:<item ID>:<suffix>", which
-- isn't read yet. It keeps the last price of a version that has sold out.

local _, ns = ...

local ASK_EVERY = 0.4	-- seconds between tries for links still missing
local STALL = 3	-- seconds with no link arriving before giving up

local job	-- the scan being read; a newer one replaces it
local watching = false	-- whether Auctionator is scanning
local first	-- which rows that scan's first results had
local paged	-- whether it has got past those
local cut	-- whether a search made it drop rows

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
	if not j.seen[key.itemID] and j.wears(key.itemID) then
		j.seen[key.itemID] = true
		j.listed = j.listed + 1
	end
	if key.itemSuffix == 0 then
		return
	end
	j.versioned[key.itemID] = true
	if row.minPrice == 0 or not j.seen[key.itemID] then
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
		cut = cut, seen = {}, listed = 0, missing = {}, arrived = GetTime() }
	job = j
	ns.each(rows, function(row) pick(j, row) end, function()
		if job ~= j then
			return
		end
		-- Even the items it lists can lack versions the search didn't match,
		-- so the prices and the reminders stay as they were.
		if j.cut or not ns.wholeScan(j.listed, j.wears) then
			job = nil
			if ns.ui:IsShown() then
				ns.status("a search cut Auctionator's scan short, so random-suffix prices weren't updated. Run the full scan again.")
			end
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

-- Which rows the AH's results have now, whatever their prices.
local function resultKeys()
	local keys = {}
	for i, row in ipairs(C_AuctionHouse.GetBrowseResults()) do
		local key = row.itemKey
		keys[i] = key.itemID .. ":" .. key.itemLevel .. ":" .. key.itemSuffix
	end
	return table.concat(keys, " ")
end

-- Auctionator starts its rows over at every UPDATED event. A scan brings one
-- with its first results, and the rest arrive with ADDED. A later UPDATED
-- comes from a search. That's harmless while it only refreshes the first
-- results, but not once there are more or when it brings others.
local function watch(_, event)
	if not watching then
		return
	end
	if event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		-- Before the first results it's the rest of an earlier search.
		paged = first ~= nil
	elseif not first then
		first = resultKeys()
	elseif paged or resultKeys() ~= first then
		cut = true
	end
end

-- This is Auctionator's internal message bus, not its API, so without it
-- the suffix scan is still there. An error must not reach Auctionator.
local events = Auctionator and Auctionator.IncrementalScan
	and Auctionator.IncrementalScan.Events
local bus = Auctionator and Auctionator.EventBus
if type(bus) == "table" and bus.Register and events and events.ScanComplete then
	local names = { events.ScanComplete, events.ScanStart }
	bus:Register({ ReceiveEvent = function(_, name, rows)
		if name ~= events.ScanComplete then
			watching, first, paged, cut = true, nil, false, false
			return
		end
		watching = false
		local ok, err = pcall(read, rows)
		if not ok then
			geterrorhandler()(err)
		end
	end }, names)
	local frame = CreateFrame("Frame")
	frame:SetScript("OnEvent", watch)
	for _, event in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
			"AUCTION_HOUSE_BROWSE_RESULTS_ADDED" }) do
		pcall(frame.RegisterEvent, frame, event)
	end
end
