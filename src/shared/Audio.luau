--!strict
-- Thin AudioPlayer + AudioEmitter helper (current audio graph, not Sound).
-- Uses SoundService.DefaultListenerLocation so we don't double-create a listener.
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Audio = {}

local started = false
local rng = Random.new()

local function ensureListener()
	if started then
		return
	end
	started = true
	pcall(function()
		SoundService.DefaultListenerLocation = Enum.ListenerLocation.Camera
	end)
end

local function folder(): Folder
	local existing = Workspace:FindFirstChild("ZE_Audio")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "ZE_Audio"
	f.Parent = Workspace
	return f
end

function Audio.start()
	ensureListener()
end

function Audio.playAt(
	position: Vector3,
	assetId: number,
	opts: { Volume: number?, Speed: number?, Min: number?, Max: number? }?
)
	ensureListener()
	local volume = if opts then opts.Volume else nil
	local speed = if opts then opts.Speed else nil
	local minD = if opts then opts.Min else nil
	local maxD = if opts then opts.Max else nil
	local part = Instance.new("Part")
	part.Name = "ZE_Emitter"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Position = position
	part.Parent = folder()

	local emitter = Instance.new("AudioEmitter")
	emitter.DistanceAttenuationMode = Enum.DistanceAttenuationMode.InverseTapered
	emitter.DistanceAttenuationBounds = NumberRange.new(minD or 12, maxD or 220)
	emitter.Parent = part

	local player = Instance.new("AudioPlayer")
	player.Asset = "rbxassetid://" .. tostring(assetId)
	player.Volume = volume or 1
	player.PlaybackSpeed = speed or 1
	player.AutoLoad = true
	player.Parent = part

	local wire = Instance.new("Wire")
	wire.SourceInstance = player
	wire.TargetInstance = emitter
	wire.Parent = part

	player:Play()
	task.delay(6, function()
		if part.Parent then
			part:Destroy()
		end
	end)
	player.Ended:Once(function()
		if part.Parent then
			part:Destroy()
		end
	end)
end

function Audio.playOn(
	part: BasePart,
	assetId: number,
	opts: { Volume: number?, Speed: number?, Min: number?, Max: number? }?
)
	Audio.playAt(part.Position, assetId, opts)
end

function Audio.vary(base: number, spread: number): number
	return base + (rng:NextNumber() * 2 - 1) * spread
end

return Audio
