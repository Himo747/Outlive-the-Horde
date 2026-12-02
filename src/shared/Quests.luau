--!strict
-- Quest definitions and pure step helpers. The server records progress; the client only shows it.
local Quests = {}

export type Step = { Id: string, Text: string }
export type Def = {
	Id: string,
	Title: string,
	Steps: { Step },
	RewardCash: number,
	RewardItems: { string },
}

Quests.TutorialId = "Tutorial_Welcome"

Quests.Defs = {
	Tutorial_Welcome = {
		Id = "Tutorial_Welcome",
		Title = "First morning",
		RewardCash = 2000,
		RewardItems = { "Makarov", "Ammo9x18", "Bandage" }, -- already in the starter kit if they still have them; extras go to stash if there's room
		Steps = {
			{
				Id = "Talk",
				Text = "Talk to the quartermaster in the courtyard. This courtyard is safe. Gear you leave in the stash stays here; gear you take into a raid can be lost.",
			},
			{
				Id = "Stash",
				Text = "Open the stash booth (the metal cage). Drag items to move them, press R to rotate a held item.",
			},
			{
				Id = "Shop",
				Text = "Buy something from the vendor at the kiosk — even a loaf of bread counts.",
			},
			{
				Id = "Loadout",
				Text = "Use the gear-up bench. Equip a backpack (and a weapon if you want) and confirm the loadout.",
			},
			{
				Id = "Queue",
				Text = "Walk onto the yellow queue pad by the bus gate. Raids start when someone on the pad presses Start; up to 20 people, 2 minutes.",
			},
			{
				Id = "Raid",
				Text = "Enter a raid. You spawn spread out across a grey town. Other players and the dead can both kill you.",
			},
			{ Id = "Loot", Text = "Search a container in a house." },
			{
				Id = "Extract",
				Text = "Hold an extract zone until it takes you home. You keep what you leave with.",
			},
		},
	},
} :: { [string]: Def }

export type Progress = { Id: string, Step: number, Done: boolean } -- Step is 1-based index of the current (or last) step

function Quests.def(id: string): Def?
	return Quests.Defs[id]
end

function Quests.stepIndex(def: Def, stepId: string): number?
	for i, s in def.Steps do
		if s.Id == stepId then
			return i
		end
	end
	return nil
end

-- Advance if the event matches the current step. Returns the new progress (may be unchanged).
function Quests.advance(progress: Progress, event: string): Progress
	if progress.Done then
		return progress
	end
	local def = Quests.Defs[progress.Id]
	if not def then
		return progress
	end
	local step = def.Steps[progress.Step]
	if not step or step.Id ~= event then
		return progress
	end
	if progress.Step >= #def.Steps then
		return { Id = progress.Id, Step = progress.Step, Done = true }
	end
	return { Id = progress.Id, Step = progress.Step + 1, Done = false }
end

return table.freeze(Quests)
