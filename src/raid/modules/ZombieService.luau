--!strict
-- Server-authoritative zombies. Parented outside the scaled raid model so
-- Humanoids aren't given a 1.5x scale. Chase with Humanoid:Move; path when
-- there is no line of sight or they get stuck. Shots wake nearby pack members.
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local RaidLayout = require(ReplicatedStorage.Shared.RaidLayout)
local ZombieBrain = require(ReplicatedStorage.Shared.ZombieBrain)
local ZombieLook = require(ReplicatedStorage.Shared.ZombieLook)
local DoorService = require(script.Parent.DoorService)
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
	HeardUntil: number,
	HeardPos: Vector3?,
	Waypoints: { Vector3 },
	WayI: number,
	RepathAt: number,
	GroanAt: number,
	State: string,
	DesiredMove: Vector3,
	Joints: ZombieLook.Joints,
	AnimT: number,
	DiedAt: number,
}

local pack: { Zombie } = {}
local running = false
local printedChase = false

local function runtimeFolder(): Folder
	local existing = Workspace:FindFirstChild("ZE_Runtime")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "ZE_Runtime"
	f.Parent = Workspace
	return f
end

local function originOf(): Vector3
	local folder = RaidService.getFolder()
	if folder then
		return folder:GetPivot().Position
	end
	return Vector3.zero
end

local function setState(z: Zombie, state: string)
	if z.State ~= state then
		z.State = state
		z.Model:SetAttribute("ZE_AI", state)
		if state == "chase" or state == "path" then
			if not printedChase then
				printedChase = true
				print("[ZE] zombie AI:", state, "at", z.Root.Position)
			end
		end
	end
end

local function buildOne(parent: Instance, x: number, z: number): Zombie?
	local origin = originOf()
	local start = Vector3.new(origin.X + Config.world(x), origin.Y + 40, origin.Z + Config.world(z))
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local hit = Workspace:Raycast(start, Vector3.new(0, -80, 0), params)
	local y = if hit then hit.Position.Y + 3 else origin.Y + 3
	local at = CFrame.new(start.X, y, start.Z)
	local variant = ZombieLook.pick()
	local scale = 0.95 + math.random() * 0.15
	local m, hum, root, joints = ZombieLook.build(parent, at, variant, scale)
	m:AddTag(Config.Tags.Zombie)
	hum.WalkSpeed = Config.Zombie.WalkSpeed
	hum.DisplayName = "Zombie"
	task.defer(function()
		if root.Parent then
			pcall(function()
				root:SetNetworkOwner(nil)
			end)
		end
	end)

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
		HeardUntil = 0,
		HeardPos = nil,
		Waypoints = {},
		WayI = 1,
		RepathAt = 0,
		GroanAt = 0,
		State = "idle",
		DesiredMove = Vector3.zero,
		Joints = joints,
		AnimT = math.random() * 10,
		DiedAt = 0,
	}
	m:SetAttribute("ZE_AI", "idle")
	m:SetAttribute("ZE_Variant", variant.Name)
	hum.Died:Connect(function()
		zombie.Alive = false
		zombie.DiedAt = os.clock()
		hum:Move(Vector3.zero)
		setState(zombie, "dead")
		-- Searchable corpse first (before anything that could throw): a dedicated invisible
		-- anchored point that is not part of the tumbling ragdoll, so the prompt can never be
		-- hidden by the corpse's own parts, destroyed with a joint, or fall through the floor.
		local point = Instance.new("Part")
		point.Name = "SearchPoint"
		point.Size = Vector3.new(2, 2, 2)
		point.Transparency = 1
		point.Anchored = true
		point.CanCollide = false
		point.CanQuery = false
		point.CanTouch = false
		point.CFrame = CFrame.new(root.Position)
		point:SetAttribute("LootKind", "Zombie")
		point.Parent = m
		point:AddTag(Config.Tags.Loot)
		print(("[ZE] zombie corpse searchable at %s"):format(tostring(point.Position)))
		local ok, err = pcall(function()
			ZombieLook.ragdoll(m, joints)
			return true
		end)
		if not ok then
			warn("[ZE] ragdoll failed:", err)
		end
		-- Re-centre on the torso once the body has settled.
		task.delay(1.5, function()
			local torso = m:FindFirstChild("UpperTorso") or m:FindFirstChild("Torso")
			if point.Parent and torso and torso:IsA("BasePart") then
				point.CFrame = CFrame.new(torso.Position)
			end
		end)
	end)
	return zombie
end

local function nearestRaidPlayer(pos: Vector3): (Player?, number, BasePart?)
	local best: Player? = nil
	local bestD = math.huge
	local bestRoot: BasePart? = nil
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
						bestRoot = root
					end
				end
			end
		end
	end
	return best, bestD, bestRoot
end

local function hasLos(z: Zombie, target: BasePart): boolean
	local origin = z.Root.Position + Vector3.new(0, 1.5, 0)
	local dest = target.Position + Vector3.new(0, 1.5, 0)
	local delta = dest - origin
	if delta.Magnitude < 1 then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { z.Model }
	if target.Parent then
		table.insert(exclude, target.Parent)
	end
	params.FilterDescendantsInstances = exclude
	local hit = Workspace:Raycast(origin, delta, params)
	return hit == nil
end

local function moveToward(z: Zombie, dest: Vector3)
	local delta = dest - z.Root.Position
	local flat = Vector3.new(delta.X, 0, delta.Z)
	if flat.Magnitude < 0.4 then
		z.DesiredMove = Vector3.zero
		z.Humanoid:Move(Vector3.zero)
		return
	end
	z.DesiredMove = flat.Unit
	z.Humanoid:Move(z.DesiredMove)
end

local function requestPath(z: Zombie, target: Vector3)
	if z.PathBusy and os.clock() < z.RepathAt then
		return
	end
	z.PathBusy = true
	z.RepathAt = os.clock() + 1.6
	task.spawn(function()
		local ok, path = pcall(function()
			return PathfindingService:CreatePath({
				AgentRadius = 2,
				AgentHeight = 5,
				AgentCanJump = false,
				WaypointSpacing = 6,
			})
		end)
		if ok and path then
			local computed = pcall(function()
				path:ComputeAsync(z.Root.Position, target)
			end)
			if computed and path.Status == Enum.PathStatus.Success then
				local points = path:GetWaypoints()
				local ways: { Vector3 } = {}
				for i = 2, #points do
					table.insert(ways, points[i].Position)
				end
				z.Waypoints = ways
				z.WayI = 1
			end
		end
		z.PathBusy = false
	end)
end

local function followPathOr(z: Zombie, dest: Vector3)
	if z.WayI <= #z.Waypoints then
		local wp = z.Waypoints[z.WayI]
		local flat = Vector3.new(wp.X - z.Root.Position.X, 0, wp.Z - z.Root.Position.Z)
		if flat.Magnitude < 3 then
			z.WayI += 1
		else
			moveToward(z, wp)
			return
		end
	end
	moveToward(z, dest)
end

function ZombieService.hear(pos: Vector3)
	local range = Config.world(Config.Zombie.HearRange)
	local untilT = os.clock() + Config.Zombie.HearMemory
	for _, z in pack do
		if z.Alive and (z.Root.Position - pos).Magnitude <= range then
			z.HeardUntil = untilT
			z.HeardPos = pos
		end
	end
end

local function tick(dt: number)
	local now = os.clock()
	local sleepR = Config.world(Config.Zombie.SleepRange)
	local aggroR = Config.world(Config.Zombie.AggroRange)
	local attackR = Config.world(Config.Zombie.AttackRange)
	for _, z in pack do
		if not z.Alive or z.Humanoid.Health <= 0 then
			if z.Model and z.Model.Parent and z.DiedAt > 0 then
				local search = z.Model:FindFirstChild("SearchPoint")
				local done = search and search:GetAttribute("ZE_LootDone") == true
				local life = if done then 8 else Config.Loot.CorpseSeconds
				if now - z.DiedAt >= life then
					z.Model:Destroy()
				end
			end
			continue
		end
		local player, dist, targetRoot = nearestRaidPlayer(z.Root.Position)
		local heard = now < z.HeardUntil and z.HeardPos ~= nil
		local los = if targetRoot then hasLos(z, targetRoot) else false
		local moved = (z.Root.Position - z.LastPos).Magnitude
		if moved < 0.5 then
			z.StuckFor += dt
		else
			z.StuckFor = 0
		end
		local action = ZombieBrain.decide({
			HasTarget = player ~= nil,
			Dist = dist,
			SleepRange = sleepR,
			AggroRange = aggroR,
			AttackRange = attackR,
			HasLos = los,
			Heard = heard,
			Stuck = z.StuckFor > 1.0,
		})
		setState(z, action)
		z.Sleeping = action == "sleep"
		if action == "path" or z.StuckFor > 0.8 then
			DoorService.bashNear(z.Root.Position, now)
		end

		if action == "sleep" then
			z.DesiredMove = Vector3.zero
			z.Humanoid:Move(Vector3.zero)
		elseif action == "attack" and player and targetRoot then
			z.DesiredMove = Vector3.zero
			z.Humanoid:Move(Vector3.zero)
			local look =
				Vector3.new(targetRoot.Position.X, z.Root.Position.Y, targetRoot.Position.Z)
			z.Root.CFrame = CFrame.lookAt(z.Root.Position, look)
			if now - z.LastAttack >= Config.Zombie.Cooldown then
				z.LastAttack = now
				local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if hum and hum.Health > 0 then
					hum:TakeDamage(Config.Zombie.Damage)
				end
			end
		elseif action == "chase" and targetRoot then
			z.Waypoints = {}
			moveToward(z, targetRoot.Position)
		elseif action == "path" then
			local dest = if targetRoot
				then targetRoot.Position
				elseif z.HeardPos then z.HeardPos
				else z.Root.Position
			if now >= z.RepathAt or #z.Waypoints == 0 then
				requestPath(z, dest)
			end
			followPathOr(z, dest)
		else
			-- wander
			if now >= z.WanderAt then
				z.WanderAt = now + 3 + math.random() * 3
				local off = Vector3.new((math.random() - 0.5) * 30, 0, (math.random() - 0.5) * 30)
				z.HeardPos = nil
				moveToward(z, z.Root.Position + off)
				-- keep walking that way until the next wander tick via last dest
				z.Waypoints = { z.Root.Position + off }
				z.WayI = 1
			else
				followPathOr(z, z.Root.Position)
			end
		end

		if action ~= "sleep" and now >= z.GroanAt then
			z.GroanAt = now + 6 + math.random() * 8
			z.Root:SetAttribute("ZE_Groan", now) -- clients can hook; server Attribute replicates
		end
		z.LastPos = z.Root.Position
	end
end

function ZombieService.start() end

function ZombieService.armRaid()
	ZombieService.stop()
	printedChase = false
	local packFolder = Instance.new("Folder")
	packFolder.Name = "Zombies"
	packFolder.Parent = runtimeFolder()
	local n = math.min(Config.Zombie.MaxActive, #RaidLayout.ZombieSpawns)
	for i = 1, n do
		local s = RaidLayout.ZombieSpawns[i]
		local z = buildOne(packFolder, s.X, s.Z)
		if z then
			table.insert(pack, z)
		end
	end
	running = true
	print("[ZE] zombies armed:", #pack, "parent=workspace.ZE_Runtime (R15 looks, unscaled)")
	local hb: RBXScriptConnection? = nil
	hb = RunService.Heartbeat:Connect(function(dt: number)
		if not running then
			if hb then
				hb:Disconnect()
			end
			return
		end
		for _, z in pack do
			if z.Alive and z.Humanoid.Health > 0 then
				z.Humanoid:Move(z.DesiredMove)
				z.AnimT += dt
				local moving = z.DesiredMove.Magnitude > 0.15 and z.State ~= "sleep"
				ZombieLook.animate(z.Joints, z.AnimT, moving, z.Humanoid.WalkSpeed / 16)
			end
		end
	end)
	task.spawn(function()
		local last = os.clock()
		local lastLog = 0
		while running do
			task.wait(0.2)
			local now = os.clock()
			local dt = now - last
			last = now
			tick(dt)
			if now - lastLog >= 5 then
				lastLog = now
				local counts: { [string]: number } = {}
				local inRaid = 0
				for _, player in Players:GetPlayers() do
					if RaidService.isInRaid(player) then
						inRaid += 1
					end
				end
				for _, z in pack do
					local k = z.State
					counts[k] = (counts[k] or 0) + 1
				end
				local bits = {}
				for k, count in counts do
					table.insert(bits, k .. "=" .. tostring(count))
				end
				print(
					"[ZE] zombie status: packed",
					#pack,
					"inRaidPlayers",
					inRaid,
					table.concat(bits, " ")
				)
			end
		end
		if hb then
			hb:Disconnect()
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
