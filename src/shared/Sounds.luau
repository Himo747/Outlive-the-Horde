--!strict
-- Verified Creator Store audio. Every ID was checked on 2026-12-02 against
-- https://economy.roblox.com/v2/assets/{id}/details (IsPublicDomain = true)
-- and the toolbox details API (creator ProSoundEffects, isVerifiedCreator = true).
-- These are the official Roblox "Courtesy of Pro Sound Effects" library uploads.
local Sounds = {}

export type Bank = { number }

-- Pistol: L.A.R. Grizzly Win Mag .45 single shots (unsilenced).
Sounds.Makarov = { 9117396996, 9117397684, 9117402631 } :: Bank
-- Rifle / AK family: "Gun Single Shots" AK-47 (same 7.62 family as SKS/AKM).
Sounds.SKS = { 9114726432, 9114727096 } :: Bank
Sounds.AKM = { 9114727327, 9114727096, 9114726432 } :: Bank
-- Ammo Magazine 3: remove, insert, eject, slide (1.8s). Pistol Clip 2: short load (0.5s).
Sounds.Reload = 9113104509 -- Ammo Magazine 3: remove, insert, eject, slide (1.8s)
Sounds.ReloadClip = 9117396156 -- Pistol Clip 2: loading (0.5s) = mag-in
Sounds.ReloadMagOut = 9117396164 -- Pistol Clip 1: loading (1.7s), used as empty mag-out bed
Sounds.ReloadMagIn = 9117396156
Sounds.ReloadBolt = 9117396530 -- 9mm handling clicks, used as bolt/slide close
-- Pistol Handling 1: 9mm grabbing / clicking / ticking (dry fire).
Sounds.DryFire = 9117396530
-- Ricochet Metal 1: bullet impact clang. Flesh Hits 2: soft thud.
Sounds.ImpactMetal = 9118168612
Sounds.ImpactFlesh = 9114482141
-- Creature Growls Lion: deep throaty gurgling groans (short takes).
Sounds.Zombie = { 9113973119, 9113971531, 9113973128 } :: Bank
-- Door Creak 1: open and close (2.3s). Fallback: Wood Door Creak Squeak 2 (2.0s).
-- Verified 2026-12-02, ProSoundEffects, IsPublicDomain=true.
Sounds.Door = 9114135682
Sounds.DoorFallback = 9120839010
Sounds.DoorBash = 9120805690 -- Wood Break Breaking Open Wood Door Cracks 1

function Sounds.fireBank(defId: string): Bank
	if defId == "SKS" then
		return Sounds.SKS
	elseif defId == "AKM" then
		return Sounds.AKM
	end
	return Sounds.Makarov
end

function Sounds.pick(bank: Bank, rng: Random?): number
	local i = if rng then rng:NextInteger(1, #bank) else math.random(1, #bank)
	return bank[i]
end

function Sounds.asset(id: number): string
	return "rbxassetid://" .. tostring(id)
end

return table.freeze(Sounds)
