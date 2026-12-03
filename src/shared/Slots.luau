--!strict
-- Equipment slots (pure; unit-tested). The loadout is a flat table slot name -> InstId.
-- Slot kinds: Backpack, Head, Chest, Primary, Secondary, Ammo x4, Meds x4.
local Grid = require(script.Parent.Grid)
local Items = require(script.Parent.Items)

local Slots = {}

Slots.Names = {
	"Backpack",
	"Head",
	"Chest",
	"Primary",
	"Secondary",
	"Ammo1",
	"Ammo2",
	"Ammo3",
	"Ammo4",
	"Med1",
	"Med2",
	"Med3",
	"Med4",
}
Slots.AmmoSlots = { "Ammo1", "Ammo2", "Ammo3", "Ammo4" }
Slots.MedSlots = { "Med1", "Med2", "Med3", "Med4" }

local KIND: { [string]: string } = {
	Backpack = "Backpack",
	Head = "Head",
	Chest = "Chest",
	Primary = "Primary",
	Secondary = "Secondary",
	Ammo1 = "Ammo",
	Ammo2 = "Ammo",
	Ammo3 = "Ammo",
	Ammo4 = "Ammo",
	Med1 = "Meds",
	Med2 = "Meds",
	Med3 = "Meds",
	Med4 = "Meds",
}

function Slots.isSlot(name: any): boolean
	return type(name) == "string" and KIND[name] ~= nil
end

function Slots.kind(name: string): string?
	return KIND[name]
end

-- Does an item of this def fit in that slot? (server-side slot-type validation)
function Slots.accepts(slot: any, def: Items.Def?): boolean
	if type(slot) ~= "string" or not def then
		return false
	end
	local kind = KIND[slot]
	if kind == nil then
		return false
	end
	if kind == "Chest" then
		return def.Slot == "Armor" or def.Slot == "Clothing"
	end
	return def.Slot == kind
end

-- Slots of the group an item type belongs to, in order.
function Slots.candidates(def: Items.Def): { string }
	local out = {}
	for _, name in Slots.Names do
		if Slots.accepts(name, def) then
			table.insert(out, name)
		end
	end
	return out
end

-- Best slot for an item: an empty matching slot, else the first matching slot.
function Slots.pick(loadout: { [string]: any }, def: Items.Def): string?
	local list = Slots.candidates(def)
	for _, name in list do
		if loadout[name] == nil then
			return name
		end
	end
	return list[1]
end

function Slots.slotOf(loadout: { [string]: any }, instId: string): string?
	for _, name in Slots.Names do
		if loadout[name] == instId then
			return name
		end
	end
	return nil
end

function Slots.empty(): { [string]: string? }
	local t: { [string]: string? } = {}
	for _, name in Slots.Names do
		t[name] = nil
	end
	return t
end

-- Legacy loadout (7 slots: Armor, Clothing, Ammo, Meds) -> current slots.
-- Returns the new loadout and the InstIds that no longer have a slot (caller unequips them).
function Slots.migrate(raw: any): ({ [string]: string? }, { string })
	local out = Slots.empty()
	local orphans: { string } = {}
	if type(raw) ~= "table" then
		return out, orphans
	end
	local function take(id: any, slot: string)
		if type(id) ~= "string" then
			return
		end
		if out[slot] == nil then
			out[slot] = id
		else
			table.insert(orphans, id)
		end
	end
	for _, name in Slots.Names do
		if raw[name] ~= nil then
			take(raw[name], name)
		end
	end
	-- Legacy keys.
	take(raw.Armor, "Chest")
	take(raw.Clothing, "Chest")
	take(raw.Ammo, "Ammo1")
	take(raw.Meds, "Med1")
	return out, orphans
end

-- Total rounds of a caliber in the ammo slots.
function Slots.reserve(gear: { Grid.Entry }, loadout: { [string]: any }, caliber: string): number
	local n = 0
	for _, slot in Slots.AmmoSlots do
		local id = loadout[slot]
		if id then
			for _, e in gear do
				if e.InstId == id then
					local def = Items.get(e.DefId)
					if def and def.Slot == "Ammo" and def.Caliber == caliber then
						n += e.Count
					end
				end
			end
		end
	end
	return n
end

-- Remove up to n rounds of a caliber from the ammo slots (emptied stacks are removed from
-- gear and the slot). Returns how many were taken.
function Slots.draw(
	gear: { Grid.Entry },
	loadout: { [string]: any },
	caliber: string,
	n: number
): number
	local taken = 0
	for _, slot in Slots.AmmoSlots do
		if taken >= n then
			break
		end
		local id = loadout[slot]
		if id then
			for i, e in gear do
				if e.InstId == id then
					local def = Items.get(e.DefId)
					if def and def.Slot == "Ammo" and def.Caliber == caliber then
						local grab = math.min(e.Count, n - taken)
						e.Count -= grab
						taken += grab
						if e.Count <= 0 then
							table.remove(gear, i)
							loadout[slot] = nil
						end
					end
					break
				end
			end
		end
	end
	return taken
end

-- Put rounds back into ammo stacks of the same caliber (extract refund). Returns leftover.
function Slots.refund(
	gear: { Grid.Entry },
	loadout: { [string]: any },
	caliber: string,
	n: number
): number
	for _, slot in Slots.AmmoSlots do
		if n <= 0 then
			break
		end
		local id = loadout[slot]
		if id then
			for _, e in gear do
				if e.InstId == id then
					local def = Items.get(e.DefId)
					if def and def.Slot == "Ammo" and def.Caliber == caliber then
						local room = def.StackMax - e.Count
						local put = math.min(room, n)
						e.Count += put
						n -= put
					end
					break
				end
			end
		end
	end
	return n
end

return table.freeze(Slots)
