-- Loads src/shared modules under lune (they use `require(script.Parent.X)` for Rojo): a fake
-- parent folder gives them the same requires. Run from the project root.
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local parent: { [string]: any } = {}
local function loadShared(name: string): any
	if parent[name] ~= nil then
		return parent[name]
	end
	parent[name] = false -- cycle guard
	local src = fs.readFile("src/shared/" .. name .. ".luau")
	local fn = luau.load(src, {
		debugName = name,
		environment = {
			require = function(target: any): any
				if type(target) == "string" then
					error("unexpected string require in " .. name .. ": " .. target)
				end
				return target
			end,
			script = { Parent = parent },
			table = table,
			math = math,
			string = string,
			pairs = pairs,
			ipairs = ipairs,
			tostring = tostring,
			tonumber = tonumber,
			type = type,
			typeof = typeof,
			assert = assert,
			error = error,
			print = print,
			select = select,
			pcall = pcall,
			xpcall = xpcall,
			setmetatable = setmetatable,
			getmetatable = getmetatable,
			rawget = rawget,
			rawset = rawset,
			next = next,
			unpack = table.unpack,
			tick = os.clock,
			os = os,
			_G = {},
		} :: any,
	})
	local result = fn()
	parent[name] = result
	return result
end

return loadShared
