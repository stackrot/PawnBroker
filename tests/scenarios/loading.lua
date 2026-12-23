-- The client drops some requests for item data, and answers others before
-- the data is there. A plan waits until the items are cached, asking
-- again for the ones that aren't, and gives up once nothing arrives.
local function skipped()
	return NS.ui.notes.text:find("didn't load") ~= nil
end

-- Every first request is lost, and one item needs a fourth.
for id in pairs(MOCK) do LOST[id] = 2 end
LOST[892] = 4	-- Gnoll Casting Gloves
pb("all") run()
assert(not skipped(), NS.ui.notes.text)

-- One item is there at once and the rest take 2 s: the plan waits.
local at = clock() + 2
for id in pairs(MOCK) do LOADING[id] = id ~= 892 and at or nil end
pb("all") run()
assert(clock() >= at and not skipped(), NS.ui.notes.text)
LOADING = {}

-- Items that never load are given up on, and asked for again next time.
for id in pairs(MOCK) do UNLOADED[id] = true end
local start = clock()
pb("all") run()
assert(skipped(), NS.ui.notes.text)
assert(clock() - start < 4, "waited " .. (clock() - start) .. "s")
local before = C_Item_Requests
pb("all")
assert(C_Item_Requests - before >= 100, "the next plan didn't ask again")
run()

-- A load that gave up doesn't keep its run alive.
local weak = setmetatable({}, { __mode = "v" })
local called = false
do
	local job = {}
	weak.job = job
	NS.loadItems({ 892 }, function() called = job ~= nil end)
end
run()
collectgarbage()
collectgarbage()
assert(called, "done wasn't called")
assert(weak.job == nil, "a finished load still holds its run")
