--[[
	Zones: works out which area of the map a position is in.
	Used by both the server (rules) and the client (the area label on screen).
]]

local Config = require(script.Parent.Config)

local Zones = {}

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Returns a faction name ("Warriors", "Settlers", "Outlaws") or "NoMansLand".
function Zones.GetZone(position: Vector3): string
	for _, name in Config.FactionOrder do
		if flatDistance(position, Config.Factions[name].Center) <= Config.Map.FactionRadius then
			return name
		end
	end
	return "NoMansLand"
end

function Zones.IsInTown(position: Vector3): boolean
	return flatDistance(position, Vector3.zero) <= Config.Map.TownRadius
end

function Zones.IsInFactionCamp(position: Vector3, factionName: string): boolean
	local faction = Config.Factions[factionName]
	return faction ~= nil and flatDistance(position, faction.Center) <= Config.Map.FactionCampRadius
end

-- A random point inside a faction's area, between minRadius and maxRadius from its centre.
function Zones.RandomPointInFaction(factionName: string, rng: Random, minRadius: number?, maxRadius: number?): Vector3
	local center = Config.Factions[factionName].Center
	local lo = minRadius or (Config.Map.FactionCampRadius + 10)
	local hi = maxRadius or (Config.Map.FactionRadius - 15)
	local r = math.sqrt(rng:NextNumber(lo * lo / (hi * hi), 1)) * hi
	local a = rng:NextNumber(0, math.pi * 2)
	return center + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
end

-- A point on the line from the map centre towards a faction, at the given distance.
function Zones.PointTowardFaction(factionName: string, distance: number): Vector3
	local center = Config.Factions[factionName].Center
	local dir = Vector3.new(center.X, 0, center.Z).Unit
	return dir * distance
end

-- Display text for the on-screen area label.
function Zones.Describe(position: Vector3, myFaction: string?): string
	if Zones.IsInTown(position) then
		return "Trading Post (no fighting)"
	end
	local zone = Zones.GetZone(position)
	if zone == "NoMansLand" then
		return "No-Man's-Land"
	end
	local text = Config.Factions[zone].AreaName
	if zone == myFaction then
		text ..= " (home)"
	end
	return text
end

return Zones
