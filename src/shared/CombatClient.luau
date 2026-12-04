--!strict
-- First-person combat client: viewmodel, ADS, fire/reload input, ammo HUD.
-- The server validates every shot; this only predicts the kick and ammo.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CombatFX = require(ReplicatedStorage.Shared.CombatFX)
local Config = require(ReplicatedStorage.Shared.Config)
local DebugHud = require(ReplicatedStorage.Shared.DebugHud)
local InputUtil = require(ReplicatedStorage.Shared.InputUtil)
local Items = require(ReplicatedStorage.Shared.Items)
local MouseLock = require(ReplicatedStorage.Shared.MouseLock)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Stamina = require(ReplicatedStorage.Shared.Stamina)
local Stance = require(ReplicatedStorage.Shared.Stance)

local CombatClient = {}

local function bind(parent: Instance, className: string, props: { [string]: any }): Instance
	local inst = Instance.new(className)
	for k, v in props do
		(inst :: any)[k] = v
	end
	inst.Parent = parent
	return inst
end

local function action(parent: Instance, name: string, key: Enum.KeyCode): InputAction
	local a = Instance.new("InputAction")
	a.Name = name
	a.Type = Enum.InputActionType.Bool
	a.Parent = parent
	local b = Instance.new("InputBinding")
	b.Name = name .. "Bind"
	b.KeyCode = key
	b.Parent = a
	return a
end

function CombatClient.start()
	local player = Players.LocalPlayer
	local camera = Workspace.CurrentCamera
	local ads = false
	local recoil = 0
	local inRaid = false
	local state: any = {
		Slot = "Secondary",
		DefId = nil :: string?,
		InMag = 0,
		Reserve = 0,
		Reloading = false,
		Guns = {},
	}
	local swapUntil = 0 -- os.clock() until the draw finishes (no fire/reload meanwhile)
	local swapClock = 0
	local swapDur = 0
	local lastWheel = 0
	local fireHeld = false
	local lastLocalFire = 0
	local sprintHeld = false
	local sprinting = false
	local stamina = Stamina.new(Config.Sprint.Max)
	local stance: Stance.Name = "Stand"
	local waistBase: { Motor: Motor6D, C0: CFrame }? = nil
	local reloadClock = 0
	local reloadDur = 0
	local reloadEmpty = false
	local wasReloading = false
	local predictedReloadUntil = 0

	local gui = Instance.new("ScreenGui")
	gui.Name = "ZE_CombatHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Parent = player:WaitForChild("PlayerGui")

	local ammo = bind(gui, "TextLabel", {
		BackgroundColor3 = Color3.fromRGB(20, 22, 26),
		BackgroundTransparency = 0.25,
		TextColor3 = Color3.fromRGB(230, 230, 200),
		Font = Enum.Font.GothamBold,
		TextSize = 20,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -20, 1, -24),
		Size = UDim2.fromOffset(340, 64),
		Visible = false,
		Text = "",
	}) :: TextLabel
	Instance.new("UICorner", ammo).CornerRadius = UDim.new(0, 8)
	Instance.new("UIPadding", ammo).PaddingRight = UDim.new(0, 10)

	local hitmark = bind(gui, "TextLabel", {
		BackgroundTransparency = 1,
		TextColor3 = Color3.fromRGB(255, 240, 180),
		Font = Enum.Font.GothamBold,
		TextSize = 18,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -40),
		Size = UDim2.fromOffset(280, 28),
		Text = "",
		TextTransparency = 1,
	}) :: TextLabel

	local cross = bind(gui, "Frame", {
		BackgroundColor3 = Color3.fromRGB(230, 230, 220),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(4, 4),
		Visible = false,
	}) :: Frame

	local stamBg = bind(gui, "Frame", {
		BackgroundColor3 = Color3.fromRGB(20, 22, 26),
		BackgroundTransparency = 0.25,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(180, 10),
		Visible = false,
	}) :: Frame
	Instance.new("UICorner", stamBg).CornerRadius = UDim.new(0, 4)
	local stamFill = bind(stamBg, "Frame", {
		BackgroundColor3 = Color3.fromRGB(200, 190, 120),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
	}) :: Frame
	Instance.new("UICorner", stamFill).CornerRadius = UDim.new(0, 4)

	local hint = bind(gui, "TextLabel", {
		BackgroundTransparency = 1,
		TextColor3 = Color3.fromRGB(200, 200, 190),
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -20, 1, -72),
		Size = UDim2.fromOffset(560, 36),
		Visible = true,
		Text = "Tab  Inventory    Shift  Sprint    C  Crouch    Z  Prone    R  Reload    F3  Debug",
	}) :: TextLabel

	InputUtil.disablePlayerList()

	-- Viewmodel: a simple gun block parented to the camera
	local view = Instance.new("Model")
	view.Name = "ZE_Viewmodel"
	local gun = Instance.new("Part")
	gun.Name = "Gun"
	gun.Anchored = true
	gun.CanCollide = false
	gun.CanQuery = false
	gun.CanTouch = false
	gun.CastShadow = false
	gun.Massless = true
	gun.Size = Vector3.new(0.35, 0.35, 1.6)
	gun.Color = Color3.fromRGB(40, 42, 45)
	gun.Material = Enum.Material.Metal
	gun.Parent = view
	local mag = Instance.new("Part")
	mag.Name = "Mag"
	mag.Anchored = true
	mag.CanCollide = false
	mag.CanQuery = false
	mag.CanTouch = false
	mag.CastShadow = false
	mag.Massless = true
	mag.Size = Vector3.new(0.18, 0.35, 0.28)
	mag.Color = Color3.fromRGB(30, 32, 34)
	mag.Material = Enum.Material.Metal
	mag.Parent = view

	CombatFX.start()

	local function inRaidNow(): boolean
		return player:GetAttribute("ZE_InRaid") == true
	end

	local function stanceCfg(): Stance.Config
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

	local function poseCharacter(char: Model, name: Stance.Name)
		local waist = char:FindFirstChild("Waist", true)
		if not (waist and waist:IsA("Motor6D")) then
			return
		end
		local stored = waistBase
		local base: { Motor: Motor6D, C0: CFrame }
		if stored and stored.Motor == waist then
			base = stored
		else
			base = { Motor = waist, C0 = waist.C0 }
			waistBase = base
		end
		local pitch, forward = Stance.waistTilt(name)
		waist.C0 = base.C0 * CFrame.new(0, 0, forward) * CFrame.Angles(pitch, 0, 0)
	end

	local function roomFor(kind: Stance.Clearance): boolean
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
		local up = Stance.clearanceHeight(kind, stanceCfg())
		return Workspace:Raycast(hrp.Position, Vector3.new(0, up, 0), params) == nil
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

	local function refreshAmmo()
		local show = inRaidNow() and state.DefId ~= nil
		ammo.Visible = show
		cross.Visible = show
		hint.Visible = true
		if inRaidNow() and not show then
			-- Raided with nothing equipped: no gun, no ammo, 1/2 do nothing.
			ammo.Visible = true
			ammo.Text = "UNARMED"
			return
		end
		if not show then
			return
		end
		local def = Items.get(state.DefId :: string)
		local name = if def then def.Name else (state.DefId or "—")
		local suffix = if state.Reloading then "  RELOAD" elseif ads then "  ADS" else ""
		local function tag(slotName: string, key: string): string
			local g = (state.Guns :: any)[slotName]
			local gdef = if type(g) == "table" and g.DefId then Items.get(g.DefId) else nil
			local text = `{key} {if gdef then gdef.Name else "—"}`
			return if state.Slot == slotName then `[{text}]` else text
		end
		ammo.Text = `{name}   {state.InMag}/{state.Reserve}{suffix}\n{tag("Primary", "1")}   {tag(
			"Secondary",
			"2"
		)}`
	end

	local function attachView()
		camera = Workspace.CurrentCamera
		if inRaidNow() and state.DefId then
			view.Parent = camera
		else
			view.Parent = nil
		end
	end

	local function flash(text: string, color: Color3)
		hitmark.Text = text
		hitmark.TextColor3 = color
		hitmark.TextTransparency = 0
		task.delay(0.45, function()
			if hitmark.Text == text then
				hitmark.TextTransparency = 1
			end
		end)
	end

	local function setStance(next: Stance.Name, source: string)
		if next == stance then
			return
		end
		if not roomFor(Stance.needsClearance(stance, next)) then
			flash("NO ROOM TO STAND", Color3.fromRGB(220, 200, 120))
			return
		end
		stance = next
		DebugHud.noteInput("Stance " .. source .. " -> " .. next)
		player:SetAttribute("ZE_Stance", next)
		local char = player.Character
		if char then
			poseCharacter(char, next)
		end
		Remotes.get(Config.Remotes.Combat):FireServer("Stance", next)
	end

	local function now(): number
		local ok, t = pcall(function()
			return workspace:GetServerTimeNow()
		end)
		if ok and type(t) == "number" then
			return t
		end
		return os.clock()
	end

	local function muzzlePos(): Vector3
		return (gun.CFrame * CFrame.new(0, 0, -gun.Size.Z / 2)).Position
	end

	local function swapping(): boolean
		return os.clock() < swapUntil
	end

	local function fireOnce()
		if
			not inRaidNow()
			or swapping()
			or state.Reloading
			or not state.DefId
			or MouseLock.isFree()
			or sprinting
		then
			return
		end
		local def = Items.get(state.DefId :: string)
		if not def then
			return
		end
		local t = now()
		if t - lastLocalFire < (def.FireDelay or 0.2) * 0.85 then
			return
		end
		local cf = camera.CFrame
		local origin = cf.Position
		local look = cf.LookVector
		if state.InMag <= 0 then
			flash("EMPTY  ·  R to reload", Color3.fromRGB(220, 200, 120))
			CombatFX.dryFire(muzzlePos())
			lastLocalFire = t
			return
		end
		lastLocalFire = t
		state.InMag = math.max(0, state.InMag - 1)
		recoil += def.RecoilPitch or 1
		refreshAmmo()
		local range = def.Range or Config.Combat.DefaultRange
		local zparams = RaycastParams.new()
		zparams.FilterType = Enum.RaycastFilterType.Include
		zparams.FilterDescendantsInstances = zombieParts()
		local zhit = Workspace:Raycast(origin, look * range, zparams)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local exclude: { Instance } = { view }
		if player.Character then
			table.insert(exclude, player.Character)
		end
		for _, inst in CollectionService:GetTagged(Config.Tags.Zombie) do
			table.insert(exclude, inst)
		end
		params.FilterDescendantsInstances = exclude
		local world = Workspace:Raycast(origin, look * range, params)
		local zT = if zhit then zhit.Distance else range + 1
		local wT = if world then world.Distance else range + 1
		local inst: BasePart? = nil
		local hitPos: Vector3
		if zhit and zT <= wT then
			inst = zhit.Instance
			hitPos = zhit.Position
		elseif world then
			inst = world.Instance
			hitPos = world.Position
		else
			hitPos = origin + look * range
		end
		local kind = "Miss"
		if inst then
			local model = inst:FindFirstAncestorWhichIsA("Model")
			if
				inst:HasTag(Config.Tags.Zombie)
				or (inst.Parent and inst.Parent:HasTag(Config.Tags.Zombie))
				or (model ~= nil and model:HasTag(Config.Tags.Zombie))
			then
				kind = "Zombie"
			elseif
				inst:HasTag(Config.Tags.Dummy)
				or (inst.Parent and inst.Parent:FindFirstChild("Root"))
			then
				kind = "Dummy"
			else
				local hum = inst.Parent and inst.Parent:FindFirstChildOfClass("Humanoid")
				kind = if hum then "Player" else "World"
			end
		end
		CombatFX.shot({
			Origin = origin,
			Hit = hitPos,
			Kind = kind,
			DefId = state.DefId :: string,
			Muzzle = muzzlePos(),
		})
		Remotes.get(Config.Remotes.Combat):FireServer("Fire", {
			T = t,
			OX = origin.X,
			OY = origin.Y,
			OZ = origin.Z,
			DX = look.X,
			DY = look.Y,
			DZ = look.Z,
			Ads = ads,
		})
	end

	-- IAS: reload + weapon slots. Mouse is read from UserInputService so ADS/fire
	-- still work under LockFirstPerson (pointer bindings can be eaten by the camera).
	local ctx = Instance.new("InputContext")
	ctx.Name = "ZE_CombatContext"
	ctx.Priority = 1500
	ctx.Sink = false
	ctx.Enabled = false
	InputUtil.parentContext(ctx)
	local reloadAction = action(ctx, "Reload", Enum.KeyCode.R)
	local primaryAction = action(ctx, "Primary", Enum.KeyCode.One)
	local secondaryAction = action(ctx, "Secondary", Enum.KeyCode.Two)
	local sprintAction = action(ctx, "Sprint", Enum.KeyCode.LeftShift)
	local function requestReload(source: string)
		if not inRaidNow() or state.Reloading or sprinting or swapping() or MouseLock.isFree() then
			return
		end
		if InputUtil.typing() then
			return
		end
		if not state.DefId then
			return
		end
		if state.Reserve <= 0 then
			if state.InMag <= 0 then
				flash("EMPTY  ·  no reserve ammo", Color3.fromRGB(220, 200, 120))
			else
				flash("MAG FULL  ·  no reserve", Color3.fromRGB(200, 200, 180))
			end
			CombatFX.dryFire(muzzlePos())
			DebugHud.noteInput("R ignored (" .. source .. ") reserve=" .. tostring(state.Reserve))
			return
		end
		if state.DefId then
			local def = Items.get(state.DefId)
			if def and def.MagSize and state.InMag >= def.MagSize then
				flash("MAG FULL", Color3.fromRGB(200, 200, 180))
				DebugHud.noteInput("R ignored, mag full")
				return
			end
		end
		DebugHud.noteInput("Reload via " .. source)
		-- Play the reload sound immediately so a late server State still sounds right.
		CombatFX.reload(muzzlePos(), state.InMag <= 0)
		reloadEmpty = state.InMag <= 0
		local defR = Items.get(state.DefId :: string)
		reloadDur = if defR then Items.reloadSeconds(defR, reloadEmpty) else 1.6
		reloadClock = 0
		wasReloading = true
		state.Reloading = true
		predictedReloadUntil = os.clock() + 1
		refreshAmmo()
		Remotes.get(Config.Remotes.Combat):FireServer("Reload")
	end
	reloadAction.Pressed:Connect(function()
		requestReload("IAS")
	end)
	-- 1 = primary, 2 = secondary, mouse wheel cycles. Ignored while any menu is open.
	local function requestSelect(slotName: string, source: string)
		if not inRaidNow() or MouseLock.isFree() or InputUtil.typing() or swapping() then
			return
		end
		if slotName == state.Slot then
			return
		end
		if (state.Guns :: any)[slotName] == nil then
			if state.DefId ~= nil then
				flash("NO GUN IN THAT SLOT", Color3.fromRGB(220, 200, 120))
			end
			return
		end
		DebugHud.noteInput("Weapon " .. source .. " -> " .. slotName)
		swapDur = Config.Weapons.SwapSeconds
		swapUntil = os.clock() + swapDur
		swapClock = 0
		state.Reloading = false
		ads = false
		Remotes.get(Config.Remotes.Combat):FireServer("Select", slotName)
	end
	local function cycleWeapon(source: string)
		local other = if state.Slot == "Primary" then "Secondary" else "Primary"
		requestSelect(other, source)
	end
	primaryAction.Pressed:Connect(function()
		requestSelect("Primary", "IAS 1")
	end)
	secondaryAction.Pressed:Connect(function()
		requestSelect("Secondary", "IAS 2")
	end)
	UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseWheel then
			return
		end
		local t = os.clock()
		if t - lastWheel < Config.Weapons.WheelCooldown then
			return
		end
		if math.abs(input.Position.Z) < 0.5 then
			return
		end
		lastWheel = t
		cycleWeapon("wheel")
	end)
	sprintAction.Pressed:Connect(function()
		sprintHeld = true
	end)
	sprintAction.Released:Connect(function()
		sprintHeld = false
	end)

	UserInputService.InputBegan:Connect(function(input, sunk)
		if InputUtil.typing() then
			return
		end
		if input.KeyCode == Enum.KeyCode.LeftShift then
			sprintHeld = true
		elseif input.KeyCode == Enum.KeyCode.C then
			setStance(Stance.toggleCrouch(stance), "C")
		elseif input.KeyCode == Enum.KeyCode.Z then
			setStance(Stance.toggleProne(stance), "Z")
		end
		if not inRaidNow() then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			if sunk or MouseLock.isFree() then
				return
			end
			fireHeld = true
			fireOnce()
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			if sunk or MouseLock.isFree() then
				return
			end
			if not sprinting then
				ads = true
				refreshAmmo()
			end
		elseif input.KeyCode == Enum.KeyCode.R then
			requestReload("UIS")
		elseif input.KeyCode == Enum.KeyCode.One then
			requestSelect("Primary", "UIS 1")
		elseif input.KeyCode == Enum.KeyCode.Two then
			requestSelect("Secondary", "UIS 2")
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			fireHeld = false
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			ads = false
			refreshAmmo()
		elseif input.KeyCode == Enum.KeyCode.LeftShift then
			sprintHeld = false
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		if
			predictedReloadUntil > 0
			and os.clock() > predictedReloadUntil
			and not state.Reloading
		then
			-- Server never confirmed the reload (no reserve, not in raid, etc.).
			predictedReloadUntil = 0
			state.Reloading = false
			reloadClock = 0
			reloadDur = 0
			wasReloading = false
			refreshAmmo()
		end
		local active = inRaidNow()
		if active ~= inRaid then
			inRaid = active
			ctx.Enabled = active
			if not active then
				ads = false
				fireHeld = false
				view.Parent = nil
				ammo.Visible = false
				cross.Visible = false
			else
				attachView()
				refreshAmmo()
			end
			hint.Visible = true
		end

		local wantSprint = sprintHeld
			and Stance.canSprint(stance)
			and not MouseLock.isFree()
			and not ads
		sprinting = Stamina.step(stamina, os.clock(), dt, wantSprint, {
			Max = Config.Sprint.Max,
			Drain = Config.Sprint.Drain,
			Regen = Config.Sprint.Regen,
			RegenDelay = Config.Sprint.RegenDelay,
			Restart = Config.Sprint.Restart,
		})
		if sprinting then
			ads = false
		end
		stamBg.Visible = true
		stamFill.Size = UDim2.fromScale(stamina.Value / Config.Sprint.Max, 1)
		stamFill.BackgroundColor3 = if sprinting
			then Color3.fromRGB(230, 200, 90)
			else Color3.fromRGB(180, 180, 140)

		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and char then
			hum.WalkSpeed = Stance.walkSpeed(stance, sprinting, stanceCfg())
			if stance == "Stand" then
				if char:GetAttribute("ZE_RestJump") == nil then
					char:SetAttribute("ZE_RestJump", hum.JumpHeight)
				end
				local restJump = char:GetAttribute("ZE_RestJump")
				hum.JumpHeight = if type(restJump) == "number" then restJump else 7.2
			else
				hum.JumpHeight = 0
			end
			local cam = Vector3.new(0, Stance.cameraY(stance, stanceCfg()), 0)
			hum.CameraOffset = hum.CameraOffset:Lerp(cam, math.min(1, dt * 12))
		end

		if not active then
			local fovLobby = if sprinting then Config.Sprint.Fov else 70
			camera.FieldOfView += (fovLobby - camera.FieldOfView) * math.min(1, dt * 10)
			return
		end

		if state.Reloading and not wasReloading then
			local defR = if state.DefId then Items.get(state.DefId) else nil
			reloadEmpty = state.InMag <= 0
			reloadDur = if defR then Items.reloadSeconds(defR, reloadEmpty) else 1.6
			reloadClock = 0
			CombatFX.reload(muzzlePos(), reloadEmpty)
		elseif (not state.Reloading) and wasReloading then
			reloadClock = 0
			reloadDur = 0
		end
		wasReloading = state.Reloading

		if sprinting and state.Reloading then
			Remotes.get(Config.Remotes.Combat):FireServer("ReloadCancel")
		end

		local def = if state.DefId then Items.get(state.DefId) else nil
		if fireHeld and def and def.Automatic and not sprinting then
			fireOnce()
		end
		recoil = math.max(0, recoil - dt * 8)
		local fovTarget = if ads then 50 elseif sprinting then Config.Sprint.Fov else 70
		camera.FieldOfView += (fovTarget - camera.FieldOfView) * math.min(1, dt * 10)
		if view.Parent ~= camera then
			attachView()
		end
		if view.Parent == camera then
			local adsOff = if ads
				then CFrame.new(0.15, -0.85, -1.15)
				else CFrame.new(0.55, -0.7, -1.5)
			local kick = CFrame.Angles(math.rad(recoil * 2), 0, 0)
			local reloadOff = CFrame.identity
			local magOff = CFrame.new(0, -0.22, 0.15)
			if swapping() and swapDur > 0 then
				-- Holster then draw: the gun dips out of view and comes back up.
				swapClock += dt
				local st = math.clamp(swapClock / swapDur, 0, 1)
				local dip = math.sin(st * math.pi)
				reloadOff = CFrame.new(0, -1.1 * dip, 0.25 * dip)
					* CFrame.Angles(math.rad(-40 * dip), 0, 0)
			end
			if state.Reloading and reloadDur > 0 then
				reloadClock += dt
				local t = math.clamp(reloadClock / reloadDur, 0, 1)
				local wave = math.sin(t * math.pi)
				reloadOff = CFrame.new(0, -0.12 * wave, 0.05 * wave)
					* CFrame.Angles(math.rad(18 * wave), 0, math.rad(-12 * wave))
				local drop = if t < 0.35
					then (t / 0.35) * 0.7
					elseif t < 0.7 then 0.7
					else (1 - t) / 0.3 * 0.7
				magOff = CFrame.new(0.05, -0.22 - drop, 0.15)
			end
			gun.CFrame = camera.CFrame * adsOff * kick * reloadOff
			mag.CFrame = gun.CFrame * magOff
			if def and def.Color then
				gun.Color = Color3.fromRGB(def.Color[1], def.Color[2], def.Color[3])
				local long = (def.W or 2) >= 4
				gun.Size = if long then Vector3.new(0.35, 0.3, 2.2) else Vector3.new(0.3, 0.28, 1.2)
			end
		end
	end)

	Remotes.get(Config.Remotes.Combat).OnClientEvent:Connect(function(kind: unknown, payload: any)
		if kind == "State" and type(payload) == "table" then
			state.Slot = if type(payload.Slot) == "string" then payload.Slot else state.Slot
			state.DefId = if type(payload.DefId) == "string" then payload.DefId else nil
			state.InMag = if type(payload.InMag) == "number" then payload.InMag else state.InMag
			state.Reserve = if type(payload.Reserve) == "number"
				then payload.Reserve
				else state.Reserve
			state.Reloading = payload.Reloading == true
			state.Guns = if type(payload.Guns) == "table" then payload.Guns else {}
			if type(payload.Swap) == "number" and payload.Swap > 0.05 then
				-- Server-confirmed draw (also covers a swap forced by dropping a gun).
				swapDur = Config.Weapons.SwapSeconds
				swapUntil = math.max(swapUntil, os.clock() + payload.Swap)
				if swapClock >= swapDur then
					swapClock = 0
				end
			end
			if state.Reloading then
				predictedReloadUntil = 0
			end
			refreshAmmo()
			attachView()
		elseif kind == "Shot" and type(payload) == "table" then
			if type(payload.InMag) == "number" then
				state.InMag = payload.InMag
			end
			if type(payload.Reserve) == "number" then
				state.Reserve = payload.Reserve
			end
			refreshAmmo()
			local k = payload.Kind
			if k == "Player" or k == "Dummy" or k == "Zombie" then
				local dmg = if type(payload.Damage) == "number" then payload.Damage else 0
				flash(
					(if payload.Head then "HEAD  " else "") .. tostring(dmg),
					if payload.Head
						then Color3.fromRGB(255, 210, 80)
						else Color3.fromRGB(230, 230, 200)
				)
			elseif k == "Friendly" then
				flash("FRIENDLY", Color3.fromRGB(120, 200, 140))
			elseif k == "Empty" then
				flash("EMPTY  ·  R to reload", Color3.fromRGB(220, 200, 120))
			end
		elseif kind == "Empty" then
			flash("EMPTY  ·  R to reload", Color3.fromRGB(220, 200, 120))
		end
	end)

	player:GetAttributeChangedSignal("ZE_InRaid"):Connect(function()
		if not inRaidNow() then
			stance = "Stand"
			sprinting = false
			ads = false
			player:SetAttribute("ZE_Stance", "Stand")
			local char = player.Character
			if char then
				poseCharacter(char, "Stand")
			end
		end
		refreshAmmo()
		attachView()
	end)
	player.CharacterAdded:Connect(function(newChar)
		waistBase = nil
		stance = "Stand"
		sprinting = false
		player:SetAttribute("ZE_Stance", "Stand")
		task.defer(function()
			if player.Character == newChar then
				poseCharacter(newChar, stance)
			end
		end)
	end)
end

return CombatClient
