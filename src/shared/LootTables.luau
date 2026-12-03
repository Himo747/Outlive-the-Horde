--!strict
-- Container loot tables (pure; unit-tested). The server rolls these on first open.
local Items = require(script.Parent.Items)

local LootTables = {}

export type Rarity = "Common" | "Uncommon" | "Rare" | "Epic"
export type Row = { DefId: string, Weight: number, Min: number, Max: number, Rarity: Rarity }
export type Drop = { DefId: string, Count: number, Rarity: Rarity }
export type Table = {
	Id: string,
	RollsMin: number,
	RollsMax: number,
	Rows: { Row },
	EmptyChance: number?,
}

local function makeRow(
	defId: string,
	weight: number,
	minN: number,
	maxN: number,
	rarity: Rarity
): Row
	return { DefId = defId, Weight = weight, Min = minN, Max = maxN, Rarity = rarity }
end

LootTables.Defs = {
	Crate = {
		Id = "Crate",
		RollsMin = 1,
		RollsMax = 3,
		Rows = {
			makeRow("Bread", 30, 1, 2, "Common"),
			makeRow("Bandage", 22, 1, 2, "Common"),
			makeRow("Ammo9x18", 18, 8, 16, "Common"),
			makeRow("Ammo762x39", 10, 5, 10, "Uncommon"),
			makeRow("Medkit", 8, 1, 1, "Uncommon"),
			makeRow("AntiqueWatch", 4, 1, 1, "Rare"),
		},
	},
	Cabinet = {
		Id = "Cabinet",
		RollsMin = 1,
		RollsMax = 2,
		Rows = {
			makeRow("Bandage", 28, 1, 2, "Common"),
			makeRow("Bread", 18, 1, 1, "Common"),
			makeRow("Medkit", 16, 1, 1, "Uncommon"),
			makeRow("Ammo9x18", 16, 8, 16, "Common"),
			makeRow("Ammo762x39", 12, 5, 10, "Uncommon"),
			makeRow("AntiqueWatch", 6, 1, 1, "Rare"),
		},
	},
	Safe = {
		Id = "Safe",
		RollsMin = 1,
		RollsMax = 2,
		Rows = {
			makeRow("AntiqueWatch", 28, 1, 1, "Rare"),
			makeRow("Medkit", 24, 1, 2, "Uncommon"),
			makeRow("Makarov", 16, 1, 1, "Rare"),
			makeRow("Ammo9x18", 14, 16, 32, "Uncommon"),
			makeRow("Ammo762x39", 10, 10, 20, "Uncommon"),
			makeRow("SKS", 6, 1, 1, "Epic"),
		},
	},
	WeaponBox = {
		Id = "WeaponBox",
		RollsMin = 1,
		RollsMax = 2,
		Rows = {
			makeRow("Ammo762x39", 28, 10, 20, "Common"),
			makeRow("Ammo9x18", 22, 16, 32, "Common"),
			makeRow("Makarov", 20, 1, 1, "Uncommon"),
			makeRow("SKS", 16, 1, 1, "Rare"),
			makeRow("AKM", 8, 1, 1, "Epic"),
			makeRow("Bandage", 6, 1, 2, "Common"),
		},
	},
	-- Mostly empty pockets: ~35% chance of 1–2 small items.
	Zombie = {
		Id = "Zombie",
		EmptyChance = 0.65,
		RollsMin = 1,
		RollsMax = 2,
		Rows = {
			makeRow("Bandage", 30, 1, 2, "Common"),
			makeRow("Ammo9x18", 22, 8, 16, "Common"),
			makeRow("Bread", 16, 1, 1, "Common"),
			makeRow("Ammo762x39", 14, 5, 10, "Uncommon"),
			makeRow("AntiqueWatch", 10, 1, 1, "Rare"),
			makeRow("Medkit", 8, 1, 1, "Uncommon"),
		},
	},
} :: { [string]: Table }

function LootTables.get(kind: string): Table?
	return LootTables.Defs[kind]
end

local function pick(rows: { Row }, u: number): Row
	local total = 0
	for _, r in rows do
		total += r.Weight
	end
	if total <= 0 then
		return rows[1]
	end
	local t = math.clamp(u, 0, 0.999999) * total
	local acc = 0
	for _, r in rows do
		acc += r.Weight
		if t < acc then
			return r
		end
	end
	return rows[#rows]
end

local function countOf(entry: Row, u: number): number
	if entry.Max <= entry.Min then
		return entry.Min
	end
	return entry.Min + math.floor(math.clamp(u, 0, 0.999999) * (entry.Max - entry.Min + 1))
end

-- `rng` returns a number in [0, 1). Two draws per roll (row, then count).
function LootTables.roll(kind: string, rng: () -> number): { Drop }
	local def = LootTables.get(kind)
	if not def then
		return {}
	end
	local emptyChance = def.EmptyChance or 0
	if emptyChance > 0 and rng() < emptyChance then
		return {}
	end
	local rolls = def.RollsMin
	if def.RollsMax > def.RollsMin then
		rolls = countOf(
			{ DefId = "", Weight = 1, Min = def.RollsMin, Max = def.RollsMax, Rarity = "Common" },
			rng()
		)
	end
	local drops = {}
	for _ = 1, rolls do
		local picked = pick(def.Rows, rng())
		if Items.get(picked.DefId) then
			local n = countOf(picked, rng())
			local cap = (Items.get(picked.DefId) :: Items.Def).StackMax
			table.insert(
				drops,
				{ DefId = picked.DefId, Count = math.clamp(n, 1, cap), Rarity = picked.Rarity }
			)
		end
	end
	return drops
end

return table.freeze(LootTables)
