-- The window's controls come back from PawnBrokerDB.ui at login. The game
-- loads saved variables after the addon's files, so the harness's first
-- PLAYER_LOGIN saw an empty table.
PawnBrokerDB = { ui = { budget = "1g50s", ahead = "2", net = true } }
fire("PLAYER_LOGIN")
local ui = NS.ui
assert(ui.budget:GetText() == "1g50s", ui.budget:GetText())
assert(ui.ahead:GetText() == "2", ui.ahead:GetText())
assert(ui.net:GetChecked(), "net cost unchecked")
-- The Plan button plans from them and keeps them.
ui:Plan() run()
assert(PawnBrokerDB.ui.budget == "1g50s", PawnBrokerDB.ui.budget)
assert(PawnBrokerDB.ui.ahead == "2" and PawnBrokerDB.ui.net == true)
