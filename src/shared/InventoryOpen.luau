--!strict
-- Pure toggle routing for the inventory key (Tab primary, I/G backups).
-- Lobby opens stash/gear; raid opens the in-raid pack panel.
export type Request = {
	Typing: boolean,
	InRaid: boolean,
	RaidOpen: boolean,
	LobbyOpen: boolean,
}

export type Result = "ignore" | "raid-show" | "raid-hide" | "lobby-show" | "lobby-hide"

local InventoryOpen = {}

function InventoryOpen.decide(req: Request): Result
	if req.Typing then
		return "ignore"
	end
	if req.InRaid then
		return if req.RaidOpen then "raid-hide" else "raid-show"
	end
	return if req.LobbyOpen then "lobby-hide" else "lobby-show"
end

function InventoryOpen.isInventoryKey(name: string): boolean
	return name == "Tab" or name == "I" or name == "G"
end

return InventoryOpen
