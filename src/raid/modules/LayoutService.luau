--!strict
-- Hand-placed buildings. In edit mode Luke drags copies of his building Models into
-- Workspace.Layout.Lobby / Workspace.Layout.Raid; the server then uses them in place.
-- Workspace.Layout.Guides (synced by Rojo, outlines of roads, extracts, spawns, stations)
-- only exists to help placement and is destroyed when the server starts.
local Workspace = game:GetService("Workspace")

local LayoutService = {}

local function walk(inst: Instance, out: { Model })
	for _, ch in inst:GetChildren() do
		if ch:IsA("Model") then
			if ch:FindFirstChildWhichIsA("BasePart", true) then
				table.insert(out, ch)
			else
				warn("[ZE] Layout: '" .. ch:GetFullName() .. "' has no parts; ignored")
			end
		elseif ch:IsA("Folder") then
			walk(ch, out)
		end
	end
end

-- Every Model under Workspace.Layout.<kind> ("Lobby" or "Raid"), through subfolders but not
-- into other Models, in a stable order.
function LayoutService.models(kind: string): { Model }
	local out: { Model } = {}
	local root = Workspace:FindFirstChild("Layout")
	local folder = root and root:FindFirstChild(kind)
	if folder then
		walk(folder, out)
	end
	table.sort(out, function(a, b)
		return a:GetFullName() < b:GetFullName()
	end)
	return out
end

function LayoutService.hideGuides()
	local root = Workspace:FindFirstChild("Layout")
	local guides = root and root:FindFirstChild("Guides")
	if guides then
		guides:Destroy()
	end
end

return LayoutService
