--[[
	TrainService: the Nitro Express (design doc section 9).

	  - Every hour (every 3 minutes in Studio) a warning goes out to the whole
	    server, then the train comes in through the pass in the northern mountains.
	  - It runs down the west side of the river, crosses it, swings east past the
	    station by town and leaves through the desert. The route is
	    Landscape.Railway in Shared/Landscape.
	  - Seven cars: engine, tender, flatcar, the armoured nitro car in the
	    middle, flatcar, boxcar and caboose. Four guards are spread along it
	    (tender, both flatcars, caboose) and shoot anyone close by.
	  - Once every guard is down, hold the prompt on the nitro car's safe to
	    crack it. Each crack gives one vial of nitroglycerin. Only a few per train.
	  - Board it on foot if you're fast, or ride alongside on a horse and jump on.
	    The engine and the caboose have ladders on both sides: press the prompt
	    ("Climb aboard") while running or riding alongside to climb up.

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
local CAR_LENGTH = 18
local CAR_GAP = 3
local IRON = Color3.fromRGB(40, 40, 43)
local BRASS = Color3.fromRGB(196, 160, 72)

-- The train, front to back. The nitro car is in the middle; the 4 guards are
-- spread along it (Guard = where he stands, relative to the car; y is the
-- surface under his feet). Ladders on the engine and the caboose.
local CARS = {
	{ Kind = "Engine" },
	{ Kind = "Tender", Guard = CFrame.new(0, 3.9, 4.5) },
	{ Kind = "Flatcar", Guard = CFrame.new(0, 0.5, -1), CargoZ = 5 },
	{ Kind = "Nitro" },
	{ Kind = "Flatcar", Guard = CFrame.new(0, 0.5, 1), CargoZ = -5 },
	{ Kind = "Boxcar" },
	{ Kind = "Caboose", Guard = CFrame.new(-1.5, 0.5, 7.4) },
}
local isStudio = RunService:IsStudio()

local railFolder: Folder
local ladders: { { Part: BasePart, Side: number } } = {}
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

-- Adds a detail part to a car (welded, no collision unless solid).
local function add(car: BasePart, model: Instance, name: string, size: Vector3, localCf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?, solid: boolean?): BasePart
	return trainPart(car, {
		Name = name,
		Size = size,
		CFrame = car.CFrame * localCf,
		Color = color,
		Material = material or Enum.Material.SmoothPlastic,
		Shape = shape or Enum.PartType.Block,
		CanCollide = solid == true,
		Parent = model,
	})
end

local function wedge(car: BasePart, model: Instance, name: string, size: Vector3, localCf: CFrame, color: Color3): BasePart
	local part = Parts.Make("WedgePart", {
		Name = name,
		Size = size,
		CFrame = car.CFrame * localCf,
		Color = color,
		Material = Enum.Material.Metal,
		CanCollide = false,
		Anchored = false,
		Parent = model,
	})
	part.Anchored = false
	part.Massless = true
	part.CollisionGroup = "Train"
	weld(car, part)
	return part
end

-- Painted lettering on a car side (a thin plate with a SurfaceGui facing out).
local function sign(car: BasePart, model: Instance, text: string, size: Vector2, localCf: CFrame, plate: Color3?, ink: Color3?)
	local part = add(car, model, "Sign", Vector3.new(size.X, size.Y, 0.05), localCf, plate or Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
	if not plate then
		part.Transparency = 1
	end
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 1
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.Fondamento
	label.TextColor3 = ink or Color3.fromRGB(235, 200, 110)
	label.Parent = gui
	gui.Parent = part
end

-- Lettering on both sides of a car. Signs face outward (their front is -Z).
local function sideSigns(car: BasePart, model: Instance, text: string, size: Vector2, x: number, y: number, z: number, plate: Color3?, ink: Color3?)
	sign(car, model, text, size, CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(-90), 0), plate, ink)
	sign(car, model, text, size, CFrame.new(-x, y, -z) * CFrame.Angles(0, math.rad(90), 0), plate, ink)
end

local function buildGuard(car: BasePart, model: Instance, offset: CFrame): Model
	-- offset: where the guard stands, relative to the car (y = the surface under his feet)
	local guard = Instance.new("Model")
	guard.Name = "Train Guard"
	local cf = car.CFrame * offset
	local coat = Color3.fromRGB(40, 50, 90)
	local root = trainPart(car, {
		Name = "HumanoidRootPart",
		Size = Vector3.new(2, 2, 1),
		CFrame = cf * CFrame.new(0, 3, 0),
		Transparency = 1,
		CanCollide = false,
		Parent = guard,
	})
	trainPart(car, { Name = "Torso", Size = Vector3.new(2, 2.4, 1), CFrame = cf * CFrame.new(0, 3.2, 0), Color = coat, Parent = guard })
	for _, x in { -0.5, 0.5 } do
		trainPart(car, { Name = "Leg", Size = Vector3.new(0.9, 2, 1), CFrame = cf * CFrame.new(x, 1, 0), Color = Color3.fromRGB(55, 45, 35), CanCollide = false, Parent = guard })
	end
	for _, x in { -1.45, 1.45 } do
		trainPart(car, { Name = "Arm", Size = Vector3.new(0.9, 2.2, 0.9), CFrame = cf * CFrame.new(x, 3.2, 0), Color = coat, CanCollide = false, Parent = guard })
	end
	trainPart(car, { Name = "Badge", Size = Vector3.new(0.4, 0.4, 0.1), CFrame = cf * CFrame.new(0.5, 3.8, -0.52), Color = Color3.fromRGB(220, 190, 80), Material = Enum.Material.Metal, CanCollide = false, Parent = guard })
	trainPart(car, { Name = "Rifle", Size = Vector3.new(0.25, 0.3, 3.4), CFrame = cf * CFrame.new(1.45, 3.6, -1.2) * CFrame.Angles(math.rad(10), 0, 0), Color = Color3.fromRGB(60, 45, 30), Material = Enum.Material.Wood, CanCollide = false, Parent = guard })
	trainPart(car, {
		Name = "Head",
		Size = Vector3.new(1.2, 1.2, 1.2),
		CFrame = cf * CFrame.new(0, 5, 0),
		Color = Color3.fromRGB(230, 190, 150),
		Parent = guard,
	})
	trainPart(car, { Name = "Hat", Size = Vector3.new(2.2, 0.2, 2.2), CFrame = cf * CFrame.new(0, 5.6, 0), Color = Color3.fromRGB(50, 40, 30), CanCollide = false, Parent = guard })
	trainPart(car, { Name = "HatCrown", Size = Vector3.new(1.25, 0.7, 1.25), CFrame = cf * CFrame.new(0, 5.95, 0), Color = Color3.fromRGB(50, 40, 30), CanCollide = false, Parent = guard })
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

-- Spoked wheels on two trucks (bogies) under a car.
local function addTrucks(car: BasePart, model: Instance)
	for _, z in { -CAR_LENGTH / 2 + 3.2, CAR_LENGTH / 2 - 3.2 } do
		for _, x in { -1, 1 } do
			add(car, model, "TruckFrame", Vector3.new(0.4, 0.8, 5.4), CFrame.new(x * 3.35, -1.3, z), IRON, Enum.Material.Metal)
			for _, dz in { -1.5, 1.5 } do
				add(car, model, "Wheel", Vector3.new(0.4, 2.6, 2.6), CFrame.new(x * 3, -1.4, z + dz), IRON, Enum.Material.Metal, Enum.PartType.Cylinder)
				add(car, model, "Hub", Vector3.new(0.5, 0.7, 0.7), CFrame.new(x * 3.1, -1.4, z + dz), BRASS, Enum.Material.Metal, Enum.PartType.Cylinder)
			end
		end
		add(car, model, "Bolster", Vector3.new(6.4, 0.6, 1), CFrame.new(0, -0.8, z), IRON, Enum.Material.Metal)
	end
	add(car, model, "Underframe", Vector3.new(5, 0.5, CAR_LENGTH - 1), CFrame.new(0, -0.75, 0), IRON, Enum.Material.Metal)
	for _, z in { -CAR_LENGTH / 2 - 0.5, CAR_LENGTH / 2 + 0.5 } do
		add(car, model, "Coupler", Vector3.new(0.6, 0.6, 1.4), CFrame.new(0, -0.3, z), IRON, Enum.Material.Metal)
	end
end

-- An iron ladder on the side of a car, with a prompt that climbs you aboard
-- (on foot running alongside, or straight off your horse).
-- side: 1 = right side, -1 = left side. dest: where you end up, relative to the car.
local function addLadder(car: BasePart, model: Instance, side: number, z: number, top: number, dest: CFrame)
	local x = side * 3.75
	local bottom = -2.2
	local height = top - bottom
	for _, dz in { -0.6, 0.6 } do
		add(car, model, "LadderRail", Vector3.new(0.2, height, 0.2), CFrame.new(x, bottom + height / 2, z + dz), IRON, Enum.Material.Metal)
	end
	for y = bottom + 0.4, top - 0.2, 0.8 do
		add(car, model, "LadderRung", Vector3.new(0.15, 0.15, 1.3), CFrame.new(x, y, z), IRON, Enum.Material.Metal)
	end
	local grab = add(car, model, "Ladder", Vector3.new(1, height, 1.6), CFrame.new(x, bottom + height / 2, z), IRON)
	grab.Transparency = 1
	local prompt = FilteredPrompt.Make(grab, "ClimbPrompt", "Climb aboard", "Anyone", 0)
	prompt.ObjectText = "Ladder"
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Triggered:Connect(function(player)
		TrainService.Board(player, car, grab, dest)
	end)
	table.insert(ladders, { Part = grab, Side = side })
end

local function buildEngine(car: BasePart, model: Instance)
	local black = Color3.fromRGB(28, 28, 30)
	local red = Color3.fromRGB(150, 30, 30)
	-- boiler with brass bands, smokebox, headlamp, stack and domes
	add(car, model, "Boiler", Vector3.new(11, 4.6, 4.6), CFrame.new(0, 3.3, -2.6) * CFrame.Angles(0, math.rad(90), 0), black, Enum.Material.Metal, Enum.PartType.Cylinder, true)
	for _, z in { -6.6, -3.6, -0.6, 2.4 } do
		add(car, model, "BoilerBand", Vector3.new(0.3, 4.8, 4.8), CFrame.new(0, 3.3, z) * CFrame.Angles(0, math.rad(90), 0), BRASS, Enum.Material.Metal, Enum.PartType.Cylinder)
	end
	add(car, model, "Smokebox", Vector3.new(1.8, 4.75, 4.75), CFrame.new(0, 3.3, -8.4) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(45, 45, 48), Enum.Material.Metal, Enum.PartType.Cylinder)
	add(car, model, "SmokeboxDoor", Vector3.new(0.25, 3.6, 3.6), CFrame.new(0, 3.3, -9.35) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(60, 60, 64), Enum.Material.Metal, Enum.PartType.Cylinder)
	add(car, model, "Headlamp", Vector3.new(1.5, 1.5, 1.6), CFrame.new(0, 6.3, -8.2), black, Enum.Material.Metal)
	local lens = add(car, model, "HeadlampLens", Vector3.new(1.1, 1.1, 0.1), CFrame.new(0, 6.3, -9.03), Color3.fromRGB(255, 230, 150), Enum.Material.Neon)
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Front
	light.Range = 60
	light.Brightness = 3
	light.Angle = 50
	light.Color = Color3.fromRGB(255, 230, 170)
	light.Parent = lens
	add(car, model, "Smokestack", Vector3.new(2.6, 1.2, 1.2), CFrame.new(0, 6.6, -7) * CFrame.Angles(0, 0, math.rad(90)), black, Enum.Material.Metal, Enum.PartType.Cylinder)
	local stack = add(car, model, "StackTop", Vector3.new(1.4, 2.4, 2.4), CFrame.new(0, 8.4, -7) * CFrame.Angles(0, 0, math.rad(90)), black, Enum.Material.Metal, Enum.PartType.Cylinder)
	add(car, model, "StackRim", Vector3.new(0.25, 2.6, 2.6), CFrame.new(0, 9.1, -7) * CFrame.Angles(0, 0, math.rad(90)), BRASS, Enum.Material.Metal, Enum.PartType.Cylinder)
	for _, spec in { { Z = -3.4, Color = BRASS }, { Z = -0.4, Color = red } } do
		add(car, model, "Dome", Vector3.new(1.2, 1.5, 1.5), CFrame.new(0, 6, spec.Z) * CFrame.Angles(0, 0, math.rad(90)), spec.Color, Enum.Material.Metal, Enum.PartType.Cylinder)
		add(car, model, "DomeCap", Vector3.new(1.5, 1.5, 1.5), CFrame.new(0, 6.6, spec.Z), spec.Color, Enum.Material.Metal, Enum.PartType.Ball)
	end
	add(car, model, "Bell", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 6.1, 1.4), BRASS, Enum.Material.Metal, Enum.PartType.Ball)
	-- running boards along the boiler, and the cowcatcher up front
	for _, x in { -3.1, 3.1 } do
		add(car, model, "RunningBoard", Vector3.new(0.9, 0.2, 11), CFrame.new(x, 1.6, -2.6), black, Enum.Material.Metal, nil, true)
		add(car, model, "Handrail", Vector3.new(0.12, 0.12, 10), CFrame.new(x * 0.82, 5, -2.6), BRASS, Enum.Material.Metal)
	end
	wedge(car, model, "Cowcatcher", Vector3.new(6, 2.2, 2.6), CFrame.new(0, -1.3, -10.3), red)
	add(car, model, "Buffer", Vector3.new(6.6, 0.8, 0.6), CFrame.new(0, 0.1, -9.25), red, Enum.Material.Metal)
	-- big red driving wheels with side rods
	for _, x in { -1, 1 } do
		for _, z in { -5.4, -2.2, 1 } do
			add(car, model, "DriveWheel", Vector3.new(0.4, 4.2, 4.2), CFrame.new(x * 3.05, -0.6, z), IRON, Enum.Material.Metal, Enum.PartType.Cylinder)
			add(car, model, "DriveWheelCentre", Vector3.new(0.45, 3.4, 3.4), CFrame.new(x * 3.07, -0.6, z), red, Enum.Material.Metal, Enum.PartType.Cylinder)
			add(car, model, "Hub", Vector3.new(0.55, 0.8, 0.8), CFrame.new(x * 3.1, -0.6, z), BRASS, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		add(car, model, "SideRod", Vector3.new(0.25, 0.35, 7.4), CFrame.new(x * 3.35, -0.6, -2.2), Color3.fromRGB(170, 170, 175), Enum.Material.Metal)
		add(car, model, "Cylinder", Vector3.new(1.8, 1.4, 1.4), CFrame.new(x * 2.9, 0.4, -7.6) * CFrame.Angles(0, math.rad(90), 0), black, Enum.Material.Metal, Enum.PartType.Cylinder)
	end
	-- the cab: open sides above the waist (windows), roof, and side ladders
	add(car, model, "CabFront", Vector3.new(7, 6.6, 0.3), CFrame.new(0, 3.8, 3.4), red, Enum.Material.Metal, nil, true)
	for _, x in { -3.35, 3.35 } do
		add(car, model, "CabSide", Vector3.new(0.3, 2.4, 5.4), CFrame.new(x, 1.7, 6.2), red, Enum.Material.Metal, nil, true)
		add(car, model, "CabWindow", Vector3.new(0.3, 1.4, 5.4), CFrame.new(x, 6.4, 6.2), red, Enum.Material.Metal, nil, true)
		for _, z in { 3.55, 8.8 } do
			add(car, model, "CabPost", Vector3.new(0.4, 6.6, 0.4), CFrame.new(x, 3.8, z), red, Enum.Material.Metal, nil, true)
		end
	end
	add(car, model, "CabRoof", Vector3.new(8, 0.4, 6.6), CFrame.new(0, 7.3, 6.2), black, Enum.Material.Metal, nil, true)
	add(car, model, "Firebox", Vector3.new(3, 2.4, 1), CFrame.new(0, 1.7, 3.9), Color3.fromRGB(45, 45, 48), Enum.Material.Metal)
	add(car, model, "FireGlow", Vector3.new(1.4, 0.8, 0.1), CFrame.new(0, 1.7, 4.42), Color3.fromRGB(255, 120, 40), Enum.Material.Neon)
	sideSigns(car, model, "NITRO EXPRESS\nNo. 9", Vector2.new(3, 1.3), 3.52, 1.8, 5.3, nil, Color3.fromRGB(235, 200, 110))
	-- smoke and the name above
	local smoke = Instance.new("Smoke")
	smoke.Color = Color3.fromRGB(80, 80, 80)
	smoke.RiseVelocity = 8
	smoke.Size = 4
	smoke.Parent = stack
	local label = Parts.Label(stack, "NITRO EXPRESS", Color3.fromRGB(255, 200, 80), 400, 4)
	label.AlwaysOnTop = true
	-- ladders up into the cab on both sides
	for _, side in { -1, 1 } do
		addLadder(car, model, side, 7.6, 0.6, CFrame.new(0, 3.5, 6.4))
	end
end

local function buildTender(car: BasePart, model: Instance)
	local black = Color3.fromRGB(32, 34, 32)
	add(car, model, "WaterTank", Vector3.new(6.6, 3.2, 11), CFrame.new(0, 2.1, 2.8), black, Enum.Material.Metal, nil, true)
	add(car, model, "TankTrim", Vector3.new(6.8, 0.3, 11.2), CFrame.new(0, 3.75, 2.8), BRASS, Enum.Material.Metal)
	add(car, model, "WaterHatch", Vector3.new(0.4, 1.6, 1.6), CFrame.new(0, 3.95, 5) * CFrame.Angles(0, 0, math.rad(90)), black, Enum.Material.Metal, Enum.PartType.Cylinder)
	for _, x in { -3.2, 3.2 } do
		add(car, model, "CoalWall", Vector3.new(0.3, 2.6, 5.6), CFrame.new(x, 1.8, -5.6), black, Enum.Material.Metal, nil, true)
	end
	add(car, model, "Coal", Vector3.new(6, 1.8, 5.4), CFrame.new(0, 2.6, -5.6), Color3.fromRGB(25, 25, 25), Enum.Material.Slate, nil, true)
	add(car, model, "CoalHeap", Vector3.new(4.6, 1.2, 3.6), CFrame.new(0, 3.6, -5.4), Color3.fromRGB(22, 22, 22), Enum.Material.Slate)
	sideSigns(car, model, "NITRO EXPRESS CO.", Vector2.new(9, 1.4), 3.32, 2.2, 2.8, nil, Color3.fromRGB(235, 200, 110))
end

local function buildFlatcar(car: BasePart, model: Instance, cargoZ: number)
	local wood = Color3.fromRGB(100, 70, 45)
	for _, x in { -3.3, 3.3 } do
		add(car, model, "SideBoard", Vector3.new(0.3, 1.1, CAR_LENGTH), CFrame.new(x, 1.05, 0), wood, Enum.Material.WoodPlanks, nil, true)
		for z = -CAR_LENGTH / 2 + 1, CAR_LENGTH / 2 - 1, 2.6 do
			add(car, model, "Stake", Vector3.new(0.35, 2.2, 0.35), CFrame.new(x * 1.03, 1.2, z), wood:Lerp(Color3.new(0, 0, 0), 0.3), Enum.Material.Wood)
		end
	end
	-- crates and sandbags to hide behind
	add(car, model, "Crate", Vector3.new(3, 3, 3), CFrame.new(-1.4, 2, cargoZ), Color3.fromRGB(150, 110, 70), Enum.Material.WoodPlanks, nil, true)
	add(car, model, "CrateBand", Vector3.new(3.1, 0.3, 3.1), CFrame.new(-1.4, 2.6, cargoZ), Color3.fromRGB(90, 65, 40), Enum.Material.Wood)
	add(car, model, "Crate", Vector3.new(2.2, 2.2, 2.2), CFrame.new(1.5, 1.6, cargoZ + 0.6) * CFrame.Angles(0, math.rad(20), 0), Color3.fromRGB(140, 100, 62), Enum.Material.WoodPlanks, nil, true)
	for i, x in { -1.6, 0, 1.6 } do
		add(car, model, "Sandbag", Vector3.new(1.6, 0.8, 1), CFrame.new(x, 0.9, -cargoZ * 0.4) * CFrame.Angles(0, math.rad(i * 7), 0), Color3.fromRGB(190, 170, 130), Enum.Material.Fabric, nil, true)
	end
	add(car, model, "Sandbag", Vector3.new(1.6, 0.8, 1), CFrame.new(-0.8, 1.7, -cargoZ * 0.4), Color3.fromRGB(185, 165, 125), Enum.Material.Fabric, nil, true)
	add(car, model, "Sandbag", Vector3.new(1.6, 0.8, 1), CFrame.new(0.8, 1.7, -cargoZ * 0.4), Color3.fromRGB(195, 175, 135), Enum.Material.Fabric, nil, true)
end

-- The armoured car in the middle of the train: open doors on both sides and
-- the safe full of nitroglycerin inside.
local function buildNitroCar(car: BasePart, model: Instance)
	local steel = Color3.fromRGB(62, 70, 60)
	local rivet = Color3.fromRGB(40, 45, 40)
	local half = CAR_LENGTH / 2
	for _, x in { -3.35, 3.35 } do
		for _, z in { -(half + 2.6) / 2, (half + 2.6) / 2 } do
			add(car, model, "ArmourWall", Vector3.new(0.3, 6.5, half - 2.6), CFrame.new(x, 3.75, z), steel, Enum.Material.DiamondPlate, nil, true)
		end
		for _, y in { 1.2, 6.3 } do
			add(car, model, "RivetStrip", Vector3.new(0.36, 0.25, CAR_LENGTH), CFrame.new(x, y, 0), rivet, Enum.Material.Metal)
		end
		add(car, model, "DoorTrack", Vector3.new(0.4, 0.25, 6), CFrame.new(x * 1.05, 7.1, 0), rivet, Enum.Material.Metal)
		add(car, model, "SlidDoor", Vector3.new(0.2, 6, 5), CFrame.new(x * 1.1, 3.9, -(half + 2.6) / 2), steel:Lerp(Color3.new(0, 0, 0), 0.2), Enum.Material.DiamondPlate)
	end
	for _, z in { -half + 0.15, half - 0.15 } do
		add(car, model, "EndWall", Vector3.new(7, 6.5, 0.3), CFrame.new(0, 3.75, z), steel, Enum.Material.DiamondPlate, nil, true)
	end
	add(car, model, "Roof", Vector3.new(7.6, 0.5, CAR_LENGTH + 0.4), CFrame.new(0, 7.25, 0), Color3.fromRGB(45, 50, 45), Enum.Material.Metal, nil, true)
	add(car, model, "RoofWalk", Vector3.new(1.6, 0.2, CAR_LENGTH), CFrame.new(0, 7.6, 0), Color3.fromRGB(100, 70, 45), Enum.Material.WoodPlanks, nil, true)
	local lamp = add(car, model, "WarningLamp", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 8.1, 0), Color3.fromRGB(255, 60, 40), Enum.Material.Neon, Enum.PartType.Ball)
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 80, 50)
	glow.Range = 14
	glow.Parent = lamp
	sideSigns(car, model, "DANGER\nNITROGLYCERIN", Vector2.new(4.6, 2), 3.52, 4.6, -6.3, Color3.fromRGB(230, 215, 170), Color3.fromRGB(160, 25, 20))
	sideSigns(car, model, "NITRO EXPRESS", Vector2.new(4.6, 1.1), 3.52, 4.6, 6.3, nil, Color3.fromRGB(235, 200, 110))
	-- a rack of glowing vials, and the safe
	add(car, model, "VialShelf", Vector3.new(5, 0.3, 1.2), CFrame.new(0, 3, half - 1.2), Color3.fromRGB(100, 70, 45), Enum.Material.Wood)
	for i = -2, 2 do
		add(car, model, "Vial", Vector3.new(0.9, 0.35, 0.35), CFrame.new(i * 0.9, 3.6, half - 1.2) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(170, 255, 120), Enum.Material.Neon, Enum.PartType.Cylinder)
	end
	local safe = add(car, model, "Safe", Vector3.new(3.4, 4, 3), CFrame.new(0, 2.5, -1), Color3.fromRGB(45, 45, 50), Enum.Material.Metal, nil, true)
	add(car, model, "SafeDoor", Vector3.new(2.6, 3.2, 0.2), CFrame.new(0, 2.5, 0.58), Color3.fromRGB(60, 60, 66), Enum.Material.Metal)
	add(car, model, "SafeDial", Vector3.new(0.2, 0.8, 0.8), CFrame.new(-0.4, 2.9, 0.72) * CFrame.Angles(0, math.rad(90), 0), BRASS, Enum.Material.Metal, Enum.PartType.Cylinder)
	add(car, model, "SafeHandle", Vector3.new(0.2, 0.9, 0.2), CFrame.new(0.6, 2.4, 0.75), BRASS, Enum.Material.Metal)
	Parts.Label(safe, "Nitroglycerin", Color3.fromRGB(255, 120, 100), 60, 3)
	local crack = FilteredPrompt.Make(safe, "CrackPrompt", "Crack the safe", "Anyone", T.CrackHoldSeconds)
	crack.ObjectText = "Take out the guards first"
	crack.MaxActivationDistance = 8
	crack.Triggered:Connect(function(player)
		TrainService.OnCrack(player, crack)
	end)
end

local function buildBoxcar(car: BasePart, model: Instance)
	local paint = Color3.fromRGB(125, 52, 38)
	local half = CAR_LENGTH / 2
	for _, x in { -3.35, 3.35 } do
		add(car, model, "Wall", Vector3.new(0.3, 6.5, CAR_LENGTH), CFrame.new(x, 3.75, 0), paint, Enum.Material.WoodPlanks, nil, true)
		for z = -half + 1, half - 1, 2 do
			add(car, model, "Batten", Vector3.new(0.36, 6.5, 0.18), CFrame.new(x, 3.75, z), paint:Lerp(Color3.new(0, 0, 0), 0.3), Enum.Material.Wood)
		end
		add(car, model, "Door", Vector3.new(0.2, 5.6, 5), CFrame.new(x * 1.08, 3.6, 0), paint:Lerp(Color3.new(0, 0, 0), 0.15), Enum.Material.WoodPlanks)
	end
	for _, z in { -half + 0.15, half - 0.15 } do
		add(car, model, "EndWall", Vector3.new(7, 6.5, 0.3), CFrame.new(0, 3.75, z), paint, Enum.Material.WoodPlanks, nil, true)
	end
	add(car, model, "Roof", Vector3.new(7.6, 0.5, CAR_LENGTH + 0.4), CFrame.new(0, 7.25, 0), Color3.fromRGB(60, 55, 50), Enum.Material.Metal, nil, true)
	add(car, model, "RoofWalk", Vector3.new(1.6, 0.2, CAR_LENGTH), CFrame.new(0, 7.6, 0), Color3.fromRGB(100, 70, 45), Enum.Material.WoodPlanks, nil, true)
	sideSigns(car, model, "WESTERN FREIGHT", Vector2.new(5, 1), 3.53, 6.2, -5.3, nil, Color3.fromRGB(240, 230, 210))
end

local function buildCaboose(car: BasePart, model: Instance)
	local red = Color3.fromRGB(165, 40, 30)
	local trim = Color3.fromRGB(230, 200, 120)
	local body = 11
	for _, x in { -3.2, 3.2 } do
		add(car, model, "Wall", Vector3.new(0.3, 5.5, body), CFrame.new(x, 3.25, 0), red, Enum.Material.WoodPlanks, nil, true)
		for _, z in { -3.2, 0, 3.2 } do
			add(car, model, "Window", Vector3.new(0.34, 1.3, 1.4), CFrame.new(x, 4.2, z), Color3.fromRGB(255, 210, 120), Enum.Material.Neon)
		end
		add(car, model, "Trim", Vector3.new(0.36, 0.25, body), CFrame.new(x, 1.2, 0), trim, Enum.Material.Wood)
	end
	for _, z in { -body / 2, body / 2 } do
		add(car, model, "EndWall", Vector3.new(6.7, 5.5, 0.3), CFrame.new(0, 3.25, z), red, Enum.Material.WoodPlanks, nil, true)
		add(car, model, "EndDoor", Vector3.new(1.6, 3.6, 0.36), CFrame.new(0, 2.3, z), red:Lerp(Color3.new(0, 0, 0), 0.3), Enum.Material.WoodPlanks)
	end
	add(car, model, "Roof", Vector3.new(7.4, 0.4, body + 1.2), CFrame.new(0, 6.2, 0), Color3.fromRGB(55, 45, 40), Enum.Material.Metal, nil, true)
	add(car, model, "Cupola", Vector3.new(4, 2, 4), CFrame.new(0, 7.4, 0), red, Enum.Material.WoodPlanks, nil, true)
	add(car, model, "CupolaRoof", Vector3.new(4.6, 0.3, 4.6), CFrame.new(0, 8.55, 0), Color3.fromRGB(55, 45, 40), Enum.Material.Metal, nil, true)
	for _, x in { -2.02, 2.02 } do
		add(car, model, "CupolaWindow", Vector3.new(0.1, 0.9, 2.6), CFrame.new(x, 7.5, 0), Color3.fromRGB(255, 210, 120), Enum.Material.Neon)
	end
	add(car, model, "Chimney", Vector3.new(1.4, 0.45, 0.45), CFrame.new(1.8, 7, -3.5) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(30, 30, 30), Enum.Material.Metal, Enum.PartType.Cylinder)
	-- end platforms with railings, and the red tail lamp
	for _, sign in { -1, 1 } do
		local z = sign * (CAR_LENGTH / 2 - 0.4)
		add(car, model, "PlatformRail", Vector3.new(6.4, 0.2, 0.2), CFrame.new(0, 3, z), trim, Enum.Material.Metal)
		for _, x in { -3, -1, 1, 3 } do
			add(car, model, "RailPost", Vector3.new(0.18, 2.5, 0.18), CFrame.new(x, 1.75, z), trim, Enum.Material.Metal)
		end
	end
	local tail = add(car, model, "TailLamp", Vector3.new(0.8, 0.8, 0.8), CFrame.new(2.6, 3.6, CAR_LENGTH / 2 - 0.4), Color3.fromRGB(255, 40, 30), Enum.Material.Neon)
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 50, 40)
	glow.Range = 10
	glow.Parent = tail
	sideSigns(car, model, "N.E. 17", Vector2.new(2.6, 0.9), 3.37, 2, 4.8, nil, trim)
	-- ladders up onto the caboose roof on both sides
	for _, side in { -1, 1 } do
		addLadder(car, model, side, 6.3, 6.2, CFrame.new(0, 9.4, 3.5))
	end
end

local CAR_BUILDERS = {
	Engine = buildEngine,
	Tender = buildTender,
	Flatcar = buildFlatcar,
	Nitro = buildNitroCar,
	Boxcar = buildBoxcar,
	Caboose = buildCaboose,
}

local CAR_COLORS = {
	Engine = Color3.fromRGB(35, 35, 38),
	Tender = Color3.fromRGB(35, 35, 38),
	Nitro = Color3.fromRGB(55, 60, 55),
}

local function buildCar(spec, cf: CFrame, model: Folder, guards: { Model }): BasePart
	local car = trainPart(nil, {
		Name = spec.Kind,
		Size = Vector3.new(7, 1, CAR_LENGTH),
		CFrame = cf * CFrame.new(0, FLOOR_Y - 0.5, 0),
		Color = CAR_COLORS[spec.Kind] or Color3.fromRGB(70, 50, 35),
		Material = Enum.Material.WoodPlanks,
		Parent = model,
	})
	if spec.Kind ~= "Engine" then
		addTrucks(car, model)
	else
		add(car, model, "Underframe", Vector3.new(5, 0.5, CAR_LENGTH - 1), CFrame.new(0, -0.75, 0), IRON, Enum.Material.Metal)
		add(car, model, "Coupler", Vector3.new(0.6, 0.6, 1.4), CFrame.new(0, -0.3, CAR_LENGTH / 2 + 0.5), IRON, Enum.Material.Metal)
		for _, z in { 5.2, 7.6 } do
			for _, x in { -3, 3 } do
				add(car, model, "TrailingWheel", Vector3.new(0.4, 2.6, 2.6), CFrame.new(x, -1.4, z), IRON, Enum.Material.Metal, Enum.PartType.Cylinder)
			end
		end
	end
	CAR_BUILDERS[spec.Kind](car, model, spec.CargoZ or 0)
	if spec.Guard and #guards < T.Guards then
		table.insert(guards, buildGuard(car, model, spec.Guard))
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
	local cars = {}
	table.clear(ladders)
	for i, spec in CARS do
		local car = buildCar(spec, trackCFrame(-(i - 1) * spacing, 0), model, guards)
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
	table.clear(ladders)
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

-- Ladder prompt: climbs the player aboard (straight off their horse if riding).
function TrainService.Board(player: Player, car: BasePart, ladder: BasePart, dest: CFrame)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not humanoid or not root or humanoid.Health <= 0 or not car.Parent then
		return
	end
	if (root.Position - ladder.Position).Magnitude > 22 then
		return -- too far behind (the prompt range plus some lag)
	end
	local HorseService = require(script.Parent.HorseService) :: any
	if HorseService.GetRiddenHorse(player) then
		HorseService.Dismount(player)
	end
	humanoid.Sit = false
	root.CFrame = car.CFrame * dest
	root.AssemblyLinearVelocity = car.AssemblyLinearVelocity
	humanoid:ChangeState(Enum.HumanoidStateType.Landed)
end

-- Admin console: a spot running alongside the train beside a ladder, or nil
-- if no train is running.
function TrainService.LadderSpot(which: string?): CFrame?
	if not train or #ladders == 0 then
		return nil
	end
	local entry = if which == "back" then ladders[#ladders] else ladders[1]
	local cf = entry.Part.CFrame
	local out = cf.RightVector * entry.Side
	local spot = Vector3.new(cf.Position.X, 0, cf.Position.Z) + out * 7
	local ground = Landscape.GroundY(spot.X, spot.Z)
	return CFrame.lookAt(Vector3.new(spot.X, ground + 3, spot.Z), Vector3.new(spot.X, ground + 3, spot.Z) + cf.LookVector)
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
