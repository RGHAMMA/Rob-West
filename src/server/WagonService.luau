--[[
	WagonService: gunpowder supply wagons (design doc sections 3 and 11).

	A wagon comes in from off the map on the desert side, rolls along the trail
	to the middle of town, stops a while to sell its wares, then heads back out
	the same way and leaves the map.

	Anyone can hold "Raid wagon" on one to grab a crate of gunpowder (not inside
	the Trading Post). A guard rides shotgun on every wagon. He leaves you alone
	until someone raids the wagon or shoots him; then he fires back at whoever did
	it for a while. Take him down and he drops some gunpowder.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local LootService = require(script.Parent.LootService)
local NpcGun = require(script.Parent.NpcGun)

local W = Config.Wagons
local GUARD = W.Guard

local WagonService = {}

-- Fired as (wagon: Model, arrivedWithCrates: number) when a wagon reaches town.
local arrivedEvent = Instance.new("BindableEvent")
WagonService.Arrived = arrivedEvent.Event
-- Fired as (wagon: Model) when a wagon sets off.
local departedEvent = Instance.new("BindableEvent")
WagonService.Departed = departedEvent.Event

local folder: Folder
local active = 0
local rng = Random.new()

local function buildWagon(cf: CFrame): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "SupplyWagon"
	local bed = Parts.Block({
		Name = "WagonBed",
		Size = Vector3.new(6, 1.5, 10),
		CFrame = cf * CFrame.new(0, 2.5, 0),
		Color = Color3.fromRGB(120, 82, 50),
		Material = Enum.Material.Wood,
		CanCollide = false,
		Parent = model,
	})
	-- canvas cover
	Parts.Block({
		Name = "Cover",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(9, 6, 6),
		CFrame = cf * CFrame.new(0, 3.5, 0.5) * CFrame.Angles(0, math.rad(90), 0),
		Color = Color3.fromRGB(235, 225, 200),
		Material = Enum.Material.Fabric,
		CanCollide = false,
		Parent = model,
	})
	for _, offset in { Vector3.new(3.3, 1.6, 3.5), Vector3.new(-3.3, 1.6, 3.5), Vector3.new(3.3, 1.6, -3.5), Vector3.new(-3.3, 1.6, -3.5) } do
		Parts.Block({
			Name = "Wheel",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.4, 3.2, 3.2),
			CFrame = cf * CFrame.new(offset),
			Color = Color3.fromRGB(70, 50, 30),
			CanCollide = false,
			Parent = model,
		})
	end
	-- the horse pulling it (simple block horse)
	Parts.Block({
		Name = "DraftHorse",
		Size = Vector3.new(2.4, 2.6, 5.5),
		CFrame = cf * CFrame.new(0, 4, -9),
		Color = Color3.fromRGB(100, 70, 45),
		Material = Enum.Material.Fabric,
		CanCollide = false,
		Parent = model,
	})
	model.PrimaryPart = bed
	return model, bed
end

-- The guard riding shotgun at the front of the wagon. Returns the guard model.
local function addGuard(model: Model, bed: BasePart): Model?
	local description = Instance.new("HumanoidDescription")
	local skin = Color3.fromRGB(200, 160, 120)
	description.HeadColor = skin
	description.LeftArmColor = skin
	description.RightArmColor = skin
	description.TorsoColor = Color3.fromRGB(110, 90, 60)
	description.LeftLegColor = Color3.fromRGB(60, 50, 40)
	description.RightLegColor = description.LeftLegColor
	local ok, guard = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or not guard then
		warn("Couldn't create a wagon guard:", guard)
		return nil
	end
	guard.Name = "Wagon Guard"
	guard:SetAttribute("WagonGuard", true)
	local humanoid = guard:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = "Wagon Guard"
	humanoid.MaxHealth = GUARD.Health
	humanoid.Health = GUARD.Health
	humanoid.WalkSpeed = 0
	local root = guard:FindFirstChild("HumanoidRootPart") :: BasePart
	-- stand at the front of the bed, facing forward
	local _, size = guard:GetBoundingBox()
	guard:PivotTo(bed.CFrame * CFrame.new(0, 0.75 + size.Y / 2, -4.2))
	root.Anchored = true
	guard.Parent = model
	return guard
end

local function launch()
	local from, to = W.RouteStart, W.RouteEnd
	local model, bed = buildWagon(CFrame.lookAt(from, to))
	if not Zones.IsInTown(to) then
		warn("[Wagons] Config.Wagons.RouteEnd should be in the middle of town")
	end
	local label = Parts.Label(bed, "Gunpowder wagon", Color3.fromRGB(255, 220, 160), 90, 5)
	local labelText = label:FindFirstChildOfClass("TextLabel") :: TextLabel
	local crates = W.Crates
	model:SetAttribute("Crates", crates)
	model.Parent = folder
	active += 1

	local guard = addGuard(model, bed)
	local angryAt: { [Player]: number } = {} -- player -> until when the guard shoots at them
	local function provoke(player: Player?)
		if player and guard and guard.Parent then
			angryAt[player] = os.clock() + GUARD.AngrySeconds
		end
	end

	local prompt = FilteredPrompt.Make(bed, "RaidPrompt", "Raid wagon", "Anyone", W.RaidHoldSeconds)
	prompt.MaxActivationDistance = 12
	prompt.ObjectText = `{crates} crates`
	prompt.Triggered:Connect(function(player)
		if crates <= 0 or not player:GetAttribute("Faction") then
			return
		end
		if Zones.IsInTown(bed.Position) then
			Notify.Send(player, "No raiding inside the Trading Post. Wait till it's out of town!", "error")
			return
		end
		crates -= 1
		model:SetAttribute("Crates", crates)
		Inventory.Add(player, "Gunpowder", W.GunpowderPerCrate)
		Notify.Send(player, `+{W.GunpowderPerCrate} Gunpowder from the wagon!`, "gain")
		prompt.ObjectText = `{crates} crate{if crates == 1 then "" else "s"}`
		if crates <= 0 then
			prompt:SetAttribute("Active", false)
			label.Enabled = false
		end
		provoke(player)
	end)

	if guard then
		local humanoid = guard:FindFirstChildOfClass("Humanoid") :: Humanoid
		-- shot at: get angry at whoever hit him
		guard:GetAttributeChangedSignal("LastHitByUserId"):Connect(function()
			local id = guard:GetAttribute("LastHitByUserId")
			provoke(if id then Players:GetPlayerByUserId(id) else nil)
		end)
		humanoid.Died:Connect(function()
			local root = guard:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				local amount = rng:NextInteger(GUARD.LootAmount[1], GUARD.LootAmount[2])
				LootService.DropBotLoot(root.Position - Vector3.new(0, 2, 0), "Gunpowder", amount, "Guard's loot")
			end
			table.clear(angryAt)
			task.delay(2, function()
				guard:Destroy()
			end)
		end)
		-- fire back at anyone who's provoked him
		task.spawn(function()
			local lastShot = 0
			while guard.Parent and humanoid.Health > 0 do
				task.wait(0.3)
				local head = guard:FindFirstChild("Head") :: BasePart?
				local root = guard:FindFirstChild("HumanoidRootPart") :: BasePart?
				if not head or not root then
					break
				end
				local best, bestPlayer, bestDistance = nil, nil, GUARD.Range
				for player, untilTime in angryAt do
					if os.clock() > untilTime or not player.Parent then
						angryAt[player] = nil
					else
						local character = player.Character
						local targetRoot = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
						local targetHumanoid = character and character:FindFirstChildOfClass("Humanoid")
						if targetRoot and targetHumanoid and targetHumanoid.Health > 0 then
							local d = (targetRoot.Position - root.Position).Magnitude
							if d < bestDistance then
								best, bestPlayer, bestDistance = character, player, d
							end
						end
					end
				end
				if best and bestPlayer then
					local targetRoot = best:FindFirstChild("HumanoidRootPart") :: BasePart
					guard:PivotTo(CFrame.lookAt(root.Position, Vector3.new(targetRoot.Position.X, root.Position.Y, targetRoot.Position.Z)))
					if os.clock() - lastShot >= GUARD.FireSeconds then
						lastShot = os.clock()
						NpcGun.Shoot(guard, best, bestPlayer, GUARD.Damage, GUARD.Range, 3)
					end
				end
			end
		end)
	end

	departedEvent:Fire(model)

	-- Moves the wagon from a to b (facing b) at wagon speed.
	-- (The model's pivot is its wagon bed, 2.5 studs above the ground; the guard turns with it.)
	local function drive(a: Vector3, b: Vector3)
		local dir = (b - a).Unit
		local length = (b - a).Magnitude
		local startPivot = CFrame.lookAt(a, b) * CFrame.new(0, 2.5, 0)
		model:PivotTo(startPivot)
		local travelled = 0
		while travelled < length and model.Parent do
			local dt = task.wait(0.1)
			travelled = math.min(length, travelled + W.Speed * dt)
			model:PivotTo(startPivot + dir * travelled)
		end
	end

	task.spawn(function()
		drive(from, to)
		if not model.Parent then
			active -= 1
			return
		end
		arrivedEvent:Fire(model, crates)
		-- selling in town
		labelText.Text = "Gunpowder wagon (selling)"
		task.wait(W.PauseSeconds)
		labelText.Text = "Gunpowder wagon"
		-- turn around and head back out through the desert
		drive(to, from)
		model:Destroy()
		active -= 1
	end)
end

function WagonService.Init()
	folder = Instance.new("Folder")
	folder.Name = "SupplyWagons"
	folder.Parent = Workspace

	task.spawn(function()
		task.wait(5)
		while true do
			if active < W.MaxAtOnce then
				launch()
			end
			task.wait(W.SpawnEverySeconds)
		end
	end)
end

-- Admin console: sends a supply wagon out right now.
function WagonService.LaunchNow()
	launch()
end

-- For bounty jobs: wagons on the road right now.
function WagonService.GetActive(): { Model }
	return folder:GetChildren() :: { any }
end

return WagonService
