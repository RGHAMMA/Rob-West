--[[
	ResourceService: resource nodes and how players gather from them.

	  Gold        - press E on a gold rock with a pickaxe (GearService) and you
	                keep striking it: 1 gold per strike every 1.2 s, 100 gold per
	                rock (2 minutes), refills an hour after it's mined out. Most
	                gold rocks are along the south bank of the river; a few are
	                in Settler Valley. Small gold pieces lie along and in the
	                river: press E to kneel and pick one up (3 s, 1 gold); each
	                spot gets a new one 5 minutes later. Passive gold comes from
	                mines: they dig pay dirt, which a dirt processor turns into
	                gold (PropertyService, DirtProcessorService).
	  Gunpowder   - hold the prompt on a pile of powder kegs. One take empties
	                it; it vanishes and a new pile turns up somewhere else
	                3 minutes later. Most are in the badlands (a few in the desert
	                and sagebrush), plus small depots. The moving powder wagons
	                are in WagonService.
	  Meat & Hide - hunt deer (mostly in the forest, some on the prairie and
	                sagebrush flats) and buffalo (herds mostly round Buffalo
	                Hills, a few on the prairie and sagebrush). Every kill drops
	                both. They run from any non-Warrior player they see and from
	                anyone who hurts them; a shot buffalo may charge instead.

	Anyone from any faction can gather anything. The gold vein on the south bank
	gives double.

	The "mini game" for gathering is a simple hold-to-gather prompt for now
	(works the same on phone, PC and console).
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)
local AnimalModels = require(script.Parent.AnimalModels)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local GearService = require(script.Parent.GearService)
local Movement = require(script.Parent.Movement)
local LongAction = require(script.Parent.LongAction)

local G = Config.Gathering

local ResourceService = {}

local rng = Random.new()
local nodesFolder: Folder
local collectorNodes: { Model } = {} -- nodes a collector can be placed on

local function withUnderdogBonus(player: Player, amount: number): number
	local faction = player:GetAttribute("Faction")
	if faction and Rules.IsUnderdog(Rules.GetCounts(), faction) then
		return math.ceil(amount * (1 + Config.Balance.UnderdogGatherBonus))
	end
	return amount
end

local function give(player: Player, resource: string, amount: number, quiet: boolean?)
	-- Gold Rush event: gold counts double
	if resource == "Gold" and Workspace:GetAttribute("Event") == "GoldRush" and Workspace:GetAttribute("EventActive") then
		amount *= 2
	end
	local total = withUnderdogBonus(player, amount)
	Inventory.Add(player, resource, total)
	if not quiet then
		Notify.Send(player, `+{total} {Config.ResourceInfo[resource].DisplayName}`, "gain")
	end
	return total
end

local function setModelVisible(model: Model, visible: boolean)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d:GetAttribute("BaseTransparency") == nil then
				d:SetAttribute("BaseTransparency", d.Transparency)
				d:SetAttribute("BaseCanCollide", d.CanCollide)
			end
			d.Transparency = if visible then d:GetAttribute("BaseTransparency") else 1
			d.CanCollide = visible and d:GetAttribute("BaseCanCollide")
		elseif d:IsA("BillboardGui") then
			d.Enabled = visible
		end
	end
end

---------------------------------------------------------------------------
-- Hold-to-gather nodes (gold rocks, powder wagons, powder depots)
---------------------------------------------------------------------------

-- Ground height at a spot (terrain only, so trees and roofs don't count).
-- The rendered terrain surface sits a little above y=0, so anything placed
-- with y=0 looks sunk (same fix as the wild horses).
local function terrainY(x: number, z: number): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	params.IgnoreWater = true
	local hit = Workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -400, 0), params)
	return if hit then hit.Position.Y else Landscape.HeightAt(x, z)
end

local function buildGoldRock(model: Model, pos: Vector3, rich: boolean): BasePart
	pos = Vector3.new(pos.X, terrainY(pos.X, pos.Z), pos.Z) -- (spots come at y = 0; the land can be higher)
	local size = if rich then 7 else 5
	local rock = Parts.Block({
		Name = "Rock",
		Size = Vector3.new(size, size * 0.8, size),
		CFrame = CFrame.new(pos + Vector3.new(0, size * 0.4, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
		Color = Color3.fromRGB(110, 100, 90),
		Material = Enum.Material.Slate,
		Parent = model,
	})
	for i = 1, 3 do
		Parts.Block({
			Name = "Nugget",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * (size * 0.3),
			Position = rock.Position + Vector3.new(math.cos(i * 2.1), 0.3, math.sin(i * 2.1)) * (size * 0.45),
			Color = Config.ResourceInfo.Gold.Color,
			Material = Enum.Material.Metal,
			CanCollide = false,
			Parent = model,
		})
	end
	return rock
end


-- A stack of powder-keg barrels on a pallet
local function buildPowderKegs(model: Model, pos: Vector3): BasePart
	local ground = terrainY(pos.X, pos.Z)
	local base = CFrame.new(pos.X, ground, pos.Z) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	local pallet = Parts.Block({
		Name = "Pallet",
		Size = Vector3.new(7.5, 0.5, 7.5),
		CFrame = base * CFrame.new(0, 0.25, 0),
		Color = Color3.fromRGB(110, 80, 52),
		Material = Enum.Material.WoodPlanks,
		Parent = model,
	})
	for _, x in { -2.6, 0, 2.6 } do
		Parts.Block({
			Name = "PalletSkid",
			Size = Vector3.new(0.8, 0.4, 7.7),
			CFrame = base * CFrame.new(x, 0.15, 0),
			Color = Color3.fromRGB(85, 60, 38),
			Material = Enum.Material.Wood,
			CanCollide = false,
			Parent = model,
		})
	end
	-- four barrels standing on the pallet with their plates facing out, one lying across the top
	for _, spot in { Vector2.new(-1.7, -1.7), Vector2.new(1.7, -1.7), Vector2.new(-1.7, 1.7), Vector2.new(1.7, 1.7) } do
		local outward = Vector3.new(spot.X, 0, spot.Y)
		local at = base * CFrame.new(spot.X, 0.5, spot.Y)
		-- the plate is on the barrel's front (-Z), so look away from the centre
		Parts.Barrel(CFrame.lookAt(at.Position, at.Position + base:VectorToWorldSpace(outward)), { Parent = model })
	end
	Parts.Barrel(base * CFrame.new(0, 3.95, 0), { Parent = model, Lying = true, Scale = 0.9 })
	-- a loose barrel beside the pile
	Parts.Barrel(base * CFrame.new(5.2, 0, 1) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0), { Parent = model, Scale = 0.85 })
	return pallet
end

local function buildPowderDepot(model: Model, pos: Vector3): BasePart
	local ground = terrainY(pos.X, pos.Z)
	local at = Vector3.new(pos.X, ground, pos.Z)
	local crate = Parts.Block({
		Name = "Depot",
		Size = Vector3.new(6, 4, 6),
		Position = at + Vector3.new(0, 2, 0),
		Color = Color3.fromRGB(95, 80, 60),
		Material = Enum.Material.WoodPlanks,
		Parent = model,
	})
	for _, y in { 0.4, 3.6 } do
		Parts.Block({
			Name = "CrateBand",
			Size = Vector3.new(6.15, 0.4, 6.15),
			Position = at + Vector3.new(0, y, 0),
			Color = Color3.fromRGB(70, 55, 40),
			Material = Enum.Material.Wood,
			CanCollide = false,
			Parent = model,
		})
	end
	Parts.Barrel(CFrame.new(at + Vector3.new(0, 4, 0)), { Parent = model, Scale = 0.8 })
	return crate
end

---------------------------------------------------------------------------
-- Gathering actions (mining, picking up gold) go through LongAction.Begin,
-- which owns the pose attributes and the progress bar for every system.
---------------------------------------------------------------------------

local function rootOf(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not humanoid or humanoid.Health <= 0 then
		return nil, nil
	end
	return root, humanoid
end

local function equipPickaxe(player: Player, humanoid: Humanoid)
	local character = player.Character
	local held = character and character:FindFirstChildOfClass("Tool")
	if held and held:GetAttribute("Item") == "Pickaxe" then
		return
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	for _, tool in if backpack then backpack:GetChildren() else {} do
		if tool:IsA("Tool") and tool:GetAttribute("Item") == "Pickaxe" then
			humanoid:EquipTool(tool)
			return
		end
	end
end

---------------------------------------------------------------------------
-- Gold rocks: press E with a pickaxe and you keep striking the rock. Every
-- strike (StrikeSeconds) gives GoldPerStrike (x2 on rich rocks) until the rock
-- runs out of its GoldPerRock, you walk away, or you put the pickaxe away.
-- 100 gold / 1 per strike = 100 strikes x 1.2 s = 2 minutes for a full rock.
-- An empty rock fills up again RockRefillSeconds later (an hour).
---------------------------------------------------------------------------

type GoldRock = { Model: Model, Prompt: ProximityPrompt, Left: number, Rich: boolean, Refills: boolean }
local goldRocks: { GoldRock } = {}

local function rockLabel(rock: GoldRock)
	rock.Prompt.ObjectText = `{rock.Left}/{G.GoldPerRock} gold{if rock.Rich then " (rich: x2)" else ""} - needs a pickaxe`
	rock.Model:SetAttribute("GoldLeft", rock.Left)
end

local function refillRock(rock: GoldRock)
	rock.Left = G.GoldPerRock
	setModelVisible(rock.Model, true)
	rock.Model:SetAttribute("Depleted", false)
	rock.Prompt.Enabled = true
	rockLabel(rock)
end

local function mine(rock: GoldRock, player: Player)
	local root, humanoid = rootOf(player)
	if not root or not humanoid or not player:GetAttribute("Faction") or rock.Left <= 0 then
		return
	end
	if LongAction.IsBusy(player) then
		return
	end
	if not GearService.Has(player) then
		Notify.Send(player, "You need a pickaxe to mine gold rocks. Buy one at the General Store in town, or pick up gold pieces along the river.", "error")
		return
	end
	equipPickaxe(player, humanoid)
	local rockPos = rock.Model:GetPivot().Position
	local startPos = root.Position
	local perStrike = G.GoldPerStrike * (if rock.Rich then G.RichMultiplier else 1)
	local finish = LongAction.Begin(player, {
		Action = "Mine",
		Period = G.StrikeSeconds,
		FaceTowards = rockPos,
		-- the bar runs until the rock is mined out (walking off stops it)
		Text = "Mining gold",
		Seconds = math.ceil(rock.Left / perStrike) * G.StrikeSeconds,
	})
	if not finish then
		return
	end
	Notify.Send(player, "Mining... walk away or put the pickaxe away to stop.", "info")
	local character = player.Character
	local total = 0
	task.spawn(function()
		while true do
			task.wait(G.StrikeSeconds)
			local r, h = rootOf(player)
			local held = character and character:FindFirstChildOfClass("Tool")
			if not r or not h or player.Character ~= character or not rock.Model.Parent then
				break
			end
			if (r.Position - startPos).Magnitude > 3 or (r.Position - rockPos).Magnitude > G.MineReach then
				break -- walked off
			end
			if not held or held:GetAttribute("Item") ~= "Pickaxe" then
				break -- put the pickaxe away
			end
			if rock.Left <= 0 then
				break -- someone else finished it
			end
			local take = math.min(perStrike, rock.Left)
			rock.Left -= take
			total += give(player, "Gold", take, true)
			rockLabel(rock)
			if rock.Left <= 0 then
				rock.Prompt.Enabled = false
				rock.Model:SetAttribute("Depleted", true)
				setModelVisible(rock.Model, false)
				if rock.Refills then
					task.delay(G.RockRefillSeconds, refillRock, rock)
				end
				break
			end
		end
		finish()
		if total > 0 then
			Notify.Send(player, `+{total} Gold from mining{if rock.Left <= 0 then " (the rock is mined out)" else ""}`, "gain")
		end
	end)
end

-- A gold rock. Event rocks (Gold Rush) don't refill: the event removes them.
local function createGoldRock(pos: Vector3, rich: boolean, refills: boolean): Model
	local model = Instance.new("Model")
	model.Name = if refills then "GoldRock" else "EventGoldRock"
	model.PrimaryPart = buildGoldRock(model, pos, rich)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Mine gold"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = model.PrimaryPart
	model:SetAttribute("Rich", rich)
	model.Parent = nodesFolder
	local rock: GoldRock = { Model = model, Prompt = prompt, Left = G.GoldPerRock, Rich = rich, Refills = refills }
	rockLabel(rock)
	if refills then
		table.insert(goldRocks, rock)
	end
	prompt.Triggered:Connect(function(player)
		mine(rock, player)
	end)
	return model
end

-- kind: "PowderKegs" or "PowderDepot"
local function createPromptNode(kind: string, pos: Vector3, rich: boolean, onEmptied: (() -> ())?): Model
	local model = Instance.new("Model")
	model.Name = kind
	model.PrimaryPart = if kind == "PowderKegs" then buildPowderKegs(model, pos) else buildPowderDepot(model, pos)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Take powder"
	prompt.HoldDuration = G.PromptHoldSeconds
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = model.PrimaryPart
	model:SetAttribute("Rich", rich)
	model.Parent = nodesFolder

	local usesLeft = G.UsesBeforeDepleted
	prompt.Triggered:Connect(function(player: Player)
		if not player:GetAttribute("Faction") or usesLeft <= 0 then
			return
		end
		local root = rootOf(player)
		if not root then
			return
		end

		if kind == "PowderKegs" then
			-- one take empties the pile: it vanishes (a new one turns up elsewhere later)
			usesLeft = 0
			prompt.Enabled = false
			give(player, "Gunpowder", G.PowderKegYield)
			model:Destroy()
			if onEmptied then
				onEmptied()
			end
			return
		end

		give(player, "Gunpowder", G.PowderDepotYield)
		usesLeft -= 1
		if usesLeft <= 0 then
			prompt.Enabled = false
			model:SetAttribute("Depleted", true)
			setModelVisible(model, false)
			task.delay(G.NodeRespawnSeconds, function()
				usesLeft = G.UsesBeforeDepleted
				setModelVisible(model, true)
				model:SetAttribute("Depleted", false)
				prompt.Enabled = true
			end)
		end
	end)
	return model
end

---------------------------------------------------------------------------
-- Game trails: where hunters set a trap collector for passive meat and hides.
-- (Animals wander, so the trap needs a fixed spot of its own.)
---------------------------------------------------------------------------

local function createGameTrail(pos: Vector3, rich: boolean)
	pos = Vector3.new(pos.X, terrainY(pos.X, pos.Z), pos.Z) -- (spots come at y = 0; the land can be higher)
	local model = Instance.new("Model")
	model.Name = "GameTrail"
	local patch = Parts.Disc(pos, if rich then 6 else 4.5, 0.3, 0.3, {
		Name = "Trail",
		Color = Color3.fromRGB(120, 90, 60),
		Material = Enum.Material.Ground,
		Parent = model,
	})
	local post = Parts.Post(pos + Vector3.new(0, 0, 0), 0.3, 4, {
		Name = "TrailMarker",
		Color = Color3.fromRGB(90, 65, 40),
		Material = Enum.Material.Wood,
		Parent = model,
	})
	Parts.Block({
		Name = "Antlers",
		Size = Vector3.new(2.4, 0.3, 0.3),
		CFrame = CFrame.new(post.Position + Vector3.new(0, 2.1, 0)),
		Color = Color3.fromRGB(230, 220, 200),
		Parent = model,
	})
	Parts.Label(post, if rich then "Game trail (rich)" else "Game trail", Color3.fromRGB(230, 200, 160), 60, 3)
	model.PrimaryPart = patch
	model:SetAttribute("Rich", rich)
	model:SetAttribute("CollectorResource", "Meat") -- traps catch rabbits: meat and hides (see PropertyService)
	model.Parent = nodesFolder
	table.insert(collectorNodes, model)
end

-- For events (Gold Rush): adds a temporary rich gold rock. Destroy the model to remove it.
function ResourceService.AddEventGoldRock(position: Vector3): Model
	return createGoldRock(position, true, false)
end

function ResourceService.GetCollectorNodes(): { Model }
	return collectorNodes
end

---------------------------------------------------------------------------
-- Game animals (deer and buffalo). Damaged by CombatService.
---------------------------------------------------------------------------

local spawnAnimal: (string, Vector3, number) -> Model

local function buildAnimal(isBuffalo: boolean, cf: CFrame): Model
	if isBuffalo then
		return AnimalModels.Buffalo(cf, rng, G.BuffaloScale)
	end
	return AnimalModels.Deer(cf, rng)
end

-- Where the animal's body goes to stand on the ground at (x, z), facing `look`.
local function groundedCf(model: Model, x: number, z: number, look: Vector3): CFrame
	local p = Vector3.new(x, Zones.GroundY(x, z) + (model:GetAttribute("BodyHeight") or 3), z)
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then
		flat = Vector3.new(0, 0, -1)
	end
	return CFrame.lookAt(p, p + flat)
end

-- Animal brains: where home is, and whether it's running away or charging.
type Brain = {
	Home: Vector3,
	FleeFrom: Vector3?,
	FleeUntil: number,
	ChargeTarget: Player?,
	ChargeUntil: number,
	LastHit: number,
	Asleep: boolean?, -- nobody near: standing still (see Config.Gathering.AnimalWakeRange)
}
local brains: { [Model]: Brain } = {}

local TICK = 0.1

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function aliveRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and humanoid and humanoid.Health > 0 then
		return root
	end
	return nil
end

-- The nearest player within range who would scare game away. Warriors are
-- hunters the animals are used to, so they can walk right up.
local function scaryPlayerNear(position: Vector3, range: number): Vector3?
	local best, bestDistance = nil, range
	for _, player in Players:GetPlayers() do
		local faction = player:GetAttribute("Faction")
		if faction and faction ~= "Warriors" then
			local root = aliveRoot(player)
			if root then
				local d = flat(root.Position - position).Magnitude
				if d < bestDistance then
					best, bestDistance = root.Position, d
				end
			end
		end
	end
	return best
end

-- Is any living player (any faction) within range? Animals sleep otherwise.
local function anyPlayerNear(position: Vector3, range: number): boolean
	for _, player in Players:GetPlayers() do
		local root = aliveRoot(player)
		if root and flat(root.Position - position).Magnitude <= range then
			return true
		end
	end
	return false
end

-- Somewhere an animal can step: on the map, out of the water, off bare rock.
local function canStand(p: Vector3): boolean
	if not Landscape.InBounds(p.X, p.Z, 40) then
		return false
	end
	return Landscape.WaterDistance(p.X, p.Z) > 3 and not Landscape.IsOnRock(p, 1)
end

local function buffaloHit(model: Model, player: Player)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	humanoid:TakeDamage(humanoid.MaxHealth * G.BuffaloHitShare) -- respects spawn force fields
	Notify.Send(player, "Gored by a buffalo!", "error")
end

-- Walks the animal around home; runs from non-Warrior players it sees and
-- from anyone who hurts it; a shot buffalo may charge instead.
local function runBrain(model: Model, brain: Brain)
	local isBuffalo = model:GetAttribute("Animal") == "Buffalo"
	local sight = if isBuffalo then G.BuffaloSightRange else G.DeerSightRange
	local runSpeed = if isBuffalo then G.BuffaloRunSpeed else G.DeerRunSpeed
	local heading = model:GetPivot().LookVector
	local walkTarget: Vector3? = nil
	local restUntil = os.clock() + rng:NextNumber(0, 3)
	local lastLook = 0
	local awake = true
	local nextWakeCheck = 0
	while model.Parent do
		local dt = task.wait(if awake then TICK else G.AnimalSleepCheckSeconds)
		if not model.Parent then
			break
		end
		local now = os.clock()
		local pos = model:GetPivot().Position

		-- Asleep while nobody is anywhere near: no moving, no scanning. A
		-- charging or fleeing animal always finishes what it's doing first.
		local busy = brain.ChargeTarget ~= nil or (brain.FleeFrom ~= nil and now < brain.FleeUntil)
		if not busy and now >= nextWakeCheck then
			nextWakeCheck = now + G.AnimalSleepCheckSeconds
			awake = anyPlayerNear(pos, G.AnimalWakeRange)
		end
		if not awake and not busy then
			brain.Asleep = true
			continue
		end
		brain.Asleep = nil
		awake = true -- (also when woken by being shot)
		dt = math.min(dt, TICK * 2) -- no big jump on the first step after a sleep

		if now - lastLook > 0.3 and not brain.ChargeTarget then
			lastLook = now
			local threat = scaryPlayerNear(pos, sight)
			if threat then
				brain.FleeFrom = threat
				brain.FleeUntil = math.max(brain.FleeUntil, now + G.FleeSeconds)
			end
		end

		local dir: Vector3? = nil
		local speed = G.AnimalWalkSpeed

		-- charging whoever shot it
		local target = brain.ChargeTarget
		if target then
			local root = target.Parent and aliveRoot(target)
			if not root or now > brain.ChargeUntil then
				brain.ChargeTarget = nil
				brain.FleeFrom = if root then root.Position else pos - heading * 10
				brain.FleeUntil = now + G.FleeSeconds
				model:SetAttribute("Charging", nil)
			else
				local to = flat(root.Position - pos)
				if to.Magnitude <= G.BuffaloHitRange and math.abs(root.Position.Y - pos.Y) < 10 then
					if now - brain.LastHit >= G.BuffaloHitCooldown then
						brain.LastHit = now
						buffaloHit(model, target)
					end
				end
				if to.Magnitude > 2 then
					dir = to.Unit
				end
				speed = G.BuffaloChargeSpeed
			end
		end

		-- running away
		if not brain.ChargeTarget and brain.FleeFrom and now < brain.FleeUntil then
			local away = flat(pos - brain.FleeFrom)
			away = if away.Magnitude > 0.1 then away.Unit else heading
			local fromHome = flat(pos - brain.Home)
			if fromHome.Magnitude > G.FleeLeash then
				-- too far from home: curve back round instead of running off the map
				local bent = away - fromHome.Unit * 1.5
				away = if bent.Magnitude > 0.1 then bent.Unit else -fromHome.Unit
			end
			dir = away
			speed = runSpeed
			walkTarget = nil
		elseif not brain.ChargeTarget then
			brain.FleeFrom = nil
			-- calm: stroll about home, resting in between
			if walkTarget then
				local to = flat(walkTarget - pos)
				if to.Magnitude < 1 then
					walkTarget = nil
					restUntil = now + rng:NextNumber(1.5, 4)
				else
					dir = to.Unit
				end
			elseif now >= restUntil then
				local a = rng:NextNumber(0, math.pi * 2)
				local r = rng:NextNumber(0, G.AnimalWanderRadius)
				walkTarget = brain.Home + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
			end
		end

		if dir then
			local step = speed * dt
			if not canStand(pos + dir * step) then
				-- swerve round water, rocks and the map edge
				local swerved = nil
				for _, angle in { 0.6, -0.6, 1.2, -1.2, 2, -2, math.pi } do
					local d = CFrame.Angles(0, angle, 0):VectorToWorldSpace(dir)
					if canStand(pos + d * step) then
						swerved = d
						break
					end
				end
				dir = swerved
				if not dir then
					walkTarget = nil
					restUntil = now + 1
				end
			end
			if dir then
				heading = dir
				model:PivotTo(groundedCf(model, pos.X + dir.X * step, pos.Z + dir.Z * step, dir))
			end
		end
	end
	brains[model] = nil
end

spawnAnimal = function(kind: string, home: Vector3, homeRadius: number)
	local isBuffalo = kind == "Buffalo"
	local a = rng:NextNumber(0, math.pi * 2)
	local r = rng:NextNumber(0, homeRadius)
	local spot = home + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
	local model = buildAnimal(isBuffalo, CFrame.new(spot) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0))
	model:PivotTo(groundedCf(model, spot.X, spot.Z, model:GetPivot().LookVector))

	local health = if isBuffalo then G.BuffaloHealth else G.DeerHealth
	model:SetAttribute("Animal", kind)
	model:SetAttribute("AnimalHealth", health)
	model:SetAttribute("AnimalMaxHealth", health)
	model:SetAttribute("HomeRadius", homeRadius)
	model:SetAttribute("Home", home)
	model.Parent = nodesFolder

	local brain: Brain = { Home = spot, FleeUntil = 0, ChargeUntil = 0, LastHit = 0 }
	brains[model] = brain
	task.spawn(runBrain, model, brain)
	return model
end

-- Admin console: a deer or buffalo at a spot. It doesn't come back after being hunted.
function ResourceService.AdminSpawnAnimal(kind: string, position: Vector3): Model
	local model = spawnAnimal(kind, position * Vector3.new(1, 0, 1), 0)
	model:SetAttribute("NoRespawn", true)
	model:SetAttribute("AdminSpawned", true)
	return model
end

local function startCharge(model: Model, brain: Brain, player: Player)
	brain.ChargeTarget = player
	brain.ChargeUntil = os.clock() + G.BuffaloChargeSeconds
	model:SetAttribute("Charging", true)
	Notify.Send(player, "The buffalo turns and charges you!", "error")
end

-- Admin console: the nearest buffalo (within 300 studs) charges you.
function ResourceService.AdminChargeNearest(player: Player): (boolean, string)
	local root = aliveRoot(player)
	if not root then
		return false, "You need to be alive."
	end
	local best, bestDistance = nil, 300
	for model, brain in brains do
		if model:GetAttribute("Animal") == "Buffalo" then
			local d = flat(model:GetPivot().Position - root.Position).Magnitude
			if d < bestDistance then
				best, bestDistance = model, d
			end
		end
	end
	if not best then
		return false, "No buffalo within 300 studs. Try 'animal buffalo' or 'tp buffalohills'."
	end
	startCharge(best, brains[best], player)
	return true, `A buffalo {math.floor(bestDistance)} studs away is charging you. Run!`
end

-- Admin console: how many animals are where, and what they're doing.
function ResourceService.AnimalReport(): string
	local counts: { [string]: { [string]: number } } = { Deer = {}, Buffalo = {} }
	local fleeing, charging, asleep = 0, 0, 0
	local now = os.clock()
	for model, brain in brains do
		if brain.Asleep then
			asleep += 1
		end
		local kind = model:GetAttribute("Animal")
		local p = model:GetPivot().Position
		local biome = Landscape.BiomeAt(p.X, p.Z)
		local byBiome = counts[kind]
		if byBiome then
			byBiome[biome] = (byBiome[biome] or 0) + 1
		end
		if brain.ChargeTarget then
			charging += 1
		elseif brain.FleeFrom and now < brain.FleeUntil then
			fleeing += 1
		end
	end
	local parts = {}
	for _, kind in { "Deer", "Buffalo" } do
		local list, total = {}, 0
		for biome, n in counts[kind] do
			local info = Landscape.Biomes[biome]
			table.insert(list, `{n} {if info then info.DisplayName else biome}`)
			total += n
		end
		table.sort(list)
		table.insert(parts, `{total} {kind} ({table.concat(list, ", ")})`)
	end
	return `{table.concat(parts, "; ")}. Running: {fleeing}, charging: {charging}, asleep (nobody near): {asleep}.`
end

-- Called by CombatService when a weapon hits an animal.
function ResourceService.DamageAnimal(model: Model, damage: number, attacker: Player)
	local health = model:GetAttribute("AnimalHealth")
	if not health or health <= 0 then
		return
	end
	health -= damage
	model:SetAttribute("AnimalHealth", health)
	local brain = brains[model]
	local root = aliveRoot(attacker)
	if brain and root and health > 0 then
		if model:GetAttribute("Animal") == "Buffalo" and not brain.ChargeTarget and rng:NextNumber() < G.BuffaloChargeChance then
			startCharge(model, brain, attacker)
		elseif not brain.ChargeTarget then
			-- every animal runs when hurt, even from a Warrior
			brain.FleeFrom = root.Position
			brain.FleeUntil = os.clock() + G.ShotFleeSeconds
		end
	end

	if health <= 0 then
		local kind = model:GetAttribute("Animal")
		local home = model:GetAttribute("Home")
		local homeRadius = model:GetAttribute("HomeRadius")
		local drops = if kind == "Buffalo" then G.BuffaloDrops else G.DeerDrops
		local respawn = not model:GetAttribute("NoRespawn") -- stampede buffalo don't come back
		brains[model] = nil
		model:Destroy()
		for _, resource in { "Meat", "Hide" } do
			if (drops[resource] or 0) > 0 then
				give(attacker, resource, drops[resource])
			end
		end
		if respawn then
			task.delay(G.AnimalRespawnSeconds, spawnAnimal, kind, home, homeRadius)
		end
	end
end

-- Where animals live. A region is { Biome = <Landscape.Biomes key> } or
-- { Near = <hill name>, Within = <grid distance>, Biomes = {...}? }.
local function hillNamed(name: string): (Vector3?, number)
	for _, h in Landscape.Hills do
		if h.Name == name then
			return Vector3.new(h.X, 0, h.Z), h.Radius
		end
	end
	return nil, 0
end

local function awayFromCamps(q: Vector3): boolean
	if Zones.IsInTown(q) then
		return false
	end
	for _, faction in Config.FactionOrder do
		if Zones.IsInFactionCamp(q, faction) then
			return false
		end
	end
	return true
end

local function regionSpot(region, clearance: number): Vector3?
	if region.Near then
		local center, radius = hillNamed(region.Near)
		if not center then
			warn(`[Animals] no hill named {region.Near}`)
			return nil
		end
		local within = (region.Within or 200) * Config.Map.Scale
		return Landscape.RandomFlatPoint(rng, function(q)
			local d = flat(q - center).Magnitude
			local biome = Landscape.BiomeAt(q.X, q.Z)
			return d > radius and d < radius + within and (biome == "Prairie" or biome == "Scrub") and awayFromCamps(q)
		end, clearance, 1200)
	end
	return Landscape.RandomFlatPoint(rng, function(q)
		return Landscape.BiomeAt(q.X, q.Z) == region.Biome and awayFromCamps(q)
	end, clearance)
end

local extraHerdHomes: { { Name: string, Position: Vector3 } } = {}

-- Admin console travel spots for the herds placed at random.
function ResourceService.ExtraHerdSpot(name: string): Vector3?
	for _, herd in extraHerdHomes do
		if herd.Name == name then
			return herd.Position
		end
	end
	return nil
end

-- Names of those spots, worked out from Config so the place list can be built early.
function ResourceService.ExtraHerdNames(): { string }
	local names = {}
	for _, region in G.BuffaloExtraHerds do
		local base = if region.Near then string.gsub(region.Near, "%s", "") .. "Herd" elseif region.Biome == "Scrub" then "SagebrushBuffalo" else `{region.Biome}Buffalo`
		for i = 1, region.Count do
			table.insert(names, if region.Count > 1 then `{base}{i}` else base)
		end
	end
	return names
end

local function spawnWildAnimals()
	local clearance = G.AnimalWanderRadius * 1.5 + 12
	-- Deer: a share of them in each biome
	for biome, share in G.DeerSpawnShare do
		for _ = 1, math.floor(G.Deer * share + 0.5) do
			local home = regionSpot({ Biome = biome }, clearance)
			if home then
				spawnAnimal("Deer", home, 10)
			end
		end
	end

	-- Buffalo: the two big herds by Buffalo Hills...
	for _, herd in G.BuffaloHerds do
		for _ = 1, G.BuffaloPerHerd do
			spawnAnimal("Buffalo", herd, 20)
		end
	end
	-- ...and smaller ones round the hills, on the prairie and the sagebrush flats
	local names = ResourceService.ExtraHerdNames()
	local n = 0
	for _, region in G.BuffaloExtraHerds do
		for _ = 1, region.Count do
			n += 1
			local home = regionSpot(region, clearance)
			if home then
				table.insert(extraHerdHomes, { Name = names[n], Position = home })
				for _ = 1, region.Size do
					spawnAnimal("Buffalo", home, 16)
				end
			else
				warn(`[Animals] no room for a buffalo herd ({names[n]})`)
			end
		end
	end
end

---------------------------------------------------------------------------

-- A random flat spot that passes `accept`, or nil
local function flatSpot(accept: (Vector3) -> boolean, clearance: number?, tries: number?): Vector3?
	return Landscape.RandomFlatPoint(rng, accept, clearance or 8, tries)
end

-- Where gold is: within a band along the Settlers' bank of the river (outside
-- Settler Valley), only inside Config.Gathering.GoldBankArea (the south-west
-- quarter of the classic map)
local function isGoldBank(p: Vector3): boolean
	local area = G.GoldBankArea
	if p.X < area.MinX or p.X > area.MaxX or p.Z < area.MinZ or p.Z > area.MaxZ then
		return false
	end
	local d = Landscape.WaterDistance(p.X, p.Z)
	local band = G.GoldRiverBankDistance
	return d > band[1]
		and d < band[2]
		and Landscape.SeaDistance(p.X, p.Z, band[2] + 1) > band[2]
		and not Landscape.IsFarSideOfRiver(p.X, p.Z)
		and Zones.GetZone(p) == "NoMansLand"
end

-- A pile of powder kegs at a random spot. When someone empties it, it vanishes
-- and a new pile turns up at another spot PowderKegRespawnSeconds later.
local function spawnKegPile(inBadlands: boolean)
	local p = flatSpot(function(q)
		local biome = Landscape.BiomeAt(q.X, q.Z)
		if inBadlands then
			return biome == "Badlands"
		end
		return biome == "Desert" or biome == "Scrub"
	end, 6)
	if not p then
		task.delay(G.PowderKegRespawnSeconds, spawnKegPile, inBadlands)
		return
	end
	createPromptNode("PowderKegs", p, false, function()
		task.delay(G.PowderKegRespawnSeconds, spawnKegPile, inBadlands)
	end)
end

---------------------------------------------------------------------------
-- Gold pieces: small nuggets along and in the river. Anyone can pick one up
-- by hand (no pickaxe) for 1 gold. Each spot gets a new piece later.
---------------------------------------------------------------------------

local goldPiecesFolder: Folder
local goldPieceRespawns: { () -> () } = {} -- for the admin "refill" command

-- Spots spread evenly along the river: some on the riverbed, the rest on the
-- banks. Kept away from bridges. Same spots on every server.
local function goldPieceSpots(): { Vector3 }
	local points = Landscape.River.Points
	local lengths = { 0 }
	for i = 2, #points do
		lengths[i] = lengths[i - 1] + (points[i] - points[i - 1]).Magnitude
	end
	local total = lengths[#points]
	local crossings = {}
	for _, c in Landscape.RiverTrackCrossings() do
		table.insert(crossings, c.Position)
	end
	for _, c in Landscape.RiverRoadCrossings() do
		table.insert(crossings, c.Position)
	end
	local spotRng = Random.new(1849)
	local spots = {}
	for i = 1, G.GoldPieces do
		local inWater = spotRng:NextNumber() < G.GoldPiecesInWater
		for try = 1, 40 do
			-- spread evenly; if this stretch is all bridge, look a bit further along
			local d = (i - spotRng:NextNumber() + (try - 1) * 0.37) / G.GoldPieces * total % total
			local seg = 2
			while seg < #points and lengths[seg] < d do
				seg += 1
			end
			local a, b = points[seg - 1], points[seg]
			local t = math.clamp((d - lengths[seg - 1]) / math.max(1, lengths[seg] - lengths[seg - 1]), 0, 1)
			local centre = a:Lerp(b, t)
			local dir = (b - a) * Vector3.new(1, 0, 1)
			local side = Vector3.new(-dir.Z, 0, dir.X).Unit
			local half = Landscape.RiverWidthAt(centre.X, centre.Z) / 2
			local offset = if inWater
				then spotRng:NextNumber(-(half - 3), half - 3)
				else (half + spotRng:NextNumber(0.5, G.GoldPieceBankDistance)) * (if spotRng:NextNumber() < 0.5 then -1 else 1)
			local p = centre + side * offset
			local clear = Landscape.InBounds(p.X, p.Z, 30) and Landscape.SeaDistance(p.X, p.Z, 40) > 30
			for _, c in crossings do
				if ((c - p) * Vector3.new(1, 0, 1)).Magnitude < 18 then
					clear = false
				end
			end
			if clear and not Landscape.IsOnRock(p, 2) then
				table.insert(spots, Vector3.new(p.X, 0, p.Z))
				break
			end
		end
	end
	return spots
end

-- One gold piece spot. respawns = false for admin-spawned pieces (gone for good once taken).
local function createGoldPiece(spot: Vector3, respawns: boolean): BasePart
	local y = terrainY(spot.X, spot.Z)
	local nugget = Parts.Block({
		Name = "GoldPiece",
		Size = Vector3.new(0.7, 0.45, 0.55),
		CFrame = CFrame.new(spot.X, y + 0.2, spot.Z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), math.rad(12)),
		Color = Config.ResourceInfo.Gold.Color,
		Material = Enum.Material.Metal,
		Reflectance = 0.25,
		CanCollide = false,
		Parent = goldPiecesFolder,
	})
	nugget:SetAttribute("InWater", Landscape.WaterDistance(spot.X, spot.Z) < 0)
	-- a small glint, not a big Sparkles cloud
	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkles.Color = ColorSequence.new(Color3.fromRGB(255, 225, 110))
	sparkles.LightEmission = 1
	sparkles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.35), NumberSequenceKeypoint.new(1, 0) })
	sparkles.Lifetime = NumberRange.new(0.4, 0.7)
	sparkles.Rate = 3
	sparkles.Speed = NumberRange.new(0.3, 0.8)
	sparkles.SpreadAngle = Vector2.new(60, 60)
	sparkles.Parent = nugget

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Pick up gold"
	prompt.ObjectText = "Gold piece"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12 -- reaches the riverbed while swimming
	prompt.RequiresLineOfSight = false
	prompt.Parent = nugget

	local function respawn()
		if nugget.Parent and prompt.Enabled == false then
			nugget.Transparency = 0
			sparkles.Enabled = true
			prompt.Enabled = true
		end
	end
	if respawns then
		table.insert(goldPieceRespawns, respawn)
	end

	prompt.Triggered:Connect(function(player: Player)
		if not prompt.Enabled or not player:GetAttribute("Faction") then
			return
		end
		local root, humanoid = rootOf(player)
		if not root or not humanoid or player.Character:GetAttribute("Mounted") or LongAction.IsBusy(player) then
			return
		end
		-- Press once: kneel down and pick it up (GatherAnimation shows it).
		-- You're rooted to the spot for the whole pickup; pressing a move or
		-- jump key cancels it and you don't get the gold. Only a finished
		-- pickup pays out. The piece is kept for you meanwhile.
		local finish = LongAction.Begin(player, {
			Action = "PickUp",
			Period = G.GoldPiecePickupSeconds,
			FaceTowards = nugget.Position,
			Text = "Picking up gold",
			Seconds = G.GoldPiecePickupSeconds,
		})
		if not finish then
			return
		end
		prompt.Enabled = false
		local character = player.Character
		local cancelled = false
		local release = Movement.Root(player, "GoldPickup", function()
			cancelled = true
		end)
		local startPos = root.Position
		local started = os.clock()
		local finished, moved = false, false
		while true do
			task.wait(0.1)
			local alive = player.Parent ~= nil
				and player.Character == character
				and humanoid.Parent ~= nil
				and humanoid.Health > 0
				and nugget.Parent ~= nil
			-- shoved or knocked off the spot counts as moving too
			moved = root.Parent ~= nil and ((root.Position - startPos) * Vector3.new(1, 0, 1)).Magnitude > 2
			if cancelled or moved or not alive then
				break
			end
			if os.clock() - started >= G.GoldPiecePickupSeconds then
				finished = true
				break
			end
		end
		release()
		finish()
		if not finished then
			if nugget.Parent then
				prompt.Enabled = true -- still there for you or anyone else
			end
			if (cancelled or moved) and player.Parent and humanoid.Health > 0 then
				Notify.Send(player, "You moved, so you didn't pick up the gold.", "info")
			end
			return
		end
		give(player, "Gold", G.GoldPieceYield)
		if not respawns then
			nugget:Destroy()
			return
		end
		nugget.Transparency = 1
		sparkles.Enabled = false
		task.delay(G.GoldPieceRespawnSeconds, respawn)
	end)
	return nugget
end

function ResourceService.Init()
	nodesFolder = Instance.new("Folder")
	nodesFolder.Name = "ResourceNodes"
	nodesFolder.Parent = Workspace
	goldPiecesFolder = Instance.new("Folder")
	goldPiecesFolder.Name = "GoldPieces"
	goldPiecesFolder.Parent = nodesFolder
	GearService.Init() -- the pickaxe and its shop

	-- Gold: mostly along the south bank of the river, a few in Settler Valley
	for _ = 1, G.GoldRiverNodes do
		local p = flatSpot(isGoldBank, 6, 4000) -- a small band, so look hard
		if p then
			createGoldRock(p, false, true)
		end
	end
	for _ = 1, G.GoldSettlerNodes do
		createGoldRock(Zones.RandomPointInFaction("Settlers", rng), false, true)
	end
	-- fixed spots the place owner placed on the map (some high up in the mountains)
	for _, spot in G.GoldRockSpots or {} do
		createGoldRock(Vector3.new(spot.X, Landscape.HeightAt(spot.X, spot.Z), spot.Z), false, true)
	end
	-- the rich vein (double)
	for i = 1, G.RichGoldNodes do
		local a = (i / G.RichGoldNodes) * math.pi * 2
		createGoldRock(G.GoldVein + Vector3.new(math.cos(a), 0, math.sin(a)) * 14, true, true)
	end

	-- Powder kegs: mostly in the badlands, the rest in the desert and sagebrush
	for i = 1, G.PowderKegs do
		spawnKegPile(i <= math.floor(G.PowderKegs * G.PowderKegsInBadlands + 0.5))
	end

	-- Small gold pieces along and in the river
	for _, spot in goldPieceSpots() do
		createGoldPiece(spot, true)
	end
	-- small powder depots
	for _, spot in G.PowderDepotSpots do
		createPromptNode("PowderDepot", spot, false)
	end

	-- Deer and buffalo, by region
	spawnWildAnimals()

	-- Game trails for trap collectors: in the Warrior Lands, and rich ones by the buffalo herds
	for _ = 1, Config.Collectors.GameTrailsPerArea do
		createGameTrail(Zones.RandomPointInFaction("Warriors", rng), false)
	end
	for i = 1, Config.Collectors.RichGameTrails do
		local herd = G.BuffaloHerds[(i - 1) % #G.BuffaloHerds + 1]
		local side = if i % 2 == 0 then 1 else -1
		createGameTrail(herd + Vector3.new(side * 30, 0, 0), true)
	end
end

-- Admin console: a stack of powder kegs at a spot (removed by the admin "clear"
-- command). These don't come back once taken.
function ResourceService.AdminSpawnKegs(position: Vector3): Model
	local model = createPromptNode("PowderKegs", position * Vector3.new(1, 0, 1), false)
	model:SetAttribute("AdminSpawned", true)
	return model
end

-- Admin console: a gold piece at a spot (doesn't come back once picked up).
function ResourceService.AdminSpawnGoldPiece(position: Vector3): BasePart
	local piece = createGoldPiece(position, false)
	piece:SetAttribute("AdminSpawned", true)
	return piece
end

-- Admin console: fill every mined-out (or half-mined) gold rock right now.
function ResourceService.RefillGoldRocks(): number
	local n = 0
	for _, rock in goldRocks do
		if rock.Left < G.GoldPerRock then
			n += 1
			refillRock(rock)
		end
	end
	return n
end

-- Admin console: bring back every picked-up river gold piece right now.
function ResourceService.RefillGoldPieces(): number
	local n = 0
	for _, piece in goldPiecesFolder:GetChildren() do
		local prompt = piece:FindFirstChildOfClass("ProximityPrompt")
		if prompt and not prompt.Enabled then
			n += 1
		end
	end
	for _, respawn in goldPieceRespawns do
		respawn()
	end
	return n
end

-- Where the river gold pieces are (first one), for the admin Travel tab.
function ResourceService.FirstGoldPiece(): Vector3?
	local piece = goldPiecesFolder and goldPiecesFolder:FindFirstChild("GoldPiece")
	return if piece and piece:IsA("BasePart") then piece.Position else nil
end

return ResourceService
