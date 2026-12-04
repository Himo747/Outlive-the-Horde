--!strict
-- Tunables. Place IDs stay 0 until the Universe exists; Studio then uses the in-place raid fallback.
local Config = {
	-- Greybox was authored too small for an R15 (~5–5.5 studs). World.Scale is applied
	-- by the map builders (Model:ScaleTo). Lua distances use Config.world().
	-- Doors become ~7.5 tall, house storeys ~12, after also raising panel-block floors.
	World = {
		Scale = 1.5,
		AvatarMinHeight = 5,
		AvatarMaxHeight = 6.5, -- classic ~5, more humanoid ~6–6.5 (Avatar Settings docs)
		AvatarTargetHeight = 5.5,
	},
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
		MaxDistance = 6, -- authored studs; short enough that walls matter
		CorpseSeconds = 90,
	},
	Door = {
		SwingSeconds = 0.45,
		BashDelay = 2.4,
		PromptDistance = 8,
		OpenAngle = 95,
	},
	Zombie = {
		MaxActive = 16,
		AggroRange = 70,
		AttackRange = 5,
		Damage = 18,
		Cooldown = 1.4,
		WalkSpeed = 12,
		SleepRange = 140,
		HearRange = 90, -- authored studs; shots wake zombies in this radius
		HearMemory = 6,
	},
	Sprint = {
		WalkSpeed = 16,
		Speed = 24,
		HeavySpeed = 20, -- backpack with 4+ carry items
		Max = 100,
		Drain = 22,
		Regen = 18,
		RegenDelay = 0.7,
		Restart = 20,
		Fov = 80,
	},
	Weapons = {
		SwapSeconds = 0.5, -- holster + draw; no firing or reloading until it ends
		WheelCooldown = 0.12,
	},
	Corpse = {
		SearchDistance = 9, -- authored studs; server check when searching a corpse
		SearchSeconds = 0.5,
	},
	-- Foliage pack: clones of Models under ReplicatedStorage/ServerStorage.Assets.Foliage.
	-- Authored studs (run through Config.world() at placement). Empty pack = no trees.
	Foliage = {
		PlaceInLobby = false, -- trees and bushes are raid-only
		MaxTrees = 72,
		MaxBushes = 48,
		LobbyMaxTrees = 12,
		LobbyMaxBushes = 10,
		TreeSpacing = 22,
		BushSpacing = 10,
		-- Size variety when the pack only has 1–2 tree models. Mid-biased random
		-- in this range; a model may override with ZE_ScaleMin / ZE_ScaleMax.
		ScaleMin = 0.6,
		ScaleMax = 1.8,
		TiltMax = 3, -- degrees of random lean off vertical
		ScaleMinAttribute = "ZE_ScaleMin",
		ScaleMaxAttribute = "ZE_ScaleMax",
		BushScaleMin = 0.75,
		BushScaleMax = 1.2,
		ExcludeRoad = 8, -- added to the 8-stud half-width of the cross roads
		ExcludeBuilding = 6,
		ExcludeExtract = 14,
		ExcludeSpawn = 12,
		ExcludeLobbyPad = 6, -- stash, bench, kiosk, queue pad, spawn
		GroundRayHeight = 50,
		GroundRayDepth = 80,
		-- CollisionFidelity cannot be changed at runtime (TriangleMeshPart docs),
		-- so pack meshes are made non-collidable and each tree gets a solid barrier.
		TrunkFraction = 0.12, -- radius = max(bboxX, bboxZ) * this, after ScaleTo
		TrunkRadiusMin = 1.0,
		TrunkRadiusMax = 8, -- big canopy trees need a wide enough trunk barrier
		TrunkHeightMin = 12,
		TrunkHeightMax = 40, -- collider top is ground + min(bbox height, this)
		TrunkSink = 2, -- studs the collider extends below the ground hit
		TreeMinHeight = 8, -- world-stud bbox height: taller than this is always a tree, even in Bushes
		TrunkAttribute = "ZE_TrunkRadius", -- studs at the pack model's scale 1; multiplied by ScaleTo
		TrunkOffsetXAttribute = "ZE_TrunkOffsetX", -- pack-local X, scale 1; multiplied by ScaleTo
		TrunkOffsetZAttribute = "ZE_TrunkOffsetZ", -- pack-local Z, scale 1; multiplied by ScaleTo
		TrunkProbeHeights = { 1, 3, 5 }, -- optional: enlarge radius only, never shrink or move
		TrunkProbeDirections = 8,
		TrunkProbeReach = 24,
		TrunkProbeMinHits = 3,
		DebugColliders = false, -- true: TrunkCollider Transparency 0.5 + a per-tree print
	},
	-- Luke's building models, found by name under ReplicatedStorage/ServerStorage.Assets
	-- (any subfolder except Foliage). World studs; his models are not run through World.Scale.
	Buildings = {
		-- Buildings you drag into Workspace.Layout.Raid are used in place. true: the server also
		-- auto-places the "(interior)" models you did not place, around yours. false: only yours.
		RaidAutoFill = true,
		RaidMax = 18, -- total raid buildings (yours included); every distinct "(interior)" model gets a spot first
		AllowRepeats = true, -- fill leftover road frontage with repeats (different yaw/side)
		Setback = 5, -- road edge to building front
		Gap = 6, -- min clear gap between two buildings
		IntersectionClear = 8, -- keep the crossroads open
		Step = 4,
		FenceInset = 10, -- keep off the perimeter fence
		ExtractMargin = 14,
		SpawnRadius = 14, -- player spawns stay outside buildings
		ZombieSpawnRadius = 8,
		LobbyGap = 6, -- between two lobby buildings
		-- World-stud box around the stash, kiosk, bench, queue pad, spawn and quartermaster.
		-- The lobby buildings start LobbyStationGap studs outside it, so they frame the courtyard.
		LobbyStations = { X0 = -40, X1 = 50, Z0 = -35, Z1 = 62 },
		LobbyStationGap = 20,
		LobbyLotMargin = 14, -- lot edge beyond the outside of the buildings
		-- Doorway detection (ray probe on a copy of each model, in the model's own studs).
		ProbeStep = 0.75, -- spacing of the horizontal rays along each facade
		DoorRowA = 4.5, -- probe heights above the model's lowest part
		DoorRowB = 6,
		DoorMinW = 2.5,
		DoorMaxW = 8,
		DoorMinH = 5.5,
		DoorMaxH = 11,
		DoorsMax = 8, -- at most this many cut-in doors per model
		DoorDepth = 1.2, -- how much deeper than the wall a gap must be
		SillMax = 3.5, -- door threshold may be this far above the lowest part
		FoundationMax = 3, -- a buried foundation up to this deep is sunk into the ground
		DoorOutsideSlack = 4, -- an existing door this close to a gap counts as that doorway
		GroundSamples = 5, -- NxN downward rays under each footprint
		FillTerrain = true, -- raise uneven Terrain under a building to the highest ground point
		-- Interior scan (runtime raycasts against the placed clone).
		ScanStep = 3, -- grid spacing in studs
		MinClearance = 6.5, -- floor-to-ceiling, so table tops don't count as floor
		DoorClear = 7, -- no crate this close to a doorway or a door-named part
		MaxFloors = 4,
		AreaPerCrate = 120, -- square studs of interior floor per crate
		CratesMin = 1,
		CratesMax = 8,
		CrateSpacing = 5,
		CrateKinds = { Crate = 50, Cabinet = 25, WeaponBox = 15, Safe = 10 },
	},
	-- Ground look. Parts use Grass material with this colour; terrain Grass is tinted too.
	Ground = {
		GrassColor = { 38, 58, 30 }, -- dark green; RGB 0-255
		LobbyGrass = false, -- true paints the lobby lot grass too; false keeps the grey courtyard
		Snow = false, -- the old white dusting layer on top of the ground
	},
	-- Lobby music: official APM Music tracks, IsPublicDomain=true, verified 2026-12-02.
	Audio = {
		LobbyMusic = 1840163823, -- The Haunted Piano (APMOfficial, 80s)
		LobbyMusicFallbacks = { 9039374338, 9042437001 }, -- Dark Piano; Reflection (sombre solo piano)
		LobbyMusicVolume = 0.3,
		LobbyMusicFade = 1.6,
	},
	Stance = {
		CrouchSpeed = 8,
		ProneSpeed = 3.5,
		CrouchCameraY = -1.15,
		ProneCameraY = -2.35,
		CrouchHipMul = 0.55,
		ProneHipMul = 0.22,
		CrouchSpreadMul = 0.7,
		ProneSpreadMul = 0.45,
		StandClearance = 5.5,
		CrouchClearance = 3.2,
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
		Combat = "ZE_Combat", -- M3: fire requests / hit confirmations / Fx
		RaidInv = "ZE_RaidInv", -- in-raid inventory: Open | Move | Slot | Drop | Use | UseSlot | Take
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
		Door = "ZE_Door",
	},
	InteractDistance = 10, -- authored studs; use Config.world() at runtime
}

function Config.world(n: number): number
	return n * Config.World.Scale
end

return Config
