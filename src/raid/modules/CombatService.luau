--!strict
-- Server-authoritative hitscan with a short lag-compensation rewind of player
-- hitboxes. PvP is on only in a live raid; the lobby never accepts fire.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatMath = require(ReplicatedStorage.Shared.CombatMath)
local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Stance = require(ReplicatedStorage.Shared.Stance)
local Util = require(ReplicatedStorage.Shared.Util)
local ZombieHit = require(ReplicatedStorage.Shared.ZombieHit)
local RaidService = require(script.Parent.RaidService)
local ZombieService = require(script.Parent.ZombieService)

local CombatService = {}

type GunState = {
	Slot: string,
	InstId: string,
	DefId: string,
	InMag: number,
	Reserve: number,
	ReloadingUntil: number,
	LastFire: number,
}

type Kit = { Active: string, Guns: { [string]: GunState } }

type SnapPart = { X: number, Y: number, Z: number, SX: number, SY: number, SZ: number }
type Snap = { At: number, Players: { [number]: { Head: SnapPart, Body: SnapPart } } }

local kits: { [Player]: Kit } = {}
local history: { Snap } = {}
local hooked = false
local rng = Random.new()

local function serverNow(): number
	local ok, t = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	if ok and type(t) == "number" then
		return t
	end
	return os.clock()
end

local function partSnap(part: BasePart): SnapPart
	local p, s = part.Position, part.Size
	-- Inflate XZ so yawed characters still have a fair axis-aligned box.
	local xz = math.max(s.X, s.Z)
	return { X = p.X, Y = p.Y, Z = p.Z, SX = xz, SY = s.Y, SZ = xz }
end

local function takeSnapshot()
	local snap: Snap = { At = serverNow(), Players = {} }
	for _, player in Players:GetPlayers() do
		if RaidService.isInRaid(player) then
			local character = player.Character
			local head = character and character:FindFirstChild("Head")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if head and head:IsA("BasePart") and root and root:IsA("BasePart") then
				snap.Players[player.UserId] = { Head = partSnap(head), Body = partSnap(root) }
			end
		end
	end
	table.insert(history, snap)
	local cutoff = serverNow() - (Config.Combat.MaxRewind + 0.1)
	while history[1] and history[1].At < cutoff do
		table.remove(history, 1)
	end
end

local function snapAt(when: number): Snap?
	local best: Snap? = nil
	local bestDt = math.huge
	for _, s in history do
		local dt = math.abs(s.At - when)
		if dt < bestDt then
			bestDt = dt
			best = s
		end
	end
	return best
end

local function reserveFor(gear: { any }, caliber: string): number
	local n = 0
	for _, e in gear do
		local def = Items.get(e.DefId)
		if def and def.Caliber == caliber and def.Slot == "Ammo" then
			n += e.Count
		end
	end
	return n
end

local function hasArmor(member: RaidService.Member): boolean
	if not member.Loadout.Armor then
		return false
	end
	for _, e in member.Gear do
		if e.InstId == member.Loadout.Armor then
			local def = Items.get(e.DefId)
			return def ~= nil and def.Slot == "Armor"
		end
	end
	return false
end

local function push(player: Player)
	local kit = kits[player]
	if not kit then
		return
	end
	local gun = kit.Guns[kit.Active]
	Remotes.get(Config.Remotes.Combat):FireClient(player, "State", {
		Slot = kit.Active,
		DefId = if gun then gun.DefId else nil,
		InMag = if gun then gun.InMag else 0,
		Reserve = if gun then gun.Reserve else 0,
		Reloading = if gun then gun.ReloadingUntil > serverNow() else false,
	})
end

local function makeGun(slot: string, instId: string, defId: string, reserve: number): GunState?
	local def = Items.get(defId)
	if not def or not def.MagSize then
		return nil
	end
	local mag = math.min(def.MagSize, reserve)
	return {
		Slot = slot,
		InstId = instId,
		DefId = defId,
		InMag = mag,
		Reserve = reserve - mag,
		ReloadingUntil = 0,
		LastFire = 0,
	}
end

function CombatService.equip(player: Player)
	local member = RaidService.getMember(player)
	if not member then
		return
	end
	local kit: Kit = { Active = "Secondary", Guns = {} }
	local function consider(slot: string, instId: string?)
		if not instId then
			return
		end
		for _, e in member.Gear do
			if e.InstId == instId then
				local def = Items.get(e.DefId)
				if def and def.MagSize and def.Caliber then
					local gun = makeGun(slot, instId, e.DefId, reserveFor(member.Gear, def.Caliber))
					if gun then
						kit.Guns[slot] = gun
					end
				end
			end
		end
	end
	consider("Primary", member.Loadout.Primary)
	consider("Secondary", member.Loadout.Secondary)
	-- Sandbox (or a raid with no gun): give a virtual Makarov so the range is usable.
	if next(kit.Guns) == nil then
		local gun = makeGun("Secondary", "sandbox_pm", "Makarov", 64)
		if gun then
			kit.Guns.Secondary = gun
		end
	end
	if kit.Guns.Primary then
		kit.Active = "Primary"
	elseif kit.Guns.Secondary then
		kit.Active = "Secondary"
	end
	kits[player] = kit
	push(player)
end

local function zombieOf(inst: Instance): Humanoid?
	local cur: Instance? = inst
	while cur do
		if cur:HasTag(Config.Tags.Zombie) then
			if cur:IsA("Model") then
				return cur:FindFirstChildOfClass("Humanoid")
			end
			local model = cur:FindFirstAncestorOfClass("Model")
			return if model then model:FindFirstChildOfClass("Humanoid") else nil
		end
		cur = cur.Parent
	end
	return nil
end

local function dummyHit(part: BasePart, damage: number, _head: boolean): boolean
	local root = part
	if not part:HasTag(Config.Tags.Dummy) then
		local model = part:FindFirstAncestorOfClass("Model")
		if model then
			local tagged = model:FindFirstChild("Root")
			if tagged and tagged:IsA("BasePart") and tagged:HasTag(Config.Tags.Dummy) then
				root = tagged
			else
				return false
			end
		else
			return false
		end
	end
	if root:GetAttribute("Down") == true then
		return false
	end
	local raw = root:GetAttribute("Health")
	local hp = if type(raw) == "number" then raw else 100
	hp -= damage
	root:SetAttribute("Health", hp)
	if hp <= 0 then
		root:SetAttribute("Down", true)
		root.Color = Color3.fromRGB(40, 40, 40)
		local label = root:FindFirstChild("Label")
		if label then
			local tl = label:FindFirstChildOfClass("TextLabel")
			if tl then
				tl.Text = "DOWN"
			end
		end
	end
	return true
end

local function stanceCfg(player: Player): Stance.Config
	local cap = if player:GetAttribute("ZE_Encumbered") == true
		then Config.Sprint.HeavySpeed
		else Config.Sprint.Speed
	return {
		WalkSpeed = Config.Sprint.WalkSpeed,
		SprintSpeed = cap,
		CrouchSpeed = Config.Stance.CrouchSpeed,
		ProneSpeed = Config.Stance.ProneSpeed,
		CrouchCameraY = Config.Stance.CrouchCameraY,
		ProneCameraY = Config.Stance.ProneCameraY,
		CrouchHipMul = Config.Stance.CrouchHipMul,
		ProneHipMul = Config.Stance.ProneHipMul,
		CrouchSpreadMul = Config.Stance.CrouchSpreadMul,
		ProneSpreadMul = Config.Stance.ProneSpreadMul,
		StandClearance = Config.Stance.StandClearance,
		CrouchClearance = Config.Stance.CrouchClearance,
	}
end

local waistSeen: { [Motor6D]: boolean } = {}
local waistBase: { [Motor6D]: CFrame } = {}

local function poseCharacter(char: Model, name: Stance.Name)
	local waist = char:FindFirstChild("Waist", true)
	if not (waist and waist:IsA("Motor6D")) then
		return
	end
	if waistSeen[waist] ~= true then
		waistSeen[waist] = true
		waistBase[waist] = waist.C0
	end
	local pitch, forward = Stance.waistTilt(name)
	waist.C0 = waistBase[waist] * CFrame.new(0, 0, forward) * CFrame.Angles(pitch, 0, 0)
end

local function roomFor(player: Player, kind: Stance.Clearance): boolean
	if kind == "none" then
		return true
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (char and hrp and hrp:IsA("BasePart")) then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	local up = Stance.clearanceHeight(kind, stanceCfg(player))
	return workspace:Raycast(hrp.Position, Vector3.new(0, up, 0), params) == nil
end

local function applyStance(player: Player, raw: unknown)
	if Stance.parse(raw) == nil then
		return
	end
	local nextStance: Stance.Name = Stance.of(raw)
	local current: Stance.Name = Stance.of(player:GetAttribute("ZE_Stance"))
	if not roomFor(player, Stance.needsClearance(current, nextStance)) then
		return
	end
	player:SetAttribute("ZE_Stance", nextStance)
	local char = player.Character
	if not char then
		return
	end
	char:SetAttribute("ZE_Stance", nextStance)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum then
		return
	end
	local restHip = hum.HipHeight
	local storedHip = char:GetAttribute("ZE_RestHip")
	if type(storedHip) == "number" then
		restHip = storedHip
	else
		char:SetAttribute("ZE_RestHip", restHip)
	end
	hum.HipHeight = Stance.hipHeight(nextStance, restHip, stanceCfg(player))
	local restJump = hum.JumpHeight
	local storedJump = char:GetAttribute("ZE_RestJump")
	if type(storedJump) == "number" then
		restJump = storedJump
	else
		char:SetAttribute("ZE_RestJump", restJump)
	end
	if nextStance == "Stand" then
		hum.JumpHeight = restJump
	else
		hum.JumpHeight = 0
	end
	poseCharacter(char, nextStance)
	local cap = Stance.maxSpeed(nextStance, stanceCfg(player))
	if hum.WalkSpeed > cap then
		hum.WalkSpeed = cap
	end
end

local function zombieParts(): { Instance }
	local parts: { Instance } = {}
	for _, inst in CollectionService:GetTagged(Config.Tags.Zombie) do
		local model: Instance? = if inst:IsA("Model")
			then inst
			else inst:FindFirstAncestorOfClass("Model")
		if model then
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") and d.CanQuery then
					table.insert(parts, d)
				end
			end
		end
	end
	return parts
end

local function capWalkspeeds()
	for _, player in Players:GetPlayers() do
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			local cap = Stance.maxSpeed(
				Stance.of(player:GetAttribute("ZE_Stance")) :: Stance.Name,
				stanceCfg(player)
			)
			if hum.WalkSpeed > cap + 0.1 then
				hum.WalkSpeed = cap
			end
		end
	end
end

local function fire(player: Player, payload: any)
	if type(payload) ~= "table" then
		return
	end
	if not RaidService.isInRaid(player) then
		return
	end
	local member = RaidService.getMember(player)
	local kit = kits[player]
	if not member or not kit then
		return
	end
	local gun = kit.Guns[kit.Active]
	if not gun then
		return
	end
	local now = serverNow()
	if gun.ReloadingUntil > now then
		return
	end
	local def = Items.get(gun.DefId)
	if not def or not def.Damage or not def.MagSize then
		return
	end
	if now - gun.LastFire < (def.FireDelay or 0.2) * 0.9 then
		return
	end
	if gun.InMag <= 0 then
		Remotes.get(Config.Remotes.Combat):FireClient(player, "Empty")
		push(player)
		return
	end
	local ox, oy, oz = payload.OX, payload.OY, payload.OZ
	local dx, dy, dz = payload.DX, payload.DY, payload.DZ
	if
		not Util.isFiniteNumber(ox)
		or not Util.isFiniteNumber(oy)
		or not Util.isFiniteNumber(oz)
		or not Util.isFiniteNumber(dx)
		or not Util.isFiniteNumber(dy)
		or not Util.isFiniteNumber(dz)
	then
		return
	end
	dx, dy, dz = CombatMath.normalize(dx, dy, dz)
	local head = nil
	local character = player.Character
	if character then
		local h = character:FindFirstChild("Head")
		if h and h:IsA("BasePart") then
			head = h
		end
	end
	if not head then
		return
	end
	if (Vector3.new(ox, oy, oz) - head.Position).Magnitude > Config.Combat.MaxOriginDelta then
		ox, oy, oz = head.Position.X, head.Position.Y, head.Position.Z
	end
	local clientT = payload.T
	local when = now
	if Util.isFiniteNumber(clientT) then
		when = math.clamp(clientT, now - Config.Combat.MaxRewind, now)
	end
	local ads = payload.Ads == true
	local spread = if ads then (def.SpreadAds or 0.5) else (def.SpreadHip or 2)
	local stanceName: Stance.Name = Stance.of(player:GetAttribute("ZE_Stance"))
	spread *= Stance.spreadMul(stanceName, stanceCfg(player))
	dx, dy, dz = CombatMath.spread(dx, dy, dz, spread, rng:NextNumber(), rng:NextNumber())
	local range = def.Range or Config.Combat.DefaultRange

	gun.InMag -= 1
	gun.LastFire = now

	-- Zombies are server-owned, so we raycast their live parts (no rewind).
	local origin = Vector3.new(ox, oy, oz)
	local dir = Vector3.new(dx, dy, dz) * range
	local zparams = RaycastParams.new()
	zparams.FilterType = Enum.RaycastFilterType.Include
	zparams.FilterDescendantsInstances = zombieParts()
	local zhit = workspace:Raycast(origin, dir, zparams)

	-- World ray (walls, dummies). Exclude player characters and zombies.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	for _, inst in CollectionService:GetTagged(Config.Tags.Zombie) do
		table.insert(exclude, inst)
	end
	params.FilterDescendantsInstances = exclude
	local world = workspace:Raycast(origin, dir, params)
	local worldT = if world then world.Distance else range
	local zT = if zhit then zhit.Distance else range + 1

	local boxes: { CombatMath.Box } = {}
	local snap = snapAt(when)
	if snap then
		for userId, parts in snap.Players do
			if userId ~= player.UserId then
				local id = tostring(userId)
				table.insert(boxes, {
					Id = id,
					Kind = "Head",
					Cf = {
						X = parts.Head.X,
						Y = parts.Head.Y,
						Z = parts.Head.Z,
						RX = 0,
						RY = 0,
						RZ = 0,
					},
					Size = { X = parts.Head.SX, Y = parts.Head.SY, Z = parts.Head.SZ },
				})
				table.insert(boxes, {
					Id = id,
					Kind = "Body",
					Cf = {
						X = parts.Body.X,
						Y = parts.Body.Y,
						Z = parts.Body.Z,
						RX = 0,
						RY = 0,
						RZ = 0,
					},
					Size = { X = parts.Body.SX, Y = parts.Body.SY, Z = parts.Body.SZ },
				})
			end
		end
	end
	local hit = CombatMath.firstHit(ox, oy, oz, dx, dy, dz, math.min(worldT, zT), boxes)

	local kind = "Miss"
	local damage = 0
	local name = ""
	local isHead = false
	if hit and hit.T <= worldT and hit.T <= zT then
		local targetId = tonumber(hit.Id)
		local target = if targetId then Players:GetPlayerByUserId(targetId) else nil
		local other = if target then RaidService.getMember(target) else nil
		if target and other and other.Status == "Alive" then
			if other.PartyId == member.PartyId and not Config.Raid.FriendlyFire then
				kind = "Friendly"
				name = target.DisplayName
			else
				isHead = hit.Kind == "Head"
				damage = def.Damage * (if isHead then (def.HeadMul or 2) else 1)
				damage *= CombatMath.armorMul(hasArmor(other), hit.Kind)
				damage = math.max(1, math.floor(damage + 0.5))
				local hum = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
				if hum then
					hum:TakeDamage(damage)
				end
				kind = "Player"
				name = target.DisplayName
			end
		end
	elseif zhit and zhit.Instance and zT <= worldT then
		local inst = zhit.Instance
		if inst:IsA("BasePart") then
			isHead = ZombieHit.isHead(inst.Name)
			damage = def.Damage * ZombieHit.multiplier(inst.Name)
			damage = math.max(1, math.floor(damage + 0.5))
			local zh = zombieOf(inst)
			if zh and zh.Health > 0 then
				zh:TakeDamage(damage)
				kind = "Zombie"
				name = "Zombie"
			end
		end
	elseif world and world.Instance then
		local inst = world.Instance
		if inst:IsA("BasePart") then
			isHead = inst.Name == "Head"
			damage = def.Damage * (if isHead then (def.HeadMul or 2) else 1)
			damage = math.max(1, math.floor(damage + 0.5))
			if dummyHit(inst, damage, isHead) then
				kind = "Dummy"
				name = "Target"
			else
				kind = "World"
			end
		end
	end

	local hitPos: Vector3
	if hit and hit.T <= worldT then
		hitPos = Vector3.new(ox, oy, oz) + Vector3.new(dx, dy, dz) * hit.T
	elseif world then
		hitPos = world.Position
	else
		hitPos = Vector3.new(ox, oy, oz) + Vector3.new(dx, dy, dz) * range
	end

	push(player)
	Remotes.get(Config.Remotes.Combat):FireClient(player, "Shot", {
		Kind = kind,
		Name = name,
		Damage = damage,
		Head = isHead,
		InMag = gun.InMag,
		Reserve = gun.Reserve,
		HX = hitPos.X,
		HY = hitPos.Y,
		HZ = hitPos.Z,
	})
	Remotes.get(Config.Remotes.Combat):FireAllClients("Fx", {
		UserId = player.UserId,
		DefId = gun.DefId,
		Kind = kind,
		Head = isHead,
		OX = ox,
		OY = oy,
		OZ = oz,
		HX = hitPos.X,
		HY = hitPos.Y,
		HZ = hitPos.Z,
	})
	ZombieService.hear(Vector3.new(ox, oy, oz))
end

local function reload(player: Player)
	local kit = kits[player]
	if not kit or not RaidService.isInRaid(player) then
		return
	end
	local gun = kit.Guns[kit.Active]
	if not gun then
		return
	end
	local def = Items.get(gun.DefId)
	if not def or not def.MagSize then
		return
	end
	local now = serverNow()
	if gun.ReloadingUntil > now then
		return
	end
	if gun.InMag >= def.MagSize or gun.Reserve <= 0 then
		return
	end
	local empty = gun.InMag <= 0
	local dur = Items.reloadSeconds(def, empty)
	gun.ReloadingUntil = now + dur
	push(player)
	local head = player.Character and player.Character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		Remotes.get(Config.Remotes.Combat):FireAllClients("ReloadFx", {
			UserId = player.UserId,
			Empty = empty,
			OX = head.Position.X,
			OY = head.Position.Y,
			OZ = head.Position.Z,
		})
	end
	local waitFor = gun.ReloadingUntil
	task.delay(dur, function()
		if kits[player] ~= kit or gun.ReloadingUntil ~= waitFor then
			return
		end
		local need = def.MagSize - gun.InMag
		local take = math.min(need, gun.Reserve)
		gun.InMag += take
		gun.Reserve -= take
		gun.ReloadingUntil = 0
		push(player)
	end)
end

local function cancelReload(player: Player)
	local kit = kits[player]
	if not kit then
		return
	end
	local gun = kit.Guns[kit.Active]
	if gun and gun.ReloadingUntil > serverNow() then
		gun.ReloadingUntil = 0
		push(player)
	end
end

local function selectSlot(player: Player, slot: any)
	local kit = kits[player]
	if not kit or type(slot) ~= "string" then
		return
	end
	if kit.Guns[slot] then
		cancelReload(player)
		kit.Active = slot
		push(player)
	end
end

function CombatService.start()
	if hooked then
		return
	end
	hooked = true
	Remotes.get(Config.Remotes.Combat)
	Remotes.get(Config.Remotes.Combat).OnServerEvent
		:Connect(function(player: Player, action: unknown, a: unknown)
			if action == "Fire" then
				fire(player, a)
			elseif action == "Reload" then
				reload(player)
			elseif action == "ReloadCancel" then
				cancelReload(player)
			elseif action == "Select" then
				selectSlot(player, a)
			elseif action == "Stance" then
				applyStance(player, a)
			end
		end)
	game:GetService("RunService").Heartbeat:Connect(function()
		if RaidService.isRunning() then
			takeSnapshot()
		end
		capWalkspeeds()
	end)
	local function hookPlayer(player: Player)
		player.CharacterAdded:Connect(function(char)
			task.defer(function()
				if player.Character == char then
					applyStance(player, player:GetAttribute("ZE_Stance") or "Stand")
				end
			end)
		end)
	end
	for _, player in Players:GetPlayers() do
		hookPlayer(player)
	end
	Players.PlayerAdded:Connect(hookPlayer)
	Players.PlayerRemoving:Connect(function(player)
		kits[player] = nil
	end)
end

function CombatService.armRaid()
	for _, player in Players:GetPlayers() do
		if RaidService.isInRaid(player) then
			CombatService.equip(player)
		end
	end
end

function CombatService.disarm(player: Player)
	kits[player] = nil
end

-- Prime dummy health when the raid map appears.
CollectionService:GetInstanceAddedSignal(Config.Tags.Dummy):Connect(function(inst)
	if inst:IsA("BasePart") and inst:GetAttribute("Health") == nil then
		inst:SetAttribute("Health", 100)
	end
end)
for _, inst in CollectionService:GetTagged(Config.Tags.Dummy) do
	if inst:IsA("BasePart") and inst:GetAttribute("Health") == nil then
		inst:SetAttribute("Health", 100)
	end
end

return CombatService
