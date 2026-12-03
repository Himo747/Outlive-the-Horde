--!strict
-- Profile default + sanitize (pure; unit-tested). All money is integer roubles.
local Grid = require(script.Parent.Grid)
local Items = require(script.Parent.Items)
local Quests = require(script.Parent.Quests)
local Slots = require(script.Parent.Slots)
local RaidOutcome = require(script.Parent.RaidOutcome)

local ProfileSchema = {}

export type Loadout = {
	Backpack: string?,
	Head: string?,
	Chest: string?,
	Primary: string?,
	Secondary: string?,
	Ammo1: string?,
	Ammo2: string?,
	Ammo3: string?,
	Ammo4: string?,
	Med1: string?,
	Med2: string?,
	Med3: string?,
	Med4: string?,
}

export type Profile = {
	Cash: number,
	Stash: Grid.Bag,
	Gear: { Grid.Entry }, -- equipped items (not on the stash grid)
	Loadout: Loadout,
	Quests: { [string]: Quests.Progress },
	Stats: { Raids: number, Extracts: number, Deaths: number },
	SchemaVersion: number,
	StashRevision: number,
	Mail: { Grid.Entry }, -- insurance / overflow that didn't fit in the stash
	Raid: { RaidId: string, StartedAt: number, Insured: { string } }?,
	PendingInsurance: { RaidId: string }?,
}

ProfileSchema.CURRENT = 2
ProfileSchema.STASH_W = 10
ProfileSchema.STASH_H = 18
ProfileSchema.STARTING_CASH = 5000
ProfileSchema.MAX_CASH = 1e9

local function inst(
	id: string,
	defId: string,
	x: number,
	y: number,
	r: number,
	count: number
): Grid.Entry
	return { InstId = id, DefId = defId, X = x, Y = y, R = r, Count = count }
end

function ProfileSchema.emptyLoadout(): Loadout
	return Slots.empty() :: any
end

function ProfileSchema.default(): Profile
	-- Starter kit laid out in the top of the stash so the tutorial has something to grab.
	local stash: Grid.Bag = {
		W = ProfileSchema.STASH_W,
		H = ProfileSchema.STASH_H,
		Items = {
			inst("start_bag", "SchoolBag", 0, 0, 0, 1),
			inst("start_coat", "QuiltedJacket", 2, 0, 0, 1),
			inst("start_pm", "Makarov", 4, 0, 0, 1),
			inst("start_ammo", "Ammo9x18", 6, 0, 0, 32),
			inst("start_band", "Bandage", 7, 0, 0, 2),
		},
	}
	return {
		Cash = ProfileSchema.STARTING_CASH,
		Stash = stash,
		Loadout = ProfileSchema.emptyLoadout(),
		Gear = {},
		Quests = {
			[Quests.TutorialId] = { Id = Quests.TutorialId, Step = 1, Done = false },
		},
		Stats = { Raids = 0, Extracts = 0, Deaths = 0 },
		SchemaVersion = ProfileSchema.CURRENT,
		StashRevision = 0,
		Mail = {},
		Raid = nil,
		PendingInsurance = nil,
	}
end

local function finite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function whole(n: any, lo: number, hi: number, fallback: number): number
	if not finite(n) or n ~= math.floor(n) then
		return fallback
	end
	return math.clamp(n, lo, hi)
end

function ProfileSchema.sanitize(raw: any): Profile
	local out = ProfileSchema.default()
	if type(raw) ~= "table" then
		return out
	end
	out.Cash = whole(raw.Cash, 0, ProfileSchema.MAX_CASH, out.Cash)
	out.Stash = { W = ProfileSchema.STASH_W, H = ProfileSchema.STASH_H, Items = {} }
	if type(raw.Stash) == "table" and type(raw.Stash.Items) == "table" then
		local seen: { [string]: boolean } = {}
		for _, e in raw.Stash.Items do
			if
				type(e) == "table"
				and type(e.InstId) == "string"
				and #e.InstId > 0
				and #e.InstId <= 64
				and not seen[e.InstId]
				and type(e.DefId) == "string"
				and Items.get(e.DefId)
			then
				local entry: Grid.Entry = {
					InstId = e.InstId,
					DefId = e.DefId,
					X = whole(e.X, 0, 64, 0),
					Y = whole(e.Y, 0, 64, 0),
					R = if e.R == 1 then 1 else 0,
					Count = 1,
				}
				local def = Items.get(e.DefId) :: Items.Def
				entry.Count = whole(e.Count, 1, def.StackMax, 1)
				if Grid.add(out.Stash, entry) == nil then
					table.insert(out.Stash.Items, entry)
					seen[e.InstId] = true
				end
			end
		end
	end
	-- Gear is a bag-less list of equipped items; loadout slots must point at InstIds in Gear.
	if type(raw.Gear) == "table" then
		local seen: { [string]: boolean } = {}
		for _, e in out.Stash.Items do
			seen[e.InstId] = true
		end
		for _, e in raw.Gear do
			if
				type(e) == "table"
				and type(e.InstId) == "string"
				and #e.InstId > 0
				and not seen[e.InstId]
				and type(e.DefId) == "string"
				and Items.get(e.DefId)
			then
				local def = Items.get(e.DefId) :: Items.Def
				local entry: Grid.Entry = {
					InstId = e.InstId,
					DefId = e.DefId,
					X = 0,
					Y = 0,
					R = if e.R == 1 then 1 else 0,
					Count = whole(e.Count, 1, def.StackMax, 1),
				}
				table.insert(out.Gear, entry)
				seen[e.InstId] = true
			end
		end
	end
	if type(raw.Loadout) == "table" then
		-- v1 -> v2: Armor/Clothing/Ammo/Meds became Chest/Ammo1/Med1 (see Slots.migrate).
		local migrated, orphans = Slots.migrate(raw.Loadout)
		local gearById: { [string]: Grid.Entry } = {}
		for _, e in out.Gear do
			gearById[e.InstId] = e
		end
		local used: { [string]: boolean } = {}
		for _, slot in Slots.Names do
			local id = migrated[slot]
			local e = if id then gearById[id] else nil
			if id and e and not used[id] and Slots.accepts(slot, Items.get(e.DefId)) then
				(out.Loadout :: any)[slot] = id
				used[id] = true
			elseif id then
				table.insert(orphans, id)
			end
		end
	end
	-- Anything in Gear that no slot points at goes back to the stash (or mail).
	do
		local keep: { Grid.Entry } = {}
		local back: { Grid.Entry } = {}
		for _, e in out.Gear do
			if Slots.slotOf(out.Loadout :: any, e.InstId) then
				table.insert(keep, e)
			else
				table.insert(back, e)
			end
		end
		if #back > 0 then
			out.Gear = keep
			out.Mail = RaidOutcome.deposit(out.Stash, out.Mail, back)
		end
	end
	if type(raw.Quests) == "table" then
		for id, p in raw.Quests do
			if type(id) == "string" and type(p) == "table" then
				local def = Quests.def(id)
				if def then
					out.Quests[id] = {
						Id = id,
						Step = whole(p.Step, 1, #def.Steps, 1),
						Done = p.Done == true,
					}
				end
			end
		end
	end
	if type(raw.Stats) == "table" then
		out.Stats.Raids = whole(raw.Stats.Raids, 0, 1e9, 0)
		out.Stats.Extracts = whole(raw.Stats.Extracts, 0, 1e9, 0)
		out.Stats.Deaths = whole(raw.Stats.Deaths, 0, 1e9, 0)
	end
	out.StashRevision = whole(raw.StashRevision, 0, 1e12, 0)
	if type(raw.Mail) == "table" then
		local seen: { [string]: boolean } = {}
		for _, e in out.Stash.Items do
			seen[e.InstId] = true
		end
		for _, e in out.Gear do
			seen[e.InstId] = true
		end
		for _, e in raw.Mail do
			if
				type(e) == "table"
				and type(e.InstId) == "string"
				and #e.InstId > 0
				and not seen[e.InstId]
				and type(e.DefId) == "string"
				and Items.get(e.DefId)
			then
				local def = Items.get(e.DefId) :: Items.Def
				table.insert(out.Mail, {
					InstId = e.InstId,
					DefId = e.DefId,
					X = 0,
					Y = 0,
					R = if e.R == 1 then 1 else 0,
					Count = whole(e.Count, 1, def.StackMax, 1),
				})
				seen[e.InstId] = true
			end
		end
	end
	if
		type(raw.Raid) == "table"
		and type(raw.Raid.RaidId) == "string"
		and #raw.Raid.RaidId <= 64
	then
		local insured = {}
		if type(raw.Raid.Insured) == "table" then
			for _, id in raw.Raid.Insured do
				if type(id) == "string" and #id <= 64 then
					table.insert(insured, id)
				end
			end
		end
		out.Raid = {
			RaidId = raw.Raid.RaidId,
			StartedAt = whole(raw.Raid.StartedAt, 0, 1e12, 0),
			Insured = insured,
		}
	end
	if
		type(raw.PendingInsurance) == "table"
		and type(raw.PendingInsurance.RaidId) == "string"
		and #raw.PendingInsurance.RaidId <= 64
	then
		out.PendingInsurance = { RaidId = raw.PendingInsurance.RaidId }
	end
	out.SchemaVersion = ProfileSchema.CURRENT
	return out
end

function ProfileSchema.slotNames(): { string }
	return Slots.Names
end

return table.freeze(ProfileSchema)
