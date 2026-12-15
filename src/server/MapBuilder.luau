--[[
	MapBuilder: builds the map when the server starts.

	The layout (biomes, mountains, the river, the railway, faction home areas)
	is described in Shared/Landscape; see the notes at the top of that file.
	In short: mountains along the north, a big forest in the north-west (the
	Warriors), prairie across the west and middle with the river running
	through it (the Settlers on its south bank), sagebrush flats down the
	middle, badlands in the south-east (the Outlaws) and desert in the east.
	The neutral Trading Post town sits in the very centre (no fighting): a
	western main street built by TownBuilder.

	The ground is Roblox terrain. Faction home areas use the ground of the
	biome they're in, and their edges are marked with coloured posts. Cactus,
	rocks, wheat, tumbleweeds and trees are copies of the store models in
	ReplicatedStorage > Assets (see Shared/Assets): the pine forest with the
	Warriors' trails through it, oaks and spruces on the prairie, and one big
	wheat field. Every tree can be chopped. Buildings are placeholder parts.

	The game logic only cares about the positions in Config and Landscape, not
	about these parts.

	The coastal map (Workspace attribute MapLayout = Coastal) is built by the
	same code from its own shapes (Shared/CoastalShapes): the sea and beaches,
	islands, creeks, swamp pools, the wheat sea, spruce stands, wharves, the
	lighthouse, the wreck and the volcano's crater.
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
local TownBuilder = require(script.Parent.TownBuilder)
local HorizonBuilder = require(script.Parent.HorizonBuilder)
local Assets = require(ReplicatedStorage.Shared.Assets)
local TreeShape = require(ReplicatedStorage.Shared.TreeShape)
local Props = require(script.Parent.Props)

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
-- Studs of ground written at a time. Must be a multiple of RES so every chunk
-- starts on the voxel grid (WriteVoxels refuses unaligned regions).
local CHUNK = 188
local RAIL_DIRT = 8 -- studs either side of the railway with bare dirt instead of grass
local BOTTOM = -16 -- the ground is this thick (deeper under the sea)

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
		terrain.Decoration = true -- grass blades on Grass ground (the prairie and the woods on the coastal map, the forest floor on Classic)
	end)
end

type Bump = { X: number, Z: number, R: number, H: number, Material: Enum.Material? }

-- Flat ground, hills, rubble slopes and the water channels, written as voxels.
-- Where the terrain actually ends. It's written in whole chunks, so it runs a
-- little past the edge walls on every side.
local function terrainExtent(): { MinX: number, MaxX: number, MinZ: number, MaxZ: number }
	local bounds = Config.Map.Bounds
	local startX = math.floor(bounds.MinX / CHUNK) * CHUNK
	local startZ = math.floor(bounds.MinZ / CHUNK) * CHUNK
	return {
		MinX = startX,
		MaxX = startX + math.ceil((bounds.MaxX - startX) / CHUNK) * CHUNK,
		MinZ = startZ,
		MaxZ = startZ + math.ceil((bounds.MaxZ - startZ) / CHUNK) * CHUNK,
	}
end

local function buildGroundTerrain(terrain: Terrain)
	-- Chunks start on a whole number of chunks from 0, so every chunk sits on the
	-- 4-stud voxel grid (4,500 / 2 = 2,250 isn't a multiple of 4, which once made
	-- WriteVoxels fail and stopped the whole server from starting).
	local bounds = Config.Map.Bounds
	local startX = math.floor(bounds.MinX / CHUNK) * CHUNK
	local startZ = math.floor(bounds.MinZ / CHUNK) * CHUNK
	local bumps: { Bump } = Landscape.AllBumps()
	-- the coastal map's land has its own heights (Shared/Relief) and everything is
	-- levelled to its own height; the classic map's flat spots are all at 0
	local relief = Landscape.Relief
	local keepCircles, keepSegments
	if relief then
		keepCircles, keepSegments = Landscape.FlatTargets()
	else
		keepCircles, keepSegments = Landscape.Keepouts()
	end
	local blend = Landscape.FlatBlend * Config.Map.Scale

	local n = CHUNK // RES
	local waterLevel = Landscape.WaterLevel
	local chunksWritten = 0
	for x0 = startX, bounds.MaxX - 1, CHUNK do
		for z0 = startZ, bounds.MaxZ - 1, CHUNK do
			local near: { Bump } = {}
			for _, b in bumps do
				if b.X + b.R > x0 and b.X - b.R < x0 + CHUNK and b.Z + b.R > z0 and b.Z - b.R < z0 + CHUNK then
					table.insert(near, b)
				end
			end
			-- the river, lake, creeks, pools and sea near this chunk (nil if none)
			local water = Landscape.LocalWater(x0, z0, x0 + CHUNK, z0 + CHUNK)

			-- Gameplay spots near this chunk: hills are smoothed flat around them
			local reach = blend + 4
			local nearCircles, nearSegments = {}, {}
			for _, c in keepCircles do
				local r = c.Radius + (if relief then blend / (c.Scale or 1) + 4 else reach)
				if c.X + r > x0 and c.X - r < x0 + CHUNK and c.Z + r > z0 and c.Z - r < z0 + CHUNK then
					table.insert(nearCircles, c)
				end
			end
			for _, seg in keepSegments do
				local r = seg.HalfWidth + (if relief then blend / (seg.Scale or 1) + 4 else reach)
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
			local maxH, minH = 0, 0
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
					local lift = 0
					if relief then
						local base
						lift, base = relief.Lift(x, z)
						h = Landscape.Level(h + lift, base, x, z, nearCircles, nearSegments)
					elseif h > 0 and hasKeepouts then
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
					if h - lift > 55 then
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
					if water then
						local wd, atSea
						h, wd, atSea = water(h, x, z)
						-- muddy banks by fresh water; the sea shore keeps its sand (or swamp, or rock)
						if wd < 5 and not atSea then
							material = Landscape.BankMaterial
						elseif atSea and h < 2 then
							material = nil
						end
						inWater = wd < 0
					end
					hRow[k] = h
					mRow[k] = material or groundMaterialAt(x, z)
					wRow[k] = inWater
					if h > maxH then
						maxH = h
					end
					if h < minH then
						minH = h
					end
				end
			end

			-- Coastal map: steep ground (bluffs, canyon walls, cliffs, cuttings) is bare
			-- rock (red rock in the badlands), not grass or sand
			if relief then
				local steep = Landscape.SteepSlope
				for i = 1, n do
					local mRow = materials[i]
					for k = 1, n do
						local h = heights[i][k]
						local m = mRow[k]
						if h > 1 and not wet[i][k] and m ~= Landscape.BankMaterial and m ~= Landscape.RockMaterial then
							local hx = (heights[math.min(n, i + 1)][k] - heights[math.max(1, i - 1)][k]) / ((math.min(n, i + 1) - math.max(1, i - 1)) * RES)
							local hz = (heights[i][math.min(n, k + 1)] - heights[i][math.max(1, k - 1)]) / ((math.min(n, k + 1) - math.max(1, k - 1)) * RES)
							if hx * hx + hz * hz > steep * steep then
								mRow[k] = if m == Landscape.ButteMaterial then m else Landscape.RockMaterial
							end
						end
					end
				end
			end

			-- Fill the voxels
			local top = math.ceil(maxH / RES) * RES + RES
			local bottom = math.min(BOTTOM, math.floor((minH - 12) / RES) * RES) -- deeper under the sea
			local layers = (top - bottom) // RES
			local voxMaterials, voxOccupancy = {}, {}
			for i = 1, n do
				local mx, ox = {}, {}
				voxMaterials[i], voxOccupancy[i] = mx, ox
				for j = 1, layers do
					local yb = bottom + (j - 1) * RES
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
			local region = Region3.new(Vector3.new(x0, bottom, z0), Vector3.new(x0 + CHUNK, top, z0 + CHUNK))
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
		local r, height = rock.Radius, rock.Height
		-- On the coastal map the land under a rock can be raised: it stands on the
		-- lowest ground round its foot, so it never floats over a dip
		local ground = 0
		if Landscape.Relief then
			ground = math.huge
			for k = 0, 7 do
				local a = k / 8 * math.pi * 2
				ground = math.min(ground, (Landscape.Relief.Lift(rock.X + math.cos(a) * r * 1.15, rock.Z + math.sin(a) * r * 1.15)))
			end
		end
		local base = Vector3.new(rock.X, ground, rock.Z)
		-- rocks out at sea stand on the sea floor
		local low = math.min(-4, Landscape.HeightAt(rock.X, rock.Z) - ground - 4)
		local function column(offset: Vector3, radius: number, fromY: number, toY: number, material: Enum.Material)
			if fromY == -4 then
				fromY = low
			end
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

-- Smoke Island's crater (coastal map): dig out the volcano's top and leave a
-- crust of old lava in the bottom.
local function buildCrater(terrain: Terrain)
	local crater = Landscape.Coast and Landscape.Coast.Crater
	if not crater then
		return
	end
	local centre = Vector3.new(crater.X, 0, crater.Z)
	local top = Landscape.HeightAt(crater.X, crater.Z) + 20
	terrain:FillCylinder(CFrame.new(centre + Vector3.new(0, (crater.Floor + top) / 2, 0)), top - crater.Floor, crater.Radius, Enum.Material.Air)
	terrain:FillCylinder(CFrame.new(centre + Vector3.new(0, crater.Floor + 1, 0)), 4, crater.Radius * 0.9, Enum.Material.CrackedLava)
	terrain:FillCylinder(CFrame.new(centre + Vector3.new(0, crater.Floor - 6, 0)), 12, crater.Radius * 1.1, Enum.Material.Basalt)
end

local function buildTerrain()
	local terrain = Workspace.Terrain
	terrain:Clear()
	setTerrainLook(terrain)
	buildGroundTerrain(terrain)
	buildRocks(terrain)
	buildCrater(terrain)
end

-- The invisible walls round the map's edge. Roblox caps a part at 2,048 studs
-- long, so one part per side (as before) only covered the middle of each side
-- and left the corners open. Each side is now a row of shorter pieces that run
-- past the corners. They're one Persistent model, so every player always has
-- them, however far away the nearest piece's centre is.
local function buildEdgeWalls(map: Instance)
	for _, child in map:GetChildren() do
		if child.Name == "EdgeWall" or child.Name == "EdgeWalls" then
			child:Destroy() -- old single-part walls, or an older version of these
		end
	end
	local W = Config.Map.EdgeWalls
	local b = Config.Map.Bounds
	local model = Instance.new("Model")
	model.Name = "EdgeWalls"
	model:SetAttribute("Version", W.Version)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local height = W.Top - W.Bottom
	local midY = (W.Top + W.Bottom) / 2
	local t = W.Thickness
	-- one side: from `from` to `to` along it, at `fixed` across it (outside the edge)
	local function side(alongX: boolean, from: number, to: number, fixed: number)
		local length = to - from
		local count = math.max(1, math.ceil(length / W.PieceLength))
		local piece = length / count
		for i = 0, count - 1 do
			local centre = from + piece * (i + 0.5)
			local size = piece + t -- a little overlap between pieces
			Parts.Block({
				Name = "EdgeWall",
				Size = if alongX then Vector3.new(size, height, t) else Vector3.new(t, height, size),
				Position = if alongX then Vector3.new(centre, midY, fixed) else Vector3.new(fixed, midY, centre),
				Transparency = 1,
				CastShadow = false,
				Parent = model,
			})
		end
	end
	-- each wall stands just outside the edge and runs a wall's thickness past both corners
	side(true, b.MinX - t, b.MaxX + t, b.MinZ - t / 2) -- north
	side(true, b.MinX - t, b.MaxX + t, b.MaxZ + t / 2) -- south
	side(false, b.MinZ - t, b.MaxZ + t, b.MinX - t / 2) -- west
	side(false, b.MinZ - t, b.MaxZ + t, b.MaxX + t / 2) -- east
	model.Parent = map
end

-- True if the saved map's edge walls are missing or older than Config.Map.EdgeWalls.Version.
local function edgeWallsOutOfDate(map: Instance): boolean
	local walls = map:FindFirstChild("EdgeWalls")
	return walls == nil or walls:GetAttribute("Version") ~= Config.Map.EdgeWalls.Version
end

---------------------------------------------------------------------------
-- Scenery pieces
---------------------------------------------------------------------------

-- Admin console only: a plain choppable pine (the map's own trees are the
-- ones placed by hand in Workspace > ChoppableTrees).
local function buildPine(parent: Instance, pos: Vector3)
	pos = onGround(pos)
	local model = Instance.new("Model")
	model.Name = "Pine"
	model:SetAttribute("TreeKind", "Pine")
	CollectionService:AddTag(model, Config.Lumber.TreeTag)
	model.Parent = parent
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

-- Spots the camp decorations stand on, so trees aren't planted through them.
local occupied: { { Position: Vector3, Radius: number } } = {}
local function occupy(p: Vector3, radius: number)
	table.insert(occupied, { Position = Vector3.new(p.X, 0, p.Z), Radius = radius })
end
local function isOccupied(p: Vector3, radius: number): boolean
	for _, o in occupied do
		if ((o.Position - p) * Vector3.new(1, 0, 1)).Magnitude < o.Radius + radius then
			return true
		end
	end
	return false
end

local function groundYAt(x: number, z: number): number
	return onGround(Vector3.new(x, 0, z)).Y
end

-- Makes a placed store tree choppable (LumberService): measures its trunk,
-- tags it, and gives it an invisible post to bump into instead of the whole
-- canopy (so you can walk under the branches).
local function makeChoppable(model: Model)
	Assets.SetFlags(model, { CanCollide = false })
	if not TreeShape.Measure(model, groundYAt) then
		return
	end
	local base = model:GetAttribute("TrunkBase") :: Vector3
	local radius = model:GetAttribute("TrunkRadius") :: number
	Parts.Block({
		Name = "Collider",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(12, radius * 2, radius * 2),
		CFrame = CFrame.new(base + Vector3.new(0, 6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Transparency = 1,
		CanCollide = true,
		Parent = model,
	}).CastShadow = false
	CollectionService:AddTag(model, Config.Lumber.TreeTag)
end

-- One of the place owner's store models (Shared/Assets) standing on the ground at pos,
-- turned a random way. Returns nil if the model isn't in the place.
local function placeAsset(parent: Instance, name: string, pos: Vector3, scale: number?): Model?
	local info = Config.Assets.Scenery.Props[name] or {}
	local model = Assets.Clone(name, (scale or 1) * rng:NextNumber(info.MinScale or 1, info.MaxScale or 1))
	if not model then
		return nil
	end
	local tilt = math.rad(info.Tilt or 0)
	model:PivotTo(CFrame.new(onGround(pos)) * CFrame.Angles(rng:NextNumber(-tilt, tilt), rng:NextNumber(0, math.pi * 2), rng:NextNumber(-tilt, tilt)))
	local solid = info.Solid == true
	Assets.SetFlags(model, {
		Anchored = true,
		CanCollide = solid,
		CanQuery = solid, -- bullets go through grass and tumbleweeds
		CanTouch = false,
		CastShadow = info.Shadow ~= false,
	})
	model.Parent = parent
	if info.Tree then
		makeChoppable(model)
	end
	return model
end

-- Hay bales (the place owner's, from the hay wagon): one, a pair or a stack.
local function buildHayBale(parent: Instance, pos: Vector3, count: number?)
	pos = onGround(pos)
	occupy(pos, 5)
	Props.HayStack(parent, pos, rng, count)
end

-- A short straight fence of `pieces` pieces starting at `start`, turned a random way.
local function buildFenceRun(parent: Instance, name: string, start: Vector3, pieces: number, yaw: number?)
	local a = yaw or rng:NextNumber(0, math.pi * 2)
	local length = Props.FenceLength(name) * (1 - Config.Assets.Farm.Overlap) * pieces
	local finish = start + Vector3.new(math.cos(a), 0, math.sin(a)) * length
	occupy((start + finish) / 2, length / 2 + 2)
	Props.FenceRun(parent, name, start, finish, groundYAt)
end

-- The place owner's hay wagon on the ground at pos, turned `yaw` (random if nil).
local function buildHayWagon(parent: Instance, pos: Vector3, yaw: number?)
	pos = onGround(pos)
	occupy(pos, 9)
	Props.HayWagon(parent, CFrame.new(pos) * CFrame.Angles(0, yaw or rng:NextNumber(0, math.pi * 2), 0))
end

local function buildBarn(parent: Instance, pos: Vector3): (CFrame, Vector3)
	pos = onGround(pos)
	occupy(pos, 16)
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
	return CFrame.new(pos) * yaw, size
end

-- A barn with a little farm round it: a paddock fence on two sides behind it,
-- the hay wagon parked at one side and a stack of bales at the other.
local function buildFarm(parent: Instance, pos: Vector3, wagon: boolean)
	local farm = folder("Farm", parent)
	local frame, size = buildBarn(farm, pos)
	local F = Config.Assets.Farm
	local fence = F.Paddock
	-- paddock behind the barn (+Z): out from the back corners, then across
	local depth = Props.FenceLength(fence) * (1 - F.Overlap) * 2
	local back = size.Z / 2 + 1
	local left = frame * Vector3.new(-size.X / 2 - 2, 0, back)
	local right = frame * Vector3.new(size.X / 2 + 2, 0, back)
	local farLeft = frame * Vector3.new(-size.X / 2 - 2, 0, back + depth)
	local farRight = frame * Vector3.new(size.X / 2 + 2, 0, back + depth)
	Props.FenceRun(farm, fence, left, farLeft, groundYAt)
	Props.FenceRun(farm, fence, farLeft, farRight, groundYAt)
	Props.FenceRun(farm, fence, farRight, right, groundYAt)
	occupy(frame * Vector3.new(0, 0, back + depth / 2), math.max(size.X, depth) / 2 + 4)
	local yaw = select(2, frame:ToOrientation())
	if wagon then
		buildHayWagon(farm, frame * Vector3.new(size.X / 2 + 11, 0, -size.Z / 4), yaw)
	end
	buildHayBale(farm, frame * Vector3.new(-size.X / 2 - 6, 0, -size.Z / 4))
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

-- Points along a faction area's real edge (the round part and its Extend
-- land, Landscape.FactionAt), about `spacing` studs apart. Found by testing a
-- grid over the whole area and keeping the inside cells next to an outside one.
local function factionEdgePoints(name: string, spacing: number): { { Position: Vector3, Out: Vector3 } }
	local center = Config.Factions[name].Center
	local reach = Landscape.FactionReach(name) + 16
	local step = 8
	local known: { [number]: boolean } = {}
	local function inside(x: number, z: number): boolean
		-- each grid cell is asked about up to five times, so remember the answers
		local key = math.floor((x - center.X) / step + 0.5) * 100003 + math.floor((z - center.Z) / step + 0.5)
		local answer = known[key]
		if answer == nil then
			answer = Landscape.FactionAt(x, z) == name
			known[key] = answer
		end
		return answer
	end
	local candidates = {}
	for x = center.X - reach, center.X + reach, step do
		for z = center.Z - reach, center.Z + reach, step do
			if inside(x, z) then
				local outX, outZ = 0, 0
				for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
					if not inside(x + d[1] * step, z + d[2] * step) then
						outX += d[1]
						outZ += d[2]
					end
				end
				-- an edge cell, and not along the map's own edge (the area just runs out to it)
				if (outX ~= 0 or outZ ~= 0) and Landscape.InBounds(x, z, 15) then
					local outward = Vector3.new(outX, 0, outZ)
					table.insert(candidates, {
						Position = Vector3.new(x, 0, z),
						Out = if outward.Magnitude > 0 then outward.Unit else Vector3.new(1, 0, 0),
						Angle = math.atan2(z - center.Z, x - center.X),
					})
				end
			end
		end
	end
	-- walk round the edge keeping one point every `spacing` studs
	table.sort(candidates, function(p, q)
		return p.Angle < q.Angle
	end)
	local kept = {}
	for _, c in candidates do
		local ok = true
		for i = #kept, math.max(1, #kept - 40), -1 do
			if (kept[i].Position - c.Position).Magnitude < spacing then
				ok = false
				break
			end
		end
		if ok and #kept > 0 and (kept[1].Position - c.Position).Magnitude < spacing then
			ok = false
		end
		if ok then
			table.insert(kept, c)
		end
	end
	return kept
end

-- Faction-themed border markers (each `cf` stands on the ground, facing out
-- of the area along its LookVector).
local BONE = Color3.fromRGB(232, 222, 196)
local function block(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, collide: boolean?)
	return Parts.Block({
		Name = name,
		Size = size,
		CFrame = cf,
		Color = color,
		Material = material or Enum.Material.Wood,
		CanCollide = collide == true,
		Parent = parent,
	})
end

-- Outlaws: a crooked post with a steer skull nailed on top and a red rag.
-- Every third one is a little "KEEP OUT" board with crossed bones instead.
local function outlawMarker(parent: Instance, cf: CFrame, i: number, color: Color3)
	local m = Instance.new("Model")
	m.Name = "BorderMarker"
	m.Parent = parent
	local lean = CFrame.Angles(math.rad(rng:NextNumber(-6, 6)), 0, math.rad(rng:NextNumber(-6, 6)))
	local post = cf * lean
	block(m, "Post", Vector3.new(0.7, 7.5, 0.7), post * CFrame.new(0, 3.25, 0), DARK_WOOD, Enum.Material.Wood, true)
	if i % 3 == 0 then
		local board = post * CFrame.new(0, 5.2, -0.45)
		block(m, "Board", Vector3.new(3.6, 1.6, 0.2), board, Color3.fromRGB(110, 80, 56), Enum.Material.WoodPlanks)
		for _, a in { 35, -35 } do
			block(m, "Bone", Vector3.new(2.6, 0.28, 0.12), board * CFrame.new(0, 0, -0.16) * CFrame.Angles(0, 0, math.rad(a)), BONE, Enum.Material.SmoothPlastic)
		end
		local label = Instance.new("SurfaceGui")
		label.Face = Enum.NormalId.Front
		label.CanvasSize = Vector2.new(180, 80)
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundTransparency = 1
		text.Font = Enum.Font.Fantasy
		text.TextScaled = true
		text.TextColor3 = Color3.fromRGB(150, 30, 26)
		text.Text = "KEEP OUT"
		text.Parent = label
		label.Parent = m:FindFirstChild("Board")
	else
		-- skull: cranium, snout, dark eye holes and long horns
		local head = post * CFrame.new(0, 6.9, -0.55)
		block(m, "Skull", Vector3.new(1.3, 1.1, 0.9), head, BONE, Enum.Material.SmoothPlastic)
		block(m, "Snout", Vector3.new(0.8, 1.3, 0.6), head * CFrame.new(0, -1, -0.1), BONE, Enum.Material.SmoothPlastic)
		for _, side in { -1, 1 } do
			block(m, "Eye", Vector3.new(0.3, 0.3, 0.1), head * CFrame.new(side * 0.32, 0, -0.46), Color3.fromRGB(30, 24, 20), Enum.Material.SmoothPlastic)
			block(m, "Horn", Vector3.new(1.6, 0.28, 0.28), head * CFrame.new(side * 1.3, 0.4, 0) * CFrame.Angles(0, 0, math.rad(side * 25)), BONE, Enum.Material.SmoothPlastic)
			block(m, "HornTip", Vector3.new(0.7, 0.2, 0.2), head * CFrame.new(side * 2.15, 1.05, 0) * CFrame.Angles(0, 0, math.rad(side * 70)), BONE, Enum.Material.SmoothPlastic)
		end
		block(m, "Rag", Vector3.new(0.75, 1.4, 0.08), post * CFrame.new(0.3, 4.6, -0.4) * CFrame.Angles(0, 0, math.rad(10)), color, Enum.Material.Fabric)
	end
end

-- Warriors: a painted pole in the faction's colours with feathers tied at
-- the top. Every other one carries a round hide shield.
local function warriorMarker(parent: Instance, cf: CFrame, i: number, color: Color3)
	local m = Instance.new("Model")
	m.Name = "BorderMarker"
	m.Parent = parent
	local height = 8
	Parts.Post(cf.Position - Vector3.new(0, 0.5, 0), 0.35, height + 0.5, { Name = "Pole", Color = Color3.fromRGB(150, 110, 70), Material = Enum.Material.Wood, Parent = m })
	local bands = { color, Color3.fromRGB(60, 160, 150), Color3.fromRGB(30, 28, 26), color }
	for b, bandColor in bands do
		Parts.Post(cf.Position + Vector3.new(0, 3 + b * 1.1, 0), 0.38, 0.5, { Name = "Paint", Color = bandColor, Material = Enum.Material.SmoothPlastic, CanCollide = false, Parent = m })
	end
	local top = cf * CFrame.new(0, height - 0.3, 0)
	for f = 1, 3 do
		local feather = top * CFrame.Angles(0, math.rad(f * 120 + i * 17), 0) * CFrame.Angles(math.rad(-28), 0, 0) * CFrame.new(0, 0.9, 0)
		block(m, "Feather", Vector3.new(0.35, 1.8, 0.08), feather, Color3.fromRGB(240, 236, 224), Enum.Material.SmoothPlastic)
		block(m, "FeatherTip", Vector3.new(0.36, 0.5, 0.09), feather * CFrame.new(0, 0.75, 0), Color3.fromRGB(30, 28, 26), Enum.Material.SmoothPlastic)
	end
	if i % 2 == 0 then
		local shield = cf * CFrame.new(0, 4.4, -0.45)
		local disc = block(m, "Shield", Vector3.new(0.15, 2.4, 2.4), shield * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(214, 190, 150), Enum.Material.Fabric)
		disc.Shape = Enum.PartType.Cylinder
		local mark = block(m, "ShieldMark", Vector3.new(0.17, 1, 1), shield * CFrame.new(0, 0, -0.02) * CFrame.Angles(0, math.rad(90), 0), color, Enum.Material.SmoothPlastic)
		mark.Shape = Enum.PartType.Cylinder
		for _, side in { -1, 1 } do
			block(m, "Hang", Vector3.new(0.12, 1.1, 0.12), shield * CFrame.new(side * 0.7, -1.6, 0), Color3.fromRGB(240, 236, 224), Enum.Material.SmoothPlastic)
		end
	end
end

-- Settlers: a squared fence post with a short split rail, a blue pennant on
-- top and, every other post, a hanging lantern.
local function settlerMarker(parent: Instance, cf: CFrame, i: number, color: Color3)
	local m = Instance.new("Model")
	m.Name = "BorderMarker"
	m.Parent = parent
	block(m, "Post", Vector3.new(0.8, 7, 0.8), cf * CFrame.new(0, 3, 0), WOOD, Enum.Material.Wood, true)
	block(m, "PostCap", Vector3.new(1, 0.3, 1), cf * CFrame.new(0, 6.6, 0), DARK_WOOD)
	for _, y in { 2, 3.8 } do
		block(m, "Rail", Vector3.new(5, 0.35, 0.35), cf * CFrame.new(-2.2, y, 0) * CFrame.Angles(0, 0, math.rad(4)), WOOD)
	end
	-- pennant on a little mast
	block(m, "Mast", Vector3.new(0.15, 2.4, 0.15), cf * CFrame.new(0, 7.9, 0), DARK_WOOD)
	local flag = block(m, "Pennant", Vector3.new(0.08, 1, 1.8), cf * CFrame.new(0, 8.5, 0.95) * CFrame.Angles(math.rad(-6), 0, 0), color, Enum.Material.Fabric)
	flag.Shape = Enum.PartType.Wedge
	if i % 2 == 0 then
		local arm = cf * CFrame.new(0, 5.6, -0.4)
		block(m, "LanternArm", Vector3.new(0.15, 0.15, 1.2), arm * CFrame.new(0, 0, -0.5), Color3.fromRGB(40, 40, 40), Enum.Material.Metal)
		block(m, "Lantern", Vector3.new(0.6, 0.8, 0.6), arm * CFrame.new(0, -0.6, -1), Color3.fromRGB(255, 200, 110), Enum.Material.Neon)
		block(m, "LanternTop", Vector3.new(0.7, 0.2, 0.7), arm * CFrame.new(0, -0.1, -1), Color3.fromRGB(40, 40, 40), Enum.Material.Metal)
	end
end

local MARKERS = { Outlaws = outlawMarker, Warriors = warriorMarker, Settlers = settlerMarker }

-- The faction's border markers round the edge of its home area (with gaps
-- where roads, the railway and water pass).
local function buildBoundary(area: Instance, name: string)
	local markers = folder("Boundary", area)
	local faction = Config.Factions[name]
	local make = MARKERS[name] or settlerMarker
	for i, point in factionEdgePoints(name, Config.Map.BorderMarkerSpacing) do
		local p = point.Position
		-- (no markers along the sea shore: the area just runs down to the water)
		if Landscape.WaterDistance(p.X, p.Z) > 3 and Landscape.SeaDistance(p.X, p.Z, 50) > 45 and not Landscape.IsNearGameplay(p, -4) and not Landscape.IsOnFeature(p, 1, true) then
			local base = onGround(p) - Vector3.new(0, 0.3, 0)
			make(markers, CFrame.lookAt(base, base + point.Out), i, faction.Color)
		end
	end
end

-- A little faction flavour on top of the biome's own scenery
local function buildDecor(area: Instance, name: string)
	local faction = Config.Factions[name]
	local center = faction.Center
	local decor = folder("Decor", area)
	if name == "Warriors" then
		-- The place owner's medium teepee (sized so a player fits through the door), in a
		-- loose ring round the camp with the doors turned towards the fire
		for i = 1, 6 do
			local a = (i / 6) * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
			local p = center + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(60, 85)
			if Landscape.IsNearGameplay(p, 6) or Landscape.IsOnFeature(p, 2, true) or Landscape.TrailDistance(p.X, p.Z) < 14 then
				p = sceneryPointInFaction(name, 14)
			end
			local ground = onGround(p)
			occupy(ground, 13)
			local teepee = Assets.Clone("Teepee")
			if teepee then
				teepee:PivotTo(CFrame.lookAt(ground, Vector3.new(center.X, ground.Y, center.Z)))
				Assets.SetFlags(teepee, { Anchored = true, CanTouch = false })
				teepee.Parent = decor
			end
		end
		-- a stick-fence horse pen beside the camp
		local pen = Config.Assets.Farm.BraveCorral
		local fence = Config.Assets.Farm.Fences.Warriors
		for _ = 1, 12 do
			local a = rng:NextNumber(0, math.pi * 2)
			local p = center + Vector3.new(math.cos(a), 0, math.sin(a)) * pen.Distance
			if not (Landscape.IsNearGameplay(p, pen.Radius) or Landscape.IsOnFeature(p, pen.Radius, true) or isOccupied(p, pen.Radius)) then
				local ground = onGround(p)
				occupy(ground, pen.Radius + 2)
				local ring = folder("Corral", decor)
				local n = math.max(6, math.ceil(2 * math.pi * pen.Radius / (Props.FenceLength(fence) * (1 - Config.Assets.Farm.Overlap))))
				for i = 0, n - 1 do
					if i ~= 0 then -- a gap for the gate
						local a1, a2 = i / n * math.pi * 2, (i + 1) / n * math.pi * 2
						Props.FenceRun(
							ring,
							fence,
							ground + Vector3.new(math.cos(a1), 0, math.sin(a1)) * pen.Radius,
							ground + Vector3.new(math.cos(a2), 0, math.sin(a2)) * pen.Radius,
							groundYAt
						)
					end
				end
				buildHayBale(ring, ground, 2)
				break
			end
		end
	elseif name == "Settlers" then
		local F = Config.Assets.Farm
		for _ = 1, F.SettlerHay do
			buildHayBale(decor, sceneryPointInFaction(name, 3))
		end
		for i = 1, 4 do
			buildFarm(decor, sceneryPointInFaction(name, 18), i <= F.SettlerWagons)
		end
		for _ = 1, F.SettlerFences do -- picket fence runs
			buildFenceRun(decor, F.Fences.Settlers, onGround(sceneryPointInFaction(name, 14)), rng:NextInteger(2, 4))
		end
	elseif name == "Outlaws" then
		for _ = 1, 4 do -- hideout shacks
			local p = onGround(sceneryPointInFaction(name, 16))
			occupy(p, 11)
			local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
			Parts.Block({
				Name = "Shack",
				Size = Vector3.new(14, 9, 11),
				CFrame = CFrame.new(p + Vector3.new(0, 4, 0)) * yaw,
				Color = Color3.fromRGB(96, 74, 56),
				Material = Enum.Material.WoodPlanks,
				Parent = decor,
			})
			-- a darkwood fence off one side of the shack
			if Config.Assets.Farm.OutlawFences then
				local side = yaw * Vector3.new(9, 0, -5.5)
				buildFenceRun(decor, Config.Assets.Farm.Fences.Outlaws, p + side, rng:NextInteger(1, 2), select(2, yaw:ToOrientation()) * -1)
			end
		end
	end
end

local function buildFactionArea(map: Folder, name: string)
	local faction = Config.Factions[name]
	local area = folder(name .. "Area", map)
	local center = Landscape.SurfaceAt(faction.Center) -- (its level ground, which on the coastal map can be up high)

	-- The ground is the biome the area sits in. Its edge is marked with the
	-- faction's own border markers.
	buildBoundary(area, name)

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

	buildDecor(area, name)
end

-- Coastal map: the roads follow the land (Landscape.RoadLines), so each is a
-- chain of straight pieces, each as long as the road stays straight and level.
local function buildRoadLines(parent: Instance)
	local function inside(p: Vector3): boolean
		return Landscape.InBounds(p.X, p.Z) and (p * Vector3.new(1, 0, 1)).Magnitude > Config.Map.TownRadius
	end
	local lift = Vector3.new(0, 0.25, 0)
	for _, line in Landscape.RoadLines() do
		local points = line.Points
		local i = 1
		while i < #points do
			-- stretch the piece while every point in between stays on its line
			local j = i + 1
			while j < #points and (points[j + 1] - points[i]).Magnitude < 220 do
				local a, b = points[i], points[j + 1]
				local ok = true
				for k = i + 1, j do
					local q = points[k]
					local t = (q - a):Dot(b - a) / (b - a):Dot(b - a)
					if (a:Lerp(b, t) - q).Magnitude > 0.12 then
						ok = false
						break
					end
				end
				if not ok then
					break
				end
				j += 1
			end
			local a, b = points[i], points[j]
			if inside(a) and inside(b) and (b - a).Magnitude > 1 then
				local mid = (a + b) / 2
				Parts.Block({
					Name = line.Name,
					Size = Vector3.new(line.Width, 0.2, (b - a).Magnitude + 0.5),
					CFrame = CFrame.lookAt(mid + lift, b + lift),
					Color = Color3.fromRGB(150, 115, 80),
					Material = Enum.Material.Ground,
					CanCollide = false,
					Parent = parent,
				})
			end
			i = j
		end
	end
end

-- The Trading Post: a western main street (see TownBuilder and Shared/Town),
-- plus the dirt roads out of town.
local function buildTown(map: Folder)
	local town = TownBuilder.Build(map)

	-- Dirt roads from town to each faction's camp (and the wharf), and the wagon trails
	if Landscape.Relief then
		buildRoadLines(town)
		return
	end
	for _, road in Landscape.Roads do
		local a, b = road.A, road.B
		local dir = (b - a).Unit
		-- clip to outside the town square and inside the map
		local function inside(p: Vector3): boolean
			return Landscape.InBounds(p.X, p.Z) and p.Magnitude > Config.Map.TownRadius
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

-- True if scenery `room` studs wide can stand at p: off roads, camps, the
-- railway, rocks, water and the forest trails.
local function isClear(p: Vector3, room: number): boolean
	return not Landscape.IsNearGameplay(p, room)
		and not isOccupied(p, room)
		and not Landscape.IsOnFeature(p, 2, true)
		and Landscape.WaterDistance(p.X, p.Z) > room + 2
		and Landscape.TrailDistance(p.X, p.Z) > Landscape.TrailWidth / 2 + room
end

-- Room for soft plants (wheat): like isClear, but buffalo grazing ground and
-- stampede lanes are fine.
local function isPlantable(p: Vector3, room: number): boolean
	return Landscape.PlantClearance(p.X, p.Z) >= room
		and not isOccupied(p, room)
		and not Landscape.IsOnFeature(p, 2, true)
		and Landscape.WaterDistance(p.X, p.Z) > room + 2
end

-- One random piece of scenery for a biome (Config.Assets.Scenery.Biomes says
-- how often each prop turns up; the rest of the rolls leave the spot empty).
local function buildBiomeScenery(parent: Instance, biome: string, p: Vector3)
	local mix = Config.Assets.Scenery.Biomes[biome]
	if not mix then
		return
	end
	local roll = rng:NextNumber()
	for _, entry in mix do
		roll -= entry.Chance
		if roll < 0 then
			if entry.Patch then
				-- a little patch of them (wheat)
				local count = rng:NextInteger(entry.Patch[1], entry.Patch[2])
				local room = (Config.Assets.Scenery.Props[entry.Name] or {}).Room or 2
				for _ = 1, count do
					local a = rng:NextNumber(0, math.pi * 2)
					local t = p + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, entry.Radius or 5)
					if isClear(t, room) then
						placeAsset(parent, entry.Name, t, entry.Scale)
					end
				end
			elseif isClear(p, (Config.Assets.Scenery.Props[entry.Name] or {}).Room or 2) then
				placeAsset(parent, entry.Name, p, entry.Scale)
			end
			return
		end
	end
end

-- A random spot for scenery: not in a camp, on a road, the railway or another gameplay spot.
local function randomScenerySpot(margin: number, biomeWanted: string?): Vector3?
	for _ = 1, 40 do
		local p = Landscape.RandomPoint(rng, 40)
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

-- The pine forest: the place owner's grey and red pines on a jittered grid over the
-- Forest biome, with clearings here and there and the trails kept clear.
-- (The coastal map's spruce stands use the same code: F.Biome names the biome.)
local function buildForest(parent: Instance, F)
	local biome = F.Biome or "Forest"
	local kinds = {}
	for _, name in F.Trees do
		if Assets.Has(name) then
			table.insert(kinds, name)
		end
	end
	if #kinds == 0 then
		return
	end
	local forest = folder(if biome == "Forest" then "Forest" else biome .. "Forest", parent)
	local bounds = Config.Map.Bounds
	local count = 0
	for x = bounds.MinX + 20, bounds.MaxX - 20, F.Spacing do
		for z = bounds.MinZ + 20, bounds.MaxZ - 20, F.Spacing do
			local p = Vector3.new(x + rng:NextNumber(-0.4, 0.4) * F.Spacing, 0, z + rng:NextNumber(-0.4, 0.4) * F.Spacing)
			if
				Landscape.BiomeAt(p.X, p.Z) == biome
				and rng:NextNumber() < F.Fill
				and math.noise(p.X / 240, p.Z / 240, 3.7) < 0.5 - F.Clearings
				and Landscape.TrailDistance(p.X, p.Z) > F.TrailClearance
				and isClear(p, 4)
				and not isOccupied(p, 6)
			then
				local name = kinds[rng:NextInteger(1, #kinds)]
				local model = Assets.Clone(name, rng:NextNumber(F.MinScale, F.MaxScale))
				if model then
					model:PivotTo(CFrame.new(onGround(p)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0))
					Assets.SetFlags(model, { Anchored = true, CanTouch = false })
					model.Parent = forest
					makeChoppable(model)
					count += 1
				end
			end
		end
		if RunService:IsRunning() then
			task.wait() -- don't freeze the server while planting thousands of trees
		end
	end
	print(`[Map] Planted {count} {if biome == "Forest" then "forest" else string.lower(biome)} trees.`)
end

-- Bare dirt along the forest trails (the grass is worn away).
local function paintTrails()
	local terrain = Workspace.Terrain
	local step = Landscape.TrailWidth / 2
	for _, trail in Landscape.ForestTrails do
		for i = 1, #trail - 1 do
			local a, b = trail[i], trail[i + 1]
			local length = (b - a).Magnitude
			for d = 0, length, step do
				local p = a + (b - a).Unit * d
				local y = groundYAt(p.X, p.Z)
				local w = Landscape.TrailWidth / 2
				local region = Region3.new(Vector3.new(p.X - w, y - 8, p.Z - w), Vector3.new(p.X + w, y + 4, p.Z + w)):ExpandToGrid(4)
				for _, material in { Enum.Material.Grass, Enum.Material.LeafyGrass } do
					terrain:ReplaceMaterial(region, 4, material, Enum.Material.Ground)
				end
			end
		end
	end
end

-- One big field of wheat on the prairie (Config.Assets.Scenery.WheatField; the
-- coastal map has a list of them in WheatFields).
local function buildWheatField(parent: Instance, W)
	if not W or not Assets.Has("Wheat") then
		return
	end
	local field = folder("WheatField", parent)
	local turn = CFrame.Angles(0, math.rad(W.Yaw or 0), 0)
	for x = -W.Size.X / 2, W.Size.X / 2, W.Spacing do
		for z = -W.Size.Z / 2, W.Size.Z / 2, W.Spacing do
			local p = W.Center + turn:VectorToWorldSpace(Vector3.new(x + rng:NextNumber(-0.6, 0.6), 0, z + rng:NextNumber(-0.6, 0.6)))
			if isClear(p, 1) then
				placeAsset(field, "Wheat", p)
			end
		end
	end
end

-- The wheat sea (coastal map): a patch of wheat every few studs over the
-- whole WheatSea biome (Config.Assets.Scenery.WheatSea).
local function buildWheatSea(parent: Instance)
	local W = Config.Assets.Scenery.WheatSea
	if not W or not Landscape.Biomes.WheatSea or not Assets.Has("Wheat") then
		return
	end
	local sea = folder("WheatSea", parent)
	local bounds = Config.Map.Bounds
	local count = 0
	for x = bounds.MinX + 20, bounds.MaxX - 20, W.Spacing do
		for z = bounds.MinZ + 20, bounds.MaxZ - 20, W.Spacing do
			local p = Vector3.new(x + rng:NextNumber(-0.4, 0.4) * W.Spacing, 0, z + rng:NextNumber(-0.4, 0.4) * W.Spacing)
			if Landscape.BiomeAt(p.X, p.Z) == "WheatSea" then
				for _ = 1, rng:NextInteger(W.Patch[1], W.Patch[2]) do
					local a = rng:NextNumber(0, math.pi * 2)
					local t = p + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, W.Radius)
					-- wheat grows over the herds' grazing ground and the stampede lanes too
					if isPlantable(t, 1) then
						placeAsset(sea, "Wheat", t)
						count += 1
					end
				end
			end
		end
		if RunService:IsRunning() then
			task.wait()
		end
	end
	print(`[Map] Grew {count} wheat in the wheat sea.`)
end

-- Farmsteads out on the farm land (barn, paddock, hay wagon, bales) and loose
-- hay in the wheat (Config.Assets.Farm). Runs before the wheat is planted.
local function buildFarmland(parent: Instance)
	local F = Config.Assets.Farm
	local farms = folder("Farmsteads", parent)
	for i = 1, math.floor(F.Farmsteads * Config.Map.Scale + 0.5) do
		local biome = F.FarmBiomes[(i - 1) % #F.FarmBiomes + 1]
		local p = randomScenerySpot(24, if Landscape.Biomes[biome] then biome else "Prairie")
		if p and isClear(p, 24) and not isOccupied(p, 40) then
			buildFarm(farms, p, true)
		end
	end
	local hay = folder("Hay", parent)
	local field = Config.Assets.Scenery.WheatField
	for _ = 1, F.WheatBales do
		local p: Vector3?
		if Landscape.Biomes.WheatSea then
			p = randomScenerySpot(4, "WheatSea")
		elseif field then -- the Classic map's big wheat field
			local half = field.Size / 2
			p = field.Center + Vector3.new(rng:NextNumber(-half.X, half.X), 0, rng:NextNumber(-half.Z, half.Z))
		end
		if p and isClear(p, 4) then
			buildHayBale(hay, p)
		end
	end
end

local function buildScenery(map: Folder)
	local decor = folder("Scenery", map)
	local scale = Config.Map.Scale

	-- Scattered props everywhere, by biome (prairie trees included).
	for _ = 1, math.floor(Config.Assets.Scenery.Spots * scale) do
		local p = randomScenerySpot(2)
		if p then
			buildBiomeScenery(decor, Landscape.BiomeAt(p.X, p.Z), p)
		end
	end
	local S = Config.Assets.Scenery
	buildFarmland(decor)
	buildWheatField(decor, S.WheatField)
	for _, field in S.WheatFields or {} do
		buildWheatField(decor, field)
	end
	buildWheatSea(decor)
	buildForest(decor, S.Forest)
	if S.SpruceForest then
		buildForest(decor, S.SpruceForest)
	end
	paintTrails()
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
		-- (down to the river bed, however high the deck is)
		local piling = math.max(20, center.Y + 16)
		for z = -length / 2 + 2, length / 2 - 2, 8 do
			Parts.Block({
				Name = "Piling",
				Size = Vector3.new(0.8, piling, 0.8),
				CFrame = cf * CFrame.new(side * (width / 2 - 0.2), -piling / 2, z),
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
	local step = 12
	local slope = 5 -- width of each sloped side (you can walk up it)
	local gravel = Color3.fromRGB(120, 108, 96)
	for d = 0, Landscape.RailwayLength - 1, step do
		local a = Landscape.RailwayAt(d)
		local b = Landscape.RailwayAt(math.min(d + step, Landscape.RailwayLength))
		local mid = (a + b) / 2
		local onMap = Landscape.InBounds(mid.X, mid.Z, -20)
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
		if Landscape.WaterDistance(at.X, at.Z) < 2 then
			return -- (sea stacks: no sign in the water)
		end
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
		if mark.Key == "RiverMouth" or mark.Key == "Estuary" then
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

---------------------------------------------------------------------------
-- The coast (coastal map only): wharves and docks, the lighthouse on Lantern
-- Rock and the wreck on Wreck Reef. Boats come later; the piers are ready.
---------------------------------------------------------------------------

local WHARF_SIZES = {
	Large = { Length = 72, Width = 16, Shed = Vector3.new(24, 12, 16) },
	Normal = { Length = 50, Width = 10, Shed = Vector3.new(14, 9, 10) },
	Small = { Length = 28, Width = 6, Shed = nil },
}

local function buildWharf(parent: Instance, wharf)
	local size = WHARF_SIZES[wharf.Size or "Normal"] or WHARF_SIZES.Normal
	local model = folder(wharf.Key, parent)
	local out = wharf.Out
	local inland = 16 -- the deck starts this far back on the shore
	local deckY = Landscape.WaterLevel + 5.2
	local start = wharf.Position - out * inland
	local length = size.Length + inland
	local mid = start + out * (length / 2)
	local cf = CFrame.lookAt(Vector3.new(mid.X, deckY, mid.Z), Vector3.new(mid.X, deckY, mid.Z) + out)
	Parts.Block({
		Name = "Deck",
		Size = Vector3.new(size.Width, 0.8, length),
		CFrame = cf,
		Color = WOOD,
		Material = Enum.Material.WoodPlanks,
		Parent = model,
	})
	-- pilings down into the sea floor
	for z = -length / 2 + 1, length / 2 - 1, 8 do
		for _, side in { -1, 1 } do
			Parts.Block({
				Name = "Piling",
				Size = Vector3.new(1, 44, 1),
				CFrame = cf * CFrame.new(side * (size.Width / 2 - 0.3), -22, z),
				Color = DARK_WOOD,
				Material = Enum.Material.Wood,
				Parent = model,
			})
		end
	end
	-- bollards and lanterns at the far end
	for _, side in { -1, 1 } do
		Parts.Post((cf * CFrame.new(side * (size.Width / 2 - 1), 0.4, -length / 2 + 1.5)).Position, 0.5, 1.6, {
			Name = "Bollard",
			Color = Color3.fromRGB(40, 38, 36),
			Material = Enum.Material.Metal,
			Parent = model,
		})
		local lantern = (cf * CFrame.new(side * (size.Width / 2 - 0.4), 0.4, -length / 2 + 4)).Position
		Parts.Post(lantern, 0.2, 6, { Name = "LanternPost", Color = DARK_WOOD, Parent = model })
		Parts.Block({
			Name = "Lantern",
			Size = Vector3.new(0.8, 1, 0.8),
			Position = lantern + Vector3.new(0, 6.4, 0),
			Color = Color3.fromRGB(255, 200, 110),
			Material = Enum.Material.Neon,
			CanCollide = false,
			Parent = model,
		})
	end
	-- a shed on the shore, with a few crates
	if size.Shed then
		local shedAt = onGround(wharf.Position - out * (inland + size.Shed.Z / 2 + 6))
		occupy(shedAt, size.Shed.X)
		local yaw = CFrame.lookAt(shedAt, shedAt + out).Rotation
		Parts.Block({
			Name = "Shed",
			Size = size.Shed,
			CFrame = CFrame.new(shedAt + Vector3.new(0, size.Shed.Y / 2 - 0.5, 0)) * yaw,
			Color = Color3.fromRGB(112, 86, 62),
			Material = Enum.Material.WoodPlanks,
			Parent = model,
		})
		Parts.Block({
			Name = "ShedRoof",
			Size = Vector3.new(size.Shed.X + 2, 1, size.Shed.Z + 2),
			CFrame = CFrame.new(shedAt + Vector3.new(0, size.Shed.Y, 0)) * yaw,
			Color = DARK_WOOD,
			Material = Enum.Material.Wood,
			Parent = model,
		})
		local crates = Assets.Clone("Crates")
		if crates then
			local side = Vector3.new(-out.Z, 0, out.X)
			crates:PivotTo(CFrame.new(onGround(shedAt + side * (size.Shed.X / 2 + 5))) * yaw)
			Assets.SetFlags(crates, { Anchored = true, CanTouch = false })
			crates.Parent = model
		end
	end
	-- the name on a post where the deck meets the shore
	local signAt = onGround(wharf.Position - out * (inland + 2) + Vector3.new(-out.Z, 0, out.X) * (size.Width / 2 + 3))
	local post = Parts.Post(signAt - Vector3.new(0, 0.5, 0), 0.5, 9, { Name = "WharfSign", Color = WOOD, Parent = model })
	Parts.Label(post, wharf.Name, Color3.fromRGB(200, 230, 255), 300, 6)
end

local function buildLighthouse(parent: Instance, at: Vector3)
	local base = onGround(at)
	local model = folder("Lighthouse", parent)
	local white, red = Color3.fromRGB(240, 238, 230), Color3.fromRGB(170, 40, 36)
	local height = 34
	for i = 0, 3 do
		Parts.Post(base + Vector3.new(0, i * height / 4 - 1, 0), 4.2 - i * 0.5, height / 4 + 0.2, {
			Name = "Tower",
			Color = if i % 2 == 0 then white else red,
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
	end
	Parts.Post(base + Vector3.new(0, height - 1, 0), 3.4, 0.8, { Name = "Gallery", Color = Color3.fromRGB(40, 40, 40), Material = Enum.Material.Metal, Parent = model })
	Parts.Post(base + Vector3.new(0, height - 0.2, 0), 1.8, 4, { Name = "Lamp", Color = Color3.fromRGB(255, 226, 120), Material = Enum.Material.Neon, Parent = model })
	Parts.Post(base + Vector3.new(0, height + 3.8, 0), 2.3, 1.4, { Name = "Cap", Color = red, Material = Enum.Material.SmoothPlastic, Parent = model })
	local light = Instance.new("PointLight")
	light.Range = 40
	light.Brightness = 2
	light.Color = Color3.fromRGB(255, 220, 150)
	light.Parent = model:FindFirstChild("Lamp")
end

-- An old wreck aground on the reef: a broken hull on its side and a snapped mast.
local function buildWreck(parent: Instance, wreck)
	local model = folder("Wreck", parent)
	local p = wreck.Position
	local floorY = Landscape.HeightAt(p.X, p.Z)
	local cf = CFrame.new(p.X, floorY + 3, p.Z) * CFrame.Angles(0, math.rad(wreck.Yaw or 0), 0) * CFrame.Angles(0, 0, math.rad(24))
	local hull = Color3.fromRGB(78, 58, 42)
	Parts.Block({ Name = "Hull", Size = Vector3.new(12, 6, 44), CFrame = cf, Color = hull, Material = Enum.Material.WoodPlanks, Parent = model })
	Parts.Block({ Name = "Keel", Size = Vector3.new(2, 2, 46), CFrame = cf * CFrame.new(0, -3.5, 0), Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = model })
	Parts.Block({ Name = "Deck", Size = Vector3.new(11, 0.6, 30), CFrame = cf * CFrame.new(0, 3.2, 4), Color = WOOD, Material = Enum.Material.WoodPlanks, Parent = model })
	Parts.Block({ Name = "Bow", Size = Vector3.new(8, 6, 8), CFrame = cf * CFrame.new(0, 0, -24) * CFrame.Angles(0, math.rad(45), 0), Color = hull, Material = Enum.Material.WoodPlanks, Parent = model })
	Parts.Block({ Name = "Mast", Size = Vector3.new(1.2, 26, 1.2), CFrame = cf * CFrame.new(0, 15, -4) * CFrame.Angles(math.rad(18), 0, 0), Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = model })
	Parts.Block({ Name = "BrokenMast", Size = Vector3.new(1, 14, 1), CFrame = cf * CFrame.new(5, 3, 10) * CFrame.Angles(math.rad(80), math.rad(30), 0), Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = model })
end

-- A rope bridge over a gulch (coastal map, CoastalShapes C.RopeBridges): a
-- post either side at each end, plank treads hanging in a shallow curve, hand
-- ropes along both sides and hangers tying them to the planks.
local ROPE = Color3.fromRGB(176, 150, 104)
local function buildRopeBridge(parent: Instance, index: number, span, R)
	local a, b = onGround(span.A), onGround(span.B)
	local model = Instance.new("Model")
	model.Name = `RopeBridge{index}`
	local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local dir = flat.Unit
	local side = Vector3.new(-dir.Z, 0, dir.X)
	-- start and end a little back on the rim so the planks rest on the ground
	a -= dir * 2
	b += dir * 2
	local length = (Vector3.new(b.X, 0, b.Z) - Vector3.new(a.X, 0, a.Z)).Magnitude
	local sag = length * R.Sag
	local function deck(t: number): Vector3
		local p = a:Lerp(b, t)
		return p - Vector3.new(0, sag * 4 * t * (1 - t), 0)
	end
	local half = R.Width / 2
	-- planks
	local count = math.max(4, math.floor(length / 1.25))
	for i = 0, count - 1 do
		local t0, t1 = i / count, (i + 1) / count
		local p0, p1 = deck(t0), deck(t1)
		local mid = (p0 + p1) / 2
		Parts.Block({
			Name = "Plank",
			Size = Vector3.new(R.Width + 0.6, 0.3, (p1 - p0).Magnitude * 0.82),
			CFrame = CFrame.lookAt(mid, mid + (p1 - p0)) * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-2, 2))) * CFrame.new(0, 0.15, 0),
			Color = if i % 3 == 0 then DARK_WOOD else WOOD,
			Material = Enum.Material.WoodPlanks,
			Parent = model,
		})
	end
	-- the two runner ropes under the planks and the hand ropes, in pieces
	local pieces = math.max(4, math.floor(count / 2))
	for _, s in { -1, 1 } do
		for i = 0, pieces - 1 do
			local t0, t1 = i / pieces, (i + 1) / pieces
			for _, up in { 0, R.RailHeight } do
				local p0 = deck(t0) + side * s * half + Vector3.new(0, up, 0)
				local p1 = deck(t1) + side * s * half + Vector3.new(0, up, 0)
				local mid = (p0 + p1) / 2
				local rope = Parts.Block({
					Name = if up > 0 then "HandRope" else "Runner",
					Shape = Enum.PartType.Cylinder,
					Size = Vector3.new((p1 - p0).Magnitude + 0.2, 0.25, 0.25),
					CFrame = CFrame.lookAt(mid, mid + (p1 - p0)) * CFrame.Angles(0, math.rad(90), 0),
					Color = ROPE,
					Material = Enum.Material.Fabric,
					CanCollide = up > 0, -- the hand ropes stop you walking off the side
					Parent = model,
				})
				rope.CastShadow = false
			end
			-- a hanger from the hand rope down to the deck
			local p = deck(t0) + side * s * half
			Parts.Block({
				Name = "Hanger",
				Size = Vector3.new(0.15, R.RailHeight, 0.15),
				CFrame = CFrame.new(p + Vector3.new(0, R.RailHeight / 2, 0)),
				Color = ROPE,
				Material = Enum.Material.Fabric,
				CanCollide = false,
				Parent = model,
			}).CastShadow = false
		end
	end
	-- posts at both ends
	for _, e in { { a, -dir }, { b, dir } } do
		for _, s in { -1, 1 } do
			local base = onGround(e[1] + e[2] * 0.6 + side * s * (half + 0.4))
			Parts.Post(base - Vector3.new(0, 1, 0), 0.45, R.RailHeight + 2.5, {
				Name = "Post",
				Color = DARK_WOOD,
				Material = Enum.Material.Wood,
				Parent = model,
			})
		end
		occupy(e[1], half + 4)
	end
	model.Parent = parent
end

local function buildCoast(map: Folder)
	local coast = Landscape.Coast
	if not coast then
		return
	end
	local parent = folder("Coast", map)
	local wharves = folder("Wharves", parent)
	for _, wharf in Landscape.Wharves do
		buildWharf(wharves, wharf)
	end
	if coast.Lighthouse then
		buildLighthouse(parent, coast.Lighthouse)
	end
	if coast.Wreck then
		buildWreck(parent, coast.Wreck)
	end
	local R = coast.RopeBridges
	if R then
		local bridges = folder("RopeBridges", parent)
		for i, span in R.Spans do
			buildRopeBridge(bridges, i, span, R)
		end
	end
end

-- The backdrop past the map's edges (coastal map only): see HorizonBuilder.
local function buildHorizon(map: Instance)
	local old = map:FindFirstChild("Horizon")
	if old then
		old:Destroy()
	end
	HorizonBuilder.Build(map, terrainExtent())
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
-- Admin console: a choppable tree at a spot. `kind` picks one of the store
-- trees by (part of) its name, e.g. "oak", "redpine3", "spruce". Falls back to
-- the trees placed by hand in Workspace > ChoppableTrees, then a plain pine.
local TREE_ASSETS = table.clone(Config.Assets.Scenery.Forest.Trees)
for _, name in { "PrairieOak", "TallSpruce", "MediumSpruce", "ShortSpruce", "FatSpruce", "HugeOak", "BgTree", "ShortTree", "MediumTree", "Birch1", "Birch2", "Birch3", "Birch4", "Birch5" } do
	table.insert(TREE_ASSETS, name)
end
MapBuilder.TreeAssets = TREE_ASSETS

function MapBuilder.SpawnTree(parent: Instance, position: Vector3, kind: string?): Model
	local wanted = kind and string.lower((string.gsub(kind, "[%s%-_]", "")))
	local options = {}
	for _, name in TREE_ASSETS do
		if Assets.Has(name) and (not wanted or string.find(string.lower(name), wanted, 1, true)) then
			table.insert(options, name)
		end
	end
	if #options > 0 then
		local name = options[rng:NextInteger(1, #options)]
		local model = Assets.Clone(name) :: Model
		model:PivotTo(CFrame.new(onGround(position)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0))
		Assets.SetFlags(model, { Anchored = true, CanTouch = false })
		model.Parent = parent
		makeChoppable(model)
		return model
	end

	local hand = Workspace:FindFirstChild(Config.Lumber.CustomTreeFolder)
	local pick: Instance? = nil
	if hand then
		local trees = {}
		for _, t in hand:GetChildren() do
			if t:IsA("Model") and (not kind or string.lower(t.Name) == string.lower(kind)) then
				table.insert(trees, t)
			end
		end
		if #trees == 0 and kind then
			return MapBuilder.SpawnTree(parent, position, nil)
		end
		pick = trees[rng:NextInteger(1, math.max(1, #trees))]
	end
	if pick and pick:IsA("Model") then
		local copy = pick:Clone()
		local cf, size = copy:GetBoundingBox()
		local bottom = cf.Position - Vector3.new(0, size.Y / 2, 0)
		local fromBottom = CFrame.new(bottom):ToObjectSpace(copy:GetPivot())
		local before = copy:GetPivot().Position
		copy:PivotTo(CFrame.new(onGround(position)) * fromBottom)
		-- LumberService measured the original's trunk; move that along too
		local base = copy:GetAttribute("TrunkBase")
		if typeof(base) == "Vector3" then
			copy:SetAttribute("TrunkBase", base + (copy:GetPivot().Position - before))
		end
		CollectionService:AddTag(copy, Config.Lumber.TreeTag)
		copy.Parent = parent
		return copy
	end
	return buildPine(parent, position)
end

-- True (and a warning) if Workspace's MapLayout was changed after the game's
-- scripts were loaded: Studio keeps the old answer until the place is reopened.
local function layoutChangedSinceLoad(): boolean
	local wanted = Workspace:GetAttribute("MapLayout") or Config.DefaultLayout
	if wanted ~= "Coastal" then
		wanted = "Classic"
	end
	if wanted ~= Config.Map.Layout then
		warn(`[Map] Workspace's MapLayout says {wanted}, but the scripts loaded the {Config.Map.Layout} map. Save, close and reopen the place, then run Rebuild() again.`)
		return true
	end
	return false
end

function MapBuilder.Build()
	Assets.EnsureCollected() -- the store models the place owner dropped into Workspace
	local existing = Workspace:FindFirstChild("Map")
	if existing then
		local version = existing:GetAttribute("LayoutVersion")
		local layout = existing:GetAttribute("MapLayout") or "Classic"
		local sameLayout = layout == Config.Map.Layout
		if sameLayout and (version == Config.Map.LayoutVersion or existing:GetAttribute("KeepCustomMap") == true) then
			if edgeWallsOutOfDate(existing) then
				buildEdgeWalls(existing) -- a kept map gets the latest edge walls by itself
			end
			if existing:GetAttribute("SceneryVersion") ~= Config.Map.SceneryVersion then
				MapBuilder.RefreshScenery()
			elseif MapBuilder.HorizonOutOfDate() then
				buildHorizon(existing) -- a kept map gets the latest backdrop by itself
			end
			return existing
		end
		if not sameLayout then
			warn(`[Map] The saved Workspace > Map is the {layout} map, but MapLayout picks the {Config.Map.Layout} map. Building the {Config.Map.Layout} map.`)
		else
			warn(`[Map] The saved Workspace > Map is from an older layout (version {version or "none"}, now {Config.Map.LayoutVersion}). Rebuilding it. Tick KeepCustomMap on the Map folder to keep yours instead.`)
		end
		existing:Destroy()
		Workspace.Terrain:Clear()
	end

	table.clear(occupied)
	removeTemplateLeftovers()
	setUpLighting()
	buildTerrain()

	local map = folder("Map", Workspace)
	map:SetAttribute("MapLayout", Config.Map.Layout)
	map:SetAttribute("LayoutVersion", Config.Map.LayoutVersion)
	map:SetAttribute("KeepCustomMap", false)
	map:SetAttribute("SceneryVersion", Config.Map.SceneryVersion)
	buildEdgeWalls(map)
	for _, name in Config.FactionOrder do
		buildFactionArea(map, name)
	end
	buildTown(map)
	buildRiverCrossings(map)
	buildTrackBed(map)
	buildLandmarkSigns(map)
	buildCoast(map)
	buildScenery(map)
	buildHorizon(map)
	print(`[Map] Built the {Config.Map.Layout} map.`)
	return map
end

-- Admin console: tears down just the town (buildings, street, roads out) and builds it again.
function MapBuilder.RebuildTown(): boolean
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return false
	end
	local old = map:FindFirstChild("TradingPost")
	if old then
		old:Destroy()
	end
	buildTown(map)
	return true
end

-- Swaps the decorations on a map that's kept (KeepCustomMap, or a map saved
-- with older scenery): the scattered scenery and forest, the town, and each
-- faction area's border markers and decorations. The ground and everything
-- else stay as they are. Runs by itself when Config.Map.SceneryVersion goes
-- up; also from the Command Bar or the admin console ("rescenery").
function MapBuilder.RefreshScenery(): boolean
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return false
	end
	local started = os.clock()
	Assets.EnsureCollected()
	table.clear(occupied)
	for _, name in Config.FactionOrder do
		local area = map:FindFirstChild(name .. "Area")
		if area then
			for _, old in { "Boundary", "Decor" } do
				local f = area:FindFirstChild(old)
				if f then
					f:Destroy()
				end
			end
			buildBoundary(area, name)
			buildDecor(area, name)
		end
	end
	local coast = map:FindFirstChild("Coast")
	if coast then
		coast:Destroy()
	end
	buildCoast(map :: Folder)
	local scenery = map:FindFirstChild("Scenery")
	if scenery then
		scenery:Destroy()
	end
	MapBuilder.RebuildTown()
	buildScenery(map :: Folder)
	buildHorizon(map)
	map:SetAttribute("SceneryVersion", Config.Map.SceneryVersion)
	print(string.format("[Map] Scenery refreshed in %.1f seconds.", os.clock() - started))
	return true
end

-- True if the saved map's backdrop past the edges is missing or older than
-- Config.Map.Horizon.Version (or there's one but this map has none).
function MapBuilder.HorizonOutOfDate(): boolean
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return false
	end
	local horizon = map:FindFirstChild("Horizon")
	local H = Config.Map.Horizon
	if not H then
		return horizon ~= nil
	end
	return horizon == nil or horizon:GetAttribute("Version") ~= H.Version
end

-- Admin console: builds the backdrop past the map's edges again (on = true or
-- nil), or takes it away (on = false) to compare how the game runs without it.
-- Returns how many parts it's made of (0 if none), or nil if there's no map.
function MapBuilder.SetHorizon(on: boolean?): number?
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return nil
	end
	if on == false then
		local old = map:FindFirstChild("Horizon")
		if old then
			old:Destroy()
		end
		return 0
	end
	buildHorizon(map)
	local horizon = map:FindFirstChild("Horizon")
	local n = 0
	if horizon then
		for _, d in horizon:GetDescendants() do
			if d:IsA("BasePart") then
				n += 1
			end
		end
	end
	return n
end

-- Edit mode helper: throws away the saved map and terrain and builds a fresh one.
function MapBuilder.Rebuild()
	if layoutChangedSinceLoad() then
		return nil
	end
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
