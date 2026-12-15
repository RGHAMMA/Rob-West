--[[
	BanditService: NPC bandit camps in no-man's-land (design doc section 11).

	Each camp has a few bandits who stroll around their campfire. When someone
	comes close they shoot, close in to about 26 studs and circle sideways for
	a better angle. They give up and head back to camp once the target is far
	enough from the camp (LeashRadius), and they're slower than a running
	player, so you can always get away. Every bandit drops a
	small bag of a random resource. Once a camp is cleared it fills up again
	after a couple of minutes.

	The ghost town (GhostTownService) reuses these camps with tougher "ghost" outlaws.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Parts = require(script.Parent.Parts)
local LootService = require(script.Parent.LootService)
local NpcGun = require(script.Parent.NpcGun)

local B = Config.Bandits

local BanditService = {}

-- Fired as (campName: string, position: Vector3, lastKiller: Player?) when a camp is cleared.
local clearedEvent = Instance.new("BindableEvent")
BanditService.CampCleared = clearedEvent.Event

export type CampSpec = {
	Name: string,
	Position: Vector3,
	Count: number,
	Health: number,
	Damage: number,
	Look: string, -- "Bandit" or "Ghost"
	BuildScenery: boolean?,
	NoRespawn: boolean?, -- admin-spawned: the camp is forgotten once cleared
}

type Camp = { Spec: CampSpec, Bandits: { Model }, Cleared: boolean }

-- What each bandit is doing (keyed by model)
type Brain = {
	Camp: Camp,
	Target: Model?,
	NextMoveAt: number,
	StrafeSide: number,
	LastPos: Vector3,
	Track: AnimationTrack?,
}
local brains: { [Model]: Brain } = {}
local RUN_ANIMATION = "rbxassetid://507767714" -- Roblox's default R15 run
local think: (Model, Humanoid, BasePart, Brain, number, { [Model]: number }) -> ()

local camps: { Camp } = {}
local folder: Folder
local rng = Random.new()

local function buildScenery(spec: CampSpec, parent: Instance)
	local center = spec.Position
	local camp = Assets.Clone("Campfire")
	if camp then
		camp:PivotTo(CFrame.new(center))
		Assets.SetFlags(camp, { Anchored = true, CanTouch = false })
		camp.Parent = parent
	end
	local fire = if camp then nil else Parts.Block({
		Name = "Campfire",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 3, 3),
		CFrame = CFrame.new(center + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(60, 55, 50),
		Parent = parent,
	})
	if fire then
		local flame = Instance.new("Fire")
		flame.Size = 4
		flame.Parent = fire
	end
	for i = 1, 2 do
		local a = math.rad(i * 140)
		local p = center + Vector3.new(math.cos(a), 0, math.sin(a)) * 12
		Parts.Block({
			Name = "Tent",
			Size = Vector3.new(6, 0.3, 7),
			CFrame = CFrame.lookAt(p + Vector3.new(0, 2.2, 0), center + Vector3.new(0, 2.2, 0)) * CFrame.Angles(math.rad(35), 0, 0),
			Color = Color3.fromRGB(120, 60, 50),
			Material = Enum.Material.Fabric,
			Parent = parent,
		})
	end
	local sign = Parts.Post(center + Vector3.new(0, 0, 18), 0.4, 7, { Name = "CampSign", Color = Color3.fromRGB(100, 70, 45), Parent = parent })
	Parts.Label(sign, spec.Name, Color3.fromRGB(255, 120, 100), 150, 4)
end

local function spawnBandit(camp: Camp, index: number)
	local spec = camp.Spec
	local description = Instance.new("HumanoidDescription")
	local ghost = spec.Look == "Ghost"
	local skin = if ghost then Color3.fromRGB(200, 220, 230) else Color3.fromRGB(200, 160, 120)
	description.HeadColor = skin
	description.LeftArmColor = skin
	description.RightArmColor = skin
	description.TorsoColor = if ghost then Color3.fromRGB(170, 190, 200) else Color3.fromRGB(60, 40, 35)
	description.LeftLegColor = if ghost then Color3.fromRGB(150, 170, 180) else Color3.fromRGB(40, 35, 30)
	description.RightLegColor = description.LeftLegColor
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("Couldn't create a bandit:", model)
		return
	end
	model.Name = if ghost then "Ghost Outlaw" else "Bandit"
	model:SetAttribute("Bandit", true)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = model.Name
	humanoid.MaxHealth = spec.Health
	humanoid.Health = spec.Health
	humanoid.WalkSpeed = B.WanderSpeed
	if ghost then
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
				part.Transparency = 0.45
				part.Material = Enum.Material.ForceField
			end
		end
	end

	local a = (index / spec.Count) * math.pi * 2
	local spot = spec.Position + Vector3.new(math.cos(a), 0, math.sin(a)) * 7
	spot = Vector3.new(spot.X, Zones.GroundY(spot.X, spot.Z), spot.Z)
	model:PivotTo(CFrame.lookAt(spot + Vector3.new(0, 3, 0), spot + Vector3.new(math.cos(a), 0, math.sin(a)) * 10 + Vector3.new(0, 3, 0)))
	model.Parent = folder
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	local brain: Brain = {
		Camp = camp,
		Target = nil,
		NextMoveAt = os.clock() + rng:NextNumber(0, 3),
		StrafeSide = if rng:NextNumber() < 0.5 then -1 else 1,
		LastPos = root.Position,
		Track = nil,
	}
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator then
		local animation = Instance.new("Animation")
		animation.AnimationId = RUN_ANIMATION
		local track = animator:LoadAnimation(animation)
		track.Looped = true
		brain.Track = track
	end
	brains[model] = brain
	model.Destroying:Connect(function()
		brains[model] = nil
	end)

	humanoid.Died:Connect(function()
		brains[model] = nil
		local resource
		repeat -- secondary resources (Metal) only come from their own source
			resource = Config.Resources[rng:NextInteger(1, #Config.Resources)]
		until not Config.ResourceInfo[resource].Secondary
		local amount = rng:NextInteger(B.LootAmount[1], B.LootAmount[2]) * (if ghost then 2 else 1)
		LootService.DropBotLoot(root.Position, resource, amount, if ghost then "Ghost loot" else "Bandit loot")
		local killerId = model:GetAttribute("LastHitByUserId")
		local killer = if killerId then Players:GetPlayerByUserId(killerId) else nil
		task.delay(2, function()
			model:Destroy()
		end)
		-- was that the last one?
		local alive = 0
		for _, other in camp.Bandits do
			local h = other:FindFirstChildOfClass("Humanoid")
			if other ~= model and other.Parent and h and h.Health > 0 then
				alive += 1
			end
		end
		if alive == 0 and not camp.Cleared then
			camp.Cleared = true
			clearedEvent:Fire(spec.Name, spec.Position, killer)
			if spec.NoRespawn then
				local index = table.find(camps, camp)
				if index then
					table.remove(camps, index)
				end
			else
				task.delay(B.RespawnSeconds, function()
					BanditService.Refill(camp)
				end)
			end
		end
	end)
	table.insert(camp.Bandits, model)
end

function BanditService.Refill(camp: Camp)
	for _, bandit in camp.Bandits do
		bandit:Destroy() -- (only matters when the admin console refills a camp early)
	end
	camp.Bandits = {}
	camp.Cleared = false
	for i = 1, camp.Spec.Count do
		spawnBandit(camp, i)
	end
end

-- Creates a camp (used for bandit camps and the ghost town).
function BanditService.AddCamp(spec: CampSpec): Camp
	local camp: Camp = { Spec = spec, Bandits = {}, Cleared = false }
	if spec.BuildScenery ~= false then
		buildScenery(spec, folder)
	end
	table.insert(camps, camp)
	BanditService.Refill(camp)
	return camp
end

function BanditService.IsCleared(camp: Camp): boolean
	return camp.Cleared
end

-- Admin console: a group of bandits (or ghost outlaws) at a spot. They don't come back.
function BanditService.AdminSpawn(position: Vector3, count: number, ghost: boolean)
	local GT = Config.GhostTown
	BanditService.AddCamp({
		Name = if ghost then "Admin Ghosts" else "Admin Bandits",
		Position = position,
		Count = count,
		Health = if ghost then GT.Health else B.Health,
		Damage = if ghost then GT.Damage else B.Damage,
		Look = if ghost then "Ghost" else "Bandit",
		BuildScenery = false,
		NoRespawn = true,
	})
end

-- Admin console: fill every regular camp (and the ghost town) back up right now.
function BanditService.RefillAll(): number
	local n = 0
	for _, camp in camps do
		if not camp.Spec.NoRespawn then
			BanditService.Refill(camp)
			n += 1
		end
	end
	return n
end

-- Admin console: removes admin-spawned bandits. Returns how many.
function BanditService.AdminClear(): number
	local n = 0
	for i = #camps, 1, -1 do
		local camp = camps[i]
		if camp.Spec.NoRespawn then
			for _, bandit in camp.Bandits do
				if bandit.Parent then
					n += 1
				end
				bandit:Destroy()
			end
			table.remove(camps, i)
		end
	end
	return n
end

local function nearestTarget(from: Vector3, range: number): (Model?, Player?)
	local best, bestPlayer, bestDistance = nil, nil, range
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid and humanoid.Health > 0 and player:GetAttribute("Faction") then
			local d = (root.Position - from).Magnitude
			if d < bestDistance then
				best, bestPlayer, bestDistance = character, player, d
			end
		end
	end
	return best, bestPlayer
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function rootOf(model: Model?): BasePart?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Keeps a point inside the camp's leash so bandits never wander off chasing.
local function clampToCamp(camp: Camp, p: Vector3): Vector3
	local center = camp.Spec.Position
	local offset = flat(p - center)
	local limit = B.LeashRadius * 0.8
	if offset.Magnitude > limit then
		offset = offset.Unit * limit
	end
	return Vector3.new(center.X + offset.X, p.Y, center.Z + offset.Z)
end

local function moveTo(humanoid: Humanoid, brain: Brain, p: Vector3, speed: number)
	humanoid.WalkSpeed = speed
	humanoid:MoveTo(p)
	if brain.Track and not brain.Track.IsPlaying then
		brain.Track:Play()
	end
	if brain.Track then
		brain.Track:AdjustSpeed(speed / 16)
	end
end

think = function(bandit: Model, humanoid: Humanoid, root: BasePart, brain: Brain, now: number, lastShot: { [Model]: number })
	local camp = brain.Camp
	local center = camp.Spec.Position

	-- Pick or keep a target: someone close to this bandit, still near the camp.
	local target, player = nil, nil
	local current = brain.Target
	local currentRoot = rootOf(current)
	local currentHumanoid = current and current:FindFirstChildOfClass("Humanoid")
	if currentRoot and currentHumanoid and currentHumanoid.Health > 0
		and flat(currentRoot.Position - center).Magnitude <= B.LeashRadius
		and (currentRoot.Position - root.Position).Magnitude <= B.SightRange * 1.6 then
		target, player = current, Players:GetPlayerFromCharacter(current :: Model)
	else
		target, player = nearestTarget(root.Position, B.SightRange)
		local tRoot = rootOf(target)
		if tRoot and flat(tRoot.Position - center).Magnitude > B.LeashRadius then
			target, player = nil, nil -- too far from camp to bother
		end
	end
	if current and not target then
		-- gave up: head back to the fire
		humanoid.AutoRotate = true
		brain.NextMoveAt = 0
	end
	brain.Target = target

	local stuck = (root.Position - brain.LastPos).Magnitude < 0.3
	brain.LastPos = root.Position

	if target then
		local targetRoot = rootOf(target) :: BasePart
		local toTarget = flat(targetRoot.Position - root.Position)
		local distance = toTarget.Magnitude
		humanoid.AutoRotate = false
		root.CFrame = CFrame.lookAt(root.Position, Vector3.new(targetRoot.Position.X, root.Position.Y, targetRoot.Position.Z))
		if distance > B.PreferredRange + 6 then
			-- close in
			moveTo(humanoid, brain, clampToCamp(camp, targetRoot.Position - toTarget.Unit * B.PreferredRange), B.ChaseSpeed)
		elseif now >= brain.NextMoveAt or stuck then
			-- circle sideways for a better angle, now and then switching direction
			if stuck or rng:NextNumber() < 0.3 then
				brain.StrafeSide = -brain.StrafeSide
			end
			local side = Vector3.new(-toTarget.Z, 0, toTarget.X).Unit * brain.StrafeSide
			local back = if distance < B.PreferredRange * 0.6 then -toTarget.Unit * 6 else Vector3.zero
			moveTo(humanoid, brain, clampToCamp(camp, root.Position + side * rng:NextNumber(6, 12) + back), B.ChaseSpeed * 0.7)
			brain.NextMoveAt = now + rng:NextNumber(1.2, 2.4)
		end
		if stuck and distance > B.PreferredRange + 6 then
			humanoid.Jump = true
		end
		if distance <= B.Range and now - (lastShot[bandit] or 0) >= B.FireSeconds then
			lastShot[bandit] = now
			NpcGun.Shoot(bandit, target, player, camp.Spec.Damage, B.Range, 4)
		end
		return
	end

	-- No one around: stroll about the camp
	humanoid.AutoRotate = true
	local fromCamp = flat(root.Position - center).Magnitude
	if now >= brain.NextMoveAt or fromCamp > B.WanderRadius * 1.5 then
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(4, B.WanderRadius)
		local p = center + Vector3.new(math.cos(a), 0, math.sin(a)) * r
		moveTo(humanoid, brain, Vector3.new(p.X, root.Position.Y, p.Z), B.WanderSpeed)
		brain.NextMoveAt = now + rng:NextNumber(4, 8)
	elseif humanoid.MoveDirection.Magnitude < 0.1 and brain.Track and brain.Track.IsPlaying then
		brain.Track:Stop() -- standing about
	end
end

function BanditService.Init()
	folder = Instance.new("Folder")
	folder.Name = "BanditCamps"
	folder.Parent = Workspace

	for _, spot in B.CampSpots do
		BanditService.AddCamp({
			Name = "Bandit Camp",
			Position = Landscape.SurfaceAt(spot), -- on its level ground (up on the land on the coastal map)
			Count = B.BanditsPerCamp,
			Health = B.Health,
			Damage = B.Damage,
			Look = "Bandit",
		})
	end

	-- Bandits stroll, chase, circle and shoot
	task.spawn(function()
		local lastShot: { [Model]: number } = {}
		local dt = 0.25
		while true do
			task.wait(dt)
			local now = os.clock()
			for _, camp in camps do
				for _, bandit in camp.Bandits do
					local humanoid = bandit:FindFirstChildOfClass("Humanoid")
					local root = bandit:FindFirstChild("HumanoidRootPart") :: BasePart?
					local brain = brains[bandit]
					if bandit.Parent and humanoid and humanoid.Health > 0 and root and brain then
						think(bandit, humanoid, root, brain, now, lastShot)
					else
						lastShot[bandit] = nil
					end
				end
			end
		end
	end)
end

return BanditService
