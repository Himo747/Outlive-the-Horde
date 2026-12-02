--!strict
-- Tarkov-style grid math (pure; unit-tested under lune). Rotation 0 = def.W x def.H,
-- rotation 1 = swapped. All coordinates are integer cells; the origin is the top-left
-- of the item's footprint.
local Items = require(script.Parent.Items)

local Grid = {}

export type Entry = {
	InstId: string,
	DefId: string,
	X: number,
	Y: number,
	R: number, -- 0 or 1
	Count: number,
}

export type Bag = { W: number, H: number, Items: { Entry } }

function Grid.size(def: Items.Def, r: number): (number, number)
	if r % 2 == 1 then
		return def.H, def.W
	end
	return def.W, def.H
end

function Grid.inBounds(bag: Bag, x: number, y: number, w: number, h: number): boolean
	return x >= 0 and y >= 0 and x + w <= bag.W and y + h <= bag.H
end

local function overlaps(
	ax: number,
	ay: number,
	aw: number,
	ah: number,
	bx: number,
	by: number,
	bw: number,
	bh: number
): boolean
	return ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah
end

function Grid.find(bag: Bag, instId: string): Entry?
	for _, e in bag.Items do
		if e.InstId == instId then
			return e
		end
	end
	return nil
end

-- Returns nil if the item fits (no overlap with any entry except `ignoreId`), else a reason.
function Grid.blocked(
	bag: Bag,
	def: Items.Def,
	x: number,
	y: number,
	r: number,
	ignoreId: string?
): string?
	if r ~= 0 and r ~= 1 then
		return "Invalid"
	end
	if x ~= math.floor(x) or y ~= math.floor(y) or x < 0 or y < 0 then
		return "Invalid"
	end
	local w, h = Grid.size(def, r)
	if not Grid.inBounds(bag, x, y, w, h) then
		return "Bounds"
	end
	for _, e in bag.Items do
		if e.InstId ~= ignoreId then
			local other = Items.get(e.DefId)
			if other then
				local ow, oh = Grid.size(other, e.R)
				if overlaps(x, y, w, h, e.X, e.Y, ow, oh) then
					return "Overlap"
				end
			end
		end
	end
	return nil
end

-- First free top-left cell (row-major) that fits this def at rotation r, or nil.
function Grid.firstFit(bag: Bag, def: Items.Def, r: number, ignoreId: string?): (number?, number?)
	local w, h = Grid.size(def, r)
	for y = 0, bag.H - h do
		for x = 0, bag.W - w do
			if Grid.blocked(bag, def, x, y, r, ignoreId) == nil then
				return x, y
			end
		end
	end
	return nil, nil
end

-- Tries rotation 0 then 1.
function Grid.anyFit(bag: Bag, def: Items.Def, ignoreId: string?): (number?, number?, number?)
	for _, r in { 0, 1 } do
		local x, y = Grid.firstFit(bag, def, r, ignoreId)
		if x ~= nil and y ~= nil then
			return x, y, r
		end
	end
	return nil, nil, nil
end

function Grid.add(bag: Bag, entry: Entry): string?
	local def = Items.get(entry.DefId)
	if not def then
		return "Unknown"
	end
	if entry.Count < 1 or entry.Count > def.StackMax or entry.Count ~= math.floor(entry.Count) then
		return "Invalid"
	end
	if Grid.find(bag, entry.InstId) then
		return "Duplicate"
	end
	return Grid.blocked(bag, def, entry.X, entry.Y, entry.R, nil)
end

function Grid.remove(bag: Bag, instId: string): Entry?
	for i, e in bag.Items do
		if e.InstId == instId then
			table.remove(bag.Items, i)
			return e
		end
	end
	return nil
end

-- Move/rotate an existing item. Returns nil on success.
function Grid.place(bag: Bag, instId: string, x: number, y: number, r: number): string?
	local e = Grid.find(bag, instId)
	if not e then
		return "Missing"
	end
	local def = Items.get(e.DefId)
	if not def then
		return "Unknown"
	end
	local reason = Grid.blocked(bag, def, x, y, r, instId)
	if reason then
		return reason
	end
	e.X, e.Y, e.R = x, y, r
	return nil
end

-- Merge `fromId` into `intoId` if same def and the stack has room. Returns leftover count
-- (0 if the source stack is gone).
function Grid.stackInto(bag: Bag, fromId: string, intoId: string): (number?, string?)
	if fromId == intoId then
		return nil, "Invalid"
	end
	local from, into = Grid.find(bag, fromId), Grid.find(bag, intoId)
	if not from or not into then
		return nil, "Missing"
	end
	if from.DefId ~= into.DefId then
		return nil, "Mismatch"
	end
	local def = Items.get(from.DefId)
	if not def or def.StackMax <= 1 then
		return nil, "Mismatch"
	end
	local room = def.StackMax - into.Count
	if room <= 0 then
		return nil, "Full"
	end
	local moved = math.min(room, from.Count)
	into.Count += moved
	from.Count -= moved
	if from.Count <= 0 then
		Grid.remove(bag, fromId)
		return 0, nil
	end
	return from.Count, nil
end

function Grid.clone(bag: Bag): Bag
	local items = {}
	for i, e in bag.Items do
		items[i] = table.clone(e)
	end
	return { W = bag.W, H = bag.H, Items = items }
end

return table.freeze(Grid)
