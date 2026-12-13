--[[
	BaseService: placing and upgrading a player's base.

	Tier 1 (free): Settlers "Tent", Warriors "Brush shelter", Outlaws "Bedroll camp".
	  Spawn point, bedroll and campfire. You respawn here once it's placed.
	Tier 2 (costs all three resources): adds a lean-to roof, a storage chest and a
	  cooking fire that heals you faster while you're near your base.

	Rules: bases go in your own faction's area, outside the faction spawn camp.
	One base per player. Bases can't be attacked yet (open question in the
	design doc).

	Land claims: a base claims a circle around it (Config.Bases.LandClaim),
	marked with stakes in the faction colour. Nobody can place a base whose
	claim would overlap yours. Inside the claim there's a smaller build area
	(white pegs) for building later; buying bigger claim tiers to expand is
	planned (tiers are in the config, not for sale yet). The claim tier is
	saved with the base.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local WeaponService = require(script.Parent.WeaponService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local B = Config.Bases

local BaseService = {}

-- Fired as (player) whenever a player's base is placed, upgraded or removed
-- (the dirt processor add-on listens to this).
local changedEvent = Instance.new("BindableEvent")
BaseService.Changed = changedEvent.Event

type BaseInfo = { Model: Model, Origin: CFrame, Tier: number, ClaimTier: number, Claim: Folder? }
local bases: { [Player]: BaseInfo } = {}
local basesFolder: Folder

local LC = B.LandClaim
-- Test claims from the admin console (no owner), so you can try placing next to one
type FakeClaim = { Position: Vector3, Radius: number, Model: Model }
local fakeClaims: { FakeClaim } = {}

local function claimTierInfo(tier: number)
	return LC.Tiers[math.clamp(math.floor(tier), 1, #LC.Tiers)]
end

local LOOKS = {
	Settlers = { Color = Color3.fromRGB(230, 220, 195), Material = Enum.Material.Fabric },
	Warriors = { Color = Color3.fromRGB(110, 125, 70), Material = Enum.Material.Grass },
	Outlaws = { Color = Color3.fromRGB(140, 120, 90), Material = Enum.Material.Fabric },
}

-- An A-frame shelter: two slanted panels meeting at the top.
local function aFrame(model: Model, origin: CFrame, halfWidth: number, height: number, depth: number, look)
	local slope = math.sqrt(halfWidth * halfWidth + height * height)
	local angle = math.atan2(height, halfWidth)
	for _, side in { -1, 1 } do
		Parts.Block({
			Name = "TentPanel",
			Size = Vector3.new(slope, 0.25, depth),
			CFrame = origin * CFrame.new(side * halfWidth / 2, height / 2, 0) * CFrame.Angles(0, 0, -side * angle),
			Color = look.Color,
			Material = look.Material,
			Parent = model,
		})
	end
end

local function campfire(model: Model, cf: CFrame)
	local pit = Parts.Block({
		Name = "Campfire",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 3, 3),
		CFrame = cf * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(60, 55, 50),
		Material = Enum.Material.Slate,
		Parent = model,
	})
	local fire = Instance.new("Fire")
	fire.Size = 4
	fire.Heat = 6
	fire.Parent = pit
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 170, 80)
	light.Range = 14
	light.Parent = pit
end

local function buildTier1(model: Model, origin: CFrame, faction: string, ownerName: string)
	local look = LOOKS[faction]
	if faction == "Outlaws" then
		-- Bedroll camp: a single tarp lean
		Parts.Block({
			Name = "Tarp",
			Size = Vector3.new(6, 0.25, 7),
			CFrame = origin * CFrame.new(0, 2.2, 0) * CFrame.Angles(0, 0, math.rad(35)),
			Color = look.Color,
			Material = look.Material,
			Parent = model,
		})
	else
		aFrame(model, origin, if faction == "Warriors" then 2.6 else 3, if faction == "Warriors" then 3.6 else 4.2, 7, look)
	end

	Parts.Block({
		Name = "Bedroll",
		Size = Vector3.new(2.2, 0.5, 5),
		CFrame = origin * CFrame.new(0, 0.25, 0),
		Color = Color3.fromRGB(150, 50, 45),
		Material = Enum.Material.Fabric,
		CanCollide = false,
		Parent = model,
	})
	campfire(model, origin * CFrame.new(0, 0, -5))

	local marker = Parts.Block({
		Name = "SpawnPoint",
		Size = Vector3.new(2, 0.2, 2),
		CFrame = origin * CFrame.new(4, 0.1, -4),
		Transparency = 1,
		CanCollide = false,
		Parent = model,
	})
	local tierName = B.TierNames[faction][1]
	Parts.Label(marker, `{ownerName}'s {tierName}`, Config.Factions[faction].Color, 80, 7)
end

local function buildTier2(model: Model, origin: CFrame, faction: string)
	local look = LOOKS[faction]
	-- Lean-to roof on posts beside the shelter
	for _, x in { 5, 9 } do
		for _, z in { -2, 2 } do
			Parts.Post((origin * CFrame.new(x, 0, z)).Position, 0.25, 4.5, {
				Name = "Post",
				Color = Color3.fromRGB(100, 70, 45),
				Material = Enum.Material.Wood,
				Parent = model,
			})
		end
	end
	Parts.Block({
		Name = "LeanToRoof",
		Size = Vector3.new(6, 0.25, 6),
		CFrame = origin * CFrame.new(7, 4.6, 0) * CFrame.Angles(0, 0, math.rad(12)),
		Color = look.Color,
		Material = look.Material,
		Parent = model,
	})
	Parts.Block({
		Name = "StorageChest",
		Size = Vector3.new(3, 2, 2),
		CFrame = origin * CFrame.new(7, 1, 0),
		Color = Color3.fromRGB(110, 75, 40),
		Material = Enum.Material.WoodPlanks,
		Parent = model,
	})
	-- Cooking rack over the fire
	Parts.Block({
		Name = "CookingRack",
		Size = Vector3.new(4, 0.25, 0.25),
		CFrame = origin * CFrame.new(0, 3, -5),
		Color = Color3.fromRGB(60, 45, 30),
		Material = Enum.Material.Wood,
		Parent = model,
	})

	local marker = model:FindFirstChild("SpawnPoint")
	local label = marker and marker:FindFirstChild("Label")
	local text = label and label:FindFirstChildOfClass("TextLabel")
	if text then
		text.Text = `{model:GetAttribute("OwnerName")}'s {B.TierNames[faction][2]}`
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

-- Stakes with faction flags around the claim, white pegs around the build area
-- and a sign at the front. Replaces any old markers in the model.
local function buildClaimMarkers(model: Model, origin: CFrame, claimTier: number, faction: string?, ownerName: string): Folder
	local old = model:FindFirstChild("LandClaim")
	if old then
		old:Destroy()
	end
	local info = claimTierInfo(claimTier)
	local folder = Instance.new("Folder")
	folder.Name = "LandClaim"
	local flagColor = if faction and Config.Factions[faction] then Config.Factions[faction].Color else Color3.fromRGB(200, 200, 200)
	local centre = origin.Position
	local n = math.max(12, math.floor(2 * math.pi * info.ClaimRadius / LC.StakeSpacing))
	for i = 0, n - 1 do
		local a = i / n * math.pi * 2
		stake(folder, centre.X + math.cos(a) * info.ClaimRadius, centre.Z + math.sin(a) * info.ClaimRadius, 3, 0.2, Color3.fromRGB(110, 80, 50), flagColor)
	end
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		stake(folder, centre.X + math.cos(a) * info.BuildRadius, centre.Z + math.sin(a) * info.BuildRadius, 1, 0.15, Color3.fromRGB(235, 230, 220))
	end
	-- sign at the front edge of the claim
	local front = centre + origin.LookVector * Vector3.new(1, 0, 1) * (info.ClaimRadius - 2)
	if Landscape.WaterDistance(front.X, front.Z) >= 1 then
		local sign = Parts.Post(Vector3.new(front.X, Landscape.GroundY(front.X, front.Z), front.Z), 0.25, 4, {
			Name = "ClaimSign",
			Color = Color3.fromRGB(110, 80, 50),
			Material = Enum.Material.Wood,
			Parent = folder,
		})
		Parts.Label(sign, `{ownerName}'s land claim ({info.Name})`, Color3.fromRGB(255, 235, 200), 60, 3)
	end
	folder.Parent = model
	return folder
end

local function setClaimAttributes(player: Player, claimTier: number?)
	local info = if claimTier then claimTierInfo(claimTier) else nil
	player:SetAttribute("ClaimTier", claimTier)
	player:SetAttribute("ClaimRadius", info and info.ClaimRadius)
	player:SetAttribute("BuildRadius", info and info.BuildRadius)
end

-- Whose claim (if any) a claim of `radius` at `position` would overlap.
-- Returns the owner's name ("a test claim" for admin ones), or nil if it's clear.
local function overlappingClaim(player: Player?, position: Vector3, radius: number): string?
	local flat = Vector3.new(1, 0, 1)
	for other, info in bases do
		if other ~= player then
			local otherRadius = claimTierInfo(info.ClaimTier).ClaimRadius
			if ((info.Origin.Position - position) * flat).Magnitude < radius + otherRadius then
				return `{other.DisplayName}'s`
			end
		end
	end
	for i = #fakeClaims, 1, -1 do
		local fake = fakeClaims[i]
		if not fake.Model.Parent then
			table.remove(fakeClaims, i)
		elseif ((fake.Position - position) * flat).Magnitude < radius + fake.Radius then
			return "a test"
		end
	end
	return nil
end

local function buildBase(player: Player, faction: string, origin: CFrame, tier: number, claimTier: number?)
	local model = Instance.new("Model")
	model.Name = player.Name .. "_Base"
	model:SetAttribute("OwnerUserId", player.UserId)
	model:SetAttribute("OwnerName", player.DisplayName)
	model:SetAttribute("Faction", faction)
	buildTier1(model, origin, faction, player.DisplayName)
	if tier >= 2 then
		buildTier2(model, origin, faction)
	end
	local claimN = math.clamp(math.floor(claimTier or LC.StartTier), 1, #LC.Tiers)
	local claim = buildClaimMarkers(model, origin, claimN, faction, player.DisplayName)
	model:SetAttribute("ClaimTier", claimN)
	model.Parent = basesFolder
	bases[player] = { Model = model, Origin = origin, Tier = tier, ClaimTier = claimN, Claim = claim }
	player:SetAttribute("BaseTier", tier)
	setClaimAttributes(player, claimN)
	changedEvent:Fire(player)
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
	local owner = overlappingClaim(player, position, radius)
	if owner then
		return false, `Your land claim would overlap {owner} land claim. Move further away from their stakes.`
	end
	return true
end

local function place(player: Player)
	local faction = player:GetAttribute("Faction")
	if not faction or bases[player] then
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

	local claimTier = player:GetAttribute("PendingClaimTier") or LC.StartTier
	local ok, reason = canPlaceAt(player, faction, center, claimTier)
	if not ok then
		Notify.Send(player, reason :: string, "error")
		return
	end

	local tier = player:GetAttribute("PendingBaseTier") or 1
	player:SetAttribute("PendingBaseTier", nil)
	player:SetAttribute("PendingClaimTier", nil)
	buildBase(player, faction, origin, tier, claimTier)
	Notify.Send(player, `{B.TierNames[faction][1]} placed! You'll respawn here. The stakes mark your land claim.`, "gain")
end

local function upgrade(player: Player)
	local info = bases[player]
	local faction = player:GetAttribute("Faction")
	if not info or not faction then
		return
	end
	local nextTier = info.Tier + 1
	if nextTier > B.MaxTier then
		Notify.Send(player, "That's the highest tier in this test build.", "error")
		return
	end
	local cost = B.UpgradeCost[nextTier]
	if not Inventory.Spend(player, cost) then
		Notify.Send(player, `You need {Inventory.CostText(cost)}. Trade or fight for what you're missing!`, "error")
		return
	end
	buildTier2(info.Model, info.Origin, faction)
	info.Tier = nextTier
	player:SetAttribute("BaseTier", nextTier)
	WeaponService.OnBaseTier(player, nextTier)
	changedEvent:Fire(player)
	Notify.Send(player, `Upgraded to {B.TierNames[faction][nextTier]}! Your cooking fire heals you faster here. You can add a dirt processor now.`, "gain")
end

-- For saving: where the base is and what tier it is.
function BaseService.GetSaveData(player: Player): { [string]: number }?
	local info = bases[player]
	if not info then
		return nil
	end
	local look = info.Origin.LookVector
	return {
		Tier = info.Tier,
		ClaimTier = info.ClaimTier,
		X = info.Origin.Position.X,
		Y = info.Origin.Position.Y,
		Z = info.Origin.Position.Z,
		Yaw = math.atan2(-look.X, -look.Z),
	}
end

-- For loading: put a saved base back where it was.
function BaseService.Restore(player: Player, data)
	local faction = player:GetAttribute("Faction")
	if not faction or bases[player] or typeof(data) ~= "table" then
		return
	end
	local x, y, z, yaw, tier = tonumber(data.X), tonumber(data.Y), tonumber(data.Z), tonumber(data.Yaw), tonumber(data.Tier)
	if not (x and y and z and yaw and tier) then
		return
	end
	local origin = CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0)
	local claimTier = math.clamp(math.floor(tonumber(data.ClaimTier) or LC.StartTier), 1, #LC.Tiers)
	-- If someone else claimed the spot while you were away, you'll need to place it again
	local ok = canPlaceAt(player, faction, origin.Position, claimTier)
	if not ok then
		Notify.Send(player, "Someone claimed land over your old base spot, so place your base again. Your tier and claim are kept.", "error")
		player:SetAttribute("PendingBaseTier", math.clamp(tier, 1, B.MaxTier))
		player:SetAttribute("PendingClaimTier", claimTier)
		return
	end
	buildBase(player, faction, origin, math.clamp(math.floor(tier), 1, B.MaxTier), claimTier)
end

-- The land claim a point is in: the owner (nil for a test claim) and true,
-- or nil, false if it's unclaimed. For future checks (building, etc).
function BaseService.ClaimAt(position: Vector3): (Player?, boolean)
	local flat = Vector3.new(1, 0, 1)
	for owner, info in bases do
		if ((info.Origin.Position - position) * flat).Magnitude <= claimTierInfo(info.ClaimTier).ClaimRadius then
			return owner, true
		end
	end
	for _, fake in fakeClaims do
		if fake.Model.Parent and ((fake.Position - position) * flat).Magnitude <= fake.Radius then
			return nil, true
		end
	end
	return nil, false
end

-- Changes a player's claim tier (admin console now; buying tiers later).
-- Fails if the bigger claim would overlap someone else's.
function BaseService.SetClaimTier(player: Player, claimTier: number): (boolean, string)
	local info = bases[player]
	claimTier = math.clamp(math.floor(claimTier), 1, #LC.Tiers)
	if not info then
		player:SetAttribute("PendingClaimTier", claimTier)
		return true, `Your next base will start with a {claimTierInfo(claimTier).Name} claim.`
	end
	local tierInfo = claimTierInfo(claimTier)
	local owner = overlappingClaim(player, info.Origin.Position, tierInfo.ClaimRadius)
	if owner then
		return false, `A {tierInfo.Name} claim here would overlap {owner} land claim.`
	end
	info.ClaimTier = claimTier
	info.Model:SetAttribute("ClaimTier", claimTier)
	info.Claim = buildClaimMarkers(info.Model, info.Origin, claimTier, player:GetAttribute("Faction"), player.DisplayName)
	setClaimAttributes(player, claimTier)
	return true, `Your land claim is now a {tierInfo.Name} ({tierInfo.ClaimRadius} stud radius, build area {tierInfo.BuildRadius}).`
end

-- Admin console: a test land claim (no owner) at a spot, to try placing a base
-- next to. Destroy the model to remove it.
function BaseService.AdminTestClaim(position: Vector3): Model
	local model = Instance.new("Model")
	model.Name = "TestLandClaim"
	model:SetAttribute("AdminSpawned", true)
	local origin = CFrame.new(position.X, Landscape.GroundY(position.X, position.Z), position.Z)
	buildClaimMarkers(model, origin, LC.StartTier, nil, "Test")
	model.Parent = basesFolder
	table.insert(fakeClaims, { Position = origin.Position, Radius = claimTierInfo(LC.StartTier).ClaimRadius, Model = model })
	return model
end

-- Centre of the player's base, or nil if they haven't placed one.
function BaseService.GetBasePosition(player: Player): Vector3?
	local info = bases[player]
	return if info then info.Origin.Position else nil
end

-- The player's base: its model, origin (on the ground, facing out) and tier, or nil.
function BaseService.GetInfo(player: Player): (Model?, CFrame?, number)
	local info = bases[player]
	if not info then
		return nil, nil, 0
	end
	return info.Model, info.Origin, info.Tier
end

-- Admin console: set your base's tier (builds the tier 2 parts if needed).
function BaseService.AdminSetTier(player: Player, tier: number): (boolean, string)
	local info = bases[player]
	local faction = player:GetAttribute("Faction")
	if not info or not faction then
		return false, "Place a base first (Base button)."
	end
	tier = math.clamp(math.floor(tier), 1, B.MaxTier)
	if tier >= 2 and info.Tier < 2 then
		buildTier2(info.Model, info.Origin, faction)
		info.Tier = 2
		player:SetAttribute("BaseTier", 2)
		WeaponService.OnBaseTier(player, 2)
		changedEvent:Fire(player)
	end
	return true, `Your base is tier {info.Tier}.`
end

-- Where the player should respawn (nil = their faction's spawn camp).
function BaseService.GetSpawnCFrame(player: Player): CFrame?
	local info = bases[player]
	if not info then
		return nil
	end
	return info.Origin * CFrame.new(4, 3, -4)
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

	Players.PlayerRemoving:Connect(function(player)
		-- deferred so the save system can read the base first
		task.defer(function()
			local info = bases[player]
			if info then
				info.Model:Destroy()
				bases[player] = nil
			end
			setClaimAttributes(player, nil)
			changedEvent:Fire(player)
		end)
	end)

	-- Tier 2 cooking fire: heal near your own base
	task.spawn(function()
		while true do
			task.wait(1)
			for player, info in bases do
				if info.Tier >= 2 then
					local character = player.Character
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if humanoid and root and humanoid.Health > 0 then
						if (root.Position - info.Origin.Position).Magnitude <= B.HealRadius then
							humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + B.HealPerSecond)
						end
					end
				end
			end
		end
	end)
end

return BaseService
