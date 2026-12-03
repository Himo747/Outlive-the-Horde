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
local RaidLayout = loadShared("RaidLayout")
local RaidOutcome = loadShared("RaidOutcome")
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

print(string.format("%d unit checks passed, %d failed", passes, failures))
if failures > 0 then
	error("unit tests failed", 0)
end
