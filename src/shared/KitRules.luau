--!strict
-- Who gets a free weapon (pure; unit-tested). A real raid gives you exactly what you
-- brought: no gun equipped means no gun. Only the raid-place sandbox (opened directly
-- in Studio with no RaidSession) hands out a practice Makarov so the range is usable.
local KitRules = {}

function KitRules.grantsPracticeGun(sandbox: boolean, realGuns: number): boolean
	return sandbox and realGuns <= 0
end

return table.freeze(KitRules)
