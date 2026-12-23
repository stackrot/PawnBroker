-- A budget of exactly what the best item for every slot costs buys all of
-- them, whatever the amount rounds to, and a copper less doesn't.
local function plan(cmd)
	pb(cmd) run()
	local cost, net, gain, title = 0, 0, 0, NS.ui.rows[1].title.text
	for i = 2, #NS.ui.rows do
		local r = NS.ui.rows[i]
		if not (r.shown and r.option) then break end
		cost, gain = cost + r.option.price, gain + r.option.gain
		net = net + math.max(0, r.option.net)
	end
	return { cost = cost, net = net, gain = gain, title = title }
end
for _, by in ipairs({ { "", "cost" }, { " net", "net" } }) do
	local word, key = by[1], by[2]
	local best = plan("all" .. word)
	assert(best[key] > 1000, "too cheap to need rounding: " .. best[key])
	local exact = plan(best[key] .. "c" .. word)
	assert(exact.title == best.title, exact.title .. " not " .. best.title)
	local less = plan((best[key] - 1) .. "c" .. word)
	assert(less[key] < best[key], "over budget: " .. less.title)
	assert(less.gain < best.gain, less.title)
end
