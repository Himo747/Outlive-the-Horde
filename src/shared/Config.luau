--!strict
-- Place IDs are filled in after the Universe and the two Places exist in Creator Hub.
local Config = {
	PlaceIds = {
		Lobby = 0, -- TODO: lobby Place ID
		Raid = 0, -- TODO: raid Place ID
	},
	Queue = {
		MaxPlayers = 20,
		CountdownSeconds = 120, -- starts only when someone on the pad presses Start
	},
}

return Config
