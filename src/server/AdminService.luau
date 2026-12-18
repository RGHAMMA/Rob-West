--[[
	AdminService: the developer cheat console (server side).

	Every command is checked and carried out here, on the server. The client
	console (client/AdminConsole) only sends the typed text.

	Who can use it:
	  - In Roblox Studio: everyone in the test session.
	  - In a live game: nobody, unless Config.Admin.AllowInLiveGames is true.
	    Then only the place's owner and Config.Admin.UserIds.

	Fly, noclip and click-teleport run on the client (they're movement), but
	click-teleport still asks the server to move you ("tppos").
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Town = require(ReplicatedStorage.Shared.Town)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Inventory = require(script.Parent.Inventory)
local Parts = require(script.Parent.Parts)
local FactionService = require(script.Parent.FactionService)
local WeaponService = require(script.Parent.WeaponService)
local HorseService = require(script.Parent.HorseService)
local NitroService = require(script.Parent.NitroService)
local BotService = require(script.Parent.BotService)
local NpcOutfits = require(script.Parent.NpcOutfits)
local BanditService = require(script.Parent.BanditService)
local LawService = require(script.Parent.LawService)
local ResourceService = require(script.Parent.ResourceService)
local TrainService = require(script.Parent.TrainService)
local EventService = require(script.Parent.EventService)
local WagonService = require(script.Parent.WagonService)
local LootService = require(script.Parent.LootService)
local CosmeticService = require(script.Parent.CosmeticService)
local SaddleService = require(script.Parent.SaddleService)
local BaseService = require(script.Parent.BaseService)
local GearService = require(script.Parent.GearService)
local PropertyService = require(script.Parent.PropertyService)
local DirtProcessorService = require(script.Parent.DirtProcessorService)
local LumberService = require(script.Parent.LumberService)
local MapBuilder = require(script.Parent.MapBuilder)
local Movement = require(script.Parent.Movement)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local A = Config.Admin

local AdminService = {}

local isStudio = RunService:IsStudio()
local adminSpawned: { Instance } = {} -- animals, gold rocks, loot bags... for "clear"
local lastCommand: { [Player]: number } = {}

---------------------------------------------------------------------------
-- Who's allowed
---------------------------------------------------------------------------

function AdminService.IsAdmin(player: Player): boolean
	if isStudio then
		return true
	end
	if not A.AllowInLiveGames then
		return false
	end
	if game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId then
		return true
	end
	return table.find(A.UserIds, player.UserId) ~= nil
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if humanoid and humanoid.Health > 0 and root then
		return root
	end
	return nil
end

-- Ground height at (x, z): the top of whatever is there, ignoring characters.
local function groundAt(x: number, z: number): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0), params)
	return Vector3.new(x, if hit then hit.Position.Y else 0, z)
end

-- A spot on the ground a few studs in front of the player.
local function spotInFront(root: BasePart, distance: number?): Vector3
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = if look.Magnitude > 0.1 then look.Unit else Vector3.new(0, 0, -1)
	local p = root.Position + look * (distance or 14)
	return groundAt(p.X, p.Z)
end

local function teleport(player: Player, position: Vector3): boolean
	local character = player.Character
	local root = rootOf(player)
	if not character or not root then
		return false
	end
	pcall(function()
		player:RequestStreamAroundAsync(position)
	end)
	if player.Character ~= character then
		return false
	end
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(CFrame.new(position + Vector3.new(0, 4, 0)) * root.CFrame.Rotation)
	return true
end

-- Matches what was typed against a list of names (case doesn't matter; the
-- start of a name is enough if it only fits one).
local function match(typed: string?, names: { string }): string?
	if not typed or typed == "" then
		return nil
	end
	local lower = string.lower(typed)
	for _, name in names do
		if string.lower(name) == lower then
			return name
		end
	end
	local found = nil
	for _, name in names do
		if string.sub(string.lower(name), 1, #lower) == lower then
			if found then
				return nil -- more than one fits
			end
			found = name
		end
	end
	return found
end

-- A faction typed by what players see ("braves") or by its id in the code
-- ("warriors"): either way gives the id.
local function matchFaction(typed: string?): string?
	local byName = {}
	local names = {}
	for _, id in Config.FactionOrder do
		local shown = Config.Factions[id].DisplayName
		byName[shown] = id
		table.insert(names, shown)
	end
	local shown = match(typed, names)
	return if shown then byName[shown] else match(typed, Config.FactionOrder)
end

local function findPlayer(typed: string?): Player?
	if not typed or typed == "" then
		return nil
	end
	local lower = string.lower(typed)
	for _, p in Players:GetPlayers() do
		if string.lower(p.Name) == lower or string.lower(p.DisplayName) == lower then
			return p
		end
	end
	for _, p in Players:GetPlayers() do
		if string.sub(string.lower(p.Name), 1, #lower) == lower or string.sub(string.lower(p.DisplayName), 1, #lower) == lower then
			return p
		end
	end
	return nil
end

local function count(typed: string?, default: number?): number
	local n = tonumber(typed)
	if not n or n ~= n then
		return default or 1
	end
	return math.clamp(math.floor(n), 1, A.MaxSpawnCount)
end

local function keys(t: { [string]: any }): { string }
	local list = {}
	for k in t do
		table.insert(list, k)
	end
	table.sort(list)
	return list
end

---------------------------------------------------------------------------
-- Named places to teleport to
---------------------------------------------------------------------------

local places: { [string]: () -> Vector3? } = {}
local placeOrder: { string } = {}

local function addPlace(name: string, get: () -> Vector3?)
	places[name] = get
	table.insert(placeOrder, name)
end

local function buildPlaces()
	addPlace("Town", function()
		return Vector3.new(0, 0, 12)
	end)
	-- Just inside the door of every building in town (Saloon, GeneralStore, AuctionHouse, Stable...)
	for _, b in Town.Buildings do
		addPlace(b.Key, function()
			return Town.InsideDoor(b)
		end)
	end
	addPlace("SellHorse", function()
		return (Town.Spot("StableHitchRail") * CFrame.new(0, 0, -6)).Position
	end)
	for _, faction in Config.FactionOrder do
		-- The middle of each faction's spawn area (its camp).
		addPlace(Config.Factions[faction].DisplayName, function() -- "Braves", "Settlers", "Outlaws"
			return Config.Factions[faction].Center
		end)
	end
	addPlace("Base", function()
		return nil -- filled in per player below
	end)
	-- Wild horse ranges: commons anywhere on the prairie, mustangs north of
	-- the river, quarter horses on the river and lake banks, appaloosas only
	-- near the mountains. A fresh spot each time.
	for _, breed in Config.Horses.BreedOrder do
		addPlace("Horses" .. breed, function()
			return HorseService.RangePoint(breed)
		end)
	end
	addPlace("Station", function()
		-- On the platform, beside the track on the town side.
		local p = Landscape.RailwayAt(Landscape.StationDistance)
		local toTown = Vector3.new(-p.X, 0, -p.Z)
		return p + (if toTown.Magnitude > 0 then toTown.Unit * 14 else Vector3.zero)
	end)
	addPlace("GhostTown", function()
		return Config.GhostTown.Position
	end)
	addPlace("GoldVein", function()
		return Config.Gathering.GoldVein + Vector3.new(0, 0, 20)
	end)
	for i, herd in Config.Gathering.BuffaloHerds do
		addPlace(`BuffaloHerd{i}`, function()
			return herd + Vector3.new(0, 0, 25)
		end)
	end
	addPlace("BuffaloHills", function()
		for _, h in Landscape.Hills do
			if h.Name == Config.Gathering.BuffaloHillsName then
				return Vector3.new(h.X, 0, h.Z + h.Radius + 20) -- at the foot, south side
			end
		end
		return Config.Gathering.BuffaloHerds[1]
	end)
	-- the buffalo herds placed at random (round the hills, prairie, sagebrush)
	for _, name in ResourceService.ExtraHerdNames() do
		addPlace(name, function()
			local spot = ResourceService.ExtraHerdSpot(name)
			return if spot then spot + Vector3.new(0, 0, 25) else Config.Gathering.BuffaloHerds[1]
		end)
	end
	addPlace("PickaxeShop", function()
		return GearService.ShopPosition() * 0.8
	end)
	addPlace("RiverGold", function()
		return ResourceService.FirstGoldPiece()
	end)
	addPlace("FallenTree", function()
		return LumberService.FirstLog()
	end)
	-- Where the supply wagons come in from (one trail off each side of the map)
	for _, route in Config.Wagons.Routes do
		addPlace(`WagonTrail{route.Name}`, function()
			return route.Start
		end)
	end
	-- Toll booth sites beside each wagon trail (a free one if there is one)
	local tollRoutes = Config.Properties.TollBooth.Routes
	for _, route in Config.Wagons.Routes do
		if tollRoutes and not tollRoutes[route.Name] then
			continue
		end
		addPlace(`TollSite{route.Name}`, function()
			return PropertyService.SitePosition("TollBooth", route.Name)
		end)
	end
	addPlace("GameTrail", function()
		return PropertyService.SitePosition("GameTrail", "Braves")
	end)
	addPlace("RichGameTrail", function()
		return PropertyService.SitePosition("GameTrail", "buffalo")
	end)
	-- Your own toll booth, trap, mine and dirt processor (filled in per player in 'tp')
	for _, name in { "MyTollBooth", "MyTrap", "MyMine", "MyProcessor" } do
		addPlace(name, function()
			return nil
		end)
	end
	for i, spot in Config.Bandits.CampSpots do
		addPlace(`Camp{i}`, function()
			return spot + Vector3.new(0, 0, 25)
		end)
	end
	-- the fixed gold rocks the place owner placed (mountains and river)
	for i, spot in Config.Gathering.GoldRockSpots or {} do
		addPlace(`GoldSpot{i}`, function()
			return spot + Vector3.new(6, 0, 6)
		end)
	end
	for i, spot in Config.Gathering.PowderDepotSpots do
		addPlace(`Depot{i}`, function()
			return spot + Vector3.new(0, 0, 8)
		end)
	end
	-- Landmarks and biomes from the landscape (Devil's Tower, buttes, mesas, the river, the lake...).
	-- Rocks and named hills put you on top; the rest put you on the ground beside them.
	for _, mark in Landscape.Landmarks do
		addPlace(mark.Key, function()
			return mark.Position
		end)
	end
	-- the rope bridges over the badlands gulches (coastal map), at one end
	local bridges = Landscape.Coast and Landscape.Coast.RopeBridges
	for i, span in if bridges then bridges.Spans else {} do
		addPlace(`RopeBridge{i}`, function()
			return span.A - (span.B - span.A).Unit * 6
		end)
	end
	addPlace("Train", function()
		local running, carPositions = TrainService.GetHeistInfo()
		-- into the nitro car in the middle, beside the safe
		local i = math.ceil(#carPositions / 2)
		local middle, ahead = carPositions[i], carPositions[i - 1]
		if not running or not middle then
			return nil
		end
		local forward = if ahead then (ahead - middle) * Vector3.new(1, 0, 1) else Vector3.zero
		forward = if forward.Magnitude > 0 then forward.Unit else Vector3.zero
		return middle + forward * 5 + Vector3.new(0, 3.5, 0)
	end)
	addPlace("Wagon", function()
		local wagons = WagonService.GetActive()
		local wagon = wagons[#wagons] -- the newest one, so 'wagon' then 'tp wagon' meets it
		return if wagon then wagon:GetPivot().Position + Vector3.new(0, 0, 8) else nil
	end)
	addPlace("BrokenWagon", function()
		for _, wagon in WagonService.GetActive() do
			if wagon:GetAttribute("Broken") then
				return wagon:GetPivot().Position + Vector3.new(0, 0, 8)
			end
		end
		return nil
	end)
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

type Command = {
	Usage: string,
	Text: string,
	Run: (player: Player, args: { string }) -> (boolean, string),
}

local commands: { [string]: Command } = {}
local commandOrder: { string } = {}
local aliases: { [string]: string } = {}

local function add(name: string, usage: string, text: string, run: (Player, { string }) -> (boolean, string), alias: { string }?)
	commands[name] = { Usage = usage, Text = text, Run = run }
	table.insert(commandOrder, name)
	for _, a in alias or {} do
		aliases[a] = name
	end
end

local RESOURCE_NAMES = { "Gold", "Meat", "Hide", "Game", "Gunpowder", "Metal", "Lumber", "PayDirt", "Dynamite", "Nitro", "All" }

add("give", "give <gold|meat|hide|game|gunpowder|metal|lumber|paydirt|dynamite|nitro|all> [amount]", "Give yourself resources", function(player, args)
	local what = match(args[1] or "all", RESOURCE_NAMES)
	if not what then
		return false, "Give what? gold, meat, hide, game (meat and hide), gunpowder, metal, lumber, paydirt, dynamite, nitro or all."
	end
	local amount = tonumber(args[2]) or (if what == "Dynamite" or what == "Nitro" then 5 else 100)
	amount = math.clamp(math.floor(amount), -A.MaxAmount, A.MaxAmount)
	if what == "All" then
		for _, resource in Config.Resources do
			Inventory.Add(player, resource, amount)
		end
	elseif what == "Dynamite" then
		Inventory.AddDynamite(player, amount)
	elseif what == "Nitro" then
		NitroService.Add(player, amount)
	elseif what == "Game" then
		Inventory.Add(player, "Meat", amount)
		Inventory.Add(player, "Hide", amount)
		return true, `Gave {amount} Meat and {amount} Hide.`
	else
		Inventory.Add(player, what, amount)
	end
	return true, `Gave {amount} {what}.`
end, { "res", "money" })

local WEAPON_NAMES = keys(Config.Weapons)
table.insert(WEAPON_NAMES, "All")

add("weapon", "weapon <name|all>", "Give yourself a weapon (" .. table.concat(keys(Config.Weapons), ", ") .. ")", function(player, args)
	local name = match(args[1] or "all", WEAPON_NAMES)
	if not name then
		return false, "Which weapon? " .. table.concat(WEAPON_NAMES, ", ")
	end
	if name == "All" then
		for _, weapon in Config.CraftableWeaponOrder do
			WeaponService.Give(player, weapon)
		end
		return true, "Gave every craftable weapon."
	end
	-- starter weapons (knife, bow, six-shooter) you might already be carrying
	for _, container in { player:FindFirstChildOfClass("Backpack"), player.Character } do
		for _, tool in if container then container:GetChildren() else {} do
			if tool:IsA("Tool") and tool:GetAttribute("Weapon") == name then
				return false, `You already have a {name}.`
			end
		end
	end
	if WeaponService.Give(player, name) then
		return true, `Gave a {name}.`
	end
	return false, `You already have a {name}.`
end, { "gun", "w" })

local BREEDS = Config.Horses.BreedOrder

add("horse", "horse [breed]", "Get your own horse, next to you (" .. table.concat(BREEDS, ", ") .. ")", function(player, args)
	local breed = match(args[1] or "Appaloosa", BREEDS)
	local root = rootOf(player)
	if not breed then
		return false, "Which breed? " .. table.concat(BREEDS, ", ")
	end
	if not root then
		return false, "You need to be alive."
	end
	if not player:GetAttribute("Faction") then
		return false, "Pick a faction first."
	end
	HorseService.AdminGive(player, breed, CFrame.new(spotInFront(root, 6)) * root.CFrame.Rotation)
	return true, `Here's your {Config.Horses.Breeds[breed].DisplayName}. Hold E on it to ride.`
end)

add("hurthorse", "hurthorse [amount]", "Take health off your own horse (to test horse health and healing)", function(player, args)
	local amount = tonumber(args[1]) or 100
	local ok, text = HorseService.AdminHurt(player, amount)
	return ok, text
end)

add("wildhorse", "wildhorse [breed] [count]", "Spawn wild horses in front of you to tame", function(player, args)
	local breed = match(args[1], BREEDS)
	local n = count(if breed then args[2] else args[1])
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	for i = 1, n do
		HorseService.AdminSpawnWild(spotInFront(root, 14 + i * 6), breed)
	end
	return true, `Spawned {n} wild horse{if n == 1 then "" else "s"}.`
end)

local SADDLES = Config.Saddles.Order
local SADDLE_COLORS = Config.Saddles.ColorOrder

add("saddle", "saddle <name|all> [main colour] [accent colour]", "Give yourself a saddle (and colours) and put it on your horse. Saddles: " .. table.concat(SADDLES, ", "), function(player, args)
	if args[1] and string.lower(args[1]) == "all" then
		for _, name in SADDLES do
			SaddleService.GiveSaddle(player, name)
		end
		for _, id in SADDLE_COLORS do
			SaddleService.GiveColor(player, id)
		end
		return true, `You now own all {#SADDLES} saddles and {#SADDLE_COLORS} colours.`
	end
	local name = match(args[1], SADDLES)
	if not name then
		return false, "Which saddle? " .. table.concat(SADDLES, ", ")
	end
	local main = args[2] and match(args[2], SADDLE_COLORS)
	local accent = args[3] and match(args[3], SADDLE_COLORS)
	if (args[2] and not main) or (args[3] and not accent) then
		return false, "Colours: " .. table.concat(SADDLE_COLORS, ", ")
	end
	SaddleService.GiveSaddle(player, name)
	local info = Config.Saddles.Models[name]
	for _, id in { main or info.Main, accent or info.Accent } do
		SaddleService.GiveColor(player, id)
	end
	return SaddleService.Equip(player, name, main, accent)
end)

add("saddlecolor", "saddlecolor <main colour> [accent colour]", "Give yourself saddle colours and put them on your saddle. Colours: " .. table.concat(SADDLE_COLORS, ", "), function(player, args)
	local main = match(args[1], SADDLE_COLORS)
	local accent = args[2] and match(args[2], SADDLE_COLORS)
	if not main or (args[2] and not accent) then
		return false, "Colours: " .. table.concat(SADDLE_COLORS, ", ")
	end
	SaddleService.GiveColor(player, main)
	if accent then
		SaddleService.GiveColor(player, accent)
	end
	return SaddleService.Equip(player, nil, main, accent)
end, { "saddlecolour" })

add("saddles", "saddles", "List the saddles and saddle colours you own, and what your horse wears", function(player)
	local saddles, colors = {}, {}
	for _, name in SADDLES do
		if SaddleService.OwnsSaddle(player, name) then
			table.insert(saddles, `{name} ({Config.Saddles.Models[name].Rarity})`)
		end
	end
	for _, id in SADDLE_COLORS do
		if SaddleService.OwnsColor(player, id) then
			table.insert(colors, id)
		end
	end
	local saddle, main, accent = SaddleService.Get(player)
	return true, `Wearing {saddle} in {main} / {accent}. Saddles: {table.concat(saddles, ", ")}. Colours: {table.concat(colors, ", ")}.`
end)

add("bot", "bot <braves|settlers|outlaws> [count]", "Spawn faction bots in front of you (they fight other factions)", function(player, args)
	local faction = matchFaction(args[1])
	if not faction then
		return false, "Which faction? Braves, Settlers or Outlaws."
	end
	local n = count(args[2])
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	for i = 1, n do
		BotService.AdminSpawn(faction, spotInFront(root, 16 + i * 3) + Vector3.new(0, 3, 0))
	end
	return true, `Spawned {n} {Config.Factions[faction].DisplayName} bot{if n == 1 then "" else "s"}.`
end, { "bots" })

add("outfits", "outfits <braves|settlers|outlaws>", "Spawn one bot in each of a faction's outfits, in a row in front of you", function(player, args)
	local faction = matchFaction(args[1])
	if not faction then
		return false, "Which faction? Braves, Settlers or Outlaws."
	end
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local seen, list = {}, {}
	for _, variant in NpcOutfits.Variants[faction] do
		if not seen[variant] then
			seen[variant] = true
			table.insert(list, variant)
		end
	end
	for i, variant in list do
		local spot = spotInFront(root, 14) + root.CFrame.RightVector * ((i - (#list + 1) / 2) * 5)
		BotService.AdminSpawn(faction, spot + Vector3.new(0, 3, 0), variant)
	end
	return true, `Spawned {table.concat(list, ", ")}. (Other factions' bots will shoot you.)`
end)

add("bandit", "bandit [count]", "Spawn bandits in front of you (they shoot, don't chase)", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local n = count(args[1], 3)
	BanditService.AdminSpawn(spotInFront(root, 30), n, false)
	return true, `Spawned {n} bandit{if n == 1 then "" else "s"} 30 studs ahead.`
end, { "bandits" })

add("ghost", "ghost [count]", "Spawn ghost outlaws in front of you", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local n = count(args[1], 3)
	BanditService.AdminSpawn(spotInFront(root, 30), n, true)
	return true, `Spawned {n} ghost outlaw{if n == 1 then "" else "s"} 30 studs ahead.`
end, { "ghosts" })

add("lawmen", "lawmen", "Make yourself wanted so lawmen come after you", function(player)
	if not player:GetAttribute("Faction") then
		return false, "Pick a faction first."
	end
	LawService.MakeWanted(player, "testing the law")
	return true, `You're wanted. Lawmen ride in after {Config.Law.SpawnDelaySeconds} seconds.`
end, { "wanted", "law" })

add("lawmennow", "lawmennow", "Make yourself wanted with lawmen riding in right away (skips the 30s head start)", function(player)
	if not player:GetAttribute("Faction") then
		return false, "Pick a faction first."
	end
	LawService.MakeWanted(player, "testing the law", true)
	return true, "You're wanted. Lawmen are riding in now."
end)

add("clearwanted", "clearwanted", "Stop being wanted", function(player)
	LawService.ClearWanted(player, "The admin console cleared your name.")
	return true, "You're no longer wanted."
end)

local ANIMALS = { "Deer", "Buffalo" }

add("animal", "animal <deer|buffalo> [count]", "Spawn animals to hunt (deer drop 1 meat and 1 hide, buffalo 2 and 2)", function(player, args)
	local kind = match(args[1] or "deer", ANIMALS)
	if not kind then
		return false, "Deer or Buffalo?"
	end
	local n = count(args[2])
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	for i = 1, n do
		table.insert(adminSpawned, ResourceService.AdminSpawnAnimal(kind, spotInFront(root, 14 + i * 5)))
	end
	return true, `Spawned {n} {kind}.`
end)

add("charge", "charge", "The nearest buffalo (within 300 studs) charges you. 4 hits kill from full health", function(player)
	return ResourceService.AdminChargeNearest(player)
end)

add("animals", "animals", "Count the deer and buffalo in each area, and how many are running or charging", function()
	return true, ResourceService.AnimalReport()
end)

-- A target dummy: stands still, can't fight back, heals itself after a few
-- seconds without being hit. For trying out swings, throws and guns.
local function spawnDummy(position: Vector3, facing: Vector3): Model?
	local description = Instance.new("HumanoidDescription")
	local straw = Color3.fromRGB(205, 175, 95)
	description.HeadColor = straw
	description.LeftArmColor = straw
	description.RightArmColor = straw
	description.LeftLegColor = straw
	description.RightLegColor = straw
	description.TorsoColor = Color3.fromRGB(150, 60, 45)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("Couldn't create a target dummy:", model)
		return nil
	end
	model.Name = "Target Dummy"
	model:SetAttribute("TargetDummy", true)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = "Target Dummy"
	humanoid.MaxHealth = 300
	humanoid.Health = 300
	humanoid.WalkSpeed = 0
	humanoid.JumpPower = 0
	humanoid.BreakJointsOnDeath = false
	model:PivotTo(CFrame.lookAt(position + Vector3.new(0, 3, 0), position + Vector3.new(facing.X, 3, facing.Z)))
	model.Parent = Workspace
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		pcall(function()
			root:SetNetworkOwner(nil)
		end)
	end
	local lastHealth = humanoid.Health
	local lastHit = 0
	local head = model:FindFirstChild("Head") :: BasePart?
	humanoid.HealthChanged:Connect(function(health)
		if health < lastHealth then
			lastHit = os.clock()
			-- float the damage number up from its head (handy for checking falloff)
			if head then
				local gui = Instance.new("BillboardGui")
				gui.Size = UDim2.fromOffset(90, 34)
				gui.StudsOffset = Vector3.new(math.random(-10, 10) / 10, 2.5, 0)
				gui.AlwaysOnTop = true
				gui.MaxDistance = 600
				local label = Instance.new("TextLabel")
				label.BackgroundTransparency = 1
				label.Size = UDim2.fromScale(1, 1)
				label.Font = Enum.Font.GothamBold
				label.TextScaled = true
				label.TextColor3 = Color3.fromRGB(255, 220, 90)
				label.TextStrokeTransparency = 0.3
				label.Text = string.format("-%d", math.floor(lastHealth - health + 0.5))
				label.Parent = gui
				gui.Parent = head
				task.delay(1.2, function()
					gui:Destroy()
				end)
			end
		end
		lastHealth = health
	end)
	task.spawn(function()
		while model.Parent do
			task.wait(0.5)
			if humanoid.Health <= 0 then
				task.wait(2)
				model:Destroy()
				break
			end
			if os.clock() - lastHit > 4 and humanoid.Health < humanoid.MaxHealth then
				humanoid.Health = humanoid.MaxHealth
			end
		end
	end)
	return model
end

add("dummy", "dummy [count]", "Spawn target dummies to practise on (they heal after 4 seconds)", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local n = count(args[1])
	local right = root.CFrame.RightVector * Vector3.new(1, 0, 1)
	for i = 1, n do
		local offset = (i - (n + 1) / 2) * 6
		local spot = spotInFront(root, 24) + right * offset
		local dummy = spawnDummy(spot, root.Position - spot)
		if dummy then
			table.insert(adminSpawned, dummy)
		end
	end
	return true, `Spawned {n} target dumm{if n == 1 then "y" else "ies"} 24 studs ahead.`
end, { "dummies", "target" })

add("rangedummies", "rangedummies", "Target dummies at 30, 100, 200 and 350 studs, to test gun range and damage falloff", function(player)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	for _, distance in { 30, 100, 200, 350 } do
		local spot = spotInFront(root, distance)
		local dummy = spawnDummy(spot, root.Position - spot)
		if dummy then
			table.insert(adminSpawned, dummy)
		end
	end
	return true, "Spawned dummies at 30, 100, 200 and 350 studs. Damage numbers pop up when you hit them."
end, { "range" })

add("goldrock", "goldrock [count]", "Spawn rich gold rocks in front of you", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local n = count(args[1])
	for i = 1, n do
		table.insert(adminSpawned, ResourceService.AddEventGoldRock(spotInFront(root, 10 + i * 6)))
	end
	return true, `Spawned {n} rich gold rock{if n == 1 then "" else "s"}.`
end, { "gold" })

add("kegs", "kegs [count]", "Spawn powder keg piles in front of you (take powder from them)", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local n = count(args[1])
	for i = 1, n do
		table.insert(adminSpawned, ResourceService.AdminSpawnKegs(spotInFront(root, 10 + i * 7)))
	end
	return true, `Spawned {n} powder keg pile{if n == 1 then "" else "s"}.`
end, { "keg", "powder" })

add("pickaxe", "pickaxe [off]", "Give yourself a pickaxe (needed for gold rocks), or 'pickaxe off' to take it away", function(player, args)
	if string.lower(args[1] or "") == "off" then
		GearService.Take(player)
		return true, "Pickaxe taken away. Gold rocks won't let you mine now."
	end
	if GearService.Give(player) then
		return true, "Here's a pickaxe. Hold E on a gold rock to mine it."
	end
	return false, "You already have a pickaxe. Type 'pickaxe off' to drop it."
end, { "pick" })

add("goldpiece", "goldpiece [count]", "Drop small river gold pieces in front of you (1 gold each, no pickaxe needed)", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local n = count(args[1], 3)
	local right = root.CFrame.RightVector * Vector3.new(1, 0, 1)
	for i = 1, n do
		local spot = spotInFront(root, 8) + right * ((i - (n + 1) / 2) * 2.5)
		table.insert(adminSpawned, ResourceService.AdminSpawnGoldPiece(spot))
	end
	return true, `Dropped {n} gold piece{if n == 1 then "" else "s"}.`
end, { "nugget", "nuggets" })

add("tree", "tree [name] [count]", "Plant choppable trees in front of you: the place owner's store trees (name picks one by part of its name, e.g. tree oak, tree redpine, tree spruce)", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local kind = if args[1] and not tonumber(args[1]) then args[1] else nil
	local n = count(if tonumber(args[1]) then args[1] else args[2])
	local right = root.CFrame.RightVector * Vector3.new(1, 0, 1)
	for i = 1, n do
		local spot = spotInFront(root, 12) + right * ((i - (n + 1) / 2) * 10)
		table.insert(adminSpawned, MapBuilder.SpawnTree(Workspace, spot, kind))
	end
	local axe = if WeaponService.Owns(player, Config.Lumber.ToolWeapon) then "" else " You need an axe to chop it: type 'weapon axe'."
	return true, `Planted {n} tree{if n == 1 then "" else "s"}.{axe}`
end, { "trees", "plant" })

local ASSET_NAMES = {}
for name in Assets.Aliases do
	table.insert(ASSET_NAMES, name)
end
table.sort(ASSET_NAMES)

add("asset", "asset <name|list> [count] [size]", "Place copies of a store model in front of you (cactus, rocks, wheat, teepees, trees, crates...), or list which ones the place has. size 2 = twice as big", function(player, args)
	if not args[1] or string.lower(args[1]) == "list" then
		local have, missing = {}, {}
		for _, name in ASSET_NAMES do
			table.insert(if Assets.Has(name) then have else missing, name)
		end
		return true, `In ReplicatedStorage > Assets: {table.concat(have, ", ")}.` .. (if #missing > 0 then ` Missing: {table.concat(missing, ", ")}.` else "")
	end
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local name = match(args[1], ASSET_NAMES)
	if not name then
		return false, "Which model? " .. table.concat(ASSET_NAMES, ", ")
	end
	local n = count(args[2])
	local size = math.clamp(tonumber(args[3]) or 1, 0.1, 10)
	local right = root.CFrame.RightVector * Vector3.new(1, 0, 1)
	local placed = 0
	for i = 1, n do
		local copy = Assets.Clone(name, size)
		if not copy then
			return false, `{name} isn't in ReplicatedStorage > Assets.`
		end
		local spot = spotInFront(root, 16) + right * ((i - (n + 1) / 2) * 12)
		copy:PivotTo(CFrame.lookAt(spot, spot - root.CFrame.LookVector * Vector3.new(1, 0, 1)))
		Assets.SetFlags(copy, { Anchored = true, CanTouch = false })
		if (Config.Assets.Models[name] or {}).WalkThrough then
			Assets.SetFlags(copy, { CanCollide = false })
		end
		copy.Parent = Workspace
		table.insert(adminSpawned, copy)
		placed += 1
	end
	return true, `Placed {placed} {name}. 'clear' removes them.`
end, { "model" })

add("fallentree", "fallentree [count]", "Drop fallen dead trees in front of you (gather 1 lumber each, no axe needed)", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local n = count(args[1])
	for i = 1, n do
		table.insert(adminSpawned, LumberService.AdminSpawnLog(spotInFront(root, 10 + i * 8)))
	end
	return true, `Dropped {n} fallen tree{if n == 1 then "" else "s"}.`
end, { "log", "logs" })

add("regrowtrees", "regrowtrees", "Grow every chopped tree back now", function()
	local n = LumberService.RegrowAll()
	return true, `{n} tree{if n == 1 then "" else "s"} grew back.`
end, { "regrow" })

add("refilllogs", "refilllogs", "Top the desert and sagebrush back up to the full number of fallen trees now", function()
	local n = LumberService.RefillLogs()
	return true, `Added {n} fallen tree{if n == 1 then "" else "s"}.`
end)

add("fastlumber", "fastlumber", "Toggle: chopping trees and gathering fallen trees take 3 seconds instead of 35 and 60 (for testing)", function()
	local on = not Workspace:GetAttribute("AdminFastLumber")
	Workspace:SetAttribute("AdminFastLumber", on)
	return true, if on then "Fast lumber is on: chopping and gathering take 3 seconds." else "Fast lumber is off: normal times again."
end)

add("town", "town", "Rebuild the Trading Post town (buildings, street, roads out) from the latest layout", function()
	if not MapBuilder.RebuildTown() then
		return false, "There's no map to rebuild the town in."
	end
	return true, `Rebuilt the town: {#Town.Buildings} buildings.`
end, { "rebuildtown" })

add("mapinfo", "mapinfo", "Which map this is (Classic or Coastal), its size, and how to switch maps", function()
	local b = Config.Map.Bounds
	local map = Workspace:FindFirstChild("Map")
	local built = if map then map:GetAttribute("MapLayout") or "Classic" else "none"
	local lines = {
		`This is the {Config.Map.Layout} map (layout version {Config.Map.LayoutVersion}), {b.MaxX - b.MinX} x {b.MaxZ - b.MinZ} studs: X {b.MinX} to {b.MaxX}, Z {b.MinZ} to {b.MaxZ}. The map in Workspace was built as: {built}.`,
		"To switch: stop the game, select Workspace, set its MapLayout attribute to Classic or Coastal, save, close and reopen the place, then run the Rebuild line in the Command Bar and save again (see the README).",
	}
	return true, table.concat(lines, "\n")
end, { "layout", "whichmap" })

add("rescenery", "rescenery", "Swap all the scenery for the latest: the forest and its trails, prairie trees, wheat field, cactus and rocks, the town, and each faction's border markers and camp decorations (the ground stays)", function()
	if not MapBuilder.RefreshScenery() then
		return false, "There's no map to refresh."
	end
	return true, "Scenery refreshed. Every new tree can be chopped."
end, { "refreshscenery", "scenery" })

add("horizon", "horizon [on|off]", "Rebuild the backdrop past the map's edges (sea, forest, desert; coastal map only), or take it away with 'off' to compare how the game runs without it", function(_, args)
	if not Config.Map.Horizon then
		return false, "Only the Coastal map has a backdrop past its edges."
	end
	local word = string.lower(args[1] or "on")
	local n = MapBuilder.SetHorizon(word ~= "off")
	if n == nil then
		return false, "There's no map."
	end
	if word == "off" then
		return true, "The backdrop past the edges is gone until you run 'horizon' again (or the map is rebuilt)."
	end
	return true, `Rebuilt the backdrop past the edges: {n} parts.`
end, { "backdrop" })

local showingTraderSpots = false
add("traderspots", "traderspots", "Show or hide where the future trader NPCs will stand in each building", function()
	showingTraderSpots = not showingTraderSpots
	local n = 0
	for _, spot in CollectionService:GetTagged("TraderSpot") do
		if spot:IsA("BasePart") then
			n += 1
			spot.Transparency = if showingTraderSpots then 0.3 else 1
			spot.Color = Color3.fromRGB(80, 200, 255)
			local label = spot:FindFirstChild("Label")
			if showingTraderSpots and not label then
				local gui = Parts.Label(spot, `Trader: {spot:GetAttribute("Building")}`, Color3.fromRGB(150, 230, 255), 80, 4)
				gui.Name = "Label"
			elseif not showingTraderSpots and label then
				label:Destroy()
			end
		end
	end
	return true, `{if showingTraderSpots then "Showing" else "Hid"} {n} trader spots.`
end)

add("railcheck", "railcheck", "Check the whole railway for ground poking up over the track (takes you to the first bad spot)", function(player)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	params.IgnoreWater = true
	local top = Config.Train.TrackBedHeight
	local bad, first, worst = 0, nil, 0
	for d = 0, Landscape.RailwayLength, 8 do
		local p = Landscape.RailwayAt(d)
		if Landscape.InBounds(p.X, p.Z) then
			local hit = Workspace:Raycast(Vector3.new(p.X, top + 60, p.Z), Vector3.new(0, -70, 0), params)
			if hit and hit.Position.Y > top + 0.1 then
				bad += 1
				worst = math.max(worst, hit.Position.Y - top)
				first = first or p
			end
		end
	end
	local railroad = Workspace:FindFirstChild("Railroad")
	local rails = 0
	for _, part in if railroad then railroad:GetChildren() else {} do
		if part.Name == "Rail" then
			rails += 1
		end
	end
	local map = Workspace:FindFirstChild("Map")
	local bed = map and map:FindFirstChild("TrackBed")
	local bedText = if bed then `{#bed:GetChildren()} track bed pieces` else "NO track bed (old saved map? run Rebuild)"
	if bad == 0 then
		return true, `Railway OK: no ground above the track. {rails} rails, {bedText}, map layout {if map then map:GetAttribute("LayoutVersion") else "none"}.`
	end
	teleport(player, (first :: Vector3) + Vector3.new(12, top, 0))
	return false, string.format("%d spots have ground up to %.1f studs above the track bed (you're at the first one). %d rails, %s.", bad, worst, rails, bedText)
end)

add("refillrocks", "refillrocks", "Fill every mined-out gold rock back up to 100 gold now", function()
	local n = ResourceService.RefillGoldRocks()
	return true, `Refilled {n} gold rock{if n == 1 then "" else "s"}.`
end)

-- Toll booths, game traps and mines (PropertyService)
local function giveProperty(kind: string)
	return function(player: Player, args: { string }): (boolean, string)
		local what = string.lower(args[1] or "")
		if what == "fill" or what == "release" or what == "upgrade" then
			local n = PropertyService.AdminEach(player, kind, what)
			return n > 0, if n > 0 then `Done for {n}.` else "You don't own one."
		end
		local root = rootOf(player)
		return PropertyService.AdminGive(player, kind, tonumber(args[1]) or 1, if root then root.Position else Vector3.zero)
	end
end

add("tollbooth", "tollbooth [1|2|fill|upgrade|release]", "Get a free toll booth (tier 1 or 2) on the nearest free site by a wagon trail", giveProperty("TollBooth"), { "toll", "booth" })
add("trap", "trap [1|2|fill|upgrade|release]", "Get a free game trap (1 snare, 2 lean-to) on the nearest free game trail", giveProperty("GameTrail"), { "gametrail", "snare" })
add("mine", "mine [1|2|fill|upgrade|release]", "Get a free mine (1 pit, 2 shaft) on the nearest free plot at the diggings", giveProperty("Mine"), { "mines" })

local PROP_ACTIONS = {
	list = "Show your toll booths, traps and mines",
	ff = "Fast-forward production, upkeep and wear by <hours> (e.g. 'prop ff 5', 'prop ff 24 mine')",
	fill = "Fill their storage",
	stock = "Fill their supplies (meat and gunpowder)",
	empty = "Empty their supplies (to test running out)",
	["break"] = "Make them need a repair",
	spring = "Spring your traps (need a reset)",
	fix = "Repair and reset them for free",
	wreck = "Wreck them as if dynamited",
	upgrade = "Upgrade them to tier 2 for free",
	release = "Give them up",
	tp = "Go to one: 'prop tp toll', 'prop tp trap', 'prop tp mine'",
}

add("prop", "prop <list|ff|fill|stock|empty|break|spring|fix|wreck|upgrade|release|tp> [hours] [toll|trap|mine]", "Test your toll booths, traps and mines", function(player, args)
	local action = string.lower(args[1] or "list")
	if action == "list" then
		return true, PropertyService.AdminList(player)
	end
	if not PROP_ACTIONS[action] then
		local names = keys(PROP_ACTIONS)
		return false, "Which? " .. table.concat(names, ", ")
	end
	local hours = nil
	local kindArg = args[2]
	if action == "ff" then
		hours = tonumber(args[2])
		if not hours then
			return false, "How many hours? e.g. 'prop ff 5'."
		end
		hours = math.clamp(hours, 0, 24 * 30)
		kindArg = args[3]
	end
	local kind = PropertyService.MatchKind(kindArg)
	if kindArg and not kind then
		return false, "Which kind? toll, trap or mine."
	end
	if action == "tp" then
		local target = PropertyService.AdminPosition(player, kind)
		if not target then
			return false, "You don't own one. Try 'tollbooth', 'trap' or 'mine'."
		end
		teleport(player, target)
		return true, "There you go."
	end
	local n = PropertyService.AdminEach(player, kind, action, if hours then hours * 3600 else nil)
	if n == 0 then
		return false, "You don't own any. Try 'tollbooth', 'trap' or 'mine'."
	end
	local what = if hours then `Fast-forwarded {hours} hour{if hours == 1 then "" else "s"}` else PROP_ACTIONS[action]
	return true, `{what}: {n} done.`
end, { "props", "property" })

add("processor", "processor", "Get a free dirt processor at your base (shows once the base is tier 2)", function(player)
	return DirtProcessorService.AdminGive(player)
end, { "dirtprocessor" })

add("basetier", "basetier <1-" .. Config.Bases.MaxTier .. ">", "Set your base's tier for free (any tier, up or down; the supply box comes full)", function(player, args)
	return BaseService.AdminSetTier(player, tonumber(args[1]) or 2)
end)

add("stash", "stash [amount]", "Fill your base stash: every resource to this amount (default: as much as it holds) and the weapon slots", function(player, args)
	return BaseService.AdminFillStash(player, tonumber(args[1]) or math.huge)
end)

add("supplies", "supplies <days>", "Set your base's supply box to this many days of upkeep (0 = run dry: perks pause, stash locks)", function(player, args)
	return BaseService.AdminSetSupplies(player, tonumber(args[1]) or 0)
end, { "upkeep" })

add("basebust", "basebust", "Bust your own base open as if it had been dynamited (then try 'baseloot' and the repair prompt)", function(player)
	return BaseService.AdminBust(player)
end)

add("baseloot", "baseloot", "Loot your own busted base once, as a raider would", function(player)
	return BaseService.AdminLoot(player)
end)

add("baseoffline", "baseoffline <on|off>", "Make your base follow the offline raid rules (3% a visit, 5 visits, 15%, 1 weapon), or go back to normal", function(player, args)
	return BaseService.AdminSetOffline(player, args[1] ~= "off")
end)

add("base", "base", "Show your base's tier, perks, stash room, supplies and raid state", function(player)
	return BaseService.AdminStatus(player)
end, { "basestatus" })

add("refillgold", "refillgold", "Bring back every picked-up gold piece along the river now", function()
	local n = ResourceService.RefillGoldPieces()
	return true, `Brought back {n} gold piece{if n == 1 then "" else "s"}.`
end)

add("claimtier", "claimtier <1-" .. #Config.Bases.LandClaim.Tiers .. ">", "Set your base's land claim tier (bigger claim and build area)", function(player, args)
	local n = tonumber(args[1])
	if not n then
		local lines = {}
		for i, tier in Config.Bases.LandClaim.Tiers do
			table.insert(lines, `{i} {tier.Name} ({tier.ClaimRadius}/{tier.BuildRadius})`)
		end
		return false, "Which tier? " .. table.concat(lines, ", ")
	end
	return BaseService.SetClaimTier(player, n)
end, { "claim" })

add("testclaim", "testclaim", "Put a test land claim 60 studs ahead, to try placing a base next to it", function(player)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	table.insert(adminSpawned, BaseService.AdminTestClaim(spotInFront(root, 60)))
	return true, "Test land claim staked out 60 studs ahead. 'clear' removes it."
end)

add("lootbag", "lootbag [amount]", "Drop a loot bag in front of you", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local amount = math.clamp(math.floor(tonumber(args[1]) or 10), 1, A.MaxAmount)
	local common = {}
	for _, r in Config.Resources do
		if not Config.ResourceInfo[r].Secondary then
			table.insert(common, r)
		end
	end
	local resource = common[math.random(1, #common)]
	LootService.DropBotLoot(spotInFront(root, 8) + Vector3.new(0, 1, 0), resource, amount, "Admin loot")
	return true, `Dropped a bag with {amount} {resource}.`
end, { "bag" })

add("train", "train", "Send the Nitro Express out right now", function()
	return TrainService.StartNow()
end)

local EVENTS = keys(Config.Events.Info)

add("trainladder", "trainladder [back]", "Put yourself beside the Nitro Express's front (or back) ladder to test climbing aboard (starts a train if none is running)", function(player, args)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local which = string.lower(args[1] or "")
	local spot = TrainService.LadderSpot(which)
	if not spot then
		TrainService.StartNow()
		return true, "No train was running, so one is coming through the pass now. Run 'trainladder' again in a few seconds."
	end
	root.CFrame = spot
	return true, `You're beside the {if which == "back" then "caboose" else "engine"} ladder. Keep up with the train and press the "Climb aboard" prompt.`
end, { "ladder" })

add("event", "event <" .. table.concat(EVENTS, "|") .. ">", "Start a weekly event right now", function(_, args)
	local name = match(args[1], EVENTS)
	if not name then
		return false, "Which event? " .. table.concat(EVENTS, ", ")
	end
	return EventService.StartNow(name)
end)

add("wagon", "wagon [trail]", "Send a supply wagon (gunpowder, metal and a shotgun guard) in right now, on one trail (classic map: east or west; coastal map: east or north)", function(_player, args)
	if args[1] and not WagonService.FindRoute(args[1]) then
		local names = {}
		for _, route in Config.Wagons.Routes do
			table.insert(names, string.lower(route.Name))
		end
		return false, `Which trail? {table.concat(names, " or ")} (or leave it out for either).`
	end
	local wagon, routeName = WagonService.LaunchNow(args[1])
	return true, `A supply wagon is rolling in on the {string.lower(routeName)} trail with {wagon:GetAttribute("Gunpowder")} gunpowder and {wagon:GetAttribute("Metal")} metal. Type 'tp wagon' to meet it.`
end)

add("wagonbreak", "wagonbreak", "Kill the guard on the nearest supply wagon so it breaks down and can be looted", function(player)
	local root = rootOf(player)
	if not root then
		return false, "You need to be alive."
	end
	local wagon = WagonService.BreakNearest(root.Position)
	if not wagon then
		return false, "No wagon with a guard on the road. Type 'wagon' first."
	end
	return true, `Broke down a wagon with {wagon:GetAttribute("Gunpowder")} gunpowder and {wagon:GetAttribute("Metal")} metal left. Type 'tp brokenwagon' to loot it. It disappears in {Config.Wagons.BrokenDespawnSeconds // 60} minutes.`
end, { "breakwagon" })

-- Supply wagon trading (Settlers pay gold, Warriors pay hide)
local function nearestWagon(player: Player): (Model?, string?)
	local root = rootOf(player)
	if not root then
		return nil, "You need to be alive."
	end
	local wagon = WagonService.Nearest(root.Position)
	if not wagon then
		return nil, "No supply wagon on the road. Type 'wagon' first."
	end
	return wagon, nil
end

add("wagontrade", "wagontrade", "Jump next to the nearest supply wagon and open its trade window (Settlers and Braves only)", function(player)
	local faction = player:GetAttribute("Faction")
	local trade = faction and Config.Wagons.Trade[faction]
	if not trade then
		return false, `{faction or "You"} can't trade with wagons. Try 'faction settlers' or 'faction braves'.`
	end
	local wagon, problem = nearestWagon(player)
	if not wagon then
		return false, problem
	end
	local character = player.Character :: Model
	character:PivotTo(wagon:GetPivot() * CFrame.new(5, 2, 0))
	WagonService.StartTrade(player, wagon)
	return true, `Trading with a wagon (it stops while you trade). You pay in {string.lower(trade.Currency)}: gunpowder {trade.Prices.Gunpowder}, metal {trade.Prices.Metal} each.`
end, { "tradewagon" })

add("wagonfill", "wagonfill", "Fill the nearest supply wagon back up with gunpowder and metal", function(player)
	local wagon, problem = nearestWagon(player)
	if not wagon then
		return false, problem
	end
	WagonService.Refill(wagon)
	return true, `The nearest wagon now has {wagon:GetAttribute("Gunpowder")} gunpowder and {wagon:GetAttribute("Metal")} metal.`
end, { "fillwagon" })

add("wagoninfo", "wagoninfo", "Show what the nearest supply wagon carries and who has traded with it", function(player)
	local wagon, problem = nearestWagon(player)
	if not wagon then
		return false, problem
	end
	local traded, trading = WagonService.Info(wagon)
	local load = `{wagon:GetAttribute("Gunpowder")} gunpowder, {wagon:GetAttribute("Metal")} metal, {wagon:GetAttribute("Gold")} gold, {wagon:GetAttribute("Hide")} hide`
	local tradedText = if #traded > 0 then table.concat(traded, ", ") else "nobody"
	local tradingText = if #trading > 0 then ` Trading now (wagon stopped): {table.concat(trading, ", ")}.` else ""
	return true, `Nearest wagon ({wagon:GetAttribute("Route")} trail) carries {load}. Traded with it: {tradedText}.{tradingText}`
end)

add("wagonforget", "wagonforget", "Forget that you traded with any wagon, so raiding them is no crime again", function(player)
	local count = WagonService.Forget(player)
	return true, `Cleared your trades with {count} wagon(s).`
end)

add("refill", "refill", "Refill every bandit camp and the ghost town now", function()
	local n = BanditService.RefillAll()
	return true, `Refilled {n} camps.`
end)

add("clear", "clear", "Remove everything you spawned (bots, bandits, animals, rocks, kegs, gold pieces, trees, fallen trees, test claims, dummies)", function()
	local n = BotService.AdminClear() + BanditService.AdminClear()
	for _, thing in adminSpawned do
		if thing.Parent then
			n += 1
			thing:Destroy()
		end
	end
	table.clear(adminSpawned)
	return true, `Removed {n} things.`
end, { "cleanup" })

add("tp", "tp <place|player>", "Teleport to a place or a player (type 'places' for the list)", function(player, args)
	local typed = table.concat(args, " ")
	if typed == "" then
		return false, "Where to? Type 'places' for the list."
	end
	local place = match(typed, placeOrder)
	local target: Vector3? = nil
	local label = typed
	local MY = { MyTollBooth = "TollBooth", MyTrap = "GameTrail", MyMine = "Mine" }
	if place == "Base" then
		local cf = BaseService.GetSpawnCFrame(player)
		if not cf then
			return false, "You haven't placed a base."
		end
		target, label = cf.Position, "your base"
	elseif place and MY[place] then
		target = PropertyService.AdminPosition(player, MY[place])
		if not target then
			return false, `You don't own one. Try '{string.lower(MY[place])}' to get one free.`
		end
		label = "your " .. string.lower(string.sub(place, 3))
	elseif place == "MyProcessor" then
		target = DirtProcessorService.Position(player)
		if not target then
			return false, "No dirt processor spot yet: your base needs to be tier 2 ('basetier 2')."
		end
		label = "your dirt processor"
	elseif place then
		target, label = places[place](), place
		if not target then
			return false, `{place} isn't out right now.`
		end
	else
		local other = findPlayer(typed)
		local otherRoot = other and rootOf(other)
		if other == player then
			return false, "That's you."
		elseif not other then
			return false, `No place or player called "{typed}". Type 'places' for the list.`
		elseif not otherRoot then
			return false, `{other.DisplayName} isn't spawned in.`
		end
		target, label = otherRoot.Position - otherRoot.CFrame.LookVector * 5, other.DisplayName
	end
	local spot = target :: Vector3
	if place and place ~= "Train" then
		spot = groundAt(spot.X, spot.Z)
	end
	if teleport(player, spot) then
		return true, `Teleported to {label}.`
	end
	return false, "You need to be alive."
end, { "goto", "teleport" })

add("places", "places", "List the places you can teleport to", function()
	return true, "Places: " .. table.concat(placeOrder, ", ")
end)

add("bring", "bring <player>", "Bring a player to you", function(player, args)
	local other = findPlayer(table.concat(args, " "))
	local root = rootOf(player)
	if not other or other == player then
		return false, "Bring who?"
	end
	if not root then
		return false, "You need to be alive."
	end
	if teleport(other, spotInFront(root, 5)) then
		return true, `Brought {other.DisplayName}.`
	end
	return false, `{other.DisplayName} isn't spawned in.`
end)

add("tppos", "tppos <x> <y> <z>", "Teleport to a position (click-teleport uses this)", function(player, args)
	local x, y, z = tonumber(args[1]), tonumber(args[2]), tonumber(args[3])
	if not x or not y or not z or x ~= x or y ~= y or z ~= z then
		return false, "tppos needs three numbers."
	end
	if not Landscape.InBounds(x, z, -300) or y < -50 or y > 2000 then
		return false, "That's off the map."
	end
	if teleport(player, Vector3.new(x, y, z)) then
		return true, string.format("Teleported to %.0f, %.0f, %.0f.", x, y, z)
	end
	return false, "You need to be alive."
end)

add("tpmap", "tpmap <x> <z>", "Teleport to a spot on the ground (clicking the map uses this)", function(player, args)
	local x, z = tonumber(args[1]), tonumber(args[2])
	if not x or not z or x ~= x or z ~= z then
		return false, "tpmap needs two numbers."
	end
	if not Landscape.InBounds(x, z) then
		return false, "That's off the map."
	end
	if teleport(player, groundAt(x, z)) then
		return true, string.format("Teleported to %.0f, %.0f.", x, z)
	end
	return false, "You need to be alive."
end)

add("speed", "speed [multiplier]", "Walk/ride faster (1 = normal, max 10)", function(player, args)
	local m = math.clamp(tonumber(args[1]) or (if player:GetAttribute("AdminSpeed") then 1 else 3), 0.25, 10)
	player:SetAttribute("AdminSpeed", if m == 1 then nil else m)
	return true, `Speed x{m}.`
end)

add("movement", "movement", "Show your walk speed and jump, and anything rooting or slowing you", function(player)
	return true, Movement.Describe(player)
end)

add("unroot", "unroot", "Clear anything rooting or slowing you (normal speed and jump)", function(player)
	Movement.Reset(player)
	return true, "Movement reset. " .. Movement.Describe(player)
end)

add("ammo", "ammo", "Toggle infinite ammo (guns never need reloading)", function(player)
	local on = not player:GetAttribute("AdminInfiniteAmmo")
	player:SetAttribute("AdminInfiniteAmmo", if on then true else nil)
	return true, if on then "Infinite ammo on." else "Infinite ammo off."
end)

add("god", "god", "Toggle taking no damage (except nitro blowing up)", function(player)
	local on = not player:GetAttribute("AdminGod")
	player:SetAttribute("AdminGod", if on then true else nil)
	local character = player.Character
	if character then
		local field = character:FindFirstChild("AdminGodField")
		if on and not field then
			local ff = Instance.new("ForceField")
			ff.Name = "AdminGodField"
			ff.Visible = false
			ff.Parent = character
		elseif not on and field then
			field:Destroy()
		end
	end
	return true, if on then "God mode on." else "God mode off."
end)

add("heal", "heal", "Full health", function(player)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false, "You need to be alive."
	end
	humanoid.Health = humanoid.MaxHealth
	return true, "Healed."
end)

add("faction", "faction <braves|settlers|outlaws>", "Switch faction (you respawn)", function(player, args)
	local faction = matchFaction(args[1])
	if not faction then
		return false, "Which faction? Braves, Settlers or Outlaws."
	end
	LawService.ClearWanted(player)
	FactionService.Join(player, faction)
	player:LoadCharacter()
	return true, `You're one of the {Config.Factions[faction].DisplayName} now. (A base from your old faction stays where it was.)`
end)

add("cosmetic", "cosmetic <name>", "Give yourself a cosmetic (" .. table.concat(keys(Config.Cosmetics), ", ") .. ")", function(player, args)
	local name = match(args[1] or keys(Config.Cosmetics)[1], keys(Config.Cosmetics))
	if not name then
		return false, "Which one? " .. table.concat(keys(Config.Cosmetics), ", ")
	end
	if CosmeticService.Give(player, name) then
		return true, `Gave the {Config.Cosmetics[name].DisplayName}.`
	end
	return false, "You already have it."
end)

add("time", "time <0-24>", "Set the time of day", function(_, args)
	local hour = tonumber(args[1])
	if not hour then
		return false, "time needs an hour, like 'time 12' or 'time 22'."
	end
	Lighting.ClockTime = hour % 24
	return true, `Time set to {Lighting.ClockTime}.`
end)

add("help", "help", "List every command", function()
	local lines = {}
	for _, name in commandOrder do
		local c = commands[name]
		table.insert(lines, `{c.Usage}  -  {c.Text}`)
	end
	table.insert(lines, "fly [speed]  -  Toggle flying (WASD, Space up, Shift down)")
	table.insert(lines, "noclip  -  Toggle walking through walls")
	table.insert(lines, "clicktp  -  Toggle Ctrl+click to teleport")
	table.insert(lines, "map  -  Open the map (click it to teleport)")
	table.insert(lines, "inv  -  Open the inventory (Store, To hotbar, Drop)")
	table.insert(lines, "mouselock  -  Toggle the camera following the mouse")
	table.insert(lines, "cursorhide  -  Toggle hiding the cursor when it isn't in use")
	return true, table.concat(lines, "\n")
end, { "?", "commands" })

---------------------------------------------------------------------------

local function run(player: Player, text: unknown): (boolean, string)
	if not AdminService.IsAdmin(player) then
		return false, "You can't use the admin console."
	end
	if typeof(text) ~= "string" or #text == 0 or #text > 200 then
		return false, "Type a command, or 'help'."
	end
	local now = os.clock()
	if lastCommand[player] and now - lastCommand[player] < 0.15 then
		return false, "Slow down a little."
	end
	lastCommand[player] = now

	local args = string.split(string.gsub(text, "^%s+", ""), " ")
	for i = #args, 1, -1 do
		if args[i] == "" then
			table.remove(args, i)
		end
	end
	local name = string.lower(table.remove(args, 1) or "")
	name = aliases[name] or name
	local command = commands[name]
	if not command then
		return false, `Unknown command "{name}". Type 'help'.`
	end
	local ok, success, message = pcall(command.Run, player, args)
	if not ok then
		warn("Admin command failed:", text, success)
		return false, "That command hit an error (see the Output window)."
	end
	return success, message
end

function AdminService.Init()
	buildPlaces()

	local remote = Remotes:WaitForChild("AdminCommand") :: RemoteFunction
	remote.OnServerInvoke = run

	local function setUp(player: Player)
		if AdminService.IsAdmin(player) then
			player:SetAttribute("AdminPlaces", table.concat(placeOrder, ","))
			player:SetAttribute("IsAdmin", true)
		end
		player.CharacterAdded:Connect(function(character)
			if player:GetAttribute("AdminGod") then
				local ff = Instance.new("ForceField")
				ff.Name = "AdminGodField"
				ff.Visible = false
				ff.Parent = character
			end
		end)
	end
	Players.PlayerAdded:Connect(setUp)
	for _, player in Players:GetPlayers() do
		setUp(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastCommand[player] = nil
	end)

	if isStudio then
		print("[Admin] Console is on in Studio. Press ` (the key left of 1) in game to open it.")
	end
end

return AdminService
