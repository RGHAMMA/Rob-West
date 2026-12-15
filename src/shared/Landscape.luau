--[[
	Landscape: the shape of the land. Biomes, faction areas, mountains, hills,
	buttes, the river, the railway and the roads all live here, so the map
	builder, the spawners and the admin console agree on where everything is.

	Used by both the server (MapBuilder builds the terrain from this; spawners
	keep things off hills and out of the water) and the client (the area label
	shows which biome you're in).

	Layout (north is up, -Z), traced from the place owner's sketch:
	  - Mountains along the north edge, with a spur running down the north-east
	    between the river and the desert.
	  - A big forest in the north-west (the Warriors' home is at its far corner)
	    and a small forest strip on the south-west edge.
	  - Prairie across the west and middle, on both sides of the river.
	  - The river starts at a spring at the foot of the mountains and runs south-west
	    to the west edge. The Settlers' home sits on its south bank.
	  - A band of sagebrush flats from the north-east of town down to the south.
	  - Badlands in the south-east (the Outlaws' home, next to the desert).
	  - Desert in the east.
	  - The Nitro Express comes in through a pass in the northern mountains, runs
	    down the west side of the river, crosses it, swings east past town and
	    leaves through the desert.

	Positions below are written on a ±1200 layout grid and scaled up by
	Config.Map.Scale, so the whole map can be resized from Config.

	Gameplay spots (town, roads, railway, camps, nodes, stampede lanes) are kept
	flat automatically: hills and mountains are smoothed away around them.

	The coastal map (Workspace attribute MapLayout = Coastal) uses the shapes in
	Shared/CoastalShapes instead of the classic ones written here: the sea,
	islands, creeks, swamp pools and its own biomes. Everything else (how the
	ground is shaped, faction areas, gameplay spots, bridges) works the same.
]]

local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Config)
local Town = require(script.Parent.Town)

local Landscape = {}

local S = Config.Map.Scale
local function at(x: number, z: number): Vector3
	return Vector3.new(x * S, 0, z * S)
end
Landscape.At = at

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
Landscape.SegmentDistance = segmentDistance

-- Smooths a polyline with Catmull-Rom curves, `steps` points per segment.
local function smoothPath(points: { Vector3 }, steps: number): { Vector3 }
	local out = {}
	local n = #points
	for i = 1, n - 1 do
		local p0 = points[math.max(1, i - 1)]
		local p1 = points[i]
		local p2 = points[i + 1]
		local p3 = points[math.min(n, i + 2)]
		for s = 0, steps - 1 do
			local t = s / steps
			local t2, t3 = t * t, t * t * t
			local p = (p1 * 2 + (p2 - p0) * t + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 + (p1 * 3 - p0 - p2 * 3 + p3) * t3) * 0.5
			table.insert(out, Vector3.new(p.X, 0, p.Z))
		end
	end
	table.insert(out, points[n])
	return out
end

-- True if (x, z) is inside the polygon (a list of points, flat).
local function insidePolygon(points: { Vector3 }, x: number, z: number): boolean
	local inside = false
	local j = #points
	for i = 1, #points do
		local a, b = points[i], points[j]
		if (a.Z > z) ~= (b.Z > z) and x < (b.X - a.X) * (z - a.Z) / (b.Z - a.Z) + a.X then
			inside = not inside
		end
		j = i
	end
	return inside
end

Landscape.WaterLevel = -4 -- top of the water (the banks are at 0)

-- The coastal map's shapes (nil on the classic map).
local Coast = if Config.Map.Layout == "Coastal"
	then require(script.Parent.CoastalShapes)({
		SmoothPath = smoothPath,
		SegmentDistance = segmentDistance,
		InsidePolygon = insidePolygon,
		WaterLevel = Landscape.WaterLevel,
	})
	else nil
Landscape.Coast = Coast
Landscape.HasSea = Coast ~= nil

-- The map's edges (Config.Map.Bounds).
local Bounds = Config.Map.Bounds
Landscape.Bounds = Bounds

-- True if (x, z) is on the map, at least `margin` studs in from the edge
-- (a negative margin allows that far outside it).
function Landscape.InBounds(x: number, z: number, margin: number?): boolean
	local m = margin or 0
	return x > Bounds.MinX + m and x < Bounds.MaxX - m and z > Bounds.MinZ + m and z < Bounds.MaxZ - m
end

-- A random spot on the map, at least `margin` studs in from the edge.
function Landscape.RandomPoint(rng: Random, margin: number?): Vector3
	local m = margin or 0
	return Vector3.new(rng:NextNumber(Bounds.MinX + m, Bounds.MaxX - m), 0, rng:NextNumber(Bounds.MinZ + m, Bounds.MaxZ - m))
end

local function polylineDistance(points: { Vector3 }, x: number, z: number): (number, number)
	local best, bestIndex = math.huge, 1
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local d = segmentDistance(x, z, a.X, a.Z, b.X, b.Z)
		if d < best then
			best, bestIndex = d, i
		end
	end
	return best, bestIndex
end

---------------------------------------------------------------------------
-- Biomes
---------------------------------------------------------------------------

Landscape.Biomes = {
	Forest = {
		DisplayName = "Pine Forest",
		Material = Enum.Material.Grass,
		Color = Color3.fromRGB(78, 112, 58),
	},
	Prairie = {
		DisplayName = "Sweetwater Prairie",
		Material = Enum.Material.LeafyGrass,
		Color = Color3.fromRGB(150, 160, 86),
	},
	Scrub = {
		DisplayName = "Sagebrush Flats",
		Material = Enum.Material.Ground,
		Color = Color3.fromRGB(176, 160, 104),
	},
	Badlands = {
		DisplayName = "Red Rock Badlands",
		Material = Enum.Material.Sandstone,
		Color = Color3.fromRGB(186, 104, 64),
	},
	Desert = {
		DisplayName = "Painted Desert",
		Material = Enum.Material.Sand,
		Color = Color3.fromRGB(222, 196, 140),
	},
	Mountains = {
		DisplayName = "Granite Mountains",
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(118, 112, 108),
	},
}

Landscape.RockMaterial = Enum.Material.Rock -- bare rock on high ground
Landscape.RockColor = Color3.fromRGB(122, 112, 104)
Landscape.TowerMaterial = Enum.Material.Basalt
Landscape.TowerColor = Color3.fromRGB(104, 92, 84)
Landscape.ButteMaterial = Enum.Material.Sandstone -- same red rock as the badlands
Landscape.SteepSlope = 1.1 -- coastal map: ground steeper than this (studs up per stud across) is bare rock
Landscape.BankMaterial = Enum.Material.Mud
Landscape.BankColor = Color3.fromRGB(112, 92, 66)

-- Each spot takes the biome of the nearest seed (with wavy edges). Traced from the place owner's sketch.
Landscape.BiomeSeeds = {
	-- big forest, north-west
	{ "Forest", -840, -630 },
	{ "Forest", -440, -670 },
	{ "Forest", -1000, -290 },
	{ "Forest", -640, -300 },
	{ "Forest", -260, -820 },
	{ "Forest", -1050, -900 },
	-- small forest, south-west edge
	{ "Forest", -1080, 330 },
	{ "Forest", -1020, 520 },
	{ "Forest", -900, 760 },
	{ "Forest", -800, 950 },
	-- prairie, north of the river
	{ "Prairie", -320, -330 },
	{ "Prairie", -60, -520 },
	{ "Prairie", 130, -760 },
	{ "Prairie", 280, -900 },
	{ "Prairie", -560, -80 },
	-- prairie, south of the river
	{ "Prairie", -1080, 80 },
	{ "Prairie", -800, 300 },
	{ "Prairie", -560, 330 },
	{ "Prairie", -300, 160 },
	{ "Prairie", -700, 620 },
	{ "Prairie", -440, 640 },
	{ "Prairie", -600, 900 },
	-- sagebrush band, north-east of town down to the south
	{ "Scrub", 380, -520 },
	{ "Scrub", 240, -230 },
	{ "Scrub", 70, 120 },
	{ "Scrub", -110, 460 },
	{ "Scrub", -300, 840 },
	{ "Scrub", -420, 1100 },
	-- badlands, south-east
	{ "Badlands", 380, 220 },
	{ "Badlands", 220, 560 },
	{ "Badlands", 60, 900 },
	{ "Badlands", 520, 600 },
	{ "Badlands", 820, 640 },
	{ "Badlands", 380, 1060 },
	{ "Badlands", 760, 1000 },
	-- desert, east
	{ "Desert", 780, -380 },
	{ "Desert", 1020, -100 },
	{ "Desert", 700, 80 },
	{ "Desert", 1030, 300 },
	{ "Desert", 980, -700 },
	-- mountains (the high ground itself comes from Landscape.Mountains below)
	{ "Mountains", -300, -1150 },
	{ "Mountains", 200, -1150 },
	{ "Mountains", 650, -1100 },
	{ "Mountains", 640, -760 },
}
for _, seed in Landscape.BiomeSeeds do
	seed[2] *= S
	seed[3] *= S
end
if Coast then
	Landscape.Biomes = Coast.Biomes
	Landscape.BankColor = Coast.BankColor
end

local function warp(x: number, z: number): (number, number)
	local u, v = x / S, z / S
	local wx = 70 * math.sin(u / 170 + 1.3) * math.cos(v / 210 - 0.7) + 35 * math.sin((u + v) / 95)
	local wz = 70 * math.cos(u / 190 - 0.4) * math.sin(v / 160 + 2.1) + 35 * math.sin((u - v) / 105)
	return x + wx * S, z + wz * S
end

-- A key of Landscape.Biomes.
function Landscape.BiomeAt(x: number, z: number): string
	if Coast then
		return Coast.BiomeAt(x, z)
	end
	local wx, wz = warp(x, z)
	local best, bestDistance = "Prairie", math.huge
	for _, seed in Landscape.BiomeSeeds do
		local d = flatDistance(wx, wz, seed[2], seed[3])
		if d < bestDistance then
			best, bestDistance = seed[1], d
		end
	end
	return best
end

function Landscape.BiomeName(position: Vector3): string
	local key = Landscape.BiomeAt(position.X, position.Z)
	if Coast then
		local name = Coast.PlaceName(key, position.X, position.Z, key == "Prairie" and Landscape.IsFarSideOfRiver(position.X, position.Z))
		if name then
			return name
		end
	end
	local biome = Landscape.Biomes[key]
	return if biome then biome.DisplayName else "No-Man's-Land"
end

---------------------------------------------------------------------------
-- Water
---------------------------------------------------------------------------

-- Starts at a spring by the mountains and runs south-west off the west edge.
Landscape.River = {
	Name = "Sweetwater River",
	Width = 34, -- bank to bank at the spring end...
	EndWidth = 34 * 5, -- ...widening smoothly to 5x by the time it leaves the map past Settler Valley
	Depth = 9, -- at the spring end
	EndDepth = 14,
	Points = smoothPath({
		at(470, -880),
		at(390, -770),
		at(320, -672),
		at(200, -504),
		at(80, -380),
		at(-40, -252),
		at(-180, -140),
		at(-320, -42),
		at(-460, 50),
		at(-600, 126),
		at(-720, 160),
		at(-840, 210),
		at(-940, 336),
		at(-1040, 315),
		at(-1260, 252),
	}, 4),
}

-- The lake the river starts from, under the mountains (fishing comes later).
-- Overlapping circles give it a natural, lobed shoreline.
Landscape.Lake = {
	Name = "Sweetwater Lake",
	Depth = 14,
	Circles = {
		{ X = 430 * S, Z = -890 * S, Radius = 80 * S },
		{ X = 500 * S, Z = -925 * S, Radius = 48 * S },
		{ X = 360 * S, Z = -850 * S, Radius = 52 * S },
		{ X = 420 * S, Z = -960 * S, Radius = 44 * S },
	},
}

if Coast then
	Landscape.River = Coast.River
	Landscape.Lake = Coast.Lake
end

-- Creeks (narrow streams) and swamp pools: coastal map only.
Landscape.Creeks = if Coast then Coast.Creeks else {}
Landscape.Pools = if Coast then Coast.Pools else {}
for _, creek in Landscape.Creeks do
	local pad = creek.Width / 2 + 2
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, q in creek.Points do
		minX, maxX = math.min(minX, q.X - pad), math.max(maxX, q.X + pad)
		minZ, maxZ = math.min(minZ, q.Z - pad), math.max(maxZ, q.Z + pad)
	end
	creek.MinX, creek.MaxX, creek.MinZ, creek.MaxZ = minX, maxX, minZ, maxZ
end

-- The lie of the land on the coastal map (heights, valleys, the plateau...):
-- see Shared/Relief. nil on the classic map, where the land is flat but for
-- its hills.
local Relief = if Coast and Coast.Relief then require(script.Parent.Relief)(Landscape, Coast, Config) else nil
Landscape.Relief = Relief

-- Cumulative length along the river, for working out how wide it is where
Landscape.River.Lengths = {}
do
	local points, lengths = Landscape.River.Points, Landscape.River.Lengths
	lengths[1] = 0
	for i = 2, #points do
		lengths[i] = lengths[i - 1] + (points[i] - points[i - 1]).Magnitude
	end
	Landscape.River.Length = lengths[#points]
end

function Landscape.RiverDistance(x: number, z: number): number
	return (polylineDistance(Landscape.River.Points, x, z))
end

-- How far along the river (x, z) is, from 0 at the spring to 1 at the far end.
local function riverFraction(points: { Vector3 }, i: number, x: number, z: number): number
	local a, b = points[i], points[i + 1]
	local abx, abz = b.X - a.X, b.Z - a.Z
	local lenSq = abx * abx + abz * abz
	local t = if lenSq > 0 then math.clamp(((x - a.X) * abx + (z - a.Z) * abz) / lenSq, 0, 1) else 0
	local river = Landscape.River
	return (river.Lengths[i] + t * math.sqrt(lenSq)) / river.Length
end

local function widthAtFraction(f: number): number
	local river = Landscape.River
	return river.Width + (river.EndWidth - river.Width) * f
end

-- Distance from the river's centre line, and the river's width there.
function Landscape.RiverInfo(x: number, z: number): (number, number, number)
	local points = Landscape.River.Points
	local d, i = polylineDistance(points, x, z)
	local f = riverFraction(points, i, x, z)
	local river = Landscape.River
	return d, widthAtFraction(f), river.Depth + (river.EndDepth - river.Depth) * f
end

-- The river's width (bank to bank) next to (x, z).
function Landscape.RiverWidthAt(x: number, z: number): number
	local _, width = Landscape.RiverInfo(x, z)
	return width
end

-- How far outside the pool (x, z) is (negative = inside).
function Landscape.LakeDistance(x: number, z: number): number
	local best = math.huge
	for _, c in Landscape.Lake.Circles do
		best = math.min(best, flatDistance(x, z, c.X, c.Z) - c.Radius)
	end
	return best
end

-- Water distances are only worked out this far; anything further reads as this.
local FAR = 400

-- How far outside the nearest creek (x, z) is (negative = in it), and that creek.
function Landscape.CreekDistance(x: number, z: number): (number, any)
	local best, which = FAR, nil
	for _, creek in Landscape.Creeks do
		if x > creek.MinX - best and x < creek.MaxX + best and z > creek.MinZ - best and z < creek.MaxZ + best then
			local d = polylineDistance(creek.Points, x, z) - creek.Width / 2
			if d < best then
				best, which = d, creek
			end
		end
	end
	return best, which
end

-- How far outside the nearest swamp pool (x, z) is (negative = in it).
function Landscape.PoolDistance(x: number, z: number): number
	local best = FAR
	for _, pool in Landscape.Pools do
		local dx, dz = x - pool.X, z - pool.Z
		if math.abs(dx) < pool.Radius + best and math.abs(dz) < pool.Radius + best then
			best = math.min(best, math.sqrt(dx * dx + dz * dz) - pool.Radius)
		end
	end
	return best
end

-- How far (x, z) is from the sea: positive on land, negative at sea (none on
-- the classic map, so always far). Worked out up to `cap` studs (default 400).
function Landscape.SeaDistance(x: number, z: number, cap: number?): number
	if Coast then
		return Coast.LandDistance(x, z, cap)
	end
	return cap or 400
end

-- Negative when (x, z) is in the water (river, lake, creek, pool or sea);
-- otherwise how far it is from the water's edge.
local riverBox = { MinX = math.huge, MaxX = -math.huge, MinZ = math.huge, MaxZ = -math.huge }
for _, q in Landscape.River.Points do
	local pad = Landscape.River.EndWidth / 2
	riverBox.MinX, riverBox.MaxX = math.min(riverBox.MinX, q.X - pad), math.max(riverBox.MaxX, q.X + pad)
	riverBox.MinZ, riverBox.MaxZ = math.min(riverBox.MinZ, q.Z - pad), math.max(riverBox.MaxZ, q.Z + pad)
end

function Landscape.WaterDistance(x: number, z: number): number
	local best = Landscape.LakeDistance(x, z)
	if Coast then
		best = math.min(best, Landscape.CreekDistance(x, z), Landscape.PoolDistance(x, z))
	end
	-- the river (skipped when even its bounding box is further than water already found)
	local outX = math.max(riverBox.MinX - x, 0, x - riverBox.MaxX)
	local outZ = math.max(riverBox.MinZ - z, 0, z - riverBox.MaxZ)
	if math.max(outX, outZ) < best then
		local d, width = Landscape.RiverInfo(x, z)
		best = math.min(best, d - width / 2)
	end
	if Coast then
		best = math.min(best, Coast.LandDistance(x, z, math.clamp(best, 2, FAR)))
	end
	return best
end

--[[
	True on the river's far side from Settler Valley. On the classic map that's
	the north (forest) side: the river runs south-west, so in its upper reaches
	this is the west bank. On the coastal map it's the east bank (the High
	Prairie). Settlers live on the near side; Mustangs, Appaloosas and the river
	gold rocks go by this too.
]]
local farSideSign = if Coast then Coast.FarSideSign else 1
function Landscape.IsFarSideOfRiver(x: number, z: number): boolean
	local points = Landscape.River.Points
	local _, i = polylineDistance(points, x, z)
	local a, b = points[i], points[i + 1]
	local dx, dz = b.X - a.X, b.Z - a.Z
	local px, pz = x - a.X, z - a.Z
	return (dx * pz - dz * px) * farSideSign > 0
end

---------------------------------------------------------------------------
-- Wharves (coastal map): each one stands on the shore nearest its spot in
-- Config.Map.Wharves, with its pier pointing straight out to sea.
---------------------------------------------------------------------------

Landscape.Wharves = {} -- { Key, Name, Size, Road, Position (on the shore), Out (towards the sea) }
if Coast then
	for _, w in Config.Map.Wharves do
		local from = w.Position
		local bestR, bestDir = math.huge, Vector3.new(0, 0, 1)
		for k = 0, 47 do
			local a = k / 48 * math.pi * 2
			local dir = Vector3.new(math.cos(a), 0, math.sin(a))
			for r = 0, 500, 4 do
				if r >= bestR then
					break
				end
				local q = from + dir * r
				if Coast.LandDistance(q.X, q.Z, 8) < 0 then
					bestR, bestDir = r, dir
					break
				end
			end
		end
		local shore = if bestR < math.huge then from + bestDir * math.max(0, bestR - 8) else from
		table.insert(Landscape.Wharves, {
			Key = w.Key,
			Name = w.Name,
			Size = w.Size,
			Road = w.Road,
			Anchor = from,
			Position = Vector3.new(shore.X, 0, shore.Z),
			Out = bestDir,
		})
	end
end

---------------------------------------------------------------------------
-- Railway and roads
---------------------------------------------------------------------------

-- The Nitro Express route, from the north edge to the east edge (both ends off the map).
Landscape.Railway = if Coast then Coast.Railway else smoothPath({
	at(300, -1330),
	at(262, -1150),
	at(180, -987),
	at(80, -798),
	at(-60, -610),
	at(-180, -470),
	at(-440, -250),
	at(-640, -95),
	at(-735, 60),
	at(-700, 210),
	at(-560, 290),
	at(-340, 270),
	at(-160, 200),
	at(40, 170),
	at(260, 120),
	at(520, 0),
	at(760, -150),
	at(1000, -240),
	at(1150, -265),
	at(1330, -290),
}, 6)

-- Cumulative length along the railway, for moving the train
Landscape.RailwayLengths = {}
do
	local total = 0
	Landscape.RailwayLengths[1] = 0
	for i = 2, #Landscape.Railway do
		total += (Landscape.Railway[i] - Landscape.Railway[i - 1]).Magnitude
		Landscape.RailwayLengths[i] = total
	end
	Landscape.RailwayLength = total
end

-- Position (flat, y = 0) and direction of travel at `distance` studs along the railway.
local function railwayFlatAt(distance: number): (Vector3, Vector3)
	local points, lengths = Landscape.Railway, Landscape.RailwayLengths
	local n = #points
	if distance <= 0 then
		local dir = (points[2] - points[1]).Unit
		return points[1] + dir * distance, dir
	elseif distance >= lengths[n] then
		local dir = (points[n] - points[n - 1]).Unit
		return points[n] + dir * (distance - lengths[n]), dir
	end
	local lo, hi = 1, n
	while hi - lo > 1 do
		local mid = (lo + hi) // 2
		if lengths[mid] <= distance then
			lo = mid
		else
			hi = mid
		end
	end
	local a, b = points[lo], points[hi]
	local t = (distance - lengths[lo]) / math.max(lengths[hi] - lengths[lo], 0.001)
	return a:Lerp(b, t), (b - a).Unit
end

-- Smooths a line of heights `step` studs apart: averaged over `smooth` studs
-- either way, pulled to any pins ({ index, height }) near them, never steeper
-- than `grade` and never below the river banks.
local function gradeProfile(raw: { number }, step: number, smooth: number, grade: number, pins: { { number } }?): { number }
	local n = #raw
	local half = math.max(1, math.floor(smooth / step))
	local prefix = { 0 }
	for i = 1, n do
		prefix[i + 1] = prefix[i] + raw[i]
	end
	local out = table.create(n, 0)
	for i = 1, n do
		local a, b = math.max(1, i - half), math.min(n, i + half)
		out[i] = (prefix[b + 1] - prefix[a]) / (b - a + 1)
	end
	for _, pin in pins or {} do
		local index, height = pin[1], pin[2]
		local delta = height - out[index]
		for i = 1, n do
			local t = math.abs(i - index) / half
			if t < 1 then
				out[i] += delta * (1 - t * t * (3 - 2 * t))
			end
		end
	end
	local rise = grade * step
	for i = 2, n do
		out[i] = math.clamp(out[i], out[i - 1] - rise, out[i - 1] + rise)
	end
	for i = n - 1, 1, -1 do
		out[i] = math.clamp(out[i], out[i + 1] - rise, out[i + 1] + rise)
	end
	for i = 1, n do
		out[i] = math.max(out[i], 0)
	end
	return out
end
Landscape.GradeProfile = gradeProfile

-- Height of the railway (the ground under its bed) every PROFILE_STEP studs
-- along it. On the coastal map it follows the land (Relief), smoothed and
-- graded; on the classic map it's level at 0. Worked out the first time it's needed.
local PROFILE_STEP = 16
local railHeights: { number }? = nil
local function railwayHeights(): { number }
	if railHeights then
		return railHeights
	end
	local n = math.floor(Landscape.RailwayLength / PROFILE_STEP) + 2
	local raw = table.create(n, 0)
	if Relief then
		for i = 1, n do
			local q = railwayFlatAt((i - 1) * PROFILE_STEP)
			raw[i] = Relief.Base(q.X, q.Z)
		end
		local settings = Coast.Relief.Railway
		raw = gradeProfile(raw, PROFILE_STEP, settings.Smooth, settings.Grade)
	end
	railHeights = raw
	return raw
end

-- Height of the railway's ground `distance` studs along it.
function Landscape.RailwayY(distance: number): number
	if not Relief then
		return 0
	end
	local heights = railwayHeights()
	local f = math.clamp(distance / PROFILE_STEP, 0, #heights - 1.001)
	local i = math.floor(f)
	return heights[i + 1] + (heights[i + 2] - heights[i + 1]) * (f - i)
end

-- Position (at the height of the ground under the track bed) and direction of
-- travel at `distance` studs along the railway.
function Landscape.RailwayAt(distance: number): (Vector3, Vector3)
	local p, dir = railwayFlatAt(distance)
	if Relief then
		p = Vector3.new(p.X, Landscape.RailwayY(distance), p.Z)
	end
	return p, dir
end

-- The railway's points (Landscape.Railway) at the height of the ground under the track.
local railway3D: { Vector3 }? = nil
function Landscape.Railway3D(): { Vector3 }
	if not railway3D then
		local list = {}
		for i, q in Landscape.Railway do
			table.insert(list, Vector3.new(q.X, Landscape.RailwayY(Landscape.RailwayLengths[i]), q.Z))
		end
		railway3D = list
	end
	return railway3D :: { Vector3 }
end

function Landscape.RailwayDistance(x: number, z: number): number
	return (polylineDistance(Landscape.Railway, x, z))
end

-- How far along the railway the point closest to (x, z) is.
function Landscape.RailwayDistanceAlong(x: number, z: number): number
	local _, i = polylineDistance(Landscape.Railway, x, z)
	local a, b = Landscape.Railway[i], Landscape.Railway[i + 1]
	local ab = b - a
	local t = math.clamp(((x - a.X) * ab.X + (z - a.Z) * ab.Z) / math.max(ab.X * ab.X + ab.Z * ab.Z, 0.001), 0, 1)
	return Landscape.RailwayLengths[i] + ab.Magnitude * t
end

-- The station: on the railway, at the point closest to town
Landscape.StationDistance = Landscape.RailwayDistanceAlong(0, 0)

-- A wagon route with FollowRailway runs beside the track (Config.Wagons.Routes):
-- its Start and Via are worked out here, Offset studs to the town side of the
-- rails (east of them going south, north of them going east), from where the
-- track comes onto the map to the point on it nearest Until. From there it heads
-- straight for End. The flattened strip for the rails and the trail together
-- make the gap through the mountains wide enough for both.
for _, route in Config.Wagons.Routes do
	local follow = route.FollowRailway
	if not follow then
		continue
	end
	local from = 0
	while from < Landscape.RailwayLength do
		local q = railwayFlatAt(from)
		if Landscape.InBounds(q.X, q.Z, (follow.EdgeMargin or 15) + follow.Offset) then
			break
		end
		from += 4
	end
	local to = Landscape.RailwayDistanceAlong(follow.Until.X, follow.Until.Z)
	local spacing = follow.Spacing or 40
	local path = {}
	local d = from
	while d <= to do
		local q, dir = railwayFlatAt(d)
		table.insert(path, q + Vector3.new(dir.Z, 0, -dir.X) * follow.Offset)
		d += spacing
	end
	route.Start = table.remove(path, 1)
	route.Via = path
end

-- Roads: dirt roads from town to each faction's camp, and the wagon trails off each side of the map.
-- The faction roads leave from whichever end of the town's main street faces the camp.
Landscape.Roads = {}
for _, name in Config.FactionOrder do
	local camp = Config.Factions[name].Center
	table.insert(Landscape.Roads, { Name = "Road", A = Town.GateToward(camp), B = camp, Width = 14 })
end
-- A wagon route's whole path: its start, any bends (Via) and its end in town.
function Landscape.RoutePath(route): { Vector3 }
	local path = { route.Start }
	for _, q in route.Via or {} do
		table.insert(path, q)
	end
	table.insert(path, route.End)
	return path
end
for _, route in Config.Wagons.Routes do
	local path = Landscape.RoutePath(route)
	for i = 1, #path - 1 do
		table.insert(Landscape.Roads, { Name = "WagonTrail", A = path[i], B = path[i + 1], Width = 12 })
	end
end
for _, wharf in Config.Map.Wharves do
	if wharf.Road then
		table.insert(Landscape.Roads, { Name = "Road", A = Town.GateToward(wharf.Position), B = wharf.Position, Width = 14 })
	end
end

-- Toll booth sites: spots for sale beside each wagon trail (see PropertyService).
-- Spread along the trail, alternating sides, skipping town, water, the railway,
-- faction camps and the diggings. Each faces the trail so its gate arm reaches over it.
Landscape.TollBoothSites = {} -- { Key, Route, Index, Position, Facing (towards the trail) }
do
	local T = Config.Properties.TollBooth
	for _, route in Config.Wagons.Routes do
		if T.Routes and not T.Routes[route.Name] then
			continue
		end
		local path = Landscape.RoutePath(route)
		local a, b = path[1], path[2] -- along the first stretch in from the edge
		local along = (b - a) * Vector3.new(1, 0, 1)
		local dir = along.Unit
		local side = Vector3.new(-dir.Z, 0, dir.X)
		local count, tries = 0, 0
		local t = 0.12
		while count < T.SitesPerRoute and t < 0.9 and tries < 60 do
			tries += 1
			local sign = if count % 2 == 0 then 1 else -1
			local p = a + along * t + side * sign * T.SiteOffset
			local ok = p.Magnitude > Config.Map.TownRadius + 120
				and Landscape.WaterDistance(p.X, p.Z) > 30
				and Landscape.RailwayDistance(p.X, p.Z) > Config.Train.TrackClearance + 30
			for _, name in Config.FactionOrder do
				if ((Config.Factions[name].Center - p) * Vector3.new(1, 0, 1)).Magnitude < Config.Map.FactionCampRadius + 60 then
					ok = false
				end
			end
			for _, area in Config.Mines.Areas do
				if ((area.Center - p) * Vector3.new(1, 0, 1)).Magnitude < area.Radius + 30 then
					ok = false
				end
			end
			if ok then
				count += 1
				table.insert(Landscape.TollBoothSites, {
					Key = `Toll_{route.Name}_{count}`,
					Route = route.Name,
					Index = count,
					Position = Vector3.new(p.X, 0, p.Z),
					Facing = -side * sign,
				})
				t += 0.78 / T.SitesPerRoute
			else
				t += 0.02
			end
		end
	end
end

---------------------------------------------------------------------------
-- Faction home areas: organic shapes inside their biomes, marked by posts.
---------------------------------------------------------------------------

-- How far the area's edge is from its centre in direction `angle` (radians).
function Landscape.FactionEdgeRadius(name: string, angle: number): number
	local f = Config.Factions[name]
	local seed = f.AreaSeed or 0
	local wobble = 1 + 0.13 * math.sin(3 * angle + seed) + 0.08 * math.sin(5 * angle + seed * 1.7) + 0.06 * math.sin(2 * angle - seed * 0.6)
	return f.AreaRadius * wobble
end

-- How far from its centre a faction's home area can reach (the round part
-- plus any Extend land). Handy for searching the whole area.
local reachCache = {}
function Landscape.FactionReach(name: string): number
	if reachCache[name] then
		return reachCache[name]
	end
	local f = Config.Factions[name]
	local reach = f.AreaRadius * 1.3
	for _, p in f.Extend or {} do
		reach = math.max(reach, ((p - f.Center) * Vector3.new(1, 0, 1)).Magnitude)
	end
	reachCache[name] = reach
	return reach
end

-- Which faction's home area (x, z) is in, or nil.
-- An area is the wobbly circle round its centre plus its Extend land (Config.Factions).
function Landscape.FactionAt(x: number, z: number): string?
	for _, name in Config.FactionOrder do
		local f = Config.Factions[name]
		local dx, dz = x - f.Center.X, z - f.Center.Z
		local d = math.sqrt(dx * dx + dz * dz)
		local inRound = d <= f.AreaRadius * 1.3 and d <= Landscape.FactionEdgeRadius(name, math.atan2(dz, dx))
		if inRound or (f.Extend and d <= Landscape.FactionReach(name) and insidePolygon(f.Extend, x, z)) then
			local offSide = f.SouthOfRiverOnly and (Landscape.IsFarSideOfRiver(x, z) or Landscape.WaterDistance(x, z) < 0)
			-- the sea is never anyone's home ground
			local atSea = Coast ~= nil and Coast.LandDistance(x, z, 2) < 0
			if not offSide and not atSea then
				return name
			end
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Gameplay spots that must stay flat and clear
---------------------------------------------------------------------------

-- Target: the height the spot is levelled to (coastal map; default the land's base there).
type Spot = { X: number, Z: number, Radius: number, Scale: number, Target: (() -> number)?, Y: number?, Grazing: boolean? }
-- Level: a lane levelled to one height (Target) instead of following the land under it.
type Lane = { A: Vector3, B: Vector3, HalfWidth: number, Scale: number?, Target: (() -> number)?, Follow: boolean?, Rail: boolean?, Road: boolean?, Grazing: boolean? }

local spots: { Spot }? = nil
local lanes: { Lane }? = nil

-- blend: how far the land takes to rise back up around it (default FlatBlend)
local function addSpot(list: { Spot }, p: Vector3, radius: number, blend: number?)
	local scale = if blend then (Landscape.FlatBlend * S) / blend else 1
	table.insert(list, { X = p.X, Z = p.Z, Radius = radius, Scale = scale })
end

-- Built on first use so it always matches Config.
local function gameplaySpots(): ({ Spot }, { Lane })
	if spots and lanes then
		return spots, lanes
	end
	local s: { Spot } = {}
	local l: { Lane } = {}
	local G = Config.Gathering
	addSpot(s, Vector3.zero, Config.Map.TownRadius + 30)
	for _, name in Config.FactionOrder do
		addSpot(s, Config.Factions[name].Center, Config.Map.FactionCampRadius + 60)
	end
	for _, road in Landscape.Roads do
		table.insert(l, { A = road.A, B = road.B, HalfWidth = road.Width / 2 + 10, Road = true })
	end
	addSpot(s, (railwayFlatAt(Landscape.StationDistance)), 60)
	s[#s].Target = function()
		return Landscape.RailwayY(Landscape.StationDistance)
	end
	for _, p in Config.Bandits.CampSpots do
		addSpot(s, p, 55)
	end
	for _, p in G.PowderDepotSpots do
		addSpot(s, p, 25)
	end
	addSpot(s, Config.GhostTown.Position, 115)
	addSpot(s, G.GoldVein, 40)
	for _, herd in G.BuffaloHerds do
		addSpot(s, herd, G.AnimalWanderRadius * 1.5 + 30)
		s[#s].Grazing = true -- open grazing: wheat and grass may grow on it
	end
	-- a flat pad for each mine, cut into the diggings' hills
	for _, plot in Landscape.MinePlots do
		addSpot(s, plot.Position, Config.Mines.PlotRadius, 10) -- steep sides, like a cutting
		if plot.Lone then
			-- the ravine up to a lone mountain mine (steep walls, so it stays hidden)
			table.insert(l, {
				A = plot.Position,
				B = plot.Position - plot.Facing * Config.Mines.LoneTrailLength,
				HalfWidth = 8,
				Scale = (Landscape.FlatBlend * S) / 14,
				Target = function()
					return if Relief then Relief.Base(plot.Position.X, plot.Position.Z) else 0
				end,
			})
		end
	end
	for _, lane in Config.Events.StampedeLanes do
		table.insert(l, { A = lane[1], B = lane[2], HalfWidth = 22, Follow = true, Grazing = true })
	end
	-- no-fighting zones (the coastal map's wharf) and the wharves themselves
	for _, zone in Config.Map.SafeZones do
		addSpot(s, zone.Center, math.min(zone.Radius, 60))
	end
	for _, wharf in Landscape.Wharves do
		addSpot(s, wharf.Position, if wharf.Size == "Large" then 50 else 30)
	end
	-- valleys for the creeks where they come down out of the mountains
	if Coast then
		for _, creek in Landscape.Creeks do
			local points = creek.Points
			for i = 1, #points - 1, 4 do -- (the points are about 12 studs apart)
				local a, b = points[i], points[math.min(#points, i + 4)]
				if math.min(a.Z, b.Z) < Coast.MountainFootZ((a.X + b.X) / 2) + 350 then
					table.insert(l, { A = a, B = b, HalfWidth = creek.Width / 2 + 8, Follow = true })
				end
			end
		end
	end
	spots, lanes = s, l
	return s, l
end

-- How far (x, z) is outside the nearest gameplay spot, road, railway or stampede lane
-- (negative = inside one). Used to flatten the land around them.
function Landscape.GameplayClearance(x: number, z: number): number
	local s, l = gameplaySpots()
	local best = Landscape.RailwayDistance(x, z) - (Config.Train.TrackClearance + 6)
	for _, spot in s do
		best = math.min(best, (flatDistance(x, z, spot.X, spot.Z) - spot.Radius) * spot.Scale)
	end
	for _, lane in l do
		best = math.min(best, (segmentDistance(x, z, lane.A.X, lane.A.Z, lane.B.X, lane.B.Z) - lane.HalfWidth) * (lane.Scale or 1))
	end
	return best
end

-- Like GameplayClearance, but the buffalo herds' grazing ground and the
-- stampede lanes don't count: soft plants (wheat) may grow there.
function Landscape.PlantClearance(x: number, z: number): number
	local s, l = gameplaySpots()
	local best = Landscape.RailwayDistance(x, z) - (Config.Train.TrackClearance + 6)
	for _, spot in s do
		if not spot.Grazing then
			best = math.min(best, (flatDistance(x, z, spot.X, spot.Z) - spot.Radius) * spot.Scale)
		end
	end
	for _, lane in l do
		if not lane.Grazing then
			best = math.min(best, (segmentDistance(x, z, lane.A.X, lane.A.Z, lane.B.X, lane.B.Z) - lane.HalfWidth) * (lane.Scale or 1))
		end
	end
	return best
end

-- Every keep-flat shape, for MapBuilder to filter per chunk:
-- circles { X, Z, Radius } and segments { A, B, HalfWidth } (the railway is split into segments).
function Landscape.Keepouts(): ({ Spot }, { Lane })
	local s, l = gameplaySpots()
	local segments = table.clone(l)
	local rail = Landscape.Railway
	for i = 1, #rail - 1 do
		table.insert(segments, { A = rail[i], B = rail[i + 1], HalfWidth = Config.Train.TrackClearance + 6, Rail = true })
	end
	return s, segments
end

---------------------------------------------------------------------------
-- Coastal map: the roads follow the land, and every flat spot is levelled to
-- its own height (see Shared/Relief).
---------------------------------------------------------------------------

-- Each road as a line of points every PROFILE_STEP studs, at the height of its
-- ground: { Name, Width, Points } (the faction roads, the wharf road and each
-- wagon route in one piece). Worked out the first time it's needed.
type RoadLine = { Name: string, Width: number, Points: { Vector3 } }
local roadLines: { RoadLine }? = nil
function Landscape.RoadLines(): { RoadLine }
	if roadLines then
		return roadLines
	end
	local lines: { RoadLine } = {}
	local settings = if Coast and Coast.Relief then Coast.Relief.Roads else nil
	-- a road through `path`, its height following the land (or the railway, where it runs beside it)
	local function add(name: string, width: number, path: { Vector3 }, follow)
		local flat: { Vector3 } = {}
		for i = 1, #path - 1 do
			local a, b = path[i] * Vector3.new(1, 0, 1), path[i + 1] * Vector3.new(1, 0, 1)
			local steps = math.max(1, math.ceil((b - a).Magnitude / PROFILE_STEP))
			for k = 0, steps - 1 do
				table.insert(flat, a:Lerp(b, k / steps))
			end
		end
		table.insert(flat, path[#path] * Vector3.new(1, 0, 1))
		local heights = table.create(#flat, 0)
		if Relief and settings then
			for i, q in flat do
				local h = Relief.Base(q.X, q.Z)
				if follow and Landscape.RailwayDistance(q.X, q.Z) < follow.Offset + 12 then
					h = Landscape.RailwayY(Landscape.RailwayDistanceAlong(q.X, q.Z))
				end
				heights[i] = h
			end
			local pins = { { 1, heights[1] }, { #flat, heights[#flat] } }
			heights = gradeProfile(heights, PROFILE_STEP, settings.Smooth, settings.Grade, pins)
		end
		local points = {}
		for i, q in flat do
			table.insert(points, Vector3.new(q.X, heights[i], q.Z))
		end
		table.insert(lines, { Name = name, Width = width, Points = points })
	end
	for _, name in Config.FactionOrder do
		local camp = Config.Factions[name].Center
		add("Road", 14, { Town.GateToward(camp), camp })
	end
	for _, wharf in Config.Map.Wharves do
		if wharf.Road then
			add("Road", 14, { Town.GateToward(wharf.Position), wharf.Position })
		end
	end
	for _, route in Config.Wagons.Routes do
		add("WagonTrail", 12, Landscape.RoutePath(route), route.FollowRailway)
	end
	roadLines = lines
	return lines
end

-- Every spot and lane the land is levelled to, with the height it's levelled
-- to: circles { X, Z, Radius, Scale, Y } and segments { A, B, HalfWidth,
-- Scale, Follow } (A.Y and B.Y are the heights at each end; Follow = level
-- the shapes out but keep the land's own height). The roads and the railway
-- come as short pieces along their graded lines.
local flatCircles: { Spot }? = nil
local flatSegments: { Lane }? = nil
function Landscape.FlatTargets(): ({ Spot }, { Lane })
	if flatCircles and flatSegments then
		return flatCircles, flatSegments
	end
	local s, l = gameplaySpots()
	local circles: { Spot } = {}
	for _, spot in s do
		local y = if spot.Target then spot.Target() elseif Relief then Relief.Base(spot.X, spot.Z) else 0
		table.insert(circles, { X = spot.X, Z = spot.Z, Radius = spot.Radius, Scale = spot.Scale, Y = y })
	end
	local segments: { Lane } = {}
	for _, lane in l do
		if lane.Road then
			continue -- (replaced by the graded road lines below)
		end
		local copy = table.clone(lane)
		if lane.Target then
			local y = lane.Target()
			copy.A = Vector3.new(lane.A.X, y, lane.A.Z)
			copy.B = Vector3.new(lane.B.X, y, lane.B.Z)
		end
		table.insert(segments, copy)
	end
	for _, line in Landscape.RoadLines() do
		local points = line.Points
		for i = 1, #points - 1 do
			table.insert(segments, { A = points[i], B = points[i + 1], HalfWidth = line.Width / 2 + 10 })
		end
	end
	local rail = Landscape.Railway3D()
	for i = 1, #rail - 1 do
		table.insert(segments, { A = rail[i], B = rail[i + 1], HalfWidth = Config.Train.TrackClearance + 6, Rail = true })
	end
	flatCircles, flatSegments = circles, segments
	return circles, segments
end

--[[
	Levels the ground at (x, z) towards the flat spots and lanes near it: h is
	the land's own height there and base its smooth base (Relief); circles and
	segments are the ones from FlatTargets that might reach it. Inside a spot
	the ground is exactly its height; it blends back to the land over
	FlatBlend studs (less for spots with a Scale over 1). Where two overlap the
	closer one counts for more.
]]
function Landscape.Level(h: number, base: number, x: number, z: number, circles: { Spot }, segments: { Lane }): number
	local blend = Landscape.FlatBlend * S
	local strongest, weights, total = 0, 0, 0
	for _, c in circles do
		local dx, dz = x - c.X, z - c.Z
		local clearance = (math.sqrt(dx * dx + dz * dz) - c.Radius) * c.Scale
		if clearance < blend then
			local t = math.clamp(clearance / blend, 0, 1)
			local w = 1 - t * t * (3 - 2 * t)
			local ww = w * w * w + 1e-6
			weights += ww
			total += ww * (c.Y or base)
			strongest = math.max(strongest, w)
		end
	end
	for _, seg in segments do
		local a, b = seg.A, seg.B
		local abx, abz = b.X - a.X, b.Z - a.Z
		local lengthSq = abx * abx + abz * abz
		local u = if lengthSq > 0 then math.clamp(((x - a.X) * abx + (z - a.Z) * abz) / lengthSq, 0, 1) else 0
		local px, pz = a.X + abx * u - x, a.Z + abz * u - z
		local clearance = (math.sqrt(px * px + pz * pz) - seg.HalfWidth) * (seg.Scale or 1)
		if clearance < blend then
			local t = math.clamp(clearance / blend, 0, 1)
			local w = 1 - t * t * (3 - 2 * t)
			local ww = w * w * w + 1e-6
			weights += ww
			total += ww * (if seg.Follow then base else a.Y + (b.Y - a.Y) * u)
			strongest = math.max(strongest, w)
		end
	end
	if strongest <= 0 then
		return h
	end
	return h + (total / weights - h) * strongest
end

-- The flat targets sorted into squares, so HeightAt only looks at the ones near it.
local LEVEL_CELL = 128
local levelIndex: { [number]: { Circles: { Spot }, Segments: { Lane } } }? = nil
local function levelKey(cx: number, cz: number): number
	return (cx + 512) * 1024 + (cz + 512)
end
local function levelTargetsNear(x: number, z: number): ({ Spot }, { Lane })
	if not levelIndex then
		local index = {}
		local circles, segments = Landscape.FlatTargets()
		local blend = Landscape.FlatBlend * S
		local function put(item, minX: number, maxX: number, minZ: number, maxZ: number, kind: string)
			for cx = math.floor(minX / LEVEL_CELL), math.floor(maxX / LEVEL_CELL) do
				for cz = math.floor(minZ / LEVEL_CELL), math.floor(maxZ / LEVEL_CELL) do
					local key = levelKey(cx, cz)
					local entry = index[key]
					if not entry then
						entry = { Circles = {}, Segments = {} }
						index[key] = entry
					end
					table.insert(entry[kind], item)
				end
			end
		end
		for _, c in circles do
			local r = c.Radius + blend / c.Scale
			put(c, c.X - r, c.X + r, c.Z - r, c.Z + r, "Circles")
		end
		for _, seg in segments do
			local r = seg.HalfWidth + blend / (seg.Scale or 1)
			put(seg, math.min(seg.A.X, seg.B.X) - r, math.max(seg.A.X, seg.B.X) + r, math.min(seg.A.Z, seg.B.Z) - r, math.max(seg.A.Z, seg.B.Z) + r, "Segments")
		end
		levelIndex = index
	end
	local entry = (levelIndex :: any)[levelKey(math.floor(x / LEVEL_CELL), math.floor(z / LEVEL_CELL))]
	if entry then
		return entry.Circles, entry.Segments
	end
	return {}, {}
end

-- True if (position) is on or near a gameplay spot, road, the railway or a stampede lane.
function Landscape.IsNearGameplay(position: Vector3, margin: number?): boolean
	return Landscape.GameplayClearance(position.X, position.Z) < (margin or 0)
end

---------------------------------------------------------------------------
-- Forest trails: paths the Warriors have cut through the pine forest, out
-- from their camp. MapBuilder keeps trees off them and bares the ground.
---------------------------------------------------------------------------

Landscape.TrailWidth = 10
Landscape.ForestTrails = if Coast then Coast.ForestTrails else {
	-- east, towards the prairie north of the river
	smoothPath({ at(-900, -760), at(-780, -725), at(-650, -690), at(-520, -705), at(-390, -660), at(-250, -600) }, 6),
	-- south, past the hills to the forest's southern edge
	smoothPath({ at(-900, -760), at(-935, -630), at(-880, -490), at(-945, -370), at(-1010, -230) }, 6),
	-- a branch off the south trail, out to the prairie
	smoothPath({ at(-880, -490), at(-770, -420), at(-650, -340), at(-520, -250) }, 6),
	-- north-east, up towards the mountains
	smoothPath({ at(-900, -760), at(-830, -880), at(-690, -960), at(-540, -1010) }, 6),
}

-- How far (x, z) is from the middle of the nearest forest trail.
function Landscape.TrailDistance(x: number, z: number): number
	local best = math.huge
	for _, trail in Landscape.ForestTrails do
		for i = 1, #trail - 1 do
			local a, b = trail[i], trail[i + 1]
			best = math.min(best, segmentDistance(x, z, a.X, a.Z, b.X, b.Z))
		end
	end
	return best
end

---------------------------------------------------------------------------
-- High ground: hills, mountains and rocks
---------------------------------------------------------------------------

type Bump = { X: number, Z: number, Radius: number, Height: number, Name: string? }

local function hill(x: number, z: number, radius: number, height: number, name: string?): Bump
	return { X = x * S, Z = z * S, Radius = radius * S, Height = height, Name = name }
end

-- Smooth rounded hills. Radius is the footprint, Height the top.
Landscape.Hills = if Coast then table.clone(Coast.Hills) else {
	-- Prairie, north of the river
	hill(-120, -560, 70, 20, "Buffalo Hills"),
	hill(-40, -700, 55, 16),
	hill(-360, -150, 55, 14),
	hill(300, -830, 60, 18),
	-- Prairie, south of the river
	hill(-560, 470, 70, 20),
	hill(-380, 420, 50, 14),
	hill(-1120, 120, 60, 18),
	hill(-620, 1000, 70, 18),
	hill(-200, 300, 45, 12),
	-- Forest
	hill(-700, -470, 75, 24),
	hill(-960, -460, 65, 20),
	hill(-500, -820, 70, 22),
	hill(-1080, -620, 60, 18),
	hill(-1000, 620, 55, 16),
	-- Sagebrush
	hill(330, -380, 55, 15),
	hill(-120, 640, 55, 14),
	hill(-360, 960, 60, 16),
	-- Badlands
	hill(300, 700, 60, 18),
	hill(600, 1080, 70, 20),
	hill(120, 1080, 60, 16),
	-- Desert dunes
	hill(860, -100, 70, 16, "Sand Hills"),
	hill(1050, 150, 60, 14),
	hill(760, 260, 50, 12),
	hill(1100, -500, 60, 15),
}

---------------------------------------------------------------------------
-- Gold diggings: two clusters of rocky hills next to Settler Valley, with mine
-- plots cut into their slopes (each plot is a flat pad; see PropertyService).
---------------------------------------------------------------------------

Landscape.MinePlots = {} -- { Area, Index, Position, Facing (towards the hill) }
for areaIndex, area in Config.Mines.Areas do
	local c, r = area.Center, area.Radius
	if area.Lone then
		-- a single plot cut into a mountainside, facing into the slope
		table.insert(Landscape.MinePlots, {
			Area = area.Key,
			AreaName = area.Name,
			Index = 1,
			Position = Vector3.new(c.X, 0, c.Z),
			Facing = area.Facing or Vector3.new(0, 0, -1),
			Lone = true,
		})
		continue
	end
	local rng = Random.new(500 + areaIndex)
	-- hill country: a big hill in the middle, a ring of hills around it and a
	-- few more beyond, so the mines are tucked in among them
	table.insert(Landscape.Hills, { X = c.X, Z = c.Z, Radius = r * 0.7, Height = 34, Name = area.Name })
	for k = 1, area.Hills do
		local a = (k / area.Hills) * math.pi * 2 + rng:NextNumber(-0.35, 0.35)
		local d = r * (if k % 2 == 0 then rng:NextNumber(0.95, 1.25) else rng:NextNumber(0.6, 0.8))
		table.insert(Landscape.Hills, {
			X = c.X + math.cos(a) * d,
			Z = c.Z + math.sin(a) * d,
			Radius = r * rng:NextNumber(0.38, 0.5),
			Height = rng:NextNumber(18, 28),
		})
	end
	-- mine plots cut into the slopes between the hills, each facing in towards the middle
	local n = area.Plots
	for k = 1, n do
		local a = (k - 0.5) / n * math.pi * 2 + 0.3
		local p = Vector3.new(c.X + math.cos(a) * r * 0.62, 0, c.Z + math.sin(a) * r * 0.62)
		table.insert(Landscape.MinePlots, {
			Area = area.Key,
			AreaName = area.Name,
			Index = k,
			Position = p,
			Facing = (Vector3.new(c.X, 0, c.Z) - p).Unit,
		})
	end
end

-- The Granite Mountains: a high range along the north edge and a spur down the
-- north-east between the river and the desert. The railway goes through a pass.
Landscape.Mountains = {}
if Coast then
	Landscape.Mountains = Coast.Mountains
else
	local rng = Random.new(91)
	local function range(points: { Vector3 }, spacing: number, radius: { number }, height: { number })
		for i = 1, #points - 1 do
			local a, b = points[i], points[i + 1]
			local length = (b - a).Magnitude
			for d = 0, length, spacing * S do
				local p = a:Lerp(b, d / length)
				table.insert(Landscape.Mountains, {
					X = p.X + rng:NextNumber(-30, 30) * S,
					Z = p.Z + rng:NextNumber(-30, 30) * S,
					Radius = rng:NextNumber(radius[1], radius[2]) * S,
					Height = rng:NextNumber(height[1], height[2]),
				})
			end
		end
	end
	-- along the north edge, from the forest's north-east corner to the north-east corner
	range({ at(-560, -1170), at(0, -1140), at(500, -1150), at(1250, -1180) }, 90, { 150, 210 }, { 95, 170 })
	-- the north-east spur
	range({ at(560, -1040), at(820, -760), at(760, -540), at(640, -420) }, 80, { 100, 140 }, { 70, 130 })
end

-- Rolling hills around the rest of the map edge, so the world ends in high ground.
Landscape.EdgeHills = {}
if Coast then
	Landscape.EdgeHills = Coast.EdgeHills
else
	local rng = Random.new(77)
	local half = Config.Map.GroundSize / 2
	local function tryAdd(x: number, z: number)
		local radius = rng:NextNumber(110, 170) * S
		local height = rng:NextNumber(35, 75)
		table.insert(Landscape.EdgeHills, { X = x, Z = z, Radius = radius, Height = height })
	end
	local step = 150 * S
	for along = -half, half, step do
		local jitter = rng:NextNumber(-30, 30) * S
		tryAdd(-half + rng:NextNumber(-10, 30) * S, along + jitter) -- west edge
		tryAdd(along - jitter, half - rng:NextNumber(-10, 30) * S) -- south edge
		if along > -700 * S then
			tryAdd(half - rng:NextNumber(-10, 30) * S, along - jitter) -- east edge (north of that is mountains)
		end
		if along < -560 * S then
			tryAdd(along + jitter, -half + rng:NextNumber(-10, 30) * S) -- north-west edge (east of that is mountains)
		end
	end
end

-- Devil's Tower, buttes and mesas: steep sides you can't climb, so they block line of sight.
-- Kind is "Tower", "Butte" or "Mesa".
local function rock(kind: string, x: number, z: number, radius: number, height: number, name: string?)
	return { Kind = kind, X = x * S, Z = z * S, Radius = radius * S, Height = height * math.min(S, 1.25), Name = name }
end

Landscape.Rocks = if Coast then Coast.Rocks else {
	rock("Tower", 430, -470, 30, 120, "Devil's Tower"),
	rock("Butte", 500, 420, 20, 62, "Twin Buttes"),
	rock("Butte", 560, 470, 17, 52),
	rock("Mesa", 1040, 820, 70, 42, "Broken Mesa"),
	rock("Mesa", 920, -270, 50, 36, "Table Mesa"),
	rock("Butte", 140, 420, 16, 48, "Sentinel Rock"),
	rock("Butte", 700, 860, 22, 46, "Red Spires"),
	rock("Butte", 240, 900, 18, 40),
	rock("Butte", -560, -580, 20, 50, "Lookout Butte"),
	rock("Mesa", 1100, 380, 55, 38),
	rock("Butte", 1040, 560, 16, 40),
}

-- The rubble slope around a rock's foot (part of its footprint)
function Landscape.ApronOf(r): (number, number)
	if r.Kind == "Mesa" then
		return r.Radius + 25 * S, 10
	elseif r.Kind == "Tower" then
		return r.Radius * 1.9 + 10 * S, 18
	end
	return r.Radius * 1.9 + 10 * S, 12
end

-- Every bump (hills, mountains, edge hills, rock aprons) as one list, for building the terrain.
-- Material is set for rock aprons; otherwise the ground takes its biome's material.
function Landscape.AllBumps(): { { X: number, Z: number, R: number, H: number, Material: Enum.Material? } }
	local list = {}
	for _, group in { Landscape.Hills, Landscape.Mountains, Landscape.EdgeHills } do
		for _, b in group do
			table.insert(list, { X = b.X, Z = b.Z, R = b.Radius, H = b.Height, Material = b.Material })
		end
	end
	for _, r in Landscape.Rocks do
		local radius, height = Landscape.ApronOf(r)
		local material = if r.Kind == "Tower" then Landscape.RockMaterial else Landscape.ButteMaterial
		table.insert(list, { X = r.X, Z = r.Z, R = radius, H = height, Material = material })
	end
	return list
end

local allBumps = Landscape.AllBumps()

Landscape.FlatBlend = 45 -- studs (before scaling) over which hills fade down to flat ground beside roads and spots

-- 0 inside a gameplay spot, rising smoothly to 1 at FlatBlend studs outside it.
function Landscape.FlatMask(clearance: number): number
	local t = math.clamp(clearance / (Landscape.FlatBlend * S), 0, 1)
	return t * t * (3 - 2 * t)
end

function Landscape.BumpHeight(d: number, radius: number, height: number): number
	if d >= radius then
		return 0
	end
	return height * 0.5 * (1 + math.cos(math.pi * d / radius))
end

-- Height of the ground at (x, z): hills, mountains and rock aprons (smoothed flat around
-- gameplay spots), and the water channels. Not the steep rock bodies themselves.
function Landscape.HeightAt(x: number, z: number): number
	local h = 0
	for _, b in allBumps do
		local dx, dz = x - b.X, z - b.Z
		if math.abs(dx) < b.R and math.abs(dz) < b.R then
			h = math.max(h, Landscape.BumpHeight(math.sqrt(dx * dx + dz * dz), b.R, b.H))
		end
	end
	if Relief then
		-- coastal map: the lie of the land under the hills, everything levelled to its own height
		local lift, base = Relief.Lift(x, z)
		local circles, segments = levelTargetsNear(x, z)
		return Landscape.CarveWater(Landscape.Level(h + lift, base, x, z, circles, segments), x, z)
	end
	if h > 0 then
		h *= Landscape.FlatMask(Landscape.GameplayClearance(x, z))
	end
	return Landscape.CarveWater(h, x, z)
end

-- `p` moved up or down onto the ground (Landscape.HeightAt, so it works before
-- the terrain is built and ignores parts). For things placed at a Config spot.
function Landscape.SurfaceAt(p: Vector3): Vector3
	return Vector3.new(p.X, Landscape.HeightAt(p.X, p.Z), p.Z)
end

--[[
	Takes the height of the dry ground at (x, z) (hills and all) and cuts the
	water in: the river and lake beds, and on the coastal map the creeks, the
	swamp pools, the sea floor and the slope of the shore down to the water.
	`seaDistance` (Landscape.SeaDistance) can be passed in if it's known.
]]
function Landscape.CarveWater(h: number, x: number, z: number, seaDistance: number?): number
	if Coast then
		local land = seaDistance or Coast.LandDistance(x, z)
		if land < 0 then
			h = Coast.SeaFloor(x, z, land)
		elseif land < Coast.ShoreWidth then
			-- the ground runs down to the water's edge
			local t = land / Coast.ShoreWidth
			t = t * t * (3 - 2 * t)
			h = (Landscape.WaterLevel + 0.4) * (1 - t) + h * t
		end
		local cd, creek = Landscape.CreekDistance(x, z)
		if creek and cd < 0 then
			local half = creek.Width / 2
			local t = (cd + half) / half
			h = math.min(h, -creek.Depth * (1 - t * t))
		end
		for _, pool in Landscape.Pools do
			local dx, dz = x - pool.X, z - pool.Z
			if math.abs(dx) < pool.Radius and math.abs(dz) < pool.Radius then
				local t = math.sqrt(dx * dx + dz * dz) / pool.Radius
				if t < 1 then
					h = math.min(h, -pool.Depth * (1 - t * t))
				end
			end
		end
	end
	local rd, width, depth = Landscape.RiverInfo(x, z)
	local halfWidth = width / 2
	if rd < halfWidth then
		local t = rd / halfWidth
		h = math.min(h, -depth * (1 - t * t))
	end
	local ld = Landscape.LakeDistance(x, z)
	if ld < 0 then
		local depth = Landscape.Lake.Depth
		h = math.min(h, -math.min(depth, (-ld) / 18 * depth))
	end
	return h
end

--[[
	For MapBuilder, which works out the ground in square chunks: the water near
	the chunk from (x0, z0) to (x1, z1), as a function that takes a column's dry
	height and gives back its height with the water cut in, how far it is from
	the water (negative = under water) and whether that water is the sea. Looking only at the water close to
	the chunk keeps the big coastal map quick to build. nil if there's no water
	anywhere near the chunk.
]]
function Landscape.LocalWater(x0: number, z0: number, x1: number, z1: number): ((number, number, number) -> (number, number, boolean))?
	local pad = 24
	local function overlaps(minX: number, maxX: number, minZ: number, maxZ: number): boolean
		return maxX > x0 - pad and minX < x1 + pad and maxZ > z0 - pad and minZ < z1 + pad
	end
	-- river stretches near the chunk
	local river = Landscape.River
	local points = river.Points
	local riverSegs = {}
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local half = widthAtFraction(river.Lengths[i + 1] / river.Length) / 2
		if overlaps(math.min(a.X, b.X) - half, math.max(a.X, b.X) + half, math.min(a.Z, b.Z) - half, math.max(a.Z, b.Z) + half) then
			table.insert(riverSegs, i)
		end
	end
	local circles = {}
	for _, c in Landscape.Lake.Circles do
		if overlaps(c.X - c.Radius, c.X + c.Radius, c.Z - c.Radius, c.Z + c.Radius) then
			table.insert(circles, c)
		end
	end
	local creekSegs = {}
	for _, creek in Landscape.Creeks do
		local cp = creek.Points
		local half = creek.Width / 2
		for i = 1, #cp - 1 do
			local a, b = cp[i], cp[i + 1]
			if overlaps(math.min(a.X, b.X) - half, math.max(a.X, b.X) + half, math.min(a.Z, b.Z) - half, math.max(a.Z, b.Z) + half) then
				table.insert(creekSegs, { a.X, a.Z, b.X, b.Z, half, creek.Depth })
			end
		end
	end
	local pools = {}
	for _, pool in Landscape.Pools do
		if overlaps(pool.X - pool.Radius, pool.X + pool.Radius, pool.Z - pool.Radius, pool.Z + pool.Radius) then
			table.insert(pools, pool)
		end
	end
	-- the sea: none near, the shore runs through, or the whole chunk is out at sea
	local seaMode = "none"
	if Coast then
		local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
		local halfDiag = math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2) / 2
		local reach = halfDiag + 230
		local land = Coast.LandDistance(cx, cz, reach + 1)
		if land < -reach then
			seaMode = "deep"
		elseif land < halfDiag + Coast.ShoreWidth + 4 then
			seaMode = "near"
		end
	end
	if #riverSegs == 0 and #circles == 0 and #creekSegs == 0 and #pools == 0 and seaMode == "none" then
		return nil
	end

	local segmentDistance_ = segmentDistance
	local lakeDepth = Landscape.Lake.Depth
	return function(h: number, x: number, z: number): (number, number)
		local wd = FAR
		local seaWd = math.huge
		if seaMode == "deep" then
			h = Coast.SeaFloor(x, z, -FAR)
			wd = -FAR
		elseif seaMode == "near" then
			local land = Coast.LandDistance(x, z, Coast.ShoreWidth + 1)
			if land < 0 then
				land = Coast.LandDistance(x, z, 230)
				h = Coast.SeaFloor(x, z, land)
			elseif land < Coast.ShoreWidth then
				local t = land / Coast.ShoreWidth
				t = t * t * (3 - 2 * t)
				h = (Landscape.WaterLevel + 0.4) * (1 - t) + h * t
			end
			wd = land
		end
		if seaMode ~= "none" then
			seaWd = wd
		end
		for _, seg in creekSegs do
			local d = segmentDistance_(x, z, seg[1], seg[2], seg[3], seg[4]) - seg[5]
			if d < wd then
				wd = d
			end
			if d < 0 then
				local t = (d + seg[5]) / seg[5]
				h = math.min(h, -seg[6] * (1 - t * t))
			end
		end
		for _, pool in pools do
			local dx, dz = x - pool.X, z - pool.Z
			local d = math.sqrt(dx * dx + dz * dz)
			if d - pool.Radius < wd then
				wd = d - pool.Radius
			end
			if d < pool.Radius then
				local t = d / pool.Radius
				h = math.min(h, -pool.Depth * (1 - t * t))
			end
		end
		if #riverSegs > 0 then
			local best, bestI = math.huge, riverSegs[1]
			for _, i in riverSegs do
				local a, b = points[i], points[i + 1]
				local d = segmentDistance_(x, z, a.X, a.Z, b.X, b.Z)
				if d < best then
					best, bestI = d, i
				end
			end
			local f = riverFraction(points, bestI, x, z)
			local halfWidth = widthAtFraction(f) / 2
			if best - halfWidth < wd then
				wd = best - halfWidth
			end
			if best < halfWidth then
				local t = best / halfWidth
				h = math.min(h, -(river.Depth + (river.EndDepth - river.Depth) * f) * (1 - t * t))
			end
		end
		if #circles > 0 then
			local ld = math.huge
			for _, c in circles do
				local dx, dz = x - c.X, z - c.Z
				ld = math.min(ld, math.sqrt(dx * dx + dz * dz) - c.Radius)
			end
			if ld < wd then
				wd = ld
			end
			if ld < 0 then
				h = math.min(h, -math.min(lakeDepth, (-ld) / 18 * lakeDepth))
			end
		end
		return h, wd, wd == seaWd
	end
end

--[[
	True if (position) is on a hill, mountain, rock or in the water (within margin studs).
	Spawners use this so things that sit at ground level are never buried in a
	hill or dropped in the river. With rocksOnly, gentle hills don't count (for
	scenery, which can sit on hills).
]]
-- True if (position) is on Devil's Tower, a butte or a mesa (within margin studs).
function Landscape.IsOnRock(position: Vector3, margin: number?): boolean
	for _, r in Landscape.Rocks do
		if flatDistance(position.X, position.Z, r.X, r.Z) < Landscape.ApronOf(r) + (margin or 0) then
			return true
		end
	end
	return false
end

function Landscape.IsOnFeature(position: Vector3, margin: number?, rocksOnly: boolean?): boolean
	local m = margin or 0
	local x, z = position.X, position.Z
	for _, r in Landscape.Rocks do
		if flatDistance(x, z, r.X, r.Z) < (Landscape.ApronOf(r)) + m then
			return true
		end
	end
	if not rocksOnly then
		for _, b in allBumps do
			if flatDistance(x, z, b.X, b.Z) < b.R + m then
				return true
			end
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
	if Relief and fromY then
		-- (callers start just above where they expect the ground; on the coastal
		-- map it can be well above y = 0, and a ray that starts inside the ground misses it)
		top = math.max(top, Landscape.HeightAt(x, z) + 3)
	end
	local hit = Workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, -(top + 50), 0), params)
	return if hit then hit.Position.Y elseif Relief then Landscape.HeightAt(x, z) else 0
end

-- A random spot on flat open ground that passes `accept` (or nil if none is found).
function Landscape.RandomFlatPoint(rng: Random, accept: (Vector3) -> boolean, clearance: number?, tries: number?): Vector3?
	for _ = 1, tries or 400 do
		local p = Landscape.RandomPoint(rng, 80)
		if accept(p) and not Landscape.IsOnFeature(p, clearance or 10) and not Landscape.IsNearGameplay(p, 6) then
			return p
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Wild horse ranges (all in the prairie)
---------------------------------------------------------------------------

-- Common horses roam the whole prairie, Mustangs only north of the river,
-- Quarter Horses along the river and lake banks (either side), and
-- Appaloosas only in the prairie close under the mountains.
function Landscape.IsHorseRange(breed: string, p: Vector3): boolean
	if Landscape.BiomeAt(p.X, p.Z) ~= "Prairie" or Landscape.FactionAt(p.X, p.Z) then
		return false
	end
	if breed == "Common" then
		return true
	end
	if breed == "QuarterHorse" then
		local d = Landscape.WaterDistance(p.X, p.Z)
		return d > 8 and d < Config.Horses.QuarterHorseWaterDistance * S
	end
	if not Landscape.IsFarSideOfRiver(p.X, p.Z) then
		return false
	end
	if breed == "Mustang" then
		return true
	end
	-- Appaloosa: near the mountains
	for _, m in Landscape.Mountains do
		if flatDistance(p.X, p.Z, m.X, m.Z) < m.Radius + Config.Horses.AppaloosaMountainDistance * S then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Where the river crosses the railway and the roads (for bridges)
---------------------------------------------------------------------------

type Crossing = { Position: Vector3, Along: Vector3, Width: number, Span: number, Water: string }
-- The river and (coastal map) the creeks: everything a road or the railway needs a bridge over.
local function waterLines(): { { Name: string, Points: { Vector3 }, Width: number? } }
	local lines = { { Name = Landscape.River.Name, Points = Landscape.River.Points } }
	for _, creek in Landscape.Creeks do
		table.insert(lines, { Name = creek.Name, Points = creek.Points, Width = creek.Width })
	end
	return lines
end
local function crossings(path: { Vector3 }): { Crossing }
	local result = {}
	for _, water in waterLines() do
		local river = water.Points
		for i = 1, #path - 1 do
			local a, b = path[i], path[i + 1]
			for j = 1, #river - 1 do
				local c, d = river[j], river[j + 1]
				local r = b - a
				local s = d - c
				local denom = r.X * s.Z - r.Z * s.X
				if math.abs(denom) > 1e-6 then
					local t = ((c.X - a.X) * s.Z - (c.Z - a.Z) * s.X) / denom
					local u = ((c.X - a.X) * r.Z - (c.Z - a.Z) * r.X) / denom
					if t >= 0 and t <= 1 and u >= 0 and u <= 1 then
						local p = a + r * t
						-- how long a bridge has to be: the river's width here, more if it crosses at a slant
						local flat = (r * Vector3.new(1, 0, 1)).Unit
						local sine = math.abs(flat.X * s.Unit.Z - flat.Z * s.Unit.X)
						local width = water.Width or Landscape.RiverWidthAt(p.X, p.Z)
						table.insert(result, { Position = p, Along = r.Unit, Width = width, Span = width / math.max(sine, 0.35), Water = water.Name })
					end
				end
			end
		end
	end
	return result
end

-- (Position is at the height of the ground under the track bed.)
function Landscape.RiverTrackCrossings(): { Crossing }
	return crossings(Landscape.Railway3D())
end

-- (Position is at the road's height.)
function Landscape.RiverRoadCrossings(): { Crossing }
	local result = {}
	if Relief then
		for _, line in Landscape.RoadLines() do
			for _, c in crossings(line.Points) do
				table.insert(result, c)
			end
		end
		return result
	end
	for _, road in Landscape.Roads do
		for _, c in crossings({ road.A, road.B }) do
			table.insert(result, c)
		end
	end
	return result
end

---------------------------------------------------------------------------
-- Landmarks: named places, shown on signs and in the admin console's Travel tab.
-- Key is the admin travel name (no spaces). Rocks and named hills put you on top.
---------------------------------------------------------------------------

local function keyOf(name: string): string
	return (string.gsub(name, "[^%w]", ""))
end

Landscape.Landmarks = {}
do
	-- region = a whole area (the map screen shows a big faint label instead of a pin)
	local seen = {}
	local function add(name: string, position: Vector3, onTop: boolean?, region: boolean?)
		-- one place per name (the coastal Twin Sisters are both a rock and an island: the rock wins)
		if seen[keyOf(name)] then
			return
		end
		seen[keyOf(name)] = true
		table.insert(Landscape.Landmarks, { Key = keyOf(name), Name = name, Position = position, OnTop = onTop == true, Region = region == true })
	end
	for _, r in Landscape.Rocks do
		if r.Name then
			add(r.Name, Vector3.new(r.X, 0, r.Z), true)
		end
	end
	for _, h in Landscape.Hills do
		if h.Name then
			add(h.Name, Vector3.new(h.X, 0, h.Z), true)
		end
	end
	for _, crossing in crossings(Landscape.Railway) do
		if crossing.Water == Landscape.River.Name then
			add("River Bridge", crossing.Position)
			break
		end
	end
	-- the lake's south-east shore, a little back from the water
	local lake = Landscape.Lake.Circles[1]
	for r = lake.Radius, lake.Radius + 200 * S, 4 do
		local p = Vector3.new(lake.X + r * 0.45, 0, lake.Z + r * 0.89)
		if Landscape.WaterDistance(p.X, p.Z) > 14 then
			add(Landscape.Lake.Name, p)
			break
		end
	end
	if Coast then
		for _, mark in Coast.Landmarks do
			add(mark.Name, mark.Position, mark.OnTop, mark.Region)
		end
		for _, wharf in Landscape.Wharves do
			add(wharf.Name, wharf.Position)
		end
	else
		add("River Mouth", at(-1120, 230))
		add("Mountain Pass", at(240, -1100))
		-- one spot in the middle of each biome
		add("Forest", at(-820, -620), false, true)
		add("Prairie North", at(-260, -380), false, true)
		add("Prairie South", at(-520, 640), false, true)
		add("Sagebrush Flats", at(220, -150), false, true)
		add("Badlands", at(380, 760), false, true)
		add("Painted Desert", at(980, 40), false, true)
		add("Mountains", at(200, -1080), true, true)
	end
	-- the mine plots at the gold diggings (named hills above put you on top)
	for _, plot in Landscape.MinePlots do
		add(if plot.Lone then plot.AreaName else `{plot.AreaName} Mine {plot.Index}`, plot.Position - plot.Facing * 8)
	end
end

return Landscape
