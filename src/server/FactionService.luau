--[[
	FactionService: creates the teams and handles picking a faction on join.
	Population balancing: you can't join a faction that's already
	Config.Balance.MaxFactionLead players bigger than the smallest one.
	(Switching factions later is an open question in the design doc, so it's locked for now.)
]]

local Teams = game:GetService("Teams")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Notify = require(script.Parent.Notify)
local WeaponService = require(script.Parent.WeaponService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local FactionService = {}

local choosingTeam: Team
local teams: { [string]: Team } = {}

function FactionService.GetFaction(player: Player): string?
	return player:GetAttribute("Faction")
end

function FactionService.Init()
	choosingTeam = Instance.new("Team")
	choosingTeam.Name = Config.ChoosingTeam.Name
	choosingTeam.TeamColor = BrickColor.new(Config.ChoosingTeam.TeamColor)
	choosingTeam.AutoAssignable = true
	choosingTeam.Parent = Teams

	for _, name in Config.FactionOrder do
		local team = Instance.new("Team")
		team.Name = Config.Factions[name].DisplayName -- what players see in the player list
		team.TeamColor = BrickColor.new(Config.Factions[name].TeamColor)
		team.AutoAssignable = false
		team.Parent = Teams
		teams[name] = team
	end

	Remotes.ChooseFaction.OnServerEvent:Connect(function(player: Player, factionName: unknown)
		if typeof(factionName) ~= "string" or not Config.Factions[factionName] then
			return
		end
		if FactionService.GetFaction(player) then
			return -- already picked
		end
		if not Rules.CanJoin(Rules.GetCounts(), factionName) then
			Notify.Send(player, `The {Config.Factions[factionName].DisplayName} are full right now. Pick a smaller faction.`, "error")
			return
		end

		FactionService.Join(player, factionName)
		player:LoadCharacter()
		Notify.Send(player, `Welcome to the {Config.Factions[factionName].DisplayName}! Gather {Config.Factions[factionName].ResourceText or Config.Factions[factionName].Resource} at home and trade for the rest.`)
	end)
end

-- Puts a player in a faction (no balance check: used for new picks after the
-- check, and for returning players whose faction was saved).
function FactionService.Join(player: Player, factionName: string)
	player:SetAttribute("Faction", factionName)
	player.Team = teams[factionName]
	WeaponService.SetStarterKit(player, factionName)
end

function FactionService.OnPlayerAdded(player: Player)
	player.Team = choosingTeam
end

return FactionService
