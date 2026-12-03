--!strict
-- Server and client agree on which zombie part is a headshot vs a limb.
-- Multipliers: head 2x, limbs 0.75x, torso / root 1x.
local ZombieHit = {}

function ZombieHit.multiplier(partName: string): number
	if partName == "Head" or partName == "HeadHandle" or string.find(partName, "Eye", 1, true) then
		return 2
	end
	if
		string.find(partName, "Arm", 1, true)
		or string.find(partName, "Hand", 1, true)
		or string.find(partName, "Leg", 1, true)
		or string.find(partName, "Foot", 1, true)
	then
		return 0.75
	end
	return 1
end

function ZombieHit.isHead(partName: string): boolean
	return ZombieHit.multiplier(partName) >= 2
end

return ZombieHit
