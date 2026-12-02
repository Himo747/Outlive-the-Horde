--!strict
-- Tunables. Place IDs stay 0 until the Universe exists; Studio then uses the in-place raid fallback.
local Config = {
	PlaceIds = {
		Lobby = 0, -- TODO: lobby Place ID (Creator Hub)
		Raid = 0, -- TODO: raid Place ID
	},
	Queue = {
		MaxPlayers = 20,
		CountdownSeconds = 120, -- starts only when someone on the pad presses Start
		StudioCountdownSeconds = 8, -- Play Solo should not wait two minutes
	},
	Raid = {
		DurationSeconds = 30 * 60,
		ExtractHoldSeconds = 8,
		MaxPlayers = 20,
		FriendlyFire = false, -- squadmates
		InPlaceOffset = 2800, -- studs; Studio fallback keeps the lobby courtyard
	},
	Party = {
		MaxSize = 4,
	},
	Insurance = {
		-- Paid in the lobby. Insured items return after the raid if nobody looted them off your body.
		ReturnDelaySeconds = 0, -- immediate on raid commit for v1
	},
	Combat = {
		MaxRewind = 0.3, -- lag compensation window (seconds)
		MaxOriginDelta = 8, -- studs; fire origin must be near the shooter's head
		DefaultRange = 400,
	},
	Loot = {
		SearchHold = 0.6,
	},
	Zombie = {
		MaxActive = 16,
		AggroRange = 70,
		AttackRange = 5,
		Damage = 18,
		Cooldown = 1.4,
		WalkSpeed = 12,
		SleepRange = 140,
	},
	Shop = {},
	Save = {
		StoreName = "ZE_ProfileV1",
		RaidStoreName = "ZE_RaidSessionV1",
		AutosaveSeconds = 60,
		LockTimeoutSeconds = 300,
	},
	Remotes = {
		Notify = "ZE_Notify",
		Profile = "ZE_Profile", -- server -> client snapshot
		Stash = "ZE_Stash", -- client -> server: Move | Stack
		Shop = "ZE_Shop", -- client -> server: Buy | Sell
		Loadout = "ZE_Loadout", -- client -> server: Equip | Unequip | Confirm | Insure
		Quest = "ZE_Quest", -- client -> server: Talk
		Party = "ZE_Party", -- client -> server: Invite | Accept | Decline | Leave
		Queue = "ZE_Queue", -- client -> server: Start | and server -> client state
		Raid = "ZE_Raid", -- server -> client: raid HUD (timer, extract, outcome)
		Loot = "ZE_Loot", -- client -> server: Take | Close ; server -> client Open/State
		Open = "ZE_Open", -- server -> client: which station UI to open
		Combat = "ZE_Combat", -- M3: fire requests / hit confirmations
	},
	Tags = {
		Stash = "ZE_Stash",
		Shop = "ZE_Shop",
		QuestGiver = "ZE_QuestGiver",
		Bench = "ZE_Bench",
		QueuePad = "ZE_QueuePad",
		Spawn = "ZE_Spawn",
		Extract = "ZE_Extract",
		Loot = "ZE_Loot",
		RaidSpawn = "ZE_RaidSpawn",
		Dummy = "ZE_Dummy",
		BodyBag = "ZE_BodyBag",
		Zombie = "ZE_Zombie",
	},
	InteractDistance = 10,
}

return Config
