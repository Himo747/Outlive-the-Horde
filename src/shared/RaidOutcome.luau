--!strict
-- Pure raid-commit math (unit-tested). Extract keeps everything you still have;
-- death/timeout keeps only insured items that nobody looted off the body.
local Grid = require(script.Parent.Grid)
local Items = require(script.Parent.Items)

local RaidOutcome = {}

export type Kind = "Extract" | "Death" | "Timeout" | "Recover"

export type Result = { Returned: { Grid.Entry }, Lost: { Grid.Entry } }

function RaidOutcome.cloneEntry(e: Grid.Entry): Grid.Entry
	return {
		InstId = e.InstId,
		DefId = e.DefId,
		X = e.X,
		Y = e.Y,
		R = e.R,
		Count = e.Count,
	}
end

function RaidOutcome.insuranceCost(gear: { Grid.Entry }): number
	local sum = 0
	for _, e in gear do
		local def = Items.get(e.DefId)
		if def then
			sum += def.Insure
		end
	end
	return sum
end

function RaidOutcome.insuredIds(gear: { Grid.Entry }): { string }
	local ids = {}
	for _, e in gear do
		table.insert(ids, e.InstId)
	end
	return ids
end

local function setOf(ids: { string }): { [string]: boolean }
	local t: { [string]: boolean } = {}
	for _, id in ids do
		t[id] = true
	end
	return t
end

function RaidOutcome.resolve(
	brought: { Grid.Entry },
	insured: { string },
	looted: { string },
	kind: Kind
): Result
	local returned = {}
	local lost = {}
	if kind == "Extract" or kind == "Recover" then
		for _, e in brought do
			table.insert(returned, RaidOutcome.cloneEntry(e))
		end
		return { Returned = returned, Lost = lost }
	end
	local ins = setOf(insured)
	local taken = setOf(looted)
	for _, e in brought do
		if ins[e.InstId] and not taken[e.InstId] then
			table.insert(returned, RaidOutcome.cloneEntry(e))
		else
			table.insert(lost, RaidOutcome.cloneEntry(e))
		end
	end
	return { Returned = returned, Lost = lost }
end

-- Place as many items as will fit into the stash; leftovers go to mail.
function RaidOutcome.deposit(
	stash: Grid.Bag,
	mail: { Grid.Entry },
	items: { Grid.Entry }
): { Grid.Entry }
	local leftover = {}
	for _, incoming in items do
		local e = RaidOutcome.cloneEntry(incoming)
		local def = Items.get(e.DefId)
		if not def then
			continue
		end
		if Grid.find(stash, e.InstId) then
			continue
		end
		local x, y, r = Grid.anyFit(stash, def, nil)
		if x ~= nil and y ~= nil and r ~= nil then
			e.X, e.Y, e.R = x, y, r
			if Grid.add(stash, e) == nil then
				table.insert(stash.Items, e)
			else
				table.insert(leftover, e)
			end
		else
			table.insert(leftover, e)
		end
	end
	for _, e in mail do
		table.insert(leftover, RaidOutcome.cloneEntry(e))
	end
	-- Try previously-mailed items too, after the new ones (caller replaces mail with leftover).
	-- Re-run once so old mail also gets a chance if new items didn't fill the grid.
	local still = {}
	for _, e in leftover do
		if Grid.find(stash, e.InstId) then
			continue
		end
		local def = Items.get(e.DefId)
		if not def then
			continue
		end
		local x, y, r = Grid.anyFit(stash, def, nil)
		if x ~= nil and y ~= nil and r ~= nil then
			e.X, e.Y, e.R = x, y, r
			if Grid.add(stash, e) == nil then
				table.insert(stash.Items, e)
			else
				table.insert(still, e)
			end
		else
			table.insert(still, e)
		end
	end
	return still
end

return table.freeze(RaidOutcome)
