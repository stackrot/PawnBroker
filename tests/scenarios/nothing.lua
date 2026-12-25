-- A plan that buys nothing empties the shopping list, so the last plan's
-- items don't stay on it.
pb("") run()
assert(#LIST > 0)
pb("1c") run()
assert(NS.ui.rows[1].title.text == NS.NOTHING, NS.ui.rows[1].title.text)
assert(#LIST == 0, #LIST .. " old items left")
assert(NS.ui.notes.text:find("emptied"), NS.ui.notes.text)
