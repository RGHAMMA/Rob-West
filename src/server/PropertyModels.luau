--[[
	PropertyModels: the look of toll booths, game traps and mines (PropertyService),
	built from simple parts like the rest of the map, plus the NPCs that work them.

	  Toll booth   tier 1: a small covered booth with a keeper inside, a counter
	                       window facing the trail and a raised gate arm.
	               tier 2: a bigger toll house with a porch roof, powder kegs,
	                       crates, a lantern and a flag.
	  Game trap    tier 1: a snare: a bent sapling, a line and a noose over the trail.
	               tier 2: a lean-to trap: poles leaning on a ridge pole, covered in brush.
	               Trapped rabbits lie beside it.
	  Mine         tier 1: a mining pit with timber cribbing, a windlass and bucket,
	                       a ladder and full sacks of pay dirt. A hired miner stands by.
	               tier 2: a tunnel shaft into the hill with a minecart on rails.
	                       The miner gets a lamp helmet and work coat.

	Every builder takes the site's CFrame (on the ground, LookVector = the way it
	faces) and returns a Model. The models are only for looks: prompts live on
	each site's sign (see PropertyService).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)
local NpcOutfits = require(script.Parent.NpcOutfits)

local PropertyModels = {}

local rng = Random.new()

local WOOD = Color3.fromRGB(120, 85, 55)
local DARK_WOOD = Color3.fromRGB(80, 58, 38)
local PALE_WOOD = Color3.fromRGB(160, 124, 84)
local IRON = Color3.fromRGB(90, 90, 96)
local SACK = Color3.fromRGB(176, 150, 108)
local DIRT = Color3.fromRGB(110, 86, 60)

local function block(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, collide: boolean?): BasePart
	return Parts.Block({
		Name = name,
		Size = size,
		CFrame = cf,
		Color = color,
		Material = material or Enum.Material.WoodPlanks,
		CanCollide = collide ~= false,
		Parent = parent,
	})
end

local function ball(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	return Parts.Block({
		Name = name,
		Shape = Enum.PartType.Ball,
		Size = size,
		CFrame = cf,
		Color = color,
		Material = material or Enum.Material.Fabric,
		CanCollide = false,
		Parent = parent,
	})
end

-- A cylinder between two points.
local function beam(parent: Instance, name: string, a: Vector3, b: Vector3, radius: number, color: Color3, material: Enum.Material?, collide: boolean?): BasePart
	local length = (b - a).Magnitude
	local cf = CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.rad(90), 0)
	return Parts.Block({
		Name = name,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(length, radius * 2, radius * 2),
		CFrame = cf,
		Color = color,
		Material = material or Enum.Material.Wood,
		CanCollide = collide == true,
		Parent = parent,
	})
end

-- A board with big painted letters on its front (-Z) face.
local function paintedSign(parent: Instance, text: string, size: Vector3, cf: CFrame, color: Color3)
	local board = block(parent, "SignBoard", size, cf, PALE_WOOD, Enum.Material.WoodPlanks, false)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.Fondamento
	label.TextColor3 = color
	label.Parent = gui
	gui.Parent = board
	return board
end

-- A filled sack of pay dirt, tied at the top.
local function sack(parent: Instance, cf: CFrame, scale: number?)
	local s = scale or 1
	local body = Parts.Block({
		Name = "PayDirtSack",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.8 * s, 1.5 * s, 1.5 * s),
		CFrame = cf * CFrame.new(0, 0.9 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = SACK,
		Material = Enum.Material.Fabric,
		CanCollide = false,
		Parent = parent,
	})
	ball(parent, "SackBulge", Vector3.new(1.6, 0.9, 1.6) * s, cf * CFrame.new(0, 1.75 * s, 0), SACK)
	ball(parent, "SackNeck", Vector3.new(0.5, 0.6, 0.5) * s, cf * CFrame.new(0, 2.2 * s, 0), SACK:Lerp(Color3.new(0, 0, 0), 0.15))
	block(parent, "SackTie", Vector3.new(0.6, 0.12, 0.6) * s, cf * CFrame.new(0, 2.05 * s, 0), Color3.fromRGB(120, 60, 40), Enum.Material.Fabric, false)
	return body
end

-- A small trapped rabbit lying on its side.
local function rabbit(parent: Instance, cf: CFrame)
	local fur = Color3.fromRGB(128, 106, 84):Lerp(Color3.fromRGB(150, 140, 128), rng:NextNumber())
	ball(parent, "RabbitBody", Vector3.new(0.9, 0.8, 1.4), cf * CFrame.new(0, 0.4, 0), fur)
	ball(parent, "RabbitHead", Vector3.new(0.6, 0.55, 0.65), cf * CFrame.new(0, 0.5, -0.8), fur)
	for _, side in { -1, 1 } do
		block(parent, "RabbitEar", Vector3.new(0.14, 0.12, 0.7), cf * CFrame.new(side * 0.15, 0.6, -1.25) * CFrame.Angles(math.rad(-10), math.rad(side * 10), 0), fur, Enum.Material.Fabric, false)
	end
	ball(parent, "RabbitTail", Vector3.one * 0.35, cf * CFrame.new(0, 0.5, 0.72), Color3.fromRGB(235, 230, 220))
end

---------------------------------------------------------------------------
-- NPCs
---------------------------------------------------------------------------

-- A worker NPC standing still at cf (feet on the ground). Can't be hurt.
local function standingNpc(parent: Instance, name: string, cf: CFrame, describe: (HumanoidDescription) -> any, dress: (Model, any) -> ()): Model?
	local description = Instance.new("HumanoidDescription")
	local look = describe(description)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("Couldn't create a property worker:", model)
		return nil
	end
	dress(model, look)
	model.Name = name
	model:SetAttribute("PropertyWorker", true)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = name
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.NameDisplayDistance = 40
	humanoid.WalkSpeed = 0
	humanoid.BreakJointsOnDeath = false
	-- a hidden force field: shots and blades don't hurt workers
	local shield = Instance.new("ForceField")
	shield.Visible = false
	shield.Parent = model
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	local _, size = model:GetBoundingBox()
	model:PivotTo(cf * CFrame.new(0, size.Y / 2, 0))
	root.Anchored = true
	model.Parent = parent
	return model
end

function PropertyModels.Keeper(parent: Instance, cf: CFrame): Model?
	return standingNpc(parent, "Toll Keeper", cf, function(description)
		return NpcOutfits.DescribeKeeper(rng, description)
	end, function(model, look)
		NpcOutfits.Dress(model, look, rng)
	end)
end

function PropertyModels.Miner(parent: Instance, cf: CFrame, tier: number): Model?
	return standingNpc(parent, if tier >= 2 then "Shaft Miner" else "Miner", cf, function(description)
		return NpcOutfits.DescribeMiner(rng, description, tier)
	end, function(model)
		NpcOutfits.DressMiner(model, tier, rng)
	end)
end

---------------------------------------------------------------------------
-- Toll booths (cf: at the site, facing the trail)
---------------------------------------------------------------------------

local function gateArm(model: Model, cf: CFrame, x: number)
	-- a post at the trail's edge and a red-and-white arm raised to let wagons by
	local postBase = cf * CFrame.new(x, 0, -4.5)
	Parts.Post(postBase.Position, 0.35, 4, { Name = "GatePost", Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = model })
	local pivot = postBase * CFrame.new(0, 3.6, 0)
	for i = 0, 5 do
		block(model, "GateArm", Vector3.new(0.45, 0.45, 2.2), pivot * CFrame.Angles(math.rad(62), 0, 0) * CFrame.new(0, 0, -1.1 - i * 2.2), if i % 2 == 0 then Color3.fromRGB(200, 45, 40) else Color3.fromRGB(235, 230, 220), Enum.Material.SmoothPlastic, false)
	end
end

local function boothShell(model: Model, cf: CFrame, w: number, d: number, h: number, faction: string): BasePart
	local factionColor = Config.Factions[faction] and Config.Factions[faction].Color or Color3.fromRGB(150, 40, 40)
	block(model, "Floor", Vector3.new(w, 0.4, d), cf * CFrame.new(0, 0.2, 0), DARK_WOOD)
	block(model, "BackWall", Vector3.new(w, h, 0.4), cf * CFrame.new(0, h / 2, d / 2 - 0.2), WOOD)
	for _, side in { -1, 1 } do
		block(model, "SideWall", Vector3.new(0.4, h, d), cf * CFrame.new(side * (w / 2 - 0.2), h / 2, 0), WOOD)
	end
	-- front: a counter at waist height, with an open window above it
	local counter = block(model, "Counter", Vector3.new(w, 3.2, 0.4), cf * CFrame.new(0, 1.6, -d / 2 + 0.2), WOOD)
	block(model, "CounterTop", Vector3.new(w + 0.4, 0.25, 1.2), cf * CFrame.new(0, 3.3, -d / 2 + 0.2), DARK_WOOD)
	block(model, "Lintel", Vector3.new(w, 1, 0.4), cf * CFrame.new(0, h - 0.5, -d / 2 + 0.2), WOOD)
	-- pitched roof
	local rise = 1.6
	local half = w / 2 + 0.8
	local slope = math.sqrt(half * half + rise * rise)
	local angle = math.atan2(rise, half)
	for _, side in { -1, 1 } do
		block(model, "Roof", Vector3.new(slope, 0.3, d + 1.6), cf * CFrame.new(side * half / 2, h + rise / 2, 0) * CFrame.Angles(0, 0, -side * angle), factionColor:Lerp(Color3.fromRGB(70, 50, 35), 0.4))
	end
	paintedSign(model, "TOLL", Vector3.new(math.min(w - 1, 4), 1, 0.15), cf * CFrame.new(0, h - 0.5, -d / 2 - 0.05), Color3.fromRGB(60, 25, 15))
	return counter
end

function PropertyModels.TollBooth(tier: number, faction: string, cf: CFrame): Model
	local model = Instance.new("Model")
	model.Name = if tier >= 2 then "TollHouse" else "TollBooth"
	if tier >= 2 then
		boothShell(model, cf, 8, 7, 8, faction)
		-- porch roof over the counter, on two posts
		for _, side in { -1, 1 } do
			Parts.Post((cf * CFrame.new(side * 3.6, 0, -6.5)).Position, 0.3, 7, { Name = "PorchPost", Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = model })
		end
		block(model, "PorchRoof", Vector3.new(9, 0.3, 3.6), cf * CFrame.new(0, 7.2, -5.2) * CFrame.Angles(math.rad(-8), 0, 0), DARK_WOOD)
		-- lantern by the window
		local lantern = block(model, "Lantern", Vector3.new(0.6, 0.9, 0.6), cf * CFrame.new(3.2, 6.2, -6.5), Color3.fromRGB(255, 200, 110), Enum.Material.Neon, false)
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 190, 110)
		light.Range = 16
		light.Parent = lantern
		-- powder kegs and crates out back
		Parts.Barrel(cf * CFrame.new(5.6, 0, 1.5), { Parent = model, Scale = 0.8, Label = "POWDER" })
		Parts.Barrel(cf * CFrame.new(5.6, 0, 3.4), { Parent = model, Scale = 0.8, Label = "POWDER" })
		block(model, "Crate", Vector3.new(2.2, 2.2, 2.2), cf * CFrame.new(-5.6, 1.1, 2), PALE_WOOD)
		block(model, "Crate", Vector3.new(1.6, 1.6, 1.6), cf * CFrame.new(-5.6, 3, 2), PALE_WOOD)
		-- flag
		local poleBase = (cf * CFrame.new(-5.2, 0, -2)).Position
		Parts.Post(poleBase, 0.15, 13, { Name = "FlagPole", Color = DARK_WOOD, Material = Enum.Material.Wood, Parent = model })
		local factionColor = Config.Factions[faction] and Config.Factions[faction].Color or Color3.fromRGB(150, 40, 40)
		block(model, "Flag", Vector3.new(0.1, 1.8, 2.8), CFrame.new(poleBase) * cf.Rotation * CFrame.new(0, 12, 1.4), factionColor, Enum.Material.Fabric, false)
		gateArm(model, cf, -3)
		gateArm(model, cf, 3)
	else
		boothShell(model, cf, 5, 5, 7, faction)
		block(model, "Stool", Vector3.new(1, 1.6, 1), cf * CFrame.new(1.2, 1.2, 1.2), DARK_WOOD)
		gateArm(model, cf, 3.2)
	end
	PropertyModels.Keeper(model, cf * CFrame.new(-0.4, 0.4, 0.3))
	return model
end

---------------------------------------------------------------------------
-- Game traps (cf: beside the trail)
---------------------------------------------------------------------------

function PropertyModels.Trap(tier: number, cf: CFrame): Model
	local model = Instance.new("Model")
	model.Name = if tier >= 2 then "LeanToTrap" else "SnareTrap"
	local cord = Color3.fromRGB(200, 186, 150)
	if tier >= 2 then
		-- two forked uprights and a ridge pole
		local ridgeY = 4
		for _, x in { -3, 3 } do
			beam(model, "Upright", (cf * CFrame.new(x, 0, 0)).Position, (cf * CFrame.new(x, ridgeY + 0.4, 0)).Position, 0.22, DARK_WOOD, nil, true)
			for _, side in { -1, 1 } do
				beam(model, "Fork", (cf * CFrame.new(x, ridgeY - 0.2, 0)).Position, (cf * CFrame.new(x + side * 0.4, ridgeY + 0.6, 0)).Position, 0.12, DARK_WOOD)
			end
		end
		beam(model, "RidgePole", (cf * CFrame.new(-3.6, ridgeY + 0.2, 0)).Position, (cf * CFrame.new(3.6, ridgeY + 0.2, 0)).Position, 0.2, WOOD, nil, true)
		-- poles leaning on the ridge from behind
		for i = 0, 6 do
			local x = -3 + i
			beam(model, "LeanPole", (cf * CFrame.new(x, 0, 3.6)).Position, (cf * CFrame.new(x, ridgeY + 0.3, -0.1)).Position, 0.13, WOOD, nil, true)
		end
		-- brush thatch over the poles
		local slopeLen = math.sqrt(3.7 * 3.7 + 4.3 * 4.3)
		block(model, "Brush", Vector3.new(7, 0.35, slopeLen), cf * CFrame.new(0, ridgeY / 2 + 0.3, 1.75) * CFrame.Angles(math.atan2(ridgeY + 0.3, 3.7), 0, 0), Color3.fromRGB(96, 104, 58), Enum.Material.Grass, false)
		-- a deadfall box with a figure-four trigger and bait inside the lean-to
		block(model, "DeadfallLog", Vector3.new(3.2, 0.6, 0.6), cf * CFrame.new(0, 1.1, 0.8) * CFrame.Angles(0, 0, math.rad(12)), DARK_WOOD, Enum.Material.Wood, false)
		beam(model, "TriggerStick", (cf * CFrame.new(1.2, 0, 0.8)).Position, (cf * CFrame.new(1.0, 1.1, 0.8)).Position, 0.06, PALE_WOOD)
		beam(model, "TriggerBar", (cf * CFrame.new(0.4, 0.55, 0.8)).Position, (cf * CFrame.new(1.5, 0.75, 0.8)).Position, 0.05, PALE_WOOD)
		ball(model, "Bait", Vector3.new(0.4, 0.3, 0.4), cf * CFrame.new(0.3, 0.15, 0.6), Color3.fromRGB(200, 120, 60))
		-- a second snare line at the mouth
		beam(model, "SnareLine", (cf * CFrame.new(-2, ridgeY + 0.1, -0.1)).Position, (cf * CFrame.new(-2, 0.9, -1.2)).Position, 0.03, cord)
	else
		-- a sapling bent over, a line from its tip, and a noose hanging over the trail
		local base = cf * CFrame.new(1.5, 0, 1)
		local p0 = base.Position
		local p1 = (base * CFrame.new(0, 2.4, -0.2)).Position
		local p2 = (base * CFrame.new(-1.2, 3.6, -0.9)).Position
		local tip = (base * CFrame.new(-2.4, 3.2, -1.4)).Position
		beam(model, "Sapling", p0, p1, 0.16, WOOD, nil, true)
		beam(model, "Sapling", p1, p2, 0.12, WOOD)
		beam(model, "Sapling", p2, tip, 0.08, WOOD)
		ball(model, "Leaves", Vector3.new(1.4, 1, 1.4), CFrame.new(tip), Color3.fromRGB(90, 120, 60), Enum.Material.Grass)
		local nooseCenter = (cf * CFrame.new(-1, 0.8, -0.6)).Position
		beam(model, "Line", tip, nooseCenter + Vector3.new(0, 0.6, 0), 0.03, cord)
		for i = 0, 9 do
			local a = i / 10 * math.pi * 2
			local b = (i + 1) / 10 * math.pi * 2
			local right = cf.RightVector
			local pa = nooseCenter + right * math.cos(a) * 0.6 + Vector3.new(0, math.sin(a) * 0.6, 0)
			local pb = nooseCenter + right * math.cos(b) * 0.6 + Vector3.new(0, math.sin(b) * 0.6, 0)
			beam(model, "Noose", pa, pb, 0.04, cord)
		end
		-- trigger stakes either side of the noose
		for _, x in { -2, 0 } do
			beam(model, "Stake", (cf * CFrame.new(x, 0, -0.6)).Position, (cf * CFrame.new(x, 1.1, -0.6)).Position, 0.08, PALE_WOOD)
		end
		beam(model, "TriggerBar", (cf * CFrame.new(-2.1, 0.95, -0.6)).Position, (cf * CFrame.new(0.1, 0.95, -0.6)).Position, 0.05, PALE_WOOD)
	end
	local rabbits = Instance.new("Folder")
	rabbits.Name = "Rabbits"
	rabbits.Parent = model
	return model
end

-- Shows up to 6 trapped rabbits lying beside the trap.
function PropertyModels.ShowRabbits(model: Model, cf: CFrame, count: number)
	local folder = model:FindFirstChild("Rabbits")
	if not folder then
		return
	end
	local want = math.min(count, 6)
	local have = #folder:GetChildren()
	if have == want then
		return
	end
	folder:ClearAllChildren()
	for i = 1, want do
		local holder = Instance.new("Model")
		holder.Name = "Rabbit"
		local x = -2.5 + (i - 1) * 1.1
		rabbit(holder, cf * CFrame.new(x, 0, -2.6) * CFrame.Angles(0, math.rad(80 + (i % 3) * 15), 0))
		holder.Parent = folder
	end
end

---------------------------------------------------------------------------
-- Mines (cf: middle of the plot, facing in towards the hill)
---------------------------------------------------------------------------

local function sackPile(model: Model, cf: CFrame)
	-- the full sacks that come with every mine (just for looks)
	sack(model, cf * CFrame.new(0, 0, 0))
	sack(model, cf * CFrame.new(1.6, 0, 0.3) * CFrame.Angles(0, 0.6, 0))
	sack(model, cf * CFrame.new(0.8, 0, -1.4) * CFrame.Angles(0, 1.2, 0))
	sack(model, cf * CFrame.new(0.8, 1.4, -0.4) * CFrame.Angles(0, 0.3, math.rad(80)), 0.9)
end

local function groundCf(p: Vector3, facing: Vector3): CFrame
	local y = Landscape.GroundY(p.X, p.Z)
	local at = Vector3.new(p.X, y, p.Z)
	return CFrame.lookAt(at, at + facing)
end

function PropertyModels.Mine(tier: number, plot): Model
	local model = Instance.new("Model")
	model.Name = if tier >= 2 then "MineShaft" else "MiningPit"
	local facing = plot.Facing
	local center = groundCf(plot.Position, facing)
	if tier >= 2 then
		-- tunnel shaft into the hillside
		local back = plot.Position + facing * (Config.Mines.PlotRadius - 2)
		local cf = groundCf(back, facing)
		block(model, "Shaft", Vector3.new(7, 8, 6), cf * CFrame.new(0, 4, -3), Color3.fromRGB(20, 18, 16), Enum.Material.Slate)
		for _, side in { -1, 1 } do
			block(model, "Post", Vector3.new(0.9, 9, 0.9), cf * CFrame.new(side * 3.9, 4.5, 0), WOOD, Enum.Material.Wood)
			block(model, "Brace", Vector3.new(0.6, 3, 0.6), cf * CFrame.new(side * 3.2, 8.2, 0) * CFrame.Angles(0, 0, math.rad(side * 45)), WOOD, Enum.Material.Wood, false)
		end
		block(model, "Lintel", Vector3.new(9.6, 1, 1.1), cf * CFrame.new(0, 9.2, 0), WOOD, Enum.Material.Wood)
		paintedSign(model, "MINE", Vector3.new(4, 1, 0.15), cf * CFrame.new(0, 10.2, 0.2) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(50, 30, 15))
		-- rails out of the shaft and a minecart full of ore
		for _, side in { -1, 1 } do
			block(model, "CartRail", Vector3.new(0.3, 0.3, 12), cf * CFrame.new(side * 1.2, 0.15, 3), IRON, Enum.Material.Metal, false)
		end
		for i = 0, 5 do
			block(model, "Sleeper", Vector3.new(3.4, 0.2, 0.6), cf * CFrame.new(0, 0.05, -1 + i * 2), DARK_WOOD, Enum.Material.Wood, false)
		end
		local cart = cf * CFrame.new(0, 0, 5)
		block(model, "CartBody", Vector3.new(3, 1.8, 3.8), cart * CFrame.new(0, 1.5, 0), Color3.fromRGB(70, 66, 64), Enum.Material.Metal)
		block(model, "CartRim", Vector3.new(3.3, 0.25, 4.1), cart * CFrame.new(0, 2.45, 0), IRON, Enum.Material.Metal, false)
		ball(model, "CartOre", Vector3.new(2.8, 1.2, 3.4), cart * CFrame.new(0, 2.5, 0), DIRT, Enum.Material.Slate)
		ball(model, "CartGold", Vector3.new(0.6, 0.4, 0.6), cart * CFrame.new(0.5, 3, -0.6), Config.ResourceInfo.Gold.Color, Enum.Material.Metal)
		for _, x in { -1.3, 1.3 } do
			for _, z in { -1.2, 1.2 } do
				Parts.Block({
					Name = "CartWheel",
					Shape = Enum.PartType.Cylinder,
					Size = Vector3.new(0.3, 1, 1),
					CFrame = cart * CFrame.new(x, 0.5, z),
					Color = IRON,
					Material = Enum.Material.Metal,
					CanCollide = false,
					Parent = model,
				})
			end
		end
		-- the old pit, filled in with tailings
		Parts.Disc(center.Position, 3.5, 0.6, center.Position.Y + 0.25, { Name = "Tailings", Color = DIRT, Material = Enum.Material.Ground, CanCollide = false, Parent = model })
		sackPile(model, center * CFrame.new(-5, 0, 2))
		sackPile(model, center * CFrame.new(5, 0, -1) * CFrame.Angles(0, 1.5, 0))
		PropertyModels.Miner(model, cf * CFrame.new(-3, 0, 5) * CFrame.Angles(0, math.rad(200), 0), tier)
	else
		-- a dark pit with timber cribbing round the edge
		local pitTop = center.Position.Y + 0.08
		Parts.Disc(center.Position, 3.4, 0.1, pitTop, { Name = "Pit", Color = Color3.fromRGB(16, 12, 10), Material = Enum.Material.Slate, CanCollide = false, Parent = model })
		for i = 0, 3 do
			local a = i * math.pi / 2
			local edge = center * CFrame.Angles(0, a, 0) * CFrame.new(0, 0.35, -3.6)
			block(model, "Cribbing", Vector3.new(8, 0.7, 0.7), edge, DARK_WOOD, Enum.Material.Wood)
		end
		-- spoil heaps of dug-out dirt
		for i = 0, 4 do
			local a = i / 5 * math.pi * 2 + 0.4
			ball(model, "SpoilHeap", Vector3.new(3.2, 1.6, 2.6), center * CFrame.Angles(0, a, 0) * CFrame.new(0, 0.3, -6), DIRT, Enum.Material.Ground)
		end
		-- windlass over the pit: two A-frames, a drum with a crank, rope and bucket
		for _, side in { -1, 1 } do
			local foot = center * CFrame.new(side * 4.2, 0, 0)
			beam(model, "WindlassLeg", (foot * CFrame.new(0, 0, -1.2)).Position, (foot * CFrame.new(0, 4.2, 0)).Position, 0.2, WOOD, nil, true)
			beam(model, "WindlassLeg", (foot * CFrame.new(0, 0, 1.2)).Position, (foot * CFrame.new(0, 4.2, 0)).Position, 0.2, WOOD, nil, true)
		end
		beam(model, "Drum", (center * CFrame.new(-4.4, 4.2, 0)).Position, (center * CFrame.new(4.4, 4.2, 0)).Position, 0.35, PALE_WOOD)
		beam(model, "Crank", (center * CFrame.new(4.6, 4.2, 0)).Position, (center * CFrame.new(4.6, 3.3, -0.4)).Position, 0.08, IRON, Enum.Material.Metal)
		beam(model, "Rope", (center * CFrame.new(0, 4, 0)).Position, (center * CFrame.new(0, 1.2, 0)).Position, 0.06, Color3.fromRGB(190, 170, 130), Enum.Material.Fabric)
		Parts.Block({
			Name = "Bucket",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1, 1.1, 1.1),
			CFrame = center * CFrame.new(0, 0.9, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color = DARK_WOOD,
			Material = Enum.Material.WoodPlanks,
			CanCollide = false,
			Parent = model,
		})
		-- a ladder sticking up out of the pit
		for _, side in { -1, 1 } do
			beam(model, "LadderRail", (center * CFrame.new(side * 0.6, -1, 2.4)).Position, (center * CFrame.new(side * 0.6, 3.5, 3.4)).Position, 0.1, PALE_WOOD)
		end
		for i = 0, 4 do
			local t = i / 4
			local y = -0.6 + t * 3.6
			local z = 2.5 + t * 0.8
			block(model, "LadderRung", Vector3.new(1.2, 0.12, 0.12), center * CFrame.new(0, y, z), PALE_WOOD, Enum.Material.Wood, false)
		end
		-- picks and shovels leaning on a spoil heap
		beam(model, "Shovel", (center * CFrame.new(-5.5, 0, -3)).Position, (center * CFrame.new(-5.2, 3, -3.6)).Position, 0.07, PALE_WOOD)
		block(model, "ShovelBlade", Vector3.new(0.7, 0.9, 0.1), center * CFrame.new(-5.55, 0.45, -2.95), IRON, Enum.Material.Metal, false)
		sackPile(model, center * CFrame.new(-6, 0, 3))
		PropertyModels.Miner(model, center * CFrame.new(5.6, 0, 2.2) * CFrame.Angles(0, math.rad(-120), 0), tier)
	end
	local stored = Instance.new("Folder")
	stored.Name = "StoredSacks"
	stored.Parent = model
	return model
end

-- Shows up to 8 sacks of pay dirt waiting to be collected, by the sign.
function PropertyModels.ShowSacks(model: Model, cf: CFrame, count: number)
	local folder = model:FindFirstChild("StoredSacks")
	if not folder then
		return
	end
	local want = math.min(count, 8)
	if #folder:GetChildren() == want then
		return
	end
	folder:ClearAllChildren()
	for i = 1, want do
		local holder = Instance.new("Model")
		holder.Name = "Sack"
		local row = (i - 1) % 4
		local layer = math.floor((i - 1) / 4)
		sack(holder, cf * CFrame.new(-2.4 + row * 1.6, layer * 1.6, 0) * CFrame.Angles(0, row * 0.7, 0), 0.8)
		holder.Parent = folder
	end
end

---------------------------------------------------------------------------
-- Dirt processor (tier 2 base add-on): a rocker box and sluice on legs,
-- with a hopper, a water barrel and a gold pan.
---------------------------------------------------------------------------

function PropertyModels.DirtProcessor(cf: CFrame): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "DirtProcessor"
	for _, x in { -2.6, 2.6 } do
		for _, z in { -0.9, 0.9 } do
			beam(model, "Leg", (cf * CFrame.new(x, 0, z)).Position, (cf * CFrame.new(x, if x < 0 then 3 else 2.2, z)).Position, 0.15, DARK_WOOD, nil, true)
		end
	end
	-- the sluice: a sloping trough with riffles
	local slope = CFrame.Angles(0, 0, math.rad(-9))
	local trough = block(model, "Sluice", Vector3.new(6.4, 0.3, 2.2), cf * CFrame.new(0, 2.6, 0) * slope, WOOD)
	for _, side in { -1, 1 } do
		block(model, "SluiceSide", Vector3.new(6.4, 0.8, 0.2), cf * CFrame.new(0, 2.6, 0) * slope * CFrame.new(0, 0.5, side * 1), WOOD)
	end
	for i = 0, 4 do
		block(model, "Riffle", Vector3.new(0.15, 0.25, 1.8), cf * CFrame.new(0, 2.6, 0) * slope * CFrame.new(-2 + i, 0.25, 0), DARK_WOOD, Enum.Material.Wood, false)
	end
	-- hopper on the high end where the pay dirt goes in
	block(model, "Hopper", Vector3.new(2.2, 1.6, 2.4), cf * CFrame.new(-2.8, 4.1, 0), PALE_WOOD)
	ball(model, "HopperDirt", Vector3.new(1.9, 0.8, 2.1), cf * CFrame.new(-2.8, 4.9, 0), DIRT, Enum.Material.Ground)
	block(model, "Crank", Vector3.new(0.15, 1, 0.15), cf * CFrame.new(-2.8, 4.4, -1.35), IRON, Enum.Material.Metal, false)
	-- water barrel feeding it
	Parts.Block({
		Name = "WaterBarrel",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(3, 2, 2),
		CFrame = cf * CFrame.new(-4.6, 1.5, 1.4) * CFrame.Angles(0, 0, math.rad(90)),
		Color = DARK_WOOD,
		Material = Enum.Material.WoodPlanks,
		Parent = model,
	})
	Parts.Disc((cf * CFrame.new(-4.6, 0, 1.4)).Position, 0.9, 0.1, (cf * CFrame.new(0, 2.95, 0)).Position.Y, { Name = "Water", Color = Color3.fromRGB(70, 120, 150), Material = Enum.Material.Glass, Transparency = 0.3, CanCollide = false, Parent = model })
	-- gold pan and a little heap of gold at the low end
	Parts.Disc((cf * CFrame.new(3.8, 0, 0)).Position, 0.9, 0.15, (cf * CFrame.new(0, 1.2, 0)).Position.Y, { Name = "GoldPan", Color = IRON, Material = Enum.Material.Metal, CanCollide = false, Parent = model })
	block(model, "PanStand", Vector3.new(1.4, 1.05, 1.4), cf * CFrame.new(3.8, 0.55, 0), DARK_WOOD)
	ball(model, "PanGold", Vector3.new(0.6, 0.25, 0.6), cf * CFrame.new(3.8, 1.28, 0), Config.ResourceInfo.Gold.Color, Enum.Material.Metal)
	paintedSign(model, "PAY DIRT", Vector3.new(3, 0.8, 0.12), cf * CFrame.new(0, 1.2, -1.15), Color3.fromRGB(60, 30, 15))
	model.PrimaryPart = trough
	return model, trough
end

return PropertyModels
