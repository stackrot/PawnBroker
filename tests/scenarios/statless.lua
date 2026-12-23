-- Pawn gives nothing for an item without stats, such as a trinket that
-- only has a use effect. It loaded, so planning again won't change it and
-- the notes don't count it as not loaded.
NO_RANDOM_LINE = true
MOCK[892].stats, QUALITY[892] = {}, 3	-- Gnoll Casting Gloves
pb("all") run()
assert(not NS.ui.notes.text:find("didn't load"), NS.ui.notes.text)

-- One that really didn't load still counts.
UNLOADED[892] = true
pb("all") run()
assert(NS.ui.notes.text:find("1 that didn't load"), NS.ui.notes.text)
