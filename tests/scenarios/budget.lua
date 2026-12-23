-- The budget box and /pb take an amount written with or without spaces.
local function budget()
	return NS.ui.header.text:match("budget (.-), ")
end
pb("1g50s") run()
assert(budget() == "1g 50s", budget())
pb("1g 50s") run()
assert(budget() == "1g 50s", budget())
assert(NS.ui.budget:GetText() == "1g 50s", NS.ui.budget:GetText())
NS.ui.budget:SetText("1g 2s 3c")
NS.ui:Plan() run()
assert(budget() == "1g 2s 3c", budget())
pb("+1 1g 50s net") run()
assert(budget() == "1g 50s", budget())
