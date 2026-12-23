-- The scan prices what a plan can use first: items up to your level, then
-- the ones above it.
fire("AUCTION_HOUSE_SHOW") run()
NS.ui.budget:SetText("") NS.ui.ahead:SetText("")
pb("scan") run()
assert(NS.ui.status.text:find("^Suffix scan done"), NS.ui.status.text)
local level = UnitLevel()
local function rank(id)
	return MOCK[id].lvl > level and 2 or 1
end
local last, seen = 0, {}
for _, id in ipairs(SENT) do
	if not seen[id] then
		seen[id] = true
		assert(rank(id) >= last, "item " .. id .. " searched out of order")
		last = rank(id)
	end
end
assert(last == 2, "no items above your level were scanned")
