--[[
	Config: every tunable number for the first playable slice lives here.
	Change values here instead of hunting through the scripts.
]]

local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local Config = {}

---------------------------------------------------------------------------
-- Which map to play on
---------------------------------------------------------------------------

--[[
	There are two maps. Pick one in Studio: select Workspace, and under
	Attributes add (or change) the text attribute MapLayout:
	    Classic  the original square map (what you get if MapLayout isn't set)
	    Coastal  the coastal map: sea to the west and south, islands, swamp,
	             hill country and the wheat sea (the place owner's draft 3)
	Then save, close and reopen the place, and run Rebuild() in the Command Bar
	(see the README). Everything about the coastal map that differs from the
	classic one is in the "Coastal map" section at the bottom of this file;
	its shapes are in Shared/CoastalShapes.
]]
Config.DefaultLayout = "Classic"
if RunService:IsClient() and not RunService:IsServer() and not game:IsLoaded() then
	game.Loaded:Wait() -- so the Workspace attribute has arrived on the player's side
end
local LAYOUT = Workspace:GetAttribute("MapLayout") or Config.DefaultLayout
if LAYOUT ~= "Coastal" then
	LAYOUT = "Classic"
end
local COASTAL = LAYOUT == "Coastal"

---------------------------------------------------------------------------
-- Resources
---------------------------------------------------------------------------

Config.Resources = { "Gold", "Meat", "Hide", "Gunpowder", "Metal", "Lumber", "PayDirt" }

Config.ResourceInfo = {
	Gold = { DisplayName = "Gold", Color = Color3.fromRGB(255, 196, 46) },
	Meat = { DisplayName = "Meat", Color = Color3.fromRGB(176, 72, 60) },
	Hide = { DisplayName = "Hide", Color = Color3.fromRGB(196, 160, 112) },
	Gunpowder = { DisplayName = "Gunpowder", Color = Color3.fromRGB(120, 120, 130) },
	-- Secondary resources come from one place only (Metal: supply wagons), so
	-- bandits and random loot bags never drop them.
	Metal = { DisplayName = "Metal", Color = Color3.fromRGB(150, 165, 180), Secondary = true },
	Lumber = { DisplayName = "Lumber", Color = Color3.fromRGB(160, 112, 64) },
	-- Pay dirt comes from mines; a dirt processor (tier 2 base add-on) turns it into gold.
	PayDirt = { DisplayName = "Pay Dirt", Color = Color3.fromRGB(122, 96, 66), Secondary = true },
}

-- Everyone starts with nothing in a live game.
Config.StartingResources = { Gold = 0, Meat = 0, Hide = 0, Gunpowder = 0, Metal = 0, Lumber = 0, PayDirt = 0 }

-- When you press Play in Roblox Studio you get this many of each resource,
-- so you can test the tent upgrade and trading without grinding first.
Config.StudioStartingResources = { Gold = 60, Meat = 30, Hide = 30, Gunpowder = 60, Metal = 10, Lumber = 5 }
Config.StudioStartingDynamite = 3

---------------------------------------------------------------------------
-- Factions
---------------------------------------------------------------------------

-- The map's layout is written on a ±1200 grid and scaled up by this (2400 -> 4500 studs across).
-- Keep the size a multiple of 180 (MapBuilder writes the ground in 180-stud chunks).
local MAP_SCALE = 4500 / 2400
local function at(x: number, z: number): Vector3
	return Vector3.new(x * MAP_SCALE, 0, z * MAP_SCALE)
end

Config.FactionOrder = { "Warriors", "Settlers", "Outlaws" }

Config.ChoosingTeam = { Name = "Choosing faction", TeamColor = "Institutional white" }

Config.Factions = {
	-- The Braves. Their id in the code (and in players' saved data) is still
	-- "Warriors", so nothing saved has to change; players only ever see the
	-- DisplayName and AreaName.
	Warriors = {
		DisplayName = "Braves",
		AreaName = "Braves' Lands",
		Resource = "Meat", -- and Hide: deer and buffalo drop both
		ResourceText = "Meat and Hide",
		RangedWeapon = "Bow",
		TeamColor = "Bright orange",
		Color = Color3.fromRGB(218, 133, 65),
		GroundColor = Color3.fromRGB(96, 128, 64),
		GroundMaterial = Enum.Material.Grass,
		-- Home area: an organic patch at the far corner of the north-west forest
		Center = at(-900, -760),
		AreaRadius = 260 * MAP_SCALE,
		AreaSeed = 1.3,
		-- Extra land added to the round area (the place owner's blue lines): out to the north and west map edges.
		Extend = {
			at(-1210, -1210), at(-701, -1210), at(-701, -1164), at(-700, -1115), at(-691, -1068), at(-682, -1018),
			at(-661, -969), at(-640, -924), at(-643, -875), at(-645, -839), at(-900, -760),
			at(-1096, -538), at(-1106, -543), at(-1120, -550), at(-1135, -554), at(-1148, -556),
			at(-1164, -557), at(-1178, -554), at(-1191, -546), at(-1210, -540),
		},
		MeleeDamageMultiplier = 1.25, -- signature edge: strongest in melee
		Blurb = "Hunters of the plains. Strongest in melee, silent bows.",
	},
	Settlers = {
		DisplayName = "Settlers",
		AreaName = "Settler Valley",
		Resource = "Gold",
		RangedWeapon = "SixShooter",
		TeamColor = "Bright blue",
		Color = Color3.fromRGB(70, 120, 200),
		GroundColor = Color3.fromRGB(128, 150, 82),
		GroundMaterial = Enum.Material.Grass,
		-- Home area: prairie on the south bank of the river, into the little south-west forest
		Center = at(-830, 450),
		AreaRadius = 290 * MAP_SCALE,
		AreaSeed = 2.1,
		-- Extra land added to the round area (the place owner's blue lines): out to the west edge and further south.
		Extend = {
			at(-1210, 325), at(-1189, 322), at(-1177, 323), at(-1166, 326), at(-1153, 334), at(-1142, 344),
			at(-1131, 352), at(-1122, 354), at(-830, 450),
			at(-797, 747), at(-834, 778), at(-889, 808), at(-941, 837), at(-992, 865), at(-1047, 880),
			at(-1100, 884), at(-1155, 889), at(-1192, 906), at(-1210, 906),
		},
		SouthOfRiverOnly = true, -- the river is its northern edge
		MeleeDamageMultiplier = 1,
		Blurb = "Homesteaders and gold miners. Tougher bases.",
	},
	Outlaws = {
		DisplayName = "Outlaws",
		AreaName = "Outlaw Badlands",
		Resource = "Gunpowder",
		RangedWeapon = "SixShooter",
		TeamColor = "Crimson",
		Color = Color3.fromRGB(150, 40, 40),
		GroundColor = Color3.fromRGB(176, 98, 62),
		GroundMaterial = Enum.Material.Sandstone,
		-- Home area: badlands near the south-east edge, close to the desert
		Center = at(860, 640),
		AreaRadius = 260 * MAP_SCALE,
		AreaSeed = 0.4,
		-- Extra land added to the round area (the place owner's blue lines): out to the east edge.
		Extend = {
			at(945, 382), at(968, 382), at(1001, 395), at(1031, 417), at(1065, 429), at(1096, 439),
			at(1128, 441), at(1162, 438), at(1183, 432), at(1210, 432), at(1210, 1006),
			at(1174, 1006), at(1121, 1009), at(1047, 1008), at(977, 977), at(906, 940), at(832, 944),
			at(760, 940), at(686, 896), at(633, 833), at(860, 640),
		},
		MeleeDamageMultiplier = 1,
		Blurb = "Raiders of the badlands. Best at stealing.",
	},
}

-- Can't join a faction that already has this many more players than the smallest one.
Config.Balance = {
	MaxFactionLead = 2,
	UnderdogGatherBonus = 0.25, -- smallest faction gathers 25% faster
	DefenderDamageReduction = 0.15, -- take 15% less damage in your own faction's area
}

---------------------------------------------------------------------------
-- Map layout (all sizes in studs; the ground's top surface is at Y = 0)
---------------------------------------------------------------------------

Config.Map = {
	Layout = LAYOUT, -- "Classic" or "Coastal" (see the top of this file)
	GroundSize = 2400 * MAP_SCALE,
	Scale = MAP_SCALE, -- positions in Landscape and here are on a ±1200 grid times this
	-- The edges of the map (studs). The classic map is square round the town;
	-- the coastal map is taller than it is wide (it has a southern sea).
	Bounds = { MinX = -1200 * MAP_SCALE, MaxX = 1200 * MAP_SCALE, MinZ = -1200 * MAP_SCALE, MaxZ = 1200 * MAP_SCALE },
	-- No-fighting zones besides the Trading Post (the coastal map's wharf).
	-- Each is { Name, Center, Radius }.
	SafeZones = {},
	-- Wharves and docks on the coast (coastal map only; boats come later).
	Wharves = {},
	-- The Trading Post: the neutral no-fighting town in the middle. Everything
	-- within this many studs of the centre is safe. The town itself (a main
	-- street running east to west) is laid out in Shared/Town.
	TownRadius = 140,
	FactionCampRadius = 35, -- no bases inside a faction's own spawn camp
	BorderMarkerSpacing = 40, -- studs between the themed markers round each faction's home area
	-- Bump this whenever the map layout changes. A map saved in the place file
	-- with an older number is thrown away and rebuilt when the game starts
	-- (unless you tick KeepCustomMap on Workspace > Map). This is the classic
	-- map's number; the coastal map has its own at the bottom of this file.
	-- A saved map built for the other layout is always rebuilt.
	LayoutVersion = 11,
	-- Bump to swap the scenery, town and camp decorations on a map that is kept
	-- (KeepCustomMap ticked) without rebuilding the ground.
	SceneryVersion = 3,
	-- The invisible walls round the map's edge (MapBuilder) and the server's
	-- safety net behind them (Server/EdgeGuard). Roblox parts can't be longer
	-- than 2,048 studs, so each side is built from several pieces that overlap
	-- at the corners. Bump Version to swap them on a saved map by themselves.
	EdgeWalls = {
		Version = 1,
		Top = 800, -- well above the highest mountain at the edge (about 170)
		Bottom = -150, -- well below the deepest sea floor (about -38)
		Thickness = 8,
		PieceLength = 1800,
	},
	-- Anyone found past the edge (or fallen under the map) is put back inside,
	-- this far in from the edge, on top of the ground or water.
	EdgeGuard = {
		CheckEvery = 0.5, -- seconds
		Slack = 6, -- studs past the edge allowed before it steps in
		Inset = 24, -- put back this far inside the edge
		LowestY = -120, -- below this counts as fallen under the map
	},
	-- Where each faction's home area is, and its shape, is in Config.Factions and Shared/Landscape.
}

---------------------------------------------------------------------------
-- Store models (Shared/Assets): the models the place owner added in Studio, kept in
-- ReplicatedStorage > Assets and copied wherever they're needed.
---------------------------------------------------------------------------

Config.Assets = {
	-- How each model sits once copied. Yaw/Pitch/Roll (degrees) turn it so its
	-- front faces -Z and it stands upright; Scale resizes it (1 = as it is in the
	-- folder); Length instead scales it so its longest side is that many studs;
	-- Sink pushes it into the ground a little so it doesn't float on slopes.
	Models = {
		-- scenery (sizes as the place owner set them in Studio)
		Cactuses = { Sink = 0.3 },
		DesertCactus = { Sink = 0.4 },
		SpikeCactus = { Sink = 0.2 },
		DesertRock = { Scale = 0.6, Sink = 1 }, -- the model is a big 27 x 32 formation
		Tumbleweed = { Sink = 0.3 },
		Wheat = { Sink = 0.05 },
		-- trees (all choppable). The pines are 30-65 studs tall as the place owner made them.
		PrairieOak = { Sink = 0.5 },
		TallSpruce = { Sink = 0.5 },
		MediumSpruce = { Sink = 0.5 },
		ShortSpruce = { Sink = 0.5 },
		FatSpruce = { Sink = 0.5 },
		-- town and camps
		Campfire = {},
		-- The place owner's fences, hay wagon and hay bales (Server/Props, sizes as made)
		PicketFence = { Sink = 0.3 },
		DarkFence = { Sink = 0.3 },
		StickFence = { Sink = 0.3 },
		HayWagon = { Sink = 0.2 },
		HayBale = { Sink = 0.1 },
		Crates = {},
		HitchingPost = { Yaw = 90 }, -- the rail runs along X once placed
		-- Warrior base teepees (Config.Bases.WarriorTeepees), sized so their doors
		-- fit a player. Turn them with Yaw if a door faces the wrong way (the door
		-- should face -Z). WalkThrough: a single mesh can't have a real doorway,
		-- so its walls don't block anyone and you can walk in.
		SmallTeepee = { Scale = 2, WalkThrough = true },
		Teepee = { Scale = 1.5, Sink = 1.8 }, -- built from panels with a real doorway; also the Warriors' camp teepees
		OpenTeepee = { Scale = 1.25, WalkThrough = true },
		LargeTeepee = { Yaw = -90, Scale = 0.8, Sink = 3.2 }, -- a whole lodge with lamps inside; door on its -X side as made
		-- items
		Dynamite = { Length = 1.4 },
		Pickaxe = { Length = 3.2 }, -- head at the top (+Y)
		-- animals: head towards -Z. Rig maps each leg/neck/tail joint the walk
		-- animation moves to a Bone name, or to the name of the part a Motor6D moves.
		Deer = { Yaw = 90, Length = 7 }, -- not rigged yet: it slides along
		Buffalo = {
			Yaw = -90,
			Length = 12.5,
			Rig = {
				FrontLeftHip = "FrontUpper.L", FrontLeftKnee = "FrontLower.L",
				FrontRightHip = "FrontUpper.R", FrontRightKnee = "FrontLower.R",
				HindLeftHip = "HindUpper.L", HindLeftKnee = "HindLower.L",
				HindRightHip = "HindUpper.R", HindRightKnee = "HindLower.R",
				NeckJoint = "Neck", TailJoint = "Tail1",
			},
		},
		Horse = {
			-- the store horse's parts are named oddly: each knee joint moves the part named here
			Rig = {
				FrontLeftHip = "LFleg1", FrontLeftKnee = "RFLeg2",
				FrontRightHip = "RFLeg1", FrontRightKnee = "LFLeg2",
				HindLeftHip = "LBLEG1", HindLeftKnee = "BLLeg2",
				HindRightHip = "RBLeg1", HindRightKnee = "BRLeg2",
				NeckJoint = "neck", TailJoint = "tail",
			},
		},
		-- gun skins: muzzle towards -Z. Each is stretched to the length of the
		-- gun it replaces. SightLine: how high the top of the barrel is above
		-- the model's lowest point (studs, as the place owner's model is) - it's lined up
		-- with the gun's sights so it sits right in the hand and when aiming.
		-- Offset (studs, x y z) nudges it further.
		Revolver = { Yaw = 90 },
		Repeater = { Yaw = 90, SightLine = 0.77 },
		WinchesterRepeater = { Yaw = 180 }, -- not used yet
		Shotgun = { Yaw = -90, SightLine = 0.53 }, -- the top of the barrel under the bead
		DoubleBarrelShotgun = { Yaw = 180, SightLine = 2.0 }, -- its stock is tilted, so the model is much taller than the barrels
	},

	-- Which store model each gun wears (WeaponLooks). Remove a line to go back
	-- to the block gun.
	WeaponSkins = {
		SixShooter = "SingleAction", -- was the "Revolver" store model
		Rifle = "Repeater",
		Shotgun = "Shotgun",
		DoubleBarrel = "DoubleBarrelShotgun",
		Winchester = "Winchester",
		Sharps = "Sharps",
		RollingBlock = "RollingBlock",
		LeMat = "LeMat",
		Dragoon = "Dragoon",
	},
	-- Skins for the Blender guns (assets/guns). Tier 1 is the craftable gun
	-- (the texture that comes inside its .fbx); tiers 2 and 3 are bought later.
	-- Paste each uploaded image's id as "rbxassetid://<id>"; empty = not
	-- uploaded yet (the gun keeps its tier 1 look). Admin: gunskin <weapon> <1-3>.
	GunSkins = {
		TierNames = { "Standard", "Nickel & Ivory", "Gilded" },
		Images = {
			SingleAction = { [1] = "", [2] = "", [3] = "" },
			Winchester = { [1] = "", [2] = "", [3] = "" },
			Sharps = { [1] = "", [2] = "", [3] = "" },
			RollingBlock = { [1] = "", [2] = "", [3] = "" },
			LeMat = { [1] = "", [2] = "", [3] = "" },
			Dragoon = { [1] = "", [2] = "", [3] = "" },
		},
	},
	-- Guns whose block iron sights stay visible over the store model.
	ShowSights = { Rifle = true },

	-- Scattered scenery (MapBuilder). Spots is how many random spots are tried
	-- (times the map scale); each spot rolls once on its biome's list below and
	-- whatever chance is left over leaves the spot empty.
	Scenery = {
		Spots = 1000,
		Biomes = {
			Desert = {
				{ Name = "DesertCactus", Chance = 0.38 },
				{ Name = "SpikeCactus", Chance = 0.10 }, -- 56 pieces each, so not too many
				{ Name = "Cactuses", Chance = 0.10 },
				{ Name = "Tumbleweed", Chance = 0.16 },
				{ Name = "DesertRock", Chance = 0.04 }, -- sparingly, more rock models will come later
				{ Name = "DesertRock", Chance = 0.012, Scale = 2 }, -- a few big ones, twice the size
			},
			Badlands = {
				{ Name = "DesertCactus", Chance = 0.15 },
				{ Name = "SpikeCactus", Chance = 0.05 },
				{ Name = "Cactuses", Chance = 0.06 },
				{ Name = "Tumbleweed", Chance = 0.16 },
				{ Name = "DesertRock", Chance = 0.06 },
				{ Name = "DesertRock", Chance = 0.015, Scale = 2 },
			},
			Scrub = { -- sagebrush flats
				{ Name = "Tumbleweed", Chance = 0.16 },
				{ Name = "Wheat", Chance = 0.10, Patch = { 4, 8 }, Radius = 5 },
			},
			Prairie = {
				{ Name = "Wheat", Chance = 0.16, Patch = { 4, 9 }, Radius = 6 },
				{ Name = "Tumbleweed", Chance = 0.03 }, -- only now and then
				-- trees: lone oaks and little stands of spruce
				{ Name = "PrairieOak", Chance = 0.12 },
				{ Name = "PrairieOak", Chance = 0.04, Patch = { 2, 3 }, Radius = 30 },
				{ Name = "TallSpruce", Chance = 0.05, Patch = { 2, 5 }, Radius = 28 },
				{ Name = "MediumSpruce", Chance = 0.04, Patch = { 2, 4 }, Radius = 28 },
				{ Name = "ShortSpruce", Chance = 0.04, Patch = { 1, 3 }, Radius = 25 },
				{ Name = "FatSpruce", Chance = 0.03, Patch = { 1, 3 }, Radius = 30 },
			},
			-- Forest: see Forest below. Mountains: nothing.
		},
		-- Per model: size range (times its Config.Assets.Models size), how far it
		-- may lean (degrees), whether it blocks players and bullets, and shadows.
		Props = {
			DesertCactus = { MinScale = 0.85, MaxScale = 1.2, Solid = true },
			SpikeCactus = { MinScale = 0.85, MaxScale = 1.2, Solid = true },
			Cactuses = { MinScale = 0.9, MaxScale = 1.1, Solid = true },
			DesertRock = { MinScale = 0.7, MaxScale = 1.4, Tilt = 8, Solid = true },
			Tumbleweed = { MinScale = 0.8, MaxScale = 1.2, Tilt = 20, Shadow = false },
			Wheat = { MinScale = 0.85, MaxScale = 1.15, Tilt = 6, Shadow = false },
			-- Tree = choppable (LumberService), Room = studs kept clear around it
			PrairieOak = { MinScale = 0.85, MaxScale = 1.2, Solid = true, Tree = true, Room = 14 },
			TallSpruce = { MinScale = 0.85, MaxScale = 1.2, Solid = true, Tree = true, Room = 6 },
			MediumSpruce = { MinScale = 0.85, MaxScale = 1.2, Solid = true, Tree = true, Room = 8 },
			ShortSpruce = { MinScale = 0.85, MaxScale = 1.15, Solid = true, Tree = true, Room = 8 },
			FatSpruce = { MinScale = 0.85, MaxScale = 1.15, Solid = true, Tree = true, Room = 10 },
		},

		-- The pine forest: the place owner's grey and red pines on a jittered grid, every
		-- Spacing studs, with the odd clearing (Clearings: 0 none .. 1 lots) and
		-- the Warriors' trails (Landscape.ForestTrails) kept clear.
		Forest = {
			Trees = {
				"GreyPine1", "GreyPine2", "GreyPine3", "GreyPine4", "GreyPine5",
				"RedPine1", "RedPine2", "RedPine3", "RedPine4", "RedPine5", "RedPine6",
			},
			Spacing = 30,
			Fill = 0.85, -- share of grid spots that get a tree
			Clearings = 0.3,
			MinScale = 0.8,
			MaxScale = 1.15,
			TrailClearance = 9, -- studs from the trail's middle to the nearest trunk
		},

		-- One big wheat field on the prairie (south of the river, west of the
		-- settlers' valley). Size is X by Z studs; a stalk every Spacing studs.
		WheatField = {
			Center = at(-560, 190),
			Size = Vector3.new(170, 0, 120),
			Spacing = 3.2,
			Yaw = 20, -- degrees the rows are turned
		},
	},

	-- The place owner's fences, hay wagon and hay bales (Server/Props).
	Farm = {
		Overlap = 0.04, -- share of a fence piece laid over the next one, so the end posts meet
		FallbackLength = 8, -- studs per fence piece when the model is missing (post and rail)
		-- which fence each faction uses (camp decorations and the tier 7 base fence)
		Fences = { Settlers = "PicketFence", Warriors = "StickFence", Outlaws = "DarkFence" },
		Paddock = "DarkFence", -- round the barns
		-- Farmsteads out on the open farm land: a barn, a paddock fence on two
		-- sides, the hay wagon and a stack of bales. Count is times the map scale.
		Farmsteads = 6,
		FarmBiomes = { "Prairie", "WheatSea" },
		-- loose hay bales and stacks dropped in the wheat (wheat sea and the big field)
		WheatBales = 10,
		-- the faction camps
		SettlerFences = 8, -- picket fence runs, each 2 to 4 pieces
		SettlerWagons = 2, -- hay wagons parked by the barns
		SettlerHay = 10, -- bale stacks
		BraveCorral = { Distance = 55, Radius = 14 }, -- stick-fence horse pen beside the camp
		OutlawFences = true, -- a short darkwood fence off the side of each hideout shack
	},
}

---------------------------------------------------------------------------
-- Lumber (LumberService)
---------------------------------------------------------------------------

Config.Lumber = {
	-- Standing trees: walk up to one with an axe and press E. You swing at it
	-- for ChopSeconds (walk away or put the axe away to stop), it falls, and a
	-- stump is left. The tree grows back TreeRegrowSeconds later.
	TreeTag = "ChoppableTree", -- MapBuilder tags every living tree Model with this
	CustomTreeFolder = "ChoppableTrees", -- Workspace folder for trees placed by hand in Studio; they get tagged at startup
	ToolWeapon = "Axe", -- the weapon you need to own to chop
	ChopSeconds = 35,
	ChopYield = 1,
	SwingSeconds = 1.1, -- one swing of the chop animation (wood chips fly each swing)
	ChopReach = 10, -- how close to the trunk you have to stand
	FallSeconds = 1.8, -- the tree tipping over
	FallenStaySeconds = 4, -- the fallen tree lies there this long, then goes
	TreeRegrowSeconds = 300, -- 5 minutes

	-- Fallen dead trees: semi-rare logs in the desert and the sagebrush flats.
	-- No axe needed: press E, gather for FallenTreeSeconds, get 1 lumber. The
	-- log is used up and a new one turns up somewhere else later. There are only
	-- a few on the map at once: enough to get started, not to live off.
	FallenTreeCount = 10,
	FallenTreeBiomes = { "Desert", "Scrub" }, -- Scrub is the sagebrush flats
	FallenTreeSeconds = 60,
	FallenTreeYield = 1,
	FallenTreeRespawnSeconds = 360, -- a new log turns up somewhere else 6 minutes later
}

-- The progress bar shows for any action that takes longer than this.
Config.ProgressBarMinSeconds = 2

---------------------------------------------------------------------------
-- Gathering
---------------------------------------------------------------------------

Config.Gathering = {
	-- Gold rocks: only in the south-west quarter of the map: along the south bank
	-- of the river there, a few in Settler Valley and the rich vein.
	-- Mining: press E with a pickaxe and you keep striking the rock. Each strike
	-- (every 1.2 s) gives 1 gold, so a full rock (100 gold) takes 100 strikes =
	-- 2 minutes. Rich rocks give 2 per strike: 100 gold in 1 minute.
	-- An empty rock fills up again an hour later.
	GoldRiverNodes = 9,
	GoldSettlerNodes = 3,
	GoldPerRock = 100,
	StrikeSeconds = 1.2,
	GoldPerStrike = 1,
	RockRefillSeconds = 3600,
	MineReach = 9, -- you stop mining if you walk further than this from the rock
	GoldRiverBankDistance = { 30, 90 }, -- how far from the water's edge
	-- Powder kegs (Outlaws hold E to take powder): mostly in the badlands
	PowderKegs = 10,
	PowderKegsInBadlands = 0.8, -- the rest go in the desert and sagebrush
	PowderKegYield = 5, -- one take empties a pile; it vanishes...
	PowderKegRespawnSeconds = 180, -- ...and a new pile turns up somewhere else 3 minutes later
	-- Small gold pieces along and in the river: pick up with bare hands for 1 gold
	GoldPieces = 100,
	GoldPieceYield = 1,
	GoldPieceRespawnSeconds = 300, -- each spot gets a new piece 5 minutes after pickup
	GoldPiecesInWater = 0.6, -- the rest lie on the muddy bank right at the water's edge
	GoldPieceBankDistance = 4, -- how far from the water's edge (the mud strip, not the grass)
	GoldPiecePickupSeconds = 3, -- press once: you kneel and pick it up
	PromptHoldSeconds = 1.2,
	YieldPerGather = 2,
	UsesBeforeDepleted = 5,
	NodeRespawnSeconds = 45,

	-- Game animals: shoot or stab them for meat and hides.
	-- Spawn areas are named by biome (keys of Landscape.Biomes) or by a named
	-- hill, so they follow the map if it's resized.
	-- Deer: mostly in the forest, some on the prairie and sagebrush flats.
	Deer = 22,
	DeerSpawnShare = { Forest = 0.65, Prairie = 0.2, Scrub = 0.15 }, -- fraction of Deer in each biome
	DeerHealth = 30,
	DeerDrops = { Meat = 1, Hide = 1 },
	-- Buffalo: mostly around Buffalo Hills, a few herds elsewhere on the
	-- prairie and sagebrush flats. BuffaloHerds are the two fixed big herds by
	-- Buffalo Hills (flat ground is kept clear for them).
	BuffaloHerds = { at(60, -640), at(-330, -420) },
	BuffaloPerHerd = 4,
	BuffaloHillsName = "Buffalo Hills", -- a hill in Landscape.Hills
	BuffaloExtraHerds = {
		-- Near = a named hill: the herd lands within Within (x map scale) of it, off its slopes
		{ Near = "Buffalo Hills", Within = 220, Count = 1, Size = 4 },
		{ Biome = "Prairie", Count = 1, Size = 3 },
		{ Biome = "Scrub", Count = 1, Size = 3 },
	},
	BuffaloHealth = 120, -- big and tough
	BuffaloScale = 1.15, -- size multiplier for the buffalo model
	BuffaloDrops = { Meat = 2, Hide = 2 },
	AnimalRespawnSeconds = 30,
	AnimalWanderRadius = 30,
	-- Running away. Players walk at Config.WalkSpeed (32); the slowest horse
	-- (Common) is 1.5x that (48).
	AnimalWalkSpeed = 6,
	DeerRunSpeed = 40, -- faster than a player on foot, slower than any horse
	BuffaloRunSpeed = 28, -- slightly slower than a player on foot
	DeerSightRange = 90, -- deer bolt when a non-Warrior player comes this close
	BuffaloSightRange = 50,
	-- Animals with no player (any faction) this close stand still and only
	-- check about once a second, to save the server work. Keep it well above
	-- the sight ranges so animals are always awake before anyone can scare them.
	AnimalWakeRange = 400,
	AnimalSleepCheckSeconds = 1,
	FleeSeconds = 4, -- keeps running this long after the last scare
	ShotFleeSeconds = 6, -- after being hit (by anyone, Warriors too)
	FleeLeash = 220, -- won't run further than this from home; curves back instead
	-- A shot buffalo may turn and charge whoever hit it
	BuffaloChargeChance = 0.5,
	BuffaloChargeSpeed = 30, -- still a touch slower than a player on foot, so you can get away
	BuffaloChargeSeconds = 10, -- gives up after this and runs off
	BuffaloHitRange = 8,
	BuffaloHitCooldown = 1.5,
	-- Each hit takes this share of a player's max health: 4 hits kill from
	-- full (3 leave about a fifth, allowing for natural healing).
	BuffaloHitShare = 0.27,

	-- Contested rich gold vein on the south bank gives double
	RichMultiplier = 2,
	RichGoldNodes = 4,
	GoldVein = at(-300, 60),
	-- River gold rocks only turn up on the river bank inside this box (studs),
	-- on the Settlers' side of the river and outside their valley.
	GoldBankArea = { MinX = -math.huge, MaxX = 0, MinZ = 0, MaxZ = math.huge },
	-- Powder depots: small piles scattered mostly around the badlands
	PowderDepotSpots = { at(300, 500), at(600, 300), at(160, 860), at(560, 940), at(1060, 90) },
	PowderDepotYield = 1,
	-- Fixed gold rocks (on top of the river and Settler Valley ones), placed by
	-- the place owner on the map: five up in and by the Granite Mountains, three along the river.
	GoldRockSpots = {
		at(98, -1161), at(-254, -1077), at(611, -1038), at(469, -971), at(642, -714),
		at(113, -449), at(-204, -83), at(-564, 65), -- (the last three sit on the river bank, just out of the water)
	},
}

---------------------------------------------------------------------------
-- Weapons (no ammo system, per the design doc)
---------------------------------------------------------------------------

Config.Weapons = {
	-- Starter weapons (everyone gets these, they can't be looted)
	Knife = {
		DisplayName = "Knife",
		Kind = "Melee",
		Damage = 20,
		Range = 8,
		Cooldown = 0.45,
	},
	Bow = {
		DisplayName = "Bow",
		Kind = "Ranged",
		Damage = 38,
		Range = 300,
		Cooldown = 1.3,
		SpreadDegrees = 1.5, -- quiet, but hard to aim
		TracerColor = Color3.fromRGB(150, 110, 70),
		TracerThickness = 0.15,
	},
	-- The Single Action (Colt-style revolver) is the base gun. Its id stays
	-- "SixShooter" so saves, NPC guns and admin commands keep working.
	SixShooter = {
		DisplayName = "Single Action",
		Kind = "Ranged",
		Model = "SingleAction", -- Blender model measurements (GunModels)
		Action = "Hammer", -- thumb the hammer back between shots
		Damage = 16,
		Range = 160,
		-- Damage falls off gradually: full damage up to FalloffStart studs, then
		-- shrinks steadily to MinDamageFraction of it at FalloffEnd (and beyond)
		FalloffStart = 70,
		FalloffEnd = 120,
		MinDamageFraction = 0.45,
		-- 6 shots, then a reload (no ammo to carry, just the wait)
		MagazineSize = 6,
		ReloadSeconds = 2,
		Cooldown = 0.6, -- the wait while the hammer is cocked for the next shot
		SpreadDegrees = 0.6, -- quick at mid range
		TracerColor = Color3.fromRGB(255, 230, 140),
	},

	-- Craftable weapons. CraftableBy = which factions can CRAFT it
	-- (anyone can use one they pick up). RequiresTier = base tier needed to craft.
	Tomahawk = {
		DisplayName = "Tomahawk",
		Kind = "Melee",
		Damage = 30,
		Range = 8,
		Cooldown = 0.8,
		-- Click further away than melee range to throw it
		Throw = { Damage = 35, Range = 90, Cooldown = 2.5 },
		TracerColor = Color3.fromRGB(120, 90, 60),
		TracerThickness = 0.3,
		CraftableBy = { "Warriors" },
		CraftCost = { Gold = 15, Meat = 8, Hide = 8, Gunpowder = 15 },
		RequiresTier = 1,
	},
	Spear = {
		DisplayName = "Spear",
		Kind = "Melee",
		Damage = 26,
		Range = 12, -- has reach
		Cooldown = 0.9,
		Throw = { Damage = 42, Range = 110, Cooldown = 3 },
		TracerColor = Color3.fromRGB(140, 110, 70),
		TracerThickness = 0.25,
		CraftableBy = { "Warriors" },
		CraftCost = { Gold = 20, Meat = 10, Hide = 10, Gunpowder = 20 },
		RequiresTier = 1,
	},
	Axe = {
		DisplayName = "Axe",
		Kind = "Melee",
		Damage = 34, -- hits hard up close
		Range = 8,
		Cooldown = 1,
		CraftableBy = { "Settlers" },
		CraftCost = { Gold = 15, Meat = 8, Hide = 8, Gunpowder = 15 },
		RequiresTier = 1,
	},
	Shotgun = {
		DisplayName = "Shotgun",
		Kind = "Ranged",
		Damage = 9, -- per pellet
		Pellets = 6, -- devastating up close
		Range = 45,
		MagazineSize = 4, -- pumped between shots, reload after 4
		ReloadSeconds = 2.8,
		Cooldown = 1.2,
		SpreadDegrees = 6,
		TracerColor = Color3.fromRGB(255, 210, 120),
		CraftableBy = { "Outlaws" },
		CraftCost = { Gold = 25, Meat = 13, Hide = 13, Gunpowder = 25 },
		RequiresTier = 1,
	},
	DoubleBarrel = {
		DisplayName = "Double-barrel",
		Kind = "Ranged",
		Damage = 10, -- per pellet
		Pellets = 7, -- hits harder than the pump shotgun, up close
		Range = 40,
		MagazineSize = 2, -- both barrels, then break it open and reload
		ReloadSeconds = 2.4,
		Cooldown = 0.45, -- the second barrel follows quickly
		SpreadDegrees = 7,
		TracerColor = Color3.fromRGB(255, 210, 120),
		CraftableBy = { "Settlers", "Outlaws" },
		CraftCost = { Gold = 30, Meat = 15, Hide = 15, Gunpowder = 30 },
		RequiresTier = 2,
	},
	Rifle = {
		DisplayName = "Rifle",
		Kind = "Ranged",
		Damage = 45, -- almost 3x the six-shooter
		Range = 450, -- slow, but long range
		FalloffStart = 180, -- keeps full damage much further out than the six-shooter
		FalloffEnd = 450,
		MinDamageFraction = 0.55,
		MagazineSize = 5, -- bolt worked between shots, reload after 5
		ReloadSeconds = 2.6,
		Cooldown = 1.8,
		SpreadDegrees = 0.2,
		TracerColor = Color3.fromRGB(255, 245, 200),
		CraftableBy = { "Warriors", "Settlers", "Outlaws" },
		CraftCost = { Gold = 30, Meat = 15, Hide = 15, Gunpowder = 30 },
		RequiresTier = 2,
	},

	-- The Blender guns (assets/guns). Model = their measurements in GunModels
	-- (sights, moving parts); the look comes from the store model named in
	-- Config.Assets.WeaponSkins, and its skin tier from Config.Assets.GunSkins.
	-- Action = how it's worked between shots and on reload (CombatAnimation):
	--   Hammer: revolver, thumb the hammer back.  Lever: lever-action repeater.
	--   FallingBlock / RollingBlock: single-shot breech-loaders, reloaded after every shot.
	Winchester = {
		DisplayName = "Winchester",
		Kind = "Ranged",
		Model = "Winchester",
		Action = "Lever",
		Damage = 28,
		Range = 350,
		FalloffStart = 120,
		FalloffEnd = 300,
		MinDamageFraction = 0.5,
		MagazineSize = 8, -- rounds pushed in through the side gate one at a time
		ReloadSeconds = 3.4,
		Cooldown = 0.75, -- working the lever
		SpreadDegrees = 0.35,
		TracerColor = Color3.fromRGB(255, 240, 180),
		CraftableBy = { "Warriors", "Settlers", "Outlaws" },
		CraftCost = { Gold = 40, Meat = 20, Hide = 20, Gunpowder = 40 },
		RequiresTier = 3,
	},
	-- Snipers: one round at a time, hit very hard and very far. Scopes come later
	-- (Attachments lists what can be fitted; GunModels has the ScopeMount spot).
	Sharps = {
		DisplayName = "Sharps Rifle",
		Kind = "Ranged",
		Model = "Sharps",
		Action = "FallingBlock",
		Sniper = true,
		Attachments = { "Scope" },
		Damage = 85,
		Range = 700,
		FalloffStart = 350,
		FalloffEnd = 700,
		MinDamageFraction = 0.7,
		MagazineSize = 1, -- reload after every shot
		ReloadSeconds = 2.4,
		Cooldown = 0.5,
		SpreadDegrees = 0.1,
		TracerColor = Color3.fromRGB(255, 250, 220),
		CraftableBy = { "Warriors", "Settlers" },
		CraftCost = { Gold = 60, Meat = 30, Hide = 30, Gunpowder = 60 },
		RequiresTier = 4,
	},
	RollingBlock = {
		DisplayName = "Rolling Block",
		Kind = "Ranged",
		Model = "RollingBlock",
		Action = "RollingBlock",
		Sniper = true,
		Attachments = { "Scope" },
		Damage = 80, -- a touch lighter than the Sharps, but quicker to reload
		Range = 700,
		FalloffStart = 350,
		FalloffEnd = 700,
		MinDamageFraction = 0.7,
		MagazineSize = 1,
		ReloadSeconds = 2.0,
		Cooldown = 0.5,
		SpreadDegrees = 0.12,
		TracerColor = Color3.fromRGB(255, 250, 220),
		CraftableBy = { "Warriors", "Outlaws" },
		CraftCost = { Gold = 60, Meat = 30, Hide = 30, Gunpowder = 60 },
		RequiresTier = 4,
	},
	LeMat = {
		DisplayName = "LeMat Revolver",
		Kind = "Ranged",
		Model = "LeMat",
		Action = "Hammer",
		Damage = 5, -- per pellet
		Pellets = 5, -- 25 if they all hit
		Range = 120,
		FalloffStart = 55, -- drops off a little sooner than the Single Action (70 / 120)
		FalloffEnd = 105,
		MinDamageFraction = 0.45,
		MagazineSize = 9, -- the LeMat's big nine-shot cylinder
		ReloadSeconds = 3,
		Cooldown = 0.75,
		SpreadDegrees = 1.8, -- a tight spread
		TracerColor = Color3.fromRGB(255, 220, 130),
		CraftableBy = { "Settlers", "Outlaws" },
		CraftCost = { Gold = 35, Meat = 18, Hide = 18, Gunpowder = 35 },
		RequiresTier = 3,
	},
	Dragoon = {
		DisplayName = "Dragoon",
		Kind = "Ranged",
		Model = "Dragoon",
		Action = "Hammer",
		Damage = 34, -- heavy and powerful, about twice the Single Action
		Range = 180,
		FalloffStart = 80,
		FalloffEnd = 150,
		MinDamageFraction = 0.5,
		MagazineSize = 6,
		ReloadSeconds = 3,
		Cooldown = 1.1, -- slow: a big hammer to haul back
		SpreadDegrees = 0.8,
		TracerColor = Color3.fromRGB(255, 225, 135),
		CraftableBy = { "Settlers", "Outlaws" },
		CraftCost = { Gold = 40, Meat = 20, Hide = 20, Gunpowder = 40 },
		RequiresTier = 3,
	},
}

-- Order weapons are listed in the Weapons menu
Config.CraftableWeaponOrder = {
	"Tomahawk", "Spear", "Axe", "Shotgun", "DoubleBarrel", "Rifle",
	"LeMat", "Dragoon", "Winchester", "Sharps", "RollingBlock",
}

-- Upgrading your base to tier 2 gives you your faction's signature weapon for free
Config.TierRewards = {
	[2] = { Warriors = "Tomahawk", Settlers = "Axe", Outlaws = "Shotgun" },
}

Config.Combat = {
	RespawnSeconds = 5,
	KillLootFraction = 0.2, -- when you go down, 20% of each resource drops in a loot bag
	LootBagSeconds = 120, -- loot bags disappear after 2 minutes
	KillCreditSeconds = 10, -- you get the kill if you hit them in the last 10 seconds
}

---------------------------------------------------------------------------
-- Mine plots and the pickaxe
---------------------------------------------------------------------------

-- Mine plots: two patches of hill country near Settler Valley (one just
-- across the river, one to the south-east) with flat pads cut into the hills.
-- What a mine costs and makes is in Config.Properties.Mine below.
Config.Mines = {
	Areas = {
		-- across the river from Settler Valley (north bank), the bigger one
		{ Key = "NorthDiggings", Name = "North Diggings", Center = at(-1000, 160), Radius = 95 * MAP_SCALE, Plots = 6, Hills = 7 },
		-- out in the hill country south-east of the valley
		{ Key = "SouthEastDiggings", Name = "South-East Diggings", Center = at(-640, 930), Radius = 90 * MAP_SCALE, Plots = 4, Hills = 7 },
		-- two lone mines tucked into the Granite Mountains, out of sight of each other.
		-- Lone = one plot cut into the mountainside at the head of a narrow ravine, no hill cluster;
		-- Facing points into the slope (the ravine runs the other way, out to the foothills).
		{ Key = "EastMountainMine", Name = "Eagle Rock Mine", Center = at(470, -1070), Lone = true, Facing = Vector3.new(0, 0, -1), Plots = 1, Hills = 0, Radius = 18 * MAP_SCALE },
		{ Key = "WestMountainMine", Name = "Lost Cabin Mine", Center = at(-380, -1070), Lone = true, Facing = Vector3.new(0, 0, -1), Plots = 1, Hills = 0, Radius = 18 * MAP_SCALE },
	},
	PlotRadius = 9, -- flat pad for each mine
	LoneTrailLength = 70 * MAP_SCALE, -- a lone mountain mine is reached up a narrow ravine this long
}

-- Pickaxe: needed to mine gold rocks (gold pieces by the river don't need one).
-- Settlers get one free when they join; everyone else buys one at the General Store.
Config.Pickaxe = {
	DisplayName = "Pickaxe",
	Cost = { Gold = 10 },
	FreeFor = { Settlers = true },
	-- Sold at the counter in the town's General Store (spot "GeneralStoreCounter" in Shared/Town).
}

---------------------------------------------------------------------------
-- Bases
---------------------------------------------------------------------------

-- Base tiers 1 to 8. Each upgrade costs about twice the last (tier 8 is about
-- 37 hours of play, the whole ladder about 75). Perks listed on a tier carry on
-- to every tier above it.
--   Names            per faction
--   Cost             what upgrading TO this tier costs (tier 1 is free)
--   StashCap         most of EACH resource the base stash holds (enough for the next upgrade)
--   WeaponSlots      how many weapons the stash holds
--   HealPerSecond    the cooking fire heals you this fast near your base (0 = no fire perk)
--   HorseRespawnSeconds  a downed horse is back at your base after this long (nil = Config.Horses)
--   WantedClearSeconds   wanted ends this long after reaching your base (nil = Config.Law)
--   ProcessorSpeed   dirt processor works this many times faster
--   ExtraPropertySlots  more toll booths / traps / mines of each kind you may own
--   DynamiteToBust   sticks of dynamite it takes to bust the base open
--   Upkeep           eaten per day from the base's supply box (nil = no upkeep)
local BASE_TIERS = {
	{
		Names = { Warriors = "Brush shelter", Settlers = "Tent", Outlaws = "Bedroll camp" },
		Cost = nil,
		StashCap = 10,
		WeaponSlots = 1,
		HealPerSecond = 0,
		DynamiteToBust = 1,
	},
	{
		Names = { Warriors = "Lean-to and fire pit", Settlers = "Lean-to and campfire", Outlaws = "Canvas lean-to" },
		Cost = { Gold = 10, Gunpowder = 10, Meat = 5, Hide = 5 },
		StashCap = 40,
		WeaponSlots = 1,
		HealPerSecond = 4,
		DynamiteToBust = 1,
	},
	{
		Names = { Warriors = "Hide tipi", Settlers = "Sod house", Outlaws = "Dugout" },
		Cost = { Gold = 40, Gunpowder = 40, Meat = 20, Hide = 20, Lumber = 10 },
		StashCap = 120,
		WeaponSlots = 2,
		HealPerSecond = 4,
		HorseRespawnSeconds = 30,
		DynamiteToBust = 2,
	},
	{
		Names = { Warriors = "Painted lodge", Settlers = "Log cabin", Outlaws = "Shack hideout" },
		Cost = { Gold = 120, Gunpowder = 120, Meat = 50, Hide = 50, Lumber = 25, Metal = 10 },
		StashCap = 300,
		WeaponSlots = 2,
		HealPerSecond = 6,
		HorseRespawnSeconds = 30,
		DynamiteToBust = 2,
		Upkeep = { Meat = 5, Lumber = 5 },
	},
	{
		Names = { Warriors = "Earth lodge", Settlers = "Homestead farmhouse", Outlaws = "Rustler's cabin" },
		Cost = { Gold = 300, Gunpowder = 300, Meat = 120, Hide = 120, Lumber = 60, Metal = 25 },
		StashCap = 600,
		WeaponSlots = 3,
		HealPerSecond = 6,
		HorseRespawnSeconds = 30,
		WantedClearSeconds = 5 * 60,
		DynamiteToBust = 3,
		Upkeep = { Meat = 10, Lumber = 5 },
	},
	{
		Names = { Warriors = "Lodge circle", Settlers = "Frame house and barn", Outlaws = "Fortified hideout" },
		Cost = { Gold = 600, Gunpowder = 600, Meat = 250, Hide = 250, Lumber = 120, Metal = 50 },
		StashCap = 1200,
		WeaponSlots = 3,
		HealPerSecond = 6,
		HorseRespawnSeconds = 30,
		WantedClearSeconds = 5 * 60,
		ProcessorSpeed = 2,
		DynamiteToBust = 4,
		Upkeep = { Meat = 15, Lumber = 10 },
	},
	{
		Names = { Warriors = "Council lodge", Settlers = "Ranch house", Outlaws = "Robbers' roost" },
		Cost = { Gold = 1200, Gunpowder = 1200, Meat = 500, Hide = 500, Lumber = 200, Metal = 100 },
		StashCap = 2500,
		WeaponSlots = 4,
		HealPerSecond = 8,
		HorseRespawnSeconds = 30,
		WantedClearSeconds = 5 * 60,
		ProcessorSpeed = 2,
		ExtraPropertySlots = 1,
		DynamiteToBust = 5,
		Upkeep = { Meat = 25, Lumber = 15 },
	},
	{
		Names = { Warriors = "Great camp", Settlers = "Cattle baron's estate", Outlaws = "Outlaw stronghold" },
		Cost = { Gold = 2500, Gunpowder = 2500, Meat = 1000, Hide = 1000, Lumber = 350, Metal = 200 },
		StashCap = 5000,
		WeaponSlots = 5,
		HealPerSecond = 8,
		HorseRespawnSeconds = 30,
		WantedClearSeconds = 5 * 60,
		ProcessorSpeed = 2,
		ExtraPropertySlots = 1,
		DynamiteToBust = 6,
		Upkeep = { Meat = 40, Lumber = 20 },
		Capstone = true, -- see Config.Bases.Capstones
	},
}

Config.Bases = {
	Tiers = BASE_TIERS,
	MaxTier = #BASE_TIERS,
	-- Filled in below from Tiers, for older code: TierNames[faction][tier], UpgradeCost[tier]
	TierNames = {},
	UpgradeCost = {},
	-- Land claims: placing a base claims a hexagon around it (ClaimRadius is
	-- centre to corner; every claim is lined up the same way). Nobody else can
	-- place a base whose claim would overlap yours. You can only build inside
	-- BuildRadius (building comes later); ClaimRadius is bigger so there's room
	-- to grow. Bigger claims are bought at the claim sign once your base is
	-- RequiresBaseTier (the admin console can set any claim for testing).
	LandClaim = {
		StartTier = 1,
		Tiers = {
			{ Name = "Homestead", BuildRadius = 27, ClaimRadius = 68, Cost = nil, RequiresBaseTier = 1 },
			{ Name = "Quarter section", BuildRadius = 42, ClaimRadius = 90, Cost = { Gold = 250, Lumber = 40 }, RequiresBaseTier = 4 },
			{ Name = "Half section", BuildRadius = 60, ClaimRadius = 120, Cost = { Gold = 800, Lumber = 120, Metal = 20 }, RequiresBaseTier = 6 },
			{ Name = "Ranch", BuildRadius = 82, ClaimRadius = 158, Cost = { Gold = 2000, Lumber = 250, Metal = 50 }, RequiresBaseTier = 8 },
		},
		StakeSpacing = 10, -- studs between the stakes around the claim
	},
	-- Warriors' teepee at each base tier (the place owner's models). Each upgrade swaps the
	-- old one for the new one; it stands behind the camp, door to the front.
	WarriorTeepees = {
		[2] = "SmallTeepee", [3] = "SmallTeepee",
		[4] = "Teepee", [5] = "Teepee",
		[6] = "OpenTeepee", [7] = "OpenTeepee",
		[8] = "LargeTeepee",
	},
	-- The cooking fire heals you when you're this close to your base
	HealRadius = 16,
	-- How close you must be to your base to use the stash or stock up supplies
	UseRadius = 14,

	-- Upkeep (tier 4 up): the supply box holds this many days of upkeep and comes
	-- full with every upgrade. When it runs dry the perks from tier 3 up pause
	-- (the base works like a tier 2 and the stash is locked) until you stock up.
	-- The base never loses a tier. Upkeep keeps running while you're offline.
	SupplyDays = 7,

	-- Raiding. Another faction plants dynamite on a base (DynamiteToBust sticks
	-- on its tier). Each blast makes the bomber wanted. Damage that isn't
	-- finished within DamageFadeSeconds wears off. A busted base is never
	-- destroyed: other factions can loot it (no wanted level for looting) until
	-- its loot cap is taken, and it can't be dynamited again until the owner repairs it.
	Raid = {
		DamageFadeSeconds = 5 * 60,
		LootHoldSeconds = 3,
		-- Owner online: one busting gives up this share of each stashed resource, plus 1 random stashed weapon
		OnlineLootFraction = 0.10,
		OnlineWeapons = 1,
		-- Owner offline: each looting visit takes this share of the stash as it
		-- was at logout. At most MaxVisits visits, MaxFraction in all, and
		-- MaxWeapons weapons while they're away. All reset when they log back in.
		OfflineVisitFraction = 0.03,
		OfflineMaxVisits = 5,
		OfflineMaxFraction = 0.15,
		OfflineMaxWeapons = 1,
		-- Repair: 5 lumber per tier (at most 20), plus 5 metal from tier 5 up,
		-- paid when you start. The owner can repair any time (even mid-raid,
		-- which shuts the raiders out). It takes RepairSeconds of work; step
		-- away and it picks up where you left off.
		RepairSeconds = 30,
		RepairLumberPerTier = 5,
		RepairLumberMax = 20,
		RepairMetal = 5,
		RepairMetalFromTier = 5,
	},

	-- Tier 8 capstones, one per faction
	Capstones = {
		Warriors = "Corral", -- tame wild horses even when you have one; extras wait in the corral
		Settlers = "SecondProcessor", -- a second dirt processor: two sacks at a time
		Outlaws = "Hideout", -- wanted ends the moment you reach your hideout
	},
	CorralSize = 3, -- horses the Warriors' corral holds besides the one you ride
}
for tier, t in BASE_TIERS do
	for faction, name in t.Names do
		Config.Bases.TierNames[faction] = Config.Bases.TierNames[faction] or {}
		Config.Bases.TierNames[faction][tier] = name
	end
	Config.Bases.UpgradeCost[tier] = t.Cost
end

---------------------------------------------------------------------------
-- Properties: toll booths, game trails and mines (PropertyService)
---------------------------------------------------------------------------

-- Game trail spots for traps (ResourceService places these on each server)
Config.Collectors = {
	GameTrailsPerArea = 10, -- in the Warrior Lands
	RichGameTrails = 2, -- by the buffalo herd in no-man's-land (anyone may dynamite a trap there)
}

-- Times are real time, in seconds. They keep running while you're offline:
-- when you come back, your toll booths, traps and mines catch up on everything
-- they made (and ate) while you were gone, up to their storage limits.
local HOUR = 3600
local DAY = 24 * HOUR

-- Every property works the same way:
--   Cost        what tier 1 costs to buy, and what upgrading to tier 2 costs
--   Produce     { Item, Amount, Every }: makes Amount of Item every Every seconds
--   Storage     most of each Item it holds; it stops making that item when full
--   Upkeep      eaten per day (Meat, Gunpowder). It stops working when any runs out
--   Supplies    most upkeep it can hold (stock it up at the property)
--   StartSupplies  what it comes with when bought or upgraded
--   RepairEvery / RepairCost  it breaks down after this long and stops until repaired
--   ResetEvery  (traps) it springs after this long and stops until reset
Config.Properties = {
	-- Outlaws only. Sites sit beside the wagon trails (Landscape.TollBoothSites).
	TollBooth = {
		DisplayName = "Toll Booth",
		Faction = "Outlaws",
		MaxPerPlayer = 2,
		RequiresBaseTier = 3, -- base tier needed to buy one
		SitesPerRoute = 4, -- for-sale sites along each wagon trail
		Routes = { East = true }, -- only the East trail (the Outlaw side) has sites
		SiteOffset = 13, -- studs from the middle of the trail
		CanDynamite = true,
		Tiers = {
			{
				Name = "Toll booth",
				Cost = { Gold = 200, Meat = 50, Gunpowder = 100, Lumber = 25 },
				Produce = {
					{ Item = "Gunpowder", Amount = 2, Every = HOUR },
					{ Item = "Metal", Amount = 1, Every = HOUR },
					{ Item = "Gold", Amount = 1, Every = 2 * HOUR },
				},
				Storage = { Gunpowder = 100, Metal = 50, Gold = 25 },
				Upkeep = { Meat = 25, Gunpowder = 25 },
				-- holds 25 meat but starts with 50: a grace period after buying
				Supplies = { Gunpowder = 100, Meat = 25 },
				StartSupplies = { Gunpowder = 100, Meat = 50 },
				RepairEvery = 5 * DAY,
				RepairCost = { Gold = 5, Lumber = 2 },
			},
			{
				Name = "Toll house",
				RequiresBaseTier = 5, -- base tier needed for this upgrade
				Cost = { Gold = 500, Meat = 100, Gunpowder = 200, Lumber = 50 }, -- upgrade price
				Produce = {
					{ Item = "Gunpowder", Amount = 5, Every = HOUR },
					{ Item = "Metal", Amount = 2, Every = HOUR },
					{ Item = "Gold", Amount = 1, Every = HOUR },
				},
				Storage = { Gunpowder = 250, Metal = 150, Gold = 50 },
				Upkeep = { Meat = 25, Gunpowder = 25 },
				Supplies = { Gunpowder = 250, Meat = 150 },
				StartSupplies = { Gunpowder = 200, Meat = 100 },
				RepairEvery = 5 * DAY, -- not given for tier 2, same as tier 1
				RepairCost = { Gold = 5, Lumber = 2 },
			},
		},
	},

	-- Anyone can set a trap on a game trail.
	GameTrail = {
		DisplayName = "Game Trap",
		Faction = nil,
		MaxPerPlayer = 3,
		CanDynamite = true,
		-- Collecting: kneel and process each rabbit with a knife
		ProcessSeconds = 15, -- per rabbit
		RabbitGives = { Meat = 1, Hide = 1 },
		Tiers = {
			{
				Name = "Snare trap",
				Cost = { Gold = 50, Hide = 20, Metal = 10, Lumber = 10 },
				Produce = { { Item = "Rabbit", Amount = 1, Every = 30 * 60 } },
				Storage = { Rabbit = 10 },
				ResetEvery = 5 * HOUR,
				RepairEvery = 3 * DAY,
				RepairCost = { Hide = 5, Lumber = 2 },
			},
			{
				Name = "Lean-to trap",
				Cost = { Gold = 50, Hide = 30, Metal = 30, Lumber = 20 }, -- upgrade price
				Produce = { { Item = "Rabbit", Amount = 2, Every = 30 * 60 } },
				Storage = { Rabbit = 48 },
				ResetEvery = 24 * HOUR,
				RepairEvery = 5 * DAY,
				RepairCost = { Hide = 5, Lumber = 5 },
			},
		},
	},

	-- Anyone can buy a mine at the diggings. Another faction can jump its claim.
	Mine = {
		DisplayName = "Mine",
		Faction = nil,
		MaxPerPlayer = 2,
		RequiresBaseTier = 4, -- base tier needed to buy one
		CanDynamite = false,
		JumpHoldSeconds = 8, -- another faction holds the prompt this long to take the mine over
		JumpLootFraction = 1, -- and gets whatever pay dirt is stored in it
		Tiers = {
			{
				Name = "Mining pit",
				Cost = { Gold = 500, Lumber = 20, Meat = 50, Gunpowder = 200 },
				Produce = { { Item = "PayDirt", Amount = 1, Every = 30 * 60 } },
				Storage = { PayDirt = 12 },
				-- no upkeep for tier 1
				RepairEvery = 5 * DAY,
				RepairCost = { Gold = 10, Lumber = 5 },
			},
			{
				Name = "Mine shaft",
				RequiresBaseTier = 6, -- base tier needed for this upgrade
				Cost = { Gold = 1500, Lumber = 50, Meat = 100, Gunpowder = 400 }, -- upgrade price
				Produce = { { Item = "PayDirt", Amount = 2, Every = 30 * 60 } },
				Storage = { PayDirt = 30 },
				Upkeep = { Meat = 25, Gunpowder = 25 },
				-- holds 125 gunpowder but starts with 400: a grace period after upgrading
				Supplies = { Meat = 125, Gunpowder = 125 },
				StartSupplies = { Meat = 100, Gunpowder = 400 },
				RepairEvery = 7 * DAY,
				RepairCost = { Gold = 20, Lumber = 5 },
			},
		},
	},

	-- Shared rules
	OfflineCatchUpMaxSeconds = 30 * DAY,
	AttackerLootFraction = 0.5, -- whoever blows one up takes half of what's stored
	SettlerDynamiteHits = 2, -- Settler-owned ones are tougher: 2 dynamite to wreck
}

-- Dirt processor: an add-on for tier 2 bases. Turns pay dirt into gold.
Config.DirtProcessor = {
	Cost = { Gold = 150, Lumber = 30, Metal = 10 },
	GoldPerBag = 10,
	SecondsPerBag = 5,
}

Config.Dynamite = {
	FuseSeconds = 4,
	PlantHoldSeconds = 1.5,
	-- The blast hurts every player close by (including whoever planted it!).
	-- Full damage at the centre, less towards the edge.
	BlastDamage = 60,
	BlastRadius = 14,
}

---------------------------------------------------------------------------
-- Horses (design doc section 5)
---------------------------------------------------------------------------

-- Everyone's normal walking speed on foot (Roblox's default is 16).
Config.WalkSpeed = 32

-- Mouse cursor on PC (see client CameraLock)
Config.Cursor = {
	-- While the cursor is freed with Alt, it hides after this many seconds of not
	-- moving the mouse, and comes back as soon as you move it.
	IdleHideSeconds = 3,
}

Config.Horses = {
	Breeds = {
		-- Four tiers, slowest/commonest first. SpeedMultiplier is how many times
		-- faster than a person on foot (Config.WalkSpeed); Speed is filled in below.
		-- WildHealth is a wild horse's health, TamedHealth once someone owns it
		-- (players have 100, a rifle shot does 45).
		-- Skin is the uploaded image the store horse wears for this breed
		-- ("rbxassetid://123..."); leave it "" to keep the horse's own photo.
		-- The images are made from the horse's own texture layout (assets/horse-skins).
		Common = {
			DisplayName = "Common horse",
			Tier = 1,
			SpeedMultiplier = 1.5,
			WildHealth = 250,
			TamedHealth = 400,
			Color = Color3.fromRGB(120, 80, 50),
			Skin = "rbxassetid://138250551849117",
		},
		Mustang = {
			DisplayName = "Mustang",
			Tier = 2,
			SpeedMultiplier = 2,
			WildHealth = 350,
			TamedHealth = 550,
			Color = Color3.fromRGB(170, 110, 60),
			Skin = "rbxassetid://109405549089942",
		},
		QuarterHorse = {
			DisplayName = "Quarter Horse",
			Tier = 3,
			SpeedMultiplier = 2.5,
			WildHealth = 450,
			TamedHealth = 750,
			Color = Color3.fromRGB(48, 40, 38), -- glossy black
			Skin = "rbxassetid://70866856947042",
			Rare = true,
		},
		Appaloosa = {
			DisplayName = "Appaloosa",
			Tier = 4,
			SpeedMultiplier = 3,
			WildHealth = 600,
			TamedHealth = 1000,
			Color = Color3.fromRGB(225, 220, 210),
			Skin = "rbxassetid://88956586169053",
			Rare = true,
		},
	},
	-- Slowest to fastest
	BreedOrder = { "Common", "Mustang", "QuarterHorse", "Appaloosa" },
	-- Chances for a wild horse's breed
	WildBreedChances = { Common = 0.5, Mustang = 0.28, QuarterHorse = 0.15, Appaloosa = 0.07 },
	WildHorses = 14,
	WildRespawnSeconds = 45,
	-- Wild horses roam the prairie. Commons anywhere in it, Mustangs only north of
	-- the river, Quarter Horses along the river and lake banks (either side), and
	-- Appaloosas only in the prairie close under the mountains.
	WanderRadius = 40,
	QuarterHorseWaterDistance = 150, -- how close to the water (layout studs) counts as "on the banks"
	AppaloosaMountainDistance = 220, -- how close to the mountains (layout studs) counts as "near"

	TameHoldSeconds = 3,
	WarriorTameHoldSeconds = 1.5, -- Warriors are better at taming
	TameChance = 0.55,
	WarriorTameChance = 0.9,

	StealHoldSeconds = 4,
	OutlawStealHoldSeconds = 2, -- Outlaws steal faster

	-- An owned horse heals slowly once it hasn't been hit for a while
	RegenDelaySeconds = 15,
	RegenPercentPerSecond = 0.02,
	RespawnSeconds = 60, -- a horse that dies comes back at its owner's base
	WhistleCooldownSeconds = 60,

	-- The horse trader in the town's stable sells these (rare breeds are wild-only)
	ForSale = {
		Common = { Gold = 15, Meat = 8, Hide = 8, Gunpowder = 15 },
		Mustang = { Gold = 30, Meat = 15, Hide = 15, Gunpowder = 30 },
	},
	-- ...and buys any horse back at the hitching rail out front, for gold only:
	-- 5 for a Common up to 25 for the rarest.
	SellPrices = {
		Common = { Gold = 5 },
		Mustang = { Gold = 12 },
		QuarterHorse = { Gold = 18 },
		Appaloosa = { Gold = 25 },
	},
	SellDistance = 25, -- your horse has to be this close to the stable's hitching rail
	SellHoldSeconds = 1.5,
	MountedHipHeightBoost = 3.35, -- lifts the rider so the horse's hooves reach the ground
}
for _, breed in Config.Horses.Breeds do
	breed.Speed = Config.WalkSpeed * breed.SpeedMultiplier -- walking speed while riding
end

---------------------------------------------------------------------------
-- The Nitro Express (design doc section 9)
---------------------------------------------------------------------------

Config.Train = {
	IntervalSeconds = 60 * 60, -- runs every hour
	WarningSeconds = 120, -- server-wide warning 2 minutes before
	-- In Studio it comes much sooner so you can test it
	StudioFirstRunSeconds = 45,
	StudioIntervalSeconds = 180,
	StudioWarningSeconds = 15,

	-- The track comes in through a pass in the northern mountains, runs down the
	-- west side of the river, crosses it, swings east past town and leaves through
	-- the desert. Its route is in Shared/Landscape (Landscape.Railway).
	TrackClearance = 14, -- no bases or collectors this close to the rails
	TrackBedHeight = 3, -- the railway runs on a raised gravel embankment this high (sloped sides)
	Speed = 42, -- studs per second: a horse can catch it, running (32) is hard

	Guards = 4, -- spread along the train (tender, both flatcars, caboose)
	GuardHealth = 60,
	GuardDamage = 10,
	GuardRange = 70,
	GuardFireSeconds = 1.6,

	VialsPerTrain = 3,
	CrackHoldSeconds = 4,
}

Config.Nitro = {
	FootSpeed = 20, -- carrying nitroglycerin slows you down (normal walking is 32)
	MountedSpeed = 40, -- and you can't ride at full gallop
	HardFallSpeed = 60, -- landing faster than this sets it off
	BlastDamage = 45, -- hurts anyone close when it goes off
	BlastRadius = 14,
}

-- Dynamite is crafted from nitroglycerin. (Using gunpowder as a second
-- ingredient is a suggestion: the design doc lists it as an open question.)
Config.DynamiteRecipe = { Nitro = 1, Gunpowder = 5, Makes = 2 }

---------------------------------------------------------------------------
-- Wanted level and lawmen (design doc section 10)
---------------------------------------------------------------------------

Config.Law = {
	-- Blowing up a collector or toll booth, robbing the Nitro Express (cracking
	-- its safe), or stealing a horse makes you wanted.
	SpawnDelaySeconds = 30, -- quiet head start before the lawmen show up (no timer on screen)
	BaseTimerSeconds = 10 * 60, -- once you reach your base, wanted ends 10 minutes later
	MaxWantedSeconds = 25 * 60, -- if you never go home, it ends after 25 minutes
	BaseRadius = 20, -- how close counts as "at your base"
	LawmenPerChase = 2,
	SpawnDistance = 300, -- lawmen appear out of sight this far away
	LawmanHorse = "Common", -- they ride common horses, so a better horse can outrun them
	LawmanHealth = 80,
	LawmanSpeed = 38, -- on foot (only if their horse is shot out from under them); mounted they use the horse's speed
	LawmanDamage = 8,
	LawmanRange = 55,
	LawmanFireSeconds = 1.5,
	ReinforceSeconds = 60, -- if you take out the lawmen, more come after this long
	ProvokedSeconds = 10, -- shoot lawmen from inside your base and they fire back this long
}

---------------------------------------------------------------------------
-- Bots (design doc section 6: population balancing)
---------------------------------------------------------------------------

Config.Bots = {
	MinPerFaction = 10, -- bots fill each faction up to this many (real players + bots)
	MaxTotal = 30,
	Names = { Warriors = "Drifter", Settlers = "Deputy", Outlaws = "Drifter" },
	Health = 70, -- a bit weaker than players (100)
	DamageMultiplier = 0.7,
	FireSeconds = 1.8,
	Range = 60,
	SightRange = 45, -- they go after enemies this close
	DefendRange = 40, -- they rush to a friendly collector if an enemy is this close to it
	WalkSpeed = 28, -- a little slower than players (32)
	HeistChance = 0.3, -- chance a bot heads for the Nitro Express while it runs
	LootAmount = { 3, 6 }, -- drops this much of its faction's resource
	RespawnSeconds = 20,
	ThinkSeconds = 0.6,
	LeaveDespawnDistance = 200, -- a leaving bot vanishes once no player is this close
}

---------------------------------------------------------------------------
-- No-man's-land: moving supply wagons and bandit camps (design doc section 11)
---------------------------------------------------------------------------

Config.Wagons = {
	-- Supply wagons come in from off the map, roll to the middle of town, stop a
	-- while to sell their wares, and head back out the same way. There are two
	-- routes, one from each side of the map; each runs its own wagons.
	MaxAtOnce = 2, -- per route
	SpawnEverySeconds = 90, -- per route
	Speed = 12,
	PauseSeconds = 25, -- selling in town
	RaidHoldSeconds = 2,
	-- What each wagon carries, rolled fresh for every wagon (min, max).
	Gunpowder = { 10, 20 },
	Metal = { 5, 10 },
	-- One raid on a moving wagon grabs a random amount of each (min, max), or
	-- whatever is left: 2 to 4 gunpowder and 1 to 2 metal, so 3 to 6 in all.
	RaidTake = { Gunpowder = { 2, 4 }, Metal = { 1, 2 } },
	-- Trading with a wagon (press T next to it, anywhere on its trip). The wagon
	-- stops while anyone trades with it and rolls on when they're done. What you
	-- pay goes into the wagon's load, so it can be looted if the wagon breaks down.
	-- Prices are per 1 gunpowder / 1 metal, paid in Currency.
	-- CanRaid = false: that faction can't raid the wagon or shoot its guard.
	-- Warriors can, but raiding or attacking a wagon you've traded with makes you wanted.
	-- Factions not listed here (Outlaws) can't trade, only raid.
	Trade = {
		Settlers = { Currency = "Gold", Prices = { Gunpowder = 1, Metal = 2 }, CanRaid = false },
		Warriors = { Currency = "Hide", Prices = { Gunpowder = 3, Metal = 5 }, CanRaid = true },
	},
	TradeDistance = 18, -- walk further than this from the wagon and the trade ends
	TradeIdleSeconds = 60, -- the trade ends if you don't buy anything for this long
	-- Kill the guard and the wagon breaks down: the horse bolts and anyone can
	-- loot everything left in it. The wreck disappears after this long.
	BrokenDespawnSeconds = 180,
	LootHoldSeconds = 2,
	Routes = {
		{ Name = "East", Start = at(1190, -40), End = Vector3.new(26, 0, -2) }, -- from the east edge, out in the desert
		{ Name = "West", Start = at(-1190, -40), End = Vector3.new(-26, 0, 2) }, -- from the west edge, across the prairie and the river
	},
	-- A guard rides shotgun. He only fires back once someone raids or shoots the wagon.
	Guard = {
		Health = 80,
		Damage = 9,
		Range = 60,
		FireSeconds = 1.4,
		AngrySeconds = 25, -- how long he keeps shooting at someone after they attack
		LootAmount = { 2, 4 }, -- drops this much gunpowder
	},
}

Config.Bandits = {
	-- Camps in no-man's-land
	CampSpots = { at(-50, -988), at(431, -355), at(875, 177), at(359, 940) },
	BanditsPerCamp = 3,
	Health = 50,
	Damage = 6,
	Range = 45,
	SightRange = 50,
	FireSeconds = 1.8,
	-- Moving around: they mill about camp, then chase and circle for a better
	-- angle once someone comes close, and give up when the target gets this
	-- far from the camp.
	WanderRadius = 16, -- how far from the campfire they stroll
	WanderSpeed = 8,
	ChaseSpeed = 22, -- slower than a player on foot (32), so you can get away
	PreferredRange = 26, -- they close to about this distance, then circle
	LeashRadius = 90, -- give up once the target is this far from the camp
	RespawnSeconds = 120, -- a cleared camp fills up again after this long
	LootAmount = { 3, 6 }, -- each bandit drops this much of a random resource
}

Config.GhostTown = {
	Position = at(1020, -480), -- in the desert, under the mountain spur
	GhostOutlaws = 4,
	Health = 90,
	Damage = 10,
	StrongboxReward = { Gold = 8, Meat = 4, Hide = 4, Gunpowder = 8 },
	CosmeticChance = 0.15, -- chance the strongbox holds the rare cosmetic
}

-- Cosmetics: looks only, no gameplay effect. Saved between sessions.
Config.Cosmetics = {
	GhostLantern = { DisplayName = "Ghost Lantern", Source = "Ghost town strongbox (rare)" },
}

---------------------------------------------------------------------------
-- Weekly events (design doc section 11)
---------------------------------------------------------------------------

Config.Events = {
	-- Each week features one event, in this order. It happens every
	-- IntervalSeconds during that week and lasts DurationSeconds.
	Rotation = { "GoldRush", "Stampede", "DustStorm" },
	IntervalSeconds = 20 * 60,
	DurationSeconds = 5 * 60,
	-- Studio: comes sooner so you can test, and you can pick which one
	StudioFirstSeconds = 60,
	StudioIntervalSeconds = 150,
	StudioDurationSeconds = 75,
	ForceEvent = nil, -- e.g. "Stampede" to always run that event (handy for testing)

	GoldRushRocks = 8, -- extra rich gold rocks in no-man's-land during a Gold Rush
	StampedeBuffalo = 8,
	StampedeBuffaloHealth = 60,
	StampedeSpeed = 32,
	-- Herds charge along one of these lanes across the buffalo prairie (north of the river)
	StampedeLanes = { { at(-230, -290), at(90, -590) }, { at(-560, -130), at(-300, -330) } },
	StampedeDamage = 35,
	StampedeEverySeconds = 30,
	DustStormFogEnd = 90, -- how far you can see in a dust storm (studs)

	Info = {
		GoldRush = { DisplayName = "Gold Rush", Text = "Gold counts double, and rich gold rocks appear in no-man's-land!" },
		-- Quiet = no pop-up announcements (the event timer at the top left still shows it)
		Stampede = { DisplayName = "Stampede", Text = "Buffalo herds thunder across no-man's-land. Hunt them, or get out of the way!", Quiet = true },
		DustStorm = { DisplayName = "Dust Storm", Text = "A dust storm rolls in. You can barely see: perfect for an ambush." },
	},
}

---------------------------------------------------------------------------
-- Bounty board jobs (in the Trading Post)
---------------------------------------------------------------------------

Config.Bounties = {
	{
		Id = "HuntWanted",
		Title = "Hunt a wanted outlaw",
		Text = "Take down any player who is WANTED.",
		Reward = { Gold = 15, Meat = 8, Hide = 8, Gunpowder = 15 },
	},
	{
		Id = "EscortWagon",
		Title = "Escort a supply wagon",
		Text = "Stay with the next gunpowder wagon and keep some of its cargo on it till the end of its trip.",
		Reward = { Gold = 12, Meat = 6, Hide = 6, Gunpowder = 12 },
	},
	{
		Id = "ClearCamp",
		Title = "Clear a bandit camp",
		Text = "Take out every bandit at a camp (or the ghost town).",
		Reward = { Gold = 10, Meat = 5, Hide = 5, Gunpowder = 10 },
	},
}

---------------------------------------------------------------------------
-- Admin console (testing cheats: spawning, teleporting, flying)
---------------------------------------------------------------------------

Config.Admin = {
	-- In Roblox Studio everyone in the test session can use the console.
	-- In a live game it is OFF unless you set this to true, and then only the
	-- place's owner and the user IDs below can use it.
	AllowInLiveGames = false,
	UserIds = {}, -- e.g. { 123456789 } (your Roblox user ID is in your profile's web address)
	MaxSpawnCount = 10, -- most things one command can spawn at once
	MaxAmount = 100000, -- most resources one command can give
}

---------------------------------------------------------------------------
-- Trading
---------------------------------------------------------------------------

Config.Trading = {
	PromptDistance = 10, -- how close you must be to start a trade
	MaxDistance = 40, -- trade cancels if you walk further apart than this
	RequestTimeoutSeconds = 15,
	-- Safeguard: once both players press Ready, the trade waits this long before
	-- it goes through. Either player can cancel (or un-ready) during it, and any
	-- change to an offer stops it.
	CountdownSeconds = 7,
}


---------------------------------------------------------------------------
-- Coastal map (Workspace attribute MapLayout = Coastal)
--
-- Everything in this section replaces the classic value above when the
-- coastal map is picked. Positions here are plain studs (X runs east, Z runs
-- south, the town is at 0, 0): the same numbers tpmap uses and the grid on
-- the place owner's draft 3 map shows. The shapes (coast, islands, river, creeks, biomes,
-- hills, mountains, railway) are in Shared/CoastalShapes.
---------------------------------------------------------------------------

if COASTAL then
	local function p(x: number, z: number): Vector3
		return Vector3.new(x, 0, z)
	end
	-- A smooth closed outline through the given points.
	local function outline(list: { { number } }, steps: number): { Vector3 }
		local out = {}
		local n = #list
		for i = 1, n do
			local p0, p1, p2, p3 = list[(i - 2) % n + 1], list[i], list[i % n + 1], list[(i + 1) % n + 1]
			for s = 0, steps - 1 do
				local t = s / steps
				local t2, t3 = t * t, t * t * t
				local function axis(k: number): number
					return 0.5 * (2 * p1[k] + (p2[k] - p0[k]) * t + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * t2 + (3 * p1[k] - p0[k] - 3 * p2[k] + p3[k]) * t3)
				end
				table.insert(out, Vector3.new(axis(1), 0, axis(2)))
			end
		end
		return out
	end

	local M = Config.Map
	-- The coastal map's own layout number: bump it whenever the coastal layout changes.
	M.LayoutVersion = 6
	M.Bounds = { MinX = -2520, MaxX = 2520, MinZ = -2520, MaxZ = 3240 } -- 5,040 x 5,760 studs (both divide by 180)
	M.GroundSize = 5760 -- the longer side
	-- Port Landing, the neutral wharf on the south coast: no fighting, like the Trading Post.
	M.SafeZones = { { Name = "Port Landing", Center = p(0, 1940), Radius = 90 } }
	-- The backdrop past the map's edges (Server/HorizonBuilder), so the world doesn't
	-- just stop: endless sea off the coasts, a forest beyond the northern mountains
	-- and the Painted Desert running on past the east edge. Nobody can get there (the
	-- edge walls), so it's all cheap stand-ins with no collision, touch or shadows:
	-- flat ground and sea, rounded tree crowns, dunes, mesas and a few big hills.
	-- Where two backdrops meet they're blended: forest ends in a rocky headland into
	-- the sea, desert in dunes and a sandy beach, forest and desert are split by a
	-- mountain ridge, and desert and badlands by a few mesas.
	M.Horizon = {
		Version = 1, -- bump to rebuild just the backdrop on a kept map
		Reach = 4000, -- how far past the edge it runs (the haze hides its far end)
		-- What the dry land past each edge is. Wherever the edge is under water it's sea.
		-- Desert next to the badlands takes their red colour.
		Sides = { North = "Forest", West = "Forest", East = "Desert", South = "Desert" },
		-- Tree crowns: this far apart near the edge, spreading out (and growing) further away
		TreeSpacing = 46,
		TreeSpacingGrowth = 0.14, -- extra studs of spacing per stud further out
		TreeReach = 2200, -- crowns out to this far; past it only big forested hills
		ForestHills = 16,
		Dunes = 40,
		Mesas = 14,
		Looks = {
			Sea = { Color = Color3.fromRGB(44, 88, 104), Material = Enum.Material.SmoothPlastic, Reflectance = 0.2 },
			Forest = { Color = Color3.fromRGB(58, 86, 46), Material = Enum.Material.Grass },
			Desert = { Color = Color3.fromRGB(222, 196, 140), Material = Enum.Material.Sand },
			Badlands = { Color = Color3.fromRGB(186, 104, 64), Material = Enum.Material.Sandstone },
			Beach = { Color = Color3.fromRGB(230, 210, 160), Material = Enum.Material.Sand },
			Rock = { Color = Color3.fromRGB(104, 104, 94), Material = Enum.Material.Slate },
			Peak = { Color = Color3.fromRGB(118, 112, 108), Material = Enum.Material.Slate },
			Mesa = { Color = Color3.fromRGB(176, 96, 60), Material = Enum.Material.Sandstone },
			Butte = { Color = Color3.fromRGB(196, 150, 100), Material = Enum.Material.Sandstone },
		},
		TreeColors = {
			Color3.fromRGB(46, 74, 40),
			Color3.fromRGB(56, 86, 44),
			Color3.fromRGB(66, 96, 50),
			Color3.fromRGB(52, 78, 52),
			Color3.fromRGB(74, 100, 56),
		},
	}
	-- Wharves and docks. Each is built on the shore nearest its spot, with a
	-- pier out into the sea. Road = a dirt road from town.
	M.Wharves = {
		{ Key = "PortLanding", Name = "Port Landing", Position = p(0, 1940), Size = "Large", Road = true },
		{ Key = "SettlerHarbor", Name = "Settler Harbor", Position = p(-1660, 1720) },
		{ Key = "SmugglersCove", Name = "Smuggler's Cove", Position = p(1470, 1690) }, -- inside the cove (Shared/CoastalShapes)
		{ Key = "CanoeLanding", Name = "Cedar Inlet canoe landing", Position = p(-1640, -1335), Size = "Small" },
	}

	-- Faction home areas: each camp sits in a small round core, and the area is
	-- the outline Extend (the sea never counts as home ground).
	local F = Config.Factions
	F.Warriors.Center = p(-1450, -1354)
	F.Warriors.AreaRadius = 150
	F.Warriors.Extend = outline({
		{ -2700, -2700 }, { -1950, -2700 }, { -1930, -2358 }, { -1873, -2131 }, { -1511, -2040 }, { -1170, -1927 },
		{ -943, -1746 }, { -864, -1518 }, { -853, -1178 }, { -1171, -1111 }, { -1625, -951 }, { -1987, -871 },
		{ -2060, -1000 }, { -2700, -1000 },
	}, 4)
	F.Settlers.Center = p(-1800, 1000)
	F.Settlers.AreaRadius = 150
	F.Settlers.SouthOfRiverOnly = nil -- the whole valley is west of the river
	F.Settlers.Extend = outline({
		{ -2083, 350 }, { -1783, 297 }, { -1324, 332 }, { -1042, 614 }, { -865, 967 }, { -777, 1497 },
		{ -795, 1950 }, { -900, 2150 }, { -1324, 2100 }, { -1900, 2000 }, { -2700, 1700 }, { -2700, 350 },
	}, 4)
	F.Outlaws.Center = p(1650, 1196)
	F.Outlaws.AreaRadius = 150
	do
		local ring = {}
		for i = 0, 47 do
			local a = i / 48 * math.pi * 2
			table.insert(ring, p(1723 + 777 * math.cos(a) * (1 + 0.03 * math.sin(4 * a)), 1277 + 748 * math.sin(a)))
		end
		F.Outlaws.Extend = ring
	end

	-- Scenery
	local Sc = Config.Assets.Scenery
	Sc.Spots = 1400 -- (times the map scale) the map is bigger, but a lot of it is sea
	Sc.Biomes.Hills = {
		{ Name = "PrairieOak", Chance = 0.05 },
		{ Name = "MediumSpruce", Chance = 0.04, Patch = { 2, 4 }, Radius = 26 },
		{ Name = "DesertRock", Chance = 0.05 },
		{ Name = "Tumbleweed", Chance = 0.04 },
		{ Name = "Wheat", Chance = 0.06, Patch = { 3, 6 }, Radius = 5 },
	}
	-- lone oaks and stunted spruce (no wheat in the swamp); the pools are in Shared/CoastalShapes
	Sc.Biomes.Swamp = {
		{ Name = "PrairieOak", Chance = 0.1 },
		{ Name = "ShortSpruce", Chance = 0.08, Patch = { 1, 3 }, Radius = 18 },
		{ Name = "FatSpruce", Chance = 0.04 },
	}
	Sc.Biomes.WheatSea = { { Name = "Wheat", Chance = 0.4, Patch = { 6, 10 }, Radius = 7 } }
	Sc.Biomes.Beach = {
		{ Name = "Tumbleweed", Chance = 0.03 },
		{ Name = "DesertRock", Chance = 0.03 },
	}
	-- Spruce Point and the stand north of Settler Valley: a spruce forest
	-- (same settings as the pine forest, Config.Assets.Scenery.Forest).
	Sc.SpruceForest = {
		Biome = "Spruce",
		Trees = { "TallSpruce", "MediumSpruce", "ShortSpruce", "FatSpruce" },
		Spacing = 28,
		Fill = 0.8,
		Clearings = 0.2,
		MinScale = 0.85,
		MaxScale = 1.15,
		TrailClearance = 9,
	}
	-- The wheat sea south of Sweetwater Lake: a patch of wheat every Spacing
	-- studs over the whole biome (golden ground in between).
	Sc.WheatSea = { Spacing = 20, Patch = { 3, 5 }, Radius = 6 }
	-- Settler Valley's two wheat fields (the draft's yellow squares).
	Sc.WheatField = nil
	Sc.WheatFields = {
		{ Center = p(-1507, 739), Size = Vector3.new(170, 0, 120), Spacing = 3.2, Yaw = 20 },
		{ Center = p(-975, 1329), Size = Vector3.new(170, 0, 120), Spacing = 3.2, Yaw = 10 },
	}

	-- Gathering
	local G = Config.Gathering
	G.DeerSpawnShare = { Forest = 0.5, Prairie = 0.15, Scrub = 0.1, Hills = 0.1, Swamp = 0.1, Spruce = 0.05 }
	G.BuffaloHerds = { p(-240, -900), p(454, -1000) } -- in the wheat sea (by the river) and the High Prairie
	G.BuffaloExtraHerds = {
		{ Near = "Buffalo Hills", Within = 220, Count = 1, Size = 4 },
		{ Biome = "WheatSea", Count = 1, Size = 4 },
		{ Biome = "Prairie", Count = 1, Size = 3 },
		{ Biome = "Scrub", Count = 1, Size = 3 },
	}
	G.GoldVein = p(-560, 420) -- on the river's west bank, between town and Settler Valley
	G.GoldBankArea = { MinX = -2520, MaxX = 0, MinZ = -300, MaxZ = 1750 }
	G.PowderDepotSpots = {
		p(2104, -900), p(1500, 296), p(900, 1050), p(2054, 1000),
		p(1054, 1500), p(1950, 1550), p(168, -400), p(411, 1804),
	}
	-- Seven up in and by the Granite Mountains, four on the river and creek banks
	-- (the draft's gold-pan spots).
	G.GoldRockSpots = {
		p(-210, -2250), p(-697, -2000), p(250, -1990), p(946, -2050), p(1704, -2150), p(1450, -1780), p(-446, -1680),
		p(-196, -561), p(-420, -70), p(-480, 930), p(-50, 985),
	}

	-- Mines: the Northern Diggings in the hill country, the Estuary Diggings east
	-- of the river where the prairie, the badlands and the estuary swamp meet
	-- (mostly on the prairie), and two lone mountain mines. (No Eagle Rock Mine on this map.)
	Config.Mines.Areas = {
		{ Key = "NorthDiggings", Name = "Northern Diggings", Center = p(-1600, -320), Radius = 160, Plots = 6, Hills = 7 },
		{ Key = "SouthEastDiggings", Name = "Estuary Diggings", Center = p(-445, 1585), Radius = 150, Plots = 4, Hills = 7 },
		{ Key = "WestMountainMine", Name = "Lost Cabin Mine", Center = p(-996, -2154), Lone = true, Facing = Vector3.new(0, 0, -1), Plots = 1, Hills = 0, Radius = 34 },
		{ Key = "HiddenMine", Name = "Hidden Mine", Center = p(2046, -1760), Lone = true, Facing = Vector3.new(0, 0, -1), Plots = 1, Hills = 0, Radius = 34 },
	}

	-- Supply wagons: the East trail from the desert edge (toll booth sites) and
	-- the North trail, which runs alongside the railway (FollowRailway, Offset
	-- studs to the town side of the rails) down through the mountain pass, west
	-- of the river and over it beside the rail bridge, then leaves the track near
	-- Until and heads into town. Its Start and Via are worked out in
	-- Shared/Landscape from the railway, so moving the railway moves the trail.
	Config.Wagons.Routes = {
		{ Name = "East", Start = p(2500, -10), End = Vector3.new(26, 0, -2) },
		{
			Name = "North",
			Start = p(-366, -2505), -- replaced by the trail beside the railway
			FollowRailway = { Offset = 38, Until = p(-250, 120), Spacing = 40 },
			End = Vector3.new(-26, 0, 2),
		},
	}

	Config.Bandits.CampSpots = { p(-560, -1470), p(1704, -604), p(700, -300), p(600, 1650) }
	Config.GhostTown.Position = p(1946, -1354) -- in the desert, under the mountains
	-- Stampedes charge across the High Prairie and the wheat sea
	Config.Events.StampedeLanes = { { p(250, -880), p(820, -960) }, { p(-150, -330), p(300, -760) } }
end

return Config
