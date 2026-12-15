--[[
	BaseService: placing, upgrading, stashing, upkeep and raiding of player bases.
	All numbers are in Config.Bases; what each tier looks like is in BaseModels.

	Tiers 1 to 8 (Config.Bases.Tiers). Tier 1 is free. Upgrading costs
	resources from all three factions; each tier adds perks (faster healing at
	the cooking fire, faster horse respawn, shorter wanted time, a faster dirt
	processor, more property slots) and unlocks properties and bigger land
	claims. Tier 8 adds a faction capstone (Config.Bases.Capstones).

	Stash: the strongbox / chest at the base holds up to StashCap of each
	resource and WeaponSlots weapons. What's in it is never dropped when you go
	down; it can only be lost to a raid. Opened with E at the chest (StashUi on
	the client, Remotes.StashAction).

	Upkeep (tier 4 up): the supply box eats meat and lumber every day, also
	while you're offline. Stock it up at the box (G). When it runs dry the
	tier 3+ perks pause (the base works like tier 2, the stash is locked) until
	you stock up. A base never loses a tier.

	Raiding: another faction plants dynamite on a base (F, DynamiteToBust sticks
	on its tier). Each blast makes the bomber wanted (BaseService.Attacked).
	Unfinished damage wears off after a while. Once busted, other factions can
	loot it (E, no wanted level) until its loot cap is taken, then it closes.
	It can't be dynamited again until the owner repairs it (F at the base: 30
	seconds of work that picks up where you left off if you step away). The
	owner can repair any time, which shuts raiders caught in the act out.
	  Owner online:  one busting gives up 10% of each stashed resource and one
	                 random stashed weapon.
	  Owner offline: each looting visit takes 3% of the stash as it was at
	                 logout; at most 5 visits, 15% and 1 weapon while they're
	                 away. Reset when they log back in.
	When the owner leaves, their base stays on this server (an "offline base")
	until the server closes or they join another server. Loot taken from an
	offline base is written straight into the owner's save (SaveService).

	Land claims: a base claims a circle around it (Config.Bases.LandClaim),
	marked with stakes in the faction colour. Nobody can place a base whose
	claim would overlap yours. Bigger claims are bought at the claim sign once
	the base is the right tier.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MessagingService = game:GetService("MessagingService")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local WeaponSounds = require(ReplicatedStorage.Shared.WeaponSounds)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local WeaponService = require(script.Parent.WeaponService)
local LootService = require(script.Parent.LootService)
local NitroService = require(script.Parent.NitroService)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local BaseModels = require(script.Parent.BaseModels)
local LongAction = require(script.Parent.LongAction)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local B = Config.Bases
local R = B.Raid
local LC = B.LandClaim
local DAY = 24 * 3600
local ONLINE_TOPIC = "RobWestBaseOwnerOnline"

local BaseService = {}

-- Fired as (player) whenever a player's base is placed, upgraded, rebuilt or
-- removed (the dirt processor and corral listen to this).
local changedEvent = Instance.new("BindableEvent")
BaseService.Changed = changedEvent.Event

-- Fired as (attacker: Player) for every stick of dynamite that goes off on a
-- base. Main.server makes the attacker wanted.
local attackedEvent = Instance.new("BindableEvent")
BaseService.Attacked = attackedEvent.Event

type Raid = {
	Hits: number,
	HitAt: number,
	Fused: boolean,
	Busted: boolean,
	-- loot that can still be taken from this busting
	LootOpen: boolean,
	Mode: string, -- "Online" or "Offline": the rules at the moment it was busted
	LootLeft: { [string]: number }, -- online mode
	WeaponsLeft: number,
	-- repairing: paid once, then the seconds done so far are kept if you step away
	RepairPaid: boolean,
	RepairDone: number,
}

type Offline = {
	Baseline: { [string]: number }, -- the stash as it was at logout
	Visits: number,
	Taken: { [string]: number },
	WeaponsTaken: number,
}

type Base = {
	UserId: number,
	Owner: Player?, -- nil while the owner is offline
	OwnerName: string,
	Faction: string,
	Model: Model,
	Origin: CFrame,
	Tier: number,
	ClaimTier: number,
	Claim: Folder?,
	Stash: { [string]: number },
	StashWeapons: { string },
	Supplies: { [string]: number },
	Raid: Raid,
	Offline: Offline?, -- set while the owner is away (or 'baseoffline' in the admin console)
	Parts: BaseModels.Built?,
	Prompts: { [string]: ProximityPrompt },
}

local bases: { [number]: Base } = {} -- by owner's UserId; includes offline bases
local pending: { [Player]: { [string]: any } } = {} -- saved base that couldn't go back on its spot
local basesFolder: Folder
local offlineSaver: ((number, { [string]: any }) -> ())? = nil

-- Test claims from the admin console (no owner), so you can try placing next to one
type FakeClaim = { Position: Vector3, Radius: number, Model: Model }
local fakeClaims: { FakeClaim } = {}

local function now(): number
	return os.time()
end

local function tierInfo(tier: number)
	return B.Tiers[math.clamp(math.floor(tier), 1, B.MaxTier)]
end

local function claimTierInfo(tier: number)
	return LC.Tiers[math.clamp(math.floor(tier), 1, #LC.Tiers)]
end

local function baseOf(player: Player): Base?
	local b = bases[player.UserId]
	return if b and b.Owner == player then b else nil
end

local function isOffline(b: Base): boolean
	return b.Offline ~= nil
end

local function emptyRaid(): Raid
	return { Hits = 0, HitAt = 0, Fused = false, Busted = false, LootOpen = false, Mode = "Online", LootLeft = {}, WeaponsLeft = 0, RepairPaid = false, RepairDone = 0 }
end

local function copy(t: { [string]: number }): { [string]: number }
	local c = {}
	for k, v in t do
		c[k] = v
	end
	return c
end

-- Most of each upkeep item the supply box holds.
local function supplyMax(tier: number): { [string]: number }
	local upkeep = tierInfo(tier).Upkeep
	local max = {}
	if upkeep then
		for item, perDay in upkeep do
			max[item] = perDay * B.SupplyDays
		end
	end
	return max
end

-- True if the base's upkeep is paid (or it has none).
local function suppliesOk(b: Base): boolean
	local upkeep = tierInfo(b.Tier).Upkeep
	if not upkeep then
		return true
	end
	for item in upkeep do
		if (b.Supplies[item] or 0) <= 0 then
			return false
		end
	end
	return true
end

-- The tier the base's perks come from: its tier, or at most 2 while upkeep is unpaid.
local function perkTier(b: Base): number
	return if suppliesOk(b) then b.Tier else math.min(b.Tier, 2)
end

local function stashCap(b: Base): number
	return tierInfo(b.Tier).StashCap
end

local function weaponSlots(b: Base): number
	return tierInfo(b.Tier).WeaponSlots
end

local function daysLeft(b: Base): number?
	local upkeep = tierInfo(b.Tier).Upkeep
	if not upkeep then
		return nil
	end
	local days = math.huge
	for item, perDay in upkeep do
		days = math.min(days, (b.Supplies[item] or 0) / perDay)
	end
	return days
end

local function repairCost(tier: number): { [string]: number }
	local cost = { Lumber = math.min(R.RepairLumberPerTier * tier, R.RepairLumberMax) }
	if tier >= R.RepairMetalFromTier then
		cost.Metal = R.RepairMetal
	end
	return cost
end

---------------------------------------------------------------------------
-- What the owner's screen needs (attributes on the player)
---------------------------------------------------------------------------

local function publish(b: Base)
	local player = b.Owner
	if not player then
		return
	end
	player:SetAttribute("BaseTier", b.Tier)
	player:SetAttribute("BasePerkTier", perkTier(b))
	player:SetAttribute("BasePerksActive", suppliesOk(b))
	player:SetAttribute("StashCap", stashCap(b))
	player:SetAttribute("StashWeaponSlots", weaponSlots(b))
	for _, resource in Config.Resources do
		player:SetAttribute(`Stash_{resource}`, b.Stash[resource] or 0)
	end
	player:SetAttribute("StashWeapons", table.concat(b.StashWeapons, ","))
	local days = daysLeft(b)
	player:SetAttribute("BaseSupplyDays", if days then math.floor(days * 10) / 10 else nil)
	player:SetAttribute("BaseBusted", b.Raid.Busted)
end

local function clearPublished(player: Player)
	for _, name in { "BaseTier", "BasePerkTier", "BasePerksActive", "StashCap", "StashWeaponSlots", "StashWeapons", "BaseSupplyDays", "BaseBusted" } do
		player:SetAttribute(name, nil)
	end
	for _, resource in Config.Resources do
		player:SetAttribute(`Stash_{resource}`, nil)
	end
end

local function setClaimAttributes(player: Player, claimTier: number?)
	local info = if claimTier then claimTierInfo(claimTier) else nil
	player:SetAttribute("ClaimTier", claimTier)
	player:SetAttribute("ClaimRadius", info and info.ClaimRadius)
	player:SetAttribute("BuildRadius", info and info.BuildRadius)
end

---------------------------------------------------------------------------
-- Save data
---------------------------------------------------------------------------

local function saveData(b: Base): { [string]: any }
	local look = b.Origin.LookVector
	return {
		Tier = b.Tier,
		ClaimTier = b.ClaimTier,
		X = b.Origin.Position.X,
		Y = b.Origin.Position.Y,
		Z = b.Origin.Position.Z,
		Yaw = math.atan2(-look.X, -look.Z),
		Stash = copy(b.Stash),
		StashWeapons = table.clone(b.StashWeapons),
		Supplies = copy(b.Supplies),
		SavedAt = now(),
		Busted = if b.Raid.Busted then true else nil,
		Layout = Config.Map.Layout, -- which map the spot is on (Classic or Coastal)
	}
end

-- An offline base changed (looted): write it into the owner's save.
local function saveOffline(b: Base)
	if b.Owner == nil and offlineSaver then
		local data = saveData(b)
		task.spawn(offlineSaver, b.UserId, data)
	end
end

---------------------------------------------------------------------------
-- Land claim markers
---------------------------------------------------------------------------

local function stake(parent: Instance, x: number, z: number, height: number, radius: number, color: Color3, capColor: Color3?)
	if Landscape.WaterDistance(x, z) < 1 then
		return -- no stakes in the river
	end
	local y = Landscape.GroundY(x, z)
	local post = Parts.Post(Vector3.new(x, y, z), radius, height, {
		Name = "Stake",
		Color = color,
		Material = Enum.Material.Wood,
		CanCollide = false,
		Parent = parent,
	})
	if capColor then
		Parts.Block({
			Name = "Flag",
			Size = Vector3.new(0.1, 0.6, 0.9),
			CFrame = CFrame.new(post.Position + Vector3.new(0, height / 2 - 0.4, 0.45)),
			Color = capColor,
			Material = Enum.Material.Fabric,
			CanCollide = false,
			Parent = parent,
		})
	end
end

local expandClaim: (Player) -> ()

-- Stakes with faction flags around the claim, white pegs around the build area
-- and a sign at the front (where a bigger claim is bought). Replaces any old
-- markers in the model.
local function buildClaimMarkers(model: Model, origin: CFrame, claimTier: number, faction: string?, ownerName: string, owner: Player?): Folder
	local old = model:FindFirstChild("LandClaim")
	if old then
		old:Destroy()
	end
	local info = claimTierInfo(claimTier)
	local folder = Instance.new("Folder")
	folder.Name = "LandClaim"
	local flagColor = if faction and Config.Factions[faction] then Config.Factions[faction].Color else Color3.fromRGB(200, 200, 200)
	local centre = origin.Position
	-- claims are hexagons (Zones.InHex): stakes along each of the six sides
	local function hexStakes(radius: number, spacing: number, fn: (number, number) -> ())
		for side = 0, 5 do
			local a, b = Zones.HexCorner(centre, radius, side), Zones.HexCorner(centre, radius, side + 1)
			local n = math.max(1, math.floor((b - a).Magnitude / spacing + 0.5))
			for i = 0, n - 1 do
				local p = a:Lerp(b, i / n)
				fn(p.X, p.Z)
			end
		end
	end
	hexStakes(info.ClaimRadius, LC.StakeSpacing, function(x, z)
		stake(folder, x, z, 3, 0.2, Color3.fromRGB(110, 80, 50), flagColor)
	end)
	hexStakes(info.BuildRadius, info.BuildRadius / 2, function(x, z)
		stake(folder, x, z, 1, 0.15, Color3.fromRGB(235, 230, 220))
	end)
	-- sign at the front edge of the claim
	local front = centre + origin.LookVector * Vector3.new(1, 0, 1) * (Zones.HexInnerRadius(info.ClaimRadius) - 2)
	if Landscape.WaterDistance(front.X, front.Z) >= 1 then
		local sign = Parts.Post(Vector3.new(front.X, Landscape.GroundY(front.X, front.Z), front.Z), 0.25, 4, {
			Name = "ClaimSign",
			Color = Color3.fromRGB(110, 80, 50),
			Material = Enum.Material.Wood,
			Parent = folder,
		})
		Parts.Label(sign, `{ownerName}'s land claim ({info.Name})`, Color3.fromRGB(255, 235, 200), 60, 3)
		local nextClaim = LC.Tiers[claimTier + 1]
		if owner and nextClaim and nextClaim.Cost then
			local prompt = FilteredPrompt.Make(sign, "ExpandClaim", `Buy {nextClaim.Name} claim`, "Owner", 1)
			prompt:SetAttribute("OwnerUserId", owner.UserId)
			prompt.ObjectText = `{Inventory.CostText(nextClaim.Cost)} (needs a tier {nextClaim.RequiresBaseTier} base)`
			prompt.Triggered:Connect(function(who)
				if who == owner then
					expandClaim(owner)
				end
			end)
		end
	end
	folder.Parent = model
	return folder
end

-- Whose claim (if any) a claim hexagon of `radius` at `position` would overlap.
-- Returns the owner's name ("a test claim" for admin ones), or nil if it's clear.
local function overlappingClaim(userId: number?, position: Vector3, radius: number): string?
	for id, b in bases do
		if id ~= userId then
			local otherRadius = claimTierInfo(b.ClaimTier).ClaimRadius
			if Zones.HexesOverlap(b.Origin.Position, otherRadius, position, radius) then
				return `{b.OwnerName}'s`
			end
		end
	end
	for i = #fakeClaims, 1, -1 do
		local fake = fakeClaims[i]
		if not fake.Model.Parent then
			table.remove(fakeClaims, i)
		elseif Zones.HexesOverlap(fake.Position, fake.Radius, position, radius) then
			return "a test"
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Building the model and its prompts
---------------------------------------------------------------------------

local openStash: (Player) -> ()
local stockUp: (Player) -> ()
local plantDynamite: (Base, Player) -> ()
local loot: (Base, Player, boolean?) -> ()
local repair: (Player) -> ()

local function refreshPrompts(b: Base)
	local p = b.Prompts
	if p.Dynamite then
		p.Dynamite:SetAttribute("Active", not b.Raid.Busted and not b.Raid.Fused)
		local need = tierInfo(b.Tier).DynamiteToBust
		p.Dynamite.ObjectText = if b.Raid.Hits > 0 then `{need - b.Raid.Hits} more to bust it open` else `{need} dynamite to bust it open`
	end
	if p.Loot then
		p.Loot:SetAttribute("Active", b.Raid.LootOpen)
	end
	if p.Repair then
		p.Repair:SetAttribute("Active", b.Raid.Busted)
		p.Repair.ObjectText = if b.Raid.RepairPaid then `{math.floor(b.Raid.RepairDone)} of {R.RepairSeconds} s done` else `{Inventory.CostText(repairCost(b.Tier))}, {R.RepairSeconds} s`
	end
	if p.Stock then
		local days = daysLeft(b)
		p.Stock.ObjectText = if days then `{math.floor(days * 10) / 10} of {B.SupplyDays} days left` else ""
	end
	local parts = b.Parts
	local label = parts and parts.Marker:FindFirstChild("Label")
	local text = label and label:FindFirstChildOfClass("TextLabel")
	if text then
		local name = `{b.OwnerName}'s {B.TierNames[b.Faction][b.Tier]}`
		if b.Raid.Busted then
			name ..= "\n(busted open)"
		elseif isOffline(b) then
			name ..= "\n(owner away)"
		end
		text.Text = name
	end
end

local function makePrompt(parent: BasePart, b: Base, name: string, text: string, audience: string, hold: number, key: Enum.KeyCode?): ProximityPrompt
	local prompt = FilteredPrompt.Make(parent, name, text, audience, hold, key)
	prompt:SetAttribute("OwnerUserId", b.UserId)
	prompt:SetAttribute("OwnerFaction", b.Faction)
	b.Prompts[name] = prompt
	return prompt
end

-- (Re)builds the whole model for the base's tier, with prompts and claim markers.
local function rebuildModel(b: Base)
	for _, child in b.Model:GetChildren() do
		child:Destroy()
	end
	b.Prompts = {}
	local built = BaseModels.Build(b.Model, b.Origin, b.Faction, b.Tier, b.OwnerName)
	b.Parts = built

	local stash = makePrompt(built.Stash, b, "Stash", "Open stash", "Owner", 0.3)
	stash.Triggered:Connect(function(who)
		if b.Owner == who then
			openStash(who)
		end
	end)
	if built.Supply then
		local stock = makePrompt(built.Supply, b, "Stock", "Stock up supplies", "Owner", 0.5, Enum.KeyCode.G)
		stock.Triggered:Connect(function(who)
			if b.Owner == who then
				stockUp(who)
			end
		end)
	end
	local dynamite = makePrompt(built.Core, b, "Dynamite", "Plant dynamite", "Enemy", Config.Dynamite.PlantHoldSeconds, Enum.KeyCode.F)
	dynamite.Triggered:Connect(function(who)
		plantDynamite(b, who)
	end)
	local lootPrompt = makePrompt(built.Core, b, "Loot", "Loot base", "OtherFaction", R.LootHoldSeconds)
	lootPrompt.Triggered:Connect(function(who)
		loot(b, who)
	end)
	local repairPrompt = makePrompt(built.Core, b, "Repair", "Repair base", "Owner", 1, Enum.KeyCode.F)
	repairPrompt.Triggered:Connect(function(who)
		if b.Owner == who then
			repair(who)
		end
	end)

	b.Claim = buildClaimMarkers(b.Model, b.Origin, b.ClaimTier, b.Faction, b.OwnerName, b.Owner)
	b.Model:SetAttribute("ClaimTier", b.ClaimTier)
	b.Model:SetAttribute("Tier", b.Tier)
	refreshPrompts(b)
end

local function createBase(player: Player, faction: string, origin: CFrame, tier: number, claimTier: number?, data: { [string]: any }?): Base
	local model = Instance.new("Model")
	model.Name = player.Name .. "_Base"
	model:SetAttribute("OwnerUserId", player.UserId)
	model:SetAttribute("OwnerName", player.DisplayName)
	model:SetAttribute("Faction", faction)
	local b: Base = {
		UserId = player.UserId,
		Owner = player,
		OwnerName = player.DisplayName,
		Faction = faction,
		Model = model,
		Origin = origin,
		Tier = math.clamp(math.floor(tier), 1, B.MaxTier),
		ClaimTier = math.clamp(math.floor(claimTier or LC.StartTier), 1, #LC.Tiers),
		Claim = nil,
		Stash = {},
		StashWeapons = {},
		Supplies = supplyMax(tier),
		Raid = emptyRaid(),
		Offline = nil,
		Parts = nil,
		Prompts = {},
	}
	if data then
		if typeof(data.Stash) == "table" then
			for _, resource in Config.Resources do
				local n = tonumber(data.Stash[resource])
				if n and n > 0 then
					b.Stash[resource] = math.floor(n)
				end
			end
		end
		if typeof(data.StashWeapons) == "table" then
			for _, name in data.StashWeapons do
				if typeof(name) == "string" and Config.Weapons[name] then
					table.insert(b.StashWeapons, name)
				end
			end
		end
		if typeof(data.Supplies) == "table" then
			-- catch up on what it ate while you were away
			local away = math.max(0, now() - (tonumber(data.SavedAt) or now()))
			local upkeep = tierInfo(b.Tier).Upkeep or {}
			for item, max in b.Supplies do
				local saved = tonumber(data.Supplies[item]) or max
				b.Supplies[item] = math.clamp(saved - (upkeep[item] or 0) * away / DAY, 0, max)
			end
		end
		if data.Busted == true then
			b.Raid.Busted = true
		end
	end
	bases[player.UserId] = b
	rebuildModel(b)
	model.Parent = basesFolder
	setClaimAttributes(player, b.ClaimTier)
	publish(b)
	changedEvent:Fire(player)
	return b
end

local function canPlaceAt(player: Player, faction: string, position: Vector3, claimTier: number?): (boolean, string?)
	if Zones.GetZone(position) ~= faction then
		return false, `Your base has to go in {Config.Factions[faction].AreaName}.`
	end
	if Zones.IsInFactionCamp(position, faction) then
		return false, "Move a bit further from the spawn camp."
	end
	if Zones.IsNearTrack(position, Config.Train.TrackClearance + 6) then
		return false, "Too close to the railway. Move away from the tracks."
	end
	local radius = claimTierInfo(claimTier or LC.StartTier).ClaimRadius
	for _, area in Config.Mines.Areas do
		if ((area.Center - position) * Vector3.new(1, 0, 1)).Magnitude < area.Radius + radius then
			return false, `Your land claim would cover the {area.Name}. Move further away.`
		end
	end
	for _, site in Landscape.TollBoothSites do
		if ((site.Position - position) * Vector3.new(1, 0, 1)).Magnitude < radius + 12 then
			return false, "Your land claim would cover a toll booth site by the wagon trail. Move further away."
		end
	end
	local owner = overlappingClaim(player.UserId, position, radius)
	if owner then
		return false, `Your land claim would overlap {owner} land claim. Move further away from their stakes.`
	end
	return true
end

---------------------------------------------------------------------------
-- Placing and upgrading
---------------------------------------------------------------------------

local function place(player: Player)
	local faction = player:GetAttribute("Faction")
	if not faction or baseOf(player) then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end

	-- Find the ground under the player
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character, basesFolder }
	local hit = Workspace:Raycast(root.Position, Vector3.new(0, -50, 0), params)
	local groundY = if hit then hit.Position.Y else 0

	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 0.1 then
		look = Vector3.new(0, 0, -1)
	end
	-- Put the base a few studs in front of the player, facing them
	local center = Vector3.new(root.Position.X, groundY, root.Position.Z) + look.Unit * 8
	local origin = CFrame.lookAt(center, center - look.Unit)

	local old = pending[player]
	local claimTier = player:GetAttribute("PendingClaimTier") or (old and tonumber(old.ClaimTier)) or LC.StartTier
	local ok, reason = canPlaceAt(player, faction, center, claimTier)
	if not ok then
		Notify.Send(player, reason :: string, "error")
		return
	end

	local tier = player:GetAttribute("PendingBaseTier") or (old and tonumber(old.Tier)) or 1
	player:SetAttribute("PendingBaseTier", nil)
	player:SetAttribute("PendingClaimTier", nil)
	pending[player] = nil
	createBase(player, faction, origin, tier, claimTier, old)
	Notify.Send(player, `{B.TierNames[faction][math.clamp(tier, 1, B.MaxTier)]} placed! You'll respawn here. The stakes mark your land claim.`, "gain")
end

-- What a new tier gives you, for the upgrade message.
local UNLOCK_TEXT = {
	[2] = "Your cooking fire heals you faster here, and you can add a dirt processor.",
	[3] = "Your horse comes back sooner, the stash holds more, and Outlaws can run toll booths.",
	[4] = "You can buy a mine and a bigger land claim. Keep the supply box stocked with meat and lumber.",
	[5] = "Wanted status clears faster at home, and toll booths can become toll houses.",
	[6] = "Your dirt processor works twice as fast, mines can become mine shafts, and a Half section claim is for sale.",
	[7] = "You can own one more of each property, and the fire heals even faster.",
	[8] = "Your faction's capstone is unlocked, and a Ranch claim is for sale.",
}

local function setTier(b: Base, tier: number)
	b.Tier = math.clamp(math.floor(tier), 1, B.MaxTier)
	b.Supplies = supplyMax(b.Tier) -- every upgrade comes with a full supply box
	rebuildModel(b)
	publish(b)
	if b.Owner then
		WeaponService.OnBaseTier(b.Owner, b.Tier)
		changedEvent:Fire(b.Owner)
	end
end

local function upgrade(player: Player)
	local b = baseOf(player)
	if not b then
		return
	end
	local nextTier = b.Tier + 1
	if nextTier > B.MaxTier then
		Notify.Send(player, "Your base is already the highest tier.", "error")
		return
	end
	if b.Raid.Busted then
		Notify.Send(player, "Repair your base before you upgrade it.", "error")
		return
	end
	local cost = tierInfo(nextTier).Cost
	if not Inventory.Spend(player, cost) then
		Notify.Send(player, `You need {Inventory.CostText(cost)}. Trade or fight for what you're missing!`, "error")
		return
	end
	setTier(b, nextTier)
	Notify.Send(player, `Upgraded to {B.TierNames[b.Faction][nextTier]} (tier {nextTier})! {UNLOCK_TEXT[nextTier] or ""}`, "gain")
end

expandClaim = function(player: Player)
	local b = baseOf(player)
	if not b then
		return
	end
	local nextTier = b.ClaimTier + 1
	local info = LC.Tiers[nextTier]
	if not info or not info.Cost then
		Notify.Send(player, "Your land claim is already as big as it gets.", "error")
		return
	end
	if b.Tier < (info.RequiresBaseTier or 1) then
		Notify.Send(player, `A {info.Name} claim needs a tier {info.RequiresBaseTier} base.`, "error")
		return
	end
	local owner = overlappingClaim(b.UserId, b.Origin.Position, info.ClaimRadius)
	if owner then
		Notify.Send(player, `A {info.Name} claim here would overlap {owner} land claim.`, "error")
		return
	end
	if not Inventory.Spend(player, info.Cost) then
		Notify.Send(player, `A {info.Name} claim costs {Inventory.CostText(info.Cost)}.`, "error")
		return
	end
	b.ClaimTier = nextTier
	b.Model:SetAttribute("ClaimTier", nextTier)
	b.Claim = buildClaimMarkers(b.Model, b.Origin, nextTier, b.Faction, b.OwnerName, b.Owner)
	setClaimAttributes(player, nextTier)
	Notify.Send(player, `Your land claim is now a {info.Name} ({info.ClaimRadius * 2} studs corner to corner, build area {info.BuildRadius * 2}).`, "gain")
end

---------------------------------------------------------------------------
-- Stash and supplies
---------------------------------------------------------------------------

local function nearBase(player: Player, b: Base): boolean
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and ((root.Position - b.Origin.Position) * Vector3.new(1, 0, 1)).Magnitude <= B.UseRadius
end

local function stashUsable(player: Player, b: Base): boolean
	if not nearBase(player, b) then
		Notify.Send(player, "Go back to your base to use the stash.", "error")
		return false
	end
	if not suppliesOk(b) then
		Notify.Send(player, "Your stash is locked until you stock up the supply box (meat and lumber).", "error")
		return false
	end
	if b.Raid.LootOpen then
		Notify.Send(player, "Your base is busted open and the stash is jammed. Repair the base to get at it.", "error")
		return false
	end
	return true
end

openStash = function(player: Player)
	local b = baseOf(player)
	if b and stashUsable(player, b) then
		Remotes.StashAction:FireClient(player, "Open")
	end
end

local function stashAction(player: Player, action: unknown, what: unknown, amount: unknown)
	local b = baseOf(player)
	if not b or typeof(action) ~= "string" or not stashUsable(player, b) then
		return
	end
	if action == "Put" or action == "Take" then
		if typeof(what) ~= "string" or not table.find(Config.Resources, what) then
			return
		end
		local n = if typeof(amount) == "number" then math.floor(amount) else 0
		if n <= 0 or n ~= n then
			return
		end
		local inStash = b.Stash[what] or 0
		if action == "Put" then
			n = math.min(n, Inventory.Get(player, what), stashCap(b) - inStash)
			if n <= 0 then
				if inStash >= stashCap(b) then
					Notify.Send(player, `Your stash holds {stashCap(b)} {what} at most. Upgrade your base for more room.`, "error")
				end
				return
			end
			Inventory.Add(player, what, -n)
			b.Stash[what] = inStash + n
		else
			n = math.min(n, inStash)
			if n <= 0 then
				return
			end
			b.Stash[what] = inStash - n
			Inventory.Add(player, what, n)
		end
	elseif action == "PutWeapon" then
		if typeof(what) ~= "string" or not WeaponService.Owns(player, what) then
			return
		end
		if #b.StashWeapons >= weaponSlots(b) then
			Notify.Send(player, `Your stash holds {weaponSlots(b)} weapon{if weaponSlots(b) == 1 then "" else "s"} at most.`, "error")
			return
		end
		if WeaponService.Remove(player, what) then
			table.insert(b.StashWeapons, what)
		end
	elseif action == "TakeWeapon" then
		local i = if typeof(what) == "string" then table.find(b.StashWeapons, what) else nil
		if not i then
			return
		end
		if WeaponService.Owns(player, what :: string) then
			Notify.Send(player, "You're already carrying one of those.", "error")
			return
		end
		table.remove(b.StashWeapons, i)
		WeaponService.Give(player, what :: string)
	end
	publish(b)
end

stockUp = function(player: Player)
	local b = baseOf(player)
	if not b or not nearBase(player, b) then
		return
	end
	local max = supplyMax(b.Tier)
	local added = {}
	for item, cap in max do
		local room = math.floor(cap - (b.Supplies[item] or 0))
		local n = math.min(room, Inventory.Get(player, item))
		if n > 0 then
			Inventory.Add(player, item, -n)
			b.Supplies[item] = (b.Supplies[item] or 0) + n
			added[item] = n
		end
	end
	if next(added) then
		Notify.Send(player, `Stocked up the supply box with {Inventory.CostText(added)}.`, "gain")
	elseif suppliesOk(b) and (daysLeft(b) or 0) >= B.SupplyDays - 0.05 then
		Notify.Send(player, "The supply box is already full.")
	else
		local upkeep = tierInfo(b.Tier).Upkeep or {}
		Notify.Send(player, `You need meat and lumber to stock up (it eats {Inventory.CostText(upkeep)} a day).`, "error")
	end
	publish(b)
	refreshPrompts(b)
end

---------------------------------------------------------------------------
-- Raiding
---------------------------------------------------------------------------

-- Dynamite hurts every player in the blast (less further out) and sets off nitro.
local function hurtPlayersNear(position: Vector3, planter: Player)
	local D = Config.Dynamite
	for _, other in Players:GetPlayers() do
		local character = other.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid and humanoid.Health > 0 and not Zones.IsInTown(root.Position) then
			local distance = (root.Position - position).Magnitude
			if distance <= D.BlastRadius then
				if NitroService.Get(other) > 0 then
					NitroService.Detonate(other, planter)
				else
					humanoid:TakeDamage(D.BlastDamage * (1 - 0.5 * (distance / D.BlastRadius)))
				end
			end
		end
	end
end

-- True if an offline looting visit would still find something to take.
local function offlineLootLeft(b: Base): boolean
	local off = b.Offline
	if not off or off.Visits >= R.OfflineMaxVisits then
		return false
	end
	if off.WeaponsTaken < R.OfflineMaxWeapons and #b.StashWeapons > 0 then
		return true
	end
	for resource, base in off.Baseline do
		local perVisit = math.floor(base * R.OfflineVisitFraction)
		if perVisit > 0 and (off.Taken[resource] or 0) < math.floor(base * R.OfflineMaxFraction) and (b.Stash[resource] or 0) > 0 then
			return true
		end
	end
	return false
end

local function bust(b: Base)
	local raid = b.Raid
	raid.Busted = true
	raid.Fused = false
	raid.Hits = 0
	raid.LootLeft = {}
	if isOffline(b) then
		raid.Mode = "Offline"
		raid.LootOpen = offlineLootLeft(b)
	else
		raid.Mode = "Online"
		local any = false
		for resource, amount in b.Stash do
			local take = math.floor(amount * R.OnlineLootFraction)
			if take > 0 then
				raid.LootLeft[resource] = take
				any = true
			end
		end
		raid.WeaponsLeft = math.min(R.OnlineWeapons, #b.StashWeapons)
		raid.LootOpen = any or raid.WeaponsLeft > 0
	end
end

plantDynamite = function(b: Base, player: Player)
	local faction = player:GetAttribute("Faction")
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not faction or faction == b.Faction or player.UserId == b.UserId or not humanoid or humanoid.Health <= 0 then
		return
	end
	local raid = b.Raid
	if raid.Busted or raid.Fused or not b.Parts then
		return
	end
	if Inventory.GetDynamite(player) < 1 then
		Notify.Send(player, "You don't have any dynamite.", "error")
		return
	end
	Inventory.AddDynamite(player, -1)
	raid.Fused = true
	refreshPrompts(b)
	if b.Owner then
		Notify.Send(b.Owner, "Someone planted dynamite on your base!", "error")
	end
	Notify.Send(player, `Dynamite planted! Get back, it blows in {Config.Dynamite.FuseSeconds} seconds.`)
	local core = (b.Parts :: BaseModels.Built).Core
	local stick = Parts.PlantedDynamite(core.CFrame * CFrame.new(0, -2, 0), b.Model)
	task.delay(Config.Dynamite.FuseSeconds, function()
		stick:Destroy()
		if bases[b.UserId] ~= b or not b.Model.Parent then
			return
		end
		local at = core.Position
		local boom = Instance.new("Explosion")
		boom.Position = at
		boom.BlastRadius = 8
		boom.BlastPressure = 0 -- visual only
		boom.DestroyJointRadiusPercent = 0
		boom.Parent = Workspace
		WeaponSounds.PlayAt(at, WeaponSounds.Explosion)
		hurtPlayersNear(at, player)
		raid.Fused = false
		raid.Hits += 1
		raid.HitAt = now()
		attackedEvent:Fire(player)
		local need = tierInfo(b.Tier).DynamiteToBust
		if raid.Hits >= need then
			bust(b)
			if player.Parent then
				Notify.Send(player, if raid.LootOpen then `You busted {b.OwnerName}'s base open! Loot it before it's repaired.` else `You busted {b.OwnerName}'s base open, but there's nothing in it to take.`, "gain")
			end
			if b.Owner then
				Notify.Send(b.Owner, "Your base was busted open! Repair it at your base.", "error")
			end
			publish(b)
			saveOffline(b)
		elseif player.Parent then
			Notify.Send(player, `{need - raid.Hits} more dynamite to bust this base open.`)
		end
		refreshPrompts(b)
	end)
end

local function pickWeapon(b: Base): string?
	if #b.StashWeapons == 0 then
		return nil
	end
	return table.remove(b.StashWeapons, math.random(1, #b.StashWeapons))
end

-- `test` = admin console: lets you loot your own base.
loot = function(b: Base, player: Player, test: boolean?)
	local raid = b.Raid
	if not raid.LootOpen then
		return
	end
	if not test then
		local faction = player:GetAttribute("Faction")
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if not faction or faction == b.Faction or player.UserId == b.UserId or not humanoid or humanoid.Health <= 0 then
			return
		end
	end

	local taken: { [string]: number } = {}
	local weapons: { string } = {}
	if raid.Mode == "Online" then
		for resource, amount in raid.LootLeft do
			local n = math.min(amount, b.Stash[resource] or 0)
			if n > 0 then
				taken[resource] = n
			end
		end
		for _ = 1, raid.WeaponsLeft do
			local w = pickWeapon(b)
			if w then
				table.insert(weapons, w)
			end
		end
		raid.LootLeft = {}
		raid.WeaponsLeft = 0
		raid.LootOpen = false
	else
		local off = b.Offline
		if not off then
			-- the owner came back while it was open: it closes
			raid.LootOpen = false
			refreshPrompts(b)
			return
		end
		for resource, base in off.Baseline do
			local cap = math.floor(base * R.OfflineMaxFraction) - (off.Taken[resource] or 0)
			local n = math.min(math.floor(base * R.OfflineVisitFraction), cap, b.Stash[resource] or 0)
			if n > 0 then
				taken[resource] = n
				off.Taken[resource] = (off.Taken[resource] or 0) + n
			end
		end
		if off.WeaponsTaken < R.OfflineMaxWeapons then
			local w = pickWeapon(b)
			if w then
				table.insert(weapons, w)
				off.WeaponsTaken += 1
			end
		end
		off.Visits += 1
	end

	for resource, n in taken do
		b.Stash[resource] = (b.Stash[resource] or 0) - n
		Inventory.Add(player, resource, n)
	end
	if raid.Mode == "Offline" then
		-- anything left for another visit?
		raid.LootOpen = offlineLootLeft(b)
	end
	for _, w in weapons do
		if not WeaponService.Give(player, w) then
			-- already has one: it drops at their feet
			LootService.DropItems(b.Origin.Position + Vector3.new(0, 1, 0), `{b.OwnerName}'s {Config.Weapons[w].DisplayName}`, {}, { w })
		end
	end
	local parts = {}
	if next(taken) then
		table.insert(parts, Inventory.CostText(taken))
	end
	for _, w in weapons do
		table.insert(parts, `a {Config.Weapons[w].DisplayName}`)
	end
	local what = if #parts > 0 then table.concat(parts, " and ") else "nothing"
	Notify.Send(player, `You looted {what} from {b.OwnerName}'s base.` .. (if raid.LootOpen then " There's more for the next visit." else ""), if #parts > 0 then "gain" else nil)
	if b.Owner then
		Notify.Send(b.Owner, `{player.DisplayName} looted {what} from your base!`, "error")
	end
	publish(b)
	refreshPrompts(b)
	saveOffline(b)
end

repair = function(player: Player)
	local b = baseOf(player)
	if not b or not b.Raid.Busted or not LongAction.CanStart(player) then
		return
	end
	local raid = b.Raid
	if not raid.RepairPaid then
		local cost = repairCost(b.Tier)
		if not Inventory.Spend(player, cost) then
			Notify.Send(player, `Repairing your base costs {Inventory.CostText(cost)}.`, "error")
			return
		end
		raid.RepairPaid = true
	end
	local total = R.RepairSeconds
	local left = math.max(1, math.ceil(total - raid.RepairDone))
	local core = (b.Parts :: BaseModels.Built).Core
	LongAction.Run(player, {
		Action = "Haul",
		Period = 2.6,
		Seconds = 1,
		Rounds = left,
		Text = function()
			return `Repairing your base ({math.floor(raid.RepairDone)} of {total} s)`
		end,
		FaceTowards = core.Position,
		KeepGoing = function()
			return bases[b.UserId] == b and b.Raid == raid and raid.Busted
		end,
		OnRound = function()
			raid.RepairDone = math.min(total, raid.RepairDone + 1)
		end,
	})
	if b.Raid ~= raid or not raid.Busted then
		return
	end
	if raid.RepairDone >= total then
		b.Raid = emptyRaid()
		publish(b)
		refreshPrompts(b)
		Notify.Send(player, "Base repaired. Raiders can't loot it any more.", "gain")
	else
		Notify.Send(player, `Repair paused at {math.floor(raid.RepairDone)} of {total} seconds. Come back to finish it.`)
	end
end

---------------------------------------------------------------------------
-- Owners leaving and coming back
---------------------------------------------------------------------------

local function startOffline(b: Base)
	b.Offline = { Baseline = copy(b.Stash), Visits = 0, Taken = {}, WeaponsTaken = 0 }
end

local function removeBase(b: Base)
	if bases[b.UserId] == b then
		bases[b.UserId] = nil
	end
	b.Model:Destroy()
end

local function ownerLeft(player: Player)
	local b = baseOf(player)
	pending[player] = nil
	if b then
		b.Owner = nil
		startOffline(b)
		b.Model:SetAttribute("OwnerOffline", true)
		-- owner-only prompts (stash, stock, repair, claim) have nobody to show for now
		refreshPrompts(b)
	end
	setClaimAttributes(player, nil)
	clearPublished(player)
	changedEvent:Fire(player)
end

-- The owner is back on this server: take their offline base back over.
local function adoptOffline(player: Player, b: Base)
	b.Owner = player
	b.OwnerName = player.DisplayName
	b.Offline = nil
	if b.Raid.LootOpen and b.Raid.Mode == "Offline" then
		b.Raid.LootOpen = false -- offline looting ends when the owner is back
	end
	b.Model:SetAttribute("OwnerOffline", nil)
	rebuildModel(b)
	setClaimAttributes(player, b.ClaimTier)
	publish(b)
	changedEvent:Fire(player)
	if b.Raid.Busted then
		Notify.Send(player, "Your base was busted open while you were away. Repair it at your base.", "error")
	end
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------

-- For saving: the base (spot, tier, claim, stash, supplies), or the base that
-- still has to be placed again.
function BaseService.GetSaveData(player: Player): { [string]: any }?
	local b = baseOf(player)
	if b then
		return saveData(b)
	end
	return pending[player]
end

-- SaveService hands us a way to write an offline base into its owner's save.
function BaseService.SetOfflineSaver(fn: (number, { [string]: any }) -> ())
	offlineSaver = fn
end

-- For loading: put a saved base back where it was (or take back the offline
-- base still standing on this server).
function BaseService.Restore(player: Player, data)
	local faction = player:GetAttribute("Faction")
	if not faction or baseOf(player) then
		return
	end
	local offline = bases[player.UserId]
	if offline and offline.Owner == nil then
		if offline.Faction == faction then
			adoptOffline(player, offline)
			return
		end
		removeBase(offline)
	end
	if typeof(data) ~= "table" then
		return
	end
	local x, y, z, yaw, tier = tonumber(data.X), tonumber(data.Y), tonumber(data.Z), tonumber(data.Yaw), tonumber(data.Tier)
	if not (x and y and z and yaw and tier) then
		return
	end
	-- A base saved on the other map: its spot means nothing here, so place it again.
	if (data.Layout or "Classic") ~= Config.Map.Layout then
		Notify.Send(player, "This is a different map from where you left your base, so place your base again. Your tier, claim and stash are kept.", "info")
		pending[player] = data
		return
	end
	if Landscape.Relief then
		-- coastal map: the land can have been reshaped since it was saved, so it
		-- goes back on the ground where it stands
		local ground = Landscape.HeightAt(x, z)
		if math.abs(y - ground) > 2 then
			y = ground
		end
	end
	local origin = CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0)
	local claimTier = math.clamp(math.floor(tonumber(data.ClaimTier) or LC.StartTier), 1, #LC.Tiers)
	-- If someone else claimed the spot while you were away, you'll need to place it again
	local ok = canPlaceAt(player, faction, origin.Position, claimTier)
	if not ok then
		Notify.Send(player, "Someone claimed land over your old base spot, so place your base again. Your tier, claim and stash are kept.", "error")
		pending[player] = data
		return
	end
	createBase(player, faction, origin, tier, claimTier, data)
	local b = baseOf(player)
	if b and b.Raid.Busted then
		Notify.Send(player, "Your base was busted open while you were away. Repair it at your base.", "error")
	end
end

-- The land claim a point is in: the owner (nil for a test claim or an
-- offline owner) and true, or nil, false if it's unclaimed.
function BaseService.ClaimAt(position: Vector3): (Player?, boolean)
	for _, b in bases do
		if Zones.InHex(b.Origin.Position, claimTierInfo(b.ClaimTier).ClaimRadius, position) then
			return b.Owner, true
		end
	end
	for _, fake in fakeClaims do
		if fake.Model.Parent and Zones.InHex(fake.Position, fake.Radius, position) then
			return nil, true
		end
	end
	return nil, false
end

-- Admin console: changes a player's claim tier for free.
-- Fails if the bigger claim would overlap someone else's.
function BaseService.SetClaimTier(player: Player, claimTier: number): (boolean, string)
	local b = baseOf(player)
	claimTier = math.clamp(math.floor(claimTier), 1, #LC.Tiers)
	if not b then
		player:SetAttribute("PendingClaimTier", claimTier)
		return true, `Your next base will start with a {claimTierInfo(claimTier).Name} claim.`
	end
	local info = claimTierInfo(claimTier)
	local owner = overlappingClaim(b.UserId, b.Origin.Position, info.ClaimRadius)
	if owner then
		return false, `A {info.Name} claim here would overlap {owner} land claim.`
	end
	b.ClaimTier = claimTier
	b.Model:SetAttribute("ClaimTier", claimTier)
	b.Claim = buildClaimMarkers(b.Model, b.Origin, claimTier, b.Faction, b.OwnerName, b.Owner)
	setClaimAttributes(player, claimTier)
	return true, `Your land claim is now a {info.Name} ({info.ClaimRadius * 2} studs corner to corner, build area {info.BuildRadius * 2}).`
end

-- Admin console: a test land claim (no owner) at a spot, to try placing a base
-- next to. Destroy the model to remove it.
function BaseService.AdminTestClaim(position: Vector3): Model
	local model = Instance.new("Model")
	model.Name = "TestLandClaim"
	model:SetAttribute("AdminSpawned", true)
	local origin = CFrame.new(position.X, Landscape.GroundY(position.X, position.Z), position.Z)
	buildClaimMarkers(model, origin, LC.StartTier, nil, "Test", nil)
	model.Parent = basesFolder
	table.insert(fakeClaims, { Position = origin.Position, Radius = claimTierInfo(LC.StartTier).ClaimRadius, Model = model })
	return model
end

-- Centre of the player's base, or nil if they haven't placed one.
function BaseService.GetBasePosition(player: Player): Vector3?
	local b = baseOf(player)
	return if b then b.Origin.Position else nil
end

-- The player's base: its model, origin (on the ground, facing out) and tier, or nil.
function BaseService.GetInfo(player: Player): (Model?, CFrame?, number)
	local b = baseOf(player)
	if not b then
		return nil, nil, 0
	end
	return b.Model, b.Origin, b.Tier
end

-- The player's base tier (0 = no base).
function BaseService.GetTier(player: Player): number
	local b = baseOf(player)
	return if b then b.Tier else 0
end

-- A perk from Config.Bases.Tiers for the player's base, or nil. Perks pause
-- (fall back to tier 2's) while the base's upkeep is unpaid.
function BaseService.Perk(player: Player, key: string): any
	local b = baseOf(player)
	if not b then
		return nil
	end
	return tierInfo(perkTier(b))[key]
end

-- True if the player's base has its tier 8 faction capstone working
-- (name from Config.Bases.Capstones: "Corral", "SecondProcessor", "Hideout").
function BaseService.HasCapstone(player: Player, name: string): boolean
	local b = baseOf(player)
	return b ~= nil and tierInfo(perkTier(b)).Capstone == true and B.Capstones[b.Faction] == name
end

-- Admin console: set your base's tier for free (any tier 1 to 8).
function BaseService.AdminSetTier(player: Player, tier: number): (boolean, string)
	local b = baseOf(player)
	if not b then
		return false, "Place a base first (Base button)."
	end
	setTier(b, tier)
	return true, `Your base is now {B.TierNames[b.Faction][b.Tier]} (tier {b.Tier}). The supply box is full.`
end

-- Admin console: fill every resource in your stash to `amount` (capped), and fill the weapon slots.
function BaseService.AdminFillStash(player: Player, amount: number): (boolean, string)
	local b = baseOf(player)
	if not b then
		return false, "Place a base first (Base button)."
	end
	local n = math.clamp(math.floor(amount), 0, stashCap(b))
	for _, resource in Config.Resources do
		b.Stash[resource] = n
	end
	local names = {}
	for name, stats in Config.Weapons do
		if stats.CraftCost then
			table.insert(names, name)
		end
	end
	table.sort(names)
	while #b.StashWeapons < weaponSlots(b) and #names > 0 do
		table.insert(b.StashWeapons, table.remove(names, 1) :: string)
	end
	publish(b)
	return true, `Your stash now has {n} of each resource and {#b.StashWeapons} weapon(s).`
end

-- Admin console: set the supply box to `days` of upkeep (0 = run dry).
function BaseService.AdminSetSupplies(player: Player, days: number): (boolean, string)
	local b = baseOf(player)
	if not b then
		return false, "Place a base first (Base button)."
	end
	local upkeep = tierInfo(b.Tier).Upkeep
	if not upkeep then
		return false, "Your base has no upkeep. Upkeep starts at tier 4 ('basetier 4')."
	end
	days = math.clamp(days, 0, B.SupplyDays)
	for item, perDay in upkeep do
		b.Supplies[item] = perDay * days
	end
	publish(b)
	refreshPrompts(b)
	changedEvent:Fire(player)
	return true, if days <= 0 then "Supply box emptied: your tier 3+ perks are paused and the stash is locked." else `Supply box set to {days} days.`
end

-- Admin console: bust your own base open as if it had been dynamited.
function BaseService.AdminBust(player: Player): (boolean, string)
	local b = baseOf(player)
	if not b then
		return false, "Place a base first (Base button)."
	end
	if b.Raid.Busted then
		return false, "Your base is already busted. Repair it (F at your base) or loot it with 'baseloot'."
	end
	bust(b)
	publish(b)
	refreshPrompts(b)
	return true, `Base busted open ({b.Raid.Mode} rules). Loot it with 'baseloot', repair it with F at your base.`
end

-- Admin console: loot your own busted base, as a raider would.
function BaseService.AdminLoot(player: Player): (boolean, string)
	local b = baseOf(player)
	if not b then
		return false, "Place a base first (Base button)."
	end
	if not b.Raid.LootOpen then
		return false, if b.Raid.Busted then "Nothing left to loot. Repair it (F at your base)." else "Your base isn't busted open. Try 'basebust'."
	end
	loot(b, player, true)
	return true, "Looted (see the message for what was taken)."
end

-- Admin console: treat your base as if you were offline (looting uses the
-- offline rules), or back to normal.
function BaseService.AdminSetOffline(player: Player, on: boolean): (boolean, string)
	local b = baseOf(player)
	if not b then
		return false, "Place a base first (Base button)."
	end
	if on then
		startOffline(b)
		refreshPrompts(b)
		return true, "Your base now follows the offline raid rules (3% a visit, 5 visits, 15%, 1 weapon). 'baseoffline off' to stop."
	end
	b.Offline = nil
	if b.Raid.LootOpen and b.Raid.Mode == "Offline" then
		b.Raid.LootOpen = false
	end
	refreshPrompts(b)
	return true, "Your base is back to normal (online) raid rules; the offline counts are reset."
end

-- Admin console: a short status line about your base.
function BaseService.AdminStatus(player: Player): (boolean, string)
	local b = baseOf(player)
	if not b then
		return false, "You have no base."
	end
	local days = daysLeft(b)
	local raid = b.Raid
	local parts = {
		`{B.TierNames[b.Faction][b.Tier]} (tier {b.Tier}, perks from tier {perkTier(b)})`,
		`stash cap {stashCap(b)}, {#b.StashWeapons}/{weaponSlots(b)} weapons`,
		if days then `{math.floor(days * 10) / 10} days of supplies` else "no upkeep",
		if raid.Busted then `busted ({raid.Mode}, loot {if raid.LootOpen then "open" else "closed"})` else `{raid.Hits}/{tierInfo(b.Tier).DynamiteToBust} dynamite`,
	}
	if b.Offline then
		table.insert(parts, `offline rules: {b.Offline.Visits} visits, {b.Offline.WeaponsTaken} weapons taken`)
	end
	return true, table.concat(parts, "; ")
end

-- Where the player should respawn (nil = their faction's spawn camp).
function BaseService.GetSpawnCFrame(player: Player): CFrame?
	local b = baseOf(player)
	if not b then
		return nil
	end
	return b.Origin * CFrame.new(4, 3, -4)
end

function BaseService.Init()
	basesFolder = Instance.new("Folder")
	basesFolder.Name = "Bases"
	basesFolder.Parent = Workspace

	Remotes.BaseAction.OnServerEvent:Connect(function(player: Player, action: unknown)
		if action == "Place" then
			place(player)
		elseif action == "Upgrade" then
			upgrade(player)
		end
	end)
	Remotes.StashAction.OnServerEvent:Connect(stashAction)

	-- An owner who joins another server takes their base with them: the
	-- offline copy here goes away.
	task.spawn(function()
		pcall(function()
			MessagingService:SubscribeAsync(ONLINE_TOPIC, function(message)
				local data = message.Data
				if typeof(data) ~= "table" or data.JobId == game.JobId then
					return
				end
				local b = bases[tonumber(data.UserId) or -1]
				if b and b.Owner == nil then
					removeBase(b)
				end
			end)
		end)
	end)
	Players.PlayerAdded:Connect(function(player)
		task.spawn(function()
			pcall(function()
				MessagingService:PublishAsync(ONLINE_TOPIC, { UserId = player.UserId, JobId = game.JobId })
			end)
		end)
	end)

	Players.PlayerRemoving:Connect(function(player)
		-- deferred so the save system can read the base first
		task.defer(ownerLeft, player)
	end)

	-- Every second: the cooking fire heals; every 10 seconds: upkeep and raid damage wearing off
	task.spawn(function()
		local sinceTick = 0
		while true do
			task.wait(1)
			for _, b in bases do
				local player = b.Owner
				local heal = tierInfo(perkTier(b)).HealPerSecond or 0
				if player and heal > 0 then
					local character = player.Character
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if humanoid and root and humanoid.Health > 0 then
						if (root.Position - b.Origin.Position).Magnitude <= B.HealRadius then
							humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + heal)
						end
					end
				end
			end
			sinceTick += 1
			if sinceTick >= 10 then
				local dt = sinceTick
				sinceTick = 0
				for _, b in bases do
					local wasOk = suppliesOk(b)
					local upkeep = tierInfo(b.Tier).Upkeep
					if upkeep then
						for item, perDay in upkeep do
							b.Supplies[item] = math.max(0, (b.Supplies[item] or 0) - perDay * dt / DAY)
						end
					end
					local raid = b.Raid
					if raid.Hits > 0 and not raid.Busted and not raid.Fused and now() - raid.HitAt >= R.DamageFadeSeconds then
						raid.Hits = 0
					end
					refreshPrompts(b)
					publish(b)
					if wasOk ~= suppliesOk(b) and b.Owner then
						changedEvent:Fire(b.Owner)
						if not suppliesOk(b) then
							Notify.Send(b.Owner, "Your base's supply box is empty! Perks are paused and the stash is locked until you stock up.", "error")
						end
					end
				end
			end
		end
	end)
end

return BaseService
