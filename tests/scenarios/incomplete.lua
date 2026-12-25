-- When much of the AH doesn't load, the plan says it's incomplete, leaves
-- the shopping list alone and isn't kept for a quick re-plan.
pb("") run()
assert(NS.ui.status.text == "Plan ready.", NS.ui.status.text)
local list = LIST
assert(#list > 0)

local n = 0
for id in pairs(MOCK) do
	n = n + 1
	UNLOADED[id] = n % 3 > 0 or nil
end
pb("") run()
assert(NS.ui.status.text == "Plan incomplete.", NS.ui.status.text)
assert(NS.ui.notes.text:find("^Plan incomplete: %d+ of %d+ items didn't load"),
	NS.ui.notes.text)
assert(LIST == list, "shopping list replaced")
assert(NS.ui.notes.text:find("left as it was"), NS.ui.notes.text)
assert(table.concat(PawnBrokerDB.report.lines, "\n"):find("\nPlan incomplete"))

-- A finished suffix scan's status doesn't hide it.
NS.ui:Plan("Suffix scan done.") run()
assert(NS.ui.notes.text:find("^Plan incomplete"), NS.ui.notes.text)

-- With nothing to buy it doesn't speak for the whole scan.
pb("1c") run()
assert(NS.ui.rows[1].title.text:find("^Nothing that loaded"),
	NS.ui.rows[1].title.text)

-- A new budget scores again, now that the items load.
UNLOADED = {}
NS.ui.budget:SetText("all")
NS.ui.budget.scripts.OnEnterPressed(NS.ui.budget)
run()
assert(NS.ui.status.text == "Plan ready.", NS.ui.status.text)
assert(LIST ~= list and #LIST > 0)

-- A few that never load don't spoil a plan.
UNLOADED[892] = true
pb("") run()
assert(NS.ui.status.text == "Plan ready.", NS.ui.status.text)
