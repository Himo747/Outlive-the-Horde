--!strict
-- Pure zombie AI decision (unit-tested). The service supplies distances in
-- world studs and whether the zombie has line of sight or heard a shot.
local ZombieBrain = {}

export type Input = {
	HasTarget: boolean,
	Dist: number,
	SleepRange: number,
	AggroRange: number,
	AttackRange: number,
	HasLos: boolean,
	Heard: boolean,
	Stuck: boolean,
}

export type Action = "sleep" | "wander" | "chase" | "path" | "attack"

function ZombieBrain.decide(i: Input): Action
	if not i.HasTarget or (i.Dist > i.SleepRange and not i.Heard) then
		return "sleep"
	end
	if i.HasTarget and i.Dist <= i.AttackRange then
		return "attack"
	end
	local aggro = i.Dist <= i.AggroRange or i.Heard
	if aggro then
		if (not i.HasLos) or i.Stuck then
			return "path"
		end
		return "chase"
	end
	return "wander"
end

return ZombieBrain
