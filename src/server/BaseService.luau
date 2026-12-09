--[[
	BaseService: placing and upgrading a player's base.

	Tier 1 (free): Settlers "Tent", Warriors "Brush shelter", Outlaws "Bedroll camp".
	  Spawn point, bedroll and campfire. You respawn here once it's placed.
	Tier 2 (costs all three resources): adds a lean-to roof, a storage chest and a
	  cooking fire that heals you faster while you're near your base.

	Rules: bases go in your own faction's area, outside the faction spawn camp,
	and not right on top of another base. One base per player. Bases can't be
	attacked yet (open question in the design doc). Bases aren't saved yet.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local WeaponService = require(script.Parent.WeaponService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local B = Config.Bases

local BaseService = {}

type BaseInfo = { Model: Model, Origin: CFrame, Tier: number }
local bases: { [Player]: BaseInfo } = {}
local basesFolder: Folder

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

local function buildBase(player: Player, faction: string, origin: CFrame, tier: number)
	local model = Instance.new("Model")
	model.Name = player.Name .. "_Base"
	model:SetAttribute("OwnerUserId", player.UserId)
	model:SetAttribute("OwnerName", player.DisplayName)
	model:SetAttribute("Faction", faction)
	buildTier1(model, origin, faction, player.DisplayName)
	if tier >= 2 then
		buildTier2(model, origin, faction)
	end
	model.Parent = basesFolder
	bases[player] = { Model = model, Origin = origin, Tier = tier }
	player:SetAttribute("BaseTier", tier)
end

local function canPlaceAt(player: Player, faction: string, position: Vector3): (boolean, string?)
	if Zones.GetZone(position) ~= faction then
		return false, `Your base has to go in {Config.Factions[faction].AreaName}.`
	end
	if Zones.IsInFactionCamp(position, faction) then
		return false, "Move a bit further from the spawn camp."
	end
	if Zones.IsNearTrack(position, Config.Train.TrackClearance + 6) then
		return false, "Too close to the railway. Move away from the tracks."
	end
	for other, info in bases do
		if other ~= player then
			local d = (info.Origin.Position - position) * Vector3.new(1, 0, 1)
			if d.Magnitude < B.MinDistanceBetweenBases then
				return false, "Too close to another base. Move over a little."
			end
		end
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

	local ok, reason = canPlaceAt(player, faction, root.Position)
	if not ok then
		Notify.Send(player, reason :: string, "error")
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

	local tier = player:GetAttribute("PendingBaseTier") or 1
	player:SetAttribute("PendingBaseTier", nil)
	buildBase(player, faction, origin, tier)
	Notify.Send(player, `{B.TierNames[faction][1]} placed! You'll respawn here.`, "gain")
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
	Notify.Send(player, `Upgraded to {B.TierNames[faction][nextTier]}! Your cooking fire heals you faster here.`, "gain")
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
	-- If someone else built on the spot while you were away, you'll need to place it again
	local ok = canPlaceAt(player, faction, origin.Position)
	if not ok then
		Notify.Send(player, "Your old base spot is taken now, so place your base again. Your tier is kept.", "error")
		player:SetAttribute("PendingBaseTier", math.clamp(tier, 1, B.MaxTier))
		return
	end
	buildBase(player, faction, origin, math.clamp(math.floor(tier), 1, B.MaxTier))
end

-- Centre of the player's base, or nil if they haven't placed one.
function BaseService.GetBasePosition(player: Player): Vector3?
	local info = bases[player]
	return if info then info.Origin.Position else nil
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
