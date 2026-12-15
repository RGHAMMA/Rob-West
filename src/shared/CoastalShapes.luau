--[[
	CoastalShapes: the shape of the coastal map (Workspace attribute MapLayout = Coastal).

	Landscape uses this instead of its own classic shapes when the coastal map is
	picked. Everything is in plain studs, the same numbers tpmap and the place owner's draft 3
	map use (X runs east, Z runs south, the town is at 0, 0). The map is
	5,040 studs wide (X -2,520 to 2,520) and 5,760 north to south
	(Z -2,520 to 3,240): the southern part is sea.

	In short (draft 3):
	  - Sea along the west and south, with a beach. Islands out in the bay.
	  - Granite Mountains along the north, reaching west to about X -1,900. West
	    of that a strip of the Cedar Woods runs out to the north edge.
	  - Cedar Woods (the Warriors) in the north-west, with the Cedar Inlet and the
	    Cedar Marsh along the coast.
	  - Hill country round the Northern Diggings, south of the woods.
	  - The Sweetwater River runs south from Sweetwater Lake (under the
	    mountains) to the estuary swamp and the sea. Settler Valley hugs the
	    south-west coast on its west side.
	  - The wheat sea south of the lake, sagebrush flats down the middle, the
	    Painted Desert in the east and the Red Rock Badlands (the Outlaws) in the
	    south-east.
	  - Creeks: Falls Creek and Snowmelt Run into the lake, Cedar Creek (from
	    Cedar Inlet, the Braves' cove) and Coyote Creek into the river.

	Gameplay positions (camps, mines, depots, camps, trails, wharves) are in
	Config's "Coastal map" section. This file is only the shapes.
]]

local Config = require(script.Parent.Config)

type Helpers = {
	SmoothPath: ({ Vector3 }, number) -> { Vector3 },
	SegmentDistance: (number, number, number, number, number, number) -> number,
	InsidePolygon: ({ Vector3 }, number, number) -> boolean,
	WaterLevel: number,
}

return function(H: Helpers)
	local smoothPath = H.SmoothPath
	local segmentDistance = H.SegmentDistance
	local insidePolygon = H.InsidePolygon
	local WATER_LEVEL = H.WaterLevel

	local C = {}

	local function p(x: number, z: number): Vector3
		return Vector3.new(x, 0, z)
	end

	local function pts(list: { { number } }): { Vector3 }
		local out = {}
		for _, xz in list do
			table.insert(out, p(xz[1], xz[2]))
		end
		return out
	end

	-----------------------------------------------------------------------
	-- Biomes. Each terrain material can only have one colour, so biomes that
	-- share a material share its colour (MapColor is just for the map screen).
	-----------------------------------------------------------------------

	local FOREST_GREEN = Color3.fromRGB(78, 112, 58)
	local PRAIRIE_GREEN = Color3.fromRGB(150, 160, 86)
	local SAND = Color3.fromRGB(222, 196, 140)
	C.Biomes = {
		-- Grass (the one that grows blades) on the prairie and the forest floors;
		-- golden-brown leafy grass under the Wheat Sea. Each terrain material
		-- has one colour, so the woods share the prairie's green on the ground
		-- (the map screen still draws them dark green).
		Forest = { DisplayName = "Cedar Woods", Material = Enum.Material.Grass, Color = PRAIRIE_GREEN, MapColor = FOREST_GREEN },
		Spruce = { DisplayName = "Spruce Point", Material = Enum.Material.Grass, Color = PRAIRIE_GREEN, MapColor = Color3.fromRGB(80, 132, 96) },
		Prairie = { DisplayName = "Sweetwater Prairie", Material = Enum.Material.Grass, Color = PRAIRIE_GREEN },
		WheatSea = { DisplayName = "Wheat Sea", Material = Enum.Material.LeafyGrass, Color = Color3.fromRGB(176, 138, 66), MapColor = Color3.fromRGB(234, 200, 92) },
		Hills = { DisplayName = "Hill Country", Material = Enum.Material.Limestone, Color = Color3.fromRGB(150, 138, 92), MapColor = Color3.fromRGB(178, 166, 108) },
		Swamp = { DisplayName = "Swamp", Material = Enum.Material.Mud, Color = Color3.fromRGB(86, 90, 56), MapColor = Color3.fromRGB(98, 112, 72) },
		Scrub = { DisplayName = "Sagebrush Flats", Material = Enum.Material.Ground, Color = Color3.fromRGB(176, 160, 104) },
		Badlands = { DisplayName = "Red Rock Badlands", Material = Enum.Material.Sandstone, Color = Color3.fromRGB(186, 104, 64) },
		Desert = { DisplayName = "Painted Desert", Material = Enum.Material.Sand, Color = SAND },
		Mountains = { DisplayName = "Granite Mountains", Material = Enum.Material.Slate, Color = Color3.fromRGB(118, 112, 108) },
		Beach = { DisplayName = "Beach", Material = Enum.Material.Sand, Color = SAND, MapColor = Color3.fromRGB(236, 218, 170) },
		-- the sea floor is sand; on the map screen it's drawn as water
		Sea = { DisplayName = "The Sea", Material = Enum.Material.Sand, Color = SAND, MapColor = Color3.fromRGB(54, 112, 170), IsSea = true },
	}
	-- River banks in the swamp country are the same mud as the swamp.
	C.BankColor = C.Biomes.Swamp.Color

	-- Biomes that turn to beach right by the sea (forest, swamp, badlands and
	-- mountains run straight down to the water).
	local BEACHABLE = { Prairie = true, Scrub = true, Desert = true, Hills = true, WheatSea = true, Spruce = true }

	-----------------------------------------------------------------------
	-- The coast
	-----------------------------------------------------------------------

	C.WaterLevel = WATER_LEVEL
	C.SeaDepth = 34 -- deepest the sea gets (below the water's surface)
	C.SeaSlope = 0.15 -- how fast it deepens, studs down per stud out from the shore
	C.ShoreWidth = 36 -- the land slopes down to the water over this far
	C.BeachWidth = 30 -- sand this far up from the water
	local CAP = 400 -- distances to the coast are only worked out this far

	-- West coast: the sea is west of X for each Z ({ Z, X }).
	local WEST = {
		{ -2800, -2700 }, { -1720, -2640 }, { -1440, -2050 }, { -1250, -2080 }, { -1000, -2080 }, { -500, -2120 },
		{ 0, -2080 }, { 200, -2010 }, { 500, -2100 }, { 900, -2150 }, { 1050, -2240 }, { 1300, -2250 },
		{ 1450, -2120 }, { 1600, -2000 }, { 1750, -1700 }, { 1900, -1300 }, { 3500, -1300 },
	}
	-- South coast: the sea is south of Z for each X ({ X, Z }).
	local SOUTH = {
		{ -2800, 1550 }, { -2300, 1600 }, { -2000, 1760 }, { -1700, 1800 }, { -1300, 1900 }, { -900, 1980 },
		{ -700, 2080 }, { -620, 2160 }, { -500, 2050 }, { -350, 1980 }, { -150, 1960 }, { 0, 2010 },
		{ 200, 1960 }, { 500, 1930 }, { 800, 1900 }, { 1100, 1880 }, { 1250, 1880 }, { 1400, 1890 },
		{ 1650, 1930 }, { 2000, 1990 }, { 2300, 1960 }, { 2800, 1980 },
	}
	-- Smuggler's Cove: a round, sheltered bay behind the badlands coast, ringed
	-- by rock outcrops. A narrow channel between two rocky headlands lets the
	-- sea in, and from the land the only way down to the cove's beach is a
	-- slot through the rocks on its north side. Basin = the water; Walls = the
	-- ring the rocks stand on; PassageAngle = where the slot through them is
	-- (radians round the ring, -pi/2 = due north).
	C.Cove = {
		Name = "Smuggler's Cove",
		X = 1320,
		Z = 1680,
		Basin = { RX = 125, RZ = 92 },
		Walls = { RX = 225, RZ = 168 },
		PassageAngle = -math.pi / 2 - 0.25,
		PassageWidth = 18, -- studs of open ground between the rocks
		Channel = { { 1318, 1790 }, { 1322, 1850 }, { 1328, 1910 }, { 1334, 1975 } }, -- out to sea
		ChannelWidth = 54,
	}

	-- Bays cut into the land: ovals that are sea. Cedar Inlet (two overlapping
	-- ovals; the second opens it to the sea), then Smuggler's Cove's basin and
	-- the narrow channel out of it (a chain of thin ovals).
	C.Inlets = {
		{ X = -1880, Z = -1340, RX = 170, RZ = 90 },
		{ X = -2070, Z = -1335, RX = 140, RZ = 68 },
		{ X = C.Cove.X, Z = C.Cove.Z, RX = C.Cove.Basin.RX, RZ = C.Cove.Basin.RZ },
	}
	for _, q in C.Cove.Channel do
		table.insert(C.Inlets, { X = q[1], Z = q[2], RX = C.Cove.ChannelWidth / 2, RZ = 44 })
	end

	local function lerpList(list: { { number } }, q: number): number
		if q <= list[1][1] then
			return list[1][2]
		end
		for i = 2, #list do
			if q <= list[i][1] then
				local a, b = list[i - 1], list[i]
				return a[2] + (b[2] - a[2]) * (q - a[1]) / (b[1] - a[1])
			end
		end
		return list[#list][2]
	end

	-- Lookup tables (every STEP studs) of the smoothed coast with a gentle wiggle.
	local STEP = 8
	local LO, HI = -2800, 3500
	local westX, southZ = {}, {}
	for i = 0, (HI - LO) // STEP do
		local q = LO + i * STEP
		local w = (lerpList(WEST, q - 70) + 2 * lerpList(WEST, q) + lerpList(WEST, q + 70)) / 4
		westX[i] = w + 28 * math.sin(q / 90 + 1.1) + 14 * math.sin(q / 37 + 0.4)
		local s = (lerpList(SOUTH, q - 70) + 2 * lerpList(SOUTH, q) + lerpList(SOUTH, q + 70)) / 4
		southZ[i] = s + 26 * math.sin(q / 105 + 0.3) + 13 * math.sin(q / 43 + 2.0)
	end
	local function fromTable(t: { [number]: number }, q: number): number
		local f = (math.clamp(q, LO, HI - STEP) - LO) / STEP
		local i = math.floor(f)
		return t[i] + (t[i + 1] - t[i]) * (f - i)
	end
	-- X of the west coast at Z, and Z of the south coast at X.
	function C.CoastX(z: number): number
		return fromTable(westX, z)
	end
	function C.CoastZ(x: number): number
		return fromTable(southZ, x)
	end

	local function inInlet(x: number, z: number): boolean
		for _, e in C.Inlets do
			local u, v = (x - e.X) / e.RX, (z - e.Z) / e.RZ
			if u * u + v * v < 1 then
				return true
			end
		end
		return false
	end

	-- True if (x, z) is in the sea off the mainland (islands aren't counted).
	local function inMainSea(x: number, z: number): boolean
		return x < C.CoastX(z) or z > C.CoastZ(x) or inInlet(x, z)
	end
	C.InMainSea = inMainSea

	-- A grid of short coast segments, so the nearest stretch of shore is quick to find.
	local CELL = 100
	local function newIndex()
		return {} :: { [number]: { { number } } }
	end
	local function cellKey(cx: number, cz: number): number
		return (cx + 512) * 1024 + (cz + 512)
	end
	local function addSegment(index, ax: number, az: number, bx: number, bz: number)
		local seg = { ax, az, bx, bz }
		for cx = math.floor(math.min(ax, bx) / CELL), math.floor(math.max(ax, bx) / CELL) do
			for cz = math.floor(math.min(az, bz) / CELL), math.floor(math.max(az, bz) / CELL) do
				local key = cellKey(cx, cz)
				local list = index[key]
				if not list then
					list = {}
					index[key] = list
				end
				table.insert(list, seg)
			end
		end
	end
	-- Distance from (x, z) to the nearest segment in the index, up to cap.
	local function nearestIn(index, x: number, z: number, cap: number): number
		local best = cap
		local cx, cz = math.floor(x / CELL), math.floor(z / CELL)
		local rings = math.ceil(cap / CELL)
		for r = 0, rings do
			if (r - 1) * CELL > best then
				break
			end
			for i = -r, r do
				for j = -r, r do
					if math.max(math.abs(i), math.abs(j)) == r then
						local list = index[cellKey(cx + i, cz + j)]
						if list then
							for _, s in list do
								local d = segmentDistance(x, z, s[1], s[2], s[3], s[4])
								if d < best then
									best = d
								end
							end
						end
					end
				end
			end
		end
		return best
	end

	-- The mainland's shore as segments. Bits of each line that lie out in the
	-- other stretch of sea aren't real shore, so they're left out.
	local mainIndex = newIndex()
	C.CoastLines = {} -- polylines, for the map screen
	do
		local function addLine(points: { Vector3 })
			local run: { Vector3 } = {}
			local function flush()
				if #run > 1 then
					for i = 1, #run - 1 do
						addSegment(mainIndex, run[i].X, run[i].Z, run[i + 1].X, run[i + 1].Z)
					end
					table.insert(C.CoastLines, run)
				end
				run = {}
			end
			for _, q in points do
				if q.Z > C.CoastZ(q.X) + 0.5 or q.X < C.CoastX(q.Z) - 0.5 or inInlet(q.X, q.Z) then
					flush()
				else
					table.insert(run, q)
				end
			end
			flush()
		end
		local west, south = {}, {}
		for z = LO, HI, 16 do
			table.insert(west, p(C.CoastX(z), z))
		end
		for x = LO, HI, 16 do
			table.insert(south, p(x, C.CoastZ(x)))
		end
		addLine(west)
		addLine(south)
		for k, e in C.Inlets do
			local ring = {}
			for i = 0, 96 do
				local a = i / 96 * math.pi * 2
				local q = p(e.X + math.cos(a) * e.RX, e.Z + math.sin(a) * e.RZ)
				-- the part of this oval that's inside another one (or the open sea) isn't shore
				local wet = q.X < C.CoastX(q.Z) or q.Z > C.CoastZ(q.X)
				for j, other in C.Inlets do
					if j ~= k then
						local u, v = (q.X - other.X) / other.RX, (q.Z - other.Z) / other.RZ
						wet = wet or u * u + v * v < 1
					end
				end
				if wet then
					if #ring > 1 then
						for j = 1, #ring - 1 do
							addSegment(mainIndex, ring[j].X, ring[j].Z, ring[j + 1].X, ring[j + 1].Z)
						end
						table.insert(C.CoastLines, ring)
					end
					ring = {}
				else
					table.insert(ring, q)
				end
			end
			if #ring > 1 then
				for j = 1, #ring - 1 do
					addSegment(mainIndex, ring[j].X, ring[j].Z, ring[j + 1].X, ring[j + 1].Z)
				end
				table.insert(C.CoastLines, ring)
			end
		end
	end

	-----------------------------------------------------------------------
	-- Islands (boats only, for now). Each is a wobbly oval; Turtle Island is
	-- a shell with a head, four flippers and a tail.
	-----------------------------------------------------------------------

	type Island = { Name: string, X: number, Z: number, RX: number, RZ: number, Seed: number, Jitter: number, Biome: string, Group: string? }
	local function island(name, x, z, rx, rz, seed, jitter, biome, group): Island
		return { Name = name, X = x, Z = z, RX = rx, RZ = rz, Seed = seed, Jitter = jitter, Biome = biome, Group = group }
	end
	C.Islands = {
		island("Gull Island", -2230, 1700, 150, 90, 1.2, 0.18, "Beach"),
		island("Driftwood Key", -180, 2380, 170, 80, 2.3, 0.2, "Beach"),
		island("Skull Rock", 1740, 2380, 110, 105, 3.1, 0.16, "Mountains"),
		-- Turtle Island: a rounded shell with a head (east), four flippers and a tail
		island("Turtle Island", -1960, 2880, 300, 190, 4.4, 0.05, "Prairie"),
		island("Turtle Island", -1610, 2840, 95, 62, 5.0, 0.08, "Prairie", "Turtle"),
		island("Turtle Island", -1760, 2690, 95, 55, 5.6, 0.1, "Beach", "Turtle"),
		island("Turtle Island", -1760, 3070, 95, 55, 6.2, 0.1, "Beach", "Turtle"),
		island("Turtle Island", -2170, 2700, 85, 50, 6.9, 0.1, "Beach", "Turtle"),
		island("Turtle Island", -2170, 3060, 85, 50, 7.3, 0.1, "Beach", "Turtle"),
		island("Turtle Island", -2280, 2890, 60, 36, 7.9, 0.1, "Beach", "Turtle"),
		island("Lantern Rock", -950, 2700, 90, 70, 8.4, 0.14, "Mountains"),
		island("Smoke Island", 550, 2900, 330, 260, 9.1, 0.12, "Badlands"),
		island("Twin Sisters", 1450, 2700, 80, 70, 10.2, 0.15, "Mountains"),
		island("Twin Sisters", 1620, 2780, 75, 65, 11.5, 0.15, "Mountains"),
	}
	local function wobble(isl: Island, a: number): number
		local s = isl.Seed
		return 1 + isl.Jitter * (0.55 * math.sin(3 * a + s) + 0.3 * math.sin(5 * a + 1.7 * s) + 0.15 * math.sin(7 * a + 0.6 * s))
	end
	for _, isl in C.Islands do
		local ring = {}
		local index = newIndex()
		for i = 0, 72 do
			local a = i / 72 * math.pi * 2
			local f = wobble(isl, a)
			table.insert(ring, p(isl.X + math.cos(a) * isl.RX * f, isl.Z + math.sin(a) * isl.RZ * f))
		end
		for i = 1, #ring - 1 do
			addSegment(index, ring[i].X, ring[i].Z, ring[i + 1].X, ring[i + 1].Z)
		end
		isl.Ring = ring
		isl.Index = index
		local reach = (1 + isl.Jitter) * math.max(isl.RX, isl.RZ)
		isl.Reach = reach
	end
	local function insideIsland(isl, x: number, z: number): boolean
		local u, v = (x - isl.X) / isl.RX, (z - isl.Z) / isl.RZ
		local r = math.sqrt(u * u + v * v)
		return r < wobble(isl, math.atan2(v, u))
	end
	-- The island (x, z) is on, or nil.
	function C.IslandAt(x: number, z: number)
		for _, isl in C.Islands do
			if math.abs(x - isl.X) < isl.Reach and math.abs(z - isl.Z) < isl.Reach and insideIsland(isl, x, z) then
				return isl
			end
		end
		return nil
	end

	-- Wreck Reef: a line of rocks just under the water, with a wreck on it.
	C.Reefs = {
		{ Name = "Wreck Reef", Points = smoothPath(pts({ { 1880, 3060 }, { 2050, 3000 }, { 2250, 3060 }, { 2370, 3160 } }), 6) },
	}
	C.Wreck = { Position = p(2100, 3020), Yaw = -20 }

	--[[
		How far (x, z) is from the sea: positive on land (studs to the nearest
		shore), negative out at sea (studs to the nearest land). Worked out up to
		`cap` studs (default 400); anything further just reads as cap.
	]]
	function C.LandDistance(x: number, z: number, cap: number?): number
		local limit = cap or CAP
		local d = nearestIn(mainIndex, x, z, limit)
		if not inMainSea(x, z) then
			return d
		end
		local best = -d
		for _, isl in C.Islands do
			if math.abs(x - isl.X) < isl.Reach + limit and math.abs(z - isl.Z) < isl.Reach + limit then
				local di = nearestIn(isl.Index, x, z, limit)
				local s = if insideIsland(isl, x, z) then di else -di
				if s > best then
					best = s
				end
			end
		end
		return best
	end

	-- Height of the sea floor at (x, z), out at sea (landDistance < 0).
	function C.SeaFloor(x: number, z: number, landDistance: number): number
		local depth = math.min(C.SeaDepth, 2 + -landDistance * C.SeaSlope)
		for _, reef in C.Reefs do
			local pts_ = reef.Points
			for i = 1, #pts_ - 1 do
				local a, b = pts_[i], pts_[i + 1]
				local d = segmentDistance(x, z, a.X, a.Z, b.X, b.Z)
				if d < 260 then
					depth = math.min(depth, 1.6 + d * 0.09)
				end
			end
		end
		return WATER_LEVEL - depth
	end

	-----------------------------------------------------------------------
	-- Biome regions (traced from draft 3; edges are wavy)
	-----------------------------------------------------------------------

	local function region(list: { { number } })
		local poly = pts(list)
		local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
		for _, q in poly do
			minX, maxX = math.min(minX, q.X), math.max(maxX, q.X)
			minZ, maxZ = math.min(minZ, q.Z), math.max(maxZ, q.Z)
		end
		return { Points = poly, MinX = minX, MaxX = maxX, MinZ = minZ, MaxZ = maxZ }
	end
	local function inRegion(r, x: number, z: number): boolean
		return x > r.MinX and x < r.MaxX and z > r.MinZ and z < r.MaxZ and insidePolygon(r.Points, x, z)
	end

	-- The foot of the mountains: north of this Z (for each X) is mountains ({ X, Z }).
	C.MountainLine = {
		{ -2800, -2800 }, { -1960, -2700 }, { -1930, -2500 }, { -1890, -2200 }, { -1783, -2140 }, { -1430, -2070 },
		{ -1183, -2040 }, { -1060, -1950 }, { -943, -1814 }, { -800, -1760 }, { -500, -1790 }, { -300, -1900 },
		{ 0, -1880 }, { 250, -1880 }, { 500, -1900 }, { 800, -1860 }, { 1000, -1880 }, { 1300, -1780 },
		{ 1600, -1720 }, { 2000, -1650 }, { 2800, -1700 },
	}
	function C.MountainFootZ(x: number): number
		return lerpList(C.MountainLine, x)
	end
	-- Badlands: south of this Z for each X ({ X, Z }).
	local BADLANDS = {
		{ -2800, 9999 }, { -560, 9999 }, { -480, 1850 }, { -300, 1500 }, { -100, 1150 }, { 100, 950 }, { 400, 700 },
		{ 700, 520 }, { 1000, 420 }, { 1500, 280 }, { 2000, 200 }, { 2800, 160 },
	}
	-- Desert: east of this X for each Z ({ Z, X }), north of Z 600 (the
	-- olive line on the owner's Dec 15 markup).
	local DESERT = {
		{ -2800, 1100 }, { -1500, 1100 }, { -1130, 1115 }, { -980, 1105 }, { -840, 1080 }, { -710, 1020 },
		{ -590, 930 }, { -490, 850 }, { -390, 785 }, { -290, 748 }, { -200, 738 }, { -115, 718 }, { -40, 690 },
		{ 40, 666 }, { 250, 663 }, { 320, 680 }, { 390, 712 }, { 470, 815 }, { 560, 935 }, { 3500, 935 },
	}
	-- Sagebrush flats: east of this X for each Z, up to the desert (the maroon
	-- line on the same markup). West of it is prairie.
	local SAGEBRUSH = {
		{ -2800, 1080 }, { -1500, 1080 }, { -1290, 990 }, { -1130, 910 }, { -980, 805 }, { -850, 680 },
		{ -730, 596 }, { -620, 490 }, { -520, 408 }, { -430, 336 }, { -350, 272 }, { -270, 236 }, { -200, 190 },
		{ -130, 143 }, { -60, 102 }, { 0, 82 }, { 120, 50 }, { 220, 14 }, { 310, -24 }, { 440, -60 }, { 560, -80 },
		{ 3500, -80 },
	}
	C.Regions = {
		Forest = region({
			{ -2800, -2800 }, { -1950, -2800 }, { -1900, -2420 }, { -1680, -2440 }, { -1350, -2500 }, { -1102, -2268 },
			{ -943, -1814 }, { -700, -1740 }, { -480, -1550 }, { -560, -1250 }, { -864, -1087 }, { -921, -770 },
			{ -989, -702 }, { -1079, -565 }, { -1239, -428 }, { -1557, -350 }, { -1873, -428 }, { -1964, -611 },
			{ -2010, -814 }, { -2800, -850 },
		}),
		Spruce = region({ { -2600, 950 }, { -2000, 980 }, { -1850, 1150 }, { -1800, 1400 }, { -1950, 1600 }, { -2600, 1600 } }),
		Spruce2 = region({ { -2600, 350 }, { -1950, 380 }, { -1900, 600 }, { -2600, 650 } }),
		Hills = region({
			{ -2060, -720 }, { -1750, -770 }, { -1400, -720 }, { -1100, -580 }, { -1040, -300 }, { -1080, -40 },
			{ -1450, 70 }, { -1850, 60 }, { -2080, -150 },
		}),
		-- the estuary swamp round the river mouth
		Swamp = region({
			{ -950, 1680 }, { -600, 1640 }, { -250, 1720 }, { -150, 1900 }, { -300, 2200 }, { -700, 2300 },
			{ -1000, 2150 }, { -1080, 1880 },
		}),
		-- the Cedar Marsh: north of Cedar Inlet, along the coast to the west edge
		Marsh = region({
			{ -2800, -1650 }, { -2800, -2010 }, { -2300, -1880 }, { -2020, -1700 }, { -1760, -1560 }, { -1640, -1450 },
			{ -1700, -1380 }, { -1960, -1420 }, { -2100, -1450 },
		}),
		WheatSea = region({
			-- across the river below the lake (the river itself is unchanged),
			-- with a strip of prairie between it and the lake shore
			{ -700, -640 }, { -600, -890 }, { -480, -1080 }, { -360, -1130 }, { -220, -1120 }, { -100, -1040 },
			{ 80, -950 }, { 250, -720 }, { 120, -595 }, { 10, -505 }, { -135, -465 }, { -345, -500 }, { -540, -525 },
		}),
	}
	local R = C.Regions

	-- Gentle wobble on the biome edges.
	local function warp(x: number, z: number): (number, number)
		local wx = 45 * math.sin(x / 230 + 1.3) * math.cos(z / 260 - 0.7) + 22 * math.sin((x + z) / 120)
		local wz = 45 * math.cos(x / 250 - 0.4) * math.sin(z / 210 + 2.1) + 22 * math.sin((x - z) / 130)
		return x + wx, z + wz
	end

	-- How far round Smuggler's Cove (x, z) is: under 1 inside its ring of rocks.
	local function coveRing(x: number, z: number): number
		local cove = C.Cove
		local u, v = (x - cove.X) / cove.Walls.RX, (z - cove.Z) / cove.Walls.RZ
		return math.sqrt(u * u + v * v)
	end

	C.CoveRing = coveRing

	-- The biome before the beach is worked in.
	local function inlandBiome(x: number, z: number): string
		local wx, wz = warp(x, z)
		if wz < C.MountainFootZ(wx) then
			return "Mountains"
		elseif inRegion(R.Swamp, wx, wz) or inRegion(R.Marsh, wx, wz) then
			return "Swamp"
		elseif inRegion(R.Forest, wx, wz) then
			return "Forest"
		elseif inRegion(R.Hills, wx, wz) then
			return "Hills"
		elseif inRegion(R.WheatSea, wx, wz) then
			return "WheatSea"
		elseif inRegion(R.Spruce, wx, wz) or inRegion(R.Spruce2, wx, wz) then
			return "Spruce"
		elseif wz > lerpList(BADLANDS, wx) then
			return "Badlands"
		elseif wz < 600 and wx > lerpList(DESERT, wz) then
			return "Desert"
		end
		if wx > lerpList(SAGEBRUSH, wz) then
			return "Scrub"
		end
		return "Prairie"
	end

	-- The biome at (x, z) as if there were no sea or beach (for shaping the land).
	C.InlandBiome = inlandBiome

	-- A key of C.Biomes.
	function C.BiomeAt(x: number, z: number): string
		local land = C.LandDistance(x, z, C.BeachWidth + 1)
		if land < 0 then
			return "Sea"
		end
		local biome
		local isl = if inMainSea(x, z) then C.IslandAt(x, z) else nil
		if isl then
			biome = isl.Biome
			if land < C.BeachWidth and biome ~= "Mountains" and biome ~= "Badlands" then
				return "Beach"
			end
			return biome
		end
		-- the cove's sheltered beach, inside its rocks
		if coveRing(x, z) < 0.8 then
			return "Beach"
		end
		biome = inlandBiome(x, z)
		if land < C.BeachWidth and BEACHABLE[biome] then
			return "Beach"
		end
		return biome
	end

	-----------------------------------------------------------------------
	-- Water: the river, the lake, the creeks and the swamp pools
	-----------------------------------------------------------------------

	C.River = {
		Name = "Sweetwater River",
		Width = 30, -- bank to bank where it leaves the lake...
		EndWidth = 150, -- ...widening to this at the estuary
		Depth = 9,
		EndDepth = 14,
		Points = smoothPath(pts({
			{ 250, -1360 }, { 150, -1150 }, { -50, -1000 }, { -220, -750 }, { -300, -500 }, { -340, -200 }, { -345, 0 },
			{ -380, 250 }, { -430, 500 }, { -520, 750 }, { -590, 1000 }, { -650, 1250 }, { -700, 1500 }, { -680, 1800 },
			{ -625, 2100 }, { -615, 2450 },
		}), 4),
	}

	-- Sweetwater Lake, under the mountains (overlapping circles give a lobed shore).
	C.Lake = {
		Name = "Sweetwater Lake",
		Depth = 18,
		Circles = {
			{ X = 330, Z = -1560, Radius = 200 },
			{ X = 570, Z = -1600, Radius = 200 },
			{ X = 200, Z = -1650, Radius = 140 },
			{ X = 690, Z = -1690, Radius = 120 },
			{ X = 420, Z = -1730, Radius = 130 },
			{ X = 280, Z = -1420, Radius = 90 },
			{ X = 600, Z = -1440, Radius = 90 },
		},
	}

	--[[
		Makes a creek wind about instead of running straight: walks the line
		every 12 studs and swings it from side to side by up to `swing` studs,
		two waves mixed so the bends aren't all the same. The swing fades out
		near both ends, so the source and the mouth stay where they are; over
		`calm` studs before the mouth (default 180) it runs straighter.
	]]
	local function meander(points: { Vector3 }, swing: number, wavelength: number, seed: number, calm: number?): { Vector3 }
		local lengths = { 0 }
		for i = 2, #points do
			lengths[i] = lengths[i - 1] + (points[i] - points[i - 1]).Magnitude
		end
		local total = lengths[#points]
		local count = math.max(2, math.floor(total / 12))
		local out = {}
		local i = 1
		for k = 0, count do
			local s = total * k / count
			while i < #points - 1 and lengths[i + 1] < s do
				i += 1
			end
			local a, b = points[i], points[i + 1]
			local t = math.clamp((s - lengths[i]) / math.max(lengths[i + 1] - lengths[i], 0.001), 0, 1)
			-- sideways, from the line's direction a little either side (smoother than one segment's)
			local back, ahead = points[math.max(1, i - 2)], points[math.min(#points, i + 3)]
			local dir = (ahead - back).Unit
			local side = Vector3.new(-dir.Z, 0, dir.X)
			local fade = math.clamp(math.min(s / 180, (total - s) / (calm or 180)), 0, 1)
			fade = fade * fade * (3 - 2 * fade)
			local phase = s / wavelength * math.pi * 2
			local wave = (math.sin(phase + seed) + 0.35 * math.sin(phase * 2.3 + seed * 1.7)) / 1.35
			table.insert(out, a:Lerp(b, t) + side * swing * fade * wave)
		end
		return out
	end

	-- Creeks: narrow streams, a few studs of water (wade or swim across). Width is
	-- bank to bank; Depth is the bed below the banks (the water's surface is 4 down).
	-- They wind (meander); the mountain ones less, since they run in valleys.
	-- Cedar Creek's lower reach, from the Braves' woods down to the river.
	local cedarLower = meander(
		smoothPath(pts({ { -1554, -1150 }, { -1250, -950 }, { -946, -714 }, { -640, -540 }, { -420, -420 }, { -310, -390 } }), 6),
		48,
		300,
		1.3,
		480 -- straight where the railway, the trail and the Braves' road cross it
	)
	-- Its upper reach: out of Cedar Inlet (the Braves' cove) to where the creek
	-- used to start, so boats can paddle up the creek from the sea. Built on its
	-- own so the lower reach keeps exactly the bends it had.
	local cedarUpper = meander(smoothPath(pts({ { -1790, -1312 }, { -1715, -1252 }, { -1635, -1196 }, { -1554, -1150 } }), 6), 26, 240, 0.6, 120)
	local cedarPoints = table.clone(cedarUpper)
	table.remove(cedarPoints) -- (the same point as the lower reach's first)
	table.move(cedarLower, 1, #cedarLower, #cedarPoints + 1, cedarPoints)

	C.Creeks = {
		{
			Name = "Falls Creek",
			Width = 16,
			Depth = 8,
			Points = meander(smoothPath(pts({ { -150, -2330 }, { -50, -2050 }, { 60, -1880 }, { 140, -1720 } }), 6), 22, 320, 0.4),
		},
		{
			Name = "Snowmelt Run",
			Width = 16,
			Depth = 8,
			Points = meander(smoothPath(pts({ { 1250, -2180 }, { 1050, -2000 }, { 900, -1850 }, { 720, -1690 } }), 6), 22, 320, 2.1),
		},
		{
			Name = "Cedar Creek",
			Width = 20,
			Depth = 9,
			Points = cedarPoints,
		},
		{
			Name = "Coyote Creek",
			Width = 20,
			Depth = 9,
			Points = meander(
				smoothPath(pts({ { 820, 120 }, { 650, 380 }, { 450, 720 }, { 250, 930 }, { -50, 1040 }, { -350, 1060 }, { -560, 1020 }, { -600, 1010 } }), 6),
				50,
				300,
				4.0
			),
		},
	}

	-- Little muddy pools dotted through the swamps (a couple of studs of water).
	C.Pools = {}
	do
		local rng = Random.new(1203)
		local avoid: { { Position: Vector3, Radius: number } } = {}
		for _, area in Config.Mines.Areas do
			table.insert(avoid, { Position = area.Center, Radius = area.Radius + 60 })
		end
		for _, w in Config.Map.Wharves do
			table.insert(avoid, { Position = w.Position, Radius = 140 })
		end
		for _, name in Config.FactionOrder do
			table.insert(avoid, { Position = Config.Factions[name].Center, Radius = 160 })
		end
		for _, swamp in { { R.Swamp, 34 }, { R.Marsh, 30 } } do
			local r, count = swamp[1], swamp[2]
			local made, tries = 0, 0
			while made < count and tries < 2000 do
				tries += 1
				local x, z = rng:NextNumber(r.MinX, r.MaxX), rng:NextNumber(r.MinZ, r.MaxZ)
				local ok = inRegion(r, x, z) and not inMainSea(x, z) and C.LandDistance(x, z, 60) > 40
				for _, a in avoid do
					if ok and (Vector3.new(x, 0, z) - a.Position).Magnitude < a.Radius then
						ok = false
					end
				end
				for _, other in C.Pools do
					if ok and math.abs(other.X - x) < 70 and math.abs(other.Z - z) < 70 then
						ok = false
					end
				end
				if ok then
					made += 1
					table.insert(C.Pools, { X = x, Z = z, Radius = rng:NextNumber(9, 22), Depth = 6.5 })
				end
			end
		end
	end

	-- True on the far side of the river from Settler Valley (its east bank: the
	-- High Prairie). `cross` is the side test against the nearest river stretch.
	C.FarSideSign = -1

	-----------------------------------------------------------------------
	-- Railway and trails
	-----------------------------------------------------------------------

	-- The Nitro Express: in from the north through a pass at X -400, down the
	-- west side of the river, across it, past the station south of town and
	-- out east through the desert.
	C.Railway = smoothPath(pts({
		{ -400, -2760 }, { -400, -2520 }, { -380, -2200 }, { -300, -1850 }, { -171, -1564 }, { -293, -1200 },
		{ -475, -807 }, { -625, -446 }, { -564, -143 }, { -380, 20 }, { -200, 170 }, { 0, 250 }, { 170, 340 },
		{ 400, 500 }, { 800, 575 }, { 1200, 560 }, { 1600, 420 }, { 2000, 200 }, { 2350, -60 }, { 2760, -190 },
	}), 6)

	-- Paths the Warriors have cut through the Cedar Woods, out from their camp.
	local camp = Config.Factions.Warriors.Center
	local cx, cz = camp.X, camp.Z
	C.ForestTrails = {
		-- east, out to the prairie
		smoothPath(pts({ { cx, cz }, { -1300, -1300 }, { -1150, -1250 }, { -1000, -1150 }, { -880, -1060 } }), 6),
		-- south, down to the hill country
		smoothPath(pts({ { cx, cz }, { -1500, -1200 }, { -1560, -1050 }, { -1590, -900 }, { -1620, -760 }, { -1610, -560 } }), 6),
		-- north, up towards the mountains
		smoothPath(pts({ { cx, cz }, { -1420, -1550 }, { -1350, -1750 }, { -1260, -1950 } }), 6),
		-- west, down to the canoe landing on Cedar Inlet
		smoothPath(pts({ { cx, cz }, { -1550, -1345 }, { -1650, -1340 } }), 6),
	}

	-----------------------------------------------------------------------
	-- High ground
	-----------------------------------------------------------------------

	local function hill(x: number, z: number, radius: number, height: number, name: string?)
		return { X = x, Z = z, Radius = radius, Height = height, Name = name }
	end
	C.Hills = {
		-- High Prairie
		hill(150, -560, 130, 20, "Buffalo Hills"),
		hill(-20, -760, 100, 15),
		hill(-700, -1100, 110, 18),
		-- Cedar Woods
		hill(-1100, -1550, 140, 24),
		hill(-1700, -1900, 120, 22),
		hill(-1250, -800, 120, 20),
		-- Golden Prairie and Settler Valley
		hill(-1200, 240, 120, 18),
		hill(-1400, 1300, 120, 16),
		hill(-900, 600, 100, 14),
		-- Sagebrush
		hill(-300, 1300, 110, 14),
		hill(500, -150, 100, 14),
		-- Badlands
		hill(400, 1250, 120, 18),
		hill(1100, 1300, 130, 20),
		hill(2150, 700, 110, 18),
		-- Painted Desert dunes
		hill(1450, -300, 130, 16, "Sand Hills"),
		hill(2250, -280, 110, 14),
		hill(1150, -1200, 110, 15),
		hill(2300, -1000, 110, 14),
		-- Smoke Island: a steep old volcano (the crater is cut in by MapBuilder)
		hill(550, 2900, 330, 40),
		hill(550, 2900, 170, 96),
		-- Turtle Island's shell and Lantern Rock
		hill(-1960, 2880, 220, 26),
		hill(-950, 2700, 70, 18),
	}

	-- Hill country: lots of rolling hills round the Northern Diggings.
	do
		local rng = Random.new(404)
		local digs = Config.Mines.Areas[1]
		local made, tries = 0, 0
		while made < 46 and tries < 3000 do
			tries += 1
			local x, z = rng:NextNumber(R.Hills.MinX, R.Hills.MaxX), rng:NextNumber(R.Hills.MinZ, R.Hills.MaxZ)
			local far = (Vector3.new(x, 0, z) - digs.Center).Magnitude > digs.Radius * 1.35
			if inRegion(R.Hills, x, z) and far then
				made += 1
				-- (half as tall again as they first were, so the diggings feel tucked away)
				table.insert(C.Hills, hill(x, z, rng:NextNumber(80, 150), rng:NextNumber(18, 44) * 1.5))
			end
		end
	end

	-- The Granite Mountains: peaks filling the north, highest at the back.
	C.Mountains = {}
	do
		local rng = Random.new(91)
		for x = -1900, 2600, 160 do
			local foot = C.MountainFootZ(x)
			for z = -2620, foot - 120, 170 do
				local depth = foot - z
				table.insert(C.Mountains, {
					X = x + rng:NextNumber(-45, 45),
					Z = z + rng:NextNumber(-45, 45),
					Radius = rng:NextNumber(230, 320),
					Height = 85 + math.min(1, depth / 450) * 80 + rng:NextNumber(-15, 15),
				})
			end
		end
	end

	-- Rolling hills along the east edge (north of that is mountains, south is sea),
	-- and a rocky rise along the badlands coast.
	C.EdgeHills = {}
	do
		local rng = Random.new(77)
		for z = -1650, 1800, 260 do
			table.insert(C.EdgeHills, {
				X = 2540 - rng:NextNumber(-10, 50),
				Z = z + rng:NextNumber(-50, 50),
				Radius = rng:NextNumber(200, 300),
				Height = rng:NextNumber(35, 70),
			})
		end
		for x = -120, 2560, 120 do
			-- (not round Smuggler's Cove: its own rocks are there)
			if math.abs(x - C.Cove.X) < C.Cove.Walls.RX + 120 then
				continue
			end
			table.insert(C.EdgeHills, {
				X = x + rng:NextNumber(-25, 25),
				Z = C.CoastZ(x) - rng:NextNumber(70, 110),
				Radius = rng:NextNumber(80, 115),
				Height = rng:NextNumber(14, 26),
				Material = Enum.Material.Sandstone,
			})
		end
	end

	-- Devil's Tower, buttes, mesas and the sea stacks.
	local function rock(kind: string, x: number, z: number, radius: number, height: number, name: string?)
		return { Kind = kind, X = x, Z = z, Radius = radius, Height = height, Name = name }
	end
	C.Rocks = {
		rock("Tower", 900, -650, 56, 150, "Devil's Tower"),
		rock("Butte", -900, -1246, 37, 62, "Lookout Butte"),
		rock("Mesa", 1950, -260, 94, 45, "Table Mesa"),
		rock("Butte", 700, 1000, 30, 60, "Sentinel Rock"),
		rock("Mesa", 1990, 1770, 110, 52, "Broken Mesa"),
		rock("Butte", 1080, 930, 37, 77, "Twin Buttes"),
		rock("Butte", 1145, 990, 32, 65),
		rock("Butte", 2250, 1450, 40, 57, "Red Spires"),
		rock("Butte", 1400, 1480, 30, 50),
		rock("Mesa", 2300, 650, 100, 48),
		-- out at sea: they rise from the sea floor
		rock("Tower", 1740, 2380, 46, 70, "Skull Rock"),
		rock("Butte", 1450, 2700, 34, 80, "Twin Sisters"),
		rock("Butte", 1620, 2780, 32, 70),
	}

	-- Smuggler's Cove: a wall of red rock outcrops round the cove, two rocky
	-- headlands along the channel out to sea with a few sea stacks off its
	-- mouth, and the slot through the rocks on the land side (PassageAngle).
	do
		local cove = C.Cove
		local W = cove.Walls
		local rng = Random.new(1760)
		local centre = p(cove.X, cove.Z)
		local slotDir = Vector3.new(math.cos(cove.PassageAngle) * W.RX, 0, math.sin(cove.PassageAngle) * W.RZ).Unit
		-- the channel as a line, from the basin out past the coast
		local channel = {}
		for _, q in cove.Channel do
			table.insert(channel, p(q[1], q[2]))
		end
		local function channelDistance(x: number, z: number): number
			local best = math.huge
			for i = 1, #channel - 1 do
				best = math.min(best, segmentDistance(x, z, channel[i].X, channel[i].Z, channel[i + 1].X, channel[i + 1].Z))
			end
			return best
		end
		-- how far (x, z) is to the side of the slot's line (out from the middle of the cove)
		local function slotDistance(x: number, z: number): number
			local d = Vector3.new(x - cove.X, 0, z - cove.Z)
			if d:Dot(slotDir) < 0 then
				return math.huge
			end
			return (d - slotDir * d:Dot(slotDir)).Magnitude
		end
		-- a butte's body reaches about 1.1 times its radius
		local function add(x: number, z: number, radius: number, height: number)
			if slotDistance(x, z) < cove.PassageWidth / 2 + radius * 1.1 then
				return
			end
			if channelDistance(x, z) < cove.ChannelWidth / 2 + radius * 1.1 then
				return
			end
			table.insert(C.Rocks, rock("Butte", x, z, radius, height))
		end
		-- round the ring, a rock every 38 studs or so (they overlap into a wall)
		local arc = 0
		local last = nil
		for i = 0, 720 do
			local a = i / 720 * math.pi * 2
			local q = p(cove.X + math.cos(a) * W.RX, cove.Z + math.sin(a) * W.RZ)
			if last then
				arc += (q - last).Magnitude
			end
			last = q
			if arc >= 38 then
				arc = 0
				local jitter = rng:NextNumber(-8, 8)
				local out = (q - centre).Unit
				add(q.X + out.X * jitter, q.Z + out.Z * jitter, rng:NextNumber(24, 31), rng:NextNumber(42, 72))
			end
		end
		-- a second row outside the ring either side of the slot, so it's a
		-- narrow walk between the rocks and not just a gap
		local side = Vector3.new(-slotDir.Z, 0, slotDir.X)
		local gate = centre + Vector3.new(math.cos(cove.PassageAngle) * W.RX, 0, math.sin(cove.PassageAngle) * W.RZ)
		for _, along in { -40, 0, 45, 85 } do
			for _, s in { -1, 1 } do
				local r = rng:NextNumber(24, 29)
				local q = gate + slotDir * along + side * s * (cove.PassageWidth / 2 + r * 1.1 + 1)
				add(q.X, q.Z, r, rng:NextNumber(46, 66))
			end
		end
		-- the headlands along the channel, out into the sea, and sea stacks off its mouth
		for i = 1, #channel - 1 do
			local a, b = channel[i], channel[i + 1]
			local dir = (b - a).Unit
			local n = Vector3.new(-dir.Z, 0, dir.X)
			for _, t in { 0, 0.5 } do
				for _, s in { -1, 1 } do
					local r = rng:NextNumber(22, 28)
					local q = a:Lerp(b, t) + n * s * (cove.ChannelWidth / 2 + r * 1.1 + 2)
					add(q.X, q.Z, r, rng:NextNumber(36, 58))
				end
			end
		end
		local mouth = channel[#channel]
		for _, off in { { -95, 20, 20, 34 }, { 90, 35, 16, 26 }, { -60, 75, 12, 20 }, { 130, 70, 14, 24 } } do
			add(mouth.X + off[1], mouth.Z + off[2], off[3], off[4])
		end
	end

	-----------------------------------------------------------------------
	-- Lie of the land (Shared/Relief works it out from these numbers).
	-- The land climbs gently from the sea up to the mountains; every river,
	-- creek, lake and the sea cut their valleys back down to the water's edge
	-- (the water is all at one level), and each biome has its own shape on
	-- top. All heights are studs above the river banks. Gameplay spots, roads
	-- and the railway sit on level ground at whatever height the land is there.
	-----------------------------------------------------------------------
	C.Relief = {
		-- How high each biome's land sits, before the valleys are cut in. The
		-- edges between biomes are blended over Blend studs.
		Table = {
			Swamp = 1, Beach = 3, Prairie = 12, WheatSea = 18, Scrub = 16, Desert = 24,
			Forest = 30, Spruce = 26, Hills = 24, Mountains = 42, Badlands = 0, Sea = 0,
		},
		HighPrairie = 32, -- the prairie east of the river: a bench above the Sweetwater Bluffs
		HighPrairieMaxZ = -450, -- only north of here (south of it, round town, it's ordinary prairie)
		Blend = 96,
		-- The Red Rock Plateau: the badlands stand this much higher, behind a cliff edge
		Plateau = { Height = 52, Blend = 40 },
		-- The whole land tilts up from the south coast to the mountains, and a little to the east
		Tilt = { North = 22, FromZ = 1500, ToZ = -1800, East = 8, EastX = 2500 },
		-- The valleys. Start = flat ground this far from the water's edge before
		-- the land starts to rise; Width = how far it takes to get all the way up.
		River = { Terrace = { Start = 30, Width = 50, Share = 0.35 }, Bluff = { Start = 150, Width = 90 } },
		Creek = { Start = 8, Width = 140 },
		Canyon = { Start = 6, Width = 26 }, -- creeks through the plateau cut canyons
		Sea = { Start = 10, Width = 280 },
		Cliff = { Start = 10, Width = 36 }, -- where the woods, the mountains and the badlands meet the sea
		CliffBiomes = { Forest = true, Mountains = true, Badlands = true },
		-- The Trading Post sits on low ground where the trails meet
		TownBasin = { Start = 180, Width = 260 },
		-- Smuggler's Cove's beach stays down at the water, inside its ring of rocks
		CoveBeach = { Inner = 0.8, Outer = 1.25 },
		-- Shapes on top of each biome. Size = how big the shapes are (studs);
		-- Height = how tall (or deep).
		Swells = { Biome = "WheatSea", Height = 10, Size = 740 }, -- long gentle waves in the wheat
		Rolls = { Biome = "Prairie", Height = 7, Size = 530 },
		Washes = { Biome = "Scrub", Depth = 9, Size = 580, Width = 0.12, Bumps = 3, BumpSize = 320 }, -- dry gullies
		Dunes = { Biome = "Desert", Height = 22, Spacing = 240, Angle = 0.6, Wander = 1.6, WanderSize = 740, Patchy = 470 },
		Gulches = { Share = 0.85, Size = 470, Width = 0.16, SmallSize = 265, SmallWidth = 0.1 }, -- cut into the plateau
		Ridges = { Height = 14, Size = 420, Ravine = 10, RavineSize = 370, RavineWidth = 0.12 }, -- the woods
		Foothills = { Height = 18, Size = 265, Reach = 160 },
		Seed = 7.3,
		-- The railway and the roads follow the land, smoothed over Smooth studs
		-- either way and never steeper than Grade (studs up per stud along):
		-- cuttings through the rises, embankments over the dips.
		Railway = { Smooth = 300, Grade = 0.025 },
		Roads = { Smooth = 110, Grade = 0.08 },
	}

	-- Rope bridges over the gulches on the Red Rock Plateau (MapBuilder).
	-- Each runs from A to B across a narrow, deep gulch, found by scanning the
	-- built heights for spots where the plateau top is 24-85 studs apart with a
	-- drop of 14+ studs between (and no water, road or camp at either end).
	C.RopeBridges = {
		Sag = 0.06, -- how far the middle hangs, as a share of the span
		Width = 4.5, -- studs between the ropes (the planks' length)
		RailHeight = 3, -- studs from the planks up to the hand ropes
		Spans = {
			{ A = p(1112, 1192), B = p(1129, 1151) },
			{ A = p(2424, 1400), B = p(2458, 1366) },
			{ A = p(2216, 728), B = p(2248, 728) },
			{ A = p(776, 1832), B = p(816, 1832) },
			{ A = p(184, 1000), B = p(232, 1000) }, -- by Coyote Canyon
			{ A = p(744, 1320), B = p(707, 1283) },
			{ A = p(968, 808), B = p(931, 845) },
			{ A = p(1960, 1240), B = p(1997, 1277) },
		},
	}

	-- Smoke Island's crater (MapBuilder digs it out of the volcano's top).
	C.Crater = { X = 550, Z = 2900, Radius = 52, Floor = 64 }
	-- The lighthouse on Lantern Rock.
	C.Lighthouse = p(-950, 2700)

	-----------------------------------------------------------------------
	-- Names: a biome's name depends on where you are
	-----------------------------------------------------------------------

	function C.PlaceName(biome: string, x: number, z: number, farSide: boolean): string?
		if biome == "Swamp" then
			return if z > 0 then "Estuary Swamp" else "Cedar Marsh"
		elseif biome == "Prairie" then
			return if farSide then "High Prairie" else "Golden Prairie"
		elseif biome == "Sea" then
			if x < -1500 and z < 1500 then
				return "Western Sea"
			elseif z > 2500 and math.abs(x) < 900 then
				return "The Deep"
			end
			return "South Bay"
		elseif biome == "Beach" then
			local isl = C.IslandAt(x, z)
			return if isl then isl.Name else "Beach"
		end
		local isl = C.IslandAt(x, z)
		return if isl then isl.Name else nil
	end

	-- Named spots for the admin Travel tab and the map screen (regions get a big label).
	C.Landmarks = {
		{ Name = "Cedar Woods", Position = p(-1700, -2050), Region = true },
		{ Name = "High Prairie", Position = p(150, -1150), Region = true },
		{ Name = "Golden Prairie", Position = p(-1150, 1080), Region = true },
		{ Name = "Sagebrush Flats", Position = p(500, 480), Region = true },
		{ Name = "Badlands", Position = p(1550, 1350), Region = true },
		{ Name = "Painted Desert", Position = p(1800, -450), Region = true },
		{ Name = "Mountains", Position = p(300, -2280), Region = true, OnTop = true },
		{ Name = "Hill Country", Position = p(-1800, -150), Region = true },
		{ Name = "Wheat Sea", Position = p(-420, -760), Region = true },
		{ Name = "Estuary Swamp", Position = p(-500, 1950), Region = true },
		{ Name = "Cedar Marsh", Position = p(-2150, -1750), Region = true },
		{ Name = "Spruce Point", Position = p(-2050, 1250), Region = true },
		{ Name = "Mountain Pass", Position = p(-330, -2350) },
		-- the lie of the land (C.Relief)
		{ Name = "Sweetwater Bluffs", Position = p(-90, -620) },
		{ Name = "Coyote Canyon", Position = p(345, 891) },
		{ Name = "Red Rock Plateau", Position = p(1250, 760) },
		{ Name = "Estuary", Position = p(-560, 2080) },
		{ Name = "Gull Island", Position = p(-2230, 1700), Island = true },
		{ Name = "Driftwood Key", Position = p(-180, 2380), Island = true },
		{ Name = "Turtle Island", Position = p(-1960, 2880), Island = true },
		{ Name = "Lantern Rock", Position = p(-930, 2730), Island = true },
		{ Name = "Smoke Island", Position = p(330, 3020), Island = true },
		{ Name = "Twin Sisters", Position = p(1530, 2760), Island = true },
		{ Name = "Wreck Reef", Position = p(2100, 3020), Island = true },
	}

	return C
end
