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
local Movement = require(script.Parent.Movement)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local N = Config.Nitro

local NitroService = {}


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

local fallWatch: { [Player]: boolean } = {} -- players whose falls are being watched

-- Nitro slows you down (Movement works out the actual speed).
local function updateCap(player: Player)
	local speed = nil
	if NitroService.Get(player) > 0 then
		speed = if player:GetAttribute("Riding") then N.MountedSpeed else N.FootSpeed
	end
	Movement.SetCap(player, "Nitro", speed)
end

-- Runs only while the player carries nitro: a hard landing sets it off.
local function watchFalls(player: Player)
	local falling = false
	while player.Parent and NitroService.Get(player) > 0 do
		task.wait(0.2)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if humanoid and root and humanoid.Health > 0 then
			local vy = root.AssemblyLinearVelocity.Y
			if vy < -N.HardFallSpeed then
				falling = true
			elseif falling and vy > -5 then
				falling = false
				NitroService.Detonate(player, nil)
			end
		else
			falling = false
		end
	end
	fallWatch[player] = nil
end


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

	-- Only players actually carrying nitro are watched. Picking it up (or
	-- losing it, or getting on or off a horse, or respawning) updates the
	-- speed cap once; a small loop watches for hard falls only while you
	-- carry it, and stops as soon as you don't.
	local function watch(player: Player)
		local function update()
			updateCap(player)
			if NitroService.Get(player) > 0 and not fallWatch[player] then
				fallWatch[player] = true
				task.spawn(watchFalls, player)
			end
		end
		player:GetAttributeChangedSignal("Nitro"):Connect(update)
		player:GetAttributeChangedSignal("Riding"):Connect(update)
		player.CharacterAdded:Connect(function(character)
			-- (Movement clears caps for a new body, so set it again once it's ready)
			character:WaitForChild("Humanoid", 10)
			task.defer(update)
		end)
		update()
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return NitroService
