--!strict
-- RaidSession records. Written by the lobby before a real teleport; read by the
-- raid server. Teleport data is only a RaidId hint. Memory fallback for Studio.
local DataStoreService = game:GetService("DataStoreService")

local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local ProfileSchema = require(game:GetService("ReplicatedStorage").Shared.ProfileSchema)
local RaidOutcome = require(game:GetService("ReplicatedStorage").Shared.RaidOutcome)

local SessionStore = {}

export type Status = "Pending" | "Raiding" | "Extracted" | "Dead" | "Recovered"

export type PlayerRecord = {
	UserId: number,
	Gear: { any },
	Loadout: ProfileSchema.Loadout,
	Insured: { string },
	PaidInsurance: number,
	Status: Status,
	Looted: { string },
	StashRevision: number,
	PartyId: number,
	InsuranceSettled: boolean?,
}

export type Session = {
	RaidId: string,
	Status: "Pending" | "Active" | "Closed",
	ReservedServerId: string?,
	StartedAt: number,
	Players: { [string]: PlayerRecord },
}

local memory: { [string]: Session } = {}
local store: DataStore? = nil
local apiTried = false
local apiDenied = false
local warnedMemory = false

local function noteApiDenied(err: any)
	apiDenied = true
	store = nil
	if not warnedMemory then
		warnedMemory = true
		warn(
			"[ZE] DataStore unavailable (Studio API access is off). Raid sessions are in-memory only. Enable Game Settings → Security → Studio Access to API Services to persist."
		)
		if err ~= nil then
			warn("[ZE] DataStore error was:", err)
		end
	end
end

local function getStore(): DataStore?
	if apiDenied then
		return nil
	end
	if apiTried then
		return store
	end
	apiTried = true
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.Save.RaidStoreName)
	end)
	if ok and result then
		store = result
		return result
	end
	noteApiDenied(result)
	return nil
end

local function keyOf(raidId: string): string
	return "raid_" .. raidId
end

function SessionStore.uid(userId: number): string
	return tostring(userId)
end

function SessionStore.write(session: Session): boolean
	memory[session.RaidId] = session
	local ds = getStore()
	if not ds then
		return true
	end
	local ok, err = pcall(function()
		ds:SetAsync(keyOf(session.RaidId), session)
	end)
	if not ok then
		noteApiDenied(err)
		return true -- kept in memory
	end
	return true
end

function SessionStore.read(raidId: string): Session?
	if memory[raidId] then
		return memory[raidId]
	end
	local ds = getStore()
	if not ds then
		return nil
	end
	local ok, result = pcall(function()
		return ds:GetAsync(keyOf(raidId))
	end)
	if ok and type(result) == "table" and type(result.RaidId) == "string" then
		memory[raidId] = result
		return result
	end
	if not ok then
		noteApiDenied(result)
	end
	return nil
end

function SessionStore.mark(raidId: string, userId: number, status: Status, looted: { string }?)
	local session = SessionStore.read(raidId)
	if not session then
		return
	end
	local rec = session.Players[SessionStore.uid(userId)]
	if rec then
		rec.Status = status
		if looted then
			rec.Looted = looted
		end
	end
	local allDone = true
	for _, r in session.Players do
		if r.Status == "Pending" or r.Status == "Raiding" then
			allDone = false
			break
		end
	end
	if allDone then
		session.Status = "Closed"
	end
	SessionStore.write(session)
end

function SessionStore.cloneGear(gear: { any }): { any }
	local out = {}
	for _, e in gear do
		table.insert(out, RaidOutcome.cloneEntry(e))
	end
	return out
end

return SessionStore
