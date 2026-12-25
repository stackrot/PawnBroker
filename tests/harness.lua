-- PawnBroker under mocked WoW, Pawn and Auctionator APIs, with real scan
-- data. usage: luajit harness.lua <mockdata.lua> <gear.lua> <addon dir>
-- <scenario.lua>. Scenarios drive it with pb(), fire(), run() and the
-- mock clock, and assert on NS (the addon namespace) and PawnBrokerDB.
dofile(arg[1])
local env = {}
local chunk = assert(loadfile(arg[2]))
setfenv(chunk, env)
chunk()
local gear = env.ForeverTuneDB.gear

-- clock and timers
local now, EPOCH, timers, seq = 0, 1762689600, {}, 0
C_Timer = { After = function(d, f)
	seq = seq + 1
	timers[#timers + 1] = { t = now + d, s = seq, f = f }
end }
function run(limit)
	local steps = 0
	while #timers > 0 do
		table.sort(timers, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.s < b.s end)
		local x = table.remove(timers, 1)
		now = math.max(now, x.t)
		x.f()
		steps = steps + 1
		if limit and now >= limit then return end
		assert(steps < 200000, "runaway")
	end
end
function advanceClock(sec) now = now + sec end
function clock() return now end
function GetTime() return now end
-- Each call costs a millisecond, so a frame's batch is a fixed size.
local profiled = 0
function debugprofilestop() profiled = profiled + 1 return profiled end
function time() return EPOCH + math.floor(now) end
function date() return "now" end

-- frames and events
local frames = {}
local function widget()
	local w = { ev = {}, shown = true, text = "", scripts = {} }
	function w.RegisterEvent(self, e) self.ev[e] = true end
	function w.SetScript(self, name, fn)
		self.scripts[name] = fn
		if name == "OnEvent" then self.fn = fn end
	end
	function w.Show(self) self.shown = true end
	function w.Hide(self) self.shown = false end
	function w.IsShown(self) return self.shown end
	function w.SetText(self, t) self.text = t end
	function w.GetText(self) return self.text end
	function w.CreateFontString() return widget() end
	function w.CreateTexture() return widget() end
	function w.GetPortrait() return widget() end
	function w.SetEnabled(self, e) self.enabled = e end
	-- A dropdown: SetupMenu's function fills menu with its radio buttons,
	-- at once if it's showing, then whenever it's shown or opened.
	function w.SetShown(self, s)
		if s and not self.shown and self.generate then self:GenerateMenu() end
		self.shown = s
	end
	function w.SetupMenu(self, generate)
		self.generate = generate
		if self.shown then self:GenerateMenu() end
	end
	function w.GenerateMenu(self)
		self.menu = {}
		self.generate(self, { CreateRadio = function(_, text, isSelected, select, data)
			table.insert(self.menu, { text = text, picked = isSelected(data), pick = function() select(data) end })
		end })
	end
	function w.SetChecked(self, c) self.checked = c and true or false end
	function w.GetChecked(self) return self.checked end
	return setmetatable(w, { __index = function(_, k) if type(k) == "string" and k:match("^%u") then return function() end end end })
end
function CreateFrame(kind, name, parent, template)
	local f = widget()
	f.template = template
	frames[#frames + 1] = f
	if name then _G[name] = f end
	return f
end
UISpecialFrames = {}
GameTooltip = widget()
function GameTooltip_Hide() end
function IsModifiedClick() return false end
ChatFrameUtil = { InsertLink = function(link) LINKED = link end }
PawnIgnoreStatValue = -1000000
function fire(e, ...)
	for _, f in ipairs(frames) do
		if f.ev[e] and f.fn then f.fn(f, e, ...) end
	end
end

-- stats
local W = { INTELLECT = .44, SPIRIT = .066, STAMINA = .1, SPELL_POWER = 1,
	SPELL_DAMAGE_DONE = 1, FIRE_DAMAGE_DONE = .94, FROST_DAMAGE_DONE = .32,
	ARCANE_DAMAGE_DONE = .168, MANA_REGENERATION = .9, ARMOR = .005,
	AGILITY = .05 }
local function norm(stats)
	local out = {}
	for k, v in pairs(stats or {}) do
		k = k:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("RESISTANCE0_NAME", "ARMOR")
		out[k] = v
	end
	return out
end
local function weigh(stats)
	local s = 0
	for k, v in pairs(stats) do s = s + (W[k] or 0) * v end
	return s
end
local function idOf(x)
	return type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
end
local function sufOf(x)
	return type(x) == "string" and tonumber(x:match("item:%d+:0:0:0:0:0:(%d+)")) or nil
end
local SUFFIX = {
	{ "of the Owl", function(k) return { INTELLECT = k, SPIRIT = k } end },
	{ "of the Eagle", function(k) return { INTELLECT = k, STAMINA = k } end },
	{ "of the Bear", function(k) return { STAMINA = k, STRENGTH = k } end },
	{ "of Intellect", function(k) return { INTELLECT = k + 1 } end },
	{ "of the Monkey", function(k) return { AGILITY = k, STAMINA = k } end },
}
local function hasVersions(m)
	for k in pairs(m.stats) do
		if k ~= "ARMOR" and not k:find("RESIST") and k ~= "DAMAGE_PER_SECOND" then return false end
	end
	return true
end
local function isRandom(m)
	return hasVersions(m) and not m.loc:find("WEAPON") and m.loc ~= "INVTYPE_RANGEDRIGHT" and m.loc ~= "INVTYPE_BODY"
end
local function statsOf(link)
	local m = MOCK[idOf(link)]
	local s = {}
	for k, v in pairs(m.stats) do s[k] = v end
	local suf = sufOf(link)
	if suf then
		for k, v in pairs(SUFFIX[suf][2](math.floor(m.lvl / 5) + 1)) do s[k] = (s[k] or 0) + v end
	end
	return s
end
local function nameOf(link)
	local m = MOCK[idOf(link)]
	local suf = sufOf(link)
	return suf and (m.name .. " " .. SUFFIX[suf][1]) or m.name
end
local function vlink(id, suf) return "item:" .. id .. ":0:0:0:0:0:" .. suf .. "|h[" .. nameOf("item:" .. id .. ":0:0:0:0:0:" .. suf) .. "]" end

local EQUIPPED = {}
for slot, g in pairs(gear[2]) do
	EQUIPPED[slot] = { link = "item:" .. idOf(g[1]) .. "|h[" .. (g[1]:match("%[(.-)%]") or "?") .. "]", stats = norm(g[2]) }
end
local EQUIP_LOC = { [15397] = "INVTYPE_2HWEAPON" }

ITEM_MIN_LEVEL = "Requires Level %d"
ITEM_RANDOM_ENCHANT = "<Random enchantment>"
ITEM_UNIQUE, ITEM_UNIQUE_EQUIPPABLE = "Unique", "Unique-Equipped"
Enum = {}
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function GetMoney() return gear[3] end
function UnitLevel() return LEVEL or gear[1] end
function UnitName() return "Tester" end
function GetRealmName() return "Test Realm" end
function UnitFactionGroup() return FACTION or "Alliance", FACTION or "Alliance" end
C_CurrencyInfo = { GetCoinTextureString = function(c) return "<" .. c .. "c>" end }
function geterrorhandler() return function(e) error("addon error: " .. tostring(e), 0) end end
function GetInventoryItemLink(_, slot) return EQUIPPED[slot] and EQUIPPED[slot].link end
C_Item = {
	-- m.class and m.sub, the item class and subclass, are set by the
	-- scenarios that need them.
	GetItemInfoInstant = function(x)
		local id = idOf(x)
		local m = MOCK[id]
		return id, nil, nil, m and m.loc or EQUIP_LOC[id] or "", 1000 + id,
			m and m.class, m and m.sub
	end,
	GetItemInfo = function(x)
		local id = idOf(x)
		if not itemLoaded(id) then return nil end
		local m = MOCK[id]
		if not m then return equippedInfo(id) end
		local link = type(x) == "string" and x or ("item:" .. id .. "|h[" .. m.name .. "]")
		-- Vendors pay a quarter of the AH price unless a scenario sets m.sell.
		return nameOf(link), link, QUALITY[id] or 2, 20, m.lvl, nil, nil, nil, m.loc, nil,
			m.sell or math.floor(m.m / 4)
	end,
	GetItemStats = function(x)
		local out = {}
		for k, v in pairs(statsOf(x)) do
			out[k == "ARMOR" and "RESISTANCE0_NAME" or ("ITEM_MOD_" .. k .. "_SHORT")] = v
		end
		return out
	end,
	IsItemDataCachedByID = function(id) return itemLoaded(idOf(id)) end,
	RequestLoadItemDataByID = function(id)
		id = idOf(id)
		C_Item_Requests = C_Item_Requests + 1
		if LOST[id] then LOST[id] = LOST[id] > 1 and LOST[id] - 1 or nil end
	end,
}
-- UNLOADED[id]: the client never gets the item's data. LOADING[id]: it
-- arrives at that clock time. LOST[id] = n: it arrives with the nth
-- request, as this client drops some. QUALITY[id] overrides the default
-- green.
UNLOADED, LOADING, LOST, QUALITY = {}, {}, {}, {}
function itemLoaded(id)
	return not UNLOADED[id] and not LOST[id]
		and not (LOADING[id] and now < LOADING[id])
end
TOOLTIPS = 0	-- tooltips read, one per item scored
C_TooltipInfo = { GetHyperlink = function(link)
	TOOLTIPS = TOOLTIPS + 1
	local m = MOCK[idOf(link)]
	local lines = { { leftText = nameOf(link) } }
	if m.name:find("Goggles") then
		lines[#lines + 1] = { leftText = "Requires Engineering (100)", leftColor = { r = 1, g = .1, b = .1 } }
	end
	if m.unique then lines[#lines + 1] = { leftText = ITEM_UNIQUE_EQUIPPABLE } end
	if isRandom(m) and not sufOf(link) and not NO_RANDOM_LINE then
		lines[#lines + 1] = { leftText = ITEM_RANDOM_ENCHANT }
	end
	return { lines = lines }
end }

PawnCommon = { Scales = { ['"Classic":MAGE2'] = { Values = {} } } }
function PawnIsScaleVisible() return true end
function PawnGetScaleLocalizedName() return "Mage: Fire" end
-- Like Pawn, nothing for an item without stats, such as the base version
-- of a random-suffix ring.
function PawnGetItemData(link)
	local m = MOCK[idOf(link)]
	local stats = m and statsOf(link)
	return stats and next(stats) and { stats = stats } or nil
end
-- UNREADABLE[slot] = n: the item loads after n reads. STATLESS[slot]: it
-- has loaded but has no stats, so Pawn has nothing for it either.
UNREADABLE, STATLESS = {}, {}
function PawnGetItemDataForInventorySlot(slot)
	local e = EQUIPPED[slot]
	if not e then return nil, false end
	local u = UNREADABLE[slot]
	e.loading = u and u > 0
	if e.loading then UNREADABLE[slot] = u - 1 return nil, true end
	if STATLESS[slot] then return nil, true end
	return { stats = e.stats }, true
end
function equippedInfo(id)
	for _, e in pairs(EQUIPPED) do
		if idOf(e.link) == id and not e.loading then
			return e.link:match("%[(.-)%]"), e.link, 1
		end
	end
end
-- BAGS[n]: links of what's in your backpack. DUAL: you can dual wield.
BAGS = {}
C_Container = {
	GetContainerNumSlots = function(bag) return bag == 0 and #BAGS or 0 end,
	GetContainerItemLink = function(bag, slot) return bag == 0 and BAGS[slot] or nil end,
}
function CanDualWield() return DUAL or false end
function mockLink(id) return "item:" .. id .. "|h[" .. MOCK[id].name .. "]" end
function GetInventoryItemID(_, slot) return EQUIPPED[slot] and idOf(EQUIPPED[slot].link) end
C_Item_Requests = 0
function PawnGetSingleValueFromItem(item) local v = weigh(item.stats) return v, v end
function PawnIsArmorBestTypeForPlayer() return true end

local DB = {}
for id, m in pairs(MOCK) do DB[tostring(id)] = { a = m.a, h = m.h, m = m.m } end
Auctionator = { Database = { db = DB }, API = { v1 = {
	GetAuctionAgeByItemID = function(_, id)
		local newest = -1
		for d in pairs(MOCK[id].h) do newest = math.max(newest, d) end
		return MOCK_TODAY - newest
	end,
	GetAuctionPriceByItemID = function(_, id) return MOCK[id].m end,
	MultiSearch = function() SEARCHES = SEARCHES or {} SEARCHES.loose = true end,
	MultiSearchExact = function() SEARCHES = SEARCHES or {} SEARCHES.exact = true end,
	CreateShoppingList = function(_, name, terms)
		LIST = terms
	end,
} } }

-- Auctionator's message bus, which hands a finished scan's rows on.
local listeners = {}
Auctionator.IncrementalScan = { Events = { ScanStart = "scan_start", ScanComplete = "scan_complete" } }
Auctionator.EventBus = { Register = function(_, listener, names)
	for _, name in ipairs(names) do listeners[name] = listener end
end }

-- auction house
local busyUntil, keyLoaded, results, sends = -1, {}, {}, 0
STATS = { sends = 0, more = 0, dropped = 0 }
NO_SAMPLE = {}
SENT = {}	-- item IDs searched for, in order
local function listings(id)
	local m = MOCK[id]
	if id % 7 == 0 then return {} end
	local out = {}
	for suf = 1, #SUFFIX do
		for j = 1, 2 do
			out[#out + 1] = { itemLink = vlink(id, suf), buyoutAmount = math.floor(m.m * (0.6 + 0.35 * suf) * (j == 1 and 1 or 1.5)), totalQuantity = 1 }
		end
	end
	if id % 5 == 0 then out[#out + 1] = { itemLink = vlink(id, 1), buyoutAmount = 1, totalQuantity = 1, containsOwnerItem = true } end
	table.sort(out, function(a, b) return a.buyoutAmount < b.buyoutAmount end)
	return out
end
-- A full Auctionator scan: a row per version of each item with its lowest
-- price, or one row per item with NO_SUFFIX_KEYS. PLAIN[id]: it has none.
-- only: the one item ID left in a scan that a search cut short.
PLAIN = {}
function browseScan(only)
	local rows = {}
	for id, m in pairs(only and { [only] = MOCK[only] } or MOCK) do
		local bySuffix = {}
		local split = hasVersions(m) and not PLAIN[id] and not NO_SUFFIX_KEYS
		for _, l in ipairs(split and listings(id) or {}) do
			local suf = sufOf(l.itemLink)
			local row = bySuffix[suf]
			if row then
				row.totalQuantity = row.totalQuantity + 1
				row.minPrice = math.min(row.minPrice, l.buyoutAmount)
				row.containsOwnerItem = row.containsOwnerItem or l.containsOwnerItem
			else
				bySuffix[suf] = { itemKey = { itemID = id, itemLevel = 0, itemSuffix = suf, battlePetSpeciesID = 0 }, minPrice = l.buyoutAmount, totalQuantity = 1, containsOwnerItem = l.containsOwnerItem or false }
				rows[#rows + 1] = bySuffix[suf]
			end
		end
		if not split then
			rows[#rows + 1] = { itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = m.m, totalQuantity = 1 }
		end
	end
	listeners.scan_complete:ReceiveEvent("scan_complete", rows)
	return rows
end
-- Auctionator starting a full scan, and the AH's results for it or for a
-- search, as item IDs.
function startScan()
	listeners.scan_start:ReceiveEvent("scan_start")
end
local browse = {}
function browseResults(...)
	browse = {}
	for i, id in ipairs({ ... }) do
		browse[i] = { itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0 } }
	end
	fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end
function moreResults()
	fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {})
end
local dropped = {}
-- Like the client, the AH announces a loaded item key, a free throttle and
-- a dropped message with events, unless NO_AH_EVENTS.
local function announce(delay, e, ...)
	if NO_AH_EVENTS then return end
	local args = { ... }
	C_Timer.After(delay, function() fire(e, unpack(args)) end)
end
C_AuctionHouse = {
	GetBrowseResults = function() return browse end,
	-- NO_SAMPLE[id]: no link for the item's rows until that clock time.
	GetItemKeySampleLink = function(key)
		local at = NO_SAMPLE[key.itemID]
		if at and now < at or not itemLoaded(key.itemID) then return nil end
		return key.itemSuffix > 0 and vlink(key.itemID, key.itemSuffix) or mockLink(key.itemID)
	end,
	MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
	-- An item key loads 0.15 s after it's first asked for.
	GetItemKeyInfo = function(key)
		if KEYS_SILENT then return nil end
		local id = key.itemID
		if not keyLoaded[id] then
			keyLoaded[id] = now + 0.15
			announce(0.15, "ITEM_KEY_ITEM_INFO_RECEIVED", id)
		end
		if now >= keyLoaded[id] then return { itemName = MOCK[id].name } end
	end,
	IsThrottledMessageSystemReady = function() return now >= busyUntil end,
	SendSellSearchQuery = function(key, sorts, sep)
		assert(sorts[1].sortOrder == 4 and sep == true)
		assert(now >= busyUntil, "sent while throttled")
		STATS.sends = STATS.sends + 1
		SENT[#SENT + 1] = key.itemID
		busyUntil = now + 0.3
		announce(0.3, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
		if AH_SILENT then return end
		local id = key.itemID
		-- SILENT_ONE: the first item searched for never answers.
		if SILENT_ONE and not SILENT_ID then SILENT_ID = id end
		if SILENT_ONE and SILENT_ID == id then return end
		if id % 11 == 0 and not dropped[id] then
			dropped[id] = true
			STATS.dropped = STATS.dropped + 1
			announce(0.05, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
			return
		end
		local all = listings(id)
		local first = (id % 3 == 0) and math.ceil(#all / 2) or #all
		results[id] = { all = all, shown = first }
		C_Timer.After(0.2, function() fire("ITEM_SEARCH_RESULTS_UPDATED", key, nil) end)
	end,
	HasSearchResults = function(key) return results[key.itemID] ~= nil end,
	HasFullItemSearchResults = function(key) local r = results[key.itemID] return r.shown >= #r.all end,
	GetNumItemSearchResults = function(key) return results[key.itemID].shown end,
	RequestMoreItemSearchResults = function(key)
		STATS.more = STATS.more + 1
		local r = results[key.itemID]
		r.shown = #r.all
		C_Timer.After(0.2, function() fire("ITEM_SEARCH_RESULTS_ADDED", key) end)
	end,
	GetItemSearchResultInfo = function(key, i) return results[key.itemID].all[i] end,
}
-- Forgets loaded item keys, drops and results, as after a relog.
function resetAH()
	keyLoaded, dropped, results = {}, {}, {}
end

SlashCmdList = {}
local ns = {}
NS = ns
for _, f in ipairs({ "Core.lua", "Suffix.lua", "Browse.lua", "Gear.lua", "Plan.lua", "UI.lua", "Main.lua" }) do
	local c = assert(loadfile(arg[3] .. "/" .. f))
	c("PawnBroker", ns)
end
function pb(msg)
	if VERBOSE then print("===== /pb " .. msg) end
	SlashCmdList.PAWNBROKER(msg)
end
fire("PLAYER_LOGIN")
dofile(arg[4])

