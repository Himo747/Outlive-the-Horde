--!strict
-- Grey Russian courtyard lobby: panel-block shells, a kiosk, stash cage, gear bench,
-- queue pad, overcast lighting. Built at runtime (same idea as the gas-station map).
local Lighting = game:GetService("Lighting")
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local Util = require(game:GetService("ReplicatedStorage").Shared.Util)
local BuildingService = require(script.Parent.RaidModules.BuildingService)

local MapBuilder = {}

local C = {
	Concrete = Color3.fromRGB(118, 120, 122),
	Panel = Color3.fromRGB(142, 138, 132),
	PanelDark = Color3.fromRGB(110, 108, 104),
	Window = Color3.fromRGB(70, 82, 92),
	Roof = Color3.fromRGB(64, 66, 68),
	Metal = Color3.fromRGB(72, 74, 78),
	Wood = Color3.fromRGB(92, 74, 58),
	Yellow = Color3.fromRGB(186, 164, 64),
	Snow = Color3.fromRGB(200, 202, 204),
}

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	mat: Enum.Material
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanTouch = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function box(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	color: Color3,
	mat: Enum.Material
): Part
	return part(parent, name, Vector3.new(sx, sy, sz), CFrame.new(x, y, z), color, mat)
end

-- A five-storey khrushchyovka shell (no interior). Windows are darker insets on the long faces.
local function panelBlock(
	parent: Instance,
	name: string,
	cx: number,
	cz: number,
	sx: number,
	sz: number,
	yaw: number
)
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	-- Five storeys at ~8 authored studs each; after World.Scale that is ~12 per floor.
	local h = 40
	local cf = CFrame.new(cx, h / 2, cz) * CFrame.Angles(0, yaw, 0)
	part(m, "Body", Vector3.new(sx, h, sz), cf, C.Panel, Enum.Material.Concrete)
	part(
		m,
		"Roof",
		Vector3.new(sx + 0.6, 1, sz + 0.6),
		cf * CFrame.new(0, h / 2 + 0.5, 0),
		C.Roof,
		Enum.Material.Slate
	)
	-- rows of windows on the long facade (+/- Z in local space)
	local floors, cols = 5, math.max(4, math.floor(sx / 6))
	for face = -1, 1, 2 do
		for floor = 1, floors do
			for col = 1, cols do
				local lx = -sx / 2 + (col - 0.5) * (sx / cols)
				local ly = -h / 2 + 2.2 + (floor - 1) * 3.2
				local lz = face * (sz / 2 + 0.06)
				local w = part(
					m,
					"Window",
					Vector3.new(1.8, 1.8, 0.12),
					cf * CFrame.new(lx, ly, lz),
					C.Window,
					Enum.Material.Glass
				)
				w.Transparency = 0.15
				w.CanCollide = false
			end
		end
	end
	return m
end

local function mannequin(
	parent: Instance,
	name: string,
	x: number,
	z: number,
	facing: Vector3
): BasePart
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	-- Torso + head, about 5.2 studs tall (classic R15).
	local root =
		box(m, "Root", x, 3, z, 2, 2, 1, Color3.fromRGB(50, 54, 58), Enum.Material.SmoothPlastic)
	root.CFrame = CFrame.lookAt(root.Position, root.Position + facing)
	local hip =
		box(m, "Hip", 0, 0, 0, 1.6, 1, 0.9, Color3.fromRGB(45, 48, 52), Enum.Material.SmoothPlastic)
	hip.CFrame = root.CFrame * CFrame.new(0, -1.4, 0)
	local head = box(
		m,
		"Head",
		0,
		0,
		0,
		1.2,
		1.2,
		1.2,
		Color3.fromRGB(180, 160, 140),
		Enum.Material.SmoothPlastic
	)
	head.CFrame = root.CFrame * CFrame.new(0, 1.55, 0)
	m.PrimaryPart = root
	return root
end

local function applyLighting()
	Lighting.ClockTime = 14
	Lighting.Brightness = 1.5
	Lighting.ExposureCompensation = -0.25
	Lighting.Ambient = Color3.fromRGB(70, 72, 78)
	Lighting.OutdoorAmbient = Color3.fromRGB(90, 94, 100)
	Lighting.GeographicLatitude = 56
	pcall(function()
		(Lighting :: any).LightingStyle = Enum.LightingStyle.Soft
	end)
	if not Lighting:FindFirstChildOfClass("Atmosphere") then
		local a = Instance.new("Atmosphere")
		a.Name = "ZE_Atmosphere"
		a.Density = 0.4
		a.Offset = 0.2
		a.Haze = 2.2
		a.Glare = 0
		a.Color = Color3.fromRGB(175, 180, 188)
		a.Decay = Color3.fromRGB(130, 135, 145)
		a.Parent = Lighting
	end
	if not Lighting:FindFirstChildOfClass("ColorCorrectionEffect") then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "ZE_ColorCorrection"
		cc.Saturation = -0.22
		cc.Contrast = 0.08
		cc.Brightness = -0.02
		cc.TintColor = Color3.fromRGB(235, 240, 245)
		cc.Parent = Lighting
	end
	if not Lighting:FindFirstChildOfClass("BloomEffect") then
		local bloom = Instance.new("BloomEffect")
		bloom.Name = "ZE_Bloom"
		bloom.Intensity = 0.15
		bloom.Size = 20
		bloom.Threshold = 1.1
		bloom.Parent = Lighting
	end
	if not Lighting:FindFirstChildOfClass("Sky") then
		local sky = Instance.new("Sky")
		sky.Name = "ZE_Sky"
		sky.StarCount = 0
		sky.SunAngularSize = 8
		sky.Parent = Lighting
	end
end

function MapBuilder.build(parent: Instance)
	applyLighting()
	local root = Instance.new("Model")
	root.Name = "Lobby"
	root.Parent = parent

	-- Lot: grey concrete courtyard (Config.Ground.LobbyGrass paints it grass instead)
	local grass = Config.Ground.GrassColor
	local lot = if Config.Ground.LobbyGrass
		then box(
			root,
			"Lot",
			0,
			0.5,
			0,
			180,
			1,
			180,
			Color3.fromRGB(grass[1], grass[2], grass[3]),
			Enum.Material.Grass
		)
		else box(root, "Lot", 0, 0.5, 0, 180, 1, 180, C.Concrete, Enum.Material.Concrete)
	if Config.Ground.Snow then
		box(root, "SnowEdge", 0, 0.52, 0, 200, 0.1, 200, C.Snow, Enum.Material.Snow).CanCollide =
			false
	end

	-- Luke's three lobby buildings replace the generated panel blocks. Any that are
	-- missing fall back to the old block(s) on that side, with a warning.
	local found = BuildingService.discover("lobby")
	local blocks = Instance.new("Folder")
	blocks.Name = "Blocks"
	blocks.Parent = root
	-- Buildings Luke placed in Workspace.Layout.Lobby count as present (matched by name).
	if not found.Lobby[3] and not found.LayoutLobby[3] then
		warn(
			"[ZE] Buildings: 'Lobby Building 3' not found; using the generated north + west blocks"
		)
		panelBlock(blocks, "NorthBlock", 0, -62, 90, 18, 0)
		panelBlock(blocks, "WestBlock", -70, 0, 70, 16, math.pi / 2)
	end
	if not found.Lobby[1] and not found.LayoutLobby[1] then
		warn("[ZE] Buildings: 'Lobby Building 1' not found; using the generated east block")
		panelBlock(blocks, "EastBlock", 72, 8, 60, 16, math.pi / 2)
	end
	if not found.Lobby[2] and not found.LayoutLobby[2] then
		warn("[ZE] Buildings: 'Lobby Building 2' not found; using the generated south block")
		panelBlock(blocks, "SouthBlock", 10, 70, 70, 16, 0)
	end

	-- Station spots below are mirrored by LayoutGuides.LobbyStations (the Studio placement
	-- guides). Move one here and move it there too, then run tools/gen-guides.
	-- Stash cage
	local stash = box(root, "StashCage", -22, 2, -6, 8, 4, 6, C.Metal, Enum.Material.DiamondPlate)
	stash:AddTag(Config.Tags.Stash)
	Util.billboard(stash, "STASH", Vector3.new(0, 3.2, 0))
	Util.prompt(stash, "Stash", "Open", 0, Config.world(Config.InteractDistance))

	-- Vendor kiosk
	local _kiosk =
		box(root, "Kiosk", 22, 2.5, -8, 8, 5, 6, Color3.fromRGB(86, 70, 54), Enum.Material.Wood)
	box(root, "KioskRoof", 22, 5.4, -8, 9, 0.4, 7, C.Roof, Enum.Material.Metal)
	-- Gear-up bench
	local bench =
		box(root, "GearBench", -22, 1.6, 16, 8, 2.2, 3.2, C.Wood, Enum.Material.WoodPlanks)
	bench:AddTag(Config.Tags.Bench)
	Util.billboard(bench, "GEAR UP", Vector3.new(0, 2.4, 0))
	Util.prompt(bench, "Gear bench", "Prepare loadout", 0, Config.world(Config.InteractDistance))

	-- Queue pad + bus-gate frame
	local pad =
		box(root, "QueuePad", 24, 1.05, 28, 18, 0.12, 18, C.Yellow, Enum.Material.SmoothPlastic)
	pad:AddTag(Config.Tags.QueuePad)
	Util.billboard(pad, "RAID QUEUE", Vector3.new(0, 4, 0))
	Util.prompt(
		pad,
		"Queue pad",
		"Start raid countdown",
		0.4,
		Config.world(Config.InteractDistance + 4)
	)
	box(root, "GatePostL", 16, 4, 37, 0.8, 8, 0.8, C.Metal, Enum.Material.Metal)
	box(root, "GatePostR", 32, 4, 37, 0.8, 8, 0.8, C.Metal, Enum.Material.Metal)
	box(root, "GateBeam", 24, 8.2, 37, 17, 0.6, 0.6, C.Metal, Enum.Material.Metal)

	-- Spawn
	local spawnPart =
		box(root, "Spawn", 0, 1.1, 6, 8, 0.2, 8, Color3.fromRGB(90, 92, 96), Enum.Material.Concrete)
	spawnPart:AddTag(Config.Tags.Spawn)
	spawnPart.Transparency = 1
	if not workspace:FindFirstChildWhichIsA("SpawnLocation") then
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "LobbySpawn"
		spawn.Size = Vector3.new(8, 1, 8)
		spawn.Position = Vector3.new(0, 1.5, 6)
		spawn.Anchored = true
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.Transparency = 1
		spawn.Parent = root
	end

	-- A rusted playground frame for flavour
	box(
		root,
		"Bar",
		0,
		3,
		40,
		10,
		0.3,
		0.3,
		Color3.fromRGB(110, 70, 50),
		Enum.Material.CorrodedMetal
	)
	box(
		root,
		"PoleL",
		-5,
		2,
		40,
		0.3,
		4,
		0.3,
		Color3.fromRGB(110, 70, 50),
		Enum.Material.CorrodedMetal
	)
	box(
		root,
		"PoleR",
		5,
		2,
		40,
		0.3,
		4,
		0.3,
		Color3.fromRGB(110, 70, 50),
		Enum.Material.CorrodedMetal
	)

	root.WorldPivot = CFrame.new()
	root:ScaleTo(Config.World.Scale)

	-- Full-size pack buildings go in after ScaleTo, on the lot top, framing the courtyard.
	local placed, area = BuildingService.placeLobby(blocks, Config.world(1), found)
	local margin = Config.Buildings.LobbyLotMargin
	local x0, x1 = area.X0 - margin, area.X1 + margin
	local z0, z1 = area.Z0 - margin, area.Z1 + margin
	local complete = placed[1] == true and placed[2] == true and placed[3] == true
	if not complete then
		-- Some generated blocks remain at their old spots: never shrink below the old lot.
		local half = Config.world(90)
		x0, x1 = math.min(x0, -half), math.max(x1, half)
		z0, z1 = math.min(z0, -half), math.max(z1, half)
	end
	lot.Size = Vector3.new(x1 - x0, lot.Size.Y, z1 - z0)
	lot.CFrame = CFrame.new((x0 + x1) / 2, lot.Position.Y, (z0 + z1) / 2)
	print(
		("[ZE] Lobby lot %.0f x %.0f studs (courtyard keep-out plus buildings plus %d margin)"):format(
			x1 - x0,
			z1 - z0,
			margin
		)
	)
	if complete then
		-- The lot is smaller than the old field, so wall its edge: nobody walks off into the void.
		local top = lot.Position.Y + lot.Size.Y / 2
		local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
		local walls: { { Name: string, X: number, Z: number, SX: number, SZ: number } } = {
			{ Name = "LotWallW", X = x0 - 1, Z = cz, SX = 2, SZ = z1 - z0 + 4 },
			{ Name = "LotWallE", X = x1 + 1, Z = cz, SX = 2, SZ = z1 - z0 + 4 },
			{ Name = "LotWallN", X = cx, Z = z0 - 1, SX = x1 - x0 + 4, SZ = 2 },
			{ Name = "LotWallS", X = cx, Z = z1 + 1, SX = x1 - x0 + 4, SZ = 2 },
		}
		for _, w in walls do
			local wall = Instance.new("Part")
			wall.Name = w.Name
			wall.Anchored = true
			wall.CanQuery = false
			wall.CanTouch = false
			wall.Transparency = 1
			wall.Size = Vector3.new(w.SX, 80, w.SZ)
			wall.Position = Vector3.new(w.X, top + 40, w.Z)
			wall.Parent = root
		end
	end

	-- NPCs are R15-sized and added after ScaleTo so they stay ~5.2 studs tall.
	local vendor =
		mannequin(root, "Vendor", Config.world(22), Config.world(-5), Vector3.new(0, 0, 1))
	vendor:AddTag(Config.Tags.Shop)
	Util.billboard(vendor, "VENDOR", Vector3.new(0, 2.4, 0))
	Util.prompt(vendor, "Vendor", "Trade", 0, Config.world(Config.InteractDistance))
	local qm =
		mannequin(root, "Quartermaster", Config.world(0), Config.world(-22), Vector3.new(0, 0, 1))
	qm:AddTag(Config.Tags.QuestGiver)
	Util.billboard(qm, "QUARTERMASTER", Vector3.new(0, 2.4, 0))
	Util.prompt(qm, "Quartermaster", "Talk", 0, Config.world(Config.InteractDistance))
end

return MapBuilder
