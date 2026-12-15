--[[
	Zones: works out which area of the map a position is in.
	Used by both the server (rules) and the client (the area label on screen).

	Faction home areas are organic shapes inside their biomes (see Shared/Landscape).
	Everything outside them is no-man's-land.
]]

local Config = require(script.Parent.Config)
local Landscape = require(script.Parent.Landscape)

local Zones = {}

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

---------------------------------------------------------------------------
-- Land claims are hexagons, all lined up the same way on the map (corners
-- point east and west). `radius` is centre-to-corner.
---------------------------------------------------------------------------

local HEX_NORMALS = {
	Vector3.new(math.cos(math.rad(30)), 0, math.sin(math.rad(30))),
	Vector3.new(0, 0, 1),
	Vector3.new(math.cos(math.rad(150)), 0, math.sin(math.rad(150))),
}
local APOTHEM = math.cos(math.rad(30)) -- centre-to-edge, per stud of radius

-- True if `position` is inside the hexagon.
function Zones.InHex(center: Vector3, radius: number, position: Vector3): boolean
	local d = (position - center) * Vector3.new(1, 0, 1)
	local limit = radius * APOTHEM
	for _, n in HEX_NORMALS do
		if math.abs(d:Dot(n)) > limit then
			return false
		end
	end
	return true
end

-- True if two claim hexagons overlap (two lined-up hexagons overlap exactly
-- when one centre is inside a hexagon as big as both together).
function Zones.HexesOverlap(a: Vector3, radiusA: number, b: Vector3, radiusB: number): boolean
	local d = (b - a) * Vector3.new(1, 0, 1)
	local limit = (radiusA + radiusB) * APOTHEM
	for _, n in HEX_NORMALS do
		if math.abs(d:Dot(n)) >= limit then
			return false
		end
	end
	return true
end

-- Corner i (0..5) of the hexagon.
function Zones.HexCorner(center: Vector3, radius: number, i: number): Vector3
	local a = math.rad(60 * i)
	return center + Vector3.new(math.cos(a) * radius, 0, math.sin(a) * radius)
end

-- Distance from the centre to the edge (the hexagon's narrowest half-width).
function Zones.HexInnerRadius(radius: number): number
	return radius * APOTHEM
end

-- Returns a faction name ("Warriors", "Settlers", "Outlaws") or "NoMansLand".
function Zones.GetZone(position: Vector3): string
	return Landscape.FactionAt(position.X, position.Z) or "NoMansLand"
end

-- The no-fighting zone `position` is in: "Trading Post", another one from
-- Config.Map.SafeZones (the coastal map's Port Landing), or nil.
function Zones.SafeZoneAt(position: Vector3): string?
	if flatDistance(position, Vector3.zero) <= Config.Map.TownRadius then
		return "Trading Post"
	end
	for _, zone in Config.Map.SafeZones do
		if flatDistance(position, zone.Center) <= zone.Radius then
			return zone.Name
		end
	end
	return nil
end

-- True inside the Trading Post, or any other no-fighting zone (Port Landing on
-- the coastal map): no fighting, raiding or lawmen there.
function Zones.IsInTown(position: Vector3): boolean
	return Zones.SafeZoneAt(position) ~= nil
end

function Zones.IsInFactionCamp(position: Vector3, factionName: string): boolean
	local faction = Config.Factions[factionName]
	return faction ~= nil and flatDistance(position, faction.Center) <= Config.Map.FactionCampRadius
end

-- True if a position is on or right beside the Nitro Express railway.
function Zones.IsNearTrack(position: Vector3, margin: number?): boolean
	return Landscape.RailwayDistance(position.X, position.Z) < (margin or Config.Train.TrackClearance)
end

-- A random point inside a faction's home area, between minRadius and maxRadius from its centre.
-- Avoids the railway, and keeps clearance studs away from hills, rocks and water
-- (default 12) so whatever goes there sits on flat ground.
function Zones.RandomPointInFaction(factionName: string, rng: Random, minRadius: number?, maxRadius: number?, clearance: number?): Vector3
	local faction = Config.Factions[factionName]
	local center = faction.Center
	local lo = minRadius or (Config.Map.FactionCampRadius + 10)
	local hi = maxRadius or Landscape.FactionReach(factionName)
	local fallback = center + Vector3.new(lo, 0, 0)
	for _ = 1, 60 do
		local r = math.sqrt(rng:NextNumber(lo * lo / (hi * hi), 1)) * hi
		local a = rng:NextNumber(0, math.pi * 2)
		local point = center + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		if Zones.GetZone(point) == factionName and not Zones.IsNearTrack(point) then
			fallback = point
			if not Landscape.IsOnFeature(point, clearance or 12) then
				return point
			end
		end
	end
	return fallback
end

-- Height of the ground at (x, z): hills, rocks or map parts. Raycasts down from fromY (default 400).
function Zones.GroundY(x: number, z: number, fromY: number?): number
	return Landscape.GroundY(x, z, fromY)
end

-- True if a spot is on flat open ground (not on a hill or rock, not in the water).
function Zones.IsFlatGround(position: Vector3, clearance: number?): boolean
	return not Landscape.IsOnFeature(position, clearance or 0)
end

-- A point on the road from town to a faction's camp, the given distance from town.
function Zones.PointTowardFaction(factionName: string, distance: number): Vector3
	local center = Config.Factions[factionName].Center
	local dir = Vector3.new(center.X, 0, center.Z).Unit
	return dir * distance
end

-- Display text for the on-screen area label.
function Zones.Describe(position: Vector3, myFaction: string?): string
	local safe = Zones.SafeZoneAt(position)
	if safe then
		return `{safe} (no fighting)`
	end
	local zone = Zones.GetZone(position)
	if zone == "NoMansLand" then
		return "No-Man's-Land: " .. Landscape.BiomeName(position)
	end
	local text = Config.Factions[zone].AreaName
	if zone == myFaction then
		text ..= " (home)"
	end
	return text
end

return Zones
