--[[
	Rob West: server entry point.
	Builds the map, starts every service, and handles joining and respawning.
]]

local Players = game:GetService("Players")

local MapBuilder = require(script.Parent.MapBuilder)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local Movement = require(script.Parent.Movement)
local LongAction = require(script.Parent.LongAction)
local FactionService = require(script.Parent.FactionService)
local ResourceService = require(script.Parent.ResourceService)
local BaseService = require(script.Parent.BaseService)
local CombatService = require(script.Parent.CombatService)
local TradeService = require(script.Parent.TradeService)
local PropertyService = require(script.Parent.PropertyService)
local DirtProcessorService = require(script.Parent.DirtProcessorService)
local HorseService = require(script.Parent.HorseService)
local NitroService = require(script.Parent.NitroService)
local TrainService = require(script.Parent.TrainService)
local LawService = require(script.Parent.LawService)
local SaveService = require(script.Parent.SaveService)
local WeaponService = require(script.Parent.WeaponService)
local LumberService = require(script.Parent.LumberService)
local LootService = require(script.Parent.LootService)
local ItemService = require(script.Parent.ItemService)
local BotService = require(script.Parent.BotService)
local WagonService = require(script.Parent.WagonService)
local BanditService = require(script.Parent.BanditService)
local CosmeticService = require(script.Parent.CosmeticService)
local SaddleService = require(script.Parent.SaddleService)
local GhostTownService = require(script.Parent.GhostTownService)
local BountyService = require(script.Parent.BountyService)
local EventService = require(script.Parent.EventService)
local AdminService = require(script.Parent.AdminService)
local EdgeGuard = require(script.Parent.EdgeGuard)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)

Players.CharacterAutoLoads = false -- we spawn players ourselves (also set in default.project.json)

MapBuilder.Build()
Movement.Init() -- walk speed and jump (before anything that slows or roots players)
LongAction.Init() -- what each player is busy doing (pose and progress bar)
FactionService.Init()
ResourceService.Init()
PropertyService.Init()
BaseService.Init()
DirtProcessorService.Init()
CombatService.Init()
HorseService.Init()
NitroService.Init()
TrainService.Init()
LawService.Init()
SaveService.Init()
WeaponService.Init()
LumberService.Init()
LootService.Init()
ItemService.Init()
BotService.Init()
WagonService.Init()
BanditService.Init()
CosmeticService.Init()
SaddleService.Init()
GhostTownService.Init()
BountyService.Init()
EventService.Init()
AdminService.Init()
EdgeGuard.Init() -- puts anyone who gets past the map's edge walls back inside

-- Cosmetics are saved too
SaveService.AddField(function(player, data)
	data.Cosmetics = CosmeticService.GetOwnedList(player)
end, function(player, data)
	if typeof(data.Cosmetics) == "table" then
		for _, name in data.Cosmetics do
			if typeof(name) == "string" then
				CosmeticService.Give(player, name)
			end
		end
	end
end)

-- Saddles and saddle colours (owned and worn) are saved too
SaveService.AddField(function(player, data)
	data.Saddles = SaddleService.GetSaveData(player)
end, function(player, data)
	SaddleService.Restore(player, data.Saddles)
end)

-- Owned weapons are saved too
SaveService.AddField(function(player, data)
	data.Weapons = WeaponService.GetOwnedList(player)
end, function(player, data)
	if typeof(data.Weapons) == "table" then
		for _, name in data.Weapons do
			if typeof(name) == "string" then
				WeaponService.Give(player, name)
			end
		end
	end
end)
TradeService.Init()

-- Horses waiting in a Warriors' corral (tier 8 base) are saved too
SaveService.AddField(function(player, data)
	data.Corral = HorseService.GetCorral(player)
end, function(player, data)
	-- (the corral itself appears once the base is back)
	HorseService.SetCorral(player, data.Corral)
end)

-- Crimes that make you wanted
PropertyService.Destroyed:Connect(function(attacker: Player)
	LawService.MakeWanted(attacker, "blowing up a toll booth or trap")
end)
BaseService.Attacked:Connect(function(attacker: Player)
	-- dynamiting a base makes you wanted; sneaking in to loot it doesn't
	LawService.MakeWanted(attacker, "dynamiting a base")
end)
TrainService.Robbed:Connect(function(robber: Player)
	LawService.MakeWanted(robber, "robbing the Nitro Express")
end)
HorseService.Stolen:Connect(function(thief: Player)
	LawService.MakeWanted(thief, "horse theft")
end)
WagonService.Betrayed:Connect(function(raider: Player)
	LawService.MakeWanted(raider, "turning on a wagon you traded with")
end)

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	TrainService.SetupCharacter(character)
	CosmeticService.OnCharacterAdded(player, character)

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
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local wasWanted = player:GetAttribute("Wanted") == true
		HorseService.OnCharacterDied(player)
		local killer = CombatService.OnPlayerDied(player)
		BountyService.OnPlayerKilled(player, killer, wasWanted)
		if root then
			LootService.DropOnDeath(player, root.Position)
		end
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

	-- Load saved progress. Returning players go straight back to their faction.
	local data = SaveService.Load(player)
	if not player.Parent then
		return
	end
	if data then
		SaveService.ApplyBasics(player, data)
	end
	local savedFaction = data and data.Faction
	if typeof(savedFaction) == "string" and Config.Factions[savedFaction] then
		FactionService.Join(player, savedFaction)
		SaveService.ApplyFactionStuff(player, data)
		player:SetAttribute("DataLoaded", true)
		player:LoadCharacter()
		Notify.Send(player, `Welcome back to the {savedFaction}!`, "gain")
	else
		player:SetAttribute("DataLoaded", true)
		-- Spawn in the Trading Post while the faction picker is showing
		player:LoadCharacter()
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end
