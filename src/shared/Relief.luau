--!native
--[[
	Relief: the lie of the land on the coastal map (heights above the river
	banks, before hills, rocks and the water are added). Shared/Landscape uses it
	for the ground's height; the numbers are in CoastalShapes (C.Relief).

	How it's put together:
	  - Each biome sits at its own height (blended at the edges), the badlands
	    stand up as the Red Rock Plateau behind a cliff edge, and the whole land
	    tilts up from the south coast to the mountains.
	  - The rivers, creeks, the lake and the sea cut their valleys back down: the
	    land is at the water's level right by it and climbs away from it (the
	    river has a low terrace and then bluffs; creeks through the plateau cut
	    canyons; the woods, mountains and badlands meet the sea in cliffs).
	  - The Trading Post sits on low ground, and Smuggler's Cove's beach stays at
	    the water.
	  - On top: swells in the wheat, rolls in the prairie, dry washes across the
	    sagebrush, dunes in the desert, gulches cut into the plateau, ridges and
	    ravines in the woods and foothills under the mountains.

	Lift(x, z) gives the height and the smooth "base" under it (no shapes): flat
	gameplay spots, roads and the railway are levelled to the base.

	The smooth parts are worked out once on coarse grids (biomes every 32
	studs, distances to the water every 8 or 16), the first time a height is
	asked for. The shapes come from math.noise, so they cost nothing to keep.
]]

type Grid = { Cell: number, NX: number, NZ: number, Data: { number } }

return function(Landscape, C, Config)
	local R = C.Relief
	local Relief = {}

	local function ss(t: number): number
		t = math.clamp(t, 0, 1)
		return t * t * (3 - 2 * t)
	end

	-- The grids cover the map and a strip past its edges (the terrain runs a little past the walls).
	local B = Config.Map.Bounds
	local PAD = 320
	local X0, Z0 = B.MinX - PAD, B.MinZ - PAD
	local SPAN_X, SPAN_Z = (B.MaxX - B.MinX) + PAD * 2, (B.MaxZ - B.MinZ) + PAD * 2

	local function newGrid(cell: number, fill: number?): Grid
		local nx, nz = math.ceil(SPAN_X / cell) + 1, math.ceil(SPAN_Z / cell) + 1
		return { Cell = cell, NX = nx, NZ = nz, Data = table.create(nx * nz, fill or 0) }
	end

	-- Bilinear sample of a grid at (x, z) (clamped at its edges).
	local function sample(g: Grid, x: number, z: number): number
		local nx = g.NX
		local fx = math.clamp((x - X0) / g.Cell, 0, nx - 1.001)
		local fz = math.clamp((z - Z0) / g.Cell, 0, g.NZ - 1.001)
		local ix, iz = math.floor(fx), math.floor(fz)
		local tx, tz = fx - ix, fz - iz
		local d = g.Data
		local i = iz * nx + ix + 1
		local a = d[i] + (d[i + 1] - d[i]) * tx
		local b = d[i + nx] + (d[i + nx + 1] - d[i + nx]) * tx
		return a + (b - a) * tz
	end

	-- Gaussian blur, sigma in studs (one pass across, one down).
	local function blur(g: Grid, sigma: number): Grid
		local s = sigma / g.Cell
		local radius = math.max(1, math.ceil(s * 3))
		local kernel, total = {}, 0
		for k = -radius, radius do
			local w = math.exp(-(k * k) / (2 * s * s))
			kernel[k + radius + 1] = w
			total += w
		end
		for k = 1, #kernel do
			kernel[k] /= total
		end
		local nx, nz = g.NX, g.NZ
		local src, tmp = g.Data, table.create(nx * nz, 0)
		for iz = 0, nz - 1 do
			local row = iz * nx
			for ix = 0, nx - 1 do
				local v = 0
				for k = -radius, radius do
					local jx = math.clamp(ix + k, 0, nx - 1)
					v += src[row + jx + 1] * kernel[k + radius + 1]
				end
				tmp[row + ix + 1] = v
			end
		end
		local out = newGrid(g.Cell)
		local dst = out.Data
		for iz = 0, nz - 1 do
			for ix = 0, nx - 1 do
				local v = 0
				for k = -radius, radius do
					local jz = math.clamp(iz + k, 0, nz - 1)
					v += tmp[jz * nx + ix + 1] * kernel[k + radius + 1]
				end
				dst[iz * nx + ix + 1] = v
			end
		end
		return out
	end

	-- Exact distance transform (Felzenszwalb and Huttenlocher): turns a grid of
	-- 1 (water) and 0 into studs to the nearest water cell.
	local INF = 1e20
	local function distanceTo(g: Grid): Grid
		local nx, nz = g.NX, g.NZ
		local n = math.max(nx, nz)
		local f, d, v, zz = table.create(n, 0), table.create(n, 0), table.create(n, 0), table.create(n + 1, 0)
		local function pass(count: number)
			local k = 0
			v[1] = 0
			zz[1] = -INF
			zz[2] = INF
			for q = 1, count - 1 do
				local fq = f[q + 1] + q * q
				local vk = v[k + 1]
				local s = (fq - (f[vk + 1] + vk * vk)) / (2 * q - 2 * vk)
				while s <= zz[k + 1] do
					k -= 1
					vk = v[k + 1]
					s = (fq - (f[vk + 1] + vk * vk)) / (2 * q - 2 * vk)
				end
				k += 1
				v[k + 1] = q
				zz[k + 1] = s
				zz[k + 2] = INF
			end
			k = 0
			for q = 0, count - 1 do
				while zz[k + 2] < q do
					k += 1
				end
				local vk = v[k + 1]
				d[q + 1] = (q - vk) * (q - vk) + f[vk + 1]
			end
		end
		local data = g.Data
		local sq = table.create(nx * nz, 0)
		-- down each column
		for ix = 0, nx - 1 do
			for iz = 0, nz - 1 do
				f[iz + 1] = if data[iz * nx + ix + 1] > 0.5 then 0 else INF
			end
			pass(nz)
			for iz = 0, nz - 1 do
				sq[iz * nx + ix + 1] = d[iz + 1]
			end
		end
		-- then along each row
		local out = newGrid(g.Cell)
		local dst = out.Data
		for iz = 0, nz - 1 do
			local row = iz * nx
			for ix = 0, nx - 1 do
				f[ix + 1] = math.min(sq[row + ix + 1], INF)
			end
			pass(nx)
			for ix = 0, nx - 1 do
				dst[row + ix + 1] = math.sqrt(math.min(d[ix + 1], 1e12)) * g.Cell
			end
		end
		return out
	end

	-- Marks every grid point within `radius` of (x, z).
	local function stamp(g: Grid, x: number, z: number, radius: number)
		local cell, nx, nz = g.Cell, g.NX, g.NZ
		local r = radius + cell * 0.5
		local x1, x2 = math.max(0, math.ceil((x - r - X0) / cell)), math.min(nx - 1, math.floor((x + r - X0) / cell))
		local z1, z2 = math.max(0, math.ceil((z - r - Z0) / cell)), math.min(nz - 1, math.floor((z + r - Z0) / cell))
		local data = g.Data
		for iz = z1, z2 do
			local dz = Z0 + iz * cell - z
			for ix = x1, x2 do
				local dx = X0 + ix * cell - x
				if dx * dx + dz * dz <= r * r then
					data[iz * nx + ix + 1] = 1
				end
			end
		end
	end
	-- Marks a line of points `step` apart, each `radiusAt(t)` wide (t from 0 to 1 along it).
	local function stampLine(g: Grid, points: { Vector3 }, radiusAt: (number) -> number)
		local total = 0
		for i = 2, #points do
			total += (points[i] - points[i - 1]).Magnitude
		end
		local along = 0
		for i = 1, #points - 1 do
			local a, b = points[i], points[i + 1]
			local length = (b - a).Magnitude
			local steps = math.max(1, math.ceil(length / 4))
			for s = 0, steps do
				local q = a:Lerp(b, s / steps)
				stamp(g, q.X, q.Z, radiusAt((along + length * s / steps) / math.max(total, 1)))
			end
			along += length
		end
	end

	local function noise(x: number, z: number, size: number, seed: number): number
		-- (math.noise is 0 on whole numbers, so everything is nudged off them; 0.263
		-- is its spread, so the result has a spread of about 1)
		return math.noise(x / size + seed * 0.371 + 0.113, z / size + seed * 0.533 + 0.291, R.Seed + seed * 1.7) / 0.263
	end

	-- Everything worked out once, the first time a height is needed.
	local ready = false
	local gTable, gPlateau, gCliff, gFoot
	local gWheat, gPrairie, gScrub, gDesert, gForest, gSwamp
	local gFresh, gCreek, gSea
	local creekBuckets: { [number]: { { number } } } = {}
	local BUCKET = 32
	local CREEK_EXACT = 60 -- closer than this to a creek, its distance is worked out exactly
	local function bucketKey(bx: number, bz: number): number
		return (bx + 1000) * 4096 + (bz + 1000)
	end

	local function build()
		ready = true
		-- the river's line, as X for each Z (it runs north to south), for "east of the river"
		local rp = Landscape.River.Points
		local function riverX(z: number): number
			if z <= rp[1].Z then
				return rp[1].X
			end
			for i = 2, #rp do
				if z <= rp[i].Z then
					local a, b = rp[i - 1], rp[i]
					return a.X + (b.X - a.X) * (z - a.Z) / math.max(b.Z - a.Z, 0.001)
				end
			end
			return rp[#rp].X
		end

		-- Biomes every 32 studs: each one's height, and how much of each shape-giving biome is around
		local cell = 32
		local T, plateau, cliff, mount = newGrid(cell), newGrid(cell), newGrid(cell), newGrid(cell)
		local wheat, prairie, scrub, desert, forest = newGrid(cell), newGrid(cell), newGrid(cell), newGrid(cell), newGrid(cell)
		local swamp = newGrid(cell)
		local tableHeights, cliffBiomes = R.Table, R.CliffBiomes
		for iz = 0, T.NZ - 1 do
			local z = Z0 + iz * cell
			local rx = riverX(z)
			for ix = 0, T.NX - 1 do
				local x = X0 + ix * cell
				local i = iz * T.NX + ix + 1
				local b = C.InlandBiome(x, z)
				local h = tableHeights[b] or 0
				if b == "Prairie" and x > rx and z < (R.HighPrairieMaxZ or math.huge) then
					h = R.HighPrairie
				end
				T.Data[i] = h
				plateau.Data[i] = if b == "Badlands" then 1 else 0
				cliff.Data[i] = if cliffBiomes[b] then 1 else 0
				mount.Data[i] = if b == "Mountains" then 1 else 0
				wheat.Data[i] = if b == "WheatSea" then 1 else 0
				prairie.Data[i] = if b == "Prairie" then 1 else 0
				scrub.Data[i] = if b == "Scrub" then 1 else 0
				desert.Data[i] = if b == "Desert" then 1 else 0
				forest.Data[i] = if b == "Forest" or b == "Spruce" then 1 else 0
				swamp.Data[i] = if b == "Swamp" then 1 else 0
			end
		end
		gTable = blur(T, R.Blend)
		gPlateau = blur(plateau, R.Plateau.Blend)
		gCliff = blur(cliff, 48)
		gWheat, gPrairie, gScrub, gDesert, gForest = blur(wheat, 48), blur(prairie, 48), blur(scrub, 48), blur(desert, 48), blur(forest, 48)
		gSwamp = blur(swamp, 64)
		-- foothills: near the mountains but not in them
		local near, inside = blur(mount, R.Foothills.Reach), blur(mount, 24)
		gFoot = newGrid(cell)
		for i = 1, #gFoot.Data do
			gFoot.Data[i] = near.Data[i] * (1 - inside.Data[i])
		end

		-- How far every point is from the river or the lake, from a creek and from the sea
		local fresh, creeks = newGrid(8), newGrid(8)
		local river = Landscape.River
		stampLine(fresh, river.Points, function(t)
			return (river.Width + (river.EndWidth - river.Width) * t) / 2
		end)
		for _, c in Landscape.Lake.Circles do
			stamp(fresh, c.X, c.Z, c.Radius)
		end
		for _, creek in Landscape.Creeks do
			stampLine(creeks, creek.Points, function()
				return creek.Width / 2
			end)
		end
		local sea = newGrid(16)
		for iz = 0, sea.NZ - 1 do
			local z = Z0 + iz * 16
			for ix = 0, sea.NX - 1 do
				if C.InMainSea(X0 + ix * 16, z) then
					sea.Data[iz * sea.NX + ix + 1] = 1
				end
			end
		end
		gFresh, gCreek, gSea = distanceTo(fresh), distanceTo(creeks), distanceTo(sea)

		-- the creeks' stretches, sorted into squares, for exact distances near them
		for _, creek in Landscape.Creeks do
			local cp, half = creek.Points, creek.Width / 2
			for i = 1, #cp - 1 do
				local a, b = cp[i], cp[i + 1]
				local seg = { a.X, a.Z, b.X, b.Z, half }
				local reach = CREEK_EXACT + half
				for bx = math.floor((math.min(a.X, b.X) - reach) / BUCKET), math.floor((math.max(a.X, b.X) + reach) / BUCKET) do
					for bz = math.floor((math.min(a.Z, b.Z) - reach) / BUCKET), math.floor((math.max(a.Z, b.Z) + reach) / BUCKET) do
						local key = bucketKey(bx, bz)
						local list = creekBuckets[key]
						if not list then
							list = {}
							creekBuckets[key] = list
						end
						table.insert(list, seg)
					end
				end
			end
		end
	end

	local segmentDistance = Landscape.SegmentDistance
	local function creekDistance(x: number, z: number, rough: number): number
		local list = creekBuckets[bucketKey(math.floor(x / BUCKET), math.floor(z / BUCKET))]
		if not list then
			return rough
		end
		local best = math.huge
		for _, s in list do
			local d = segmentDistance(x, z, s[1], s[2], s[3], s[4]) - s[5]
			if d < best then
				best = d
			end
		end
		return math.max(0, best)
	end

	-- How much of the land's height is left at (x, z) once the valleys are cut
	-- (0 at the water, 1 well away from it), and how much of the plateau is here.
	local function valleyAt(x: number, z: number): (number, number)
		local V = R.River
		local dF = sample(gFresh, x, z)
		local fR = V.Terrace.Share * ss((dF - V.Terrace.Start) / V.Terrace.Width)
			+ (1 - V.Terrace.Share) * ss((dF - V.Bluff.Start) / V.Bluff.Width)
		local plateauShare = sample(gPlateau, x, z)
		local dC = sample(gCreek, x, z)
		if dC < CREEK_EXACT then
			dC = creekDistance(x, z, dC)
		end
		local canyon = ss((plateauShare - 0.4) / 0.2)
		local ravine = ss((dC - R.Creek.Start) / R.Creek.Width)
		local fC = ravine + (ss((dC - R.Canyon.Start) / R.Canyon.Width) - ravine) * canyon
		local dS = sample(gSea, x, z)
		local gentle = ss((dS - R.Sea.Start) / R.Sea.Width)
		local fS = gentle + (ss((dS - R.Cliff.Start) / R.Cliff.Width) - gentle) * ss((sample(gCliff, x, z) - 0.4) / 0.2)
		local valley = math.min(fR, fC, fS)
		-- the town's low ground and the cove's beach
		valley *= ss((math.sqrt(x * x + z * z) - R.TownBasin.Start) / R.TownBasin.Width)
		local cb = R.CoveBeach
		valley *= ss((C.CoveRing(x, z) - cb.Inner) / (cb.Outer - cb.Inner))
		return valley, plateauShare
	end

	--[[
		The land's height at (x, z) above the river banks, and the smooth base
		under it (the same without the swells, washes, dunes, gulches, ridges
		and foothills). 0 out at sea and on the islands.
	]]
	function Relief.Lift(x: number, z: number): (number, number)
		if not ready then
			build()
		end
		if C.InMainSea(x, z) then
			return 0, 0
		end
		local valley, plateauShare = valleyAt(x, z)
		if valley <= 0 then
			return 0, 0
		end
		local tilt = R.Tilt
		local plateau = R.Plateau.Height * ss((plateauShare - 0.35) / 0.3)
		-- (the swamps and marshes stay low: the tilt passes them by)
		local base = sample(gTable, x, z)
			+ plateau
			+ (tilt.North * ss((tilt.FromZ - z) / (tilt.FromZ - tilt.ToZ)) + tilt.East * ss(x / tilt.EastX))
				* (1 - ss(sample(gSwamp, x, z) * 1.6))

		-- the shapes on top
		local d = 0
		local w = sample(gWheat, x, z)
		if w > 0.01 then
			d += w * R.Swells.Height * noise(x, z, R.Swells.Size, 1)
		end
		w = sample(gPrairie, x, z)
		if w > 0.01 then
			d += w * R.Rolls.Height * noise(x, z, R.Rolls.Size, 2)
		end
		w = sample(gScrub, x, z)
		if w > 0.01 then
			local W = R.Washes
			local wash = 1 - ss(math.abs(noise(x, z, W.Size, 3)) / W.Width)
			d += w * (W.Bumps * noise(x, z, W.BumpSize, 4) - W.Depth * wash)
		end
		w = sample(gDesert, x, z)
		if w > 0.01 then
			local Du = R.Dunes
			local u = (x * math.cos(Du.Angle) + z * math.sin(Du.Angle)) / (Du.Spacing / (2 * math.pi)) + Du.Wander * noise(x, z, Du.WanderSize, 5)
			local dune = (0.5 * (1 + math.sin(u))) ^ 2.2
			d += w * Du.Height * dune * ss(0.55 + 0.6 * noise(x, z, Du.Patchy, 6))
		end
		if plateau > 0.5 then
			local G = R.Gulches
			local big = 1 - ss(math.abs(noise(x, z, G.Size, 7)) / G.Width)
			local small = 1 - ss(math.abs(noise(x, z, G.SmallSize, 8)) / G.SmallWidth)
			d -= ss((plateauShare - 0.45) / 0.1) * plateau * G.Share * math.max(big, 0.6 * small)
		end
		w = sample(gForest, x, z)
		if w > 0.01 then
			local Ri = R.Ridges
			local ravine = 1 - ss(math.abs(noise(x, z, Ri.RavineSize, 10)) / Ri.RavineWidth)
			d += w * (Ri.Height * noise(x, z, Ri.Size, 9) - Ri.Ravine * ravine)
		end
		w = sample(gFoot, x, z)
		if w > 0.01 then
			d += w * R.Foothills.Height * math.max(noise(x, z, R.Foothills.Size, 11) + 0.6, 0)
		end
		base *= valley
		return math.max(0, base + d * valley), base
	end

	-- Just the smooth base (what flat spots, roads and the railway are levelled to).
	function Relief.Base(x: number, z: number): number
		local _, base = Relief.Lift(x, z)
		return base
	end

	return Relief
end
