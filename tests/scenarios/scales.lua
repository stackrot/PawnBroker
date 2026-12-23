-- With more than one Pawn scale visible, the window picks which to plan
-- with, for each character.
local FIRE, HEAL = '"Classic":MAGE2', "Healing"
pb("all") run()
assert(not NS.ui.scale.shown, "a picker for one scale")
local header = NS.ui.header.text

PawnCommon.Scales[HEAL] = { Values = {} }
PawnGetScaleLocalizedName = function(name)
	return name == HEAL and "Mage: Healing" or "Mage: Fire"
end
local used
local value = PawnGetSingleValueFromItem
PawnGetSingleValueFromItem = function(item, scale)
	used = scale
	return value(item, scale)
end
pb("all") run()
assert(NS.ui.scale.shown, "no picker for two scales")
assert(used == FIRE and NS.ui.header.text == header, NS.ui.header.text)
local menu = NS.ui.scale.menu
assert(#menu == 2 and menu[1].text == "Mage: Fire" and menu[1].picked
	and not menu[2].picked)

menu[2].pick() run()
assert(used == HEAL, used)
assert(NS.ui.header.text:find("^Mage: Healing, level"), NS.ui.header.text)
assert(PawnBrokerDB.scales["Tester-Test Realm"] == HEAL)
NS.ui.scale:GenerateMenu()
assert(NS.ui.scale.menu[2].picked and not NS.ui.scale.menu[1].picked)

-- Another character still starts on the first scale.
local name = UnitName
UnitName = function() return "Alt" end
assert(NS.pickScale() == FIRE)
UnitName = name

-- Hiding the picked scale in Pawn moves the dropdown to the one in use.
PawnCommon.Scales.Third = { Values = {} }
PawnIsScaleVisible = function(s) return s ~= HEAL end
pb("all") run()
assert(NS.ui.scale.shown and NS.ui.scale.menu[1].picked, "stale dropdown")
PawnCommon.Scales.Third = nil
pb("all") run()
assert(used == FIRE and not NS.ui.scale.shown, used)

-- Junk in the saved choice is dropped.
PawnBrokerDB = { scales = { ["Tester-Test Realm"] = 5, other = "x" } }
assert(NS.pickScale() == FIRE)
assert(PawnBrokerDB.scales["Tester-Test Realm"] == nil)
