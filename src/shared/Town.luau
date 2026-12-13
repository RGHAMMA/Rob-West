--[[
	Town: the layout of the Trading Post, the neutral no-fighting town in the
	middle of the map (server TownBuilder builds it).

	It's an old western main street rather than a ring: one wide dirt street
	running east to west through the middle of the map, with raised plank
	boardwalks and false-front buildings down both sides. The two supply-wagon
	trails run straight into either end of the street and the wagons stop in
	the middle of it. The roads to the faction camps leave from the street's
	ends (under the welcome arches).

	Sizes are for a player about 5 studs tall: doors are 5 wide and 8 tall,
	rooms are 12 high, and every building can be walked into.

	Positions here are in plain studs (not scaled with the map), with the
	street along X and the middle of town at (0, 0, 0). North is -Z.

	Each building's own coordinates: X across its front, Y up from its floor,
	Z going in from the front wall (0) to the back wall (Depth). Its CFrame
	(Town.FrontCFrame) looks out of the front door towards the street.
]]

local Town = {}

Town.StreetWidth = 30 -- the dirt street, kerb to kerb
Town.BoardwalkWidth = 6 -- the raised plank walk in front of the buildings
Town.FloorY = 1 -- top of the boardwalks and most building floors
Town.StreetHalfLength = 150 -- the dirt street runs from -150 to 150 along X
Town.EntranceX = 130 -- the welcome arches stand over the street here; roads leave from here
Town.FrontZ = Town.StreetWidth / 2 + Town.BoardwalkWidth -- building fronts sit this far either side of the middle

Town.StoreyHeight = 12
Town.WallThickness = 0.8
Town.DoorWidth = 5
Town.DoorHeight = 8

export type Building = {
	Key: string, -- admin travel name and model name
	Name: string, -- shown on the sign
	Kind: string, -- what TownBuilder puts inside
	Side: string, -- "North" (faces south) or "South" (faces north)
	X: number, -- middle of the front along the street
	Width: number,
	Depth: number,
	Storeys: number?, -- default 1
	Facade: number?, -- height of the false front (default: a bit above the roof)
	Color: Color3,
	Material: Enum.Material?,
	Boardwalk: boolean?, -- false: no raised walk or floor (barn, forge, corral)
	Placeholder: boolean?, -- empty for now; a trader NPC will move in later
	Sign: string?, -- smaller line under the name
}

-- West to east on each side. Leave at least 4 studs between buildings (alleys).
Town.Buildings = {
	-- North side (faces the street to the south)
	{ Key = "Stable", Name = "STABLE", Kind = "Stable", Side = "North", X = -102, Width = 34, Depth = 34, Color = Color3.fromRGB(128, 52, 40), Material = Enum.Material.WoodPlanks, Boardwalk = false, Sign = "Horses bought & sold" },
	{ Key = "Corral", Name = "CORRAL", Kind = "Corral", Side = "North", X = -72, Width = 22, Depth = 30, Color = Color3.fromRGB(110, 78, 50), Boardwalk = false },
	{ Key = "Blacksmith", Name = "BLACKSMITH", Kind = "Blacksmith", Side = "North", X = -47, Width = 22, Depth = 22, Color = Color3.fromRGB(92, 80, 70), Boardwalk = false, Placeholder = true, Sign = "Shoeing - Repairs" },
	{ Key = "GeneralStore", Name = "GENERAL STORE", Kind = "GeneralStore", Side = "North", X = -19, Width = 26, Depth = 28, Facade = 20, Color = Color3.fromRGB(176, 136, 86), Sign = "Dry goods - Tools - Provisions" },
	{ Key = "Saloon", Name = "SALOON", Kind = "Saloon", Side = "North", X = 16, Width = 34, Depth = 32, Storeys = 2, Facade = 31, Color = Color3.fromRGB(140, 72, 48), Sign = "Whiskey - Cards - Rooms" },
	{ Key = "Bank", Name = "BANK", Kind = "Bank", Side = "North", X = 48, Width = 22, Depth = 26, Facade = 19, Color = Color3.fromRGB(168, 150, 124), Material = Enum.Material.Brick, Placeholder = true },
	{ Key = "SheriffOffice", Name = "SHERIFF", Kind = "Sheriff", Side = "North", X = 72, Width = 20, Depth = 24, Facade = 17, Color = Color3.fromRGB(120, 104, 84), Placeholder = true, Sign = "Jail" },
	{ Key = "PostOffice", Name = "POST OFFICE", Kind = "PostOffice", Side = "North", X = 95, Width = 20, Depth = 22, Facade = 17, Color = Color3.fromRGB(150, 120, 94), Placeholder = true, Sign = "Telegraph" },

	-- South side (faces the street to the north)
	{ Key = "Hotel", Name = "HOTEL", Kind = "Hotel", Side = "South", X = -101, Width = 30, Depth = 28, Storeys = 2, Facade = 29, Color = Color3.fromRGB(110, 120, 104), Placeholder = true, Sign = "Clean beds" },
	{ Key = "AssayOffice", Name = "ASSAY OFFICE", Kind = "Assay", Side = "South", X = -75, Width = 18, Depth = 22, Facade = 17, Color = Color3.fromRGB(150, 132, 96), Placeholder = true, Sign = "Gold weighed" },
	{ Key = "Barber", Name = "BARBER", Kind = "Barber", Side = "South", X = -56, Width = 14, Depth = 20, Facade = 16, Color = Color3.fromRGB(170, 160, 140), Placeholder = true, Sign = "Shave & bath" },
	{ Key = "AuctionHouse", Name = "AUCTION HOUSE", Kind = "AuctionHouse", Side = "South", X = -25, Width = 38, Depth = 34, Storeys = 1, Facade = 25, Color = Color3.fromRGB(150, 78, 58), Material = Enum.Material.Brick, Sign = "Buy - Sell - Bid" },
	{ Key = "Gunsmith", Name = "GUNSMITH", Kind = "Gunsmith", Side = "South", X = 8, Width = 20, Depth = 24, Facade = 18, Color = Color3.fromRGB(96, 84, 74), Placeholder = true },
	{ Key = "Doctor", Name = "DOCTOR", Kind = "Doctor", Side = "South", X = 32, Width = 20, Depth = 22, Facade = 17, Color = Color3.fromRGB(190, 182, 164), Placeholder = true },
	{ Key = "Undertaker", Name = "UNDERTAKER", Kind = "Undertaker", Side = "South", X = 54, Width = 16, Depth = 22, Facade = 16, Color = Color3.fromRGB(70, 64, 60), Placeholder = true },
	{ Key = "TradingCompany", Name = "TRADING CO.", Kind = "Trading", Side = "South", X = 78, Width = 24, Depth = 26, Facade = 18, Color = Color3.fromRGB(160, 112, 70), Placeholder = true, Sign = "Furs - Hides - Powder" },
	{ Key = "Church", Name = "CHURCH", Kind = "Church", Side = "South", X = 106, Width = 22, Depth = 30, Color = Color3.fromRGB(226, 220, 204), Boardwalk = false },
} :: { Building }

local byKey: { [string]: Building } = {}
for _, b in Town.Buildings do
	byKey[b.Key] = b
end

function Town.Get(key: string): Building?
	return byKey[key]
end

-- The building's front, at ground level in the middle of its front wall,
-- looking out of the door towards the street.
function Town.FrontCFrame(b: Building): CFrame
	local sign = if b.Side == "North" then -1 else 1
	local pos = Vector3.new(b.X, 0, sign * Town.FrontZ)
	return CFrame.lookAt(pos, pos + Vector3.new(0, 0, -sign))
end

-- Floor level of the building (top of its floor).
function Town.FloorOf(b: Building): number
	return if b.Boardwalk == false then 0.3 else Town.FloorY
end

-- A point in the building's own coordinates: x across, y up from its floor,
-- z in from the front wall. Faces the street (out of the front door).
function Town.Local(b: Building, x: number, y: number, z: number): CFrame
	return Town.FrontCFrame(b) * CFrame.new(x, Town.FloorOf(b) + y, z)
end

-- Turned to face across the building: towards local +X (yaw -90) or -X (yaw 90).
local FACE_PLUS_X = CFrame.Angles(0, -math.pi / 2, 0)
local FACE_MINUS_X = CFrame.Angles(0, math.pi / 2, 0)
local FACE_BACK = CFrame.Angles(0, math.pi, 0)
Town.FacePlusX = FACE_PLUS_X
Town.FaceMinusX = FACE_MINUS_X
Town.FaceBack = FACE_BACK

-- Named spots inside and around the buildings. Each CFrame is at floor level
-- and looks towards where customers stand. Services put their prompts here.
local SPOTS: { [string]: { Building: string, X: number, Z: number, Turn: CFrame? } } = {
	-- Counter in the general store, customer side (pickaxes are sold here)
	GeneralStoreCounter = { Building = "GeneralStore", X = 0, Z = 16.5 },
	-- The horse trader's counter just inside the stable doors, aisle side
	StableCounter = { Building = "Stable", X = -9.5, Z = 6, Turn = FACE_PLUS_X },
	-- Hitching rail in front of the stable: bring your horse here to sell it
	StableHitchRail = { Building = "Stable", X = 12, Z = -4 },
	-- Bounty board on the boardwalk beside the sheriff's door
	BountyBoard = { Building = "SheriffOffice", X = 6.5, Z = -2.6 },
}

-- Where future trader NPCs stand (behind each counter, facing the customers).
local TRADER_SPOTS: { [string]: { X: number, Z: number, Y: number?, Turn: CFrame? } } = {
	Saloon = { X = -14, Z = 10, Turn = FACE_PLUS_X },
	Blacksmith = { X = 3, Z = 11 },
	GeneralStore = { X = 0, Z = 20 },
	AuctionHouse = { X = 0, Z = 28.5, Y = 2 },
	Stable = { X = -14, Z = 6, Turn = FACE_PLUS_X },
}

function Town.Spot(name: string): CFrame
	local s = SPOTS[name]
	local b = byKey[s.Building]
	return Town.Local(b, s.X, 0, s.Z) * (s.Turn or CFrame.identity)
end

-- How far in the counter of a plain shop stands (customers in front, the trader behind).
function Town.CounterZ(b: Building): number
	return math.floor(b.Depth * 0.55)
end

-- Where a trader NPC will stand in this building (plain shops: behind their counter).
function Town.TraderSpot(b: Building): CFrame
	local s = TRADER_SPOTS[b.Key]
	if s then
		return Town.Local(b, s.X, s.Y or 0, s.Z) * (s.Turn or CFrame.identity)
	end
	return Town.Local(b, 0, 0, Town.CounterZ(b) + 3.6)
end

-- Just inside the front door (admin travel).
function Town.InsideDoor(b: Building): Vector3
	return Town.Local(b, 0, 0, 4).Position
end

-- Where the roads out of town start: the west and east ends of the street.
function Town.WestGate(): Vector3
	return Vector3.new(-Town.EntranceX, 0, 0)
end

function Town.EastGate(): Vector3
	return Vector3.new(Town.EntranceX, 0, 0)
end

-- The gate a road towards this point should leave from.
function Town.GateToward(target: Vector3): Vector3
	return if target.X < 0 then Town.WestGate() else Town.EastGate()
end

return Town
