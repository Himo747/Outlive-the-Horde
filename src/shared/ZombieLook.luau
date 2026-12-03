--!strict
-- R15-proportioned zombie bodies. Official free Roblox classic clothing
-- (creator Roblox, price 0, checked 2026-12-02). Procedural lurch + red eyes.
local Players = game:GetService("Players")

local ZombieLook = {}

export type Joint = { Motor: Motor6D, C0: CFrame }
export type Joints = { [string]: Joint }

export type Variant = {
	Name: string,
	Shirt: number,
	Pants: number,
	Skin: Color3,
	ShirtTint: Color3?,
}

-- Official Roblox catalog items, IsForSale / price 0, checked 2026-12-02.
ZombieLook.Variants = {
	{
		Name = "Woods",
		Shirt = 382538059, -- Green Jersey
		Pants = 144076760, -- Dark Green Jeans
		Skin = Color3.fromRGB(110, 124, 86),
	},
	{
		Name = "Torn",
		Shirt = 144076436, -- Grey Striped Shirt with Denim Jacket
		Pants = 398635338, -- Ripped Skater Pants
		Skin = Color3.fromRGB(96, 108, 78),
	},
	{
		Name = "Rider",
		Shirt = 144076358, -- Blue and Black Motorcycle Shirt
		Pants = 382537569, -- Black Jeans
		Skin = Color3.fromRGB(122, 130, 92),
	},
	{
		Name = "Jacket",
		Shirt = 607785314, -- ROBLOX Jacket
		Pants = 398633812, -- Black Jeans with White Shoes
		Skin = Color3.fromRGB(88, 102, 72),
	},
} :: { Variant }

function ZombieLook.pick(): Variant
	return ZombieLook.Variants[math.random(1, #ZombieLook.Variants)]
end

function ZombieLook.cacheJoints(model: Model): Joints
	local joints: Joints = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") then
			joints[d.Name] = { Motor = d, C0 = d.C0 }
		end
	end
	return joints
end

local function paint(part: BasePart, color: Color3)
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.CastShadow = true
end

local function part(
	model: Model,
	name: string,
	size: Vector3,
	color: Color3,
	collide: boolean
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Massless = name ~= "HumanoidRootPart"
	p.CanCollide = collide
	p.CanQuery = true
	p.CanTouch = false
	p.Anchored = false
	paint(p, color)
	p.Parent = model
	return p
end

local function joint(name: string, a: BasePart, b: BasePart, c0: CFrame, c1: CFrame): Motor6D
	local m = Instance.new("Motor6D")
	m.Name = name
	m.Part0 = a
	m.Part1 = b
	m.C0 = c0
	m.C1 = c1
	m.Parent = a
	return m
end

function ZombieLook.addEyes(head: BasePart)
	for _, side in { -0.28, 0.28 } do
		local eye = Instance.new("Part")
		eye.Name = "Eye"
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.new(0.18, 0.18, 0.18)
		eye.Color = Color3.fromRGB(180, 20, 16)
		eye.Material = Enum.Material.Neon
		eye.Massless = true
		eye.CanCollide = false
		eye.CanQuery = false
		eye.CanTouch = false
		eye.CastShadow = false
		eye.Anchored = false
		eye.Parent = head
		local w = Instance.new("Weld")
		w.Part0 = head
		w.Part1 = eye
		w.C0 = CFrame.new(side, 0.12, -0.52)
		w.Parent = eye
	end
end

function ZombieLook.stripAnimate(model: Model)
	local animate = model:FindFirstChild("Animate")
	if animate then
		animate:Destroy()
	end
	for _, d in model:GetDescendants() do
		if d:IsA("LocalScript") or (d:IsA("Script") and d.Name == "Animate") then
			d:Destroy()
		end
	end
end

local function fallback(at: CFrame, variant: Variant): Model
	local m = Instance.new("Model")
	m.Name = "Zombie"
	local skin = variant.Skin
	local cloth = Color3.fromRGB(
		math.clamp(math.floor(skin.R * 255 * 0.55), 20, 80),
		math.clamp(math.floor(skin.G * 255 * 0.6), 30, 90),
		math.clamp(math.floor(skin.B * 255 * 0.45), 16, 70)
	)
	local root = part(m, "HumanoidRootPart", Vector3.new(2, 2, 1), skin, true)
	root.CFrame = at
	root.Transparency = 1
	local lower = part(m, "LowerTorso", Vector3.new(1.8, 0.4, 1), cloth, false)
	local upper = part(m, "UpperTorso", Vector3.new(1.9, 1.6, 1), cloth, false)
	local head = part(m, "Head", Vector3.new(1.2, 1.2, 1.2), skin, false)
	local lua = part(m, "LeftUpperArm", Vector3.new(0.85, 1.25, 0.85), skin, false)
	local lla = part(m, "LeftLowerArm", Vector3.new(0.75, 1.15, 0.75), skin, false)
	local lh = part(m, "LeftHand", Vector3.new(0.7, 0.35, 0.7), skin, false)
	local rua = part(m, "RightUpperArm", Vector3.new(0.85, 1.25, 0.85), skin, false)
	local rla = part(m, "RightLowerArm", Vector3.new(0.75, 1.15, 0.75), skin, false)
	local rh = part(m, "RightHand", Vector3.new(0.7, 0.35, 0.7), skin, false)
	local lul = part(m, "LeftUpperLeg", Vector3.new(0.9, 1.35, 0.9), cloth, false)
	local lll = part(m, "LeftLowerLeg", Vector3.new(0.8, 1.35, 0.8), cloth, false)
	local lf = part(m, "LeftFoot", Vector3.new(0.9, 0.35, 1), cloth, false)
	local rul = part(m, "RightUpperLeg", Vector3.new(0.9, 1.35, 0.9), cloth, false)
	local rll = part(m, "RightLowerLeg", Vector3.new(0.8, 1.35, 0.8), cloth, false)
	local rf = part(m, "RightFoot", Vector3.new(0.9, 0.35, 1), cloth, false)

	joint("Root", root, lower, CFrame.new(0, -1, 0), CFrame.new(0, 0.2, 0))
	joint("Waist", lower, upper, CFrame.new(0, 0.2, 0), CFrame.new(0, -0.8, 0))
	joint("Neck", upper, head, CFrame.new(0, 0.85, 0), CFrame.new(0, -0.6, 0))
	joint("LeftShoulder", upper, lua, CFrame.new(-1.4, 0.55, 0), CFrame.new(0, 0.45, 0))
	joint("LeftElbow", lua, lla, CFrame.new(0, -0.65, 0), CFrame.new(0, 0.5, 0))
	joint("LeftWrist", lla, lh, CFrame.new(0, -0.6, 0), CFrame.new(0, 0.15, 0))
	joint("RightShoulder", upper, rua, CFrame.new(1.4, 0.55, 0), CFrame.new(0, 0.45, 0))
	joint("RightElbow", rua, rla, CFrame.new(0, -0.65, 0), CFrame.new(0, 0.5, 0))
	joint("RightWrist", rla, rh, CFrame.new(0, -0.6, 0), CFrame.new(0, 0.15, 0))
	joint("LeftHip", lower, lul, CFrame.new(-0.5, -0.2, 0), CFrame.new(0, 0.6, 0))
	joint("LeftKnee", lul, lll, CFrame.new(0, -0.7, 0), CFrame.new(0, 0.6, 0))
	joint("LeftAnkle", lll, lf, CFrame.new(0, -0.7, 0), CFrame.new(0, 0.15, 0))
	joint("RightHip", lower, rul, CFrame.new(0.5, -0.2, 0), CFrame.new(0, 0.6, 0))
	joint("RightKnee", rul, rll, CFrame.new(0, -0.7, 0), CFrame.new(0, 0.6, 0))
	joint("RightAnkle", rll, rf, CFrame.new(0, -0.7, 0), CFrame.new(0, 0.15, 0))

	ZombieLook.addEyes(head)
	local hum = Instance.new("Humanoid")
	hum.DisplayName = "Zombie"
	hum.RigType = Enum.HumanoidRigType.R15
	hum.Parent = m
	m.PrimaryPart = root
	return m
end

local function fromDescription(at: CFrame, variant: Variant): Model?
	local desc = Instance.new("HumanoidDescription")
	desc.HeadColor = variant.Skin
	desc.TorsoColor = variant.Skin
	desc.LeftArmColor = variant.Skin
	desc.RightArmColor = variant.Skin
	desc.LeftLegColor = variant.Skin
	desc.RightLegColor = variant.Skin
	desc.Shirt = variant.Shirt
	desc.Pants = variant.Pants
	desc.Face = 0
	desc.Head = 0
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
	end)
	desc:Destroy()
	if not ok or typeof(model) ~= "Instance" or not (model :: Instance):IsA("Model") then
		return nil
	end
	local m = model :: Model
	m:PivotTo(at)
	ZombieLook.stripAnimate(m)
	local head = m:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		ZombieLook.addEyes(head)
		head.Color = variant.Skin
	end
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			-- Keep catalog clothing; only paint unclothed skin-like parts if needed.
			d.CanTouch = false
			if d.Name == "HumanoidRootPart" then
				d.CanCollide = true
				d.Transparency = 1
			else
				-- Visible body parts (head, limbs, torso) are the hitboxes.
				d.CanCollide = false
				d.CanQuery = true
			end
		end
	end
	return m
end

function ZombieLook.build(
	parent: Instance,
	at: CFrame,
	variant: Variant,
	scale: number
): (Model, Humanoid, BasePart, Joints)
	local described = fromDescription(at, variant)
	local m: Model
	if described then
		m = described
	else
		m = fallback(at, variant)
		m:PivotTo(at)
	end
	m.Name = "Zombie"
	m.Parent = parent
	if scale ~= 1 then
		pcall(function()
			m:ScaleTo(scale)
		end)
	end
	local existing = m:FindFirstChildOfClass("Humanoid")
	local hum: Humanoid
	if existing then
		hum = existing
	else
		hum = Instance.new("Humanoid")
		hum.RigType = Enum.HumanoidRigType.R15
		hum.Parent = m
	end
	hum.DisplayName = "Zombie"
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.MaxHealth = 80
	hum.Health = 80
	hum.JumpPower = 0
	hum.JumpHeight = 0
	hum.AutoRotate = true
	hum.RequiresNeck = false
	pcall(function()
		hum.AutomaticScalingEnabled = false
	end)
	local rootInst = m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart
	if not (rootInst and rootInst:IsA("BasePart")) then
		error("zombie missing root")
	end
	local root = rootInst
	m.PrimaryPart = root
	if hum.HipHeight < 0.5 then
		hum.HipHeight = 2
	end
	return m, hum, root, ZombieLook.cacheJoints(m)
end

function ZombieLook.animate(joints: Joints, t: number, moving: boolean, speed: number)
	local walk = if moving then math.clamp(speed, 0.6, 1.4) else 0
	local swing = math.sin(t * 6.2 * (if walk > 0 then walk else 0.25))
		* (if walk > 0 then 0.7 else 0.04)
	local limp = math.sin(t * 6.2 * (if walk > 0 then walk else 0.25) + 0.45)
		* (if walk > 0 then 0.85 else 0.04)
	local hunch = 0.28
	local function set(name: string, extra: CFrame)
		local j = joints[name]
		if j then
			j.Motor.C0 = j.C0 * extra
		end
	end
	set("Waist", CFrame.Angles(hunch + limp * 0.08, swing * 0.12, 0))
	set("Root", CFrame.Angles(hunch * 0.25, 0, 0))
	set("Neck", CFrame.Angles(-0.1 + limp * 0.06, -swing * 0.2, 0))
	set("LeftHip", CFrame.Angles(limp, 0, 0))
	set("RightHip", CFrame.Angles(-swing, 0, 0))
	set("LeftKnee", CFrame.Angles(-math.abs(limp) * 0.6, 0, 0))
	set("RightKnee", CFrame.Angles(-math.abs(swing) * 0.6, 0, 0))
	set("LeftShoulder", CFrame.Angles(-swing * 0.7, 0, -0.15))
	set("RightShoulder", CFrame.Angles(limp * 0.7, 0, 0.15))
	set("LeftElbow", CFrame.Angles(-0.4 - math.abs(swing) * 0.2, 0, 0))
	set("RightElbow", CFrame.Angles(-0.4 - math.abs(limp) * 0.2, 0, 0))
end

function ZombieLook.ragdoll(model: Model, joints: Joints)
	for _, j in joints do
		j.Motor.Enabled = false
	end
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") then
			d.Enabled = false
		elseif d:IsA("BasePart") then
			d.Anchored = false
			if d.Name ~= "HumanoidRootPart" and d.Name ~= "Eye" then
				d.CanCollide = true
			end
		end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = 0
		hum.PlatformStand = true
		hum.AutoRotate = false
	end
end

return ZombieLook
