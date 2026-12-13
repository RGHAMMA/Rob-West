--[[
	MapBuilder: builds the map when the server starts.

	The layout (biomes, mountains, the river, the railway, faction home areas)
	is described in Shared/Landscape; see the notes at the top of that file.
	In short: mountains along the north, a big forest in the north-west (the
	Warriors), prairie across the west and middle with the river running
	through it (the Settlers on its south bank), sagebrush flats down the
	middle, badlands in the south-east (the Outlaws) and desert in the east.
	The neutral Trading Post town sits in the very centre (no fighting).

	The ground is Roblox terrain. Faction home areas use the ground of the
	biome they're in, and their edges are marked with coloured posts. Trees,
	rocks and buildings are simple placeholder parts.

	The game logic only cares about the positions in Config and Landscape, not
	about these parts.
]]

local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")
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
local CHUNK = 180 -- studs of ground written at a time (the map size divides by this)
local RAIL_DIRT = 8 -- studs either side of the railway with bare dirt instead of grass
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

-- Faction home areas take the ground of the biome they're in.
local function groundMaterialAt(x: number, z: number): Enum.Material
	return Landscape.Biomes[Landscape.BiomeAt(x, z)].Material
end

local function setTerrainLook(terrain: Terrain)
	for _, biome in Landscape.Biomes do
		terrain:SetMaterialColor(biome.Material, biome.Color)
	end
	terrain:SetMaterialColor(Landscape.BankMaterial, Landscape.BankColor)
	terrain:SetMaterialColor(Landscape.RockMaterial, Landscape.RockColor)
	terrain:SetMaterialColor(Landscape.TowerMaterial, Landscape.TowerColor)
	terrain.WaterColor = Color3.fromRGB(58, 104, 112)
	terrain.WaterTransparency = 0.55
	terrain.WaterReflectance = 0.25
	terrain.WaterWaveSize = 0.08
	terrain.WaterWaveSpeed = 6
	pcall(function()
		terrain.Decoration = true -- grass blades on the forest floor
	end)
end

type Bump = { X: number, Z: number, R: number, H: number, Material: Enum.Material? }

-- Flat ground, hills, rubble slopes and the water channels, written as voxels.
local function buildGroundTerrain(terrain: Terrain)
	local half = Config.Map.GroundSize / 2
	local bumps: { Bump } = Landscape.AllBumps()
	local keepCircles, keepSegments = Landscape.Keepouts()
	local blend = Landscape.FlatBlend * Config.Map.Scale

	-- Box around all the water, so most chunks can skip the water maths
	local wMinX, wMaxX, wMinZ, wMaxZ = math.huge, -math.huge, math.huge, -math.huge
	local pad = Landscape.River.EndWidth / 2 + 10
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

			-- Gameplay spots near this chunk: hills are smoothed flat around them
			local reach = blend + 4
			local nearCircles, nearSegments = {}, {}
			for _, c in keepCircles do
				local r = c.Radius + reach
				if c.X + r > x0 and c.X - r < x0 + CHUNK and c.Z + r > z0 and c.Z - r < z0 + CHUNK then
					table.insert(nearCircles, c)
				end
			end
			for _, seg in keepSegments do
				local r = seg.HalfWidth + reach
				local minX, maxX = math.min(seg.A.X, seg.B.X) - r, math.max(seg.A.X, seg.B.X) + r
				local minZ, maxZ = math.min(seg.A.Z, seg.B.Z) - r, math.max(seg.A.Z, seg.B.Z) + r
				if maxX > x0 and minX < x0 + CHUNK and maxZ > z0 and minZ < z0 + CHUNK then
					table.insert(nearSegments, seg)
				end
			end
			local hasKeepouts = #nearCircles > 0 or #nearSegments > 0
			local nearRail = {}
			for _, seg in nearSegments do
				if seg.Rail then
					table.insert(nearRail, seg)
				end
			end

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
					if h > 0 and hasKeepouts then
						local clearance = math.huge
						for _, c in nearCircles do
							local dx, dz = x - c.X, z - c.Z
							clearance = math.min(clearance, (math.sqrt(dx * dx + dz * dz) - c.Radius) * (c.Scale or 1))
						end
						for _, seg in nearSegments do
							clearance = math.min(clearance, Landscape.SegmentDistance(x, z, seg.A.X, seg.A.Z, seg.B.X, seg.B.Z) - seg.HalfWidth)
						end
						h *= Landscape.FlatMask(clearance)
					end
					if h > 55 then
						material = Landscape.RockMaterial -- bare rock up high
					end
					-- Bare dirt under and beside the railway, so no grass grows over the rails
					for _, seg in nearRail do
						if Landscape.SegmentDistance(x, z, seg.A.X, seg.A.Z, seg.B.X, seg.B.Z) < RAIL_DIRT then
							material = Enum.Material.Ground
							break
						end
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

-- Living trees are each their own Model, tagged so LumberService knows they
-- can be chopped. The trunk is the PrimaryPart.
local function treeModel(parent: Instance, kind: string): Model
	local model = Instance.new("Model")
	model.Name = kind
	model:SetAttribute("TreeKind", kind)
	CollectionService:AddTag(model, Config.Lumber.TreeTag)
	model.Parent = parent
	return model
end

local function buildTree(parent: Instance, pos: Vector3, canopyColor: Color3)
	pos = onGround(pos)
	local model = treeModel(parent, "Tree")
	local height = rng:NextNumber(10, 18)
	local trunk = Parts.Post(pos, 0.8, height, { Name = "Trunk", Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = model })
	Parts.Block({
		Name = "Canopy",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * rng:NextNumber(8, 12),
		Position = pos + Vector3.new(0, height, 0),
		Color = canopyColor,
		Material = Enum.Material.Grass,
		CanCollide = false,
		Parent = model,
	})
	model.PrimaryPart = trunk
	return model
end

-- Tall pine: a trunk with stacked, shrinking canopy blocks
local function buildPine(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local model = treeModel(parent, "Pine")
	local height = rng:NextNumber(16, 26)
	local green = Color3.fromRGB(46, 78, 44)
	local trunk = Parts.Post(pos, 0.7, height * 0.5, { Name = "Trunk", Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = model })
	for i = 0, 1 do
		local size = (1 - i * 0.4) * rng:NextNumber(9, 11)
		Parts.Block({
			Name = "Needles",
			Size = Vector3.new(size, height * 0.36, size),
			CFrame = CFrame.new(pos + Vector3.new(0, height * (0.42 + i * 0.3), 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
			Color = green,
			Material = Enum.Material.Grass,
			CanCollide = false,
			Parent = model,
		})
	end
	model.PrimaryPart = trunk
	return model
end

-- Cottonwood: big round canopy, grows by water
local function buildCottonwood(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local model = treeModel(parent, "Cottonwood")
	local height = rng:NextNumber(14, 22)
	local trunk = Parts.Post(pos, 1.1, height, { Name = "Trunk", Color = Color3.fromRGB(110, 96, 80), Material = Enum.Material.Wood, Parent = model })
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
			Parent = model,
		})
	end
	model.PrimaryPart = trunk
	return model
end

-- Juniper: short, dark and bushy
local function buildJuniper(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local model = treeModel(parent, "Juniper")
	local height = rng:NextNumber(5, 9)
	local trunk = Parts.Post(pos, 0.5, height * 0.5, { Name = "Trunk", Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = model })
	Parts.Block({
		Name = "Canopy",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(rng:NextNumber(6, 8), height, rng:NextNumber(6, 8)),
		Position = pos + Vector3.new(0, height * 0.7, 0),
		Color = Color3.fromRGB(62, 84, 58),
		Material = Enum.Material.Grass,
		CanCollide = false,
		Parent = model,
	})
	model.PrimaryPart = trunk
	return model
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

-- Points around a faction area's organic edge, every `spacing` studs
local function factionEdgePoints(name: string, spacing: number): { Vector3 }
	local faction = Config.Factions[name]
	local center = faction.Center
	local points = {}
	local limit = Landscape.FactionReach(name)
	local edge = Config.Map.GroundSize / 2 - 15
	local steps = math.floor(2 * math.pi * limit / spacing)
	for i = 0, steps - 1 do
		local a = (i / steps) * math.pi * 2
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		-- walk outwards until we leave the area (handles the river edge too)
		local r = Config.Map.FactionCampRadius
		while r < limit and Zones.GetZone(center + dir * (r + 4)) == name do
			r += 4
		end
		local p = center + dir * r
		-- no posts along the map's own edge (the area just runs out to it)
		if math.abs(p.X) < edge and math.abs(p.Z) < edge then
			table.insert(points, p)
		end
	end
	return points
end

local function buildFactionArea(map: Folder, name: string)
	local faction = Config.Factions[name]
	local area = folder(name .. "Area", map)
	local center = faction.Center

	-- The ground is the biome the area sits in. Its edge is marked with posts
	-- carrying the faction's colour, with gaps where roads and the river pass.
	local markers = folder("Boundary", area)
	for i, p in factionEdgePoints(name, 22) do
		if Landscape.WaterDistance(p.X, p.Z) > 3 and not Landscape.IsNearGameplay(p, -4) then
			local base = onGround(p) - Vector3.new(0, 0.5, 0)
			local post = Parts.Post(base, 0.45, 7, { Name = "BoundaryPost", Color = WOOD, Material = Enum.Material.Wood, Parent = markers })
			if i % 2 == 0 then
				Parts.Block({
					Name = "Banner",
					Size = Vector3.new(0.15, 2.4, 1.6),
					CFrame = CFrame.new(post.Position + Vector3.new(0, 2.2, 0)) * CFrame.Angles(0, (i * 0.7) % math.pi, 0) * CFrame.new(0, 0, 0.9),
					Color = faction.Color,
					Material = Enum.Material.Fabric,
					CanCollide = false,
					Parent = markers,
				})
			else
				Parts.Block({
					Name = "Band",
					Size = Vector3.new(1.05, 0.6, 1.05),
					Position = post.Position + Vector3.new(0, 2.6, 0),
					Color = faction.Color,
					Material = Enum.Material.Fabric,
					CanCollide = false,
					Parent = markers,
				})
			end
		end
	end

	-- Sign where the road from town enters the area
	local toTown = -Vector3.new(center.X, 0, center.Z).Unit
	local r = Config.Map.FactionCampRadius
	while r < Landscape.FactionReach(name) and Zones.GetZone(center + toTown * (r + 4)) == name do
		r += 4
	end
	local signPos = center + toTown * r + Vector3.new(-toTown.Z, 0, toTown.X) * 12
	local signPost = Parts.Post(onGround(signPos), 0.6, 10, { Name = "SignPost", Color = WOOD, Parent = area })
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

	-- A little faction flavour on top of the biome's own scenery
	local decor = folder("Decor", area)
	if name == "Warriors" then
		for _ = 1, 6 do -- tipis
			local p = onGround(sceneryPointInFaction(name, 12))
			for level = 0, 3 do
				Parts.Block({
					Name = "Tipi",
					Shape = Enum.PartType.Cylinder,
					Size = Vector3.new(2.4, 9 - level * 2.2, 9 - level * 2.2),
					CFrame = CFrame.new(p + Vector3.new(0, 1.2 + level * 2.3, 0)) * CFrame.Angles(0, 0, math.rad(90)),
					Color = Color3.fromRGB(214, 196, 160):Lerp(faction.Color, level == 3 and 0.6 or 0),
					Material = Enum.Material.Fabric,
					Parent = decor,
				})
			end
		end
	elseif name == "Settlers" then
		for _ = 1, 14 do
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
					if Zones.GetZone(p) == name and not Landscape.IsNearGameplay(p, 3) and not Landscape.IsOnFeature(p, 0, true) then
						buildTree(decor, p, Color3.fromRGB(110, 150, 60))
					end
				end
			end
		end
		for _ = 1, 8 do -- fence runs
			local start = onGround(sceneryPointInFaction(name, 14))
			Parts.Block({
				Name = "Fence",
				Size = Vector3.new(24, 3, 0.4),
				CFrame = CFrame.new(start + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
				Color = WOOD,
				Material = Enum.Material.Wood,
				Parent = decor,
			})
		end
	elseif name == "Outlaws" then
		for _ = 1, 4 do -- hideout shacks
			local p = onGround(sceneryPointInFaction(name, 16))
			local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
			Parts.Block({
				Name = "Shack",
				Size = Vector3.new(14, 9, 11),
				CFrame = CFrame.new(p + Vector3.new(0, 4, 0)) * yaw,
				Color = Color3.fromRGB(96, 74, 56),
				Material = Enum.Material.WoodPlanks,
				Parent = decor,
			})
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
		{ "Trading Post", 80, Vector3.new(26, 16, 18), Color3.fromRGB(150, 100, 60) },
		{ "Saloon", 115, Vector3.new(22, 20, 18), Color3.fromRGB(120, 70, 50) },
		{ "Bounty Board", 190, Vector3.new(12, 10, 2), DARK_WOOD },
		{ "General Store", 270, Vector3.new(20, 14, 16), Color3.fromRGB(170, 130, 80) },
		{ "Stables", 305, Vector3.new(24, 12, 16), Color3.fromRGB(110, 80, 50) },
	}
	-- Angles keep clear of the roads leaving town (about 37, 152, 220 and 358 degrees)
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

	-- Dirt roads from town to each faction's camp, and the wagon trail out through the desert
	local half = Config.Map.GroundSize / 2
	for _, road in Landscape.Roads do
		local a, b = road.A, road.B
		local dir = (b - a).Unit
		-- clip to outside the town square and inside the map
		local function inside(p: Vector3): boolean
			return math.abs(p.X) < half and math.abs(p.Z) < half and p.Magnitude > Config.Map.TownRadius
		end
		local length = (b - a).Magnitude
		local from, to = 0, length
		while from < length and not inside(a + dir * from) do
			from += 2
		end
		while to > from and not inside(a + dir * to) do
			to -= 2
		end
		if to - from > 4 then
			local mid = a + dir * ((from + to) / 2)
			Parts.Block({
				Name = road.Name,
				Size = Vector3.new(road.Width, 0.2, to - from),
				CFrame = CFrame.lookAt(mid + Vector3.new(0, 0.05, 0), mid + dir + Vector3.new(0, 0.05, 0)),
				Color = Color3.fromRGB(150, 115, 80),
				Material = Enum.Material.Ground,
				CanCollide = false,
				Parent = town,
			})
		end
	end
end

-- One random piece of scenery for a biome
local function buildBiomeScenery(parent: Instance, biome: string, p: Vector3)
	local roll = rng:NextNumber()
	if biome == "Desert" then
		if roll < 0.6 then
			buildCactus(parent, p)
		elseif roll < 0.85 then
			buildRock(parent, p, Color3.fromRGB(196, 160, 112), 3, 7)
		else
			buildDeadTree(parent, p)
		end
	elseif biome == "Scrub" then
		-- sagebrush flats: hardly any trees (just the odd juniper)
		if roll < 0.74 then
			buildSage(parent, p)
		elseif roll < 0.76 then
			buildJuniper(parent, p)
		else
			buildRock(parent, p, Color3.fromRGB(150, 135, 115), 3, 8)
		end
	elseif biome == "Prairie" then
		-- open grassland: trees mostly come in a few groves (buildScenery)
		if roll < 0.76 then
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
	elseif biome == "Forest" then
		if roll < 0.7 then
			buildPine(parent, p)
		elseif roll < 0.85 then
			buildTree(parent, p, Color3.fromRGB(70, 110, 52))
		else
			buildRock(parent, p, Color3.fromRGB(120, 116, 106), 3, 7)
		end
	elseif biome == "Mountains" then
		if roll < 0.5 then
			buildPine(parent, p)
		else
			buildRock(parent, p, Color3.fromRGB(120, 114, 108), 5, 14)
		end
	end
end

local OUTCROP_COLORS = {
	Desert = Color3.fromRGB(200, 162, 112),
	Scrub = Color3.fromRGB(140, 128, 112),
	Prairie = Color3.fromRGB(130, 122, 110),
	Badlands = Color3.fromRGB(170, 96, 64),
	Forest = Color3.fromRGB(116, 112, 104),
	Mountains = Color3.fromRGB(120, 114, 108),
}

-- A random spot for scenery: not in a camp, on a road, the railway or another gameplay spot.
local function randomScenerySpot(margin: number, biomeWanted: string?): Vector3?
	local half = Config.Map.GroundSize / 2 - 40
	for _ = 1, 40 do
		local p = Vector3.new(rng:NextNumber(-half, half), 0, rng:NextNumber(-half, half))
		if
			(not biomeWanted or Landscape.BiomeAt(p.X, p.Z) == biomeWanted)
			and not Landscape.IsNearGameplay(p, margin)
			and not Landscape.IsOnFeature(p, 2, true)
		then
			return p
		end
	end
	return nil
end

local function isClearForScenery(p: Vector3): boolean
	local half = Config.Map.GroundSize / 2 - 10
	return math.abs(p.X) < half and math.abs(p.Z) < half and not Landscape.IsNearGameplay(p, 3) and not Landscape.IsOnFeature(p, 1, true)
end

local function buildScenery(map: Folder)
	local decor = folder("Scenery", map)
	local scale = Config.Map.Scale

	-- The forest: clumps of pines. Most of the map's trees (and lumber) are here.
	for _ = 1, math.floor(340 * scale) do
		local p = randomScenerySpot(4, "Forest")
		if p then
			for _ = 1, rng:NextInteger(3, 6) do
				local a = rng:NextNumber(0, math.pi * 2)
				local t = p + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, 16)
				if isClearForScenery(t) then
					buildPine(decor, t)
				end
			end
		end
	end

	-- Scattered small scenery everywhere, by biome
	for _ = 1, math.floor(1000 * scale) do
		local p = randomScenerySpot(2)
		if p then
			buildBiomeScenery(decor, Landscape.BiomeAt(p.X, p.Z), p)
		end
	end

	-- Big boulder piles: cover and line-of-sight breaks
	for _ = 1, math.floor(50 * scale) do
		local p = randomScenerySpot(22)
		if p then
			buildOutcrop(decor, p, OUTCROP_COLORS[Landscape.BiomeAt(p.X, p.Z)] or OUTCROP_COLORS.Scrub)
		end
	end

	-- A few tree groves out on the prairie (none in the sagebrush flats)
	local groves = 0
	for _ = 1, 400 do
		if groves >= math.floor(9 * scale) then
			break
		end
		local p = randomScenerySpot(25, "Prairie")
		if p then
			groves += 1
			for _ = 1, rng:NextInteger(6, 10) do
				local a = rng:NextNumber(0, math.pi * 2)
				local t = p + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, 24)
				if isClearForScenery(t) then
					buildCottonwood(decor, t)
				end
			end
		end
	end

	-- Cottonwoods along the river and around the spring
	local points = Landscape.River.Points
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local along = (b - a)
		local side = Vector3.new(-along.Z, 0, along.X).Unit
		for d = 0, along.Magnitude, 30 do
			for _, sign in { -1, 1 } do
				if rng:NextNumber() < 0.35 then
					local t = a + along.Unit * (d + rng:NextNumber(-8, 8)) + side * sign * rng:NextNumber(26, 46)
					if isClearForScenery(t) then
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
			if isClearForScenery(t) then
				buildCottonwood(decor, t)
			end
		end
	end
end

-- A plank bridge with rails and pilings, centred on `center`, running along `dir`
local function buildBridge(parent: Instance, name: string, center: Vector3, dir: Vector3, length: number, width: number, railings: boolean)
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
		if railings then
			Parts.Block({
				Name = "Railing",
				Size = Vector3.new(0.4, 0.4, length),
				CFrame = cf * CFrame.new(side * (width / 2 - 0.2), 3, 0),
				Color = DARK_WOOD,
				Material = Enum.Material.Wood,
				Parent = parent,
			})
		end
		for z = -length / 2 + 2, length / 2 - 2, 8 do
			Parts.Block({
				Name = "Piling",
				Size = Vector3.new(0.8, 20, 0.8),
				CFrame = cf * CFrame.new(side * (width / 2 - 0.2), -10, z),
				Color = DARK_WOOD,
				Material = Enum.Material.Wood,
				Parent = parent,
			})
		end
	end
end

-- The gravel bed the railway sits on (TrainService lays the rails and ties on
-- top when the game starts). Over the river the trestle carries the track.
local function buildTrackBed(map: Folder)
	local bed = folder("TrackBed", map)
	local terrain = Workspace.Terrain
	local top = Config.Train.TrackBedHeight
	local half = Config.Map.GroundSize / 2 + 20
	local step = 12
	local slope = 5 -- width of each sloped side (you can walk up it)
	local gravel = Color3.fromRGB(120, 108, 96)
	for d = 0, Landscape.RailwayLength - 1, step do
		local a = Landscape.RailwayAt(d)
		local b = Landscape.RailwayAt(math.min(d + step, Landscape.RailwayLength))
		local mid = (a + b) / 2
		local onMap = math.max(math.abs(mid.X), math.abs(mid.Z)) < half
		-- Over open water the trestle carries the track; the bed runs right up to it on both banks
		if onMap and Landscape.WaterDistance(mid.X, mid.Z) > -2 then
			local length = (b - a).Magnitude
			local cf = CFrame.lookAt(mid, b)
			Parts.Block({
				Name = "Ballast",
				Size = Vector3.new(9, top + 1, length + 0.6),
				CFrame = cf * CFrame.new(0, (top - 1) / 2, 0),
				Color = gravel,
				Material = Enum.Material.Slate,
				Parent = bed,
			})
			-- sloped sides down to the ground (a wedge's slope faces its front)
			for _, side in { -1, 1 } do
				local outward = cf.RightVector * side
				local centre = cf.Position + outward * (4.5 + slope / 2) + Vector3.new(0, (top - 1) / 2, 0)
				Parts.Make("WedgePart", {
					Name = "Embankment",
					Size = Vector3.new(length + 0.6, top + 1, slope),
					CFrame = CFrame.lookAt(centre, centre + outward),
					Color = gravel,
					Material = Enum.Material.Ground,
					Parent = bed,
				})
			end
			-- Make sure no terrain pokes up through the track
			terrain:FillBlock(cf * CFrame.new(0, top + 6, 0), Vector3.new(14, 12, length + 1), Enum.Material.Air)
		end
	end
end

local function buildRiverCrossings(map: Folder)
	local bridges = folder("Bridges", map)
	-- The railway crosses on a trestle (no railings: the train is wider than the deck).
	-- Its deck is level with the gravel bed and reaches well onto both banks.
	for _, crossing in Landscape.RiverTrackCrossings() do
		buildBridge(bridges, "RailBridge", crossing.Position + Vector3.new(0, Config.Train.TrackBedHeight - 0.1, 0), crossing.Along, crossing.Span + 34, 14, false)
	end
	-- Roads cross on wooden bridges
	for _, crossing in Landscape.RiverRoadCrossings() do
		buildBridge(bridges, "RoadBridge", crossing.Position, crossing.Along, crossing.Span + 34, 16, true)
	end
	-- Footbridges along the river
	local points = Landscape.River.Points
	for _, fraction in { 0.25, 0.55, 0.85 } do
		local i = math.clamp(math.floor(#points * fraction), 1, #points - 1)
		local a, b = points[i], points[i + 1]
		local mid = (a + b) / 2
		if not Landscape.IsNearGameplay(mid, 20) then
			local across = Vector3.new(-(b - a).Z, 0, (b - a).X).Unit
			buildBridge(bridges, "FootBridge", mid, across, Landscape.RiverWidthAt(mid.X, mid.Z) + 18, 7, true)
		end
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
		if mark.Key == "RiverMouth" then
			sign(Landscape.River.Name, mark.Position)
		elseif mark.Key == "SweetwaterLake" or mark.Key == "MountainPass" then
			sign(mark.Name, mark.Position)
		end
		if mark.Key == "SweetwaterLake" then
			-- a plank jetty out into the lake (for fishing, later)
			local lake = Landscape.Lake.Circles[1]
			local toLake = (Vector3.new(lake.X, 0, lake.Z) - Vector3.new(mark.Position.X, 0, mark.Position.Z)).Unit
			local start = mark.Position + toLake * 4
			local length = 46
			local deckY = 2.2
			local cf = CFrame.lookAt(Vector3.new(start.X, deckY, start.Z), Vector3.new(start.X, deckY, start.Z) + toLake) * CFrame.new(0, 0, -length / 2)
			Parts.Block({
				Name = "FishingJetty",
				Size = Vector3.new(7, 0.6, length),
				CFrame = cf,
				Color = WOOD,
				Material = Enum.Material.WoodPlanks,
				Parent = signs,
			})
			for z = -length / 2 + 2, length / 2 - 1, 7 do
				for _, x in { -3.2, 3.2 } do
					Parts.Block({
						Name = "JettyPost",
						Size = Vector3.new(0.8, 20, 0.8),
						CFrame = cf * CFrame.new(x, -9.3 + 1.6, z),
						Color = WOOD,
						Material = Enum.Material.Wood,
						Parent = signs,
					})
				end
			end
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
	   built it in Studio and maybe edited it) and it was built for the current
	   Config.Map.LayoutVersion, that map and the terrain are kept as they are.
	   If it's from an older layout, it's thrown away and rebuilt, unless the
	   Map folder has its KeepCustomMap attribute ticked. With no saved map the
	   default map is built automatically.

	To throw away the saved map and build a fresh one in edit mode, run this in
	the Command Bar:
	       require(game.ServerScriptService.Server.MapBuilder).Rebuild()

	Note: the game's rules use the positions in Config.Map and Shared/Landscape
	(where each faction area, hill, rock and the river are), not these parts.
	Moving decorations is fine; moving a whole faction area or a hill also needs
	Config.Map or Landscape changed to match.
]]
-- Admin console: a choppable tree at a spot (kind "Pine", "Cottonwood", "Juniper" or "Tree").
function MapBuilder.SpawnTree(parent: Instance, position: Vector3, kind: string?): Model
	if kind == "Cottonwood" then
		return buildCottonwood(parent, position)
	elseif kind == "Juniper" then
		return buildJuniper(parent, position)
	elseif kind == "Tree" then
		return buildTree(parent, position, Color3.fromRGB(70, 110, 52))
	end
	return buildPine(parent, position)
end

function MapBuilder.Build()
	local existing = Workspace:FindFirstChild("Map")
	if existing then
		local version = existing:GetAttribute("LayoutVersion")
		if version == Config.Map.LayoutVersion or existing:GetAttribute("KeepCustomMap") == true then
			return existing
		end
		warn(`[Map] The saved Workspace > Map is from an older layout (version {version or "none"}, now {Config.Map.LayoutVersion}). Rebuilding it. Tick KeepCustomMap on the Map folder to keep yours instead.`)
		existing:Destroy()
		Workspace.Terrain:Clear()
	end

	removeTemplateLeftovers()
	setUpLighting()
	buildTerrain()

	local map = folder("Map", Workspace)
	map:SetAttribute("LayoutVersion", Config.Map.LayoutVersion)
	map:SetAttribute("KeepCustomMap", false)
	buildEdgeWalls(map)
	for _, name in Config.FactionOrder do
		buildFactionArea(map, name)
	end
	buildTown(map)
	buildRiverCrossings(map)
	buildTrackBed(map)
	buildLandmarkSigns(map)
	buildScenery(map)
	return map
end

-- Edit mode helper: throws away the saved map and terrain and builds a fresh one.
function MapBuilder.Rebuild()
	local existing = Workspace:FindFirstChild("Map")
	if existing then
		existing:Destroy()
	end
	Workspace.Terrain:Clear()
	local started = os.clock()
	local map = MapBuilder.Build()
	print(string.format("[Map] Built in %.1f seconds. Press Ctrl+S to save it into the place.", os.clock() - started))
	return map
end

return MapBuilder
