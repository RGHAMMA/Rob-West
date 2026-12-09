--[[
	MapBuilder: builds the placeholder map out of simple parts when the server starts.

	Layout (seen from above):
	  - Warrior Lands to the north, Settler Valley to the south-west,
	    Outlaw Badlands to the south-east. Each is a big coloured circle.
	  - Everything between them is No-Man's-Land (sand).
	  - The neutral Trading Post town sits in the very centre (no fighting).

	Swap these parts for real models later; the game logic only cares about
	the positions in Config.Map, not about these parts.
]]

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Parts = require(script.Parent.Parts)

local MapBuilder = {}

local rng = Random.new(1849)

local SAND = Color3.fromRGB(214, 180, 120)
local WOOD = Color3.fromRGB(124, 86, 52)
local DARK_WOOD = Color3.fromRGB(86, 58, 36)

local function folder(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function buildGround(map: Folder)
	local size = Config.Map.GroundSize
	Parts.Block({
		Name = "Ground",
		Size = Vector3.new(size, 4, size),
		Position = Vector3.new(0, -2, 0),
		Color = SAND,
		Material = Enum.Material.Sand,
		Parent = map,
	})

	-- Invisible walls at the map edge
	local half = size / 2
	for _, info in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
		Parts.Block({
			Name = "EdgeWall",
			Size = if info[1] ~= 0 then Vector3.new(2, 300, size) else Vector3.new(size, 300, 2),
			Position = Vector3.new(info[1] * half, 150, info[2] * half),
			Transparency = 1,
			Parent = map,
		})
	end
end

local function buildTree(parent: Instance, pos: Vector3, canopyColor: Color3)
	local height = rng:NextNumber(10, 18)
	Parts.Post(pos, 0.8, height, { Name = "Trunk", Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = parent })
	Parts.Block({
		Name = "Canopy",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * rng:NextNumber(8, 12),
		Position = pos + Vector3.new(0, height, 0),
		Color = canopyColor,
		Material = Enum.Material.Grass,
		CanCollide = false,
		Parent = parent,
	})
end

local function buildCactus(parent: Instance, pos: Vector3)
	local green = Color3.fromRGB(78, 120, 60)
	local height = rng:NextNumber(6, 11)
	Parts.Post(pos, 0.9, height, { Name = "Cactus", Color = green, Material = Enum.Material.Grass, Parent = parent })
	if rng:NextNumber() < 0.7 then
		local side = if rng:NextNumber() < 0.5 then 1 else -1
		Parts.Post(pos + Vector3.new(side * 1.8, height * 0.4, 0), 0.6, height * 0.35, {
			Name = "CactusArm",
			Color = green,
			Material = Enum.Material.Grass,
			Parent = parent,
		})
	end
end

local function buildRock(parent: Instance, pos: Vector3, color: Color3, minSize: number, maxSize: number)
	local s = Vector3.new(rng:NextNumber(minSize, maxSize), rng:NextNumber(minSize, maxSize * 1.6), rng:NextNumber(minSize, maxSize))
	Parts.Block({
		Name = "Rock",
		Size = s,
		CFrame = CFrame.new(pos + Vector3.new(0, s.Y / 2 - 0.5, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
		Color = color,
		Material = Enum.Material.Sandstone,
		Parent = parent,
	})
end

local function buildHayBale(parent: Instance, pos: Vector3)
	Parts.Block({
		Name = "HayBale",
		Size = Vector3.new(4, 3, 6),
		CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
		Color = Color3.fromRGB(222, 190, 100),
		Material = Enum.Material.Fabric,
		Parent = parent,
	})
end

local function buildFactionArea(map: Folder, name: string)
	local faction = Config.Factions[name]
	local area = folder(name .. "Area", map)
	local center = faction.Center

	Parts.Disc(center, Config.Map.FactionRadius, 0.4, 0.1, {
		Name = "Ground",
		Color = faction.GroundColor,
		Material = faction.GroundMaterial,
		Parent = area,
	})

	-- Border posts in the faction's colour
	for deg = 0, 350, 10 do
		local a = math.rad(deg)
		local p = center + Vector3.new(math.cos(a), 0, math.sin(a)) * Config.Map.FactionRadius
		Parts.Post(p, 0.5, 6, { Name = "BorderPost", Color = faction.Color, Material = Enum.Material.Wood, Parent = area })
	end

	-- Big sign at the border facing the map centre
	local signPos = Zones.PointTowardFaction(name, Config.Map.FactionDistance - Config.Map.FactionRadius + 4)
	local signPost = Parts.Post(signPos, 0.6, 10, { Name = "SignPost", Color = WOOD, Parent = area })
	Parts.Label(signPost, faction.AreaName, faction.Color, 250, 7)

	-- Spawn camp in the centre of the area
	local camp = folder("Camp", area)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = name .. "Spawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(14, 1, 14)
	spawn.Position = center + Vector3.new(0, 0.6, 0)
	spawn.Neutral = false
	spawn.TeamColor = BrickColor.new(faction.TeamColor)
	spawn.AllowTeamChangeOnTouch = false
	spawn.Duration = 5 -- short spawn protection
	spawn.Color = faction.Color
	spawn.Material = Enum.Material.WoodPlanks
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.Parent = camp

	local pole = Parts.Post(center + Vector3.new(10, 0, 10), 0.4, 24, { Name = "FlagPole", Color = WOOD, Parent = camp })
	Parts.Block({
		Name = "Flag",
		Size = Vector3.new(0.2, 4, 7),
		Position = pole.Position + Vector3.new(0, 10, 3.6),
		Color = faction.Color,
		Material = Enum.Material.Fabric,
		Parent = camp,
	})
	Parts.Label(pole, faction.DisplayName, faction.Color, 300, 14)

	-- Scenery
	local decor = folder("Decor", area)
	if name == "Warriors" then
		for _ = 1, 40 do
			buildTree(decor, Zones.RandomPointInFaction(name, rng), Color3.fromRGB(58, 98, 48))
		end
		for _ = 1, 8 do
			buildRock(decor, Zones.RandomPointInFaction(name, rng), Color3.fromRGB(130, 120, 105), 4, 8)
		end
	elseif name == "Settlers" then
		for _ = 1, 15 do
			buildTree(decor, Zones.RandomPointInFaction(name, rng), Color3.fromRGB(90, 140, 60))
		end
		for _ = 1, 14 do
			buildHayBale(decor, Zones.RandomPointInFaction(name, rng))
		end
		-- a few fence runs
		for _ = 1, 6 do
			local start = Zones.RandomPointInFaction(name, rng)
			local yaw = rng:NextNumber(0, math.pi)
			Parts.Block({
				Name = "Fence",
				Size = Vector3.new(24, 3, 0.4),
				CFrame = CFrame.new(start + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, yaw, 0),
				Color = WOOD,
				Material = Enum.Material.Wood,
				Parent = decor,
			})
		end
	elseif name == "Outlaws" then
		for _ = 1, 22 do
			buildRock(decor, Zones.RandomPointInFaction(name, rng), Color3.fromRGB(160, 82, 50), 8, 22)
		end
		for _ = 1, 15 do
			buildCactus(decor, Zones.RandomPointInFaction(name, rng))
		end
	end
end

local function buildTown(map: Folder)
	local town = folder("TradingPost", map)

	Parts.Disc(Vector3.zero, Config.Map.TownRadius, 0.4, 0.2, {
		Name = "TownSquare",
		Color = Color3.fromRGB(160, 120, 80),
		Material = Enum.Material.WoodPlanks,
		Parent = town,
	})

	-- Lobby spawn for players who haven't picked a faction yet
	local lobby = Instance.new("SpawnLocation")
	lobby.Name = "LobbySpawn"
	lobby.Anchored = true
	lobby.Size = Vector3.new(12, 1, 12)
	lobby.Position = Vector3.new(0, 0.7, 0)
	lobby.Neutral = false
	lobby.TeamColor = BrickColor.new(Config.ChoosingTeam.TeamColor)
	lobby.AllowTeamChangeOnTouch = false
	lobby.Duration = 0
	lobby.Color = Color3.fromRGB(200, 170, 120)
	lobby.Material = Enum.Material.WoodPlanks
	lobby.Parent = town

	-- Buildings around the square (solid placeholder blocks with signs)
	local buildings = {
		{ "Trading Post", 70, Vector3.new(26, 16, 18), Color3.fromRGB(150, 100, 60) },
		{ "Saloon", 110, Vector3.new(22, 20, 18), Color3.fromRGB(120, 70, 50) },
		{ "Bounty Board", 190, Vector3.new(12, 10, 2), DARK_WOOD },
		{ "General Store", 230, Vector3.new(20, 14, 16), Color3.fromRGB(170, 130, 80) },
		{ "Stables", 330, Vector3.new(24, 12, 16), Color3.fromRGB(110, 80, 50) },
	}
	-- Angles avoid 30, 150 and 270 degrees, where the roads to each faction leave town
	for _, b in buildings do
		local label, deg, size, color = b[1], b[2], b[3], b[4]
		local a = math.rad(deg)
		local pos = Vector3.new(math.cos(a), 0, math.sin(a)) * (Config.Map.TownRadius - 14)
		local body = Parts.Block({
			Name = label,
			Size = size,
			CFrame = CFrame.lookAt(pos + Vector3.new(0, size.Y / 2, 0), Vector3.new(0, size.Y / 2, 0)),
			Color = color,
			Material = Enum.Material.WoodPlanks,
			Parent = town,
		})
		Parts.Label(body, label, Color3.fromRGB(255, 235, 200), 150, size.Y / 2 + 3)
	end

	-- Big "no fighting" sign in the middle
	local sign = Parts.Post(Vector3.new(0, 0, 14), 0.5, 9, { Name = "TownSign", Color = WOOD, Parent = town })
	Parts.Label(sign, "Trading Post - No Fighting", Color3.fromRGB(255, 240, 200), 120, 6)

	-- Dirt roads from the town toward each faction
	for _, name in Config.FactionOrder do
		local target = Config.Factions[name].Center
		local dir = Vector3.new(target.X, 0, target.Z).Unit
		local length = Config.Map.FactionDistance - Config.Map.TownRadius
		local mid = dir * (Config.Map.TownRadius + length / 2)
		Parts.Block({
			Name = "Road",
			Size = Vector3.new(14, 0.2, length),
			CFrame = CFrame.lookAt(mid + Vector3.new(0, 0.05, 0), mid + dir + Vector3.new(0, 0.05, 0)),
			Color = Color3.fromRGB(150, 115, 80),
			Material = Enum.Material.Ground,
			CanCollide = false,
			Parent = town,
		})
	end
end

local function buildNoMansLand(map: Folder)
	local decor = folder("NoMansLandDecor", map)
	local half = Config.Map.GroundSize / 2 - 20
	local placed = 0
	while placed < 60 do
		local p = Vector3.new(rng:NextNumber(-half, half), 0, rng:NextNumber(-half, half))
		if Zones.GetZone(p) == "NoMansLand" and p.Magnitude > Config.Map.TownRadius + 20 then
			placed += 1
			if placed % 3 == 0 then
				buildRock(decor, p, Color3.fromRGB(180, 140, 100), 3, 7)
			else
				buildCactus(decor, p)
			end
		end
	end
end

-- Studio's Baseplate template comes with a grey baseplate and a neutral spawn.
-- Remove them so players only spawn where this game puts them.
local function removeTemplateLeftovers()
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end
	for _, child in Workspace:GetDescendants() do
		if child:IsA("SpawnLocation") then
			child:Destroy()
		end
	end
end

--[[
	Build() makes the map. It runs in two situations:

	1. In Studio's edit mode, from the Command Bar, so the map becomes real parts
	   you can see, move and decorate:
	       require(game.ServerScriptService.Server.MapBuilder).Build()
	   Save the place afterwards and the map stays in the file.

	2. When the game starts. If a "Map" folder is already in Workspace (because you
	   built it in Studio and maybe edited it), that map is kept as it is and
	   nothing is rebuilt. Otherwise the default map is built automatically.

	Note: the game's rules use the positions in Config.Map (where each faction
	area is), not these parts. Moving decorations is fine; moving a whole faction
	area also needs Config.Map changed to match.
]]
function MapBuilder.Build()
	local existing = Workspace:FindFirstChild("Map")
	if existing then
		return existing
	end

	removeTemplateLeftovers()
	Lighting.ClockTime = 15.5
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 130, 110)

	local map = folder("Map", Workspace)
	buildGround(map)
	for _, name in Config.FactionOrder do
		buildFactionArea(map, name)
	end
	buildTown(map)
	buildNoMansLand(map)
	return map
end

return MapBuilder
