-- The planner: scores every wearable item in the latest Auctionator scan
-- with a Pawn scale, compares it with what you own, and picks the
-- buys with the largest total Pawn gain that fit the budget: at most one
-- item a slot, with rings, trinkets and one-handers also bought in pairs. Random-suffix items are priced per version from
-- the suffix cache. Results go to the window, to an Auctionator
-- shopping list and, as plain text, to PawnBrokerDB.report.

local _, ns = ...

local BANDS = 5000	-- price bands the knapsack keeps a plan for
local GEAR_TRIES = 100	-- 0.1 s waits for Pawn to read your gear
local OVER_BUDGET = 5	-- out-of-budget items worth mentioning
local NEAR_MAX = 8	-- near-vendor alternatives worth mentioning
local REUSE = 120	-- seconds a run's scored items serve a quick re-plan
local UNREAD_MAX = 0.1	-- share of the items that can fail to load

-- The plan's title when it buys nothing, in the window and the report.
ns.NOTHING = "Nothing in the scan beats your gear within budget."
local NOTHING_LOADED = "Nothing that loaded beats your gear within budget."

local busy = false
local queued	-- the latest plan asked for while busy
local last	-- the last full run's context, inputs and time

local function count(ctx, why)
	ctx.skipped[why] = (ctx.skipped[why] or 0) + 1
end

-- Whether Pawn shows this scale's upgrades for one-handed (set 1) or
-- two-handed (set 2) items, which is a box in its scale window.
local function showsWeapons(scale, set)
	return type(PawnGetShowUpgradesForWeapons) ~= "function"
		or PawnGetShowUpgradesForWeapons(scale, set) ~= false
end

local function hidden(ctx, loc)
	if ns.GROUPS[loc] ~= "Weapon" then
		return false
	end
	return not ctx.shows[loc == "INVTYPE_2HWEAPON" and 2 or 1]
end

-- Pawn's score for link, how much it adds to what you own and the value of
-- what it replaces. The last two are nil when it only helps as half of a
-- pair, and all three when it can't help at all. That's most items, so
-- this runs before anything is built for them.
local function upgrade(ctx, link, loc)
	local item = PawnGetItemData(link)
	if not item then
		-- Pawn gives nothing for a loaded item without stats either.
		if not C_Item.GetItemInfo(link) then
			count(ctx, "unread")
		end
		return nil
	end
	if hidden(ctx, loc) or not PawnIsArmorBestTypeForPlayer(item) then
		return nil
	end
	local value = ns.score(item, ctx.scale)
	local gain, beat = ns.gain(ctx.base, loc, value)
	-- Pawn ignores anything less than half a percent better.
	if gain and gain > 0 and gain > beat * 0.005 then
		return value, gain, beat
	end
	if ns.couldPair(ctx.base, loc, value) then
		return value
	end
end

-- Adds o (id, unique, level, name, link, search, price, vendor, listed) as
-- an item worth buying, given what upgrade said of it. Its net cost is what
-- it costs once it's sold back to a vendor.
local function offer(ctx, o, loc, value, gain, beat)
	o.value, o.gain, o.beat, o.group = value, gain, beat, ns.GROUPS[loc]
	o.hold = o.group == "Weapon" and ns.hands(ctx.base, loc) or nil
	o.net = o.price - o.vendor
	ctx.groups[o.group] = ctx.groups[o.group] or {}
	table.insert(ctx.groups[o.group], o)
end

local function inScanRange(ctx, level)
	return level >= ctx.level - ns.SCAN_BELOW
		and level <= ctx.level + ns.SCAN_AHEAD
end

-- Each cached version of a random-suffix item is its own option. The
-- shopping list searches the base name, which finds every version.
local function offerVariants(ctx, id, unique, loc, level, vendor)
	local variants, read = ns.variants(id)
	if not variants then
		if inScanRange(ctx, level) then
			ctx.unscanned = ctx.unscanned + 1
		end
		return
	end
	ctx.suffixRead = math.min(ctx.suffixRead or read, read)
	local base = C_Item.GetItemInfo(id)
	for _, v in ipairs(variants) do
		local value, gain, beat = upgrade(ctx, v.link, loc)
		if value then
			offer(ctx, {
				id = id, unique = unique, level = level,
				name = v.link:match("%[(.-)%]") or base, link = v.link,
				search = base, price = v.price, vendor = vendor,
				listed = v.count,
			}, loc, value, gain, beat)
		end
	end
end

local function consider(ctx, id)
	local name, link, quality, _, level, _, _, _, loc, _, sell =
		C_Item.GetItemInfo(id)
	if not link then
		return count(ctx, "unread")
	end
	level = level or 0
	if level > ctx.maxLevel then
		return
	end
	local random, unusable, unique = ns.verdict(link, quality)
	if unusable then
		return count(ctx, "unusable")
	end
	if unique and ctx.base.ids[id] then
		return
	end
	-- Plain armour looks like it's missing a suffix, but not once a scan has
	-- listed it without one. Any other item without versions has sold out.
	if random and not ns.variants(id) and ns.noVersions(id) then
		if random ~= "guess" then
			return
		end
		random = false
	end
	if random then
		return offerVariants(ctx, id, unique, loc, level, sell or 0)
	end
	local price = Auctionator.API.v1.GetAuctionPriceByItemID(ns.ADDON, id)
	if not price then
		return
	end
	local value, gain, beat = upgrade(ctx, link, loc)
	if value then
		offer(ctx, {
			id = id, unique = unique, level = level,
			name = name, link = link, search = '"' .. name .. '"',
			price = price, vendor = sell or 0,
			listed = ns.listed(ctx.db, id),
		}, loc, value, gain, beat)
	end
end

-- Cheapest first, dropping anything a cheaper option already beats, so
-- the strongest option is always last. Cost is the price, or the net cost
-- when planning by net cost.
local function frontier(options)
	table.sort(options, function(a, b)
		if a.cost ~= b.cost then
			return a.cost < b.cost
		end
		return a.gain > b.gain
	end)
	local kept, best = {}, 0
	for _, o in ipairs(options) do
		if o.gain > best then
			kept[#kept + 1] = o
			best = o.gain
		end
	end
	return kept
end

local function beats(gain, plan)
	return not plan or gain > plan.gain
end

-- Each plan so far with and without one of the options, cheapest first
-- and dropping any that a cheaper one matches. Only the best plan in each
-- price band is kept, which bounds how many the next group has to try.
local function extend(plans, options, budget, band)
	local best = {}
	for _, plan in ipairs(plans) do
		local at = math.floor(plan.cost / band)
		if beats(plan.gain, best[at]) then
			best[at] = plan
		end
		for _, o in ipairs(options) do
			local cost, gain = plan.cost + o.cost, plan.gain + o.gain
			if cost > budget then
				break
			end
			at = math.floor(cost / band)
			if beats(gain, best[at]) then
				best[at] = { cost = cost, gain = gain, option = o,
					from = plan }
			end
		end
	end
	local kept = {}
	for at = 0, BANDS do
		if best[at] and beats(best[at].gain, kept[#kept]) then
			kept[#kept + 1] = best[at]
		end
	end
	return kept
end

-- Multiple-choice knapsack: at most one option per group, total cost
-- within budget, total gain as high as possible.
local function knapsack(groups, budget)
	local band = math.max(1, budget / BANDS)
	local plans = { { cost = 0, gain = 0 } }
	for _, options in ipairs(groups) do
		plans = extend(plans, options, budget, band)
	end
	local chosen, plan = {}, plans[#plans]
	while plan.option do
		chosen[#chosen + 1] = plan.option
		plan = plan.from
	end
	return chosen
end

local function strongest(groups)
	local chosen = {}
	for _, options in ipairs(groups) do
		chosen[#chosen + 1] = options[#options]
	end
	return chosen
end

-- The items of the strongest option per group that the plan didn't take,
-- without any it buys anyway.
local function overBudget(groups, taken)
	local best, over = strongest(groups), {}
	table.sort(best, function(a, b) return a.gain > b.gain end)
	for _, option in ipairs(best) do
		for _, row in ipairs(option.rows) do
			if not taken[row.item or row] and #over < OVER_BUDGET then
				over[#over + 1] = row
			end
		end
	end
	return over
end

-- Upgrades within the budget that cost at most ctx.near once sold to a
-- vendor: the best one per slot group, unless the plan already buys it.
local function nearVendor(ctx, taken)
	if not ctx.near then
		return {}
	end
	local near = {}
	for _, items in pairs(ctx.groups) do
		local best
		for _, o in ipairs(items) do
			if o.gain and o.net <= ctx.near
					and (not ctx.budget or o.cost <= ctx.budget)
					and (not best or o.gain > best.gain) then
				best = o
			end
		end
		if best and not taken[best] then
			near[#near + 1] = best
		end
	end
	table.sort(near, function(a, b) return a.gain > b.gain end)
	for i = #near, NEAR_MAX + 1, -1 do
		near[i] = nil
	end
	return near
end

-- "+454%" against what the slot holds. Pawn scores an item with only a use
-- or equip effect 0, so a slot that scores 0 isn't always empty.
function ns.percent(o)
	if o.beat <= 0 then
		return "nothing to beat"
	end
	return string.format("+%d%%", math.floor(o.gain / o.beat * 100 + 0.5))
end

local function describe(o)
	local gain = o.with and ("with " .. o.with) or ("(" .. ns.percent(o) .. ")")
	return string.format("%s: %s %s, net %s, +%.1f Pawn %s, req %d%s",
		o.group, o.name, ns.money(o.price), ns.netText(o, ns.money), o.gain,
		gain, o.level, o.listed and (", " .. o.listed .. " listed") or "")
end

local function header(ctx)
	local ahead = ctx.maxLevel > ctx.level
		and (", items up to " .. ctx.maxLevel) or ""
	local budget = ctx.budget and ns.money(ctx.budget) or "unlimited"
	local age = ctx.age == 0 and "today's AH scan"
		or (ctx.age .. "-day-old AH scan")
	return string.format("%s, level %d%s, %sbudget %s, %s.",
		ns.scaleLabel(ctx.scale),
		ctx.level, ahead, ctx.net and "net " or "", budget, age)
end

local function unreadLine(base)
	local names = {}
	for _, link in ipairs(base.unread) do
		names[#names + 1] = link:match("%[(.-)%]") or link
	end
	if #names > 0 then
		local slots = #names == 1 and "that slot" or "those slots"
		return "Pawn couldn't read your " .. table.concat(names, ", ")
			.. ", so the plan treats " .. slots .. " as empty."
	end
end

local function bagLine(base)
	local names = {}
	for _, link in ipairs(base.better) do
		names[#names + 1] = link:match("%[(.-)%]") or link
	end
	if #names > 0 then
		return "Better than what you wear and already in your bags: "
			.. table.concat(names, ", ") .. ". The plan only buys what beats that."
	end
end

-- What to say when too much of the AH didn't load to trust the plan, or
-- nil when enough did.
local function incompleteLine(ctx)
	local unread = ctx.skipped.unread or 0
	if unread > #ctx.ids * UNREAD_MAX then
		return string.format("Plan incomplete: %d of %d items didn't load. Press Plan to try again.",
			unread, #ctx.ids)
	end
end

local function skippedLine(ctx)
	local parts = {}
	if ctx.skipped.unusable then
		parts[#parts + 1] = ctx.skipped.unusable .. " you can't use yet"
	end
	local unread = ctx.skipped.unread
	if unread and not incompleteLine(ctx) then
		parts[#parts + 1] = unread .. " that didn't load (plan again)"
	end
	if #parts > 0 then
		return "Skipped " .. table.concat(parts, ", ") .. "."
	end
end

local function suffixLine(ctx)
	if ctx.unscanned > 0 then
		return ctx.unscanned .. " random-suffix items for your level aren't priced yet. Run a full Auctionator scan, or Scan suffixes, with the AH open."
	end
	local notice = ns.suffixNotice()
	if notice or not ctx.suffixRead then
		return notice
	end
	local hours = math.floor((time() - ctx.suffixRead) / 3600)
	local age = hours < 1 and "under an hour" or ("up to " .. hours .. "h")
	return "Random-suffix prices from the suffix scan, " .. age .. " old."
end

local function shoppingList(chosen)
	local terms, seen = {}, {}
	for _, o in ipairs(chosen) do
		if not seen[o.search] then
			seen[o.search] = true
			terms[#terms + 1] = o.search
		end
	end
	Auctionator.API.v1.CreateShoppingList(ns.ADDON, ns.ADDON, terms)
end

-- "Buy 2 for 1g 40s (net 1g 5s), +24.3 Pawn", led by the net cost when the
-- plan was made by it. money is ns.money or ns.coins.
function ns.buyLine(r, money)
	local total, net = money(r.total), ns.netText({ net = r.net }, money)
	if r.byNet then
		return string.format("Buy %d for %s net (%s up front), +%.1f Pawn",
			#r.chosen, net, total, r.gain)
	end
	return string.format("Buy %d for %s (net %s), +%.1f Pawn", #r.chosen,
		total, net, r.gain)
end

-- A plain-text copy of the plan for PawnBrokerDB.report, readable from the
-- saved variables file after a /reload.
local function plainLines(r)
	local out = { r.header }
	if #r.chosen == 0 then
		out[#out + 1] = r.nothing
	else
		out[#out + 1] = ns.buyLine(r, ns.money) .. ":"
	end
	for _, o in ipairs(r.chosen) do
		out[#out + 1] = "  " .. describe(o)
	end
	if #r.over > 0 then
		out[#out + 1] = "Better, but over budget:"
	end
	for _, o in ipairs(r.over) do
		out[#out + 1] = "  " .. describe(o)
	end
	if #r.near > 0 then
		out[#out + 1] = string.format("Near vendor price (net %s or less):",
			ns.money(r.nearLimit))
	end
	for _, o in ipairs(r.near) do
		out[#out + 1] = "  " .. describe(o)
	end
	for _, note in ipairs(r.notes) do
		out[#out + 1] = note
	end
	return out
end

local function report(ctx, groups, options)
	local r = { header = header(ctx), chosen = {}, nearLimit = ctx.near,
		byNet = ctx.net, incomplete = incompleteLine(ctx), notes = {},
		total = 0, net = 0, gain = 0 }
	r.nothing = r.incomplete and NOTHING_LOADED or ns.NOTHING
	local taken = {}
	for _, option in ipairs(options) do
		r.gain = r.gain + option.gain
		for _, o in ipairs(option.rows) do
			r.chosen[#r.chosen + 1] = o
			taken[o.item or o] = true
			r.total, r.net = r.total + o.price, r.net + o.net
		end
	end
	r.over, r.near = overBudget(groups, taken), nearVendor(ctx, taken)
	local function note(text)
		r.notes[#r.notes + 1] = text
	end
	if ctx.net and r.total > GetMoney() then
		note(string.format("That plan needs %s up front; you carry %s.",
			ns.money(r.total), ns.money(GetMoney())))
	end
	note(r.incomplete)
	note(unreadLine(ctx.base))
	note(bagLine(ctx.base))
	note(suffixLine(ctx))
	note(skippedLine(ctx))
	if r.incomplete then
		note('Auctionator shopping list "' .. ns.ADDON .. '" left as it was.')
	else
		shoppingList(r.chosen)
		note('Auctionator shopping list "' .. ns.ADDON .. '" '
			.. (#r.chosen > 0 and "updated." or "emptied."))
	end
	ns.db().report = { time = date("%Y-%m-%d %H:%M"),
		lines = plainLines(r) }
	ns.ui:ShowPlan(r)
end

-- What a plan could buy from one group: each upgrade by itself, and every
-- two worth wearing together.
local function optionsFor(ctx, group, items)
	table.sort(items, function(a, b)
		if a.cost ~= b.cost then
			return a.cost < b.cost
		end
		return a.value > b.value
	end)
	local options = {}
	if group == "Weapon" or ns.PAIRED[group] then
		options = ns.pairOptions(ctx.base, group, items)
	end
	for _, o in ipairs(items) do
		if o.gain then
			options[#options + 1] = { cost = o.cost, gain = o.gain,
				rows = { o } }
		end
	end
	return frontier(options)
end

local function finish(ctx)
	busy = false
	local groups = {}
	for group, items in pairs(ctx.groups) do
		for _, o in ipairs(items) do
			o.cost = ctx.net and math.max(0, o.net) or o.price
		end
		groups[#groups + 1] = optionsFor(ctx, group, items)
	end
	local chosen = ctx.budget and knapsack(groups, ctx.budget)
		or strongest(groups)
	table.sort(chosen, function(a, b) return a.gain > b.gain end)
	report(ctx, groups, chosen)
end

-- Builds the run's context, or returns nil and the reason it can't start.
local function prepare(opts)
	local missing = ns.missing()
	if missing then
		return nil, missing
	end
	local db = ns.auctionator()
	local scale = ns.pickScale()
	if not scale then
		return nil, "no Pawn scale is visible. Show one in /pawn."
	end
	local ids, age = ns.freshItems(db, scale)
	if not age then
		return nil, "no AH data. Run a full Auctionator scan first."
	end
	local level = UnitLevel("player")
	return {
		db = db, scale = scale,
		ids = ids, age = age, level = level,
		maxLevel = level + opts.ahead, budget = opts.budget,
		near = opts.near, net = opts.net,
		shows = { showsWeapons(scale, 1), showsWeapons(scale, 2) },
		groups = {}, skipped = {}, unscanned = 0,
	}
end

-- Pawn reads an item only once the client has cached it, which can lag
-- a login or a gear change, so this waits up to GEAR_TRIES tenths of a
-- second before treating any slot it still can't read as empty.
local function readGear(ctx, tries, done)
	local ok, err = pcall(function()
		ctx.base = ns.readWorn(ctx.scale)
	end)
	if not ok then
		busy = false
		return geterrorhandler()(err)
	end
	if #ctx.base.unread == 0 or tries >= GEAR_TRIES then
		return done()
	end
	C_Timer.After(0.1, function() readGear(ctx, tries + 1, done) end)
end

local function loadGear()
	for slot = 1, 18 do
		local id = GetInventoryItemID("player", slot)
		if id then
			C_Item.RequestLoadItemDataByID(id)
		end
	end
end

-- For the window only, as in chat this would be a line every step.
local function loading(loaded, total)
	if not ns.ui:IsShown() then
		return
	end
	ns.status(string.format("loading item data %d/%d...", loaded, total))
end

-- What scoring depends on apart from prices. A change here means
-- scoring again rather than re-planning from the last run.
local function inputs(opts)
	local scale = ns.pickScale()
	local parts = { UnitLevel("player"), opts.ahead, scale or "",
		ns.suffixStamp(), ns.lastFullScan() }
	for set = 1, 2 do
		parts[#parts + 1] = tostring(scale and showsWeapons(scale, set))
	end
	local values = scale and PawnCommon.Scales[scale].Values or {}
	for stat, value in pairs(values) do
		parts[#parts + 1] = stat .. "=" .. tostring(value)
	end
	for slot = 1, 18 do
		parts[#parts + 1] = GetInventoryItemLink("player", slot) or ""
	end
	for _, link in ipairs(ns.bagGear()) do
		parts[#parts + 1] = link
	end
	return table.concat(parts, "|")
end

-- A new budget, net cost or near-vendor limit only changes the final
-- pick, so a recent run's scored items do. Prices from AH searches made
-- since then show at the next full plan.
local function replan(opts)
	if not last or GetTime() - last.at > REUSE
			or inputs(opts) ~= last.inputs then
		return false
	end
	local ctx = last.ctx
	ctx.budget, ctx.net, ctx.near = opts.budget, opts.net, opts.near
	finish(ctx)
	return true
end

-- Scores what's in your bags, which with what you wear is what the AH's
-- items are then scored against.
local function scoreAll(ctx, done)
	local function failed()
		busy = false
	end
	ns.each(ns.bagGear(), function(link)
		if not ns.addBagged(ctx.base, link, ctx.scale, ctx.maxLevel) then
			count(ctx, "unread")
		end
	end, function()
		ns.settle(ctx.base)
		ns.each(ctx.ids, function(id) consider(ctx, id) end, done, failed)
	end, failed)
end

-- A plan asked for while another is scoring runs in its place once the
-- scores are in, from those scores if they still hold.
local function run(opts, quick)
	if busy then
		queued = opts
		return ns.status("still working on the last plan. This one is next.")
	end
	if quick and replan(opts) then
		return
	end
	local ctx, err = prepare(opts)
	if not ctx then
		return ns.status(err)
	end
	local key = inputs(opts)
	busy, queued = true, nil
	ns.status(string.format("checking %d items...", #ctx.ids))
	-- Gear and item data load side by side; scoring starts once both are.
	local waiting = 2
	local function ready()
		waiting = waiting - 1
		if waiting > 0 then
			return
		end
		scoreAll(ctx, function()
			last = not incompleteLine(ctx)
				and { ctx = ctx, inputs = key, at = GetTime() } or nil
			if queued then
				busy = false
				return run(queued, true)
			end
			finish(ctx)
		end)
	end
	-- An error here would otherwise leave busy set until a /reload.
	local ok, e = pcall(function()
		loadGear()
		local items = ns.bagGear()
		for _, id in ipairs(ctx.ids) do
			items[#items + 1] = id
		end
		ns.loadItems(items, ready, loading)
	end)
	if not ok then
		busy = false
		return geterrorhandler()(e)
	end
	readGear(ctx, 0, ready)
end

-- "1g50s" as copper, or nil when word isn't an amount like that.
function ns.copper(word)
	if word == "" or word:gsub("%d+[gsc]", "") ~= "" then
		return nil
	end
	local g = tonumber(word:match("(%d+)g")) or 0
	local s = tonumber(word:match("(%d+)s")) or 0
	local c = tonumber(word:match("(%d+)c")) or 0
	return g * 10000 + s * 100 + c
end

-- "", "1g50s", "1g 50s", "all +2", "net": the budget defaults to the gold
-- you carry, "all" lifts it, +N includes items up to N levels above yours,
-- and "net" plans by net cost (what's left after selling the items to a
-- vendor).
function ns.parse(msg)
	local opts = { ahead = 0, budget = GetMoney() }
	local amount = 0
	for word in msg:lower():gmatch("%S+") do
		local ahead = word:match("^%+(%d+)$")
		local copper = ns.copper(word)
		if ahead then
			opts.ahead = tonumber(ahead)
		elseif word == "all" then
			opts.budget = nil
		elseif word == "net" then
			opts.net = true
		elseif copper then
			amount = amount + copper
			opts.budget = amount
		else
			return nil
		end
	end
	return opts
end

-- quick: re-plan from the last run's scored items when nothing they
-- depend on has changed.
function ns.plan(opts, quick)
	run(opts, quick)
end
