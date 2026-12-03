--!strict
-- Pure decisions for sending a player back to the lobby after a raid (unit-tested).
-- Dead players always get a fresh character (no pivoting a half-loaded respawn);
-- living ones are placed on the lobby spawn; a published raid server teleports.
local LobbyReturn = {}

export type Input = {
	InPlace: boolean, -- raid map lives in the lobby place (Studio / single-server mode)
	Studio: boolean,
	LobbyPlaceKnown: boolean, -- Config.PlaceIds.Lobby ~= 0
	Dead: boolean,
}

export type Plan = "Respawn" | "Place" | "Teleport"

function LobbyReturn.plan(i: Input): Plan
	if not i.InPlace and i.LobbyPlaceKnown and not i.Studio then
		return "Teleport"
	end
	return if i.Dead then "Respawn" else "Place"
end

-- Height the HumanoidRootPart must sit at so the feet rest on ground at groundY.
function LobbyReturn.rootHeight(groundY: number, hipHeight: number, rootHeight: number): number
	return groundY + hipHeight + rootHeight / 2
end

return table.freeze(LobbyReturn)
