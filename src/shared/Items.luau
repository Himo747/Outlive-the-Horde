--!strict
-- Item definitions. All money is integer roubles. Sizes are stash-grid cells.
local Items = {}

export type Slot =
	"Backpack"
	| "Head"
	| "Armor"
	| "Clothing"
	| "Primary"
	| "Secondary"
	| "Ammo"
	| "Meds"
	| "None"

export type Def = {
	Id: string,
	Name: string,
	W: number,
	H: number,
	StackMax: number,
	Slot: Slot,
	Buy: number, -- 0 = not sold in the vendor
	Sell: number,
	Desc: string,
	Color: { number }, -- RGB 0..255, for the stash tile
	Caliber: string?, -- ammo and guns
	MagSize: number?, -- guns
	Damage: number?, -- guns, body shot
	FireDelay: number?, -- seconds between shots
	SpreadHip: number?, -- degrees
	SpreadAds: number?,
	RecoilPitch: number?,
	Automatic: boolean?,
	Range: number?,
	HeadMul: number?,
	ReloadSeconds: number?, -- empty-mag reload
	ReloadTacticalSeconds: number?, -- mag still has rounds
	ReloadEmptySeconds: number?,
	Heal: number?, -- meds: total health restored
	HealSeconds: number?,
	InnerW: number?, -- backpack carry grid
	InnerH: number?,
	Insure: number, -- insurance premium (paid in the lobby before a raid)
}

Items.Order = {
	"SchoolBag",
	"Ushanka",
	"Helmet",
	"QuiltedJacket",
	"FlakVest",
	"Makarov",
	"SKS",
	"AKM",
	"Ammo9x18",
	"Ammo762x39",
	"Bandage",
	"Medkit",
	"Bread",
	"AntiqueWatch",
}

Items.Defs = {
	SchoolBag = {
		Id = "SchoolBag",
		Name = "School bag",
		W = 2,
		H = 3,
		StackMax = 1,
		Slot = "Backpack",
		Buy = 4000,
		Sell = 1200,
		Desc = "A worn backpack. Wear it on a run to carry loot.",
		Color = { 70, 80, 60 },
		InnerW = 4,
		InnerH = 5,
		Insure = 400,
	},
	Ushanka = {
		Id = "Ushanka",
		Name = "Ushanka",
		W = 2,
		H = 2,
		StackMax = 1,
		Slot = "Head",
		Buy = 900,
		Sell = 250,
		Desc = "Fur hat. Warm, and it looks the part.",
		Color = { 110, 90, 70 },
		Insure = 100,
	},
	Helmet = {
		Id = "Helmet",
		Name = "SSh-68 helmet",
		W = 2,
		H = 2,
		StackMax = 1,
		Slot = "Head",
		Buy = 6000,
		Sell = 2000,
		Desc = "Steel helmet. Takes the edge off headshots.",
		Color = { 70, 78, 60 },
		Insure = 700,
	},
	QuiltedJacket = {
		Id = "QuiltedJacket",
		Name = "Quilted jacket",
		W = 2,
		H = 2,
		StackMax = 1,
		Slot = "Clothing",
		Buy = 2500,
		Sell = 700,
		Desc = "Vatnik coat. Keeps the wind off; almost no protection.",
		Color = { 90, 95, 100 },
		Insure = 250,
	},
	FlakVest = {
		Id = "FlakVest",
		Name = "Flak vest",
		W = 2,
		H = 2,
		StackMax = 1,
		Slot = "Armor",
		Buy = 12000,
		Sell = 4000,
		Desc = "Old plates. Cuts some bullet and zombie damage.",
		Color = { 55, 58, 48 },
		Insure = 1500,
	},
	Makarov = {
		Id = "Makarov",
		Name = "Makarov PM",
		W = 2,
		H = 1,
		StackMax = 1,
		Slot = "Secondary",
		Buy = 6000,
		Sell = 2000,
		Desc = "9x18 pistol. Sidearm.",
		Color = { 40, 42, 45 },
		Caliber = "9x18",
		MagSize = 8,
		Damage = 28,
		FireDelay = 0.2,
		SpreadHip = 1.6,
		SpreadAds = 0.5,
		RecoilPitch = 0.8,
		Automatic = false,
		Range = 180,
		HeadMul = 2,
		ReloadSeconds = 1.6,
		ReloadTacticalSeconds = 1.15,
		ReloadEmptySeconds = 1.6,
		Insure = 800,
	},
	SKS = {
		Id = "SKS",
		Name = "SKS",
		W = 5,
		H = 1,
		StackMax = 1,
		Slot = "Primary",
		Buy = 22000,
		Sell = 8000,
		Desc = "7.62x39 carbine. Your first long gun.",
		Color = { 50, 42, 32 },
		Caliber = "762x39",
		MagSize = 10,
		Damage = 48,
		FireDelay = 0.25,
		SpreadHip = 2.2,
		SpreadAds = 0.45,
		RecoilPitch = 1.1,
		Automatic = false,
		Range = 350,
		HeadMul = 2,
		ReloadSeconds = 2.2,
		ReloadTacticalSeconds = 1.7,
		ReloadEmptySeconds = 2.2,
		Insure = 2500,
	},
	AKM = {
		Id = "AKM",
		Name = "AKM",
		W = 5,
		H = 2,
		StackMax = 1,
		Slot = "Primary",
		Buy = 38000,
		Sell = 14000,
		Desc = "7.62x39 assault rifle. Automatic.",
		Color = { 45, 48, 40 },
		Caliber = "762x39",
		MagSize = 30,
		Damage = 42,
		FireDelay = 0.1,
		SpreadHip = 3.0,
		SpreadAds = 1.1,
		RecoilPitch = 1.4,
		Automatic = true,
		Range = 320,
		HeadMul = 1.8,
		ReloadSeconds = 2.4,
		ReloadTacticalSeconds = 1.8,
		ReloadEmptySeconds = 2.4,
		Insure = 4000,
	},
	Ammo9x18 = {
		Id = "Ammo9x18",
		Name = "9x18 mm",
		W = 1,
		H = 1,
		StackMax = 32,
		Slot = "Ammo",
		Buy = 320, -- per stack of 32, shop sells full stacks
		Sell = 8, -- per round
		Desc = "Makarov ammunition.",
		Color = { 160, 150, 80 },
		Caliber = "9x18",
		Insure = 0,
	},
	Ammo762x39 = {
		Id = "Ammo762x39",
		Name = "7.62x39 mm",
		W = 1,
		H = 1,
		StackMax = 30,
		Slot = "Ammo",
		Buy = 600,
		Sell = 15,
		Desc = "SKS ammunition.",
		Color = { 140, 120, 60 },
		Caliber = "762x39",
		Insure = 0,
	},
	Bandage = {
		Id = "Bandage",
		Name = "Bandage",
		W = 1,
		H = 1,
		StackMax = 5,
		Slot = "Meds",
		Buy = 400,
		Sell = 80,
		Desc = "Stops a bleed. Weak heal.",
		Color = { 200, 200, 210 },
		Heal = 20,
		HealSeconds = 3,
		Insure = 0,
	},
	Medkit = {
		Id = "Medkit",
		Name = "AI-2 kit",
		W = 1,
		H = 1,
		StackMax = 3,
		Slot = "Meds",
		Buy = 2500,
		Sell = 700,
		Desc = "A proper heal.",
		Color = { 180, 50, 50 },
		Heal = 55,
		HealSeconds = 5,
		Insure = 0,
	},
	Bread = {
		Id = "Bread",
		Name = "Rye bread",
		W = 1,
		H = 1,
		StackMax = 3,
		Slot = "Meds",
		Buy = 150,
		Sell = 40,
		Desc = "Food. Eat it from a meds slot to heal a little.",
		Color = { 160, 120, 70 },
		Heal = 10,
		HealSeconds = 2,
		Insure = 0,
	},
	AntiqueWatch = {
		Id = "AntiqueWatch",
		Name = "Antique watch",
		W = 1,
		H = 1,
		StackMax = 1,
		Slot = "None",
		Buy = 0,
		Sell = 8000,
		Desc = "Valuable loot. The vendor will buy it; he does not sell it.",
		Color = { 180, 150, 50 },
		Insure = 400,
	},
} :: { [string]: Def }

function Items.get(id: string): Def?
	return Items.Defs[id]
end

function Items.reloadSeconds(def: Def, empty: boolean): number
	if empty then
		return def.ReloadEmptySeconds or def.ReloadSeconds or 2
	end
	return def.ReloadTacticalSeconds or ((def.ReloadSeconds or 2) * 0.75)
end

-- Carry grid from an equipped backpack; pockets (2x2) if you brought none.
function Items.carrySize(defId: string?): (number, number)
	if defId then
		local def = Items.get(defId)
		if def and def.InnerW and def.InnerH then
			return def.InnerW, def.InnerH
		end
	end
	return 2, 2
end

-- Shop lists items the vendor sells (Buy > 0).
function Items.shopList(): { Def }
	local list = {}
	for _, id in Items.Order do
		local def = Items.Defs[id]
		if def.Buy > 0 then
			table.insert(list, def)
		end
	end
	return list
end

return table.freeze(Items)
