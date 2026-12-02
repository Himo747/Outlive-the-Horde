--!strict
-- Lightweight server-authoritative zombies. Straight-line chase with a rare
-- PathfindingService detour if they get stuck. Damage is applied only here.
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local RaidLayout = require(ReplicatedStorage.Shared.RaidLayout)
local RaidService = require(script.Parent.RaidService)

local ZombieService = {}

type Zombie = {
	Model: Model,
	Root: BasePart,
	Humanoid: Humanoid,
	Alive: boolean,
	LastAttack: number,
	LastPos: Vector3,
	StuckFor: number,
	WanderAt: number,
	Sleeping: boolean,
	PathBusy: boolean,
}

local pack: { Zombie } = {}
local running = false

local function originOf(): Vector3
	-- In-place raids sit at the configured offset; the standalone place is at 0.
	local folder = RaidService.getFolder()
	if folder then
		local ground = folder:FindFirstChild("Ground")
		if ground and ground:IsA("BasePart") then
			-- Ground is centred on the raid origin.
			local size = RaidLayout.Size
			local cx = (size.X0 + size.X1) / 2
			local cz = (size.Z0 + size.Z1) / 2
			return Vector3.new(ground.Position.X - cx, 0, ground.Position.Z - cz)
		end
	end
	return Vector3.zero
end

local function buildOne(parent: Instance, x: number, z: number): Zombie?
	local origin = originOf()
	local m = Instance.new("Model")
	m.Name = "Zombie"
	m:AddTag(Config.Tags.Zombie)
	m.Parent = parent

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.CFrame = CFrame.new(origin.X + Config.world(x), 3, origin.Z + Config.world(z))
	root.Color = Color3.fromRGB(70, 86, 62)
	root.Material = Enum.Material.SmoothPlastic
	root.Anchored = false
	root.CanCollide = true
	root.Parent = m

	local torso = Instance.new("Part")
	torso.Name = "Torso"
	torso.Size = Vector3.new(2, 2, 1)
	torso.Color = Color3.fromRGB(62, 74, 54)
	torso.Material = Enum.Material.SmoothPlastic
	torso.Massless = true
	torso.CanCollide = false
	torso.Parent = m
	local w1 = Instance.new("WeldConstraint")
	w1.Part0 = root
	w1.Part1 = torso
	w1.Parent = root
	torso.CFrame = root.CFrame

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(1.2, 1.2, 1.2)
	head.Color = Color3.fromRGB(90, 100, 70)
	head.Material = Enum.Material.SmoothPlastic
	head.Massless = true
	head.CanCollide = false
	head.Parent = m
	local w2 = Instance.new("WeldConstraint")
	w2.Part0 = root
	w2.Part1 = head
	w2.Parent = root
	head.CFrame = root.CFrame * CFrame.new(0, 1.5, 0)

	local hum = Instance.new("Humanoid")
	hum.DisplayName = "Zombie"
	hum.MaxHealth = 80
	hum.Health = 80
	hum.WalkSpeed = Config.Zombie.WalkSpeed
	hum.JumpPower = 0
	hum.HipHeight = 2
	hum.Parent = m
	m.PrimaryPart = root
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	-- Keep them from being flung off the map
	local att = Instance.new("Attachment")
	att.Parent = root

	local zombie: Zombie = {
		Model = m,
		Root = root,
		Humanoid = hum,
		Alive = true,
		LastAttack = 0,
		LastPos = root.Position,
		StuckFor = 0,
		WanderAt = 0,
		Sleeping = false,
		PathBusy = false,
	}
	hum.Died:Connect(function()
		zombie.Alive = false
		root.Color = Color3.fromRGB(40, 40, 38)
		hum.WalkSpeed = 0
	end)
	return zombie
end

local function nearestRaidPlayer(pos: Vector3): (Player?, number)
	local best: Player? = nil
	local bestD = math.huge
	for _, player in Players:GetPlayers() do
		if RaidService.isInRaid(player) then
			local member = RaidService.getMember(player)
			if member and member.Status == "Alive" then
				local root = player.Character
					and player.Character:FindFirstChild("HumanoidRootPart")
				if root and root:IsA("BasePart") then
					local d = (root.Position - pos).Magnitude
					if d < bestD then
						bestD = d
						best = player
					end
				end
			end
		end
	end
	return best, bestD
end

local function detour(z: Zombie, target: Vector3)
	if z.PathBusy then
		return
	end
	z.PathBusy = true
	task.spawn(function()
		local ok, path = pcall(function()
			return PathfindingService:CreatePath({
				AgentRadius = 2,
				AgentHeight = 5,
				AgentCanJump = false,
				WaypointSpacing = 8,
			})
		end)
		if ok and path then
			local computed = pcall(function()
				path:ComputeAsync(z.Root.Position, target)
			end)
			if computed and path.Status == Enum.PathStatus.Success then
				local points = path:GetWaypoints()
				if #points >= 2 then
					z.Humanoid:MoveTo(points[2].Position)
					z.PathBusy = false
					return
				end
			end
		end
		if z.Alive then
			z.Humanoid:MoveTo(target)
		end
		z.PathBusy = false
	end)
end

local function tick(dt: number)
	local now = os.clock()
	for _, z in pack do
		if not z.Alive or z.Humanoid.Health <= 0 then
			continue
		end
		local player, dist = nearestRaidPlayer(z.Root.Position)
		if not player or dist > Config.world(Config.Zombie.SleepRange) then
			z.Sleeping = true
			z.Humanoid:MoveTo(z.Root.Position)
			continue
		end
		z.Sleeping = false
		local targetRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if not (targetRoot and targetRoot:IsA("BasePart")) then
			continue
		end
		local moved = (z.Root.Position - z.LastPos).Magnitude
		if dist <= Config.world(Config.Zombie.AggroRange) then
			if dist <= Config.world(Config.Zombie.AttackRange) then
				z.Humanoid:MoveTo(z.Root.Position)
				if now - z.LastAttack >= Config.Zombie.Cooldown then
					z.LastAttack = now
					local hum = player.Character
						and player.Character:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 then
						hum:TakeDamage(Config.Zombie.Damage)
					end
				end
			else
				if moved < 0.6 then
					z.StuckFor += dt
				else
					z.StuckFor = 0
				end
				if z.StuckFor > 1.4 then
					z.StuckFor = 0
					detour(z, targetRoot.Position)
				else
					z.Humanoid:MoveTo(targetRoot.Position)
				end
			end
		else
			-- Wander when no one is in aggro, but someone is still in the raid.
			if now >= z.WanderAt then
				z.WanderAt = now + 4 + math.random() * 3
				local off = Vector3.new((math.random() - 0.5) * 24, 0, (math.random() - 0.5) * 24)
				z.Humanoid:MoveTo(z.Root.Position + off)
			end
		end
		z.LastPos = z.Root.Position
	end
end

function ZombieService.start() end

function ZombieService.armRaid()
	ZombieService.stop()
	local folder = RaidService.getFolder()
	if not folder then
		return
	end
	local packFolder = Instance.new("Folder")
	packFolder.Name = "Zombies"
	packFolder.Parent = folder
	local n = math.min(Config.Zombie.MaxActive, #RaidLayout.ZombieSpawns)
	for i = 1, n do
		local s = RaidLayout.ZombieSpawns[i]
		local z = buildOne(packFolder, s.X, s.Z)
		if z then
			table.insert(pack, z)
		end
	end
	running = true
	task.spawn(function()
		local last = os.clock()
		while running do
			task.wait(0.25)
			local now = os.clock()
			local dt = now - last
			last = now
			tick(dt)
		end
	end)
end

function ZombieService.stop()
	running = false
	for _, z in pack do
		if z.Model then
			z.Model:Destroy()
		end
	end
	pack = {}
end

return ZombieService
