--[[
	CombatService: knife (melee) and ranged weapons (bow, six-shooter).

	The client only says "I swung/shot this weapon toward this point".
	The server checks the player really holds that weapon, enforces the cooldown,
	does its own hit detection, and applies damage.

	Rules:
	  - No damage inside the Trading Post town.
	  - No friendly fire within a faction.
	  - Defenders take 15% less damage inside their own faction's area.
	  - Warriors deal extra melee damage (signature edge).
	  - Killing a player takes 20% of each of their resources.
	    (Starter weapons can't be looted, and that's all anyone has for now.)
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local ResourceService = require(script.Parent.ResourceService)
local HorseService = require(script.Parent.HorseService)
local NitroService = require(script.Parent.NitroService)
local LawService = require(script.Parent.LawService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local CombatService = {}

local rng = Random.new()
local lastAttackAt: { [Player]: number } = {}
local lastHitBy: { [Player]: { Attacker: Player, Time: number } } = {}

type Target = { Kind: string, Model: Model, Humanoid: Humanoid? }

-- Work out what a part belongs to: a character with a Humanoid, or a game animal.
local function resolveTarget(part: Instance): Target?
	local model = part:FindFirstAncestorOfClass("Model")
	while model do
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if humanoid then
			return { Kind = "Humanoid", Model = model, Humanoid = humanoid }
		end
		if model:GetAttribute("Animal") then
			return { Kind = "Animal", Model = model }
		end
		if model:GetAttribute("Horse") then
			return { Kind = "Horse", Model = model }
		end
		if model:GetAttribute("WildHorse") then
			return nil -- wild horses are tamed, not shot
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return nil
end

local function damagePlayer(attacker: Player, victim: Player, humanoid: Humanoid, damage: number, kind: string): boolean
	local attackerFaction = attacker:GetAttribute("Faction")
	local victimFaction = victim:GetAttribute("Faction")
	if not victimFaction or victimFaction == attackerFaction then
		return false
	end
	local root = humanoid.Parent and humanoid.Parent:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or Zones.IsInTown(root.Position) then
		return false
	end
	if Zones.GetZone(root.Position) == victimFaction then
		damage *= (1 - Config.Balance.DefenderDamageReduction)
	end
	if humanoid.Health <= 0 then
		return false
	end
	lastHitBy[victim] = { Attacker = attacker, Time = os.clock() }
	if kind == "Ranged" and NitroService.Get(victim) > 0 and not humanoid.Parent:FindFirstChildOfClass("ForceField") then
		NitroService.Detonate(victim, attacker) -- shooting a nitro carrier sets it off
		return true
	end
	humanoid:TakeDamage(damage) -- TakeDamage respects spawn protection force fields
	return true
end

local function applyHit(attacker: Player, target: Target, damage: number, kind: string): boolean
	if target.Kind == "Animal" then
		ResourceService.DamageAnimal(target.Model, damage, attacker)
		return true
	end
	if target.Kind == "Horse" then
		return HorseService.DamageHorse(target.Model, damage, attacker)
	end
	local humanoid = target.Humanoid :: Humanoid
	local victim = Players:GetPlayerFromCharacter(target.Model)
	if victim then
		return damagePlayer(attacker, victim, humanoid, damage, kind)
	end
	-- Non-player humanoids (lawmen, train guards, future bots)
	if target.Model:GetAttribute("Lawman") then
		LawService.OnLawmanHit(attacker)
	end
	humanoid:TakeDamage(damage)
	return true
end

-- Your own body and the horse you're riding never block or take your hits.
local function ignoreList(player: Player, character: Model): { Instance }
	local list: { Instance } = { character }
	local horse = HorseService.GetRiddenHorse(player)
	if horse then
		table.insert(list, horse)
	end
	return list
end

local function doMelee(player: Player, character: Model, root: BasePart, weapon)
	local reach = weapon.Range
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignoreList(player, character)
	local center = root.Position + root.CFrame.LookVector * (reach / 2)
	local parts = Workspace:GetPartBoundsInRadius(center, reach / 2 + 1.5, params)

	local best: Target? = nil
	local bestDistance = math.huge
	local seen = {}
	for _, part in parts do
		local target = resolveTarget(part)
		if target and not seen[target.Model] then
			seen[target.Model] = true
			local d = (target.Model:GetPivot().Position - root.Position).Magnitude
			if d < bestDistance then
				best, bestDistance = target, d
			end
		end
	end
	if best then
		local faction = player:GetAttribute("Faction")
		local multiplier = if faction then Config.Factions[faction].MeleeDamageMultiplier else 1
		if applyHit(player, best, weapon.Damage * multiplier, "Melee") then
			Remotes.Effect:FireClient(player, "Hit")
		end
	end
end

local function doRanged(player: Player, character: Model, weaponName: string, weapon, aim: Vector3)
	local head = character:FindFirstChild("Head") :: BasePart?
	if not head then
		return
	end
	local origin = head.Position
	local toAim = aim - origin
	if toAim.Magnitude < 0.5 then
		return
	end
	local spread = math.rad(weapon.SpreadDegrees)
	local direction = (CFrame.lookAt(Vector3.zero, toAim.Unit) * CFrame.Angles(
		rng:NextNumber(-spread, spread),
		rng:NextNumber(-spread, spread),
		0
	)).LookVector

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignoreList(player, character)
	local result = Workspace:Raycast(origin, direction * weapon.Range, params)
	local hitPosition = if result then result.Position else origin + direction * weapon.Range

	Remotes.Effect:FireAllClients("Tracer", weaponName, origin, hitPosition)

	if result then
		local target = resolveTarget(result.Instance)
		if target and applyHit(player, target, weapon.Damage, "Ranged") then
			Remotes.Effect:FireClient(player, "Hit")
		end
	end
end

-- Called when a player's character dies: the killer loots some resources.
function CombatService.OnPlayerDied(victim: Player)
	local info = lastHitBy[victim]
	lastHitBy[victim] = nil
	if not info or os.clock() - info.Time > Config.Combat.KillCreditSeconds then
		return
	end
	local killer = info.Attacker
	if not killer.Parent then
		return
	end
	local looted = {}
	for _, resource in Config.Resources do
		local amount = math.floor(Inventory.Get(victim, resource) * Config.Combat.KillLootFraction)
		if amount > 0 then
			Inventory.Add(victim, resource, -amount)
			Inventory.Add(killer, resource, amount)
			looted[resource] = amount
		end
	end
	local nitro = NitroService.Get(victim)
	if nitro > 0 then
		NitroService.Add(victim, -nitro)
		NitroService.Add(killer, nitro)
		Notify.Send(killer, `You took {nitro} nitroglycerin. Careful with it!`, "gain")
	end
	local lootText = Inventory.CostText(looted)
	if lootText ~= "" then
		Notify.Send(killer, `You took down {victim.DisplayName} and looted {lootText}.`, "gain")
		Notify.Send(victim, `{killer.DisplayName} took you down and looted {lootText}.`, "error")
	else
		Notify.Send(killer, `You took down {victim.DisplayName}.`, "gain")
	end
end

function CombatService.Init()
	Remotes.Attack.OnServerEvent:Connect(function(player: Player, weaponName: unknown, aim: unknown)
		if typeof(weaponName) ~= "string" or typeof(aim) ~= "Vector3" then
			return
		end
		local weapon = Config.Weapons[weaponName]
		if not weapon then
			return
		end
		local character = player.Character
		if not character then
			return
		end
		local tool = character:FindFirstChildOfClass("Tool")
		if not tool or tool:GetAttribute("Weapon") ~= weaponName then
			return
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not humanoid or humanoid.Health <= 0 or not root then
			return
		end

		local now = os.clock()
		if now - (lastAttackAt[player] or 0) < weapon.Cooldown * 0.85 then
			return
		end
		lastAttackAt[player] = now

		if Zones.IsInTown(root.Position) then
			Notify.Send(player, "No fighting in the Trading Post.", "error")
			return
		end

		if weapon.Kind == "Melee" then
			doMelee(player, character, root, weapon)
		else
			doRanged(player, character, weaponName, weapon, aim :: Vector3)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastAttackAt[player] = nil
		lastHitBy[player] = nil
	end)
end

return CombatService
