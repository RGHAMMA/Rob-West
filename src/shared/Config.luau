--[[
	Config: every tunable number for the first playable slice lives here.
	Change values here instead of hunting through the scripts.
]]

local Config = {}

---------------------------------------------------------------------------
-- Resources
---------------------------------------------------------------------------

Config.Resources = { "Gold", "Game", "Gunpowder" }

Config.ResourceInfo = {
	Gold = { DisplayName = "Gold", Color = Color3.fromRGB(255, 196, 46) },
	Game = { DisplayName = "Game", Color = Color3.fromRGB(176, 112, 64) },
	Gunpowder = { DisplayName = "Gunpowder", Color = Color3.fromRGB(120, 120, 130) },
}

-- Everyone starts with nothing in a live game.
Config.StartingResources = { Gold = 0, Game = 0, Gunpowder = 0 }

-- When you press Play in Roblox Studio you get this many of each resource,
-- so you can test the tent upgrade and trading without grinding first.
Config.StudioStartingResources = { Gold = 60, Game = 60, Gunpowder = 60 }
Config.StudioStartingDynamite = 3

---------------------------------------------------------------------------
-- Factions
---------------------------------------------------------------------------

Config.FactionOrder = { "Warriors", "Settlers", "Outlaws" }

Config.ChoosingTeam = { Name = "Choosing faction", TeamColor = "Institutional white" }

Config.Factions = {
	Warriors = {
		DisplayName = "Warriors",
		AreaName = "Warrior Lands",
		Resource = "Game",
		RangedWeapon = "Bow",
		TeamColor = "Bright orange",
		Color = Color3.fromRGB(218, 133, 65),
		GroundColor = Color3.fromRGB(96, 128, 64),
		GroundMaterial = Enum.Material.Grass,
		AngleDegrees = -90, -- north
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
		AngleDegrees = 150, -- south-west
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
		AngleDegrees = 30, -- south-east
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
	GroundSize = 2400,
	FactionDistance = 700, -- distance from the map centre to each faction area's centre
	FactionRadius = 330, -- radius of each faction area
	TownRadius = 60, -- neutral trading post town at the centre (no fighting)
	FactionCampRadius = 35, -- no bases inside a faction's own spawn camp
}

-- Work out each faction area's centre from its angle.
for _, faction in Config.Factions do
	local a = math.rad(faction.AngleDegrees)
	faction.Center = Vector3.new(math.cos(a) * Config.Map.FactionDistance, 0, math.sin(a) * Config.Map.FactionDistance)
end

---------------------------------------------------------------------------
-- Gathering
---------------------------------------------------------------------------

Config.Gathering = {
	-- Gold rocks (Settler Valley) and powder wagons (Outlaw Badlands)
	GoldNodesPerArea = 14,
	PowderWagonsPerArea = 8,
	PromptHoldSeconds = 1.2,
	YieldPerGather = 2,
	UsesBeforeDepleted = 5,
	NodeRespawnSeconds = 45,

	-- Game animals (Warrior Lands): shoot or stab them
	AnimalsPerArea = 12,
	DeerHealth = 30,
	GamePerDeer = 4,
	AnimalRespawnSeconds = 30,
	AnimalWanderRadius = 30,

	-- Contested rich nodes in no-man's-land give double
	RichMultiplier = 2,
	RichGoldNodes = 5, -- gold vein near the Settler border
	Buffalo = 5, -- buffalo herd near the Warrior border
	BuffaloHealth = 70,
	GamePerBuffalo = 10,
	-- Powder depots: a few scattered around no-man's-land, small amounts of gunpowder
	PowderDepotSpots = { { 90, 420 }, { 210, 420 }, { 330, 420 }, { 105, 780 }, { 180, 860 } }, -- {angle, distance from centre}
	PowderDepotYield = 1,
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
	SixShooter = {
		DisplayName = "Six-shooter",
		Kind = "Ranged",
		Damage = 16,
		Range = 160,
		Cooldown = 0.3,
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
		CraftCost = { Gold = 15, Game = 15, Gunpowder = 15 },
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
		CraftCost = { Gold = 20, Game = 20, Gunpowder = 20 },
		RequiresTier = 1,
	},
	Axe = {
		DisplayName = "Axe",
		Kind = "Melee",
		Damage = 34, -- hits hard up close
		Range = 8,
		Cooldown = 1,
		CraftableBy = { "Settlers" },
		CraftCost = { Gold = 15, Game = 15, Gunpowder = 15 },
		RequiresTier = 1,
	},
	Shotgun = {
		DisplayName = "Shotgun",
		Kind = "Ranged",
		Damage = 9, -- per pellet
		Pellets = 6, -- devastating up close
		Range = 45,
		Cooldown = 1.2,
		SpreadDegrees = 6,
		TracerColor = Color3.fromRGB(255, 210, 120),
		CraftableBy = { "Outlaws" },
		CraftCost = { Gold = 25, Game = 25, Gunpowder = 25 },
		RequiresTier = 1,
	},
	Rifle = {
		DisplayName = "Rifle",
		Kind = "Ranged",
		Damage = 45,
		Range = 400, -- slow, but long range
		Cooldown = 1.8,
		SpreadDegrees = 0.2,
		TracerColor = Color3.fromRGB(255, 245, 200),
		CraftableBy = { "Warriors", "Settlers", "Outlaws" },
		CraftCost = { Gold = 30, Game = 30, Gunpowder = 30 },
		RequiresTier = 2,
	},
}

-- Order weapons are listed in the Weapons menu
Config.CraftableWeaponOrder = { "Tomahawk", "Spear", "Axe", "Shotgun", "Rifle" }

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
-- Bases (tier 1 is free; tier 2 shows the "needs all three resources" loop)
---------------------------------------------------------------------------

Config.Bases = {
	TierNames = {
		Warriors = { "Brush shelter", "Lean-to and fire pit" },
		Settlers = { "Tent", "Lean-to and campfire" },
		Outlaws = { "Bedroll camp", "Canvas lean-to" },
	},
	MaxTier = 2,
	UpgradeCost = {
		[2] = { Gold = 10, Game = 10, Gunpowder = 10 },
	},
	MinDistanceBetweenBases = 16,
	-- Tier 2 cooking fire heals you faster when you're close to your base
	HealRadius = 16,
	HealPerSecond = 4,
}

---------------------------------------------------------------------------
-- Collectors (design doc section 3)
---------------------------------------------------------------------------

Config.Collectors = {
	-- Gold collectors go on gold rocks, game traps go on game trails.
	-- Gunpowder has no nodes: Outlaws build a toll booth instead.
	Cost = { Gold = 25, Game = 25, Gunpowder = 25 },
	RepairFraction = 0.25, -- repair a wrecked collector for 25% of its cost
	MaxPerPlayer = 3, -- collectors + toll booths
	TickSeconds = 8, -- makes 1 resource every 8 seconds (rich nodes make 2)
	StorageCap = 60, -- stops filling up until the owner collects
	AttackerLootFraction = 0.5, -- whoever blows it up takes half of what's stored
	SettlerDynamiteHits = 2, -- Settler collectors are tougher: 2 dynamite to wreck
	GameTrailsPerArea = 10,
	RichGameTrails = 2, -- by the buffalo herd in no-man's-land

	-- Robux collectors: create a Developer Product in the Creator Dashboard and put
	-- its ID here. 0 = Robux option switched off.
	RobuxProductId = 0,
	RobuxFreeRepairSeconds = 600, -- Robux collectors repair free after 10 minutes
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

Config.Horses = {
	Breeds = {
		-- Speed is your walking speed while riding (on foot it's 16).
		Common = { DisplayName = "Common horse", Speed = 30, Color = Color3.fromRGB(120, 80, 50) },
		Mustang = { DisplayName = "Mustang", Speed = 36, Color = Color3.fromRGB(170, 110, 60) },
		Appaloosa = { DisplayName = "Appaloosa", Speed = 42, Color = Color3.fromRGB(225, 220, 210), Rare = true },
	},
	-- Chances for a wild horse's breed
	WildBreedChances = { Common = 0.6, Mustang = 0.3, Appaloosa = 0.1 },
	WildHorses = 7,
	WildRespawnSeconds = 45,
	-- Wild horse plains: in no-man's-land next to the Warrior border
	PlainsAngleDegrees = -135,
	PlainsDistance = 480,
	PlainsRadius = 55,

	TameHoldSeconds = 3,
	WarriorTameHoldSeconds = 1.5, -- Warriors are better at taming
	TameChance = 0.55,
	WarriorTameChance = 0.9,

	StealHoldSeconds = 4,
	OutlawStealHoldSeconds = 2, -- Outlaws steal faster

	Health = 100,
	RespawnSeconds = 60, -- a horse that dies comes back at its owner's base
	WhistleCooldownSeconds = 60,

	-- The horse trader in town sells these (rare breeds are wild-only)
	ForSale = {
		Common = { Gold = 15, Game = 15, Gunpowder = 15 },
		Mustang = { Gold = 30, Game = 30, Gunpowder = 30 },
	},
	MountedHipHeightBoost = 2.6,
}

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

	-- The track is a big loop around the map centre. At this distance it runs
	-- through all three faction areas and the no-man's-land between them.
	TrackRadius = 620,
	TrackClearance = 14, -- no bases or collectors this close to the rails
	StationAngleDegrees = 90, -- the station is in no-man's-land, south of town
	Speed = 24, -- studs per second: a horse can catch it, running is hard
	Loops = 1,

	GuardsPerCar = 2,
	GuardHealth = 60,
	GuardDamage = 10,
	GuardRange = 70,
	GuardFireSeconds = 1.6,

	VialsPerTrain = 3,
	CrackHoldSeconds = 4,
}

Config.Nitro = {
	FootSpeed = 12, -- carrying nitroglycerin slows you down
	MountedSpeed = 24, -- and you can't ride at full gallop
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
	-- Blowing up a collector or toll booth, or stealing a horse, makes you wanted.
	BaseTimerSeconds = 10 * 60, -- once you reach your base, wanted ends 10 minutes later
	MaxWantedSeconds = 25 * 60, -- if you never go home, it ends after 25 minutes
	BaseRadius = 20, -- how close counts as "at your base"
	LawmenPerChase = 2,
	SpawnDistance = 170, -- lawmen appear out of sight this far away
	LawmanHealth = 80,
	LawmanSpeed = 19, -- a bit faster than running; a horse can outrun them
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
	WalkSpeed = 15,
	HeistChance = 0.3, -- chance a bot heads for the Nitro Express while it runs
	LootAmount = { 3, 6 }, -- drops this much of its faction's resource
	RespawnSeconds = 20,
	ThinkSeconds = 0.6,
	LeaveDespawnDistance = 200, -- a leaving bot vanishes once no player is this close
}

---------------------------------------------------------------------------
-- No-man's-land: moving gunpowder wagons and bandit camps (design doc section 11)
---------------------------------------------------------------------------

Config.Wagons = {
	-- Supply wagons roll along the road between the Trading Post and the Outlaw Badlands
	MaxAtOnce = 2,
	SpawnEverySeconds = 60,
	Speed = 9,
	Crates = 3, -- each raid takes one crate
	GunpowderPerCrate = 3,
	RaidHoldSeconds = 2,
	RouteStart = 70, -- distance from map centre (just outside town)
	RouteEnd = 410, -- deep in the Outlaw Badlands, before the railway
}

Config.Bandits = {
	-- Camps in no-man's-land: {angle, distance from centre}
	CampSpots = { { 120, 360 }, { 240, 840 }, { 0, 860 } },
	BanditsPerCamp = 3,
	Health = 50,
	Damage = 6,
	Range = 45,
	SightRange = 50,
	FireSeconds = 1.8,
	RespawnSeconds = 120, -- a cleared camp fills up again after this long
	LootAmount = { 3, 6 }, -- each bandit drops this much of a random resource
}

Config.GhostTown = {
	AngleDegrees = 330, -- far corner of no-man's-land, between the Warriors and Outlaws
	Distance = 910,
	GhostOutlaws = 4,
	Health = 90,
	Damage = 10,
	StrongboxReward = { Gold = 8, Game = 8, Gunpowder = 8 },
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
	StampedeSpeed = 32,
	StampedeDistance = 460, -- how far from the map centre the herds cross each gap
	StampedeHalfLength = 360, -- they run this far either side of the middle of the gap
	StampedeDamage = 35,
	StampedeEverySeconds = 30,
	DustStormFogEnd = 90, -- how far you can see in a dust storm (studs)

	Info = {
		GoldRush = { DisplayName = "Gold Rush", Text = "Gold counts double, and rich gold rocks appear in no-man's-land!" },
		Stampede = { DisplayName = "Stampede", Text = "Buffalo herds thunder across no-man's-land. Hunt them, or get out of the way!" },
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
		Reward = { Gold = 15, Game = 15, Gunpowder = 15 },
	},
	{
		Id = "EscortWagon",
		Title = "Escort a supply wagon",
		Text = "Stay with the next gunpowder wagon and keep at least one crate on it till the end of its trip.",
		Reward = { Gold = 12, Game = 12, Gunpowder = 12 },
	},
	{
		Id = "ClearCamp",
		Title = "Clear a bandit camp",
		Text = "Take out every bandit at a camp (or the ghost town).",
		Reward = { Gold = 10, Game = 10, Gunpowder = 10 },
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
}

return Config
