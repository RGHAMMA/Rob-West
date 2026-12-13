--[[
	TrainService: the Nitro Express (design doc section 9).

	  - Every hour (every 3 minutes in Studio) a warning goes out to the whole
	    server, then the train comes in through the pass in the northern mountains.
	  - It runs down the west side of the river, crosses it, swings east past the
	    station by town and leaves through the desert. The route is
	    Landscape.Railway in Shared/Landscape.
	  - Guards ride on the flatcars and shoot anyone close by.
	  - Once every guard is down, hold the prompt on the cargo car's safe to
	    crack it. Each crack gives one vial of nitroglycerin. Only a few per train.
	  - Board it on foot if you're fast, or ride alongside on a horse and jump on.

	The railway is created when the game starts (not saved into your map), so
	it never overwrites your Studio edits. The train passes through scenery
	instead of crashing into it; delete trees on the track if they look odd.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local NitroService = require(script.Parent.NitroService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local T = Config.Train

local TrainService = {}

-- Fired as (robber: Player) whenever someone cracks the safe. Robbing the
-- train makes you wanted (Main hooks this up to LawService).
local robbedEvent = Instance.new("BindableEvent")
TrainService.Robbed = robbedEvent.Event

local FLOOR_Y = 3.5 -- flatcar floor height
local CAR_LENGTH = 16
local CAR_GAP = 3
local isStudio = RunService:IsStudio()

local railFolder: Folder
local train: { Cars: { { Root: BasePart, Align: AlignPosition, Orient: AlignOrientation, Index: number } }, Model: Folder, Guards: { Model }, VialsLeft: number }? = nil

---------------------------------------------------------------------------
-- Track
---------------------------------------------------------------------------

-- CFrame on the track `distance` studs along it, facing the direction of travel.
-- Looks from a little behind to a little ahead so cars turn smoothly on curves.
-- y is measured from the top of the gravel track bed (MapBuilder builds the bed).
local function trackCFrame(distance: number, y: number): CFrame
	local pos = Landscape.RailwayAt(distance)
	local behind = Landscape.RailwayAt(distance - 5)
	local ahead = Landscape.RailwayAt(distance + 5)
	local lift = Vector3.new(0, y + Config.Train.TrackBedHeight, 0)
	return CFrame.lookAt(pos + lift, pos + lift + (ahead - behind))
end

local function buildTrack()
	local steel = Color3.fromRGB(90, 90, 95)
	local wood = Color3.fromRGB(90, 65, 40)
	local points = Landscape.Railway
	local half = Config.Map.GroundSize / 2 + 40
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		if math.max(math.abs(a.X), math.abs(a.Z)) < half or math.max(math.abs(b.X), math.abs(b.Z)) < half then
			local dir = (b - a).Unit
			local side = Vector3.new(-dir.Z, 0, dir.X)
			for _, offset in { -2.5, 2.5 } do
				local p1 = a + side * offset + Vector3.new(0, Config.Train.TrackBedHeight + 0.45, 0)
				local p2 = b + side * offset + Vector3.new(0, Config.Train.TrackBedHeight + 0.45, 0)
				Parts.Block({
					Name = "Rail",
					Size = Vector3.new(0.4, 0.4, (p2 - p1).Magnitude + 0.6),
					CFrame = CFrame.lookAt((p1 + p2) / 2, p2),
					Color = steel,
					Material = Enum.Material.Metal,
					CanCollide = false,
					Parent = railFolder,
				})
			end
		end
	end
	for d = 0, Landscape.RailwayLength, 16 do
		local cf = trackCFrame(d, 0.25)
		if math.max(math.abs(cf.Position.X), math.abs(cf.Position.Z)) < half then
			Parts.Block({
				Name = "Tie",
				Size = Vector3.new(7, 0.3, 1.2),
				CFrame = cf,
				Color = wood,
				Material = Enum.Material.Wood,
				CanCollide = false,
				Parent = railFolder,
			})
		end
	end

	-- Station platform beside the track, closest to town
	local stationCf = trackCFrame(Landscape.StationDistance, 1)
	local toTown = -stationCf.Position * Vector3.new(1, 0, 1)
	local sideSign = if stationCf.RightVector:Dot(toTown) > 0 then 1 else -1
	local platform = Parts.Block({
		Name = "StationPlatform",
		Size = Vector3.new(8, 2 + Config.Train.TrackBedHeight, 40), -- reaches down to the ground beside the embankment
		CFrame = stationCf * CFrame.new(sideSign * 9, -Config.Train.TrackBedHeight / 2, 0),
		Color = Color3.fromRGB(140, 100, 65),
		Material = Enum.Material.WoodPlanks,
		Parent = railFolder,
	})
	local sign = Parts.Post(platform.Position + stationCf.RightVector * sideSign * 5 + Vector3.new(0, -1, 0), 0.4, 10, {
		Name = "StationSign",
		Color = wood,
		Parent = railFolder,
	})
	Parts.Label(sign, "Nitro Express Station", Color3.fromRGB(255, 220, 150), 200, 6)
end

---------------------------------------------------------------------------
-- Train
---------------------------------------------------------------------------

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

local function trainPart(root: BasePart?, props): BasePart
	props.Anchored = false
	local part = Parts.Block(props)
	part.Anchored = false
	part.CollisionGroup = "Train"
	if root then
		part.Massless = true
		weld(root, part)
	end
	return part
end

local function buildGuard(car: BasePart, model: Instance, offset: CFrame): Model
	local guard = Instance.new("Model")
	guard.Name = "Train Guard"
	local cf = car.CFrame * offset
	local root = trainPart(car, {
		Name = "HumanoidRootPart",
		Size = Vector3.new(2, 2, 1),
		CFrame = cf * CFrame.new(0, 3, 0),
		Transparency = 1,
		CanCollide = false,
		Parent = guard,
	})
	trainPart(car, {
		Name = "Torso",
		Size = Vector3.new(2, 3, 1),
		CFrame = cf * CFrame.new(0, 2.5, 0),
		Color = Color3.fromRGB(40, 50, 90),
		Parent = guard,
	})
	local head = trainPart(car, {
		Name = "Head",
		Size = Vector3.new(1.2, 1.2, 1.2),
		CFrame = cf * CFrame.new(0, 4.6, 0),
		Color = Color3.fromRGB(230, 190, 150),
		Parent = guard,
	})
	trainPart(car, {
		Name = "Hat",
		Size = Vector3.new(2, 0.4, 2),
		CFrame = cf * CFrame.new(0, 5.3, 0),
		Color = Color3.fromRGB(50, 40, 30),
		Parent = guard,
	})
	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = T.GuardHealth
	humanoid.Health = T.GuardHealth
	humanoid.BreakJointsOnDeath = false
	humanoid.PlatformStand = true
	humanoid.DisplayName = "Train Guard"
	humanoid.Parent = guard
	guard.PrimaryPart = root
	guard.Parent = model
	humanoid.Died:Connect(function()
		task.delay(0.6, function()
			guard:Destroy()
		end)
	end)
	return guard
end

local function buildCar(kind: string, cf: CFrame, model: Folder, guards: { Model }): BasePart
	local car = trainPart(nil, {
		Name = kind,
		Size = Vector3.new(7, 1, CAR_LENGTH),
		CFrame = cf * CFrame.new(0, FLOOR_Y - 0.5, 0),
		Color = Color3.fromRGB(70, 50, 35),
		Material = Enum.Material.WoodPlanks,
		Parent = model,
	})
	-- wheels (visual)
	for _, z in { -5.5, 5.5 } do
		for _, x in { -3, 3 } do
			trainPart(car, {
				Name = "Wheel",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.5, 2.6, 2.6),
				CFrame = car.CFrame * CFrame.new(x, -1.4, z),
				Color = Color3.fromRGB(35, 35, 38),
				Material = Enum.Material.Metal,
				CanCollide = false,
				Parent = model,
			})
		end
	end

	if kind == "Engine" then
		trainPart(car, {
			Name = "Boiler",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(10, 5, 5),
			CFrame = car.CFrame * CFrame.new(0, 3, -2) * CFrame.Angles(0, math.rad(90), 0),
			Color = Color3.fromRGB(30, 30, 32),
			Material = Enum.Material.Metal,
			Parent = model,
		})
		trainPart(car, {
			Name = "Cab",
			Size = Vector3.new(7, 7, 5),
			CFrame = car.CFrame * CFrame.new(0, 4, 5),
			Color = Color3.fromRGB(150, 30, 30),
			Material = Enum.Material.Metal,
			Parent = model,
		})
		local stack = trainPart(car, {
			Name = "Smokestack",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(4, 1.6, 1.6),
			CFrame = car.CFrame * CFrame.new(0, 7, -5.5) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(30, 30, 32),
			Parent = model,
		})
		local smoke = Instance.new("Smoke")
		smoke.Color = Color3.fromRGB(80, 80, 80)
		smoke.RiseVelocity = 8
		smoke.Size = 4
		smoke.Parent = stack
		local label = Parts.Label(stack, "NITRO EXPRESS", Color3.fromRGB(255, 200, 80), 400, 4)
		label.AlwaysOnTop = true
	elseif kind == "Flatcar" then
		for _, x in { -3.3, 3.3 } do
			trainPart(car, {
				Name = "Rail",
				Size = Vector3.new(0.4, 1.5, CAR_LENGTH),
				CFrame = car.CFrame * CFrame.new(x, 1.25, 0),
				Color = Color3.fromRGB(100, 70, 45),
				Material = Enum.Material.Wood,
				Parent = model,
			})
		end
		for i = 1, T.GuardsPerCar do
			local z = if i == 1 then -4 else 4
			table.insert(guards, buildGuard(car, model, CFrame.new(0, 0.5, z)))
		end
	elseif kind == "Cargo" then
		-- open-sided cargo car with the safe in the middle
		trainPart(car, {
			Name = "Roof",
			Size = Vector3.new(7, 0.5, CAR_LENGTH),
			CFrame = car.CFrame * CFrame.new(0, 8, 0),
			Color = Color3.fromRGB(120, 40, 35),
			Parent = model,
		})
		for _, z in { -7.5, 7.5 } do
			trainPart(car, {
				Name = "EndWall",
				Size = Vector3.new(7, 7.5, 0.5),
				CFrame = car.CFrame * CFrame.new(0, 4.25, z),
				Color = Color3.fromRGB(120, 40, 35),
				Parent = model,
			})
		end
		local safe = trainPart(car, {
			Name = "Safe",
			Size = Vector3.new(3, 3.5, 3),
			CFrame = car.CFrame * CFrame.new(0, 2.25, 0),
			Color = Color3.fromRGB(45, 45, 50),
			Material = Enum.Material.Metal,
			Parent = model,
		})
		Parts.Label(safe, "Nitroglycerin", Color3.fromRGB(255, 120, 100), 60, 3)
		local crack = FilteredPrompt.Make(safe, "CrackPrompt", "Crack the safe", "Anyone", T.CrackHoldSeconds)
		crack.ObjectText = "Take out the guards first"
		crack.MaxActivationDistance = 8
		crack.Triggered:Connect(function(player)
			TrainService.OnCrack(player, crack)
		end)
	end
	return car
end

local function attachMover(car: BasePart): (AlignPosition, AlignOrientation)
	local attachment = Instance.new("Attachment")
	attachment.Parent = car
	local align = Instance.new("AlignPosition")
	align.Mode = Enum.PositionAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.RigidityEnabled = true
	align.Position = car.Position
	align.Parent = car
	local orient = Instance.new("AlignOrientation")
	orient.Mode = Enum.OrientationAlignmentMode.OneAttachment
	orient.Attachment0 = attachment
	orient.RigidityEnabled = true
	orient.CFrame = car.CFrame.Rotation
	orient.Parent = car
	return align, orient
end

local function guardsAlive(): number
	if not train then
		return 0
	end
	local n = 0
	for _, guard in train.Guards do
		local humanoid = guard:FindFirstChildOfClass("Humanoid")
		if guard.Parent and humanoid and humanoid.Health > 0 then
			n += 1
		end
	end
	return n
end

function TrainService.OnCrack(player: Player, prompt: ProximityPrompt)
	if not train or not player:GetAttribute("Faction") then
		return
	end
	local alive = guardsAlive()
	if alive > 0 then
		Notify.Send(player, `{alive} guard{if alive == 1 then " is" else "s are"} still on the train!`, "error")
		return
	end
	if train.VialsLeft <= 0 then
		Notify.Send(player, "The safe is empty.", "error")
		return
	end
	train.VialsLeft -= 1
	NitroService.Add(player, 1)
	Notify.Send(player, "You grabbed a vial of nitroglycerin! Don't get shot, and don't fall hard.", "gain")
	robbedEvent:Fire(player)
	prompt.ObjectText = `{train.VialsLeft} vial{if train.VialsLeft == 1 then "" else "s"} left`
	if train.VialsLeft <= 0 then
		prompt:SetAttribute("Active", false)
	end
end

local function guardsShoot()
	if not train then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { train.Model }
	for _, guard in train.Guards do
		local humanoid = guard:FindFirstChildOfClass("Humanoid")
		local head = guard:FindFirstChild("Head") :: BasePart?
		if guard.Parent and humanoid and humanoid.Health > 0 and head then
			-- nearest player in range
			local best: Player? = nil
			local bestDistance = T.GuardRange
			for _, player in Players:GetPlayers() do
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
				local victimHumanoid = character and character:FindFirstChildOfClass("Humanoid")
				if root and victimHumanoid and victimHumanoid.Health > 0 and player:GetAttribute("Faction") then
					local d = (root.Position - head.Position).Magnitude
					if d < bestDistance then
						best, bestDistance = player, d
					end
				end
			end
			if best and best.Character then
				local root = best.Character:FindFirstChild("HumanoidRootPart") :: BasePart
				local result = Workspace:Raycast(head.Position, (root.Position - head.Position).Unit * T.GuardRange, params)
				local hitPos = if result then result.Position else root.Position
				Remotes.Effect:FireAllClients("Tracer", "SixShooter", head.Position, hitPos)
				if result and result.Instance:IsDescendantOf(best.Character) then
					local victimHumanoid = best.Character:FindFirstChildOfClass("Humanoid")
					if NitroService.Get(best) > 0 then
						NitroService.Detonate(best, nil)
					elseif victimHumanoid then
						victimHumanoid:TakeDamage(T.GuardDamage)
					end
				end
			end
		end
	end
end

local function setStatus(status: string, nextAt: number?)
	Workspace:SetAttribute("TrainStatus", status)
	Workspace:SetAttribute("TrainNextAt", nextAt)
end

local function notifyAll(text: string)
	for _, player in Players:GetPlayers() do
		Notify.Send(player, text, "event")
	end
end

local function runTrain()
	local model = Instance.new("Folder")
	model.Name = "NitroExpress"
	local guards = {}
	local spacing = CAR_LENGTH + CAR_GAP
	local order = { "Engine", "Flatcar", "Flatcar", "Cargo" }
	local cars = {}
	for i, kind in order do
		local car = buildCar(kind, trackCFrame(-(i - 1) * spacing, 0), model, guards)
		table.insert(cars, { Root = car, Index = i })
	end
	model.Parent = Workspace
	for _, car in cars do
		car.Root:SetNetworkOwner(nil) -- the server drives the train
		car.Align, car.Orient = attachMover(car.Root)
	end
	train = { Cars = cars, Model = model, Guards = guards, VialsLeft = T.VialsPerTrain }
	setStatus("Running", nil)
	notifyAll("The Nitro Express is coming through the mountain pass!")

	local travelled = 0
	local total = Landscape.RailwayLength + #cars * spacing -- until the last car is off the map
	local fireTimer = 0
	local connection
	connection = RunService.Heartbeat:Connect(function(dt)
		travelled += T.Speed * dt
		for _, car in cars do
			local cf = trackCFrame(travelled - (car.Index - 1) * spacing, FLOOR_Y - 0.5)
			car.Align.Position = cf.Position
			car.Orient.CFrame = cf.Rotation
		end
		fireTimer += dt
		if fireTimer >= T.GuardFireSeconds then
			fireTimer = 0
			guardsShoot()
		end
	end)

	while travelled < total do
		task.wait(0.5)
	end
	connection:Disconnect()
	model:Destroy()
	train = nil
	notifyAll("The Nitro Express has left the territory.")
end

---------------------------------------------------------------------------

function TrainService.Init()
	pcall(function()
		PhysicsService:RegisterCollisionGroup("Train")
		PhysicsService:RegisterCollisionGroup("Characters")
	end)
	-- The train passes through scenery but players can stand on it
	PhysicsService:CollisionGroupSetCollidable("Train", "Default", false)
	PhysicsService:CollisionGroupSetCollidable("Train", "Characters", true)

	railFolder = Instance.new("Folder")
	railFolder.Name = "Railroad"
	railFolder.Parent = Workspace
	buildTrack()

	local interval = if isStudio then T.StudioIntervalSeconds else T.IntervalSeconds
	local warning = if isStudio then T.StudioWarningSeconds else T.WarningSeconds
	local firstWait = if isStudio then T.StudioFirstRunSeconds else T.IntervalSeconds

	task.spawn(function()
		local waitFor = firstWait
		while true do
			local departAt = Workspace:GetServerTimeNow() + waitFor
			setStatus("Waiting", departAt)
			task.wait(math.max(0, waitFor - warning))
			local when = if warning >= 60 then tostring(math.floor(warning / 60)) .. " minutes" else tostring(warning) .. " seconds"
			notifyAll(`The Nitro Express comes through the mountain pass in {when}!`)
			task.wait(math.min(warning, waitFor))
			while train do -- the admin console started one early: let it finish
				task.wait(1)
			end
			runTrain()
			waitFor = interval
		end
	end)
end

-- Admin console: sends a train out right now (the normal schedule carries on).
function TrainService.StartNow(): (boolean, string)
	if train then
		return false, "The Nitro Express is already running."
	end
	local status, nextAt = Workspace:GetAttribute("TrainStatus"), Workspace:GetAttribute("TrainNextAt")
	task.spawn(function()
		runTrain()
		if status == "Waiting" and typeof(nextAt) == "number" and nextAt > Workspace:GetServerTimeNow() then
			setStatus("Waiting", nextAt)
		end
	end)
	return true, "The Nitro Express is coming through the mountain pass now."
end

-- For bots: is the train running, where are its cars, and which guards are alive.
function TrainService.GetHeistInfo(): (boolean, { Vector3 }, { Model })
	if not train then
		return false, {}, {}
	end
	local positions = {}
	for _, car in train.Cars do
		table.insert(positions, car.Root.Position)
	end
	local alive = {}
	for _, guard in train.Guards do
		local humanoid = guard:FindFirstChildOfClass("Humanoid")
		if guard.Parent and humanoid and humanoid.Health > 0 then
			table.insert(alive, guard)
		end
	end
	return true, positions, alive
end

-- Puts a player's character in the collision group that can stand on the train.
function TrainService.SetupCharacter(character: Model)
	local function setGroup(part: Instance)
		if part:IsA("BasePart") then
			part.CollisionGroup = "Characters"
		end
	end
	for _, part in character:GetDescendants() do
		setGroup(part)
	end
	character.DescendantAdded:Connect(setGroup)
end

return TrainService
