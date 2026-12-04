--!strict
-- Session-locked profiles. DataStore when API services are on; in-memory fallback in Studio
-- (unpublished / access off) so Play Solo still works. UpdateAsync transforms never yield.
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Config = require(game:GetService("ReplicatedStorage").Shared.Config)

local SaveService = {}

export type Mode = "DataStore" | "Memory"
export type Session = {
	Key: string,
	Mode: Mode,
	Data: any,
	Closed: boolean,
	JobId: string,
}

local memory: { [string]: { Data: any, LockJob: string, LockAt: number } } = {}
local store: DataStore? = nil
local apiTried = false
local apiDenied = false
local warnedMemory = false
local jobId = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)

local function noteApiDenied(err: any)
	apiDenied = true
	store = nil
	if not warnedMemory then
		warnedMemory = true
		warn(
			"[ZE] DataStore unavailable (Studio API access is off). Profiles are in-memory only this session. Enable Game Settings → Security → Studio Access to API Services to persist."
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
		return DataStoreService:GetDataStore(Config.Save.StoreName)
	end)
	if ok and result then
		store = result
		return result
	end
	noteApiDenied(result)
	return nil
end

function SaveService.getMode(): Mode
	return if getStore() then "DataStore" else "Memory"
end

function SaveService.getJobId(): string
	return jobId
end

local function newSession(key: string, mode: Mode, data: any): Session
	return { Key = key, Mode = mode, Data = data, Closed = false, JobId = jobId }
end

function SaveService.open(key: string, default: any, sanitize: (any) -> any): Session
	local ds = getStore()
	if not ds then
		local slot = memory[key]
		local data = sanitize(if slot then slot.Data else default)
		memory[key] = { Data = data, LockJob = jobId, LockAt = os.clock() }
		return newSession(key, "Memory", data)
	end
	local loaded: any = default
	local ok, err = pcall(function()
		ds:UpdateAsync(key, function(old)
			loaded = sanitize(if old ~= nil then old else default)
			return loaded
		end)
	end)
	if not ok then
		noteApiDenied(err)
		local data = sanitize(default)
		memory[key] = { Data = data, LockJob = jobId, LockAt = os.clock() }
		return newSession(key, "Memory", data)
	end
	return newSession(key, "DataStore", loaded)
end

function SaveService.commit(session: Session, data: any, release: boolean): boolean
	if session.Closed then
		return false
	end
	session.Data = data
	if session.Mode == "Memory" then
		memory[session.Key] = { Data = data, LockJob = jobId, LockAt = os.clock() }
		if release then
			session.Closed = true
		end
		return true
	end
	local ds = getStore()
	if not ds then
		return false
	end
	local ok, err = pcall(function()
		ds:SetAsync(session.Key, data)
	end)
	if not ok then
		noteApiDenied(err)
		memory[session.Key] = { Data = data, LockJob = jobId, LockAt = os.clock() }
		session.Mode = "Memory"
		if release then
			session.Closed = true
		end
		return true
	end
	if release then
		session.Closed = true
	end
	return true
end

if RunService:IsStudio() and SaveService.getMode() == "Memory" then
	print("[ZE] Studio: profiles are in-memory (enable API Services + publish to persist)")
end

return SaveService
