--[[
	HorizonBuilder: the backdrop past the map's edges (coastal map only, numbers
	in Config.Map.Horizon), so the world doesn't just stop at the edge walls.

	  - Endless sea wherever the edge is under water (the west and south coasts,
	    and the south-east corner).
	  - A forest past the northern mountains and on past the north-west woods.
	  - Desert past the east edge (red next to the badlands).
	  - Where two of those meet, the seam is hidden: forest ends in a rocky
	    headland into the sea, desert in dunes and a sandy beach, forest and
	    desert are split by a mountain ridge, desert and badlands by mesas.
	  - Where the map's own hills and mountains are cut off by the edge, a
	    rounded slope carries them down to the backdrop.

	It's all built to be cheap: big flat parts for the ground and sea, simple
	rounded shapes for tree crowns, dunes and hills, no collision, touch,
	raycasts or shadows. Nobody can reach it, so none of it needs detail. It is
	one Model that streams to every player as soon as they join (Persistent),
	because most of it is further from the map than the streaming radius and
	would otherwise never show.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)

local HorizonBuilder = {}

export type Box = { MinX: number, MaxX: number, MinZ: number, MaxZ: number }
type Run = { From: number, To: number, Kind: string }
type Side = {
	Name: string,
	Out: Vector3, -- outward, away from the map
	Lo: number,
	Hi: number,
	Point: (number) -> Vector3, -- the point on the terrain's edge at `s` along this side
	Runs: { Run },
}
type Footprint = { X: number, Z: number, RX: number, RZ: number }

local MAX_PART = 2000 -- parts can't be bigger than 2,048 studs
local SAMPLE = 40 -- studs between checks along each edge
local MIN_RUN = 160 -- shorter stretches of sea or land than this join their neighbours
local LAND_TOP = -0.1 -- just under the terrain's flat ground (Y = 0)
local SEA_TOP = Landscape.WaterLevel - 0.1
local OVERLAP = 8 -- land reaches this far in under the terrain so no gap shows

local function isLand(kind: string): boolean
	return kind ~= "Sea"
end

local function isDesert(kind: string): boolean
	return kind == "Desert" or kind == "Badlands"
end

-- Every piece: anchored, nothing collides with, touches or raycasts into it, no shadows.
local function piece(className: string, props: { [string]: any }): BasePart
	props.CanCollide = false
	props.CanTouch = false
	props.CanQuery = false
	props.CastShadow = false
	return Parts.Make(className, props)
end

local function lookProps(look: { [string]: any }, props: { [string]: any }): { [string]: any }
	props.Color = look.Color
	props.Material = look.Material
	if look.Reflectance then
		props.Reflectance = look.Reflectance
	end
	return props
end

-- A rounded lump: an ellipsoid `size` big (half of it may be underground).
local function ellipsoid(parent: Instance, name: string, cf: CFrame, size: Vector3, look: { [string]: any }): BasePart
	size = Vector3.new(math.min(size.X, MAX_PART), math.min(size.Y, MAX_PART), math.min(size.Z, MAX_PART))
	local part = piece("Part", lookProps(look, { Name = name, Size = size, CFrame = cf, Parent = parent }))
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere -- stretches to the part's size
	mesh.Parent = part
	return part
end

-- A flat slab covering a box, cut into pieces no bigger than parts allow.
local function slab(parent: Instance, name: string, box: Box, top: number, look: { [string]: any })
	local width, depth = box.MaxX - box.MinX, box.MaxZ - box.MinZ
	if width <= 0 or depth <= 0 then
		return
	end
	local nx, nz = math.ceil(width / MAX_PART), math.ceil(depth / MAX_PART)
	local w, d = width / nx, depth / nz
	for i = 0, nx - 1 do
		for k = 0, nz - 1 do
			piece("Part", lookProps(look, {
				Name = name,
				Size = Vector3.new(w, 2, d),
				CFrame = CFrame.new(box.MinX + (i + 0.5) * w, top - 1, box.MinZ + (k + 0.5) * d),
				Parent = parent,
			}))
		end
	end
end

function HorizonBuilder.Build(parent: Instance, terrain: Box): Model?
	local H = Config.Map.Horizon
	if not H then
		return nil -- the classic map has no backdrop
	end
	local rng = Random.new(2718)
	local looks = H.Looks
	local reach = H.Reach
	local bounds = Config.Map.Bounds
	local T = terrain
	local outer: Box = { MinX = T.MinX - reach, MaxX = T.MaxX + reach, MinZ = T.MinZ - reach, MaxZ = T.MaxZ + reach }

	local model = Instance.new("Model")
	model.Name = "Horizon"
	model:SetAttribute("Version", H.Version)
	pcall(function()
		model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	end)
	local function sub(name: string): Folder
		local f = Instance.new("Folder")
		f.Name = name
		f.Parent = model
		return f
	end
	local groundFolder, slopeFolder, forestFolder, desertFolder, seamFolder =
		sub("Ground"), sub("EdgeSlopes"), sub("Forest"), sub("Desert"), sub("Seams")

	---------------------------------------------------------------------
	-- What lies past each edge: walk along it and split it into runs of
	-- sea and land.
	---------------------------------------------------------------------
	local sides: { [string]: Side } = {
		North = { Name = "North", Out = Vector3.new(0, 0, -1), Lo = T.MinX, Hi = T.MaxX, Point = function(s)
			return Vector3.new(s, 0, T.MinZ)
		end, Runs = {} },
		South = { Name = "South", Out = Vector3.new(0, 0, 1), Lo = T.MinX, Hi = T.MaxX, Point = function(s)
			return Vector3.new(s, 0, T.MaxZ)
		end, Runs = {} },
		West = { Name = "West", Out = Vector3.new(-1, 0, 0), Lo = T.MinZ, Hi = T.MaxZ, Point = function(s)
			return Vector3.new(T.MinX, 0, s)
		end, Runs = {} },
		East = { Name = "East", Out = Vector3.new(1, 0, 0), Lo = T.MinZ, Hi = T.MaxZ, Point = function(s)
			return Vector3.new(T.MaxX, 0, s)
		end, Runs = {} },
	}
	local function classify(side: Side, s: number): string
		local p = side.Point(s) - side.Out * 2
		if Landscape.HeightAt(p.X, p.Z) < Landscape.WaterLevel + 0.5 then
			return "Sea"
		end
		local kind = H.Sides[side.Name] or "Desert"
		if kind == "Desert" and Landscape.BiomeAt(p.X, p.Z) == "Badlands" then
			return "Badlands"
		end
		return kind
	end
	for _, side in sides do
		local runs: { Run } = {}
		local s = side.Lo
		while s < side.Hi do
			local e = math.min(s + SAMPLE, side.Hi)
			local kind = classify(side, (s + e) / 2)
			local last = runs[#runs]
			if last and last.Kind == kind then
				last.To = e
			else
				table.insert(runs, { From = s, To = e, Kind = kind })
			end
			s = e
		end
		-- short stretches join their neighbours (no slivers of sea or land)
		local merged: { Run } = {}
		for _, run in runs do
			local last = merged[#merged]
			if last and (run.To - run.From < MIN_RUN or last.Kind == run.Kind) then
				last.To = run.To
			elseif last and last.To - last.From < MIN_RUN then
				last.To = run.To
				last.Kind = run.Kind
			else
				table.insert(merged, { From = run.From, To = run.To, Kind = run.Kind })
			end
		end
		side.Runs = merged
	end
	local function runKind(side: Side, s: number): string
		for _, run in side.Runs do
			if s <= run.To then
				return run.Kind
			end
		end
		return side.Runs[#side.Runs].Kind
	end

	-- Corners take the land of either side, forest first.
	local function cornerKind(a: string, b: string): string
		if a == b then
			return a
		end
		for _, kind in { "Forest", "Badlands", "Desert" } do
			if a == kind or b == kind then
				return kind
			end
		end
		return a
	end
	local N, S, W, E = sides.North, sides.South, sides.West, sides.East
	local corners = {
		NW = cornerKind(N.Runs[1].Kind, W.Runs[1].Kind),
		NE = cornerKind(N.Runs[#N.Runs].Kind, E.Runs[1].Kind),
		SW = cornerKind(S.Runs[1].Kind, W.Runs[#W.Runs].Kind),
		SE = cornerKind(S.Runs[#S.Runs].Kind, E.Runs[#E.Runs].Kind),
	}

	-- What's at (x, z) outside the map (nil on the map). Uses the map's own
	-- edges, so the strip of terrain past the edge walls counts as backdrop.
	local function kindAt(x: number, z: number): string?
		if x < bounds.MinX then
			return if z < bounds.MinZ then corners.NW elseif z > bounds.MaxZ then corners.SW else runKind(W, z)
		elseif x > bounds.MaxX then
			return if z < bounds.MinZ then corners.NE elseif z > bounds.MaxZ then corners.SE else runKind(E, z)
		elseif z < bounds.MinZ then
			return runKind(N, x)
		elseif z > bounds.MaxZ then
			return runKind(S, x)
		end
		return nil
	end
	local function insideTerrain(x: number, z: number): boolean
		return x > T.MinX and x < T.MaxX and z > T.MinZ and z < T.MaxZ
	end
	-- How far outside the map's edge walls (x, z) is.
	local function outside(x: number, z: number): number
		return math.max(bounds.MinX - x, x - bounds.MaxX, bounds.MinZ - z, z - bounds.MaxZ, 0)
	end

	---------------------------------------------------------------------
	-- The ground and the sea: flat slabs. Land reaches a little in under
	-- the terrain so there's no crack at the edge.
	---------------------------------------------------------------------
	local function ground(box: Box, kind: string)
		if isLand(kind) then
			slab(groundFolder, kind .. "Ground", box, LAND_TOP, looks[kind])
		else
			slab(groundFolder, "Sea", box, SEA_TOP, looks.Sea)
		end
	end
	for _, run in N.Runs do
		local o = if isLand(run.Kind) then OVERLAP else 0
		ground({ MinX = run.From, MaxX = run.To, MinZ = outer.MinZ, MaxZ = T.MinZ + o }, run.Kind)
	end
	for _, run in S.Runs do
		local o = if isLand(run.Kind) then OVERLAP else 0
		ground({ MinX = run.From, MaxX = run.To, MinZ = T.MaxZ - o, MaxZ = outer.MaxZ }, run.Kind)
	end
	for _, run in W.Runs do
		local o = if isLand(run.Kind) then OVERLAP else 0
		ground({ MinX = outer.MinX, MaxX = T.MinX + o, MinZ = run.From, MaxZ = run.To }, run.Kind)
	end
	for _, run in E.Runs do
		local o = if isLand(run.Kind) then OVERLAP else 0
		ground({ MinX = T.MaxX - o, MaxX = outer.MaxX, MinZ = run.From, MaxZ = run.To }, run.Kind)
	end
	ground({ MinX = outer.MinX, MaxX = T.MinX, MinZ = outer.MinZ, MaxZ = T.MinZ }, corners.NW)
	ground({ MinX = T.MaxX, MaxX = outer.MaxX, MinZ = outer.MinZ, MaxZ = T.MinZ }, corners.NE)
	ground({ MinX = outer.MinX, MaxX = T.MinX, MinZ = T.MaxZ, MaxZ = outer.MaxZ }, corners.SW)
	ground({ MinX = T.MaxX, MaxX = outer.MaxX, MinZ = T.MaxZ, MaxZ = outer.MaxZ }, corners.SE)

	-- Things that stand on the backdrop; tree crowns, dunes and mesas keep off them.
	local footprints: { Footprint } = {}
	local function blocked(x: number, z: number, pad: number): boolean
		for _, f in footprints do
			local dx, dz = (x - f.X) / (f.RX + pad), (z - f.Z) / (f.RZ + pad)
			if dx * dx + dz * dz < 1 then
				return true
			end
		end
		return false
	end
	-- True if the whole spot (radius r round x, z) is this kind of backdrop.
	local function allKind(x: number, z: number, r: number, test: (string) -> boolean): boolean
		for _, o in { { 0, 0 }, { r, 0 }, { -r, 0 }, { 0, r }, { 0, -r } } do
			local kind = kindAt(x + o[1], z + o[2])
			if not kind or not test(kind) then
				return false
			end
		end
		return true
	end

	---------------------------------------------------------------------
	-- Edge slopes: where the terrain is cut off high (mountains, hills),
	-- a rounded slope carries it down to the backdrop.
	---------------------------------------------------------------------
	local function edgeLook(p: Vector3, h: number): { [string]: any }
		if h > 55 then
			return { Color = Landscape.RockColor, Material = Landscape.RockMaterial }
		end
		local biome = Landscape.Biomes[Landscape.BiomeAt(p.X, p.Z)]
		if biome and not biome.IsSea then
			return { Color = biome.Color, Material = biome.Material }
		end
		return looks.Rock
	end
	local function slope(p: Vector3, out: Vector3, h: number, width: number)
		local run = math.clamp(h * 1.6, 60, 420)
		local cf = CFrame.lookAt(p, p + out)
		ellipsoid(slopeFolder, "EdgeSlope", cf, Vector3.new(width, h * 2, run * 2), edgeLook(p - out * 4, h))
		-- what it covers, for the crowns and dunes (sides are lined up with X and Z)
		if math.abs(out.X) > 0.9 then
			table.insert(footprints, { X = p.X, Z = p.Z, RX = run, RZ = width / 2 })
		elseif math.abs(out.Z) > 0.9 then
			table.insert(footprints, { X = p.X, Z = p.Z, RX = width / 2, RZ = run })
		else
			table.insert(footprints, { X = p.X, Z = p.Z, RX = run, RZ = run })
		end
	end
	local SLOPE_STEP = 64
	for _, side in sides do
		local s = side.Lo + SLOPE_STEP / 2
		while s < side.Hi do
			local p = side.Point(s)
			local inset = p - side.Out * 2
			local h = Landscape.HeightAt(inset.X, inset.Z)
			if h > 8 then
				slope(p, side.Out, h, 210)
			end
			s += SLOPE_STEP
		end
	end
	for _, c in { { T.MinX, T.MinZ }, { T.MaxX, T.MinZ }, { T.MinX, T.MaxZ }, { T.MaxX, T.MaxZ } } do
		local p = Vector3.new(c[1], 0, c[2])
		local out = Vector3.new(math.sign(c[1]), 0, math.sign(c[2] - (T.MinZ + T.MaxZ) / 2)).Unit
		local inset = p - out * 3
		local h = Landscape.HeightAt(inset.X, inset.Z)
		if h > 8 then
			slope(p, out, h, 260)
		end
	end

	---------------------------------------------------------------------
	-- Seams: where two backdrops meet, hide the straight line between them.
	---------------------------------------------------------------------
	type Seam = { Start: Vector3, Dir: Vector3, Across: Vector3, A: string, B: string }
	local seams: { Seam } = {}
	for _, side in sides do
		local along = if math.abs(side.Out.X) > 0.5 then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0)
		for i = 1, #side.Runs - 1 do
			local a, b = side.Runs[i], side.Runs[i + 1]
			table.insert(seams, { Start = side.Point(a.To), Dir = side.Out, Across = along, A = a.Kind, B = b.Kind })
		end
	end
	-- corner squares against the strips beside them
	local function cornerSeam(corner: string, cx: number, cz: number, side: Side, endKind: string, towardStrip: Vector3)
		local kind = corners[corner]
		if kind ~= endKind then
			-- A is the corner's side of the line, B the strip's
			table.insert(seams, { Start = Vector3.new(cx, 0, cz), Dir = side.Out, Across = towardStrip, A = kind, B = endKind })
		end
	end
	-- the seam with the north strip runs north from the corner; the strip is east of it (NW) or west (NE)
	cornerSeam("NW", T.MinX, T.MinZ, N, N.Runs[1].Kind, Vector3.new(1, 0, 0))
	cornerSeam("NW", T.MinX, T.MinZ, W, W.Runs[1].Kind, Vector3.new(0, 0, 1))
	cornerSeam("NE", T.MaxX, T.MinZ, N, N.Runs[#N.Runs].Kind, Vector3.new(-1, 0, 0))
	cornerSeam("NE", T.MaxX, T.MinZ, E, E.Runs[1].Kind, Vector3.new(0, 0, 1))
	cornerSeam("SW", T.MinX, T.MaxZ, S, S.Runs[1].Kind, Vector3.new(1, 0, 0))
	cornerSeam("SW", T.MinX, T.MaxZ, W, W.Runs[#W.Runs].Kind, Vector3.new(0, 0, -1))
	cornerSeam("SE", T.MaxX, T.MaxZ, S, S.Runs[#S.Runs].Kind, Vector3.new(-1, 0, 0))
	cornerSeam("SE", T.MaxX, T.MaxZ, E, E.Runs[#E.Runs].Kind, Vector3.new(0, 0, -1))

	local function headland(seam: Seam, landSign: number)
		-- a chain of rocks running out to sea, biggest by the shore
		for i = 0, 9 do
			local d = 40 + i * 95 + rng:NextNumber(-20, 20)
			local size = 280 - i * 20
			local pos = seam.Start + seam.Dir * d + seam.Across * landSign * rng:NextNumber(-30, 50)
			local h = math.max(24, 90 - i * 7 + rng:NextNumber(-12, 12))
			local cf = CFrame.new(pos.X, LAND_TOP, pos.Z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
			ellipsoid(seamFolder, "Headland", cf, Vector3.new(size, h * 2, size * rng:NextNumber(0.6, 0.85)), looks.Rock)
			table.insert(footprints, { X = pos.X, Z = pos.Z, RX = size / 2, RZ = size / 2 })
		end
	end
	local function beach(seam: Seam, landSign: number)
		-- sand sloping from the land's level down under the sea, all the way out
		local seaward = -seam.Across * landSign
		local width = 260
		local length = reach + 20
		local pieces = math.ceil(length / MAX_PART)
		for k = 0, pieces - 1 do
			local len = length / pieces
			local mid = seam.Start + seam.Dir * (-10 + (k + 0.5) * len) + seaward * (width / 2)
			local centre = Vector3.new(mid.X, (LAND_TOP + SEA_TOP - 0.5) / 2, mid.Z)
			-- a wedge's slope faces its front: it looks out to sea
			piece("WedgePart", lookProps(looks.Beach, {
				Name = "Beach",
				Size = Vector3.new(len, LAND_TOP - SEA_TOP + 0.5, width),
				CFrame = CFrame.lookAt(centre, centre + seaward),
				Parent = seamFolder,
			}))
		end
		-- dunes along the land side of the beach
		for i = 0, 9 do
			local d = 80 + i * 300 + rng:NextNumber(-60, 60)
			local pos = seam.Start + seam.Dir * d + seam.Across * landSign * rng:NextNumber(60, 160)
			local size = rng:NextNumber(160, 300)
			local cf = CFrame.new(pos.X, LAND_TOP, pos.Z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
			ellipsoid(seamFolder, "Dune", cf, Vector3.new(size, rng:NextNumber(24, 50), size * 0.6), looks.Beach)
			table.insert(footprints, { X = pos.X, Z = pos.Z, RX = size / 2, RZ = size / 2 })
		end
	end
	local function ridge(seam: Seam)
		-- a mountain ridge along the line, so forest and desert never touch in the open
		local d = 0
		while d < reach - 200 do
			local size = rng:NextNumber(420, 700)
			local pos = seam.Start + seam.Dir * (d + size * 0.3) + seam.Across * rng:NextNumber(-60, 60)
			local h = rng:NextNumber(170, 300) * (if d < 200 then 0.8 else 1)
			local cf = CFrame.new(pos.X, LAND_TOP, pos.Z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
			ellipsoid(seamFolder, "Ridge", cf, Vector3.new(size, h * 2, size * 0.8), looks.Peak)
			table.insert(footprints, { X = pos.X, Z = pos.Z, RX = size / 2, RZ = size / 2 })
			d += size * 0.6
		end
	end
	local function mesas(seam: Seam)
		for i = 0, 2 do
			local d = 300 + i * 900 + rng:NextNumber(-100, 100)
			local pos = seam.Start + seam.Dir * d + seam.Across * rng:NextNumber(-80, 80)
			local r = rng:NextNumber(90, 160)
			Parts.Post(Vector3.new(pos.X, LAND_TOP - 2, pos.Z), r, rng:NextNumber(70, 130), {
				Name = "Mesa",
				Color = looks.Mesa.Color,
				Material = looks.Mesa.Material,
				Parent = seamFolder,
				CanCollide = false,
				CanTouch = false,
				CanQuery = false,
				CastShadow = false,
			})
			table.insert(footprints, { X = pos.X, Z = pos.Z, RX = r, RZ = r })
		end
	end
	for _, seam in seams do
		local a, b = seam.A, seam.B
		if a == "Sea" or b == "Sea" then
			local land = if a == "Sea" then b else a
			local landSign = if a == "Sea" then 1 else -1 -- which way across is land (B lies along +Across)
			if land == "Forest" then
				headland(seam, landSign)
			else
				beach(seam, landSign)
			end
		elseif (a == "Forest") ~= (b == "Forest") then
			ridge(seam)
		elseif isDesert(a) and isDesert(b) then
			mesas(seam)
		end
	end

	---------------------------------------------------------------------
	-- The forest: rows of rounded tree crowns, close together by the edge
	-- and spreading out (and growing) further away, then big wooded hills.
	---------------------------------------------------------------------
	local colors = H.TreeColors
	local function isForest(kind: string): boolean
		return kind == "Forest"
	end
	local crowns = 0
	local d = 16
	while d < H.TreeReach do
		local cell = H.TreeSpacing + H.TreeSpacingGrowth * d
		local box = { MinX = bounds.MinX - d, MaxX = bounds.MaxX + d, MinZ = bounds.MinZ - d, MaxZ = bounds.MaxZ + d }
		-- walk once round the ring this far out
		local legs = {
			{ Vector3.new(box.MinX, 0, box.MinZ), Vector3.new(box.MaxX, 0, box.MinZ) },
			{ Vector3.new(box.MaxX, 0, box.MinZ), Vector3.new(box.MaxX, 0, box.MaxZ) },
			{ Vector3.new(box.MaxX, 0, box.MaxZ), Vector3.new(box.MinX, 0, box.MaxZ) },
			{ Vector3.new(box.MinX, 0, box.MaxZ), Vector3.new(box.MinX, 0, box.MinZ) },
		}
		for _, leg in legs do
			local a, b = leg[1], leg[2]
			local length = (b - a).Magnitude
			local t = rng:NextNumber(0, cell)
			while t < length do
				local p = a + (b - a) * (t / length)
				local x = p.X + rng:NextNumber(-0.35, 0.35) * cell
				local z = p.Z + rng:NextNumber(-0.35, 0.35) * cell
				local width = cell * rng:NextNumber(1.2, 1.5)
				local height = math.clamp(width * rng:NextNumber(0.8, 1.0), 40, 90)
				local base = LAND_TOP
				local ok = outside(x, z) > width * 0.25 and allKind(x, z, width / 2, isForest) and not blocked(x, z, width * 0.3)
				if ok and insideTerrain(x, z) then
					-- in the strip of terrain past the edge wall: only on flat dry ground
					local h = Landscape.HeightAt(x, z)
					ok = h > -0.5 and h < 10
					base = h
				end
				if ok then
					local cf = CFrame.new(x, base + height * 0.25, z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
					local look = { Color = colors[rng:NextInteger(1, #colors)], Material = Enum.Material.Grass }
					ellipsoid(forestFolder, "Trees", cf, Vector3.new(width, height, width * rng:NextNumber(0.8, 1)), look)
					crowns += 1
				end
				t += cell
			end
		end
		d += cell
	end

	-- A random spot in the backdrop between `near` and `far` studs out.
	local function randomSpot(near: number, far: number): Vector3
		for _ = 1, 50 do
			local x = rng:NextNumber(bounds.MinX - far, bounds.MaxX + far)
			local z = rng:NextNumber(bounds.MinZ - far, bounds.MaxZ + far)
			local o = outside(x, z)
			if o > near and o < far then
				return Vector3.new(x, 0, z)
			end
		end
		return Vector3.new(bounds.MinX - far, 0, bounds.MinZ - far)
	end
	local function scatter(count: number, near: number, far: number, radius: (Random) -> number, test: (string) -> boolean, make: (Vector3, number) -> ())
		local placed, tries = 0, 0
		while placed < count and tries < count * 40 do
			tries += 1
			local p = randomSpot(near, far)
			local r = radius(rng)
			if allKind(p.X, p.Z, r, test) and not blocked(p.X, p.Z, r * 0.5) then
				make(p, r)
				table.insert(footprints, { X = p.X, Z = p.Z, RX = r, RZ = r })
				placed += 1
			end
		end
	end

	scatter(H.ForestHills, H.TreeReach - 200, reach - 300, function(r)
		return r:NextNumber(350, 700)
	end, isForest, function(p, r)
		local h = rng:NextNumber(90, 220)
		local look = { Color = colors[rng:NextInteger(1, #colors)], Material = Enum.Material.Grass }
		local cf = CFrame.new(p.X, LAND_TOP, p.Z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
		ellipsoid(forestFolder, "WoodedHill", cf, Vector3.new(r * 2, h * 2, r * rng:NextNumber(1.3, 2)), look)
	end)

	---------------------------------------------------------------------
	-- The desert: mesas and buttes standing out on the skyline, and dunes.
	---------------------------------------------------------------------
	scatter(H.Mesas, 500, reach - 300, function(r)
		return r:NextNumber(70, 200)
	end, isDesert, function(p, r)
		local red = kindAt(p.X, p.Z) == "Badlands"
		local look = if red or rng:NextNumber() < 0.4 then looks.Mesa else looks.Butte
		local height = rng:NextNumber(60, 170)
		local props = {
			Name = "Mesa",
			Color = look.Color,
			Material = look.Material,
			Parent = desertFolder,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
		}
		Parts.Post(Vector3.new(p.X, LAND_TOP - 2, p.Z), r, height, props)
		-- a narrower cap on some
		if rng:NextNumber() < 0.5 then
			local cap = table.clone(props)
			cap.Name = "MesaTop"
			Parts.Post(Vector3.new(p.X + rng:NextNumber(-r, r) * 0.2, LAND_TOP + height - 4, p.Z + rng:NextNumber(-r, r) * 0.2), r * rng:NextNumber(0.45, 0.7), rng:NextNumber(20, 50), cap)
		end
	end)
	scatter(H.Dunes, 60, reach - 200, function(r)
		return r:NextNumber(90, 220)
	end, isDesert, function(p, r)
		local kind = kindAt(p.X, p.Z) or "Desert"
		local cf = CFrame.new(p.X, LAND_TOP, p.Z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
		ellipsoid(desertFolder, "Dune", cf, Vector3.new(r * 2, rng:NextNumber(20, 60), r * rng:NextNumber(1, 1.5)), looks[kind])
	end)

	model:SetAttribute("TreeCrowns", crowns)
	model.Parent = parent
	return model
end

return HorizonBuilder
