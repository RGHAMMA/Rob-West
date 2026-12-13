--[[
	PromptFilter: decides which collector and horse prompts YOU see.
	  "Anyone" prompts (Place collector): anyone who has picked a faction.
	  "Owner" prompts (Collect, Repair): only the collector's owner.
	  "Enemy" prompts (Plant dynamite): players from another faction who carry
	    dynamite (or anyone but the owner on contested rich nodes).
	The server checks all of this again; this just keeps the screen tidy.
]]

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")

local player = Players.LocalPlayer

local PromptFilter = {}

local function shouldShow(prompt: ProximityPrompt): boolean
	local myFaction = player:GetAttribute("Faction")
	if not myFaction or not prompt:GetAttribute("Active") then
		return false
	end
	local audience = prompt:GetAttribute("Audience")
	local ownerId = prompt:GetAttribute("OwnerUserId")
	if audience == "Anyone" then
		return true
	elseif audience == "Faction" then
		-- only one faction may use it (e.g. buying a toll booth site: Outlaws)
		return prompt:GetAttribute("ForFaction") == myFaction
	elseif audience == "Owner" then
		return ownerId == player.UserId
	elseif audience == "NotOwner" then
		return ownerId ~= player.UserId
	elseif audience == "OtherFaction" then
		-- anyone from a different faction than the owner's (e.g. jumping a mine's claim)
		return ownerId ~= nil and ownerId ~= player.UserId and prompt:GetAttribute("OwnerFaction") ~= myFaction
	elseif audience == "Factions" then
		-- only these factions, e.g. "Settlers,Warriors" for trading with a supply wagon
		return table.find(string.split(prompt:GetAttribute("Factions") or "", ","), myFaction) ~= nil
	elseif audience == "Enemy" then
		if ownerId == player.UserId or (player:GetAttribute("Dynamite") or 0) < 1 then
			return false
		end
		return prompt:GetAttribute("Contested") == true or prompt:GetAttribute("OwnerFaction") ~= myFaction
	end
	return false
end

local tracked: { [ProximityPrompt]: boolean } = {}

local function refresh(prompt: ProximityPrompt)
	prompt.Enabled = shouldShow(prompt)
	-- Some factions are faster at some things (Warriors tame, Outlaws steal)
	local faction = player:GetAttribute("Faction")
	local special = faction and prompt:GetAttribute("HoldFor_" .. faction)
	local base = prompt:GetAttribute("BaseHold")
	if special then
		prompt.HoldDuration = special
	elseif base then
		prompt.HoldDuration = base
	end
end

local function track(instance: Instance)
	if not instance:IsA("ProximityPrompt") or tracked[instance] then
		return
	end
	local prompt = instance :: ProximityPrompt
	tracked[prompt] = true
	refresh(prompt)
	prompt.AttributeChanged:Connect(function()
		refresh(prompt)
	end)
	-- the server sets Enabled = false when it replicates; put our choice back
	prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
		local want = shouldShow(prompt)
		if prompt.Enabled ~= want then
			prompt.Enabled = want
		end
	end)
end

function PromptFilter.Start()
	for _, prompt in CollectionService:GetTagged("FilteredPrompt") do
		track(prompt)
	end
	CollectionService:GetInstanceAddedSignal("FilteredPrompt"):Connect(track)
	CollectionService:GetInstanceRemovedSignal("FilteredPrompt"):Connect(function(prompt)
		tracked[prompt] = nil
	end)

	local function refreshAll()
		for prompt in tracked do
			refresh(prompt)
		end
	end
	player:GetAttributeChangedSignal("Faction"):Connect(refreshAll)
	player:GetAttributeChangedSignal("Dynamite"):Connect(refreshAll)
end

return PromptFilter
