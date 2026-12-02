--!strict
-- First-person combat client: viewmodel, ADS, fire/reload input, ammo HUD.
-- The server validates every shot; this only predicts the kick and ammo.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)
local MouseLock = require(ReplicatedStorage.Shared.MouseLock)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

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
	local state =
		{ Slot = "Secondary", DefId = nil :: string?, InMag = 0, Reserve = 0, Reloading = false }
	local fireHeld = false
	local lastLocalFire = 0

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
		Size = UDim2.fromOffset(280, 44),
		Visible = false,
		Text = "",
	}) :: TextLabel
	Instance.new("UICorner", ammo).CornerRadius = UDim.new(0, 8)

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

	local function inRaidNow(): boolean
		return player:GetAttribute("ZE_InRaid") == true
	end

	local function refreshAmmo()
		local show = inRaidNow() and state.DefId ~= nil
		ammo.Visible = show
		cross.Visible = show
		if not show then
			return
		end
		local def = Items.get(state.DefId :: string)
		local name = if def then def.Name else (state.DefId or "—")
		local suffix = if state.Reloading then "  RELOAD" elseif ads then "  ADS" else ""
		ammo.Text = `{name}   {state.InMag}/{state.Reserve}{suffix}`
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

	local function now(): number
		local ok, t = pcall(function()
			return workspace:GetServerTimeNow()
		end)
		if ok and type(t) == "number" then
			return t
		end
		return os.clock()
	end

	local function fireOnce()
		if not inRaidNow() or state.Reloading or not state.DefId or MouseLock.isFree() then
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
		if state.InMag <= 0 then
			flash("EMPTY  ·  R to reload", Color3.fromRGB(220, 200, 120))
			Remotes.get(Config.Remotes.Combat):FireServer("Reload")
			return
		end
		lastLocalFire = t
		state.InMag = math.max(0, state.InMag - 1)
		recoil += def.RecoilPitch or 1
		refreshAmmo()
		local cf = camera.CFrame
		local origin = cf.Position
		local look = cf.LookVector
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
	ctx.Parent = ReplicatedStorage
	local reloadAction = action(ctx, "Reload", Enum.KeyCode.R)
	local primaryAction = action(ctx, "Primary", Enum.KeyCode.One)
	local secondaryAction = action(ctx, "Secondary", Enum.KeyCode.Two)
	reloadAction.Pressed:Connect(function()
		Remotes.get(Config.Remotes.Combat):FireServer("Reload")
	end)
	primaryAction.Pressed:Connect(function()
		Remotes.get(Config.Remotes.Combat):FireServer("Select", "Primary")
	end)
	secondaryAction.Pressed:Connect(function()
		Remotes.get(Config.Remotes.Combat):FireServer("Select", "Secondary")
	end)

	UserInputService.InputBegan:Connect(function(input, sunk)
		if sunk or not inRaidNow() then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			fireHeld = true
			fireOnce()
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			ads = true
			refreshAmmo()
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			fireHeld = false
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			ads = false
			refreshAmmo()
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		local active = inRaidNow()
		if active ~= inRaid then
			inRaid = active
			ctx.Enabled = active
			if not active then
				ads = false
				fireHeld = false
				camera.FieldOfView = 70
				view.Parent = nil
				ammo.Visible = false
				cross.Visible = false
			else
				attachView()
				refreshAmmo()
			end
		end
		if not active then
			return
		end
		local def = if state.DefId then Items.get(state.DefId) else nil
		if fireHeld and def and def.Automatic then
			fireOnce()
		end
		recoil = math.max(0, recoil - dt * 8)
		local fovTarget = if ads then 50 else 70
		camera.FieldOfView += (fovTarget - camera.FieldOfView) * math.min(1, dt * 10)
		if view.Parent ~= camera then
			attachView()
		end
		if view.Parent == camera then
			local adsOff = if ads
				then CFrame.new(0.15, -0.85, -1.15)
				else CFrame.new(0.55, -0.7, -1.5)
			local kick = CFrame.Angles(math.rad(recoil * 2), 0, 0)
			gun.CFrame = camera.CFrame * adsOff * kick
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
		refreshAmmo()
		attachView()
	end)
end

return CombatClient
