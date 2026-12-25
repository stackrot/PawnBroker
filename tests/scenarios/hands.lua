-- Pawn's "Don't show upgrades" boxes for one-handed and two-handed items
-- keep those out of the plan. Ticking one scores everything again.
local hide = {}
function PawnGetShowUpgradesForWeapons(_, set) return not hide[set] end
local function weapons()
	local one, two = 0, 0
	for _, r in ipairs(NS.ui.rows) do
		local o = r.shown and r.option
		if o and o.group == "Weapon" then
			local loc = MOCK[o.id].loc
			if loc == "INVTYPE_2HWEAPON" then
				two = two + 1
			else
				one = one + 1
			end
		end
	end
	return one, two
end
local function replan()
	NS.ui.budget.scripts.OnEnterPressed(NS.ui.budget)
	run()
	return weapons()
end
pb("all +10") run()
local _, two = weapons()
assert(two > 0, "no two-hander to hide")
hide = { [2] = true }
local one
one, two = replan()
assert(two == 0 and one > 0, one .. " one-handed, " .. two .. " two-handed")
hide = { true, true }
one, two = replan()
assert(one == 0 and two == 0, one .. " one-handed, " .. two .. " two-handed")

-- A Pawn without the boxes hides nothing.
PawnGetShowUpgradesForWeapons = nil
one, two = replan()
assert(two > 0)
