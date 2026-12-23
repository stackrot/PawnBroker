-- A plan asked for while another is still scoring isn't lost: the latest
-- one is shown once the scores are in, without scoring everything twice.
local ui = NS.ui
ui.budget:SetText("20s") ui:Plan()
ui.budget:SetText("5s") ui:Plan()
ui.budget:SetText("all") ui:Plan()
assert(ui.status.text:find("This one is next"), ui.status.text)
run()
assert(ui.header.text:find("budget unlimited"), ui.header.text)
assert(ui.status.text == "Plan ready.", ui.status.text)
local first = TOOLTIPS
ui:Plan() run()
assert(first <= TOOLTIPS - first, "the queued plan scored everything again")

-- A suffix scan that finishes mid-plan changes the prices, so the plan it
-- asks for scores again and keeps the scan's result in the status line.
fire("AUCTION_HOUSE_SHOW")
local real, asked = NS.variants, false
NS.variants = function(id)
	if not asked then
		asked = true
		NS.suffixStamp = function() return "new prices" end
		ui:Plan("Suffix scan done.")
	end
	return real(id)
end
local before = TOOLTIPS
ui:Plan() run()
assert(asked and TOOLTIPS - before > first, "the new prices weren't used")
assert(ui.status.text == "Suffix scan done.", ui.status.text)
