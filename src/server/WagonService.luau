--[[
	WagonService: supply wagons carrying gunpowder and metal (design doc sections 3 and 11).

	Wagons come in from off the map on two routes (east through the desert,
	west across the prairie; see Config.Wagons.Routes), roll along the trail to
	the middle of town, stop a while to sell their wares, then head back out the
	same way and leave the map.

	Every wagon carries a random amount of gunpowder and metal. Anyone can hold
	"Raid wagon" on a moving one to take a little of each (not inside the Trading
	Post); that comes out of the wagon's stock. A guard rides shotgun on every
	wagon. He leaves you alone until someone raids the wagon or shoots him; then
	he fires back at whoever did it for a while. Take him down and he drops some
	gunpowder, and the wagon breaks down: the horse bolts, the wagon stops, and
	anyone can loot everything left in it. The wreck disappears after a few minutes.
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

-- Fired as (wagon: Model, stockLeft: number) when a wagon reaches town
-- (stockLeft is gunpowder plus metal still on board).
local arrivedEvent = Instance.new("BindableEvent")
WagonService.Arrived = arrivedEvent.Event
-- Fired as (wagon: Model) when a wagon sets off.
local departedEvent = Instance.new("BindableEvent")
WagonService.Departed = departedEvent.Event

local folder: Folder
local activeOnRoute: { [string]: number } = {}
local rng = Random.new()

-- Parts that move on their own while the wagon rolls (horse legs swing,
-- wheels turn). Pivot is relative to the wagon bed; Local is relative to the pivot.
type Moving = { Part: BasePart, Pivot: CFrame, Local: CFrame, Kind: string, Phase: number, Radius: number }

local WOOD = Color3.fromRGB(120, 82, 50)
local PAINT = Color3.fromRGB(72, 98, 128) -- faded blue wagon box
local WHEEL_RED = Color3.fromRGB(150, 48, 36)
local IRON = Color3.fromRGB(45, 43, 42)
local CANVAS = Color3.fromRGB(236, 228, 206)
local HORSE = Color3.fromRGB(96, 62, 38)
local HORSE_DARK = Color3.fromRGB(45, 30, 20)
local LEATHER = Color3.fromRGB(40, 28, 20)

local BED_Y = 2.5 -- the bed's centre above the ground (the model's pivot)
local HORSE_Z = -12 -- the horse's centre, in front of the wagon

-- Builds a covered wagon pulled by a draft horse. cf is the ground under the
-- middle of the wagon, facing the way it drives (-Z is forward).
local function buildWagon(cf: CFrame): (Model, BasePart, { Moving })
	local model = Instance.new("Model")
	model.Name = "SupplyWagon"
	local moving: { Moving } = {}
	local bedCf = cf * CFrame.new(0, BED_Y, 0)
	local function part(name: string, size: Vector3, at: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): BasePart
		return Parts.Block({
			Name = name,
			Size = size,
			CFrame = bedCf * at,
			Color = color,
			Material = material or Enum.Material.Wood,
			Shape = shape or Enum.PartType.Block,
			CanCollide = false,
			Parent = model,
		})
	end

	-- the box: plank floor, painted sides with plank lines, end boards
	local bed = part("WagonBed", Vector3.new(6, 0.5, 11), CFrame.new(), WOOD, Enum.Material.WoodPlanks)
	for _, x in { -3, 3 } do
		part("SideBoard", Vector3.new(0.3, 1.7, 11), CFrame.new(x, 1.1, 0), PAINT, Enum.Material.WoodPlanks)
		for _, y in { 0.6, 1.2 } do
			part("PlankLine", Vector3.new(0.34, 0.08, 11.02), CFrame.new(x, y, 0), PAINT:Lerp(Color3.new(0, 0, 0), 0.35), Enum.Material.Wood)
		end
		part("SideRail", Vector3.new(0.4, 0.2, 11.2), CFrame.new(x, 2, 0), WOOD, Enum.Material.Wood)
		for _, z in { -5.3, -1.8, 1.8, 5.3 } do
			part("Stake", Vector3.new(0.38, 1.8, 0.3), CFrame.new(x, 1.1, z), WOOD:Lerp(Color3.new(0, 0, 0), 0.2))
		end
	end
	for _, z in { -5.45, 5.45 } do
		part("EndBoard", Vector3.new(6, 1.7, 0.3), CFrame.new(0, 1.1, z), PAINT, Enum.Material.WoodPlanks)
	end
	part("Axle", Vector3.new(7.4, 0.35, 0.35), CFrame.new(0, -0.4, 3.6), IRON, Enum.Material.Metal)
	part("Axle", Vector3.new(7.4, 0.35, 0.35), CFrame.new(0, -0.8, -3.6), IRON, Enum.Material.Metal)

	-- canvas bonnet: panels round an arch, with wooden bows showing through
	local archY, archR, panels = 2.0, 3.15, 8
	for i = 1, panels do
		local angle = math.pi * (i - 0.5) / panels -- 0 = right side, pi = left side
		local x, y = math.cos(angle) * archR, math.sin(angle) * archR
		local width = 2 * archR * math.sin(math.pi / panels / 2) + 0.08
		local tilt = CFrame.new(x, archY + y, 0) * CFrame.Angles(0, 0, angle - math.pi / 2)
		part("Canvas", Vector3.new(width, 0.12, 9), tilt * CFrame.new(0, 0, 0.6), CANVAS, Enum.Material.Fabric)
		for _, z in { -3.3, -0.6, 2.1, 4.8 } do
			part("Bow", Vector3.new(width, 0.16, 0.3), tilt * CFrame.new(0, -0.02, z), CANVAS:Lerp(Color3.new(0, 0, 0), 0.12), Enum.Material.Fabric)
		end
	end
	-- cargo you can see through the back: powder kegs
	for _, x in { -1.4, 1.4 } do
		Parts.Barrel(bedCf * CFrame.new(x, 0.25, 3.4) * CFrame.Angles(0, math.pi, 0), { Parent = model, Scale = 0.7 })
	end
	Parts.Barrel(bedCf * CFrame.new(0, 0.25, 1.2) * CFrame.Angles(0, math.pi, 0), { Parent = model, Scale = 0.7 })
	-- water barrel strapped to the side, and the driver's bench
	Parts.Barrel(bedCf * CFrame.new(3.8, -0.3, 0.5) * CFrame.Angles(0, -math.pi / 2, 0), { Parent = model, Scale = 0.45, Label = "WATER", Band = Color3.fromRGB(60, 80, 110) })
	part("Bench", Vector3.new(5, 0.35, 1.3), CFrame.new(0, 1.9, -4.6), WOOD)
	part("BenchBack", Vector3.new(5, 0.9, 0.2), CFrame.new(0, 2.4, -4.0), WOOD)
	part("Footboard", Vector3.new(5, 0.25, 1.6), CFrame.new(0, 0.9, -6.1) * CFrame.Angles(math.rad(-30), 0, 0), WOOD)

	-- wheels: spoked, red, with iron tyres (they turn as the wagon rolls)
	for _, spec in { { Z = 3.6, R = 2.2, Y = 2.2 }, { Z = -3.6, R = 1.75, Y = 1.75 } } do
		for _, x in { -3.55, 3.55 } do
			local pivot = CFrame.new(x, spec.Y - BED_Y, spec.Z)
			local function wheelPart(name: string, size: Vector3, localCf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?)
				local p = part(name, size, pivot * localCf, color, material, shape)
				table.insert(moving, { Part = p, Pivot = pivot, Local = localCf, Kind = "Wheel", Phase = 0, Radius = spec.R })
			end
			local d = spec.R * 2
			wheelPart("Tyre", Vector3.new(0.3, d, d), CFrame.new(), IRON, Enum.Material.Metal, Enum.PartType.Cylinder)
			wheelPart("Felloe", Vector3.new(0.34, d - 0.35, d - 0.35), CFrame.new(), WHEEL_RED:Lerp(Color3.new(0, 0, 0), 0.45), Enum.Material.Wood, Enum.PartType.Cylinder)
			local out = if x > 0 then 0.12 else -0.12
			for k = 0, 5 do
				wheelPart("Spoke", Vector3.new(0.16, d - 0.6, 0.2), CFrame.new(out, 0, 0) * CFrame.Angles(math.rad(k * 30), 0, 0), WHEEL_RED, Enum.Material.Wood)
			end
			wheelPart("Hub", Vector3.new(0.7, 0.8, 0.8), CFrame.new(out, 0, 0), IRON, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
	end

	-- shafts from the front axle along each side of the horse to its collar
	for _, x in { -1.65, 1.65 } do
		local a, b = Vector3.new(x * 0.9, -0.6, -3.6), Vector3.new(x, 2.0, HORSE_Z - 2.6)
		part("Shaft", Vector3.new(0.3, 0.3, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), WOOD)
	end

	-- the draft horse
	local h = CFrame.new(0, -BED_Y, HORSE_Z) -- ground under the horse, relative to the bed
	part("HorseBody", Vector3.new(2.6, 2.6, 4.6), h * CFrame.new(0, 4.6, 0), HORSE, Enum.Material.SmoothPlastic)
	part("HorseChest", Vector3.new(2.7, 2.7, 2.7), h * CFrame.new(0, 4.65, -2.2), HORSE, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	part("HorseRump", Vector3.new(2.8, 2.8, 2.8), h * CFrame.new(0, 4.7, 2.1), HORSE, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	part("HorseNeck", Vector3.new(1.4, 3.2, 1.7), h * CFrame.new(0, 6.3, -3.1) * CFrame.Angles(math.rad(-35), 0, 0), HORSE, Enum.Material.SmoothPlastic)
	part("HorseMane", Vector3.new(0.35, 3.3, 0.6), h * CFrame.new(0, 6.6, -2.55) * CFrame.Angles(math.rad(-35), 0, 0), HORSE_DARK, Enum.Material.Fabric)
	part("HorseHead", Vector3.new(1.15, 1.25, 2.6), h * CFrame.new(0, 7.3, -4.7) * CFrame.Angles(math.rad(-30), 0, 0), HORSE, Enum.Material.SmoothPlastic)
	part("HorseMuzzle", Vector3.new(1.05, 1.05, 0.9), h * CFrame.new(0, 6.65, -5.8) * CFrame.Angles(math.rad(-30), 0, 0), HORSE_DARK, Enum.Material.SmoothPlastic)
	part("Blaze", Vector3.new(0.3, 0.06, 1.8), h * CFrame.new(0, 7.95, -4.8) * CFrame.Angles(math.rad(-30), 0, 0), Color3.fromRGB(235, 230, 220), Enum.Material.SmoothPlastic)
	for _, x in { -0.35, 0.35 } do
		part("HorseEar", Vector3.new(0.25, 0.6, 0.25), h * CFrame.new(x, 8.2, -3.9), HORSE_DARK, Enum.Material.SmoothPlastic)
		part("Blinker", Vector3.new(0.08, 0.5, 0.5), h * CFrame.new(x * 1.75, 7.5, -4.6), LEATHER, Enum.Material.Leather)
	end
	part("HorseTail", Vector3.new(0.45, 2.6, 0.5), h * CFrame.new(0, 4.4, 3.5) * CFrame.Angles(math.rad(20), 0, 0), HORSE_DARK, Enum.Material.Fabric)
	-- harness: collar, hames, back strap, traces back to the wagon, reins to the bench
	part("Collar", Vector3.new(0.6, 2.7, 2.7), h * CFrame.new(0, 5.6, -2.9) * CFrame.Angles(math.rad(-20), math.rad(90), 0), LEATHER, Enum.Material.Leather, Enum.PartType.Cylinder)
	part("Hames", Vector3.new(0.35, 0.35, 0.35), h * CFrame.new(0, 7.1, -3.4), Color3.fromRGB(190, 160, 60), Enum.Material.Metal, Enum.PartType.Ball)
	part("BackStrap", Vector3.new(2.75, 0.5, 0.6), h * CFrame.new(0, 5, 0), LEATHER, Enum.Material.Leather)
	part("Bridle", Vector3.new(1.25, 0.2, 0.2), h * CFrame.new(0, 6.95, -5.4) * CFrame.Angles(math.rad(-30), 0, 0), LEATHER, Enum.Material.Leather)
	local function strap(name: string, a: Vector3, b: Vector3, thick: number)
		part(name, Vector3.new(thick, thick, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), LEATHER, Enum.Material.Leather)
	end
	for _, x in { -1.35, 1.35 } do
		strap("Trace", Vector3.new(x, 4.6 - BED_Y, HORSE_Z - 2.4), Vector3.new(x * 1.6, 0.2, -5.6), 0.18)
		strap("Rein", Vector3.new(x * 0.45, 6.9 - BED_Y, HORSE_Z - 5.3), Vector3.new(x * 0.6, 2.4, -4.8), 0.08)
	end
	-- legs swing as it walks (feathered white hooves like a draft horse)
	for _, leg in { { X = -0.8, Z = -1.9, Phase = 0 }, { X = 0.8, Z = -1.9, Phase = math.pi }, { X = -0.8, Z = 1.9, Phase = math.pi }, { X = 0.8, Z = 1.9, Phase = 0 } } do
		local pivot = h * CFrame.new(leg.X, 3.6, leg.Z)
		for _, piece in { { Name = "HorseLeg", Size = Vector3.new(0.8, 3.1, 0.8), Y = -1.55, Color = HORSE }, { Name = "Hoof", Size = Vector3.new(1, 0.6, 1), Y = -3.3, Color = Color3.fromRGB(230, 222, 205) } } do
			local localCf = CFrame.new(0, piece.Y, 0)
			local p = part(piece.Name, piece.Size, pivot * localCf, piece.Color, Enum.Material.SmoothPlastic)
			table.insert(moving, { Part = p, Pivot = pivot, Local = localCf, Kind = "Leg", Phase = leg.Phase, Radius = 0 })
		end
	end

	-- tag the horse and its harness, so a broken-down wagon can lose its horse
	local HORSE_PARTS = { Hoof = true, Collar = true, Hames = true, BackStrap = true, Bridle = true, Blaze = true, Blinker = true, Trace = true, Rein = true }
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") and (string.sub(p.Name, 1, 5) == "Horse" or HORSE_PARTS[p.Name]) then
			p:SetAttribute("WagonHorse", true)
		end
	end

	model.PrimaryPart = bed
	return model, bed, moving
end

-- Swings the horse's legs and turns the wheels after the wagon has moved.
local function animateWagon(bed: BasePart, moving: { Moving }, travelled: number)
	local bedCf = bed.CFrame
	local stride = travelled / 3.2 -- one leg cycle every ~6.4 studs
	for _, m in moving do
		local turn
		if m.Kind == "Leg" then
			turn = CFrame.Angles(math.sin(stride * math.pi + m.Phase) * math.rad(28), 0, 0)
		else
			turn = CFrame.Angles(-travelled / m.Radius, 0, 0)
		end
		m.Part.CFrame = bedCf * m.Pivot * turn * m.Local
	end
end

-- Ground height for the wagon: terrain and bridges, ignoring anything well
-- above where the wagon is (roofs, trees, signs).
local function groundAt(x: number, z: number, near: number): number
	return Zones.GroundY(x, z, near + 8)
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
	-- ride shotgun standing on the driver's bench, facing forward
	local _, size = guard:GetBoundingBox()
	guard:PivotTo(bed.CFrame * CFrame.new(1.2, 2.08 + size.Y / 2, -4.6))
	root.Anchored = true
	guard.Parent = model
	return guard
end

type Route = { Name: string, Start: Vector3, End: Vector3 }

local function stockText(stock: { [string]: number }): string
	return `{stock.Gunpowder} gunpowder, {stock.Metal} metal`
end

local function launch(route: Route): Model
	local from, to = route.Start, route.End
	local model, bed, moving = buildWagon(CFrame.lookAt(from, to))
	if not Zones.IsInTown(to) then
		warn(`[Wagons] the {route.Name} route should end in the middle of town`)
	end
	local label = Parts.Label(bed, "Supply wagon", Color3.fromRGB(255, 220, 160), 90, 5)
	local labelText = label:FindFirstChildOfClass("TextLabel") :: TextLabel
	-- what this wagon carries, rolled fresh for every wagon
	local stock = {
		Gunpowder = rng:NextInteger(W.Gunpowder[1], W.Gunpowder[2]),
		Metal = rng:NextInteger(W.Metal[1], W.Metal[2]),
	}
	local broken = false
	local function stockLeft(): number
		return stock.Gunpowder + stock.Metal
	end
	local function syncStock()
		model:SetAttribute("Gunpowder", stock.Gunpowder)
		model:SetAttribute("Metal", stock.Metal)
	end
	syncStock()
	model:SetAttribute("Route", route.Name)
	model.Parent = folder
	activeOnRoute[route.Name] = (activeOnRoute[route.Name] or 0) + 1
	model.Destroying:Connect(function()
		activeOnRoute[route.Name] -= 1
	end)

	local guard = addGuard(model, bed)
	local angryAt: { [Player]: number } = {} -- player -> until when the guard shoots at them
	local function provoke(player: Player?)
		if player and guard and guard.Parent then
			angryAt[player] = os.clock() + GUARD.AngrySeconds
		end
	end

	-- Takes up to `want` of each resource out of the wagon and gives it to the player.
	local function takeFrom(player: Player, want: { [string]: number }): { string }
		local got = {}
		for _, resource in { "Gunpowder", "Metal" } do
			local amount = math.min(want[resource] or 0, stock[resource])
			if amount > 0 then
				stock[resource] -= amount
				Inventory.Add(player, resource, amount)
				table.insert(got, `+{amount} {Config.ResourceInfo[resource].DisplayName}`)
			end
		end
		syncStock()
		return got
	end

	local prompt = FilteredPrompt.Make(bed, "RaidPrompt", "Raid wagon", "Anyone", W.RaidHoldSeconds)
	prompt.MaxActivationDistance = 12
	prompt.ObjectText = stockText(stock)
	prompt.Triggered:Connect(function(player)
		if broken or stockLeft() <= 0 or not player:GetAttribute("Faction") then
			return
		end
		if Zones.IsInTown(bed.Position) then
			Notify.Send(player, "No raiding inside the Trading Post. Wait till it's out of town!", "error")
			return
		end
		local got = takeFrom(player, W.RaidTake)
		Notify.Send(player, `{table.concat(got, ", ")} from the wagon!`, "gain")
		prompt.ObjectText = stockText(stock)
		if stockLeft() <= 0 then
			prompt:SetAttribute("Active", false)
			labelText.Text = "Supply wagon (empty)"
		end
		provoke(player)
	end)

	-- The guard is dead: the horse bolts, the wagon slumps onto a broken wheel
	-- and stops, and anyone can loot what's left. The wreck goes after a while.
	local function breakDown()
		if broken or not model.Parent then
			return
		end
		broken = true
		model:SetAttribute("Broken", true)
		prompt:SetAttribute("Active", false)
		for _, p in model:GetDescendants() do
			if p:IsA("BasePart") and p:GetAttribute("WagonHorse") then
				p:Destroy()
			end
		end
		for _, p in model:GetChildren() do
			if p:IsA("BasePart") and p.Name == "Shaft" then
				p.CFrame *= CFrame.new(0, -1.5, 0)
			end
		end
		-- slump onto the front-left corner
		model:PivotTo(model:GetPivot() * CFrame.new(0, -0.6, 0) * CFrame.Angles(math.rad(-4), 0, math.rad(7)))
		labelText.Text = if stockLeft() > 0 then "Broken wagon (loot it!)" else "Broken wagon (empty)"
		if stockLeft() > 0 then
			local loot = FilteredPrompt.Make(bed, "LootPrompt", "Loot wagon", "Anyone", W.LootHoldSeconds)
			loot.MaxActivationDistance = 12
			loot.ObjectText = stockText(stock)
			loot.Triggered:Connect(function(player)
				if stockLeft() <= 0 or not player:GetAttribute("Faction") then
					return
				end
				if Zones.IsInTown(bed.Position) then
					Notify.Send(player, "No looting inside the Trading Post.", "error")
					return
				end
				local got = takeFrom(player, { Gunpowder = stock.Gunpowder, Metal = stock.Metal })
				Notify.Send(player, `{table.concat(got, ", ")} looted from the wagon!`, "gain")
				loot:SetAttribute("Active", false)
				loot.ObjectText = "empty"
				labelText.Text = "Broken wagon (empty)"
			end)
		end
		task.delay(W.BrokenDespawnSeconds, function()
			if model.Parent then
				model:Destroy()
			end
		end)
	end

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
			breakDown()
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

	-- Moves the wagon from a to b (facing b) at wagon speed, following the
	-- ground: each axle sits on the terrain (the rendered terrain is a little
	-- above y=0, so a flat y would leave it half sunk), and it tilts on slopes.
	-- The model's pivot is its wagon bed, BED_Y above the ground; the guard rides along.
	local groundY = 0
	local rolled = 0
	local function place(pos: Vector3, dir: Vector3)
		local rear, front = pos - dir * 3.6, pos + dir * 3.6
		local rearY = groundAt(rear.X, rear.Z, groundY)
		local frontY = groundAt(front.X, front.Z, groundY)
		groundY = (rearY + frontY) / 2
		local rearP, frontP = Vector3.new(rear.X, rearY, rear.Z), Vector3.new(front.X, frontY, front.Z)
		local centre = (rearP + frontP) / 2
		model:PivotTo(CFrame.lookAt(centre, centre + (frontP - rearP)) * CFrame.new(0, BED_Y, 0))
		animateWagon(bed, moving, rolled)
	end
	local function drive(a: Vector3, b: Vector3)
		if broken or not model.Parent then
			return
		end
		local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
		local dir = flat.Unit
		local length = flat.Magnitude
		local start = Vector3.new(a.X, 0, a.Z)
		place(start, dir)
		local travelled = 0
		while travelled < length and model.Parent and not broken do
			local dt = task.wait(0.05)
			if broken or not model.Parent then
				break -- broke down mid-stride: stay where it slumped
			end
			local step = math.min(length - travelled, W.Speed * dt)
			travelled += step
			rolled += step
			place(start + dir * travelled, dir)
		end
	end

	task.spawn(function()
		drive(from, to)
		if broken or not model.Parent then
			return -- a broken wagon sits where it is until it despawns
		end
		arrivedEvent:Fire(model, stockLeft())
		-- selling in town
		local text = labelText.Text
		labelText.Text = text .. " (selling)"
		task.wait(W.PauseSeconds)
		if broken or not model.Parent then
			return
		end
		labelText.Text = text
		-- turn around and head back out the way it came
		drive(to, from)
		if not broken and model.Parent then
			model:Destroy()
		end
	end)
	return model
end

function WagonService.Init()
	folder = Instance.new("Folder")
	folder.Name = "SupplyWagons"
	folder.Parent = Workspace

	-- each route sends its own wagons, the second one a little later so they don't arrive together
	for i, route in W.Routes do
		task.spawn(function()
			task.wait(5 + (i - 1) * W.SpawnEverySeconds / #W.Routes)
			while true do
				if (activeOnRoute[route.Name] or 0) < W.MaxAtOnce then
					launch(route)
				end
				task.wait(W.SpawnEverySeconds)
			end
		end)
	end
end

-- Finds a route by name ("east", "west"), case-insensitive.
function WagonService.FindRoute(name: string?): Route?
	for _, route in W.Routes do
		if name and string.lower(route.Name) == string.lower(name) then
			return route
		end
	end
	return nil
end

-- Admin console: sends a supply wagon out right now, on the named route
-- (or a random one). Returns the wagon.
function WagonService.LaunchNow(routeName: string?): (Model, string)
	local route = WagonService.FindRoute(routeName) or W.Routes[rng:NextInteger(1, #W.Routes)]
	return launch(route), route.Name
end

-- Admin console: kills the guard on the nearest wagon to `position`, breaking it down.
function WagonService.BreakNearest(position: Vector3): Model?
	local best, bestDistance = nil, math.huge
	for _, wagon in WagonService.GetActive() do
		if not wagon:GetAttribute("Broken") then
			local d = (wagon:GetPivot().Position - position).Magnitude
			if d < bestDistance then
				best, bestDistance = wagon, d
			end
		end
	end
	if best then
		local guard = best:FindFirstChild("Wagon Guard")
		local humanoid = guard and guard:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.Health = 0
		end
	end
	return best
end

-- For bounty jobs: wagons on the road right now.
function WagonService.GetActive(): { Model }
	return folder:GetChildren() :: { any }
end

return WagonService
