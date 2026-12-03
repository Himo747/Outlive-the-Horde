--!strict
-- Looping lobby piano (AudioPlayer -> AudioDeviceOutput under SoundService).
-- Fades out when a raid starts (teleport or in-place) and resumes on return.
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")

local Audio = require(script.Parent.Audio)
local Config = require(script.Parent.Config)

local LobbyMusic = {}

local function playlist(): { number }
	local ids = { Config.Audio.LobbyMusic }
	for _, id in Config.Audio.LobbyMusicFallbacks do
		table.insert(ids, id)
	end
	return ids
end

local function fade(player: AudioPlayer, target: number, seconds: number)
	local start = player.Volume
	if seconds <= 0 then
		player.Volume = target
		return
	end
	local t0 = os.clock()
	while player.Parent and math.abs(player.Volume - target) > 0.01 do
		local a = math.clamp((os.clock() - t0) / seconds, 0, 1)
		player.Volume = start + (target - start) * a
		if a >= 1 then
			break
		end
		task.wait(0.03)
	end
	if player.Parent then
		player.Volume = target
	end
end

function LobbyMusic.start()
	Audio.start()
	local player = Players.LocalPlayer
	local ids = playlist()
	local index = 1
	local fadeToken = 0
	local desired = true

	local folder = Instance.new("Folder")
	folder.Name = "ZE_LobbyMusic"
	folder.Parent = SoundService

	local output = Instance.new("AudioDeviceOutput")
	output.Name = "Output"
	output.Parent = folder

	local ap = Instance.new("AudioPlayer")
	ap.Name = "Piano"
	ap.AutoLoad = true
	ap.Looping = true
	ap.Volume = 0
	ap.Parent = folder

	local wire = Instance.new("Wire")
	wire.SourceInstance = ap
	wire.TargetInstance = output
	wire.Parent = folder

	local function inRaidNow(): boolean
		return player:GetAttribute("ZE_InRaid") == true
	end

	local function tryLoad(id: number): boolean
		ap.Asset = "rbxassetid://" .. tostring(id)
		local deadline = os.clock() + 6
		while os.clock() < deadline do
			if ap.IsReady and ap.TimeLength > 0 then
				return true
			end
			task.wait(0.15)
		end
		return ap.IsReady
	end

	local function ensureLoaded(): boolean
		if ap.IsReady and ap.TimeLength > 0 then
			return true
		end
		for i = index, #ids do
			if tryLoad(ids[i]) then
				index = i
				print("[ZE] lobby music loaded:", ids[i])
				return true
			end
			warn("[ZE] lobby music failed to load:", ids[i])
		end
		return false
	end

	local function fadeIn()
		desired = true
		fadeToken += 1
		local token = fadeToken
		task.spawn(function()
			if not ensureLoaded() then
				return
			end
			if token ~= fadeToken or not desired then
				return
			end
			if not ap.IsPlaying then
				ap:Play()
			end
			fade(ap, Config.Audio.LobbyMusicVolume, Config.Audio.LobbyMusicFade)
		end)
	end

	local function fadeOut()
		desired = false
		fadeToken += 1
		local token = fadeToken
		task.spawn(function()
			fade(ap, 0, Config.Audio.LobbyMusicFade)
			if token == fadeToken and ap.Parent and not desired then
				ap:Stop()
			end
		end)
	end

	local function sync()
		if inRaidNow() then
			fadeOut()
		else
			fadeIn()
		end
	end

	player:GetAttributeChangedSignal("ZE_InRaid"):Connect(sync)
	sync()
end

return LobbyMusic
