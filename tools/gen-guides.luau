-- Regenerates assets/guides/*.model.json (Workspace.Layout.Guides) from Config / RaidLayout.
-- Run from the project root:  lune run tools/gen-guides   (check.sh does this for you).
local fs = require("@lune/fs")
local loadShared: (string) -> any = require("./loader")

local Config = loadShared("Config")
local _ = loadShared("RaidLayout") -- dependency of LayoutGuides (the loader needs it loaded first)
local LayoutGuides = loadShared("LayoutGuides")

local function num(n: number): string
	local s = string.format("%.3f", n)
	s = string.gsub(s, "0+$", "")
	s = string.gsub(s, "%.$", "")
	if s == "-0" or s == "" then
		return "0"
	end
	return s
end

local function vec(a: number, b: number, c: number): string
	return "[" .. num(a) .. "," .. num(b) .. "," .. num(c) .. "]"
end

local function part(g: any): string
	local color = g.Color
	local props = {
		'"Anchored":true',
		'"CanCollide":false',
		'"CanQuery":false',
		'"CanTouch":false',
		'"CastShadow":false',
		'"Locked":true',
		'"Material":"' .. (if g.Neon then "Neon" else "SmoothPlastic") .. '"',
		'"Size":' .. vec(g.SX, g.SY, g.SZ),
		'"Color":' .. vec(color[1] / 255, color[2] / 255, color[3] / 255),
		'"Transparency":' .. num(g.Alpha),
	}
	if g.Kind == "Disc" then
		table.insert(props, '"Shape":"Cylinder"')
		-- Cylinders run along their X axis: turn it to point up so the disc lies flat.
		table.insert(
			props,
			'"CFrame":[' .. num(g.X) .. "," .. num(g.Y) .. "," .. num(g.Z) .. ",0,-1,0,1,0,0,0,0,1]"
		)
	else
		table.insert(
			props,
			'"CFrame":[' .. num(g.X) .. "," .. num(g.Y) .. "," .. num(g.Z) .. ",1,0,0,0,1,0,0,0,1]"
		)
	end
	return '{"Name":'
		.. string.format("%q", g.Name)
		.. ',"ClassName":"Part","Properties":{'
		.. table.concat(props, ",")
		.. "}}"
end

local function folder(name: string, guides: { any }): string
	local parts = {}
	for _, g in guides do
		table.insert(parts, part(g))
	end
	return '{"Name":'
		.. string.format("%q", name)
		.. ',"ClassName":"Folder","Children":[\n'
		.. table.concat(parts, ",\n")
		.. "\n]}"
end

local function write(path: string, folders: { string })
	local text = '{"ClassName":"Folder","Children":[\n' .. table.concat(folders, ",\n") .. "\n]}\n"
	fs.writeFile(path, text)
	print("wrote " .. path)
end

local offset = Config.Raid.InPlaceOffset
fs.writeDir("assets/guides")
-- Lobby place: the courtyard at the origin, plus the in-place Studio raid shifted on Z.
write("assets/guides/lobby-place.model.json", {
	folder("Lobby", LayoutGuides.lobby()),
	folder("Raid (in-place, +" .. offset .. " Z)", LayoutGuides.raid(0, offset)),
})
-- Raid place: the raid map at the origin.
write("assets/guides/raid-place.model.json", {
	folder("Raid", LayoutGuides.raid(0, 0)),
})
