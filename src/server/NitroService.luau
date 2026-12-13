--[[
	NitroService: carrying nitroglycerin, and crafting it into dynamite.

	Nitroglycerin only comes from robbing the Nitro Express (TrainService).
	While you carry it:
	  - you move slower, and can't ride at full gallop
	  - if you're SHOT, or land a hard fall, it blows up: you go down, and
	    anyone close by gets hurt
	  - if someone knifes you down instead, they take your vials
	Crafting: the "Craft dynamite" button turns 1 nitro + 5 gunpowder into 2 dynamite.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local WeaponSounds = require(ReplicatedStorage.Shared.WeaponSounds)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local N = Config.Nitro

local NitroService = {}

local DEFAULT_WALK_SPEED = Config.WalkSpeed

function NitroService.Get(player: Player): number
	return player:GetAttribute("Nitro") or 0
end

function NitroService.Add(player: Player, amount: number)
	player:SetAttribute("Nitro", math.max(0, NitroService.Get(player) + amount))
end

-- Blow up the nitro a player is carrying.
function NitroService.Detonate(player: Player, cause: Player?)
	if NitroService.Get(player) <= 0 then
		return
	end
	player:SetAttribute("Nitro", 0)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return
	end
	local boom = Instance.new("Explosion")
	boom.Position = root.Position
	boom.BlastRadius = N.BlastRadius
	boom.BlastPressure = 0
	boom.DestroyJointRadiusPercent = 0
	boom.Parent = Workspace
	WeaponSounds.PlayAt(root.Position, WeaponSounds.Explosion)

	-- Hurt anyone close by
	for _, other in Players:GetPlayers() do
		local otherCharacter = other.Character
		local otherRoot = otherCharacter and otherCharacter:FindFirstChild("HumanoidRootPart") :: BasePart?
		local otherHumanoid = otherCharacter and otherCharacter:FindFirstChildOfClass("Humanoid")
		if other ~= player and otherRoot and otherHumanoid then
			if (otherRoot.Position - root.Position).Magnitude <= N.BlastRadius then
				otherHumanoid:TakeDamage(N.BlastDamage)
			end
		end
	end
	humanoid.Health = 0
	Notify.Send(player, "Your nitroglycerin blew up!", "error")
	if cause and cause.Parent then
		Notify.Send(cause, `You hit {player.DisplayName}'s nitro and it went off!`, "gain")
	end
end

-- Base walk speed before nitro slows you down (horse speed while riding).
-- (AdminSpeed is a multiplier set from the admin console.)
local function baseSpeed(player: Player): number
	local multiplier = player:GetAttribute("AdminSpeed") or 1
	if player:GetAttribute("Riding") then
		local breed = player:GetAttribute("HorseBreed")
		local info = breed and Config.Horses.Breeds[breed]
		if info then
			return info.Speed * multiplier
		end
	end
	return DEFAULT_WALK_SPEED * multiplier
end

local wasFalling: { [Player]: boolean } = {}

function NitroService.Init()
	Remotes.CraftDynamite.OnServerEvent:Connect(function(player)
		local recipe = Config.DynamiteRecipe
		if NitroService.Get(player) < recipe.Nitro then
			Notify.Send(player, "You need nitroglycerin from the Nitro Express.", "error")
			return
		end
		if not Inventory.Spend(player, { Gunpowder = recipe.Gunpowder }) then
			Notify.Send(player, `You also need {recipe.Gunpowder} Gunpowder.`, "error")
			return
		end
		NitroService.Add(player, -recipe.Nitro)
		Inventory.AddDynamite(player, recipe.Makes)
		Notify.Send(player, `Crafted {recipe.Makes} dynamite!`, "gain")
	end)

	-- Speed limit and hard-fall check for nitro carriers
	task.spawn(function()
		while true do
			task.wait(0.2)
			for _, player in Players:GetPlayers() do
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if humanoid and root and humanoid.Health > 0 then
					local carrying = NitroService.Get(player) > 0
					local speed = baseSpeed(player)
					if carrying then
						speed = math.min(speed, if player:GetAttribute("Riding") then N.MountedSpeed else N.FootSpeed)
					end
					if humanoid.WalkSpeed ~= speed then
						humanoid.WalkSpeed = speed
					end

					local vy = root.AssemblyLinearVelocity.Y
					if carrying then
						if vy < -N.HardFallSpeed then
							wasFalling[player] = true
						elseif wasFalling[player] and vy > -5 then
							wasFalling[player] = nil
							NitroService.Detonate(player, nil)
						end
					else
						wasFalling[player] = nil
					end
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		wasFalling[player] = nil
	end)
end

return NitroService
