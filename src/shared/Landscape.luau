--[[
	Landscape: the shape of the land. Biomes, faction areas, mountains, hills,
	buttes, the river, the railway and the roads all live here, so the map
	builder, the spawners and the admin console agree on where everything is.

	Used by both the server (MapBuilder builds the terrain from this; spawners
	keep things off hills and out of the water) and the client (the area label
	shows which biome you're in).

	Layout (north is up, -Z), traced from Roy's sketch:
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
Landscape.BankMaterial = Enum.Material.Mud
Landscape.BankColor = Color3.fromRGB(112, 92, 66)

-- Each spot takes the biome of the nearest seed (with wavy edges). Traced from Roy's sketch.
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

local function warp(x: number, z: number): (number, number)
	local u, v = x / S, z / S
	local wx = 70 * math.sin(u / 170 + 1.3) * math.cos(v / 210 - 0.7) + 35 * math.sin((u + v) / 95)
	local wz = 70 * math.cos(u / 190 - 0.4) * math.sin(v / 160 + 2.1) + 35 * math.sin((u - v) / 105)
	return x + wx * S, z + wz * S
end

-- A key of Landscape.Biomes.
function Landscape.BiomeAt(x: number, z: number): string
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
	local biome = Landscape.Biomes[Landscape.BiomeAt(position.X, position.Z)]
	return if biome then biome.DisplayName else "No-Man's-Land"
end

---------------------------------------------------------------------------
-- Water
---------------------------------------------------------------------------

Landscape.WaterLevel = -4 -- top of the water (the banks are at 0)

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

-- Negative when (x, z) is in the water; otherwise how far it is from the water's edge.
function Landscape.WaterDistance(x: number, z: number): number
	local d, width = Landscape.RiverInfo(x, z)
	return math.min(d - width / 2, Landscape.LakeDistance(x, z))
end

--[[
	True on the river's north (forest) side. The river runs south-west, so in
	its upper reaches this is the west bank. Settlers live on the south side;
	Mustangs, Appaloosas and buffalo only on the north side.
]]
function Landscape.IsNorthOfRiver(x: number, z: number): boolean
	local points = Landscape.River.Points
	local _, i = polylineDistance(points, x, z)
	local a, b = points[i], points[i + 1]
	local dx, dz = b.X - a.X, b.Z - a.Z
	local px, pz = x - a.X, z - a.Z
	return dx * pz - dz * px > 0
end

---------------------------------------------------------------------------
-- Railway and roads
---------------------------------------------------------------------------

-- The Nitro Express route, from the north edge to the east edge (both ends off the map).
Landscape.Railway = smoothPath({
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

-- Position and direction of travel at `distance` studs along the railway.
function Landscape.RailwayAt(distance: number): (Vector3, Vector3)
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

-- Roads: dirt roads from town to each faction's camp, and the wagon trails off each side of the map.
-- The faction roads leave from whichever end of the town's main street faces the camp.
Landscape.Roads = {}
for _, name in Config.FactionOrder do
	local camp = Config.Factions[name].Center
	table.insert(Landscape.Roads, { Name = "Road", A = Town.GateToward(camp), B = camp, Width = 14 })
end
for _, route in Config.Wagons.Routes do
	table.insert(Landscape.Roads, { Name = "WagonTrail", A = route.Start, B = route.End, Width = 12 })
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
		local a, b = route.Start, route.End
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
			if not (f.SouthOfRiverOnly and (Landscape.IsNorthOfRiver(x, z) or Landscape.WaterDistance(x, z) < 0)) then
				return name
			end
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Gameplay spots that must stay flat and clear
---------------------------------------------------------------------------

type Spot = { X: number, Z: number, Radius: number, Scale: number }
type Lane = { A: Vector3, B: Vector3, HalfWidth: number, Scale: number? }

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
		table.insert(l, { A = road.A, B = road.B, HalfWidth = road.Width / 2 + 10 })
	end
	addSpot(s, (Landscape.RailwayAt(Landscape.StationDistance)), 60)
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
			})
		end
	end
	for _, lane in Config.Events.StampedeLanes do
		table.insert(l, { A = lane[1], B = lane[2], HalfWidth = 22 })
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

-- True if (position) is on or near a gameplay spot, road, the railway or a stampede lane.
function Landscape.IsNearGameplay(position: Vector3, margin: number?): boolean
	return Landscape.GameplayClearance(position.X, position.Z) < (margin or 0)
end

---------------------------------------------------------------------------
-- Forest trails: paths the Warriors have cut through the pine forest, out
-- from their camp. MapBuilder keeps trees off them and bares the ground.
---------------------------------------------------------------------------

Landscape.TrailWidth = 10
Landscape.ForestTrails = {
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
Landscape.Hills = {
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
do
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
do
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

Landscape.Rocks = {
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
			table.insert(list, { X = b.X, Z = b.Z, R = b.Radius, H = b.Height })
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
	if h > 0 then
		h *= Landscape.FlatMask(Landscape.GameplayClearance(x, z))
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
	local hit = Workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, -(top + 50), 0), params)
	return if hit then hit.Position.Y else 0
end

-- A random spot on flat open ground that passes `accept` (or nil if none is found).
function Landscape.RandomFlatPoint(rng: Random, accept: (Vector3) -> boolean, clearance: number?, tries: number?): Vector3?
	local half = Config.Map.GroundSize / 2 - 80
	for _ = 1, tries or 400 do
		local p = Vector3.new(rng:NextNumber(-half, half), 0, rng:NextNumber(-half, half))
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
	if not Landscape.IsNorthOfRiver(p.X, p.Z) then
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

type Crossing = { Position: Vector3, Along: Vector3, Width: number, Span: number }
local function crossings(path: { Vector3 }): { Crossing }
	local result = {}
	local river = Landscape.River.Points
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
					local sine = math.abs(r.Unit.X * s.Unit.Z - r.Unit.Z * s.Unit.X)
					local width = Landscape.RiverWidthAt(p.X, p.Z)
					table.insert(result, { Position = p, Along = r.Unit, Width = width, Span = width / math.max(sine, 0.35) })
				end
			end
		end
	end
	return result
end

function Landscape.RiverTrackCrossings(): { Crossing }
	return crossings(Landscape.Railway)
end

function Landscape.RiverRoadCrossings(): { Crossing }
	local result = {}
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
	local function add(name: string, position: Vector3, onTop: boolean?)
		table.insert(Landscape.Landmarks, { Key = keyOf(name), Name = name, Position = position, OnTop = onTop == true })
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
	local crossing = Landscape.RiverTrackCrossings()[1]
	if crossing then
		add("River Bridge", crossing.Position)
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
	add("River Mouth", at(-1120, 230))
	add("Mountain Pass", at(240, -1100))
	-- one spot in the middle of each biome
	add("Forest", at(-820, -620))
	add("Prairie North", at(-260, -380))
	add("Prairie South", at(-520, 640))
	add("Sagebrush Flats", at(220, -150))
	add("Badlands", at(380, 760))
	add("Painted Desert", at(980, 40))
	add("Mountains", at(200, -1080), true)
	-- the mine plots at the gold diggings (named hills above put you on top)
	for _, plot in Landscape.MinePlots do
		add(if plot.Lone then plot.AreaName else `{plot.AreaName} Mine {plot.Index}`, plot.Position - plot.Facing * 8)
	end
end

return Landscape
