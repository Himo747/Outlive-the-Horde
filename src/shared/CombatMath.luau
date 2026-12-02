--!strict
-- Hitscan math (pure; unit-tested). Lag compensation uses historical AABBs
-- instead of moving live characters.
local CombatMath = {}

export type Box = {
	Id: string,
	Kind: "Head" | "Body",
	Cf: { X: number, Y: number, Z: number, RX: number, RY: number, RZ: number },
	Size: { X: number, Y: number, Z: number },
}
export type Hit = { Id: string, Kind: "Head" | "Body", T: number }

local function cross(
	ax: number,
	ay: number,
	az: number,
	bx: number,
	by: number,
	bz: number
): (number, number, number)
	return ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx
end

-- Ray vs oriented AABB. `cf` is centre + rotation (radians, YXZ). Returns entry t or nil.
function CombatMath.rayAabb(
	ox: number,
	oy: number,
	oz: number,
	dx: number,
	dy: number,
	dz: number,
	cx: number,
	cy: number,
	cz: number,
	rx: number,
	ry: number,
	rz: number,
	sx: number,
	sy: number,
	sz: number,
	maxT: number
): number?
	-- Build rotation columns (YXZ, same as CFrame.Angles)
	local cxr, sxr = math.cos(rx), math.sin(rx)
	local cyr, syr = math.cos(ry), math.sin(ry)
	local czr, szr = math.cos(rz), math.sin(rz)
	-- R = Ry * Rx * Rz columns
	local r00 = cyr * czr + syr * sxr * szr
	local r01 = cyr * szr - syr * sxr * czr
	local r02 = -syr * cxr
	local r10 = -cxr * szr
	local r11 = cxr * czr
	local r12 = sxr
	local r20 = syr * czr - cyr * sxr * szr
	local r21 = syr * szr + cyr * sxr * czr
	local r22 = cyr * cxr

	-- Inverse rotation = transpose; move ray into box space
	local tx, ty, tz = ox - cx, oy - cy, oz - cz
	local lx = tx * r00 + ty * r10 + tz * r20
	local ly = tx * r01 + ty * r11 + tz * r21
	local lz = tx * r02 + ty * r12 + tz * r22
	local ldx = dx * r00 + dy * r10 + dz * r20
	local ldy = dx * r01 + dy * r11 + dz * r21
	local ldz = dx * r02 + dy * r12 + dz * r22

	local tmin, tmax = 0, maxT
	local function slab(p: number, d: number, half: number): boolean
		if math.abs(d) < 1e-8 then
			return math.abs(p) <= half
		end
		local inv = 1 / d
		local t1 = (-half - p) * inv
		local t2 = (half - p) * inv
		if t1 > t2 then
			local tmp = t1
			t1 = t2
			t2 = tmp
		end
		if t1 > tmin then
			tmin = t1
		end
		if t2 < tmax then
			tmax = t2
		end
		return tmin <= tmax
	end
	if not slab(lx, ldx, sx / 2) then
		return nil
	end
	if not slab(ly, ldy, sy / 2) then
		return nil
	end
	if not slab(lz, ldz, sz / 2) then
		return nil
	end
	if tmin < 0 or tmin > maxT then
		if tmax >= 0 and tmax <= maxT and tmin < 0 then
			return 0 -- started inside
		end
		return nil
	end
	return tmin
end

function CombatMath.firstHit(
	ox: number,
	oy: number,
	oz: number,
	dx: number,
	dy: number,
	dz: number,
	range: number,
	boxes: { Box }
): Hit?
	local best: Hit? = nil
	for _, b in boxes do
		local t = CombatMath.rayAabb(
			ox,
			oy,
			oz,
			dx,
			dy,
			dz,
			b.Cf.X,
			b.Cf.Y,
			b.Cf.Z,
			b.Cf.RX,
			b.Cf.RY,
			b.Cf.RZ,
			b.Size.X,
			b.Size.Y,
			b.Size.Z,
			range
		)
		if t ~= nil then
			if best == nil or t < best.T or (t == best.T and b.Kind == "Head") then
				best = { Id = b.Id, Kind = b.Kind, T = t }
			end
		end
	end
	return best
end

function CombatMath.normalize(x: number, y: number, z: number): (number, number, number, number)
	local m = math.sqrt(x * x + y * y + z * z)
	if m < 1e-8 then
		return 0, 0, -1, 0
	end
	return x / m, y / m, z / m, m
end

-- Deterministic spread: rotate `dir` by `degrees` using a 0..1 seed pair.
function CombatMath.spread(
	dx: number,
	dy: number,
	dz: number,
	degrees: number,
	u: number,
	v: number
): (number, number, number)
	if degrees <= 0 then
		return CombatMath.normalize(dx, dy, dz)
	end
	dx, dy, dz = CombatMath.normalize(dx, dy, dz)
	-- Build an orthonormal basis around dir
	local ux, uy, uz = 0, 1, 0
	if math.abs(dy) > 0.9 then
		ux, uy, uz = 1, 0, 0
	end
	local bx, by, bz = cross(dx, dy, dz, ux, uy, uz)
	bx, by, bz = CombatMath.normalize(bx, by, bz)
	local cx, cy, cz = cross(dx, dy, dz, bx, by, bz)
	local radius = math.rad(degrees) * math.sqrt(u)
	local theta = v * math.pi * 2
	local ox = math.cos(theta) * radius
	local oy = math.sin(theta) * radius
	return CombatMath.normalize(
		dx + bx * ox + cx * oy,
		dy + by * ox + cy * oy,
		dz + bz * ox + cz * oy
	)
end

function CombatMath.armorMul(hasArmor: boolean, kind: "Head" | "Body"): number
	if not hasArmor then
		return 1
	end
	return if kind == "Head" then 0.9 else 0.65
end

return table.freeze(CombatMath)
