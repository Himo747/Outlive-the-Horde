--!strict
-- Client-side tracers, muzzle flash, impacts, and 3D shot sounds.
-- The local shooter predicts; Fx events from the server play for everyone else.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Audio = require(script.Parent.Audio)
local Config = require(script.Parent.Config)
local Remotes = require(script.Parent.Remotes)
local Sounds = require(script.Parent.Sounds)

local CombatFX = {}

local pool: { { A0: Attachment, A1: Attachment, Beam: Beam, Part: Part } } = {}
local nextSlot = 1
local started = false

local function fxFolder(): Folder
	local existing = Workspace:FindFirstChild("ZE_FX")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "ZE_FX"
	f.Parent = Workspace
	return f
end

local function makeTracer()
	local part = Instance.new("Part")
	part.Name = "TracerHold"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(0.1, 0.1, 0.1)
	part.Parent = fxFolder()
	local a0 = Instance.new("Attachment")
	a0.Parent = part
	local a1 = Instance.new("Attachment")
	a1.Parent = part
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Width0 = 0.06
	beam.Width1 = 0.02
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.FaceCamera = true
	beam.Transparency = NumberSequence.new(0.15)
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 220, 140))
	beam.Enabled = false
	beam.Parent = part
	return { A0 = a0, A1 = a1, Beam = beam, Part = part }
end

local function tracer(from: Vector3, to: Vector3)
	if #pool == 0 then
		for _ = 1, 10 do
			table.insert(pool, makeTracer())
		end
	end
	local slot = pool[nextSlot]
	nextSlot = (nextSlot % #pool) + 1
	slot.Part.CFrame = CFrame.new((from + to) / 2)
	slot.A0.WorldPosition = from
	slot.A1.WorldPosition = to
	slot.Beam.Enabled = true
	task.delay(0.07, function()
		slot.Beam.Enabled = false
	end)
end

local function burst(
	position: Vector3,
	color: Color3,
	count: number,
	speed: NumberRange,
	life: NumberRange
)
	local attPart = Instance.new("Part")
	attPart.Anchored = true
	attPart.CanCollide = false
	attPart.CanQuery = false
	attPart.CanTouch = false
	attPart.Transparency = 1
	attPart.Size = Vector3.new(0.1, 0.1, 0.1)
	attPart.Position = position
	attPart.Parent = fxFolder()
	local att = Instance.new("Attachment")
	att.Parent = attPart
	local p = Instance.new("ParticleEmitter")
	p.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	p.Color = ColorSequence.new(color)
	p.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18),
		NumberSequenceKeypoint.new(1, 0.02),
	})
	p.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	p.Lifetime = life
	p.Speed = speed
	p.SpreadAngle = Vector2.new(40, 40)
	p.LightEmission = 0.6
	p.Enabled = false
	p.Parent = att
	p:Emit(count)
	task.delay(1.2, function()
		attPart:Destroy()
	end)
end

local function flashAt(position: Vector3)
	local light = Instance.new("Part")
	light.Name = "Muzzle"
	light.Anchored = true
	light.CanCollide = false
	light.CanQuery = false
	light.CanTouch = false
	light.Material = Enum.Material.Neon
	light.Color = Color3.fromRGB(255, 210, 120)
	light.Size = Vector3.new(0.25, 0.25, 0.25)
	light.Position = position
	light.Parent = fxFolder()
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(255, 200, 120)
	pl.Brightness = 4
	pl.Range = 8
	pl.Parent = light
	burst(
		position,
		Color3.fromRGB(255, 200, 80),
		6,
		NumberRange.new(4, 10),
		NumberRange.new(0.05, 0.12)
	)
	task.delay(0.05, function()
		light:Destroy()
	end)
end

function CombatFX.shot(payload: {
	Origin: Vector3,
	Hit: Vector3,
	Kind: string,
	DefId: string,
	Muzzle: Vector3?,
})
	local muzzle = payload.Muzzle or payload.Origin
	flashAt(muzzle)
	tracer(muzzle, payload.Hit)
	local bank = Sounds.fireBank(payload.DefId)
	Audio.playAt(muzzle, Sounds.pick(bank), {
		Volume = 1.2,
		Speed = Audio.vary(1, 0.06),
		Min = 10,
		Max = 240,
	})
	local flesh = payload.Kind == "Zombie" or payload.Kind == "Player" or payload.Kind == "Dummy"
	if flesh then
		burst(
			payload.Hit,
			Color3.fromRGB(140, 20, 20),
			10,
			NumberRange.new(2, 8),
			NumberRange.new(0.15, 0.35)
		)
		Audio.playAt(payload.Hit, Sounds.ImpactFlesh, {
			Volume = 0.9,
			Speed = Audio.vary(1, 0.08),
			Min = 8,
			Max = 80,
		})
	elseif payload.Kind == "World" or payload.Kind == "Miss" then
		burst(
			payload.Hit,
			Color3.fromRGB(220, 200, 140),
			8,
			NumberRange.new(4, 12),
			NumberRange.new(0.08, 0.2)
		)
		if payload.Kind == "World" then
			Audio.playAt(payload.Hit, Sounds.ImpactMetal, {
				Volume = 0.7,
				Speed = Audio.vary(1, 0.1),
				Min = 8,
				Max = 90,
			})
		end
	end
end

function CombatFX.dryFire(position: Vector3)
	Audio.playAt(position, Sounds.DryFire, {
		Volume = 0.8,
		Speed = Audio.vary(1, 0.05),
		Min = 6,
		Max = 40,
	})
end

function CombatFX.reload(position: Vector3, empty: boolean)
	-- Mag-out / mag-in / bolt are all verified ProSoundEffects public-domain IDs.
	if empty then
		Audio.playAt(
			position,
			Sounds.ReloadMagOut,
			{ Volume = 1, Speed = Audio.vary(1, 0.03), Min = 6, Max = 60 }
		)
		task.delay(0.45, function()
			Audio.playAt(
				position,
				Sounds.ReloadMagIn,
				{ Volume = 1, Speed = Audio.vary(1, 0.03), Min = 6, Max = 60 }
			)
		end)
		task.delay(1.0, function()
			Audio.playAt(
				position,
				Sounds.ReloadBolt,
				{ Volume = 0.9, Speed = Audio.vary(1, 0.04), Min = 6, Max = 50 }
			)
		end)
	else
		Audio.playAt(
			position,
			Sounds.Reload,
			{ Volume = 1, Speed = Audio.vary(1, 0.04), Min = 6, Max = 60 }
		)
		task.delay(0.55, function()
			Audio.playAt(
				position,
				Sounds.ReloadMagIn,
				{ Volume = 0.95, Speed = Audio.vary(1, 0.03), Min = 6, Max = 60 }
			)
		end)
	end
end

function CombatFX.zombie(position: Vector3)
	Audio.playAt(position, Sounds.pick(Sounds.Zombie), {
		Volume = 0.85,
		Speed = Audio.vary(0.95, 0.1),
		Min = 8,
		Max = 90,
	})
end

function CombatFX.start()
	if started then
		return
	end
	started = true
	Audio.start()
	local localPlayer = Players.LocalPlayer
	local function hookZombie(inst: Instance)
		if not inst:IsA("Model") then
			return
		end
		inst:GetAttributeChangedSignal("ZE_Groan"):Connect(function()
			local root = inst:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				CombatFX.zombie(root.Position)
			end
		end)
	end
	for _, inst in game:GetService("CollectionService"):GetTagged(Config.Tags.Zombie) do
		hookZombie(inst)
	end
	game:GetService("CollectionService")
		:GetInstanceAddedSignal(Config.Tags.Zombie)
		:Connect(hookZombie)
	Remotes.get(Config.Remotes.Combat).OnClientEvent:Connect(function(kind: unknown, payload: any)
		if kind == "Fx" and type(payload) == "table" then
			if payload.UserId == localPlayer.UserId then
				return
			end
			local ox, oy, oz = payload.OX, payload.OY, payload.OZ
			local hx, hy, hz = payload.HX, payload.HY, payload.HZ
			if
				type(ox) == "number"
				and type(oy) == "number"
				and type(oz) == "number"
				and type(hx) == "number"
				and type(hy) == "number"
				and type(hz) == "number"
			then
				CombatFX.shot({
					Origin = Vector3.new(ox, oy, oz),
					Hit = Vector3.new(hx, hy, hz),
					Kind = if type(payload.Kind) == "string" then payload.Kind else "Miss",
					DefId = if type(payload.DefId) == "string" then payload.DefId else "Makarov",
				})
			end
		elseif kind == "ReloadFx" and type(payload) == "table" then
			if payload.UserId == localPlayer.UserId then
				return
			end
			local ox, oy, oz = payload.OX, payload.OY, payload.OZ
			if type(ox) == "number" and type(oy) == "number" and type(oz) == "number" then
				CombatFX.reload(Vector3.new(ox, oy, oz), payload.Empty == true)
			end
		end
	end)
end

return CombatFX
