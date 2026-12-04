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
local Slots = loadShared("Slots")
local RaidOutcome = loadShared("RaidOutcome")
local ProfileSchema = loadShared("ProfileSchema")
local LobbyReturn = loadShared("LobbyReturn")
local RaidLayout = loadShared("RaidLayout")
local FoliagePlan = loadShared("FoliagePlan")
local CombatMath = loadShared("CombatMath")
local Config = loadShared("Config")
local ZombieBrain = loadShared("ZombieBrain")
local Stamina = loadShared("Stamina")
local Sounds = loadShared("Sounds")
local LootTables = loadShared("LootTables")
local HouseInterior = loadShared("HouseInterior")
local InventoryOpen = loadShared("InventoryOpen")
local ZombieHit = loadShared("ZombieHit")
local Stance = loadShared("Stance")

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

-- ── Equipment slots ──
do
	local function def(id: string)
		return Items.get(id)
	end
	check("slots: helmet fits Head", Slots.accepts("Head", def("Helmet")))
	check("slots: vest does not fit Head", not Slots.accepts("Head", def("FlakVest")))
	check(
		"slots: vest and jacket fit Chest",
		Slots.accepts("Chest", def("FlakVest")) and Slots.accepts("Chest", def("QuiltedJacket"))
	)
	check("slots: pistol does not fit Primary", not Slots.accepts("Primary", def("Makarov")))
	check(
		"slots: rifle fits Primary only",
		Slots.accepts("Primary", def("AKM")) and not Slots.accepts("Secondary", def("AKM"))
	)
	check(
		"slots: ammo fits all four ammo slots",
		Slots.accepts("Ammo1", def("Ammo9x18")) and Slots.accepts("Ammo4", def("Ammo762x39"))
	)
	check("slots: ammo does not fit a med slot", not Slots.accepts("Med1", def("Ammo9x18")))
	check(
		"slots: meds and food fit med slots",
		Slots.accepts("Med4", def("Bandage")) and Slots.accepts("Med2", def("Bread"))
	)
	check("slots: loot-only item fits nothing", #Slots.candidates(def("AntiqueWatch")) == 0)
	check(
		"slots: unknown slot names rejected",
		not Slots.isSlot("Hax")
			and not Slots.isSlot(5)
			and not Slots.accepts("Nope", def("Bandage"))
	)
	check(
		"slots: 13 slots, 4 ammo, 4 meds",
		#Slots.Names == 13 and #Slots.AmmoSlots == 4 and #Slots.MedSlots == 4
	)
	local lo: { [string]: any } = Slots.empty()
	lo.Ammo1 = "a"
	check("slots: pick prefers an empty matching slot", Slots.pick(lo, def("Ammo9x18")) == "Ammo2")
	check(
		"slots: slotOf finds an item",
		Slots.slotOf(lo, "a") == "Ammo1" and Slots.slotOf(lo, "zz") == nil
	)

	-- ammo accounting across slots
	local gear = {
		{ InstId = "a1", DefId = "Ammo9x18", X = 0, Y = 0, R = 0, Count = 20 },
		{ InstId = "a2", DefId = "Ammo9x18", X = 0, Y = 0, R = 0, Count = 10 },
		{ InstId = "r1", DefId = "Ammo762x39", X = 0, Y = 0, R = 0, Count = 30 },
	}
	local slots: { [string]: any } = Slots.empty()
	slots.Ammo1, slots.Ammo2, slots.Ammo3 = "a1", "a2", "r1"
	check(
		"slots: reserve sums only that caliber",
		Slots.reserve(gear, slots, "9x18") == 30 and Slots.reserve(gear, slots, "762x39") == 30
	)
	local drew = Slots.draw(gear, slots, "9x18", 25)
	check("slots: draw takes across stacks", drew == 25 and Slots.reserve(gear, slots, "9x18") == 5)
	check("slots: emptied stack frees its slot", slots.Ammo1 == nil and #gear == 2)
	check(
		"slots: draw is capped by stock",
		Slots.draw(gear, slots, "9x18", 50) == 5 and slots.Ammo2 == nil
	)
	gear[#gear + 1] = { InstId = "a3", DefId = "Ammo9x18", X = 0, Y = 0, R = 0, Count = 30 }
	slots.Ammo4 = "a3"
	check(
		"slots: refund tops stacks to StackMax",
		Slots.refund(gear, slots, "9x18", 5) == 3 and Slots.reserve(gear, slots, "9x18") == 32
	)

	-- legacy migration
	local migrated, orphans = Slots.migrate({
		Backpack = "b",
		Armor = "flak",
		Clothing = "coat",
		Secondary = "pm",
		Ammo = "am",
		Meds = "med",
	})
	check("migrate: armor takes Chest", migrated.Chest == "flak")
	check(
		"migrate: clothing without a free Chest is orphaned",
		#orphans == 1 and orphans[1] == "coat"
	)
	check(
		"migrate: ammo and meds land in first slots",
		migrated.Ammo1 == "am"
			and migrated.Med1 == "med"
			and migrated.Secondary == "pm"
			and migrated.Backpack == "b"
	)
	local m2 = Slots.migrate({ Clothing = "coat" })
	check("migrate: lone clothing goes to Chest", m2.Chest == "coat")

	local legacy = ProfileSchema.sanitize({
		SchemaVersion = 1,
		Cash = 700,
		Stash = { Items = {} },
		Gear = {
			{ InstId = "b", DefId = "SchoolBag", Count = 1 },
			{ InstId = "flak", DefId = "FlakVest", Count = 1 },
			{ InstId = "coat", DefId = "QuiltedJacket", Count = 1 },
			{ InstId = "pm", DefId = "Makarov", Count = 1 },
			{ InstId = "am", DefId = "Ammo9x18", Count = 32 },
			{ InstId = "med", DefId = "Bandage", Count = 2 },
		},
		Loadout = {
			Backpack = "b",
			Armor = "flak",
			Clothing = "coat",
			Secondary = "pm",
			Ammo = "am",
			Meds = "med",
		},
	})
	check(
		"migrate: profile is bumped to the current schema",
		legacy.SchemaVersion == ProfileSchema.CURRENT and ProfileSchema.CURRENT >= 2
	)
	check(
		"migrate: legacy slots are carried over",
		legacy.Loadout.Chest == "flak"
			and legacy.Loadout.Ammo1 == "am"
			and legacy.Loadout.Med1 == "med"
			and legacy.Loadout.Secondary == "pm"
	)
	check("migrate: no equipped item is lost", #legacy.Gear == 5)
	local sawCoat = false
	for _, e in legacy.Stash.Items do
		if e.InstId == "coat" then
			sawCoat = true
		end
	end
	check("migrate: the unslotted jacket returns to the stash", sawCoat)
	local wrong = ProfileSchema.sanitize({
		Stash = { Items = {} },
		Gear = {
			{ InstId = "flak", DefId = "FlakVest", Count = 1 },
			{ InstId = "pm", DefId = "Makarov", Count = 1 },
		},
		Loadout = { Head = "flak", Primary = "pm" },
	})
	check(
		"sanitize: wrong-type slot assignments are rejected",
		wrong.Loadout.Head == nil and wrong.Loadout.Primary == nil and #wrong.Gear == 0
	)
	check("sanitize: rejected gear goes back to the stash", #wrong.Stash.Items == 2)
	local twice = ProfileSchema.sanitize(ProfileSchema.sanitize({
		Gear = { { InstId = "pm", DefId = "Makarov", Count = 1 } },
		Loadout = { Secondary = "pm" },
	}))
	check(
		"sanitize: idempotent on current data",
		twice.Loadout.Secondary == "pm" and #twice.Gear == 1
	)

	-- insurance and death loss cover every slotted item
	local all = {
		{ InstId = "h", DefId = "Helmet", X = 0, Y = 0, R = 0, Count = 1 },
		{ InstId = "g", DefId = "AKM", X = 0, Y = 0, R = 0, Count = 1 },
		{ InstId = "m", DefId = "Medkit", X = 0, Y = 0, R = 0, Count = 2 },
	}
	check(
		"slots: insurance premium counts slotted gear",
		RaidOutcome.insuranceCost(all) == Items.get("Helmet").Insure + Items.get("AKM").Insure
	)
	local died = RaidOutcome.resolve(all, { "h", "g" }, { "g" }, "Death")
	check(
		"slots: death returns only insured, unlooted slot items",
		#died.Returned == 1 and died.Returned[1].InstId == "h" and #died.Lost == 2
	)
	check(
		"slots: extract keeps every slot item",
		#RaidOutcome.resolve(all, {}, {}, "Extract").Returned == 3
	)
end

-- ── Lobby return ──
do
	check(
		"return: dead in-place raid respawns",
		LobbyReturn.plan({ InPlace = true, Studio = true, LobbyPlaceKnown = false, Dead = true })
			== "Respawn"
	)
	check(
		"return: extract in-place just places",
		LobbyReturn.plan({ InPlace = true, Studio = true, LobbyPlaceKnown = false, Dead = false })
			== "Place"
	)
	check(
		"return: published raid server teleports (dead or alive)",
		LobbyReturn.plan({ InPlace = false, Studio = false, LobbyPlaceKnown = true, Dead = true })
				== "Teleport"
			and LobbyReturn.plan({
					InPlace = false,
					Studio = false,
					LobbyPlaceKnown = true,
					Dead = false,
				})
				== "Teleport"
	)
	check(
		"return: Studio never teleports",
		LobbyReturn.plan({ InPlace = false, Studio = true, LobbyPlaceKnown = true, Dead = true })
			== "Respawn"
	)
	check("return: root rests on the floor", LobbyReturn.rootHeight(10, 2, 2) == 13)
	check(
		"weapons: swap takes time",
		Config.Weapons.SwapSeconds > 0 and Config.Weapons.WheelCooldown > 0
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

-- ── Raid layout ──
do
	check("raid: 20 spawns", #RaidLayout.Spawns == 20)
	check(
		"raid: spawns are spaced",
		RaidLayout.spacingOk(RaidLayout.Spawns, RaidLayout.MinSpawnSpacing)
	)
	local inside = true
	for _, s in RaidLayout.Spawns do
		if not RaidLayout.inside(s.X, s.Z) then
			inside = false
		end
	end
	check("raid: spawns inside the map", inside)
	check("raid: at least two extracts", #RaidLayout.Extracts >= 2)
	check("raid: houses exist", #RaidLayout.Houses >= 8)
end

-- ── Raid outcome + insurance ──
do
	local bag = { InstId = "b", DefId = "SchoolBag", X = 0, Y = 0, R = 0, Count = 1 }
	local pm = { InstId = "p", DefId = "Makarov", X = 0, Y = 0, R = 0, Count = 1 }
	local ammo = { InstId = "a", DefId = "Ammo9x18", X = 0, Y = 0, R = 0, Count = 16 }
	local gear = { bag, pm, ammo }
	check(
		"outcome: insurance cost is the sum of premiums",
		RaidOutcome.insuranceCost(gear) == 400 + 800 + 0
	)
	local extracted = RaidOutcome.resolve(gear, { "b", "p", "a" }, {}, "Extract")
	check("outcome: extract returns everything", #extracted.Returned == 3 and #extracted.Lost == 0)
	local death = RaidOutcome.resolve(gear, { "b" }, {}, "Death")
	check(
		"outcome: unlooted death returns only insured",
		#death.Returned == 1 and death.Returned[1].InstId == "b" and #death.Lost == 2
	)
	local looted = RaidOutcome.resolve(gear, { "b" }, { "b" }, "Death")
	check("outcome: looted insured is lost", #looted.Returned == 0 and #looted.Lost == 3)
	local recovered = RaidOutcome.resolve(gear, {}, {}, "Recover")
	check("outcome: recover returns everything even uninsured", #recovered.Returned == 3)
	local stash = { W = 10, H = 18, Items = {} }
	local mail = RaidOutcome.deposit(stash, {}, death.Returned)
	check("outcome: insured bag fits in an empty stash", #stash.Items == 1 and #mail == 0)
	-- Mail on the profile is sanitized away from stash/gear duplicates
	local base = ProfileSchema.default()
	local dirty = ProfileSchema.sanitize({
		Stash = base.Stash,
		Mail = {
			{ InstId = "start_bag", DefId = "SchoolBag", Count = 1 }, -- already in default stash
			{ InstId = "mail1", DefId = "Bandage", Count = 1 },
		},
	})
	check(
		"profile: mail drops duplicates already in the stash",
		#dirty.Mail == 1 and dirty.Mail[1].InstId == "mail1"
	)
end

-- ── Combat math ──
do
	-- Axis-aligned 2x2x2 box at the origin. A ray from z=-10 along +Z should hit at t=9.
	local t = CombatMath.rayAabb(0, 0, -10, 0, 0, 1, 0, 0, 0, 0, 0, 0, 2, 2, 2, 100)
	check("combat: ray hits a box in front", t ~= nil and math.abs((t :: number) - 9) < 1e-4)
	local miss = CombatMath.rayAabb(5, 0, -10, 0, 0, 1, 0, 0, 0, 0, 0, 0, 2, 2, 2, 100)
	check("combat: ray misses a box to the side", miss == nil)
	local boxes = {
		{
			Id = "far",
			Kind = "Body",
			Cf = { X = 0, Y = 0, Z = 20, RX = 0, RY = 0, RZ = 0 },
			Size = { X = 2, Y = 2, Z = 2 },
		},
		{
			Id = "near",
			Kind = "Body",
			Cf = { X = 0, Y = 0, Z = 8, RX = 0, RY = 0, RZ = 0 },
			Size = { X = 2, Y = 2, Z = 2 },
		},
		{
			Id = "near",
			Kind = "Head",
			Cf = { X = 0, Y = 0, Z = 8, RX = 0, RY = 0, RZ = 0 },
			Size = { X = 2, Y = 2, Z = 2 },
		},
	}
	local hit = CombatMath.firstHit(0, 0, 0, 0, 0, 1, 100, boxes)
	check(
		"combat: firstHit is the closer head",
		hit ~= nil and hit.Id == "near" and hit.Kind == "Head"
	)
	local sx, sy, sz = CombatMath.spread(0, 0, -1, 0, 0.5, 0.5)
	check(
		"combat: zero spread keeps the direction",
		math.abs(sx) < 1e-6 and math.abs(sy) < 1e-6 and math.abs(sz + 1) < 1e-6
	)
	check(
		"combat: armor reduces body more than head",
		CombatMath.armorMul(true, "Body") < CombatMath.armorMul(true, "Head")
	)
	check(
		"items: three guns",
		Items.get("Makarov") ~= nil and Items.get("SKS") ~= nil and Items.get("AKM") ~= nil
	)
	check("items: AKM is automatic", Items.get("AKM").Automatic == true)
end

-- ── Loot tables + carry + zombie spawns ──
do
	local w, h = Items.carrySize("SchoolBag")
	check("carry: school bag is 4x5", w == 4 and h == 5)
	local pw, ph = Items.carrySize(nil)
	check("carry: pockets are 2x2 without a bag", pw == 2 and ph == 2)
	check("loot: crate table exists", LootTables.get("Crate") ~= nil)
	check("loot: safe table exists", LootTables.get("Safe") ~= nil)
	local i = 0
	local function zero(): number
		i += 1
		return 0
	end
	local drops = LootTables.roll("Crate", zero)
	check("loot: rolls at least one item", #drops >= 1)
	check("loot: first crate row is bread when rng is 0", drops[1].DefId == "Bread")
	check("loot: unknown kind is empty", #LootTables.roll("Nope", zero) == 0)
	local always = LootTables.roll("Crate", function()
		return 0.999
	end)
	check("loot: high rng still returns a known def", Items.get(always[1].DefId) ~= nil)
	check("loot: zombie table exists", LootTables.get("Zombie") ~= nil)
	local zEmpty = LootTables.roll("Zombie", function()
		return 0
	end)
	check("loot: zombie pockets are often empty", #zEmpty == 0)
	local n = 0
	local function afterEmpty(): number
		n += 1
		-- first draw is EmptyChance (0.7 >= 0.65 → has loot); later draws pick row/count
		return if n == 1 then 0.7 else 0
	end
	local zLoot = LootTables.roll("Zombie", afterEmpty)
	check("loot: zombie can drop 1–2 items", #zLoot >= 1 and #zLoot <= 2)
	check("loot: zombie drop is a known def", #zLoot == 0 or Items.get(zLoot[1].DefId) ~= nil)

	-- Every house's crates/cabinets/safes sit fully inside the interior AABB.
	local allInside = true
	local counted = 0
	for _, house in RaidLayout.Houses do
		local bounds = HouseInterior.interior(house.SX, house.SZ)
		local boxes = HouseInterior.containers(house)
		if #boxes < 2 then
			allInside = false
		end
		for _, box in boxes do
			counted += 1
			if not HouseInterior.contains(bounds, box) then
				allInside = false
				print("FAIL crate", house.Kind, box.Name, box.LX, box.LZ, "sz", house.SX, house.SZ)
			end
			-- Also must not reach the raw wall plane (wall thickness + margin).
			local wall = HouseInterior.WallT
			if math.abs(box.LZ) + box.SZ / 2 > house.SZ / 2 - wall then
				allInside = false
			end
			if math.abs(box.LX) + box.SX / 2 > house.SX / 2 - wall then
				allInside = false
			end
		end
	end
	check("loot: every house has containers", counted >= #RaidLayout.Houses * 2)
	check("loot: crate AABBs lie inside interior bounds", allInside)
	local shop = nil
	for _, h in RaidLayout.Houses do
		if h.Kind == "Shop" then
			shop = h
			break
		end
	end
	check("loot: shop (smallest) is in the layout", shop ~= nil)
	if shop then
		local bounds = HouseInterior.interior(shop.SX, shop.SZ)
		local okShop = true
		for _, box in HouseInterior.containers(shop) do
			if not HouseInterior.contains(bounds, box) then
				okShop = false
			end
		end
		check("loot: shop crates fit the tightest interior", okShop)
	end

	check("zombies: enough spawn points", #RaidLayout.ZombieSpawns >= 10)
	check(
		"zombies: spawn points are spaced",
		RaidLayout.spacingOk(RaidLayout.ZombieSpawns, RaidLayout.MinZombieSpacing)
	)
	local far = true
	for _, z in RaidLayout.ZombieSpawns do
		if not RaidLayout.inside(z.X, z.Z) then
			far = false
		end
		for _, ex in RaidLayout.Extracts do
			local dx, dz = z.X - ex.X, z.Z - ex.Z
			if dx * dx + dz * dz < 35 * 35 then
				far = false
			end
		end
	end
	check("zombies: spawns in bounds and off extracts", far)
end

-- ── World scale ──
do
	check("world: scale is 1.5", Config.World.Scale == 1.5)
	check("world: 10 authored studs become 15", Config.world(10) == 15)
	check("world: house door 5 becomes 7.5 (R15-friendly)", Config.world(5) == 7.5)
	check("door: authored height matches world check", HouseInterior.DoorH == 5)
	check("audio: door creak is set", Sounds.Door == 9114135682)
	check("loot: corpse lasts until looted or 90s", Config.Loot.CorpseSeconds == 90)
	check("world: storey 8 becomes 12", Config.world(8) == 12)
	check(
		"world: avatar cap is the humanoid band",
		Config.World.AvatarMaxHeight == 6.5 and Config.World.AvatarMinHeight == 5
	)
end

-- ── Stamina ──
do
	local cfg = { Max = 100, Drain = 25, Regen = 20, RegenDelay = 0.5, Restart = 20 }
	local s = Stamina.new(100)
	check("stamina: starts full, not sprinting", s.Value == 100 and s.Sprinting == false)
	local on = Stamina.step(s, 1, 1, true, cfg)
	check("stamina: sprint starts when full", on == true and s.Value == 75)
	-- drain to 0
	Stamina.step(s, 2, 4, true, cfg)
	check("stamina: empty stops the sprint", s.Sprinting == false and s.Value == 0)
	-- want sprint but below restart, before regen delay (RegenAt was set when we drained)
	local blocked = Stamina.step(s, 2.2, 0.1, true, cfg)
	check("stamina: cannot restart below threshold", blocked == false)
	-- after delay, regen
	Stamina.step(s, 10, 1, false, cfg)
	check("stamina: regens after delay", s.Value == 20)
	local again = Stamina.step(s, 11, 0.1, true, cfg)
	check("stamina: restart at threshold", again == true)
end

-- ── Zombie brain ──
do
	local base = {
		HasTarget = true,
		Dist = 40,
		SleepRange = 210,
		AggroRange = 105,
		AttackRange = 7.5,
		HasLos = true,
		Heard = false,
		Stuck = false,
	}
	check("brain: chase in aggro with LOS", ZombieBrain.decide(base) == "chase")
	base.HasLos = false
	check("brain: path when no LOS", ZombieBrain.decide(base) == "path")
	base.HasLos = true
	base.Stuck = true
	check("brain: path when stuck", ZombieBrain.decide(base) == "path")
	base.Stuck = false
	base.Dist = 5
	check("brain: attack in range", ZombieBrain.decide(base) == "attack")
	base.Dist = 150
	check("brain: wander outside aggro", ZombieBrain.decide(base) == "wander")
	base.Heard = true
	check("brain: heard shot chases outside aggro", ZombieBrain.decide(base) == "chase")
	base.Dist = 300
	base.Heard = false
	check("brain: sleep when too far", ZombieBrain.decide(base) == "sleep")
	base.HasTarget = false
	check("brain: sleep with no player", ZombieBrain.decide(base) == "sleep")
	base.HasTarget = true
	base.Heard = true
	check("brain: heard shot wakes a sleeper", ZombieBrain.decide(base) == "chase")
end

-- ── Sounds + meds + reload timing ──
do
	check(
		"sounds: official fire banks are non-empty",
		#Sounds.Makarov == 3 and #Sounds.AKM == 3 and #Sounds.SKS == 2
	)
	check("sounds: asset string", Sounds.asset(9114727327) == "rbxassetid://9114727327")
	check(
		"sounds: pick stays in bank",
		table.find(Sounds.Makarov, Sounds.pick(Sounds.Makarov)) ~= nil
	)
	local pm = Items.get("Makarov")
	check(
		"reload: tactical is shorter than empty",
		pm ~= nil and Items.reloadSeconds(pm, false) < Items.reloadSeconds(pm, true)
	)
	local med = Items.get("Bandage")
	check("meds: bandage heals over time", med ~= nil and med.Heal == 20 and med.HealSeconds == 3)
	check("sprint config present", Config.Sprint.Restart == 20 and Config.Sprint.Speed == 24)
	check("zombie hear range is authored", Config.Zombie.HearRange == 90)
end

-- ── Inventory toggle routing ──
do
	check(
		"inv: typing is ignored",
		InventoryOpen.decide({ Typing = true, InRaid = true, RaidOpen = false, LobbyOpen = false })
			== "ignore"
	)
	check(
		"inv: raid opens pack",
		InventoryOpen.decide({ Typing = false, InRaid = true, RaidOpen = false, LobbyOpen = false })
			== "raid-show"
	)
	check(
		"inv: raid closes pack",
		InventoryOpen.decide({ Typing = false, InRaid = true, RaidOpen = true, LobbyOpen = false })
			== "raid-hide"
	)
	check(
		"inv: lobby opens stash",
		InventoryOpen.decide({ Typing = false, InRaid = false, RaidOpen = false, LobbyOpen = false })
			== "lobby-show"
	)
	check(
		"inv: lobby closes stash",
		InventoryOpen.decide({ Typing = false, InRaid = false, RaidOpen = false, LobbyOpen = true })
			== "lobby-hide"
	)
	check(
		"inv: raid wins over a leftover lobby flag",
		InventoryOpen.decide({ Typing = false, InRaid = true, RaidOpen = false, LobbyOpen = true })
			== "raid-show"
	)
	check("inv: Tab is primary key", InventoryOpen.isInventoryKey("Tab") == true)
	check(
		"inv: I and G are backups",
		InventoryOpen.isInventoryKey("I") and InventoryOpen.isInventoryKey("G")
	)
	check("inv: other keys ignored", InventoryOpen.isInventoryKey("R") == false)
end

-- ── Zombie hitboxes ──
do
	check("hit: head is 2x", ZombieHit.multiplier("Head") == 2 and ZombieHit.isHead("Head"))
	check(
		"hit: eye counts as head",
		ZombieHit.isHead("Eye") and ZombieHit.multiplier("LeftEye") == 2
	)
	check(
		"hit: torso is 1x",
		ZombieHit.multiplier("UpperTorso") == 1 and ZombieHit.multiplier("HumanoidRootPart") == 1
	)
	check("hit: arm is 0.75x", ZombieHit.multiplier("LeftUpperArm") == 0.75)
	check("hit: leg is 0.75x", ZombieHit.multiplier("RightLowerLeg") == 0.75)
	check("hit: foot is 0.75x", ZombieHit.multiplier("LeftFoot") == 0.75)
	check("hit: unknown defaults to 1x", ZombieHit.multiplier("Something") == 1)
end

-- ── Stance ──
do
	local cfg: Stance.Config = {
		WalkSpeed = 16,
		SprintSpeed = 24,
		CrouchSpeed = 8,
		ProneSpeed = 3.5,
		CrouchCameraY = -1.15,
		ProneCameraY = -2.35,
		CrouchHipMul = 0.55,
		ProneHipMul = 0.22,
		CrouchSpreadMul = 0.7,
		ProneSpreadMul = 0.45,
		StandClearance = 5.5,
		CrouchClearance = 3.2,
	}
	check(
		"stance: C toggles crouch on/off",
		Stance.toggleCrouch("Stand") == "Crouch" and Stance.toggleCrouch("Crouch") == "Stand"
	)
	check("stance: C from prone goes to crouch", Stance.toggleCrouch("Prone") == "Crouch")
	check(
		"stance: Z toggles prone on/off",
		Stance.toggleProne("Stand") == "Prone" and Stance.toggleProne("Prone") == "Stand"
	)
	check(
		"stance: cannot sprint while crouched or prone",
		Stance.canSprint("Stand")
			and not Stance.canSprint("Crouch")
			and not Stance.canSprint("Prone")
	)
	check("stance: prone walk speed", Stance.walkSpeed("Prone", true, cfg) == 3.5)
	check("stance: crouch ignores sprint request", Stance.walkSpeed("Crouch", true, cfg) == 8)
	check("stance: stand sprint", Stance.walkSpeed("Stand", true, cfg) == 24)
	check("stance: spread bonus crouched", Stance.spreadMul("Crouch", cfg) == 0.7)
	check("stance: spread bonus prone", Stance.spreadMul("Prone", cfg) == 0.45)
	check("stance: hip drops when prone", Stance.hipHeight("Prone", 2, cfg) == 2 * 0.22)
	check(
		"stance: stand needs clearance from crouch",
		Stance.needsClearance("Crouch", "Stand") == "stand"
	)
	check(
		"stance: crouch from prone needs mid clearance",
		Stance.needsClearance("Prone", "Crouch") == "crouch"
	)
	check(
		"stance: dropping to prone needs no clearance",
		Stance.needsClearance("Stand", "Prone") == "none"
	)
	check("stance: camera lowers when crouched", Stance.cameraY("Crouch", cfg) == -1.15)
	check(
		"stance: parse rejects junk",
		Stance.parse("slide") == nil and Stance.parse("Stand") == "Stand"
	)
end

-- ── Lobby audio config ──
do
	check("audio: haunted piano is the lobby track", Config.Audio.LobbyMusic == 1840163823)
	check(
		"audio: fallbacks listed",
		#Config.Audio.LobbyMusicFallbacks == 2
			and Config.Audio.LobbyMusicFallbacks[1] == 9039374338
			and Config.Audio.LobbyMusicFallbacks[2] == 9042437001
	)
	check("audio: lobby volume is low", Config.Audio.LobbyMusicVolume == 0.3)
end

-- ── Foliage placement ──
do
	local cfg = Config.Foliage
	check(
		"foliage: budgets are capped",
		cfg.MaxTrees <= 120 and cfg.MaxBushes <= 80 and cfg.LobbyMaxTrees <= 24
	)
	check(
		"foliage: ScaleMin/ScaleMax is a wide mid-biased range",
		cfg.ScaleMin == 0.6
			and cfg.ScaleMax == 1.8
			and cfg.ScaleMin < cfg.ScaleMax
			and cfg.TiltMax == 3
			and cfg.BushScaleMin < 1
	)
	local dLo, dHi = FoliagePlan.scaleRange(cfg.ScaleMin, cfg.ScaleMax, nil, nil)
	check("foliage: scaleRange defaults to ScaleMin/ScaleMax", dLo == 0.6 and dHi == 1.8)
	local aLo, aHi = FoliagePlan.scaleRange(0.6, 1.8, 0.9, 1.1)
	check("foliage: ZE_ScaleMin/ZE_ScaleMax override the default range", aLo == 0.9 and aHi == 1.1)
	local sLo, sHi = FoliagePlan.scaleRange(0.6, 1.8, 1.4, 0.8)
	check("foliage: a swapped attribute range is ordered", sLo == 0.8 and sHi == 1.4)
	check(
		"foliage: mid-biased scale is the midpoint when both samples are 0.5",
		math.abs(FoliagePlan.scaleBetween(0.6, 1.8, 0.5, 0.5) - 1.2) < 1e-9
	)
	check(
		"foliage: mid-biased scale still reaches the ends",
		math.abs(FoliagePlan.scaleBetween(0.6, 1.8, 0, 0) - 0.6) < 1e-9
			and math.abs(FoliagePlan.scaleBetween(0.6, 1.8, 1, 1) - 1.8) < 1e-9
	)
	local tx, tz = FoliagePlan.tiltRadians(0.5, 0.5, 3)
	local mx, mz = FoliagePlan.tiltRadians(1, 0, 3)
	check(
		"foliage: tilt stays within TiltMax degrees",
		math.abs(tx) < 1e-9
			and math.abs(tz) < 1e-9
			and math.abs(mx - math.rad(3)) < 1e-9
			and math.abs(mz - math.rad(-3)) < 1e-9
	)
	check("foliage: raid has four woodland zones", #FoliagePlan.RaidZones == 4)
	local raidBlock = FoliagePlan.raidBlockers(
		cfg.ExcludeRoad,
		cfg.ExcludeBuilding,
		cfg.ExcludeExtract,
		cfg.ExcludeSpawn
	)
	check("foliage: road centre is excluded", FoliagePlan.blocked(0, 0, raidBlock))
	check(
		"foliage: extract pad is excluded",
		FoliagePlan.blocked(RaidLayout.Extracts[1].X, RaidLayout.Extracts[1].Z, raidBlock)
	)
	check(
		"foliage: house centre is excluded",
		FoliagePlan.blocked(RaidLayout.Houses[1].X, RaidLayout.Houses[1].Z, raidBlock)
	)
	check(
		"foliage: a spawn is excluded",
		FoliagePlan.blocked(RaidLayout.Spawns[1].X, RaidLayout.Spawns[1].Z, raidBlock)
	)
	-- A corner of the SW quadrant, away from the dacha at (-60,-60) and the edge spawns.
	check("foliage: a woodland corner is free", not FoliagePlan.blocked(-150, -80, raidBlock))
	local lobbyBlock = FoliagePlan.lobbyBlockers(cfg.ExcludeBuilding, cfg.ExcludeLobbyPad)
	check("foliage: lobby spawn is excluded", FoliagePlan.blocked(0, 6, lobbyBlock))
	check("foliage: queue pad is excluded", FoliagePlan.blocked(24, 28, lobbyBlock))
	check("foliage: west panel block is excluded", FoliagePlan.blocked(-70, 0, lobbyBlock))
	check(
		"foliage: open courtyard is free",
		not FoliagePlan.blocked(-30, 30, lobbyBlock)
			and not FoliagePlan.blocked(40, -22, lobbyBlock)
	)

	local rand = FoliagePlan.rng(FoliagePlan.hash("raid:test"))
	local pts =
		FoliagePlan.sample(FoliagePlan.RaidZones, raidBlock, cfg.TreeSpacing, cfg.MaxTrees, rand)
	check(
		"foliage: sample fills a good fraction of the budget",
		#pts >= 20 and #pts <= cfg.MaxTrees
	)
	local minD = cfg.TreeSpacing * cfg.TreeSpacing
	local spaced = true
	local inZone = true
	local clear = true
	for i, a in pts do
		if FoliagePlan.blocked(a.X, a.Z, raidBlock) then
			clear = false
		end
		local found = false
		for _, z in FoliagePlan.RaidZones do
			if FoliagePlan.inRect(a.X, a.Z, z) then
				found = true
			end
		end
		if not found then
			inZone = false
		end
		for j = i + 1, #pts do
			local dx, dz = a.X - pts[j].X, a.Z - pts[j].Z
			if dx * dx + dz * dz < minD then
				spaced = false
			end
		end
	end
	check("foliage: poisson respects min spacing", spaced)
	check("foliage: points stay in a zone and off blockers", inZone and clear)

	local function xs(seed: string): { number }
		local r = FoliagePlan.rng(FoliagePlan.hash(seed))
		local list = FoliagePlan.sample(FoliagePlan.RaidZones, raidBlock, cfg.TreeSpacing, 30, r)
		local out = {}
		for _, p in list do
			table.insert(out, math.floor(p.X * 1000 + 0.5))
		end
		return out
	end
	local a, b, c = xs("raid:alpha"), xs("raid:alpha"), xs("raid:beta")
	local same = #a == #b
	if same then
		for i = 1, #a do
			if a[i] ~= b[i] then
				same = false
			end
		end
	end
	local differ = #a ~= #c
	if not differ then
		for i = 1, #a do
			if a[i] ~= c[i] then
				differ = true
			end
		end
	end
	check("foliage: same seed is deterministic", same and #a > 0)
	check("foliage: a different raid id changes the pattern", differ)
	check(
		"foliage: hash is stable and positive",
		FoliagePlan.hash("x") == FoliagePlan.hash("x")
			and FoliagePlan.hash("x") > 0
			and FoliagePlan.hash("x") ~= FoliagePlan.hash("y")
	)

	local lobbyPts = FoliagePlan.sample(
		FoliagePlan.LobbyZones,
		lobbyBlock,
		cfg.TreeSpacing,
		cfg.LobbyMaxTrees,
		FoliagePlan.rng(FoliagePlan.hash("lobby"))
	)
	local lobbyOk = true
	for _, p in lobbyPts do
		if FoliagePlan.blocked(p.X, p.Z, lobbyBlock) then
			lobbyOk = false
		end
	end
	check("foliage: lobby sample stays off pads and buildings", lobbyOk)
	check("foliage: lobby placement is off", Config.Foliage.PlaceInLobby == false)
	check(
		"foliage: Trunk / Log / Stem count as a trunk",
		FoliagePlan.isTrunkName("UpperTrunk")
			and FoliagePlan.isTrunkName("log_01")
			and FoliagePlan.isTrunkName("Stem")
	)
	check(
		"foliage: leaves are not a trunk",
		not FoliagePlan.isTrunkName("Leaves") and not FoliagePlan.isTrunkName("Crown")
	)
	local knobs = Config.Foliage
	check(
		"foliage: TrunkFraction / min / max are the published knobs",
		knobs.TrunkFraction == 0.12
			and knobs.TrunkRadiusMin == 1
			and knobs.TrunkRadiusMax == 8
			and knobs.TrunkSink == 2
			and knobs.TrunkHeightMax == 40
	)
	-- Single MeshPart tree with a canopy-dominated bbox (60 x 80 x 50): radius is
	-- max(60, 50) * 0.12 = 7.2, still >= 1, not a tiny trunk-part fallback.
	local canopyR = FoliagePlan.bboxTrunkRadius(
		60,
		50,
		knobs.TrunkFraction,
		knobs.TrunkRadiusMin,
		knobs.TrunkRadiusMax
	)
	check(
		"foliage: a canopy-dominated single-mesh bbox still gets a wide centred radius",
		math.abs(canopyR - 7.2) < 1e-6 and canopyR >= 1
	)
	local canopyCX, canopyCZ = FoliagePlan.trunkCenter(10, 20, nil, nil, nil, nil)
	check(
		"foliage: with no named trunk the collider is centred on the bbox",
		canopyCX == 10 and canopyCZ == 20
	)
	check("foliage: auto radius uses max bbox * fraction, clamped max", FoliagePlan.trunkRadius({
		Scale = 1,
		BBoxX = 100,
		BBoxZ = 100,
		Fraction = knobs.TrunkFraction,
		RadiusMin = knobs.TrunkRadiusMin,
		RadiusMax = knobs.TrunkRadiusMax,
	}) == knobs.TrunkRadiusMax)
	check("foliage: auto radius is clamped up on a skinny bbox", FoliagePlan.trunkRadius({
		Scale = 1,
		BBoxX = 4,
		BBoxZ = 4,
		Fraction = knobs.TrunkFraction,
		RadiusMin = knobs.TrunkRadiusMin,
		RadiusMax = knobs.TrunkRadiusMax,
	}) == knobs.TrunkRadiusMin)
	check(
		"foliage: a thin named trunk does not shrink a wide canopy radius",
		FoliagePlan.trunkRadius({
			Scale = 1,
			BBoxX = 40,
			BBoxZ = 40,
			Fraction = knobs.TrunkFraction,
			RadiusMin = knobs.TrunkRadiusMin,
			RadiusMax = knobs.TrunkRadiusMax,
		}) == 4.8
	)
	check("foliage: ZE_TrunkRadius tracks ScaleTo", FoliagePlan.trunkRadius({
		Override = 1.2,
		Scale = 1.25,
		BBoxX = 40,
		BBoxZ = 40,
		Fraction = knobs.TrunkFraction,
		RadiusMin = knobs.TrunkRadiusMin,
		RadiusMax = knobs.TrunkRadiusMax,
	}) == 1.5)
	local namedX, namedZ = FoliagePlan.trunkCenter(10, 20, 3, 4, 1, -2)
	check(
		"foliage: named trunk plus ZE_TrunkOffsetX/Z shifts the centre",
		namedX == 4 and namedZ == 2
	)
	check(
		"foliage: probe may enlarge a radius but never shrink it",
		FoliagePlan.refineRadius(4, 7, 8) == 7
			and FoliagePlan.refineRadius(4, 1, 8) == 4
			and FoliagePlan.refineRadius(4, nil, 8) == 4
			and FoliagePlan.refineRadius(4, 12, 8) == 8
	)
	local bY, tY, spanH = FoliagePlan.trunkSpan(10, 80, knobs.TrunkSink, knobs.TrunkHeightMax)
	check(
		"foliage: collider starts 2 studs below ground and caps at TrunkHeightMax",
		bY == 8 and tY == 50 and spanH == 42
	)
	check(
		"foliage: trunk height helper stays in range",
		FoliagePlan.trunkHeight(40, 20, knobs.TrunkHeightMin, knobs.TrunkHeightMax) == 20
			and FoliagePlan.trunkHeight(3, nil, knobs.TrunkHeightMin, knobs.TrunkHeightMax)
				== knobs.TrunkHeightMin
	)
	local stripped = FoliagePlan.applyVisualStrip({
		{ Name = "Crown", Attr = nil, CanCollide = true },
		{ Name = "TrunkCollider", Attr = true, CanCollide = true },
		{ Name = "Leaf", Attr = nil, CanCollide = true },
	})
	check(
		"foliage: TrunkCollider survives the CanCollide=false descendant pass",
		#stripped == 3
			and stripped[1].CanCollide == false
			and stripped[2].CanCollide == true
			and stripped[2].Name == "TrunkCollider"
			and stripped[3].CanCollide == false
	)
	check(
		"foliage: isTrunkColliderPart matches name or attribute",
		FoliagePlan.isTrunkColliderPart("TrunkCollider", nil)
			and FoliagePlan.isTrunkColliderPart("Part", true)
			and not FoliagePlan.isTrunkColliderPart("Leaf", nil)
	)
	check("foliage: DebugColliders is off by default", knobs.DebugColliders == false)
	check(
		"foliage: anything taller than TreeMinHeight is a tree",
		FoliagePlan.isTreeHeight(20, knobs.TreeMinHeight)
			and FoliagePlan.isTreeHeight(knobs.TreeMinHeight, knobs.TreeMinHeight)
			and not FoliagePlan.isTreeHeight(5, knobs.TreeMinHeight)
	)
	local diaY, lenY = FoliagePlan.partSpan(2, 40, 1.5)
	local diaX, lenX = FoliagePlan.partSpan(40, 2, 1.5)
	local diaZ, lenZ = FoliagePlan.partSpan(1.5, 2, 40)
	check(
		"foliage: partSpan treats the longest axis as length, not diameter",
		math.abs(diaY - 2) < 1e-6
			and math.abs(lenY - 40) < 1e-6
			and math.abs(diaX - 2) < 1e-6
			and math.abs(lenX - 40) < 1e-6
			and math.abs(diaZ - 2) < 1e-6
			and math.abs(lenZ - 40) < 1e-6
	)
	-- Tall, thin tree (8 x 60 x 8) with an offset crown: collider sits on the low trunk, not the crown.
	local tallH = FoliagePlan.trunkHeight(60, nil, knobs.TrunkHeightMin, knobs.TrunkHeightMax)
	check(
		"foliage: a tall bbox gets a ground-to-at-least-12-stud collider",
		FoliagePlan.isTreeHeight(60, knobs.TreeMinHeight)
			and tallH >= 12
			and tallH >= knobs.TrunkHeightMin
			and tallH <= knobs.TrunkHeightMax
	)
	local tallRadius = FoliagePlan.trunkRadius({
		Scale = 1,
		BBoxX = 8,
		BBoxZ = 8,
		Fraction = knobs.TrunkFraction,
		RadiusMin = knobs.TrunkRadiusMin,
		RadiusMax = knobs.TrunkRadiusMax,
	})
	check(
		"foliage: a tall thin bbox is not clamped to a tiny radius",
		tallRadius >= knobs.TrunkRadiusMin and tallRadius <= knobs.TrunkRadiusMax
	)
	local cx, cz = FoliagePlan.lowestCentroid({
		{ X = 10, Y = 40, Z = 0 }, -- crown, offset, high
		{ X = 0, Y = 2, Z = 0 }, -- trunk at the base
		{ X = 0.4, Y = 3, Z = -0.2 },
	}, 0, 12)
	check(
		"foliage: lowest-parts centroid ignores the offset crown",
		cx ~= nil
			and cz ~= nil
			and math.abs((cx :: number) - 0.2) < 0.05
			and math.abs(cz :: number) < 0.15
	)
	check("foliage: TallPine01 is a foliage name", FoliagePlan.isFoliageName("TallPine01"))
	check("foliage: oak_tree is a foliage name", FoliagePlan.isFoliageName("oak_tree"))
	check("foliage: StreetLamp is not a tree", not FoliagePlan.isFoliageName("StreetLamp"))
	check(
		"foliage: Dacha / ZE_ names are protected",
		FoliagePlan.isProtectedName("Dacha") and FoliagePlan.isProtectedName("ZE_Dummy")
	)
	check(
		"foliage: Trees is a foliage folder",
		FoliagePlan.isFoliageFolderName("Trees") and FoliagePlan.isFoliageFolderName("Tree Pack")
	)
	check(
		"foliage: a tall thin bbox looks like a tree, a wide building does not",
		FoliagePlan.looksLikeTree(8, 60, 8, knobs.TreeMinHeight)
			and not FoliagePlan.looksLikeTree(40, 16, 30, knobs.TreeMinHeight)
	)
	check("foliage: TrunkRadiusMax allows big trunks", knobs.TrunkRadiusMax >= 8)
	-- Tall, wide trunk silhouette (radius 5, centre 10, 20) from 8 inward hits.
	local hits = {}
	for i = 1, 8 do
		local ang = ((i - 1) / 8) * math.pi * 2
		table.insert(hits, { X = 10 + 5 * math.cos(ang), Y = 3, Z = 20 + 5 * math.sin(ang) })
	end
	local hx, hz, hr = FoliagePlan.trunkFromHits(hits)
	check(
		"foliage: silhouette centre and radius match a tall wide trunk",
		hx ~= nil
			and hz ~= nil
			and hr ~= nil
			and math.abs((hx :: number) - 10) < 0.05
			and math.abs((hz :: number) - 20) < 0.05
			and math.abs((hr :: number) - 5) < 0.05
	)
	local tooFew = FoliagePlan.trunkFromHits({
		{ X = 0, Y = 1, Z = 0 },
		{ X = 1, Y = 1, Z = 0 },
	})
	check("foliage: silhouette needs at least 3 hits", tooFew == nil)
	-- Offset hits (wider on one side) still produce a usable radius, not a tiny clamp.
	local wideHits = {
		{ X = 0, Y = 1, Z = 0 },
		{ X = 12, Y = 1, Z = 0 },
		{ X = 6, Y = 1, Z = 5 },
		{ X = 6, Y = 1, Z = -5 },
	}
	local _wx, _wz, wr = FoliagePlan.trunkFromHits(wideHits)
	check(
		"foliage: a wide measured trunk is larger than the old 2.5 cap would allow",
		wr ~= nil and (wr :: number) > 2.5 and (wr :: number) <= 8
	)
	check(
		"foliage: empty budget yields nothing",
		#FoliagePlan.sample(
				FoliagePlan.RaidZones,
				raidBlock,
				cfg.TreeSpacing,
				0,
				FoliagePlan.rng(1)
			) == 0
	)
end

print(string.format("%d unit checks passed, %d failed", passes, failures))
if failures > 0 then
	error("unit tests failed", 0)
end
