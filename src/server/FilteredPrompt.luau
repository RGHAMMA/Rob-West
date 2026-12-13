--[[
	FilteredPrompt: a ProximityPrompt that each player's screen shows or hides
	depending on who they are (see client PromptFilter.luau).

	audience:
	  "Anyone"   - anyone who has picked a faction
	  "Owner"    - only the player whose UserId is in the OwnerUserId attribute
	  "Enemy"    - other factions carrying dynamite (or anyone but the owner if Contested)
	  "NotOwner" - anyone with a faction except the owner
	  "OtherFaction" - anyone whose faction isn't the OwnerFaction attribute
	  "Faction"  - only players in the faction named by the ForFaction attribute
	  "Factions" - anyone whose faction is in the Factions attribute ("Warriors,Outlaws")
	Set the "Active" attribute to false to hide it for everyone.
	The server must still check everything when the prompt is triggered.
]]

local CollectionService = game:GetService("CollectionService")

local FilteredPrompt = {}

FilteredPrompt.Tag = "FilteredPrompt"

function FilteredPrompt.Make(parent: Instance, name: string, actionText: string, audience: string, hold: number, key: Enum.KeyCode?): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = actionText
	prompt.HoldDuration = hold
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = key or Enum.KeyCode.E
	prompt.Enabled = false -- each client turns it on for the right players
	prompt:SetAttribute("Audience", audience)
	prompt:SetAttribute("Active", true)
	prompt:SetAttribute("BaseHold", hold)
	prompt.Parent = parent
	CollectionService:AddTag(prompt, FilteredPrompt.Tag)
	return prompt
end

return FilteredPrompt
