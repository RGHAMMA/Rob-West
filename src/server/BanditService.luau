--[[
	BanditService: NPC bandit camps in no-man's-land (design doc section 11).

	Each camp has a few bandits who shoot anyone who comes close. They don't
	chase you, so they're good practice for solo players. Every bandit drops a
	small bag of a random resource. Once a camp is cleared it fills up again
	after a couple of minutes.

	The ghost town (GhostTownService) reuses these camps with tougher "ghost" outlaws.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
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

local camps: { Camp } = {}
local folder: Folder
local rng = Random.new()

local function buildScenery(spec: CampSpec, parent: Instance)
	local center = spec.Position
	local fire = Parts.Block({
		Name = "Campfire",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 3, 3),
		CFrame = CFrame.new(center + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(60, 55, 50),
		Parent = parent,
	})
	local flame = Instance.new("Fire")
	flame.Size = 4
	flame.Parent = fire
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
	humanoid.WalkSpeed = 0 -- they hold their ground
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
	model:PivotTo(CFrame.lookAt(spot + Vector3.new(0, 3, 0), spot + Vector3.new(math.cos(a), 0, math.sin(a)) * 10 + Vector3.new(0, 3, 0)))
	model.Parent = folder
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	humanoid.Died:Connect(function()
		local resource = Config.Resources[rng:NextInteger(1, #Config.Resources)]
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

function BanditService.Init()
	folder = Instance.new("Folder")
	folder.Name = "BanditCamps"
	folder.Parent = Workspace

	for i, spot in B.CampSpots do
		local a = math.rad(spot[1])
		BanditService.AddCamp({
			Name = "Bandit Camp",
			Position = Vector3.new(math.cos(a), 0, math.sin(a)) * spot[2],
			Count = B.BanditsPerCamp,
			Health = B.Health,
			Damage = B.Damage,
			Look = "Bandit",
		})
	end

	-- Bandits look for targets and shoot
	task.spawn(function()
		local lastShot: { [Model]: number } = {}
		while true do
			task.wait(0.5)
			for _, camp in camps do
				for _, bandit in camp.Bandits do
					local humanoid = bandit:FindFirstChildOfClass("Humanoid")
					local root = bandit:FindFirstChild("HumanoidRootPart") :: BasePart?
					if bandit.Parent and humanoid and humanoid.Health > 0 and root then
						local target, player = nearestTarget(root.Position, B.SightRange)
						if target then
							local targetRoot = target:FindFirstChild("HumanoidRootPart") :: BasePart
							-- face the target
							root.CFrame = CFrame.lookAt(root.Position, Vector3.new(targetRoot.Position.X, root.Position.Y, targetRoot.Position.Z))
							if os.clock() - (lastShot[bandit] or 0) >= B.FireSeconds then
								lastShot[bandit] = os.clock()
								NpcGun.Shoot(bandit, target, player, camp.Spec.Damage, B.Range, 3)
							end
						end
					else
						lastShot[bandit] = nil
					end
				end
			end
		end
	end)
end

return BanditService
