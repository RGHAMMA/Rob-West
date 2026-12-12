--[[
	Landscape: the shape of the land. Biomes, hills, buttes, mesas, the river and
	the lake all live here, so the map builder, the spawners and the admin
	console agree on where they are.

	Used by both the server (MapBuilder builds the terrain from this; spawners
	keep things off hills and out of the water) and the client (the area label
	shows which biome you're in).

	Coordinates are studs on the ground (X, Z). North is -Z. The flat ground's
	top surface is Y = 0; hills rise above it and the river is cut into it.

	Gameplay spots (town, roads, railway, faction camps, horse plains, bandit
	camps, depots, ghost town, rich nodes, stampede lanes) are always kept flat:
	nothing here is placed on top of them.
]]

local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Config)

local Landscape = {}

local function ring(deg: number, distance: number): Vector3
	local a = math.rad(deg)
	return Vector3.new(math.cos(a) * distance, 0, math.sin(a) * distance)
end

local function flatDistance(x1: number, z1: number, x2: number, z2: number): number
	local dx, dz = x1 - x2, z1 - z2
	return math.sqrt(dx * dx + dz * dz)
end

-- Distance from (px, pz) to the segment a-b, all flat.
local function segmentDistance(px: number, pz: number, ax: number, az: number, bx: number, bz: number): number
	local dx, dz = bx - ax, bz - az
	local lengthSq = dx * dx + dz * dz
	local t = 0
	if lengthSq > 0 then
		t = math.clamp(((px - ax) * dx + (pz - az) * dz) / lengthSq, 0, 1)
	end
	return flatDistance(px, pz, ax + t * dx, az + t * dz)
end

---------------------------------------------------------------------------
-- Biomes
---------------------------------------------------------------------------

-- No-man's-land is split into a few related biomes. Each faction area keeps its own ground.
Landscape.Biomes = {
	Desert = {
		DisplayName = "Painted Desert",
		Material = Enum.Material.Sand,
		Color = Color3.fromRGB(214, 180, 120),
	},
	Scrub = {
		DisplayName = "Sagebrush Flats",
		Material = Enum.Material.Ground,
		Color = Color3.fromRGB(150, 128, 88),
	},
	Prairie = {
		DisplayName = "Sweetwater Prairie",
		Material = Enum.Material.Mud, -- recoloured to dry golden grass
		Color = Color3.fromRGB(186, 164, 96),
	},
	Badlands = {
		DisplayName = "Red Rock Badlands",
		Material = Enum.Material.Limestone,
		Color = Color3.fromRGB(194, 136, 98),
	},
}

-- Terrain material for each faction's area (colour comes from Config.Factions[...].GroundColor)
Landscape.FactionMaterials = {
	Warriors = Enum.Material.Grass,
	Settlers = Enum.Material.LeafyGrass,
	Outlaws = Enum.Material.Sandstone,
}

-- Rock and riverbank materials
Landscape.RockMaterial = Enum.Material.Rock
Landscape.RockColor = Color3.fromRGB(128, 110, 96)
Landscape.TowerMaterial = Enum.Material.Basalt
Landscape.TowerColor = Color3.fromRGB(104, 92, 84)
Landscape.ButteMaterial = Enum.Material.Sandstone -- same red rock as the Outlaw Badlands
Landscape.BankMaterial = Enum.Material.Ground

-- Each spot in no-man's-land takes the biome of the nearest seed (with wavy edges).
Landscape.BiomeSeeds = {
	{ "Desert", 0, 0 },
	{ "Desert", 0, 600 },
	{ "Desert", 0, 1000 },
	{ "Desert", 1000, 850 },
	{ "Scrub", -230, 170 },
	{ "Scrub", 260, 150 },
	{ "Scrub", 0, -300 },
	{ "Scrub", -1000, 800 },
	{ "Scrub", -250, -1100 },
	{ "Scrub", 1050, 450 },
	{ "Prairie", -450, -160 },
	{ "Prairie", -900, -150 },
	{ "Prairie", -1000, -700 },
	{ "Prairie", -1050, 300 },
	{ "Badlands", 520, -330 },
	{ "Badlands", 850, -550 },
	{ "Badlands", 950, -50 },
	{ "Badlands", 450, -1050 },
}

local function warp(x: number, z: number): (number, number)
	local wx = 70 * math.sin(x / 170 + 1.3) * math.cos(z / 210 - 0.7) + 35 * math.sin((x + z) / 95)
	local wz = 70 * math.cos(x / 190 - 0.4) * math.sin(z / 160 + 2.1) + 35 * math.sin((x - z) / 105)
	return x + wx, z + wz
end

-- Faction name ("Warriors" etc.) inside a faction area, otherwise a key of Landscape.Biomes.
function Landscape.BiomeAt(x: number, z: number): string
	for _, name in Config.FactionOrder do
		local c = Config.Factions[name].Center
		if flatDistance(x, z, c.X, c.Z) <= Config.Map.FactionRadius then
			return name
		end
	end
	local wx, wz = warp(x, z)
	local best, bestDistance = "Desert", math.huge
	for _, seed in Landscape.BiomeSeeds do
		local d = flatDistance(wx, wz, seed[2], seed[3])
		if d < bestDistance then
			best, bestDistance = seed[1], d
		end
	end
	return best
end

function Landscape.BiomeName(position: Vector3): string
	local biome = Landscape.Biomes[Landscape.BiomeAt(position.X, position.Z)]
	return if biome then biome.DisplayName else "No-Man's-Land"
end

---------------------------------------------------------------------------
-- Hills: smooth rounded bumps. Radius is the footprint, Height the top.
---------------------------------------------------------------------------

Landscape.Hills = {
	-- Sweetwater Prairie (west, between the Settlers and Warriors)
	{ Name = "Buffalo Hills", X = -790, Z = -420, Radius = 75, Height = 22 },
	{ X = -700, Z = -500, Radius = 55, Height = 16 },
	{ X = -1000, Z = -620, Radius = 85, Height = 26 },
	{ X = -560, Z = -540, Radius = 55, Height = 15 },
	{ X = -140, Z = -500, Radius = 48, Height = 14 },
	{ X = -650, Z = -880, Radius = 80, Height = 24 },
	{ X = -1050, Z = 300, Radius = 70, Height = 20 },
	-- Sagebrush Flats (around town)
	{ X = -210, Z = -160, Radius = 55, Height = 15 },
	{ X = 200, Z = -190, Radius = 60, Height = 17 },
	{ X = 300, Z = 20, Radius = 50, Height = 13 },
	{ X = 60, Z = 190, Radius = 40, Height = 10 },
	{ X = -1000, Z = 950, Radius = 90, Height = 26 },
	-- Painted Desert dunes (south)
	{ Name = "Sand Hills", X = 170, Z = 850, Radius = 70, Height = 16 },
	{ X = -60, Z = 880, Radius = 60, Height = 14 },
	{ X = 0, Z = 1030, Radius = 80, Height = 18 },
	{ X = -330, Z = 700, Radius = 45, Height = 10 },
	{ X = 330, Z = 690, Radius = 45, Height = 11 },
	-- Red Rock Badlands (north-east)
	{ X = 700, Z = -230, Radius = 45, Height = 14 },
	{ X = 760, Z = -150, Radius = 45, Height = 16 },
	{ X = 800, Z = -115, Radius = 40, Height = 12 },
	{ X = 980, Z = -930, Radius = 90, Height = 28 },
	{ X = 1050, Z = 80, Radius = 60, Height = 18 },
	{ X = 1000, Z = 950, Radius = 90, Height = 26 },
	-- Warrior Lands
	{ X = -210, Z = -830, Radius = 60, Height = 18 },
	{ X = 190, Z = -890, Radius = 70, Height = 22 },
	{ X = -150, Z = -470, Radius = 45, Height = 13 },
	{ X = 170, Z = -1000, Radius = 55, Height = 15 },
	-- Settler Valley
	{ X = -810, Z = 190, Radius = 60, Height = 16 },
	{ X = -460, Z = 560, Radius = 55, Height = 14 },
	{ X = -760, Z = 560, Radius = 50, Height = 12 },
	-- Outlaw Badlands
	{ X = 700, Z = 560, Radius = 50, Height = 14 },
}

---------------------------------------------------------------------------
-- Rocks: Devil's Tower, buttes and mesas. Steep sides you can't climb, so
-- they block line of sight. Kind is "Tower", "Butte" or "Mesa".
---------------------------------------------------------------------------

Landscape.Rocks = {
	{ Name = "Devil's Tower", Kind = "Tower", X = 620, Z = -620, Radius = 30, Height = 120 },
	{ Name = "Twin Buttes", Kind = "Butte", X = 400, Z = -770, Radius = 20, Height = 62 },
	{ Kind = "Butte", X = 455, Z = -725, Radius = 17, Height = 52 },
	{ Name = "Broken Mesa", Kind = "Mesa", X = 1000, Z = -260, Radius = 70, Height = 40 },
	{ Name = "Table Mesa", Kind = "Mesa", X = 235, Z = 330, Radius = 45, Height = 34 },
	{ Name = "Sentinel Rock", Kind = "Butte", X = -100, Z = 250, Radius = 15, Height = 46 },
	{ Name = "Red Spires", Kind = "Butte", X = 830, Z = 250, Radius = 22, Height = 44 },
	{ Kind = "Butte", X = 500, Z = 570, Radius = 18, Height = 36 },
	{ Name = "Lookout Butte", Kind = "Butte", X = -860, Z = -380, Radius = 22, Height = 50 },
	-- The river comes out of a canyon between these two
	{ Kind = "Mesa", X = -1080, Z = -360, Radius = 80, Height = 55 },
	{ Kind = "Mesa", X = -1080, Z = -80, Radius = 80, Height = 50 },
}

-- The rubble slope around a rock's foot (part of its footprint)
function Landscape.ApronOf(rock): (number, number)
	if rock.Kind == "Mesa" then
		return rock.Radius + 25, 10
	elseif rock.Kind == "Tower" then
		return rock.Radius * 1.9 + 10, 18
	end
	return rock.Radius * 1.9 + 10, 12
end

---------------------------------------------------------------------------
-- Water
---------------------------------------------------------------------------

Landscape.WaterLevel = -4 -- top of the water (the banks are at 0)

-- Comes out of the canyon at the west edge and runs into the lake.
Landscape.River = {
	Name = "Sweetwater River",
	Width = 30, -- bank to bank
	Depth = 9,
	Points = {
		Vector3.new(-1240, 0, -230),
		Vector3.new(-1060, 0, -210),
		Vector3.new(-930, 0, -250),
		Vector3.new(-800, 0, -195),
		Vector3.new(-690, 0, -135),
		Vector3.new(-580, 0, -85),
		Vector3.new(-470, 0, -55),
		Vector3.new(-380, 0, -30),
	},
}

-- Two overlapping circles make a less perfectly round lake.
Landscape.Lake = {
	Name = "Sweetwater Lake",
	Depth = 11,
	Circles = {
		{ X = -330, Z = -15, Radius = 62 },
		{ X = -290, Z = 20, Radius = 40 },
	},
}

-- How far (x, z) is from the river's middle line.
function Landscape.RiverDistance(x: number, z: number): number
	local points = Landscape.River.Points
	local best = math.huge
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		best = math.min(best, segmentDistance(x, z, a.X, a.Z, b.X, b.Z))
	end
	return best
end

-- How far outside the lake (x, z) is (negative = inside).
function Landscape.LakeDistance(x: number, z: number): number
	local best = math.huge
	for _, c in Landscape.Lake.Circles do
		best = math.min(best, flatDistance(x, z, c.X, c.Z) - c.Radius)
	end
	return best
end

-- Negative when (x, z) is in the water; otherwise how far it is from the water's edge.
function Landscape.WaterDistance(x: number, z: number): number
	return math.min(Landscape.RiverDistance(x, z) - Landscape.River.Width / 2, Landscape.LakeDistance(x, z))
end

-- Where the river crosses the railway (for the bridge). There's one crossing.
function Landscape.RiverTrackCrossings(): { { Position: Vector3, Along: Vector3 } }
	local result = {}
	local radius = Config.Train.TrackRadius
	local points = Landscape.River.Points
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local ra, rb = (a * Vector3.new(1, 0, 1)).Magnitude, (b * Vector3.new(1, 0, 1)).Magnitude
		if (ra - radius) * (rb - radius) < 0 then
			local t = (radius - ra) / (rb - ra)
			local p = a:Lerp(b, t)
			table.insert(result, { Position = p, Along = (b - a).Unit })
		end
	end
	return result
end

---------------------------------------------------------------------------
-- Gameplay spots that must stay flat and clear
---------------------------------------------------------------------------

type Spot = { X: number, Z: number, Radius: number }
type Lane = { A: Vector3, B: Vector3, HalfWidth: number }

local spots: { Spot }? = nil
local lanes: { Lane }? = nil

local function addSpot(list: { Spot }, p: Vector3, radius: number)
	table.insert(list, { X = p.X, Z = p.Z, Radius = radius })
end

-- Built on first use so it always matches Config.
local function gameplaySpots(): ({ Spot }, { Lane })
	if spots and lanes then
		return spots, lanes
	end
	local s: { Spot } = {}
	local l: { Lane } = {}
	local map = Config.Map
	addSpot(s, Vector3.zero, map.TownRadius + 30)
	for _, name in Config.FactionOrder do
		local c = Config.Factions[name].Center
		addSpot(s, c, map.FactionCampRadius + 60)
		table.insert(l, { A = Vector3.zero, B = c, HalfWidth = 7 + 18 }) -- roads
	end
	addSpot(s, ring(Config.Train.StationAngleDegrees, Config.Train.TrackRadius - 10), 55)
	addSpot(s, ring(Config.Horses.PlainsAngleDegrees, Config.Horses.PlainsDistance), Config.Horses.PlainsRadius + 50)
	for _, spot in Config.Bandits.CampSpots do
		addSpot(s, ring(spot[1], spot[2]), 55)
	end
	for _, spot in Config.Gathering.PowderDepotSpots do
		addSpot(s, ring(spot[1], spot[2]), 25)
	end
	addSpot(s, ring(Config.GhostTown.AngleDegrees, Config.GhostTown.Distance), 110)
	local nearBorder = map.FactionDistance - map.FactionRadius - 40
	local function toward(faction: string): Vector3
		local c = Config.Factions[faction].Center
		return Vector3.new(c.X, 0, c.Z).Unit * nearBorder
	end
	addSpot(s, toward("Settlers"), 40) -- gold vein
	addSpot(s, toward("Warriors"), 85) -- buffalo herd and its game trails
	-- Stampede lanes across the three gaps between factions
	local E = Config.Events
	for _, g in { 90, 210, 330 } do
		local mid = ring(g, E.StampedeDistance)
		local a = math.rad(g)
		local tangent = Vector3.new(-math.sin(a), 0, math.cos(a))
		table.insert(l, { A = mid - tangent * E.StampedeHalfLength, B = mid + tangent * E.StampedeHalfLength, HalfWidth = 22 })
	end
	spots, lanes = s, l
	return s, l
end

-- True if (position) is on or near a gameplay spot, road, the railway or a stampede lane.
function Landscape.IsNearGameplay(position: Vector3, margin: number?): boolean
	local m = margin or 0
	local x, z = position.X, position.Z
	local s, l = gameplaySpots()
	if math.abs(flatDistance(x, z, 0, 0) - Config.Train.TrackRadius) < Config.Train.TrackClearance + m then
		return true
	end
	for _, spot in s do
		if flatDistance(x, z, spot.X, spot.Z) < spot.Radius + m then
			return true
		end
	end
	for _, lane in l do
		if segmentDistance(x, z, lane.A.X, lane.A.Z, lane.B.X, lane.B.Z) < lane.HalfWidth + m then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Hills around the map edge, so the world ends in high ground instead of
-- an invisible wall. Made the same way every time (fixed seed).
---------------------------------------------------------------------------

Landscape.EdgeHills = {}
do
	local rng = Random.new(77)
	local half = Config.Map.GroundSize / 2
	local function tryAdd(x: number, z: number)
		local radius = rng:NextNumber(110, 160)
		local height = rng:NextNumber(35, 80)
		-- leave a gap where the river comes in
		if x < 0 and math.abs(x) > half - 200 and z > -330 and z < -130 then
			return
		end
		table.insert(Landscape.EdgeHills, { X = x, Z = z, Radius = radius, Height = height })
	end
	local step = 150
	for along = -half, half, step do
		local jitter = rng:NextNumber(-30, 30)
		tryAdd(along + jitter, -half + rng:NextNumber(-10, 30))
		tryAdd(along - jitter, half - rng:NextNumber(-10, 30))
		tryAdd(-half + rng:NextNumber(-10, 30), along + jitter)
		tryAdd(half - rng:NextNumber(-10, 30), along - jitter)
	end
end

---------------------------------------------------------------------------
-- Height of the ground (hills, rock aprons and the water channels; not the
-- steep rock bodies themselves). Used to build the terrain.
---------------------------------------------------------------------------

local function bump(d: number, radius: number, height: number): number
	if d >= radius then
		return 0
	end
	return height * 0.5 * (1 + math.cos(math.pi * d / radius))
end

function Landscape.HeightAt(x: number, z: number): number
	local h = 0
	for _, hill in Landscape.Hills do
		h = math.max(h, bump(flatDistance(x, z, hill.X, hill.Z), hill.Radius, hill.Height))
	end
	for _, hill in Landscape.EdgeHills do
		h = math.max(h, bump(flatDistance(x, z, hill.X, hill.Z), hill.Radius, hill.Height))
	end
	for _, rock in Landscape.Rocks do
		local radius, height = Landscape.ApronOf(rock)
		h = math.max(h, bump(flatDistance(x, z, rock.X, rock.Z), radius, height))
	end
	-- Water channels: a smooth dip with the deepest part in the middle
	local river = Landscape.River
	local rd = Landscape.RiverDistance(x, z)
	local halfWidth = river.Width / 2
	if rd < halfWidth then
		local t = rd / halfWidth
		h = math.min(h, -river.Depth * (1 - t * t))
	end
	local ld = Landscape.LakeDistance(x, z)
	if ld < 0 then
		local depth = Landscape.Lake.Depth
		h = math.min(h, -math.min(depth, (-ld) / 12 * depth))
	end
	return h
end

-- Every hill-like thing as { X, Z, Radius }, for footprint checks
local footprints: { { X: number, Z: number, Radius: number, Rock: boolean } } = {}
for _, hill in Landscape.Hills do
	table.insert(footprints, { X = hill.X, Z = hill.Z, Radius = hill.Radius, Rock = false })
end
for _, hill in Landscape.EdgeHills do
	table.insert(footprints, { X = hill.X, Z = hill.Z, Radius = hill.Radius, Rock = false })
end
for _, rock in Landscape.Rocks do
	local radius = Landscape.ApronOf(rock)
	table.insert(footprints, { X = rock.X, Z = rock.Z, Radius = radius, Rock = true })
end

--[[
	True if (position) is on a hill, a rock or in the water (within margin studs).
	Spawners use this so things that sit at ground level (Y = 0) are never
	buried in a hill or dropped in the river.
	With rocksOnly, gentle hills don't count (for scenery, which can sit on hills).
]]
function Landscape.IsOnFeature(position: Vector3, margin: number?, rocksOnly: boolean?): boolean
	local m = margin or 0
	local x, z = position.X, position.Z
	for _, f in footprints do
		if (f.Rock or not rocksOnly) and flatDistance(x, z, f.X, f.Z) < f.Radius + m then
			return true
		end
	end
	return Landscape.WaterDistance(x, z) < m + 4
end

-- Top of the ground (terrain or map parts) at (x, z). Falls back to 0.
function Landscape.GroundY(x: number, z: number, fromY: number?): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local include: { Instance } = { Workspace.Terrain }
	local map = Workspace:FindFirstChild("Map")
	if map then
		table.insert(include, map)
	end
	params.FilterDescendantsInstances = include
	params.IgnoreWater = true
	local top = fromY or 400
	local hit = Workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, -(top + 50), 0), params)
	return if hit then hit.Position.Y else 0
end

---------------------------------------------------------------------------
-- Landmarks: named places, shown on signs and in the admin console's Travel tab.
-- Key is the admin travel name (no spaces). Position is on the ground nearby,
-- except OnTop ones, which the admin console drops you on top of.
---------------------------------------------------------------------------

local function keyOf(name: string): string
	return (string.gsub(name, "[^%w]", ""))
end

Landscape.Landmarks = {}
do
	local function add(name: string, position: Vector3, onTop: boolean?)
		table.insert(Landscape.Landmarks, { Key = keyOf(name), Name = name, Position = position, OnTop = onTop == true })
	end
	for _, rock in Landscape.Rocks do
		if rock.Name then
			add(rock.Name, Vector3.new(rock.X, 0, rock.Z), true)
		end
	end
	for _, hill in Landscape.Hills do
		if hill.Name then
			add(hill.Name, Vector3.new(hill.X, 0, hill.Z), true)
		end
	end
	-- the rail bridge, the canyon mouth and the lakeshore
	local crossing = Landscape.RiverTrackCrossings()[1]
	if crossing then
		add("River Bridge", crossing.Position)
	end
	add("River Canyon", Vector3.new(-1060, 0, -170))
	local lake = Landscape.Lake.Circles[1]
	add(Landscape.Lake.Name, Vector3.new(lake.X, 0, lake.Z - lake.Radius - 14))
	-- one spot in the middle of each no-man's-land biome
	add("Sagebrush Flats", Vector3.new(-200, 0, 150))
	add("Prairie", Vector3.new(-640, 0, -330))
	add("Badlands", Vector3.new(560, 0, -440))
	add("Painted Desert", Vector3.new(-120, 0, 960))
end

return Landscape
