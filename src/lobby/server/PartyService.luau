--!strict
-- Lobby parties (max Config.Party.MaxSize). Invite/accept is server-authoritative.
-- A player is in at most one party. The party does not persist across sessions.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Notify = require(script.Parent.Notify)

local PartyService = {}

type Party = { Leader: number, Members: { number } } -- userIds, Leader is also in Members[1]

local parties: { [number]: Party } = {} -- keyed by leader userId
local of: { [number]: number } = {} -- userId -> leader userId
local pending: { [number]: number } = {} -- target userId -> inviter userId
local lastRequest: { [Player]: number } = {}

local function partyOf(userId: number): Party?
	local leader = of[userId]
	return if leader then parties[leader] else nil
end

local function names(userIds: { number }): { { UserId: number, Name: string } }
	local list = {}
	for _, id in userIds do
		local p = Players:GetPlayerByUserId(id)
		table.insert(list, { UserId = id, Name = if p then p.DisplayName else ("#" .. id) })
	end
	return list
end

local function push(userId: number)
	local player = Players:GetPlayerByUserId(userId)
	if not player then
		return
	end
	local party = partyOf(userId)
	if party then
		Remotes.get(Config.Remotes.Party):FireClient(player, "State", {
			Leader = party.Leader,
			Members = names(party.Members),
		})
	else
		Remotes.get(Config.Remotes.Party):FireClient(player, "State", nil)
	end
end

local function pushAll(party: Party)
	for _, id in party.Members do
		push(id)
	end
end

local function solo(userId: number): Party
	local existing = partyOf(userId)
	if existing then
		return existing
	end
	local party: Party = { Leader = userId, Members = { userId } }
	parties[userId] = party
	of[userId] = userId
	return party
end

local function leave(userId: number)
	local party = partyOf(userId)
	if not party then
		return
	end
	local i = table.find(party.Members, userId)
	if i then
		table.remove(party.Members, i)
	end
	of[userId] = nil
	pending[userId] = nil
	if userId == party.Leader then
		parties[party.Leader] = nil
		if #party.Members >= 1 then
			party.Leader = party.Members[1]
			parties[party.Leader] = party
			for _, id in party.Members do
				of[id] = party.Leader
			end
			pushAll(party)
		end
	else
		pushAll(party)
		if #party.Members <= 1 then
			-- a party of one: drop it so the leftover is "solo"
			parties[party.Leader] = nil
			of[party.Leader] = nil
			push(party.Leader)
		end
	end
	push(userId)
end

function PartyService.getLeaderId(player: Player): number
	local party = partyOf(player.UserId)
	if party then
		return party.Leader
	end
	return player.UserId
end

function PartyService.getMembers(player: Player): { Player }
	local party = partyOf(player.UserId)
	local list = {}
	local ids: { number } = { player.UserId }
	if party then
		ids = party.Members
	end
	for _, id in ids do
		local p = Players:GetPlayerByUserId(id)
		if p then
			table.insert(list, p)
		end
	end
	return list
end

function PartyService.start()
	Remotes.get(Config.Remotes.Party).OnServerEvent
		:Connect(function(player: Player, action: unknown, arg: unknown)
			local now = os.clock()
			if now - (lastRequest[player] or 0) < 0.3 then
				return
			end
			lastRequest[player] = now
			if action == "Invite" then
				if type(arg) ~= "string" and type(arg) ~= "number" then
					return
				end
				local target: Player? = nil
				if type(arg) == "number" then
					target = Players:GetPlayerByUserId(arg)
				else
					local q = string.lower(arg)
					for _, p in Players:GetPlayers() do
						if string.lower(p.Name) == q or string.lower(p.DisplayName) == q then
							target = p
							break
						end
					end
				end
				if not target or target == player then
					Notify.to(player, "Couldn't find that player in the lobby")
					return
				end
				if
					partyOf(target.UserId)
					and partyOf(target.UserId) ~= partyOf(player.UserId)
					and #(partyOf(target.UserId) :: Party).Members > 1
				then
					Notify.to(player, target.DisplayName .. " is already in a party")
					return
				end
				local party = solo(player.UserId)
				if #party.Members >= Config.Party.MaxSize then
					Notify.to(player, "The party is full")
					return
				end
				pending[target.UserId] = player.UserId
				Remotes.get(Config.Remotes.Party)
					:FireClient(target, "Invite", player.DisplayName, player.UserId)
				Notify.to(player, "Invite sent to " .. target.DisplayName)
				pushAll(party)
			elseif action == "Accept" then
				local inviterId = pending[player.UserId]
				pending[player.UserId] = nil
				if not inviterId then
					return
				end
				local inviter = Players:GetPlayerByUserId(inviterId)
				if not inviter then
					Notify.to(player, "That invite expired")
					return
				end
				leave(player.UserId)
				local party = solo(inviterId)
				if #party.Members >= Config.Party.MaxSize then
					Notify.to(player, "The party is full")
					return
				end
				table.insert(party.Members, player.UserId)
				of[player.UserId] = party.Leader
				Notify.to(inviter, player.DisplayName .. " joined the party")
				Notify.to(player, "You joined " .. inviter.DisplayName .. "'s party")
				pushAll(party)
			elseif action == "Decline" then
				local inviterId = pending[player.UserId]
				pending[player.UserId] = nil
				if inviterId then
					local inviter = Players:GetPlayerByUserId(inviterId)
					if inviter then
						Notify.to(inviter, player.DisplayName .. " declined")
					end
				end
			elseif action == "Leave" then
				leave(player.UserId)
				Notify.to(player, "You left the party")
			end
		end)
	Players.PlayerRemoving:Connect(function(player: Player)
		leave(player.UserId)
		pending[player.UserId] = nil
		lastRequest[player] = nil
	end)
end

return PartyService
