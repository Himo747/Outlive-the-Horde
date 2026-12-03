--!strict
-- Crouch / prone movement, camera, hip, and accuracy. Pure logic; no engine.
export type Name = "Stand" | "Crouch" | "Prone"
export type Clearance = "none" | "crouch" | "stand"

export type Config = {
	WalkSpeed: number,
	SprintSpeed: number,
	CrouchSpeed: number,
	ProneSpeed: number,
	CrouchCameraY: number,
	ProneCameraY: number,
	CrouchHipMul: number,
	ProneHipMul: number,
	CrouchSpreadMul: number,
	ProneSpreadMul: number,
	StandClearance: number,
	CrouchClearance: number,
}

local Stance = {}

function Stance.parse(v: unknown): Name?
	if v == "Stand" then
		return "Stand"
	elseif v == "Crouch" then
		return "Crouch"
	elseif v == "Prone" then
		return "Prone"
	end
	return nil
end

function Stance.of(v: unknown): Name
	if v == "Crouch" then
		return "Crouch"
	elseif v == "Prone" then
		return "Prone"
	end
	return "Stand"
end

function Stance.toggleCrouch(current: Name): Name
	if current == "Crouch" then
		return "Stand"
	end
	return "Crouch"
end

function Stance.toggleProne(current: Name): Name
	if current == "Prone" then
		return "Stand"
	end
	return "Prone"
end

function Stance.canSprint(stance: Name): boolean
	return stance == "Stand"
end

function Stance.walkSpeed(stance: Name, sprinting: boolean, cfg: Config): number
	if stance == "Prone" then
		return cfg.ProneSpeed
	end
	if stance == "Crouch" then
		return cfg.CrouchSpeed
	end
	if sprinting then
		return cfg.SprintSpeed
	end
	return cfg.WalkSpeed
end

function Stance.maxSpeed(stance: Name, cfg: Config): number
	if stance == "Prone" then
		return cfg.ProneSpeed
	end
	if stance == "Crouch" then
		return cfg.CrouchSpeed
	end
	return cfg.SprintSpeed
end

function Stance.spreadMul(stance: Name, cfg: Config): number
	if stance == "Prone" then
		return cfg.ProneSpreadMul
	end
	if stance == "Crouch" then
		return cfg.CrouchSpreadMul
	end
	return 1
end

function Stance.cameraY(stance: Name, cfg: Config): number
	if stance == "Prone" then
		return cfg.ProneCameraY
	end
	if stance == "Crouch" then
		return cfg.CrouchCameraY
	end
	return 0
end

function Stance.hipHeight(stance: Name, rest: number, cfg: Config): number
	if stance == "Prone" then
		return rest * cfg.ProneHipMul
	end
	if stance == "Crouch" then
		return rest * cfg.CrouchHipMul
	end
	return rest
end

function Stance.needsClearance(from: Name, to: Name): Clearance
	if to == "Stand" then
		return if from == "Stand" then "none" else "stand"
	end
	if to == "Crouch" then
		return if from == "Prone" then "crouch" else "none"
	end
	return "none"
end

function Stance.clearanceHeight(kind: Clearance, cfg: Config): number
	if kind == "stand" then
		return cfg.StandClearance
	end
	if kind == "crouch" then
		return cfg.CrouchClearance
	end
	return 0
end

function Stance.waistTilt(stance: Name): (number, number)
	-- pitch (rad), forward offset
	if stance == "Prone" then
		return math.rad(78), 1.1
	end
	if stance == "Crouch" then
		return math.rad(18), 0.15
	end
	return 0, 0
end

return Stance
