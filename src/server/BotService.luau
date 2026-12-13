--[[
	BotService: bots that keep every faction at 10 or more (design doc section 6).

	  - Each faction is topped up with bots until real players + bots = 10.
	    At most 30 bots on a server. Bots don't count towards faction balancing.
	  - What they do: wander between resource spots in their own area, rush to
	    defend their faction's collectors, shoot enemies that come close, and
	    sometimes ride out to fight the Nitro Express guards.
	  - What they don't do: place bases, trade, use dynamite, or crack the safe.
	  - A bit weaker than players, with a "Deputy" or "Drifter" name tag.
	  - Dressed for their faction (see NpcOutfits): Outlaws in black leather,
	    Warriors in buckskin and feathers, Settlers as cowboys and farmers.
	  - When they go down they drop a small bag of resources, never weapons.
	  - When a real player joins their faction, one bot walks away and vanishes
	    once nobody is close enough to see it.

	The AI is simple on purpose: each bot thinks a couple of times a second and
	walks in straight lines, so 30 bots stay cheap for the server.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Zones = require(ReplicatedStorage.Shared.Zones)
local NitroService = require(script.Parent.NitroService)
local LootService = require(script.Parent.LootService)
local CollectorService = require(script.Parent.CollectorService)
local TrainService = require(script.Parent.TrainService)
local NpcOutfits = require(script.Parent.NpcOutfits)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local BC = Config.Bots

local BotService = {}

type Bot = {
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	Faction: string,
	State: string, -- "Wander", "Leaving"
	Heister: boolean,
	WanderTarget: Vector3?,
	NextWanderAt: number,
	LastShot: number,
	LastPos: Vector3,
	LeftAt: number,
	Track: AnimationTrack?,
	Admin: boolean?, -- spawned from the admin console: not counted for balancing, no respawn
}

local bots: { Bot } = {}
local folder: Folder
local rng = Random.new()
local pendingRespawns: { [string]: number } = {} -- bots waiting to respawn, per faction

local RUN_ANIMATION = "rbxassetid://507767714"

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

---------------------------------------------------------------------------
-- Spawning
---------------------------------------------------------------------------

local function countBots(faction: string?): number
	local n = 0
	for _, bot in bots do
		if bot.State ~= "Leaving" and not bot.Admin and (faction == nil or bot.Faction == faction) then
			n += 1
		end
	end
	return n
end

local onBotDied: (Bot) -> ()

local function spawnBot(faction: string, at: Vector3?, admin: boolean?, variant: string?)
	local description = Instance.new("HumanoidDescription")
	local look = NpcOutfits.Describe(faction, rng, description, variant)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("Couldn't create a bot:", model)
		return
	end
	NpcOutfits.Dress(model, look, rng)
	local name = BC.Names[faction] or "Drifter"
	model.Name = name
	model:SetAttribute("BotFaction", faction)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	humanoid.DisplayName = `{name} (bot)`
	humanoid.MaxHealth = BC.Health
	humanoid.Health = BC.Health
	humanoid.WalkSpeed = BC.WalkSpeed
	humanoid.NameDisplayDistance = 80

	local spot = at or Zones.RandomPointInFaction(faction, rng, Config.Map.FactionCampRadius, 60)
	model:PivotTo(CFrame.new(spot + Vector3.new(0, 4, 0)))
	model.Parent = folder
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = "Characters" -- can stand on the train like players
		end
	end

	local bot: Bot = {
		Model = model,
		Humanoid = humanoid,
		Root = root,
		Faction = faction,
		State = "Wander",
		Heister = false,
		WanderTarget = nil,
		NextWanderAt = 0,
		LastShot = 0,
		LastPos = root.Position,
		LeftAt = 0,
		Track = nil,
		Admin = admin,
	}
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator then
		local animation = Instance.new("Animation")
		animation.AnimationId = RUN_ANIMATION
		local track = animator:LoadAnimation(animation)
		track.Looped = true
		bot.Track = track
	end
	humanoid.Died:Connect(function()
		onBotDied(bot)
	end)
	table.insert(bots, bot)
end

local function removeBot(bot: Bot)
	local index = table.find(bots, bot)
	if index then
		table.remove(bots, index)
	end
	bot.Model:Destroy()
end

onBotDied = function(bot: Bot)
	local amount = rng:NextInteger(BC.LootAmount[1], BC.LootAmount[2])
	LootService.DropBotLoot(bot.Root.Position, Config.Factions[bot.Faction].Resource, amount)
	local wasLeaving = bot.State == "Leaving"
	task.delay(2, function()
		removeBot(bot)
	end)
	if not wasLeaving and not bot.Admin then
		-- a replacement comes after a while (if still needed)
		pendingRespawns[bot.Faction] = (pendingRespawns[bot.Faction] or 0) + 1
		task.delay(BC.RespawnSeconds, function()
			pendingRespawns[bot.Faction] -= 1
		end)
	end
end

-- Adds or sends away bots so each faction has real players + bots >= 10.
local function balance()
	local counts = Rules.GetCounts()
	for _, faction in Config.FactionOrder do
		local want = math.max(0, BC.MinPerFaction - counts[faction])
		local have = countBots(faction) + (pendingRespawns[faction] or 0)
		if have > want then
			-- send one away
			for _, bot in bots do
				if bot.Faction == faction and bot.State ~= "Leaving" and bot.Humanoid.Health > 0 then
					bot.State = "Leaving"
					bot.LeftAt = os.clock()
					break
				end
			end
		elseif have < want and countBots(nil) < BC.MaxTotal then
			spawnBot(faction)
		end
	end
end

---------------------------------------------------------------------------
-- Brains
---------------------------------------------------------------------------

type Enemy = { Model: Model, Root: BasePart, Humanoid: Humanoid, Player: Player? }

local function enemiesOf(faction: string): { Enemy }
	local list = {}
	for _, player in Players:GetPlayers() do
		local f = player:GetAttribute("Faction")
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if f and f ~= faction and root and humanoid and humanoid.Health > 0 and not Zones.IsInTown(root.Position) then
			table.insert(list, { Model = character :: Model, Root = root, Humanoid = humanoid, Player = player })
		end
	end
	for _, bot in bots do
		if bot.Faction ~= faction and bot.State ~= "Leaving" and bot.Humanoid.Health > 0 then
			table.insert(list, { Model = bot.Model, Root = bot.Root, Humanoid = bot.Humanoid, Player = nil })
		end
	end
	return list
end

local function moveTo(bot: Bot, target: Vector3)
	bot.Humanoid:MoveTo(target)
	if bot.Track and not bot.Track.IsPlaying then
		bot.Track:Play()
	end
	if (bot.Root.Position - bot.LastPos).Magnitude < 0.4 then
		bot.Humanoid.Jump = true -- stuck on something
	end
end

local function stop(bot: Bot)
	bot.Humanoid:MoveTo(bot.Root.Position)
	if bot.Track and bot.Track.IsPlaying then
		bot.Track:Stop()
	end
end

local function shoot(bot: Bot, target: Model, targetRoot: BasePart, targetHumanoid: Humanoid, targetPlayer: Player?)
	if os.clock() - bot.LastShot < BC.FireSeconds then
		return
	end
	if Zones.IsInTown(bot.Root.Position) or Zones.IsInTown(targetRoot.Position) then
		return
	end
	bot.LastShot = os.clock()
	local weaponName = Config.Factions[bot.Faction].RangedWeapon
	local weapon = Config.Weapons[weaponName]
	local head = bot.Model:FindFirstChild("Head") :: BasePart?
	local from = if head then head.Position else bot.Root.Position
	local spread = math.rad((weapon.SpreadDegrees or 1) + 2) -- bots aim worse than players
	local direction = (CFrame.lookAt(from, targetRoot.Position) * CFrame.Angles(rng:NextNumber(-spread, spread), rng:NextNumber(-spread, spread), 0)).LookVector
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { bot.Model }
	local result = Workspace:Raycast(from, direction * BC.Range, params)
	local hitPos = if result then result.Position else from + direction * BC.Range
	Remotes.Effect:FireAllClients("Tracer", weaponName, from, hitPos)
	Remotes.Effect:FireAllClients("Swing", bot.Model, weaponName, "Shoot") -- recoil
	if not result or not result.Instance:IsDescendantOf(target) then
		return
	end
	local damage = weapon.Damage * BC.DamageMultiplier
	if targetPlayer then
		if NitroService.Get(targetPlayer) > 0 then
			NitroService.Detonate(targetPlayer, nil)
			return
		end
		if Zones.GetZone(targetRoot.Position) == targetPlayer:GetAttribute("Faction") then
			damage *= (1 - Config.Balance.DefenderDamageReduction)
		end
	end
	targetHumanoid:TakeDamage(damage)
end

local function nearest(bot: Bot, list: { Enemy }, range: number): Enemy?
	local best, bestDistance = nil, range
	for _, enemy in list do
		local d = (enemy.Root.Position - bot.Root.Position).Magnitude
		if d < bestDistance then
			best, bestDistance = enemy, d
		end
	end
	return best
end

local function nobodyNear(position: Vector3, distance: number): boolean
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and (root.Position - position).Magnitude < distance then
			return false
		end
	end
	return true
end

local function think(bot: Bot, enemies: { Enemy }, collectorSpots, heist: boolean, carPositions: { Vector3 }, guards: { Model })
	local pos = bot.Root.Position

	-- Leaving: walk away from the nearest player, vanish when out of sight
	if bot.State == "Leaving" then
		local away = flat(pos)
		away = if away.Magnitude > 1 then away.Unit else Vector3.new(1, 0, 0)
		moveTo(bot, pos + away * 40)
		if nobodyNear(pos, BC.LeaveDespawnDistance) or os.clock() - bot.LeftAt > 60 then
			removeBot(bot)
		end
		return
	end

	-- 1. Fight any enemy close by
	local enemy = nearest(bot, enemies, BC.SightRange)
	if enemy then
		local d = (enemy.Root.Position - pos).Magnitude
		if d > BC.Range * 0.5 then
			moveTo(bot, enemy.Root.Position)
		else
			stop(bot)
		end
		shoot(bot, enemy.Model, enemy.Root, enemy.Humanoid, enemy.Player)
		return
	end

	-- 2. Defend a friendly collector that has an enemy near it
	for _, spot in collectorSpots do
		if spot.Faction == bot.Faction and (spot.Position - pos).Magnitude < 250 then
			for _, e in enemies do
				if e.Player and (e.Root.Position - spot.Position).Magnitude < BC.DefendRange then
					moveTo(bot, spot.Position)
					return
				end
			end
		end
	end

	-- 3. Heist: head for the train and shoot its guards
	if heist and bot.Heister and #carPositions > 0 then
		local closestCar, closestDistance = carPositions[1], math.huge
		for _, p in carPositions do
			local d = (p - pos).Magnitude
			if d < closestDistance then
				closestCar, closestDistance = p, d
			end
		end
		moveTo(bot, closestCar)
		for _, guard in guards do
			local guardRoot = guard:FindFirstChild("HumanoidRootPart") :: BasePart?
			local guardHumanoid = guard:FindFirstChildOfClass("Humanoid")
			if guardRoot and guardHumanoid and (guardRoot.Position - pos).Magnitude < BC.Range then
				shoot(bot, guard, guardRoot, guardHumanoid, nil)
				break
			end
		end
		return
	end

	-- 4. Wander between spots in their own area, like they're gathering
	local now = os.clock()
	if not bot.WanderTarget or now >= bot.NextWanderAt then
		bot.WanderTarget = Zones.RandomPointInFaction(bot.Faction, rng)
		bot.NextWanderAt = now + rng:NextNumber(12, 25)
	end
	local target = bot.WanderTarget :: Vector3
	if (flat(target) - flat(pos)).Magnitude > 4 then
		moveTo(bot, target)
	else
		stop(bot) -- "gathering"
	end
end

---------------------------------------------------------------------------
-- Admin console helpers
---------------------------------------------------------------------------

-- Spawns an extra bot at a spot. It doesn't count towards the 10-per-faction
-- top-up, so the balancer won't send it away, and it doesn't come back after dying.
-- variant picks the outfit (see NpcOutfits.Variants); random if nil.
function BotService.AdminSpawn(faction: string, at: Vector3, variant: string?)
	spawnBot(faction, at, true, variant)
end

-- Removes every bot spawned from the admin console. Returns how many.
function BotService.AdminClear(): number
	local n = 0
	for i = #bots, 1, -1 do
		local bot = bots[i]
		if bot.Admin then
			n += 1
			removeBot(bot)
		end
	end
	return n
end

---------------------------------------------------------------------------

function BotService.Init()
	folder = Instance.new("Folder")
	folder.Name = "Bots"
	folder.Parent = Workspace

	-- Top up / send away bots every few seconds (one change per faction per pass,
	-- so they trickle in instead of all appearing at once)
	task.spawn(function()
		while true do
			balance()
			task.wait(2)
		end
	end)

	local wasRunning = false
	task.spawn(function()
		while true do
			task.wait(BC.ThinkSeconds)
			local heist, carPositions, guards = TrainService.GetHeistInfo()
			if heist and not wasRunning then
				for _, bot in bots do
					bot.Heister = rng:NextNumber() < BC.HeistChance
				end
			end
			wasRunning = heist
			local collectorSpots = CollectorService.GetActiveSpots()
			local enemyCache: { [string]: { Enemy } } = {}
			for i = #bots, 1, -1 do
				local bot = bots[i]
				if bot and bot.Model.Parent and bot.Humanoid.Health > 0 then
					enemyCache[bot.Faction] = enemyCache[bot.Faction] or enemiesOf(bot.Faction)
					think(bot, enemyCache[bot.Faction], collectorSpots, heist, carPositions, guards)
					bot.LastPos = bot.Root.Position
				end
			end
		end
	end)
end

return BotService
