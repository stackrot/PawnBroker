-- Random-suffix prices. Auctionator's price for an item ID is its cheapest
-- version, so "Willow Vest" at 5s may be the Monkey one while the Owl one
-- costs 40s. The cheapest listing of each version is cached here, per realm
-- and faction. Auctionator's own full scan fills the cache (Browse.lua). For
-- prices between those, or versions it missed, /pb scan with the AH open runs
-- one sell search per random-suffix item in your level range, which returns
-- every suffix with full links. /pb plans from the cache, and both /pb and
-- opening the AH ask for a scan when it gets old.

local _, ns = ...

local STALE_HOURS = 24	-- older than this, ask for a rescan
local REUSE = 3600	-- a rescan skips items read within this many seconds
local KEEP_DAYS = 7	-- cached items older than this are dropped
local LEVELS_PAST = 3	-- levels gained before asking for a rescan
local REMIND_EVERY = 3600	-- seconds between reminders on opening the AH
local TIMEOUT = 5	-- seconds to wait for a search to answer
local TRIES = 3	-- searches per item before giving up on it
local GIVE_UP = 4	-- searches in a row without an answer before stopping
local KEY_WAIT = 3	-- seconds to wait for an item's AH data
local READY_WAIT = 10	-- seconds to wait for the AH to take a search
local FALLBACK = 0.2	-- seconds between checks when an AH event is late
local PREFETCH = 5	-- items ahead whose AH data is asked for early
local MAX_RESULTS = 200	-- listings read per item, cheapest first

local SORTS = { {
	sortOrder = Enum.AuctionHouseSortOrder
		and Enum.AuctionHouseSortOrder.Buyout or 4,
	reverseSort = false,
} }

local scan	-- the running scan, if any
local stamp = 0	-- changes whenever the cache does
local ahOpen = false
local remindedAt = 0

local function cache()
	local db = ns.db()
	db.suffix = db.suffix or {}
	local market = ns.market()
	db.suffix[market] = db.suffix[market] or {}
	return db.suffix[market]
end

local function scans()
	local db = ns.db()
	db.scans = db.scans or {}
	return db.scans
end

function ns.suffixStamp()
	return stamp
end

-- Cached versions of an item, cheapest first, and when they were read.
function ns.variants(id)
	local entry = cache()[id]
	if entry then
		return entry.variants, entry.time
	end
end

-- The item IDs with versions on the AH, from a scan by Auctionator in the
-- last day, or nil.
local function versioned()
	local last = scans()[ns.character()]
	if last and last.browse and time() - last.browse < STALE_HOURS * 3600 then
		return last.versioned
	end
end

-- Whether such a scan saw no version of this item.
function ns.noVersions(id)
	local ids = versioned()
	return ids ~= nil and not ids[id]
end

-- Why the cache needs refreshing, or nil while it's fine.
function ns.suffixNotice()
	local last = scans()[ns.character()]
	local how = " With the AH open, run a full Auctionator scan or type /pb scan."
	if not last then
		return "Random-suffix gear isn't priced yet." .. how
	end
	local hours = math.floor((time() - last.time) / 3600)
	if hours >= STALE_HOURS then
		return "Random-suffix prices are " .. hours .. "h old." .. how
	end
	-- A scan by Auctionator covers every level.
	local gained = UnitLevel("player") - last.level
	if gained >= LEVELS_PAST and not versioned() then
		return "You're " .. gained
			.. " levels past the last suffix scan." .. how
	end
end

function ns.ahOpen()
	return ahOpen or (AuctionHouseFrame and AuctionHouseFrame:IsShown())
end

-- A random-suffix item in scan range that isn't freshly cached, or nil
-- while the client has no data for the item, so it can't tell yet.
local function wanted(id, level, now)
	local _, link, quality, _, minLevel = C_Item.GetItemInfo(id)
	if not link then
		return nil
	end
	minLevel = minLevel or 0
	if minLevel > level + ns.SCAN_AHEAD
			or minLevel < level - ns.SCAN_BELOW then
		return false
	end
	local entry = cache()[id]
	if entry and now - entry.time < REUSE then
		return false
	end
	-- The armour type was already checked when the items were picked
	-- (ns.freshItems), so the verdict is all that's left.
	local random, unusable = ns.verdict(link, quality)
	return random and not unusable
end

-- Cheapest listing of each version, by the name the suffix gives it.
local function addListing(byName, r)
	if not (r and r.itemLink and r.buyoutAmount) or r.containsOwnerItem then
		return
	end
	local name = r.itemLink:match("%[(.-)%]") or r.itemLink
	local v = byName[name]
	local n = r.totalQuantity or 1
	if not v then
		byName[name] = { link = r.itemLink, price = r.buyoutAmount }
		v = byName[name]
		v.count = 0
	end
	v.count = v.count + n
	if r.buyoutAmount < v.price then
		v.link, v.price = r.itemLink, r.buyoutAmount
	end
end

-- Caches the cheapest of each version among an item's listings, which are
-- in the AH's search result format. Returns how many versions there are.
function ns.saveListings(id, listings)
	local byName = {}
	for _, r in ipairs(listings) do
		addListing(byName, r)
	end
	local variants = {}
	for _, v in pairs(byName) do
		variants[#variants + 1] = v
	end
	table.sort(variants, function(a, b) return a.price < b.price end)
	cache()[id] = { time = time(), variants = variants }
	stamp = stamp + 1
	return #variants
end

-- Drops the prices of every item a full scan listed no versions of.
function ns.pruneListings(versioned)
	local items = cache()
	for id in pairs(items) do
		if not versioned[id] then
			items[id] = nil
			stamp = stamp + 1
		end
	end
end

-- Records this character's last scan. browse is when one by Auctionator was
-- last read, and versioned the item IDs it listed versions of, for any
-- class. The counts are only there to look at when a scan goes wrong.
function ns.recordScan(result)
	result.time, result.level = time(), UnitLevel("player")
	scans()[ns.character()] = result
end

local function readListings(key)
	local listings = {}
	local n = C_AuctionHouse.GetNumItemSearchResults(key)
	for i = 1, math.min(n, MAX_RESULTS) do
		listings[#listings + 1] = C_AuctionHouse.GetItemSearchResultInfo(key, i)
	end
	return listings
end

local send, advance, guarded, missed

local function fail(s)
	s.failed = s.failed + 1
	advance(s)
end

local function retry(s)
	s.tries = s.tries + 1
	if s.tries < TRIES then
		return send(s)
	end
	fail(s)
end

local function timedOut(s)
	if not missed(s) then
		retry(s)
	end
end

-- Waits TIMEOUT for an answer; a newer wait or a reply cancels this one.
local function await(s)
	local token = {}
	s.token = token
	C_Timer.After(TIMEOUT, function()
		if scan == s and s.token == token then
			guarded(timedOut, s)
		end
	end)
end

-- Lets the window update its scan button and progress.
local function changed()
	if ns.ui then
		ns.ui:Refresh()
	end
end

function ns.scanning()
	return scan ~= nil
end

local function stop(s, why)
	if scan ~= s then
		return
	end
	scan = nil
	changed()
	-- Until begin() the scan is still picking its items.
	if not s.startedAt then
		return ns.status(string.format("Suffix scan stopped while preparing (%s).", why))
	end
	ns.status(string.format("Suffix scan stopped at %d/%d (%s). /pb scan picks up where it left off.", s.i - 1, #s.ids, why))
end

-- A search or wait that got nothing back. Several in a row, across items,
-- means the AH has stopped answering at all, so the scan stops rather
-- than wait out every item. True once it has stopped.
function missed(s)
	s.misses = s.misses + 1
	if s.misses >= GIVE_UP then
		stop(s, "the AH stopped answering")
		return true
	end
end

-- Runs fn(...) for a timer or event. An error ends the running scan, so it
-- can't stay stuck as running, and goes to the error handler (BugSack).
function guarded(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		if scan then
			stop(scan, "Lua error")
		end
		geterrorhandler()(err)
	end
end

-- Waits for the item key or the throttle. Their events send at once; a
-- timer checks again in case one never comes, up to limit seconds in.
local function later(s, what, limit)
	s.waitStart = s.waitStart or GetTime()
	if GetTime() - s.waitStart > limit then
		s.waitStart = nil
		if not missed(s) then
			fail(s)
		end
		return
	end
	s.waiting = what
	local token = {}
	s.waitToken = token
	C_Timer.After(FALLBACK, function()
		if scan == s and s.waitToken == token then
			guarded(send, s)
		end
	end)
end

-- The AH ignores searches for item keys the client hasn't cached, and
-- for anything sent while it's throttled, so both are waited out.
function send(s)
	if scan ~= s then
		return
	end
	if not ns.ahOpen() then
		return stop(s, "the AH closed")
	end
	s.token, s.waiting, s.waitToken = nil, nil, nil
	if not C_AuctionHouse.GetItemKeyInfo(s.key) then
		return later(s, "key", KEY_WAIT)
	end
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then
		return later(s, "ready", READY_WAIT)
	end
	s.waitStart = nil
	C_AuctionHouse.SendSellSearchQuery(s.key, SORTS, true)
	await(s)
end

-- Items whose data the client never loaded couldn't be checked at all.
-- After an Auctionator full scan that can last until you log out.
local function unloadedNote(s)
	if s.unloaded == 0 then
		return ""
	end
	local items = s.unloaded == 1 and "1 item"
		or (s.unloaded .. " items")
	return string.format(" %s didn't load and couldn't be checked. Type /pb scan again, or log out and back in if it keeps happening.", items)
end

local function summary(s)
	if #s.ids == 0 and s.unloaded > 0 then
		return "nothing scanned." .. unloadedNote(s)
	end
	if #s.ids == 0 then
		return "random-suffix prices for your level are up to date."
	end
	local failed = s.failed > 0
		and (", " .. s.failed .. " didn't answer") or ""
	local again = (s.failed > 0 and s.unloaded == 0)
		and " Type /pb scan to try again." or ""
	return string.format("suffix scan done: %d items, %d versions priced%s.", #s.ids, s.found, failed) .. again .. unloadedNote(s)
end

-- With the window open the plan refreshes itself; otherwise say so.
-- A scan that couldn't price every item isn't recorded, so the window
-- keeps asking for one.
local function complete(s)
	scan = nil
	if s.unloaded == 0 and s.failed == 0 then
		local last = scans()[ns.character()] or {}
		ns.recordScan({ items = #s.ids, versions = s.found,
			empty = s.empty, failed = s.failed,
			browse = last.browse, versioned = last.versioned })
	end
	changed()
	if ns.ui and ns.ui:IsShown() then
		return ns.ui:Plan(summary(s))
	end
	ns.say(summary(s) .. " Type /pb to plan.")
end

-- About how long the rest takes at the pace so far, once a few items
-- give a fair average, or "".
local function left(s, done)
	if done < 3 then
		return ""
	end
	local secs = (GetTime() - s.startedAt) / done * (#s.ids - done)
	if secs >= 90 then
		return string.format(", about %d minutes left", math.ceil(secs / 60))
	end
	return string.format(", about %d seconds left",
		math.max(5, math.ceil(secs / 5) * 5))
end

-- Every item in the window, every quarter in chat.
local function progress(s)
	local done = s.i - 1
	local text = string.format("scanned %d/%d", done, #s.ids) .. left(s, done)
	if ns.ui and ns.ui:IsShown() then
		return ns.ui:SetStatus("Suffix scan: " .. text)
	end
	local step = math.max(1, math.floor(#s.ids / 4))
	if s.i > 1 and s.i <= #s.ids and (s.i - 1) % step == 0 then
		ns.say(text)
	end
end

function advance(s)
	s.i = s.i + 1
	if s.i > #s.ids then
		return complete(s)
	end
	progress(s)
	s.key = C_AuctionHouse.MakeItemKey(s.ids[s.i])
	s.tries, s.waitStart = 0, nil
	-- Asking for an item key starts loading it, so the next few are
	-- ready by their turn.
	for i = s.i + 1, math.min(s.i + PREFETCH, #s.ids) do
		C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(s.ids[i]))
	end
	send(s)
end

local function save(s)
	local versions = ns.saveListings(s.key.itemID, readListings(s.key))
	s.found = s.found + versions
	if versions == 0 then
		s.empty = s.empty + 1
	end
	advance(s)
end

-- Results can arrive empty or in parts: an empty reply is retried, a
-- partial one asks for more until MAX_RESULTS.
local function onResults(itemKey)
	local s = scan
	if not (s and s.token and s.key and itemKey
			and itemKey.itemID == s.key.itemID) then
		return
	end
	s.misses = 0
	if not C_AuctionHouse.HasSearchResults(s.key) then
		return retry(s)
	end
	local n = C_AuctionHouse.GetNumItemSearchResults(s.key)
	if C_AuctionHouse.HasFullItemSearchResults(s.key)
			or n >= MAX_RESULTS then
		return save(s)
	end
	if n == 0 then
		return retry(s)
	end
	C_AuctionHouse.RequestMoreItemSearchResults(s.key)
	await(s)
end

-- Items a plan can use now come before those above your level plus Levels
-- above, each closest to your level first, so a scan stopped early has
-- already priced the items that matter most.
local function order(ids)
	local ahead = tonumber((ns.db().ui or {}).ahead) or 0
	local maxLevel = UnitLevel("player") + ahead
	local levels = {}
	for _, id in ipairs(ids) do
		levels[id] = select(5, C_Item.GetItemInfo(id)) or 0
	end
	table.sort(ids, function(a, b)
		if (levels[a] > maxLevel) ~= (levels[b] > maxLevel) then
			return levels[a] <= maxLevel
		end
		if levels[a] ~= levels[b] then
			return levels[a] > levels[b]
		end
		return a < b
	end)
end

local function onReady()
	if scan and scan.waiting == "ready" then
		send(scan)
	end
end

local function onKey(itemID)
	local s = scan
	if s and s.waiting == "key" and s.key.itemID == itemID then
		send(s)
	end
end

-- The AH dropped a message, maybe this scan's search, so it's sent again
-- now rather than after the timeout. That doesn't count as a try.
local function onDropped()
	if scan and scan.token then
		send(scan)
	end
end

local function begin(s)
	if scan ~= s then
		return
	end
	if #s.ids == 0 then
		return complete(s)
	end
	order(s.ids)
	s.startedAt = GetTime()
	ns.status(string.format("scanning %d random-suffix items. Keep the AH open; /pb stop cancels.", #s.ids))
	advance(s)
end

function ns.scan()
	if scan then
		local done = math.max(0, scan.i - 1)
		return ns.status(string.format("already scanning (%d/%d). /pb stop cancels.", done, #scan.ids))
	end
	if not ns.ahOpen() then
		return ns.status("open the AH first.")
	end
	local missing = ns.missing()
	if missing then
		return ns.status(missing)
	end
	local adb = ns.auctionator()
	local scale = ns.pickScale()
	if not scale then
		return ns.status("no Pawn scale is visible. Show one in /pawn.")
	end
	local ids, age = ns.freshItems(adb, scale)
	if not age then
		return ns.status("no AH data. Run a full Auctionator scan.")
	end
	local s = {
		ids = {}, i = 0, found = 0, empty = 0, failed = 0, unloaded = 0,
		misses = 0,
	}
	scan = s
	changed()
	local level, now = UnitLevel("player"), time()
	local function pick(id)
		if scan ~= s then
			return
		end
		local want = wanted(id, level, now)
		if want == nil then
			s.unloaded = s.unloaded + 1
		elseif want then
			s.ids[#s.ids + 1] = id
		end
	end
	ns.status("preparing the suffix scan...")
	-- An error here would otherwise leave the scan running until /pb stop.
	local ok, err = pcall(ns.loadItems, ids, function()
		ns.each(ids, pick, function() begin(s) end, function()
			if scan == s then
				scan = nil
				changed()
			end
		end)
	end)
	if not ok then
		stop(s, "Lua error")
		geterrorhandler()(err)
	end
end

function ns.stopScan()
	if not scan then
		return ns.status("no scan running.")
	end
	stop(scan, "cancelled")
end

-- Old entries go, and so does a market with none left, such as the
-- realm-only ones from before prices were kept per faction.
local function prune()
	local cutoff = time() - KEEP_DAYS * 86400
	local suffix = ns.db().suffix or {}
	for market, items in pairs(suffix) do
		for id, entry in pairs(items) do
			if entry.time < cutoff then
				items[id] = nil
				stamp = stamp + 1
			end
		end
		if next(items) == nil then
			suffix[market] = nil
		end
	end
end

local function remind()
	if scan or time() - remindedAt < REMIND_EVERY then
		return
	end
	local notice = ns.suffixNotice()
	if notice then
		remindedAt = time()
		ns.say(notice)
	end
end

local SCAN_EVENTS = {
	ITEM_SEARCH_RESULTS_UPDATED = onResults,
	ITEM_SEARCH_RESULTS_ADDED = onResults,
	AUCTION_HOUSE_THROTTLED_SYSTEM_READY = onReady,
	ITEM_KEY_ITEM_INFO_RECEIVED = onKey,
	AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = onDropped,
}

local frame = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "AUCTION_HOUSE_SHOW",
		"AUCTION_HOUSE_CLOSED" }) do
	pcall(frame.RegisterEvent, frame, event)
end
for event in pairs(SCAN_EVENTS) do
	pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, ...)
	if event == "PLAYER_LOGIN" then
		prune()
	elseif event == "AUCTION_HOUSE_SHOW" then
		ahOpen = true
		changed()
		-- After Auctionator's own messages.
		C_Timer.After(2, remind)
	elseif event == "AUCTION_HOUSE_CLOSED" then
		ahOpen = false
		changed()
	elseif SCAN_EVENTS[event] then
		guarded(SCAN_EVENTS[event], ...)
	end
end)
