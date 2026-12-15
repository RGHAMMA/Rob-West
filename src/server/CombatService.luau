--[[
	CombatService: melee, ranged and thrown weapons.

	Bow arrows fly the same way as thrown weapons, from the normal attack.
	Aiming down the sights tightens gun and bow spread.

	Throwing (tomahawk, spear) has its own button on the client. The server
	waits for the arm to swing through, then launches the weapon: every screen
	draws it flying (Effects.luau) and the damage lands when it arrives. The
	weapon disappears from your hand until the throw cooldown is over.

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
local WeaponLooks = require(ReplicatedStorage.Shared.WeaponLooks)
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
local lastThrowAt: { [Player]: number } = {}

-- Seconds from pressing throw until the weapon leaves the hand. Matches the
-- client throw move (CombatAnimation: 0.55 seconds, released at 42%).
local THROW_RELEASE_SECONDS = 0.23
-- How fast thrown weapons fly, in studs per second
local THROW_SPEED = { Tomahawk = 100, Spear = 120 }
-- Bow: the arrow leaves the string this long after the click (CombatAnimation:
-- the bow move is 0.5 seconds, released at 45%) and flies this fast
local BOW_RELEASE_SECONDS = 0.22
local ARROW_SPEED = 220
-- Aiming down the sights (right mouse / L2 / Aim button) multiplies spread by this
local ADS_SPREAD = 0.4
local lastHitBy: { [Player]: { Attacker: Player, Time: number } } = {}
local wagonWarned: { [Player]: number } = {} -- when we last told a Settler not to shoot a wagon guard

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
		if model:GetAttribute("Horse") or model:GetAttribute("WildHorse") then
			return { Kind = "Horse", Model = model }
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
	-- Non-player humanoids (lawmen, train guards, bots)
	local botFaction = target.Model:GetAttribute("BotFaction")
	if botFaction and botFaction == attacker:GetAttribute("Faction") then
		return false -- no friendly fire on your own faction's bots
	end
	if target.Model:GetAttribute("Lawman") then
		LawService.OnLawmanHit(attacker)
	end
	-- Settlers don't attack supply wagons (they trade with them instead)
	if target.Model:GetAttribute("WagonGuard") then
		local faction = attacker:GetAttribute("Faction")
		local trade = faction and Config.Wagons.Trade[faction]
		if trade and trade.CanRaid == false then
			local last = wagonWarned[attacker]
			if not last or os.clock() - last > 5 then
				wagonWarned[attacker] = os.clock()
				Notify.Send(attacker, `{Config.Factions[faction].DisplayName} don't attack supply wagons. Press T next to one to trade.`, "error")
			end
			return false
		end
	end
	target.Model:SetAttribute("LastHitByUserId", attacker.UserId)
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

-- Damage multiplier at a distance: 1 up close, sliding gradually down to
-- MinDamageFraction between FalloffStart and FalloffEnd (see Config.Weapons).
-- Weapons without falloff numbers (shotgun, bow) always do full damage.
local function falloff(weaponName: string, distance: number): number
	local weapon = Config.Weapons[weaponName]
	local start, finish = weapon and weapon.FalloffStart, weapon and weapon.FalloffEnd
	if not start or not finish or finish <= start then
		return 1
	end
	local t = math.clamp((distance - start) / (finish - start), 0, 1)
	return 1 - t * (1 - (weapon.MinDamageFraction or 0.5))
end

-- Fires one or more hitscan shots (bullets or pellets).
local function doRanged(player: Player, character: Model, weaponName: string, aim: Vector3, damage: number, range: number, spreadDegrees: number, pellets: number)
	local head = character:FindFirstChild("Head") :: BasePart?
	if not head then
		return
	end
	local origin = head.Position
	local toAim = aim - origin
	if toAim.Magnitude < 0.5 then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignoreList(player, character)

	local spread = math.rad(spreadDegrees)
	local anyHit = false
	for _ = 1, pellets do
		local direction = (CFrame.lookAt(Vector3.zero, toAim.Unit) * CFrame.Angles(
			rng:NextNumber(-spread, spread),
			rng:NextNumber(-spread, spread),
			0
		)).LookVector
		local result = Workspace:Raycast(origin, direction * range, params)
		local hitPosition = if result then result.Position else origin + direction * range
		Remotes.Effect:FireAllClients("Tracer", weaponName, origin, hitPosition)
		if result then
			local target = resolveTarget(result.Instance)
			local dealt = damage * falloff(weaponName, (hitPosition - origin).Magnitude)
			if target and applyHit(player, target, dealt, "Ranged") then
				anyHit = true
			end
		end
	end
	if anyHit then
		Remotes.Effect:FireClient(player, "Hit")
	end
end

-- Guns hold MagazineSize shots (Config.Weapons). The count lives on the Tool
-- ("Ammo" attribute; missing = full), so a fresh gun after respawning is full.
local RELOAD_START_DELAY = 0.35 -- let the last shot's recoil play out first

local function startReload(character: Model, tool: Tool, weaponName: string, weapon, delaySeconds: number)
	tool:SetAttribute("Reloading", true)
	task.delay(delaySeconds, function()
		if not tool.Parent then
			return
		end
		Remotes.Effect:FireAllClients("Swing", character, weaponName, "Reload")
		task.delay(weapon.ReloadSeconds or 2, function()
			if tool.Parent then
				tool:SetAttribute("Ammo", weapon.MagazineSize)
				tool:SetAttribute("Reloading", nil)
			end
		end)
	end)
end

-- Hides or shows the weapon in your hand (it's "away" after a throw)
local function setWeaponHidden(tool: Tool, hidden: boolean)
	for _, part in tool:GetDescendants() do
		if part:IsA("BasePart") then
			part.Transparency = if hidden then 1 else 0
		end
	end
end

type Launch = {
	Projectile: string, -- what flies (WeaponLooks name: "Tomahawk", "Spear", "Arrow")
	Damage: number,
	Range: number,
	SpreadDegrees: number,
	Speed: number, -- studs per second
	ReleaseSeconds: number, -- wait for the arm to let go
}

-- Launches a projectile toward aim once the arm move lets it go: every screen
-- draws it flying (Effects.luau), and the damage lands when it arrives.
local function launch(player: Player, character: Model, aim: Vector3, spec: Launch, onRelease: (() -> ())?)
	task.delay(spec.ReleaseSeconds, function()
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local head = character:FindFirstChild("Head") :: BasePart?
		if not character.Parent or not head or not humanoid or humanoid.Health <= 0 then
			return
		end
		if onRelease then
			onRelease()
		end

		-- aim from the eyes (like a gun), but it flies out of your hand
		local toAim = aim - head.Position
		if toAim.Magnitude < 0.5 then
			toAim = character:GetPivot().LookVector
		end
		local spread = math.rad(spec.SpreadDegrees)
		local direction = (CFrame.lookAt(Vector3.zero, toAim.Unit) * CFrame.Angles(
			rng:NextNumber(-spread, spread),
			rng:NextNumber(-spread, spread),
			0
		)).LookVector
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = ignoreList(player, character)
		local result = Workspace:Raycast(head.Position, direction * spec.Range, params)
		local hitPosition = if result then result.Position else head.Position + direction * spec.Range

		local hand = character:FindFirstChild("RightHand") :: BasePart?
		local from = if hand then hand.Position else head.Position
		local flight = (hitPosition - from).Magnitude / spec.Speed
		local target = if result then resolveTarget(result.Instance) else nil
		-- last value: true = it struck the ground or a wall and sticks there;
		-- false = it hit someone (or nothing) and drops
		Remotes.Effect:FireAllClients("Thrown", spec.Projectile, from, hitPosition, flight, target == nil and result ~= nil)

		if target then
			task.delay(flight, function()
				if not player.Parent or not target.Model.Parent or Zones.IsInTown(hitPosition) then
					return
				end
				if applyHit(player, target, spec.Damage, "Ranged") then
					Remotes.Effect:FireClient(player, "Hit")
				end
			end)
		end
	end)
end

-- Throws the weapon you're holding toward aim. It's gone from your hand
-- until the throw cooldown ends.
local function doThrow(player: Player, character: Model, tool: Tool, weaponName: string, aim: Vector3, weapon)
	local throw = weapon.Throw
	tool:SetAttribute("Thrown", true)
	Remotes.Effect:FireAllClients("Swing", character, weaponName, "Throw")
	launch(player, character, aim, {
		Projectile = weaponName,
		Damage = throw.Damage,
		Range = throw.Range,
		SpreadDegrees = 1,
		Speed = THROW_SPEED[weaponName] or 100,
		ReleaseSeconds = THROW_RELEASE_SECONDS,
	}, function()
		if tool.Parent then
			setWeaponHidden(tool, true)
		end
	end)
	task.delay(throw.Cooldown * 0.9, function()
		if tool.Parent then
			setWeaponHidden(tool, false)
			tool:SetAttribute("Thrown", nil)
		end
	end)
end

-- Bow: draw, then loose an arrow you can see fly
local function doArrow(player: Player, character: Model, aim: Vector3, weapon, aiming: boolean)
	launch(player, character, aim, {
		Projectile = "Arrow",
		Damage = weapon.Damage,
		Range = weapon.Range,
		SpreadDegrees = (weapon.SpreadDegrees or 0) * (if aiming then ADS_SPREAD else 1),
		Speed = ARROW_SPEED,
		ReleaseSeconds = BOW_RELEASE_SECONDS,
	})
end

-- Called when a player's character dies: the killer loots some resources.
-- Called when a player's character dies. Their resources and weapons drop in a
-- loot bag (LootService); a knife kill also takes their nitroglycerin.
-- Returns the killer, if someone got the kill.
function CombatService.OnPlayerDied(victim: Player): Player?
	local info = lastHitBy[victim]
	lastHitBy[victim] = nil
	if not info or os.clock() - info.Time > Config.Combat.KillCreditSeconds then
		return nil
	end
	local killer = info.Attacker
	if not killer.Parent then
		return nil
	end
	local nitro = NitroService.Get(victim)
	if nitro > 0 then
		NitroService.Add(victim, -nitro)
		NitroService.Add(killer, nitro)
		Notify.Send(killer, `You took {nitro} nitroglycerin. Careful with it!`, "gain")
	end
	Notify.Send(killer, `You took down {victim.DisplayName}! Grab their loot bag.`, "gain")
	Notify.Send(victim, `{killer.DisplayName} took you down. Your loot bag dropped where you fell.`, "error")
	return killer
end

function CombatService.Init()
	Remotes.Attack.OnServerEvent:Connect(function(player: Player, weaponName: unknown, aim: unknown, wantsThrow: unknown)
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
		if tool:GetAttribute("Thrown") then
			return -- it's still flying / not back in your hand yet
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not humanoid or humanoid.Health <= 0 or not root then
			return
		end

		-- Throwing is its own button (Q / Throw), only for throwable weapons
		local throwing = wantsThrow == true and weapon.Throw ~= nil
		if wantsThrow == true and not throwing then
			return
		end

		local now = os.clock()
		if throwing then
			if now - (lastThrowAt[player] or 0) < weapon.Throw.Cooldown * 0.85 then
				return
			end
		elseif now - (lastAttackAt[player] or 0) < weapon.Cooldown * 0.85 then
			return
		end

		if Zones.IsInTown(root.Position) then
			Notify.Send(player, "No fighting in the Trading Post.", "error")
			return
		end

		-- magazine: no shooting while reloading; the last shot starts a reload
		if not throwing and weapon.MagazineSize and not player:GetAttribute("AdminInfiniteAmmo") then
			if tool:GetAttribute("Reloading") then
				return
			end
			local ammo = tool:GetAttribute("Ammo")
			local left = (if typeof(ammo) == "number" then ammo else weapon.MagazineSize) - 1
			if left < 0 then
				return
			end
			tool:SetAttribute("Ammo", left)
			if left == 0 then
				startReload(character, tool, weaponName, weapon, RELOAD_START_DELAY)
			end
		end

		local aimAt = aim :: Vector3
		if throwing then
			lastThrowAt[player] = now
			lastAttackAt[player] = now
			doThrow(player, character, tool, weaponName, aimAt, weapon)
			return
		end
		lastAttackAt[player] = now

		-- everyone else sees the move (your own screen already played it)
		Remotes.Effect:FireAllClients("Swing", character, weaponName, WeaponLooks.AttackStyle(weaponName, weapon.Kind))
		local aiming = character:GetAttribute("Aiming") == true
		if weapon.Kind == "Melee" then
			doMelee(player, character, root, weapon)
		elseif weaponName == "Bow" then
			doArrow(player, character, aimAt, weapon, aiming)
		else
			local spread = (weapon.SpreadDegrees or 0) * (if aiming then ADS_SPREAD else 1)
			doRanged(player, character, weaponName, aimAt, weapon.Damage, weapon.Range, spread, weapon.Pellets or 1)
		end
	end)

	-- Aiming down the sights: other players see your aim pose, and your shots are tighter
	Remotes.WeaponAction.OnServerEvent:Connect(function(player, action, value)
		if action ~= "Aim" and action ~= "Reload" then
			return
		end
		local character = player.Character
		if not character then
			return
		end
		local tool = character:FindFirstChildOfClass("Tool")
		local weaponName = tool and tool:GetAttribute("Weapon")
		local weapon = weaponName and Config.Weapons[weaponName]
		if action == "Reload" then
			-- R key: top up a gun that isn't full
			if tool and weapon and weapon.MagazineSize and not tool:GetAttribute("Reloading") then
				local ammo = tool:GetAttribute("Ammo")
				if typeof(ammo) == "number" and ammo < weapon.MagazineSize then
					startReload(character, tool, weaponName, weapon, 0)
				end
			end
			return
		end
		local canAim = weapon ~= nil and weapon.Kind == "Ranged"
		character:SetAttribute("Aiming", if value == true and canAim then true else nil)
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastAttackAt[player] = nil
		lastThrowAt[player] = nil
		lastHitBy[player] = nil
		wagonWarned[player] = nil
	end)
end

return CombatService
