--!strict
-- Grey Russian town greybox: panel houses, dachas, a shop, spread spawns, extract
-- pads, a fence so the Studio in-place raid cannot walk back into the courtyard.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local FoliagePlan = require(ReplicatedStorage.Shared.FoliagePlan)
local HouseInterior = require(ReplicatedStorage.Shared.HouseInterior)
local RaidLayout = require(ReplicatedStorage.Shared.RaidLayout)
local Util = require(ReplicatedStorage.Shared.Util)

local BuildingService = require(script.Parent.BuildingService)

local RaidMap = {}

function RaidMap.grassColor(): Color3
	local c = Config.Ground.GrassColor
	return Color3.fromRGB(c[1], c[2], c[3])
end

-- Terrain Grass gets the same tint, in case the place has terrain under the map.
function RaidMap.tintTerrain()
	pcall(function()
		workspace.Terrain:SetMaterialColor(Enum.Material.Grass, RaidMap.grassColor())
	end)
end

local C = {
	Concrete = Color3.fromRGB(118, 120, 122),
	Panel = Color3.fromRGB(142, 138, 132),
	Window = Color3.fromRGB(70, 82, 92),
	Roof = Color3.fromRGB(64, 66, 68),
	Metal = Color3.fromRGB(72, 74, 78),
	Wood = Color3.fromRGB(92, 74, 58),
	Snow = Color3.fromRGB(200, 202, 204),
	Asphalt = Color3.fromRGB(70, 72, 74),
	Extract = Color3.fromRGB(70, 140, 90),
	Grass = Color3.fromRGB(120, 122, 118),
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
		a.Density = 0.42
		a.Offset = 0.2
		a.Haze = 2.4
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
	if not Lighting:FindFirstChildOfClass("Sky") then
		local sky = Instance.new("Sky")
		sky.Name = "ZE_Sky"
		sky.StarCount = 0
		sky.SunAngularSize = 8
		sky.Parent = Lighting
	end
end

-- A one-room house with a door gap on the local +Z face and a loot crate stub inside.
local function house(
	parent: Instance,
	kind: string,
	cx: number,
	cz: number,
	sx: number,
	sz: number,
	yaw: number,
	origin: Vector3
)
	local m = Instance.new("Model")
	m.Name = kind
	m.Parent = parent
	local wallT, h, doorW, doorH =
		HouseInterior.WallT, HouseInterior.Height, HouseInterior.DoorW, HouseInterior.DoorH
	local cf = CFrame.new(origin.X + cx, 0, origin.Z + cz) * CFrame.Angles(0, yaw, 0)
	local color = if kind == "Dacha" then C.Wood else C.Panel
	local mat = if kind == "Dacha" then Enum.Material.WoodPlanks else Enum.Material.Concrete
	part(m, "Floor", Vector3.new(sx, 0.4, sz), cf * CFrame.new(0, 0.2, 0), color, mat)
	part(
		m,
		"Roof",
		Vector3.new(sx + 1, 0.6, sz + 1),
		cf * CFrame.new(0, h + 0.3, 0),
		C.Roof,
		Enum.Material.Slate
	)
	-- Left / right / back walls
	part(
		m,
		"WallL",
		Vector3.new(wallT, h, sz),
		cf * CFrame.new(-sx / 2 + wallT / 2, h / 2, 0),
		color,
		mat
	)
	part(
		m,
		"WallR",
		Vector3.new(wallT, h, sz),
		cf * CFrame.new(sx / 2 - wallT / 2, h / 2, 0),
		color,
		mat
	)
	part(
		m,
		"WallB",
		Vector3.new(sx, h, wallT),
		cf * CFrame.new(0, h / 2, -sz / 2 + wallT / 2),
		color,
		mat
	)
	-- Front wall split around a door
	local side = (sx - doorW) / 2
	if side > 0.4 then
		part(
			m,
			"WallFL",
			Vector3.new(side, h, wallT),
			cf * CFrame.new(-sx / 2 + side / 2, h / 2, sz / 2 - wallT / 2),
			color,
			mat
		)
		part(
			m,
			"WallFR",
			Vector3.new(side, h, wallT),
			cf * CFrame.new(sx / 2 - side / 2, h / 2, sz / 2 - wallT / 2),
			color,
			mat
		)
	end
	local lintel = h - doorH
	if lintel > 0.4 then
		part(
			m,
			"Lintel",
			Vector3.new(doorW, lintel, wallT),
			cf * CFrame.new(0, doorH + lintel / 2, sz / 2 - wallT / 2),
			color,
			mat
		)
	end
	-- A couple of windows on the long sides
	for _, lx in { -sx / 4, sx / 4 } do
		local w = part(
			m,
			"Window",
			Vector3.new(1.8, 1.6, 0.12),
			cf * CFrame.new(lx, 4, -sz / 2 - 0.04),
			C.Window,
			Enum.Material.Glass
		)
		w.Transparency = 0.15
		w.CanCollide = false
	end
	-- Invisible volume used for "player is inside" checks after ScaleTo.
	local bounds = HouseInterior.interior(sx, sz)
	local vol = part(
		m,
		"InteriorVolume",
		Vector3.new(bounds.X1 - bounds.X0, bounds.Y1 - bounds.Y0, bounds.Z1 - bounds.Z0),
		cf * CFrame.new(0, (bounds.Y0 + bounds.Y1) / 2, 0),
		Color3.fromRGB(0, 0, 0),
		Enum.Material.SmoothPlastic
	)
	vol.Transparency = 1
	vol.CanCollide = false
	vol.CanQuery = false
	vol.CanTouch = false

	for _, spec in HouseInterior.containers({ Kind = kind, SX = sx, SZ = sz }) do
		local crateColor = if spec.Name == "Safe"
			then Color3.fromRGB(50, 52, 56)
			elseif spec.Name == "Cabinet" then Color3.fromRGB(70, 64, 56)
			else Color3.fromRGB(80, 68, 50)
		local crateMat = if spec.Name == "Safe"
			then Enum.Material.Metal
			else Enum.Material.WoodPlanks
		local inst = part(
			m,
			spec.Name,
			Vector3.new(spec.SX, spec.SY, spec.SZ),
			cf * CFrame.new(spec.LX, spec.LY, spec.LZ),
			crateColor,
			crateMat
		)
		inst:AddTag(Config.Tags.Loot)
		inst:SetAttribute("LootKind", spec.Kind)
	end

	-- Hinged door in the +Z opening. Starts closed and blocks the doorway.
	local doorModel = Instance.new("Model")
	doorModel.Name = "Door"
	doorModel.Parent = m
	doorModel:AddTag(Config.Tags.Door)
	local hinge = part(
		doorModel,
		"DoorHinge",
		Vector3.new(0.2, doorH, 0.2),
		cf * CFrame.new(-doorW / 2, doorH / 2, sz / 2 - wallT / 2),
		color,
		mat
	)
	hinge.Transparency = 1
	hinge.CanCollide = false
	hinge.CanQuery = false
	local leaf = part(
		doorModel,
		"DoorLeaf",
		Vector3.new(doorW, doorH, 0.28),
		hinge.CFrame * CFrame.new(doorW / 2, 0, 0),
		C.Wood,
		Enum.Material.WoodPlanks
	)
	leaf:SetAttribute("ZE_Open", false)
	doorModel.PrimaryPart = leaf
end

local function dummy(parent: Instance, x: number, z: number, origin: Vector3)
	local m = Instance.new("Model")
	m.Name = "Dummy"
	m.Parent = parent
	-- R15-sized (~5.2 studs); placed after ScaleTo.
	local root = box(
		m,
		"Root",
		origin.X + x,
		3,
		origin.Z + z,
		2,
		2,
		1,
		Color3.fromRGB(160, 80, 70),
		Enum.Material.SmoothPlastic
	)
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
	root:AddTag(Config.Tags.Dummy)
	Util.billboard(root, "TARGET", Vector3.new(0, 2.6, 0))
	m.PrimaryPart = root
end

function RaidMap.origin(inPlace: boolean): Vector3
	if inPlace then
		return Vector3.new(0, 0, Config.Raid.InPlaceOffset)
	end
	return Vector3.zero
end

-- Returns the map model and foliage keep-out boxes for Luke's buildings (authored studs),
-- or nil boxes when the greybox houses were built instead.
function RaidMap.build(
	parent: Instance,
	inPlace: boolean,
	raidId: string?
): (Model, { FoliagePlan.Box }?)
	applyLighting()
	RaidMap.tintTerrain()
	local origin = RaidMap.origin(inPlace)
	local root = Instance.new("Model")
	root.Name = "Raid"
	root.Parent = parent
	local found = BuildingService.discover("raid")
	-- Hand-placed Layout.Raid buildings count as the pack even with no Assets models.
	local usePack = #found.Interiors > 0 or #found.LayoutRaid > 0
	if not usePack then
		warn("[ZE] Buildings: no '(interior)' models under Assets; using the greybox houses")
	end

	local size = RaidLayout.Size
	local w, d = size.X1 - size.X0, size.Z1 - size.Z0
	local cx, cz = origin.X + (size.X0 + size.X1) / 2, origin.Z + (size.Z0 + size.Z1) / 2
	box(root, "Ground", cx, 0, cz, w + 20, 1, d + 20, RaidMap.grassColor(), Enum.Material.Grass)
	if Config.Ground.Snow then
		box(root, "Snow", cx, 0.52, cz, w + 24, 0.08, d + 24, C.Snow, Enum.Material.Snow).CanCollide =
			false
	end
	-- Cross roads
	box(root, "RoadX", cx, 0.55, cz, w - 20, 0.2, 16, C.Asphalt, Enum.Material.Asphalt)
	box(root, "RoadZ", cx, 0.55, cz, 16, 0.2, d - 20, C.Asphalt, Enum.Material.Asphalt)

	-- Fence so in-place players cannot walk back to the lobby
	local fenceH = 28
	box(
		root,
		"FenceN",
		cx,
		fenceH / 2,
		origin.Z + size.Z0 - 2,
		w + 24,
		fenceH,
		2,
		C.Metal,
		Enum.Material.Metal
	)
	box(
		root,
		"FenceS",
		cx,
		fenceH / 2,
		origin.Z + size.Z1 + 2,
		w + 24,
		fenceH,
		2,
		C.Metal,
		Enum.Material.Metal
	)
	box(
		root,
		"FenceW",
		origin.X + size.X0 - 2,
		fenceH / 2,
		cz,
		2,
		fenceH,
		d + 24,
		C.Metal,
		Enum.Material.Metal
	)
	box(
		root,
		"FenceE",
		origin.X + size.X1 + 2,
		fenceH / 2,
		cz,
		2,
		fenceH,
		d + 24,
		C.Metal,
		Enum.Material.Metal
	)

	local houses = Instance.new("Folder")
	houses.Name = "Houses"
	houses.Parent = root
	if not usePack then
		for _, h in RaidLayout.Houses do
			house(houses, h.Kind, h.X, h.Z, h.SX, h.SZ, h.Yaw, origin)
		end
	end

	local extracts = Instance.new("Folder")
	extracts.Name = "Extracts"
	extracts.Parent = root
	for _, ex in RaidLayout.Extracts do
		local p = box(
			extracts,
			ex.Name,
			origin.X + ex.X,
			1.1,
			origin.Z + ex.Z,
			ex.SX,
			0.2,
			ex.SZ,
			C.Extract,
			Enum.Material.Neon
		)
		p:AddTag(Config.Tags.Extract)
		p:SetAttribute("ExtractName", ex.Name)
		Util.billboard(p, "EXTRACT  ·  " .. string.upper(ex.Name), Vector3.new(0, 4, 0))
	end

	local spawns = Instance.new("Folder")
	spawns.Name = "Spawns"
	spawns.Parent = root
	for i, s in RaidLayout.Spawns do
		local p = box(
			spawns,
			"Spawn" .. i,
			origin.X + s.X,
			1.2,
			origin.Z + s.Z,
			4,
			0.2,
			4,
			Color3.fromRGB(90, 92, 96),
			Enum.Material.Concrete
		)
		p.Transparency = 1
		p:AddTag(Config.Tags.RaidSpawn)
	end

	if not inPlace and not workspace:FindFirstChildWhichIsA("SpawnLocation") then
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "RaidFallbackSpawn"
		spawn.Size = Vector3.new(8, 1, 8)
		spawn.Position = Vector3.new(origin.X, 1.5, origin.Z)
		spawn.Anchored = true
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.Transparency = 1
		spawn.Parent = root
	end

	root.WorldPivot = CFrame.new(origin)
	root:ScaleTo(Config.World.Scale)

	-- Luke's buildings are full size already: placed after ScaleTo, on the grass top.
	local boxes: { FoliagePlan.Box }? = nil
	if usePack then
		local groundY = origin.Y + Config.world(0.5)
		boxes = BuildingService.placeRaid(houses, origin, raidId or "studio", groundY, found)
	end

	-- Dummies stay R15-sized (added after ScaleTo).
	dummy(root, Config.world(8), Config.world(8), origin)
	dummy(root, Config.world(-8), Config.world(12), origin)
	dummy(root, Config.world(14), Config.world(-6), origin)

	return root, boxes
end

function RaidMap.destroy(folder: Instance?)
	if folder then
		folder:Destroy()
	end
end

return RaidMap
