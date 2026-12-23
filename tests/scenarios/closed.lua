-- Closing the window while items load: the plan still finishes and saves
-- its report, but the window stays closed and chat stays quiet.
local said = {}
local real = print
print = function(msg) said[#said + 1] = msg end
local n = 0
for id in pairs(MOCK) do
	n = n + 1
	LOADING[id] = clock() + n / 50
end
pb("all")
NS.ui:Hide()
run()
print = real
assert(PawnBrokerDB.report and #PawnBrokerDB.report.lines > 1, "no plan")
assert(not NS.ui:IsShown(), "the window came back")
assert(#said == 0, #said .. " lines in chat, first: " .. tostring(said[1]))
