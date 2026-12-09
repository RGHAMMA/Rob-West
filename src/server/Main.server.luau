--[[
	Rob West: server entry point.
	Builds the map, starts every service, and handles joining and respawning.
]]

local Players = game:GetService("Players")

local MapBuilder = require(script.Parent.MapBuilder)
local Inventory = require(script.Parent.Inventory)
local FactionService = require(script.Parent.FactionService)
local ResourceService = require(script.Parent.ResourceService)
local BaseService = require(script.Parent.BaseService)
local CombatService = require(script.Parent.CombatService)
local TradeService = require(script.Parent.TradeService)
local CollectorService = require(script.Parent.CollectorService)
local HorseService = require(script.Parent.HorseService)
local NitroService = require(script.Parent.NitroService)
local TrainService = require(script.Parent.TrainService)
local LawService = require(script.Parent.LawService)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)

Players.CharacterAutoLoads = false -- we spawn players ourselves (also set in default.project.json)

MapBuilder.Build()
FactionService.Init()
ResourceService.Init()
CollectorService.Init()
BaseService.Init()
CombatService.Init()
HorseService.Init()
NitroService.Init()
TrainService.Init()
LawService.Init()
TradeService.Init()

-- Crimes that make you wanted
CollectorService.Destroyed:Connect(function(attacker: Player)
	LawService.MakeWanted(attacker, "blowing up a collector")
end)
HorseService.Stolen:Connect(function(thief: Player)
	LawService.MakeWanted(thief, "horse theft")
end)

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	TrainService.SetupCharacter(character)

	-- Respawn at your base if you've placed one
	local spawnCFrame = player:GetAttribute("Faction") and BaseService.GetSpawnCFrame(player)
	if spawnCFrame then
		task.defer(function()
			pcall(function()
				player:RequestStreamAroundAsync(spawnCFrame.Position)
			end)
			if player.Character == character then
				character:PivotTo(spawnCFrame)
			end
		end)
	end

	humanoid.Died:Connect(function()
		HorseService.OnCharacterDied(player)
		CombatService.OnPlayerDied(player)
		NitroService.Add(player, -NitroService.Get(player)) -- any nitro not taken by a killer is lost
		LawService.ClearWanted(player, "You went down, so you're no longer wanted.")
		TradeService.CancelFor(player, "Trade cancelled: someone was knocked out.")
		task.delay(Config.Combat.RespawnSeconds, function()
			if player.Parent and player.Character == character then
				player:LoadCharacter()
			end
		end)
	end)
end

local function onPlayerAdded(player: Player)
	Inventory.Setup(player)
	FactionService.OnPlayerAdded(player)
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	-- Spawn in the Trading Post while the faction picker is showing
	player:LoadCharacter()
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end
