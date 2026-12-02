-- Run: lune run tests/unit   (from the project root). Pure-logic tests: no engine needed.
-- Shared modules use `require(script.Parent.X)` (Rojo). This loader gives them a fake
-- parent folder so the same files run under lune.
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local parent: { [string]: any } = {}
local function loadShared(name: string): any
	if parent[name] ~= nil then
		return parent[name]
	end
	parent[name] = false -- cycle guard
	local src = fs.readFile("src/shared/" .. name .. ".luau")
	local fn = luau.load(src, {
		debugName = name,
		environment = {
			require = function(target: any): any
				if type(target) == "string" then
					error("unexpected string require in " .. name .. ": " .. target)
				end
				return target
			end,
			script = { Parent = parent },
			table = table,
			math = math,
			string = string,
			pairs = pairs,
			ipairs = ipairs,
			tostring = tostring,
			tonumber = tonumber,
			type = type,
			typeof = typeof,
			assert = assert,
			error = error,
			print = print,
			select = select,
			pcall = pcall,
			xpcall = xpcall,
			setmetatable = setmetatable,
			getmetatable = getmetatable,
			rawget = rawget,
			rawset = rawset,
			next = next,
			unpack = table.unpack,
			tick = os.clock,
			os = os,
			_G = {},
		} :: any,
	})
	local result = fn()
	parent[name] = result
	return result
end

local Items = loadShared("Items")
local Quests = loadShared("Quests")
local Grid = loadShared("Grid")
local ProfileSchema = loadShared("ProfileSchema")

local failures, passes = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passes += 1
	else
		failures += 1
		print("FAIL  " .. name)
	end
end

-- ── Items ──
do
	local n = 0
	for _ in Items.Defs do
		n += 1
	end
	check(
		"items: every Order id exists",
		(function()
			for _, id in Items.Order do
				if not Items.Defs[id] then
					return false
				end
			end
			return true
		end)()
	)
	check("items: shop has buys", #Items.shopList() >= 4)
	check(
		"items: guns have calibers",
		Items.Defs.Makarov.Caliber == "9x18" and Items.Defs.SKS.Caliber == "762x39"
	)
	check(
		"items: watch is loot-only",
		Items.Defs.AntiqueWatch.Buy == 0 and Items.Defs.AntiqueWatch.Sell > 0
	)
end

-- ── Grid ──
do
	local bag: Grid.Bag = { W = 10, H = 8, Items = {} }
	local bagDef = Items.Defs.SchoolBag
	check("grid: empty accepts a bag at 0,0", Grid.blocked(bag, bagDef, 0, 0, 0, nil) == nil)
	table.insert(bag.Items, { InstId = "a", DefId = "SchoolBag", X = 0, Y = 0, R = 0, Count = 1 })
	check("grid: overlap rejected", Grid.blocked(bag, bagDef, 1, 1, 0, nil) == "Overlap")
	check("grid: touching is fine", Grid.blocked(bag, bagDef, 2, 0, 0, nil) == nil)
	check("grid: out of bounds", Grid.blocked(bag, bagDef, 9, 0, 0, nil) == "Bounds")
	-- SKS is 5x1; rotated it is 1x5
	local sks = Items.Defs.SKS
	check(
		"grid: rotate size",
		(function()
			local w, h = Grid.size(sks, 1)
			return w == 1 and h == 5
		end)()
	)
	check(
		"grid: rotated SKS fits in a tight column",
		Grid.blocked({ W = 1, H = 5, Items = {} }, sks, 0, 0, 1, nil) == nil
	)
	check(
		"grid: unrotated SKS does not",
		Grid.blocked({ W = 1, H = 5, Items = {} }, sks, 0, 0, 0, nil) == "Bounds"
	)
	local x, y = Grid.firstFit(bag, Items.Defs.Makarov, 0, nil)
	check("grid: firstFit finds a hole", x == 2 and y == 0)
	check("grid: place moves", Grid.place(bag, "a", 4, 0, 0) == nil and Grid.find(bag, "a").X == 4)
	check("grid: missing place", Grid.place(bag, "nope", 0, 0, 0) == "Missing")
	-- stacks
	table.insert(bag.Items, { InstId = "b1", DefId = "Bandage", X = 0, Y = 0, R = 0, Count = 3 })
	table.insert(bag.Items, { InstId = "b2", DefId = "Bandage", X = 1, Y = 0, R = 0, Count = 3 })
	local left = Grid.stackInto(bag, "b1", "b2")
	check(
		"grid: stack into (max 5)",
		left == 1 and Grid.find(bag, "b2").Count == 5 and Grid.find(bag, "b1").Count == 1
	)
	local left2 = Grid.stackInto(bag, "b1", "b2")
	check("grid: leftover cannot merge into a full stack", left2 == nil)
	check(
		"grid: add duplicate inst",
		Grid.add(bag, { InstId = "a", DefId = "Makarov", X = 8, Y = 0, R = 0, Count = 1 })
			== "Duplicate"
	)
	check(
		"grid: add unknown",
		Grid.add(bag, { InstId = "z", DefId = "Nope", X = 0, Y = 0, R = 0, Count = 1 }) == "Unknown"
	)
end

-- ── Profile schema ──
do
	local d = ProfileSchema.default()
	check("profile: starter cash", d.Cash == 5000)
	check("profile: starter items fit", #d.Stash.Items == 5)
	check(
		"profile: tutorial starts at step 1",
		d.Quests[Quests.TutorialId].Step == 1 and not d.Quests[Quests.TutorialId].Done
	)
	local dirty = {
		Cash = 12.5,
		Stash = {
			Items = {
				{ InstId = "ok", DefId = "Bread", X = 0, Y = 0, R = 0, Count = 2 },
				{ InstId = "ok", DefId = "Bread", X = 1, Y = 0, R = 0, Count = 1 }, -- duplicate inst
				{ InstId = "bad", DefId = "Nope", X = 2, Y = 0, R = 0, Count = 1 },
				{ InstId = "out", DefId = "SKS", X = 9, Y = 0, R = 0, Count = 1 }, -- no room unrotated at x=9
			},
		},
		Gear = {
			{ InstId = "g1", DefId = "Makarov", Count = 1 },
			{ InstId = "ok", DefId = "Makarov", Count = 1 },
		},
		Loadout = { Primary = "missing", Secondary = "g1" },
		Quests = { Tutorial_Welcome = { Step = 99, Done = false }, Fake = { Step = 1 } },
	}
	local clean = ProfileSchema.sanitize(dirty)
	check("profile: cash forced to integer default on fractional", clean.Cash == 5000)
	check(
		"profile: unknown and overlapping dropped",
		#clean.Stash.Items == 1 and clean.Stash.Items[1].InstId == "ok"
	)
	check(
		"profile: gear kept, stash inst not duplicated",
		#clean.Gear == 1 and clean.Gear[1].InstId == "g1"
	)
	check(
		"profile: loadout only if inst is in gear",
		clean.Loadout.Secondary == "g1" and clean.Loadout.Primary == nil
	)
	check(
		"profile: quest step clamped",
		clean.Quests[Quests.TutorialId].Step == #Quests.Defs.Tutorial_Welcome.Steps
	)
	check("profile: unknown quest dropped", clean.Quests.Fake == nil)
	check("profile: empty sanitize", #ProfileSchema.sanitize(nil).Stash.Items == 5)
	local withGear = ProfileSchema.sanitize({
		Cash = 100,
		Stash = { Items = {} },
		Gear = { { InstId = "g1", DefId = "Makarov", Count = 1 } },
		Loadout = { Secondary = "g1", Primary = "g1" },
	})
	check(
		"profile: cash kept when whole",
		withGear.Cash == 100 and withGear.Loadout.Secondary == "g1"
	)
end

-- ── Quests ──
do
	local p = { Id = Quests.TutorialId, Step = 1, Done = false }
	local p2 = Quests.advance(p, "Stash")
	check("quests: wrong event does nothing", p2.Step == 1)
	local p3 = Quests.advance(p, "Talk")
	check("quests: Talk advances to stash", p3.Step == 2 and not p3.Done)
	local p4 = p3
	for _, ev in { "Stash", "Shop", "Loadout", "Queue", "Raid", "Loot", "Extract" } do
		p4 = Quests.advance(p4, ev)
	end
	check("quests: all steps complete the tutorial", p4.Done and p4.Step == 8)
	check("quests: done stays done", Quests.advance(p4, "Talk").Done)
end

print(string.format("%d unit checks passed, %d failed", passes, failures))
if failures > 0 then
	error("unit tests failed", 0)
end
