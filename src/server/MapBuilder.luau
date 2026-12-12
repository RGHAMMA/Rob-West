--[[
	MapBuilder: builds the map when the server starts.

	Layout (seen from above):
	  - Warrior Lands to the north, Settler Valley to the south-west,
	    Outlaw Badlands to the south-east. Each is a big circle with its own ground.
	  - Everything between them is No-Man's-Land, split into a few biomes:
	    Painted Desert (south and around town), Sagebrush Flats (between the
	    roads), Sweetwater Prairie (west, with the river and lake) and Red Rock
	    Badlands (north-east, with Devil's Tower and the ghost town).
	  - The neutral Trading Post town sits in the very centre (no fighting).

	The ground is Roblox terrain: hills, buttes, mesas, the river and the lake
	all come from the shapes in Shared/Landscape. Trees, rocks and buildings are
	simple placeholder parts.

	The game logic only cares about the positions in Config and Landscape, not
	about these parts.
]]

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)

local MapBuilder = {}

local rng = Random.new(1849)

local WOOD = Color3.fromRGB(124, 86, 52)
local DARK_WOOD = Color3.fromRGB(86, 58, 36)

local function folder(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

---------------------------------------------------------------------------
-- Terrain
---------------------------------------------------------------------------

local RES = 4 -- terrain voxel size
local CHUNK = 120 -- studs of ground written at a time
local BOTTOM = -16 -- the ground is this thick

-- Top of the terrain at (x, z), ignoring parts (scenery sits on this)
local terrainParams = RaycastParams.new()
terrainParams.FilterType = Enum.RaycastFilterType.Include
terrainParams.FilterDescendantsInstances = { Workspace.Terrain }
terrainParams.IgnoreWater = true

local function onGround(p: Vector3): Vector3
	local hit = Workspace:Raycast(Vector3.new(p.X, 300, p.Z), Vector3.new(0, -400, 0), terrainParams)
	return Vector3.new(p.X, if hit then hit.Position.Y else 0, p.Z)
end

local function groundMaterialAt(x: number, z: number): Enum.Material
	local biome = Landscape.BiomeAt(x, z)
	local factionMaterial = Landscape.FactionMaterials[biome]
	if factionMaterial then
		return factionMaterial
	end
	return Landscape.Biomes[biome].Material
end

local function setTerrainLook(terrain: Terrain)
	for _, biome in Landscape.Biomes do
		terrain:SetMaterialColor(biome.Material, biome.Color)
	end
	for name, material in Landscape.FactionMaterials do
		terrain:SetMaterialColor(material, Config.Factions[name].GroundColor)
	end
	terrain:SetMaterialColor(Landscape.RockMaterial, Landscape.RockColor)
	terrain:SetMaterialColor(Landscape.TowerMaterial, Landscape.TowerColor)
	terrain.WaterColor = Color3.fromRGB(58, 104, 112)
	terrain.WaterTransparency = 0.55
	terrain.WaterReflectance = 0.25
	terrain.WaterWaveSize = 0.08
	terrain.WaterWaveSpeed = 6
	pcall(function()
		terrain.Decoration = true -- grass blades on the Warrior Lands
	end)
end

type Bump = { X: number, Z: number, R: number, H: number, Material: Enum.Material? }

-- Flat ground, hills, rubble slopes and the water channels, written as voxels.
local function buildGroundTerrain(terrain: Terrain)
	local half = Config.Map.GroundSize / 2
	local bumps: { Bump } = {}
	for _, hill in Landscape.Hills do
		table.insert(bumps, { X = hill.X, Z = hill.Z, R = hill.Radius, H = hill.Height })
	end
	for _, hill in Landscape.EdgeHills do
		table.insert(bumps, { X = hill.X, Z = hill.Z, R = hill.Radius, H = hill.Height })
	end
	for _, rock in Landscape.Rocks do
		local radius, height = Landscape.ApronOf(rock)
		local material = if rock.Kind == "Tower" then Landscape.RockMaterial else Landscape.ButteMaterial
		table.insert(bumps, { X = rock.X, Z = rock.Z, R = radius, H = height, Material = material })
	end

	-- Box around all the water, so most chunks can skip the water maths
	local wMinX, wMaxX, wMinZ, wMaxZ = math.huge, -math.huge, math.huge, -math.huge
	local pad = Landscape.River.Width + 10
	for _, p in Landscape.River.Points do
		wMinX, wMaxX = math.min(wMinX, p.X - pad), math.max(wMaxX, p.X + pad)
		wMinZ, wMaxZ = math.min(wMinZ, p.Z - pad), math.max(wMaxZ, p.Z + pad)
	end
	for _, c in Landscape.Lake.Circles do
		wMinX, wMaxX = math.min(wMinX, c.X - c.Radius - 10), math.max(wMaxX, c.X + c.Radius + 10)
		wMinZ, wMaxZ = math.min(wMinZ, c.Z - c.Radius - 10), math.max(wMaxZ, c.Z + c.Radius + 10)
	end

	local n = CHUNK // RES
	local waterLevel = Landscape.WaterLevel
	local chunksWritten = 0
	for x0 = -half, half - CHUNK, CHUNK do
		for z0 = -half, half - CHUNK, CHUNK do
			local near: { Bump } = {}
			for _, b in bumps do
				if b.X + b.R > x0 and b.X - b.R < x0 + CHUNK and b.Z + b.R > z0 and b.Z - b.R < z0 + CHUNK then
					table.insert(near, b)
				end
			end
			local checkWater = x0 + CHUNK > wMinX and x0 < wMaxX and z0 + CHUNK > wMinZ and z0 < wMaxZ

			-- Work out each column's height and material
			local heights, materials, wet = {}, {}, {}
			local maxH = 0
			for i = 1, n do
				local x = x0 + (i - 0.5) * RES
				local hRow, mRow, wRow = {}, {}, {}
				heights[i], materials[i], wet[i] = hRow, mRow, wRow
				for k = 1, n do
					local z = z0 + (k - 0.5) * RES
					local h = 0
					local material: Enum.Material? = nil
					for _, b in near do
						local dx, dz = x - b.X, z - b.Z
						local d = math.sqrt(dx * dx + dz * dz)
						if d < b.R then
							local bh = b.H * 0.5 * (1 + math.cos(math.pi * d / b.R))
							if bh > h then
								h = bh
								material = if bh > 2 then b.Material else nil
							end
						end
					end
					if h > 42 then
						material = Landscape.RockMaterial -- rocky tops on the big edge hills
					end
					local inWater = false
					if checkWater then
						local wd = Landscape.WaterDistance(x, z)
						if wd < 5 then
							material = Landscape.BankMaterial
						end
						if wd < 0 then
							h = Landscape.HeightAt(x, z)
							inWater = true
						end
					end
					hRow[k] = h
					mRow[k] = material or groundMaterialAt(x, z)
					wRow[k] = inWater
					if h > maxH then
						maxH = h
					end
				end
			end

			-- Fill the voxels
			local top = math.ceil(maxH / RES) * RES + RES
			local layers = (top - BOTTOM) // RES
			local voxMaterials, voxOccupancy = {}, {}
			for i = 1, n do
				local mx, ox = {}, {}
				voxMaterials[i], voxOccupancy[i] = mx, ox
				for j = 1, layers do
					local yb = BOTTOM + (j - 1) * RES
					local my, oy = {}, {}
					mx[j], ox[j] = my, oy
					for k = 1, n do
						local h = heights[i][k]
						if yb + RES <= h then
							my[k], oy[k] = materials[i][k], 1
						elseif yb < h then
							my[k], oy[k] = materials[i][k], math.max((h - yb) / RES, 0.05)
						elseif wet[i][k] and yb + RES <= waterLevel then
							my[k], oy[k] = Enum.Material.Water, 1
						else
							my[k], oy[k] = Enum.Material.Air, 0
						end
					end
				end
			end
			local region = Region3.new(Vector3.new(x0, BOTTOM, z0), Vector3.new(x0 + CHUNK, top, z0 + CHUNK))
			terrain:WriteVoxels(region, RES, voxMaterials, voxOccupancy)

			chunksWritten += 1
			if chunksWritten % 25 == 0 and RunService:IsRunning() then
				task.wait() -- let the server breathe while the map builds
			end
		end
	end
end

-- Devil's Tower, buttes and mesas: steep stacks of terrain cylinders.
local function buildRocks(terrain: Terrain)
	local rockRng = Random.new(24)
	for _, rock in Landscape.Rocks do
		local base = Vector3.new(rock.X, 0, rock.Z)
		local r, height = rock.Radius, rock.Height
		local function column(offset: Vector3, radius: number, fromY: number, toY: number, material: Enum.Material)
			local h = toY - fromY
			terrain:FillCylinder(CFrame.new(base + offset + Vector3.new(0, fromY + h / 2, 0)), h, radius, material)
		end
		if rock.Kind == "Tower" then
			-- Tapering core with fluted columns around it
			local steps = 6
			for s = 1, steps do
				local radius = r * (1 - 0.28 * (s - 1) / (steps - 1))
				column(Vector3.zero, radius, -4 + (s - 1) * height / steps, s * height / steps, Landscape.TowerMaterial)
			end
			for c = 1, 12 do
				local a = (c / 12) * math.pi * 2 + rockRng:NextNumber(-0.1, 0.1)
				local reach = r * 0.82
				local colTop = height * rockRng:NextNumber(0.72, 0.97)
				local offset = Vector3.new(math.cos(a), 0, math.sin(a)) * reach
				column(offset, r * 0.26, -4, colTop * 0.55, Landscape.TowerMaterial)
				column(offset * 0.93, r * 0.22, colTop * 0.55 - 2, colTop, Landscape.TowerMaterial)
			end
		elseif rock.Kind == "Butte" then
			column(Vector3.zero, r, -4, height * 0.45, Landscape.ButteMaterial)
			column(Vector3.zero, r * 0.92, height * 0.45 - 2, height * 0.8, Landscape.ButteMaterial)
			column(Vector3.zero, r * 0.84, height * 0.8 - 2, height, Landscape.ButteMaterial)
			for _ = 1, 2 do
				local a = rockRng:NextNumber(0, math.pi * 2)
				column(Vector3.new(math.cos(a), 0, math.sin(a)) * r * 0.5, r * 0.6, -4, height * rockRng:NextNumber(0.55, 0.9), Landscape.ButteMaterial)
			end
		else -- Mesa: wide and flat-topped with a ragged rim
			column(Vector3.zero, r, -4, height, Landscape.ButteMaterial)
			for _ = 1, 6 do
				local a = rockRng:NextNumber(0, math.pi * 2)
				local offset = Vector3.new(math.cos(a), 0, math.sin(a)) * r * rockRng:NextNumber(0.55, 0.85)
				column(offset, r * rockRng:NextNumber(0.3, 0.45), -4, height * rockRng:NextNumber(0.6, 0.95), Landscape.ButteMaterial)
			end
		end
	end
end

local function buildTerrain()
	local terrain = Workspace.Terrain
	terrain:Clear()
	setTerrainLook(terrain)
	buildGroundTerrain(terrain)
	buildRocks(terrain)
end

local function buildEdgeWalls(map: Folder)
	local size = Config.Map.GroundSize
	local half = size / 2
	for _, info in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
		Parts.Block({
			Name = "EdgeWall",
			Size = if info[1] ~= 0 then Vector3.new(2, 400, size) else Vector3.new(size, 400, 2),
			Position = Vector3.new(info[1] * half, 150, info[2] * half),
			Transparency = 1,
			Parent = map,
		})
	end
end

---------------------------------------------------------------------------
-- Scenery pieces
---------------------------------------------------------------------------

local function buildTree(parent: Instance, pos: Vector3, canopyColor: Color3)
	pos = onGround(pos)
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

-- Tall pine: a trunk with stacked, shrinking canopy blocks
local function buildPine(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local height = rng:NextNumber(16, 26)
	local green = Color3.fromRGB(46, 78, 44)
	Parts.Post(pos, 0.7, height * 0.5, { Name = "Trunk", Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = parent })
	for i = 0, 2 do
		local size = (1 - i * 0.28) * rng:NextNumber(9, 11)
		Parts.Block({
			Name = "Needles",
			Size = Vector3.new(size, height * 0.28, size),
			CFrame = CFrame.new(pos + Vector3.new(0, height * (0.35 + i * 0.22), 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
			Color = green,
			Material = Enum.Material.Grass,
			CanCollide = false,
			Parent = parent,
		})
	end
end

-- Cottonwood: big round canopy, grows by water
local function buildCottonwood(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local height = rng:NextNumber(14, 22)
	Parts.Post(pos, 1.1, height, { Name = "Trunk", Color = Color3.fromRGB(110, 96, 80), Material = Enum.Material.Wood, Parent = parent })
	local green = Color3.fromRGB(104, 138, 62):Lerp(Color3.fromRGB(150, 160, 70), rng:NextNumber())
	for _ = 1, 3 do
		Parts.Block({
			Name = "Canopy",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * rng:NextNumber(9, 14),
			Position = pos + Vector3.new(rng:NextNumber(-4, 4), height + rng:NextNumber(-2, 3), rng:NextNumber(-4, 4)),
			Color = green,
			Material = Enum.Material.Grass,
			CanCollide = false,
			Parent = parent,
		})
	end
end

-- Juniper: short, dark and bushy
local function buildJuniper(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local height = rng:NextNumber(5, 9)
	Parts.Post(pos, 0.5, height * 0.5, { Name = "Trunk", Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = parent })
	Parts.Block({
		Name = "Canopy",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(rng:NextNumber(6, 8), height, rng:NextNumber(6, 8)),
		Position = pos + Vector3.new(0, height * 0.7, 0),
		Color = Color3.fromRGB(62, 84, 58),
		Material = Enum.Material.Grass,
		CanCollide = false,
		Parent = parent,
	})
end

local function buildDeadTree(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local grey = Color3.fromRGB(120, 108, 96)
	local height = rng:NextNumber(8, 13)
	Parts.Post(pos, 0.5, height, { Name = "DeadTree", Color = grey, Material = Enum.Material.Wood, Parent = parent })
	for _ = 1, 2 do
		local y = height * rng:NextNumber(0.5, 0.85)
		Parts.Block({
			Name = "Branch",
			Size = Vector3.new(0.4, 0.4, rng:NextNumber(3, 5)),
			CFrame = CFrame.new(pos + Vector3.new(0, y, 0)) * CFrame.Angles(math.rad(-35), rng:NextNumber(0, math.pi * 2), 0) * CFrame.new(0, 0, -1.8),
			Color = grey,
			Material = Enum.Material.Wood,
			CanCollide = false,
			Parent = parent,
		})
	end
end

-- Sagebrush: a low grey-green bush
local function buildSage(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local color = Color3.fromRGB(128, 140, 108):Lerp(Color3.fromRGB(150, 150, 120), rng:NextNumber())
	for _ = 1, rng:NextInteger(2, 3) do
		Parts.Block({
			Name = "Sagebrush",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * rng:NextNumber(2.5, 4),
			Position = pos + Vector3.new(rng:NextNumber(-1.5, 1.5), 1, rng:NextNumber(-1.5, 1.5)),
			Color = color,
			Material = Enum.Material.Grass,
			CanCollide = false,
			Parent = parent,
		})
	end
end

-- Tall dry grass tuft (prairie)
local function buildGrassTuft(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local color = Color3.fromRGB(196, 172, 98):Lerp(Color3.fromRGB(160, 150, 80), rng:NextNumber())
	for _ = 1, 3 do
		local h = rng:NextNumber(2, 3.5)
		Parts.Block({
			Name = "TallGrass",
			Size = Vector3.new(0.3, h, rng:NextNumber(1.5, 2.5)),
			CFrame = CFrame.new(pos + Vector3.new(rng:NextNumber(-1, 1), h / 2, rng:NextNumber(-1, 1)))
				* CFrame.Angles(rng:NextNumber(-0.2, 0.2), rng:NextNumber(0, math.pi), 0),
			Color = color,
			Material = Enum.Material.Grass,
			CanCollide = false,
			Parent = parent,
		})
	end
end

local function buildCactus(parent: Instance, pos: Vector3)
	pos = onGround(pos)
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
	pos = onGround(pos)
	local s = Vector3.new(rng:NextNumber(minSize, maxSize), rng:NextNumber(minSize, maxSize * 1.6), rng:NextNumber(minSize, maxSize))
	Parts.Block({
		Name = "Rock",
		Size = s,
		CFrame = CFrame.new(pos + Vector3.new(0, s.Y / 2 - 1, 0)) * CFrame.Angles(rng:NextNumber(-0.15, 0.15), rng:NextNumber(0, math.pi), rng:NextNumber(-0.15, 0.15)),
		Color = color,
		Material = Enum.Material.Sandstone,
		Parent = parent,
	})
end

-- Hoodoo: a thin rock spire with a wider cap
local function buildHoodoo(parent: Instance, pos: Vector3, color: Color3)
	pos = onGround(pos)
	local height = rng:NextNumber(10, 22)
	local width = rng:NextNumber(3, 5)
	Parts.Block({
		Name = "Hoodoo",
		Size = Vector3.new(width, height, width),
		CFrame = CFrame.new(pos + Vector3.new(0, height / 2 - 0.5, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
		Color = color,
		Material = Enum.Material.Sandstone,
		Parent = parent,
	})
	Parts.Block({
		Name = "HoodooCap",
		Size = Vector3.new(width * 1.6, 2, width * 1.5),
		CFrame = CFrame.new(pos + Vector3.new(0, height + 0.5, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
		Color = color:Lerp(Color3.new(0, 0, 0), 0.2),
		Material = Enum.Material.Sandstone,
		Parent = parent,
	})
end

-- A cluster of big boulders: good cover, breaks line of sight
local function buildOutcrop(parent: Instance, center: Vector3, color: Color3)
	for _ = 1, rng:NextInteger(3, 6) do
		local a = rng:NextNumber(0, math.pi * 2)
		local p = center + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, 16)
		buildRock(parent, p, color:Lerp(Color3.new(0, 0, 0), rng:NextNumber(0, 0.15)), 8, 20)
	end
end

local function buildHayBale(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	Parts.Block({
		Name = "HayBale",
		Size = Vector3.new(4, 3, 6),
		CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
		Color = Color3.fromRGB(222, 190, 100),
		Material = Enum.Material.Fabric,
		Parent = parent,
	})
end

local function buildBarn(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
	local size = Vector3.new(rng:NextNumber(18, 24), 14, rng:NextNumber(14, 18))
	Parts.Block({
		Name = "Barn",
		Size = size,
		CFrame = CFrame.new(pos + Vector3.new(0, size.Y / 2 - 0.5, 0)) * yaw,
		Color = Color3.fromRGB(140, 52, 40),
		Material = Enum.Material.WoodPlanks,
		Parent = parent,
	})
	Parts.Block({
		Name = "BarnRoof",
		Size = Vector3.new(size.X + 2, 2, size.Z + 2),
		CFrame = CFrame.new(pos + Vector3.new(0, size.Y + 0.5, 0)) * yaw,
		Color = DARK_WOOD,
		Material = Enum.Material.Wood,
		Parent = parent,
	})
end

-- A random point inside a faction's area that's off the roads, rails and camp
local function sceneryPointInFaction(name: string, margin: number): Vector3
	local point = Zones.RandomPointInFaction(name, rng, nil, nil, 0)
	for _ = 1, 20 do
		if not Landscape.IsNearGameplay(point, margin) and not Landscape.IsOnFeature(point, 2, true) then
			break
		end
		point = Zones.RandomPointInFaction(name, rng, nil, nil, 0)
	end
	return point
end

local function buildFactionArea(map: Folder, name: string)
	local faction = Config.Factions[name]
	local area = folder(name .. "Area", map)
	local center = faction.Center

	-- (The ground itself is terrain in the faction's colour; see buildTerrain.)

	-- Border posts in the faction's colour
	for deg = 0, 355, 6 do
		local a = math.rad(deg)
		local p = center + Vector3.new(math.cos(a), 0, math.sin(a)) * Config.Map.FactionRadius
		if Landscape.WaterDistance(p.X, p.Z) > 2 then
			Parts.Post(onGround(p) - Vector3.new(0, 0.5, 0), 0.5, 6.5, { Name = "BorderPost", Color = faction.Color, Material = Enum.Material.Wood, Parent = area })
		end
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

	-- Scenery. Groves, barns and rock piles give cover and break up long sight lines.
	local decor = folder("Decor", area)
	if name == "Warriors" then
		for _ = 1, 45 do
			buildTree(decor, sceneryPointInFaction(name, 3), Color3.fromRGB(58, 98, 48))
		end
		for _ = 1, 8 do -- pine groves
			local grove = sceneryPointInFaction(name, 22)
			for _ = 1, rng:NextInteger(6, 10) do
				local a = rng:NextNumber(0, math.pi * 2)
				local p = grove + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, 22)
				if not Landscape.IsNearGameplay(p, 3) then
					buildPine(decor, p)
				end
			end
		end
		for _ = 1, 10 do
			buildRock(decor, sceneryPointInFaction(name, 6), Color3.fromRGB(130, 120, 105), 4, 9)
		end
	elseif name == "Settlers" then
		for _ = 1, 20 do
			buildTree(decor, sceneryPointInFaction(name, 3), Color3.fromRGB(90, 140, 60))
		end
		for _ = 1, 16 do
			buildHayBale(decor, sceneryPointInFaction(name, 3))
		end
		for _ = 1, 4 do
			buildBarn(decor, sceneryPointInFaction(name, 18))
		end
		for _ = 1, 3 do -- orchards: little grids of fruit trees
			local corner = sceneryPointInFaction(name, 30)
			local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
			for row = 0, 2 do
				for col = 0, 3 do
					local p = corner + yaw:VectorToWorldSpace(Vector3.new(col * 10, 0, row * 10))
					if not Landscape.IsNearGameplay(p, 3) and not Landscape.IsOnFeature(p, 0, true) then
						buildTree(decor, p, Color3.fromRGB(110, 150, 60))
					end
				end
			end
		end
		-- a few fence runs
		for _ = 1, 8 do
			local start = onGround(sceneryPointInFaction(name, 14))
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
		local red = Color3.fromRGB(160, 82, 50)
		for _ = 1, 30 do
			buildRock(decor, sceneryPointInFaction(name, 8), red, 8, 22)
		end
		for _ = 1, 12 do
			buildHoodoo(decor, sceneryPointInFaction(name, 4), red)
		end
		for _ = 1, 18 do
			buildCactus(decor, sceneryPointInFaction(name, 3))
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

-- One random piece of scenery for a biome
local function buildBiomeScenery(parent: Instance, biome: string, p: Vector3)
	local roll = rng:NextNumber()
	if biome == "Desert" then
		if roll < 0.6 then
			buildCactus(parent, p)
		elseif roll < 0.85 then
			buildRock(parent, p, Color3.fromRGB(190, 150, 105), 3, 7)
		else
			buildDeadTree(parent, p)
		end
	elseif biome == "Scrub" then
		if roll < 0.55 then
			buildSage(parent, p)
		elseif roll < 0.78 then
			buildJuniper(parent, p)
		else
			buildRock(parent, p, Color3.fromRGB(150, 135, 115), 3, 8)
		end
	elseif biome == "Prairie" then
		if roll < 0.55 then
			buildGrassTuft(parent, p)
		elseif roll < 0.8 then
			buildCottonwood(parent, p)
		else
			buildRock(parent, p, Color3.fromRGB(140, 130, 115), 3, 7)
		end
	elseif biome == "Badlands" then
		local red = Color3.fromRGB(176, 104, 70)
		if roll < 0.4 then
			buildHoodoo(parent, p, red)
		elseif roll < 0.75 then
			buildRock(parent, p, red, 5, 14)
		elseif roll < 0.9 then
			buildDeadTree(parent, p)
		else
			buildCactus(parent, p)
		end
	end
end

local OUTCROP_COLORS = {
	Desert = Color3.fromRGB(196, 156, 108),
	Scrub = Color3.fromRGB(140, 128, 112),
	Prairie = Color3.fromRGB(130, 122, 110),
	Badlands = Color3.fromRGB(170, 96, 64),
}

local function randomNoMansLandSpot(margin: number, avoidHills: boolean): Vector3?
	local half = Config.Map.GroundSize / 2 - 50
	for _ = 1, 30 do
		local p = Vector3.new(rng:NextNumber(-half, half), 0, rng:NextNumber(-half, half))
		if
			Zones.GetZone(p) == "NoMansLand"
			and not Landscape.IsNearGameplay(p, margin)
			and not Landscape.IsOnFeature(p, if avoidHills then margin else 2, not avoidHills)
		then
			return p
		end
	end
	return nil
end

local function buildNoMansLand(map: Folder)
	local decor = folder("NoMansLandDecor", map)

	-- Scattered small scenery, by biome
	for _ = 1, 700 do
		local p = randomNoMansLandSpot(2, false)
		if p then
			buildBiomeScenery(decor, Landscape.BiomeAt(p.X, p.Z), p)
		end
	end

	-- Big boulder piles: cover and line-of-sight breaks
	for _ = 1, 40 do
		local p = randomNoMansLandSpot(22, false)
		if p then
			buildOutcrop(decor, p, OUTCROP_COLORS[Landscape.BiomeAt(p.X, p.Z)] or OUTCROP_COLORS.Scrub)
		end
	end

	-- Tree groves in the prairie and sagebrush
	local groves = 0
	for _ = 1, 200 do
		if groves >= 18 then
			break
		end
		local p = randomNoMansLandSpot(25, false)
		local biome = p and Landscape.BiomeAt(p.X, p.Z)
		if p and (biome == "Prairie" or biome == "Scrub") then
			groves += 1
			for _ = 1, rng:NextInteger(6, 11) do
				local a = rng:NextNumber(0, math.pi * 2)
				local t = p + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, 24)
				if not Landscape.IsNearGameplay(t, 3) and not Landscape.IsOnFeature(t, 1, true) then
					if biome == "Prairie" then
						buildCottonwood(decor, t)
					else
						buildJuniper(decor, t)
					end
				end
			end
		end
	end

	-- Cottonwoods along the river and around the lake
	local points = Landscape.River.Points
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local along = (b - a)
		local side = Vector3.new(-along.Z, 0, along.X).Unit
		for d = 0, along.Magnitude, 30 do
			for _, sign in { -1, 1 } do
				if rng:NextNumber() < 0.6 then
					local t = a + along.Unit * (d + rng:NextNumber(-8, 8)) + side * sign * rng:NextNumber(24, 44)
					local half = Config.Map.GroundSize / 2 - 10
					if math.abs(t.X) < half and not Landscape.IsNearGameplay(t, 3) and not Landscape.IsOnFeature(t, 1, true) then
						buildCottonwood(decor, t)
					end
				end
			end
		end
	end
	for _, c in Landscape.Lake.Circles do
		for _ = 1, 8 do
			local a = rng:NextNumber(0, math.pi * 2)
			local t = Vector3.new(c.X, 0, c.Z) + Vector3.new(math.cos(a), 0, math.sin(a)) * (c.Radius + rng:NextNumber(14, 30))
			if not Landscape.IsNearGameplay(t, 3) and not Landscape.IsOnFeature(t, 1, true) then
				buildCottonwood(decor, t)
			end
		end
	end
end

-- A plank bridge with rails and pilings, centred on `center`, running along `dir`
local function buildBridge(parent: Instance, name: string, center: Vector3, dir: Vector3, length: number, width: number)
	local cf = CFrame.lookAt(center, center + dir)
	Parts.Block({
		Name = name,
		Size = Vector3.new(width, 1, length),
		CFrame = cf * CFrame.new(0, -0.4, 0),
		Color = WOOD,
		Material = Enum.Material.WoodPlanks,
		Parent = parent,
	})
	for _, side in { -1, 1 } do
		Parts.Block({
			Name = "Railing",
			Size = Vector3.new(0.4, 0.4, length),
			CFrame = cf * CFrame.new(side * (width / 2 - 0.2), 3, 0),
			Color = DARK_WOOD,
			Material = Enum.Material.Wood,
			Parent = parent,
		})
		for z = -length / 2 + 2, length / 2 - 2, 8 do
			Parts.Block({
				Name = "Piling",
				Size = Vector3.new(0.8, 16, 0.8),
				CFrame = cf * CFrame.new(side * (width / 2 - 0.2), -5, z),
				Color = DARK_WOOD,
				Material = Enum.Material.Wood,
				Parent = parent,
			})
		end
	end
end

local function buildRiverCrossings(map: Folder)
	local bridges = folder("Bridges", map)
	-- The railway crosses on a trestle
	for _, crossing in Landscape.RiverTrackCrossings() do
		local radial = (crossing.Position * Vector3.new(1, 0, 1)).Unit
		local onTrack = radial * Config.Train.TrackRadius
		local tangent = Vector3.new(-radial.Z, 0, radial.X)
		buildBridge(bridges, "RailBridge", onTrack, tangent, Landscape.River.Width + 34, 14)
	end
	-- Two footbridges further up the river
	local points = Landscape.River.Points
	for _, i in { 2, 4 } do
		local a, b = points[i], points[i + 1]
		local mid = (a + b) / 2
		local across = Vector3.new(-(b - a).Z, 0, (b - a).X).Unit
		buildBridge(bridges, "FootBridge", mid, across, Landscape.River.Width + 16, 7)
	end
end

-- Signs at the foot of each named landmark
local function buildLandmarkSigns(map: Folder)
	local signs = folder("LandmarkSigns", map)
	local color = Color3.fromRGB(255, 232, 190)
	local function sign(text: string, at: Vector3)
		local post = Parts.Post(onGround(at) - Vector3.new(0, 0.5, 0), 0.5, 9, { Name = "LandmarkSign", Color = WOOD, Parent = signs })
		Parts.Label(post, text, color, 260, 6)
	end
	local function towardCentre(x: number, z: number): Vector3
		local v = Vector3.new(-x, 0, -z)
		return if v.Magnitude > 1 then v.Unit else Vector3.new(0, 0, 1)
	end
	for _, rock in Landscape.Rocks do
		if rock.Name then
			local radius = Landscape.ApronOf(rock)
			sign(rock.Name, Vector3.new(rock.X, 0, rock.Z) + towardCentre(rock.X, rock.Z) * (radius + 6))
		end
	end
	for _, hill in Landscape.Hills do
		if hill.Name then
			sign(hill.Name, Vector3.new(hill.X, 0, hill.Z) + towardCentre(hill.X, hill.Z) * (hill.Radius + 6))
		end
	end
	for _, mark in Landscape.Landmarks do
		if mark.Key == "RiverCanyon" or mark.Key == "SweetwaterLake" then
			sign(if mark.Key == "RiverCanyon" then Landscape.River.Name else mark.Name, mark.Position)
		end
	end
end

local function setUpLighting()
	Lighting.ClockTime = 15.5
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 130, 110)
	-- A little haze so far-off hills fade out and the map feels deeper
	if not Lighting:FindFirstChildOfClass("Atmosphere") then
		local atmosphere = Instance.new("Atmosphere")
		atmosphere.Density = 0.3
		atmosphere.Offset = 0.15
		atmosphere.Color = Color3.fromRGB(205, 182, 148)
		atmosphere.Decay = Color3.fromRGB(120, 100, 80)
		atmosphere.Glare = 0
		atmosphere.Haze = 1.2
		atmosphere.Parent = Lighting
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
	   and terrain you can see, move and decorate:
	       require(game.ServerScriptService.Server.MapBuilder).Build()
	   Save the place afterwards and the map stays in the file.

	2. When the game starts. If a "Map" folder is already in Workspace (because you
	   built it in Studio and maybe edited it), that map and the terrain are kept
	   as they are and nothing is rebuilt. Otherwise the default map is built
	   automatically (this wipes and rebuilds the terrain).

	   To get a fresh map after the layout changes, delete Workspace > Map (and
	   clear the terrain) in Studio, or just don't save a built map at all.

	Note: the game's rules use the positions in Config.Map and Shared/Landscape
	(where each faction area, hill, rock and the river are), not these parts.
	Moving decorations is fine; moving a whole faction area or a hill also needs
	Config.Map or Landscape changed to match.
]]
function MapBuilder.Build()
	local existing = Workspace:FindFirstChild("Map")
	if existing then
		return existing
	end

	removeTemplateLeftovers()
	setUpLighting()
	buildTerrain()

	local map = folder("Map", Workspace)
	buildEdgeWalls(map)
	for _, name in Config.FactionOrder do
		buildFactionArea(map, name)
	end
	buildTown(map)
	buildRiverCrossings(map)
	buildLandmarkSigns(map)
	buildNoMansLand(map)
	return map
end

return MapBuilder
