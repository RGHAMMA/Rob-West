--[[
	LumberService: the lumber resource.

	  Chopping trees - every living tree on the map (pines, cottonwoods,
	                   junipers, orchard trees) can be chopped if you own an
	                   axe. Walk up to one and press E: your character pulls
	                   out the axe and swings at the trunk for 35 seconds
	                   (Config.Lumber.ChopSeconds) with a progress bar. Walk
	                   away or put the axe away to stop. The tree tips over,
	                   lies there a few seconds and goes, leaving a stump. It
	                   grows back 5 minutes later. 1 lumber per tree.
	                   Most trees are in the forest; the prairie has a few
	                   groves; the sagebrush flats have hardly any.
	  Fallen trees   - a few dead logs lie in the desert and the sagebrush
	                   flats. No axe needed: press E and you gather it for a
	                   minute (1 lumber). The log is used up and a new one
	                   turns up somewhere else 6 minutes later. Only
	                   Config.Lumber.FallenTreeCount lie around at once, so
	                   they get you started but you can't live off them.

	Trees are tagged with Config.Lumber.TreeTag by MapBuilder. Trees you place
	by hand in Studio become choppable when they're in Workspace > ChoppableTrees
	(Config.Lumber.CustomTreeFolder): each one is tagged and its trunk measured
	when the game starts. The "Chop tree"
	prompt is made on each player's own computer (LumberControls.luau) for the
	nearest tree, so the map doesn't need thousands of prompts; the server
	checks everything when it's pressed.

	Animations (GatherAnimation.luau): "Chop" swings the axe at the trunk,
	"Haul" bends down and lifts lumber.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local TreeShape = require(ReplicatedStorage.Shared.TreeShape)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local Progress = require(script.Parent.Progress)
local WeaponService = require(script.Parent.WeaponService)

local L = Config.Lumber

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local LumberService = {}

local rng = Random.new()
local STUMP_COLOR = Color3.fromRGB(96, 66, 42)
local CUT_COLOR = Color3.fromRGB(214, 176, 120)
local DEAD_WOOD = Color3.fromRGB(128, 114, 98)

local terrainParams = RaycastParams.new()
terrainParams.FilterType = Enum.RaycastFilterType.Include
terrainParams.FilterDescendantsInstances = { Workspace.Terrain }
terrainParams.IgnoreWater = true

local function groundY(x: number, z: number): number
	local hit = Workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -400, 0), terrainParams)
	return if hit then hit.Position.Y else 0
end

-- Admin "fastlumber": every lumber action takes 3 seconds (for testing).
local function actionSeconds(normal: number): number
	return if Workspace:GetAttribute("AdminFastLumber") then 3 else normal
end

-- (No underdog bonus here: lumber comes 1 at a time and is meant to be scarce.)
local function giveLumber(player: Player, amount: number, from: string)
	Inventory.Add(player, "Lumber", amount)
	Notify.Send(player, `+{amount} Lumber {from}`, "gain")
end

---------------------------------------------------------------------------
-- What the character is doing (for GatherAnimation and the progress bar)
---------------------------------------------------------------------------

local function aliveRoot(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not humanoid or humanoid.Health <= 0 then
		return nil, nil
	end
	return root, humanoid
end

local function canStart(player: Player): (BasePart?, Humanoid?)
	if not player:GetAttribute("Faction") then
		return nil, nil
	end
	local root, humanoid = aliveRoot(player)
	local character = player.Character
	if not root or not character then
		return nil, nil
	end
	if character:GetAttribute("Mounted") then
		Notify.Send(player, "Get off your horse first.", "error")
		return nil, nil
	end
	if character:GetAttribute("GatherAction") then
		return nil, nil -- already busy
	end
	return root, humanoid
end

local function startAction(player: Player, action: string, period: number, faceTowards: Vector3, text: string, seconds: number)
	local character = player.Character :: Model
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart
	local look = (faceTowards - root.Position) * Vector3.new(1, 0, 1)
	if look.Magnitude > 0.1 then
		root.CFrame = CFrame.lookAt(root.Position, root.Position + look)
	end
	character:SetAttribute("GatherAction", action)
	character:SetAttribute("GatherStart", Workspace:GetServerTimeNow())
	character:SetAttribute("GatherPeriod", period)
	Progress.Start(player, text, seconds)
end

local function stopAction(player: Player, character: Model?)
	Progress.Stop(player)
	if character then
		character:SetAttribute("GatherAction", nil)
		character:SetAttribute("GatherStart", nil)
		character:SetAttribute("GatherPeriod", nil)
	end
end

-- Runs an action that takes `seconds`, checking every 0.2 s that the player is
-- still there and still doing it. keepGoing() returns false to stop early.
-- onTick is called every `period` seconds (wood chips). Returns true if it finished.
local function runAction(player: Player, seconds: number, period: number, keepGoing: () -> boolean, onTick: (() -> ())?): boolean
	local character = player.Character
	local root = aliveRoot(player)
	if not root then
		return false
	end
	local startPos = root.Position
	local started = os.clock()
	local nextTick = started + period * 0.7
	while true do
		task.wait(0.2)
		local r = aliveRoot(player)
		if not r or player.Parent == nil or player.Character ~= character then
			return false
		end
		if ((r.Position - startPos) * Vector3.new(1, 0, 1)).Magnitude > 3 then
			Notify.Send(player, "You walked away, so you stopped.", "info")
			return false
		end
		if not keepGoing() then
			return false
		end
		local now = os.clock()
		if onTick and now >= nextTick then
			nextTick += period
			onTick()
		end
		if now - started >= seconds then
			return true
		end
	end
end

---------------------------------------------------------------------------
-- Axes
---------------------------------------------------------------------------

local function heldWeapon(player: Player): string?
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	local name = tool and tool:GetAttribute("Weapon")
	return if typeof(name) == "string" then name else nil
end

local function equipAxe(player: Player, humanoid: Humanoid): boolean
	if heldWeapon(player) == L.ToolWeapon then
		return true
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	for _, tool in if backpack then backpack:GetChildren() else {} do
		if tool:IsA("Tool") and tool:GetAttribute("Weapon") == L.ToolWeapon then
			humanoid:EquipTool(tool)
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Standing trees
---------------------------------------------------------------------------

type TreeState = {
	Chopper: Player?,
	Down: boolean,
	Parent: Instance?,
	Pivot: CFrame?,
	Collide: { [BasePart]: boolean }?,
	Stump: BasePart?,
	Regrow: thread?,
}

local trees: { [Model]: TreeState } = {}
local choppedFolder: Folder

local function stateOf(tree: Model): TreeState
	local state = trees[tree]
	if not state then
		state = { Down = false }
		trees[tree] = state
	end
	return state
end

local function trunkOf(tree: Model): BasePart?
	local trunk = tree.PrimaryPart or tree:FindFirstChild("Trunk")
	return if trunk and trunk:IsA("BasePart") then trunk else nil
end

-- The bottom middle of the trunk, its radius and height (see TreeShape).
local function trunkShape(tree: Model, trunk: BasePart): (Vector3, number, number)
	return TreeShape.Trunk(tree, trunk)
end

local function chips(trunk: BasePart, at: Vector3)
	local attachment = Instance.new("Attachment")
	attachment.WorldPosition = at
	attachment.Parent = trunk
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(CUT_COLOR)
	emitter.Size = NumberSequence.new(0.25, 0.1)
	emitter.Lifetime = NumberRange.new(0.4, 0.8)
	emitter.Speed = NumberRange.new(6, 12)
	emitter.SpreadAngle = Vector2.new(50, 50)
	emitter.Acceleration = Vector3.new(0, -40, 0)
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-300, 300)
	emitter.Rate = 0
	emitter.Parent = attachment
	return emitter
end

local function makeStump(tree: Model, trunk: BasePart): BasePart
	local base, trunkRadius = trunkShape(tree, trunk)
	local radius = trunkRadius * 1.15
	local stump = Parts.Post(base - Vector3.new(0, 0.3, 0), radius, 1.6, {
		Name = "Stump",
		Color = STUMP_COLOR,
		Material = Enum.Material.Wood,
		Parent = Workspace:FindFirstChild("LumberNodes") or Workspace,
	})
	-- the pale cut face on top, with a ring
	Parts.Post(base + Vector3.new(0, 1.28, 0), radius * 0.92, 0.06, {
		Name = "Cut",
		Color = CUT_COLOR,
		Material = Enum.Material.Wood,
		CanCollide = false,
		Parent = stump,
	})
	Parts.Post(base + Vector3.new(0, 1.3, 0), radius * 0.45, 0.06, {
		Name = "Ring",
		Color = Color3.fromRGB(176, 136, 86),
		Material = Enum.Material.Wood,
		CanCollide = false,
		Parent = stump,
	})
	return stump
end

local function regrow(tree: Model)
	local state = trees[tree]
	if not state or not state.Down then
		return
	end
	if state.Regrow and coroutine.status(state.Regrow) == "suspended" and coroutine.running() ~= state.Regrow then
		task.cancel(state.Regrow)
	end
	state.Regrow = nil
	state.Down = false
	if not tree.Parent then
		-- the tree was removed for good (admin "clear"): just tidy up
		if state.Stump then
			state.Stump:Destroy()
		end
		trees[tree] = nil
		return
	end
	if state.Pivot then
		tree:PivotTo(state.Pivot)
	end
	for part, collide in state.Collide or {} do
		if part.Parent then
			part.CanCollide = collide
		end
	end
	if state.Stump then
		state.Stump:Destroy()
	end
	tree:SetAttribute("Felled", nil)
	tree.Parent = if state.Parent and state.Parent.Parent then state.Parent else Workspace
	trees[tree] = nil
end

-- The tree tips over away from the chopper, lies there a moment and goes.
local function fell(tree: Model, trunk: BasePart, awayFrom: Vector3)
	local state = stateOf(tree)
	state.Down = true
	tree:SetAttribute("Felled", true) -- clients drop the "Chop tree" prompt straight away
	state.Parent = tree.Parent
	state.Pivot = tree:GetPivot()
	state.Collide = {}
	for _, part in tree:GetDescendants() do
		if part:IsA("BasePart") then
			state.Collide[part] = part.CanCollide
			part.CanCollide = false
		end
	end
	local base = trunkShape(tree, trunk)
	state.Stump = makeStump(tree, trunk)

	local dir = (base - awayFrom) * Vector3.new(1, 0, 1)
	dir = if dir.Magnitude > 0.1 then dir.Unit else Vector3.new(1, 0, 0)
	local axis = Vector3.yAxis:Cross(dir).Unit
	local start = state.Pivot :: CFrame
	local hinge = CFrame.new(base + Vector3.new(0, 1.2, 0)) -- tips over at the cut, just above the stump
	task.spawn(function()
		local t0 = os.clock()
		while true do
			local p = math.min(1, (os.clock() - t0) / L.FallSeconds)
			local angle = math.rad(86) * p * p -- slow at first, then crashes down
			if not tree.Parent or not state.Down then
				return -- grown back already (admin regrow)
			end
			tree:PivotTo(hinge * CFrame.fromAxisAngle(axis, angle) * hinge:Inverse() * start)
			if p >= 1 then
				break
			end
			RunService.Heartbeat:Wait()
		end
		task.wait(L.FallenStaySeconds)
		if state.Down and tree.Parent ~= choppedFolder then
			tree.Parent = choppedFolder -- gone from everyone's screen until it regrows
		end
	end)
	state.Regrow = task.delay(L.TreeRegrowSeconds, regrow, tree)
end

local function chop(player: Player, tree: Model)
	if not CollectionService:HasTag(tree, L.TreeTag) or not tree:IsDescendantOf(Workspace) then
		return
	end
	local trunk = trunkOf(tree)
	if not trunk then
		return
	end
	local state = stateOf(tree)
	if state.Down then
		return
	end
	if state.Chopper and state.Chopper.Parent then
		Notify.Send(player, "Someone is already chopping that tree.", "error")
		return
	end
	local root, humanoid = canStart(player)
	if not root or not humanoid then
		return
	end
	local base, radius, height = trunkShape(tree, trunk)
	local flat = (root.Position - base) * Vector3.new(1, 0, 1)
	if flat.Magnitude > L.ChopReach + radius + 2 then
		return
	end
	if not WeaponService.Owns(player, L.ToolWeapon) then
		Notify.Send(player, "You need an axe to chop trees.", "error")
		return
	end
	if not equipAxe(player, humanoid) then
		Notify.Send(player, "You need an axe to chop trees.", "error")
		return
	end

	state.Chopper = player
	local character = player.Character
	local seconds = actionSeconds(L.ChopSeconds)
	local toPlayer = if flat.Magnitude > 0.1 then flat.Unit else Vector3.new(1, 0, 0)
	local hitPoint = Vector3.new(base.X, math.min(root.Position.Y, base.Y + height - 0.5), base.Z) + toPlayer * radius
	local emitter = chips(trunk, hitPoint)
	startAction(player, "Chop", L.SwingSeconds, base, "Chopping tree", seconds)
	Notify.Send(player, "Chopping... walk away or put the axe away to stop.", "info")
	local done = runAction(player, seconds, L.SwingSeconds, function()
		return heldWeapon(player) == L.ToolWeapon and tree.Parent ~= nil and not state.Down
	end, function()
		emitter:Emit(8)
	end)
	stopAction(player, character)
	state.Chopper = nil
	task.delay(1, function()
		emitter.Parent:Destroy()
	end)
	if not done then
		return
	end
	local r = aliveRoot(player)
	fell(tree, trunk, if r then r.Position else root.Position)
	giveLumber(player, L.ChopYield, "from the tree")
end

-- Admin console: every chopped tree grows back now.
function LumberService.RegrowAll(): number
	local n = 0
	for tree, state in trees do
		if state.Down then
			n += 1
			regrow(tree)
		end
	end
	return n
end

---------------------------------------------------------------------------
-- Fallen dead trees (desert and sagebrush flats)
---------------------------------------------------------------------------

local logsFolder: Folder
local logCount = 0

local function buildLog(model: Model, pos: Vector3): BasePart
	local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	local length = rng:NextNumber(10, 14)
	local radius = rng:NextNumber(0.7, 0.95)
	local cf = CFrame.new(pos + Vector3.new(0, radius * 0.75, 0)) * yaw * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-3, 3)))
	local log = Parts.Block({
		Name = "Log",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(length, radius * 2, radius * 2),
		CFrame = cf,
		Color = DEAD_WOOD,
		Material = Enum.Material.Wood,
		Parent = model,
	})
	-- the torn-up root end
	Parts.Block({
		Name = "Roots",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.8, radius * 3.4, radius * 3.4),
		CFrame = cf * CFrame.new(-length / 2, 0.2, 0),
		Color = Color3.fromRGB(104, 88, 70),
		Material = Enum.Material.Wood,
		CanCollide = false,
		Parent = model,
	})
	-- a few broken-off branches
	for i = 1, 3 do
		local along = -length / 2 + length * (0.35 + i * 0.17)
		Parts.Block({
			Name = "Branch",
			Size = Vector3.new(0.35, rng:NextNumber(2, 3.5), 0.35),
			CFrame = cf * CFrame.new(along, 0, 0) * CFrame.Angles(rng:NextNumber(-1, 1), 0, math.rad(rng:NextNumber(30, 60))) * CFrame.new(0, radius + 0.8, 0),
			Color = DEAD_WOOD,
			Material = Enum.Material.Wood,
			CanCollide = false,
			Parent = model,
		})
	end
	return log
end

local createLog: (pos: Vector3, respawns: boolean) -> Model

local function logSpot(): Vector3?
	local half = Config.Map.GroundSize / 2 - 60
	for _ = 1, 80 do
		local x, z = rng:NextNumber(-half, half), rng:NextNumber(-half, half)
		local p = Vector3.new(x, 0, z)
		if
			table.find(L.FallenTreeBiomes, Landscape.BiomeAt(x, z))
			and not Landscape.IsNearGameplay(p, 8)
			and not Landscape.IsOnFeature(p, 4, true)
			and Landscape.WaterDistance(x, z) > 10
		then
			return Vector3.new(x, groundY(x, z), z)
		end
	end
	return nil
end

local function spawnRandomLog()
	local p = logSpot()
	if p then
		createLog(p, true)
	end
end

createLog = function(pos: Vector3, respawns: boolean): Model
	local model = Instance.new("Model")
	model.Name = "FallenTree"
	model.PrimaryPart = buildLog(model, pos)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Gather lumber"
	prompt.ObjectText = "Fallen tree (no axe needed)"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = model.PrimaryPart
	model.Parent = logsFolder
	if respawns then
		logCount += 1
	end

	prompt.Triggered:Connect(function(player: Player)
		if not prompt.Enabled then
			return
		end
		local root = canStart(player)
		if not root then
			return
		end
		prompt.Enabled = false -- kept for you while you work
		local character = player.Character
		local seconds = actionSeconds(L.FallenTreeSeconds)
		startAction(player, "Haul", 2.6, model.PrimaryPart.Position, "Gathering lumber", seconds)
		Notify.Send(player, "Gathering lumber... walk away to stop.", "info")
		local done = runAction(player, seconds, 2.6, function()
			return model.Parent ~= nil
		end)
		stopAction(player, character)
		if not done then
			if model.Parent then
				prompt.Enabled = true
			end
			return
		end
		model:Destroy()
		giveLumber(player, L.FallenTreeYield, "from the fallen tree")
		if respawns then
			logCount -= 1
			task.delay(L.FallenTreeRespawnSeconds, spawnRandomLog)
		end
	end)
	return model
end

-- Admin console: a fallen tree at a spot (gone for good once used).
function LumberService.AdminSpawnLog(position: Vector3): Model
	return createLog(Vector3.new(position.X, groundY(position.X, position.Z), position.Z), false)
end

-- Admin console: top the map back up to FallenTreeCount logs now.
function LumberService.RefillLogs(): number
	local n = 0
	while logCount < L.FallenTreeCount do
		local before = logCount
		spawnRandomLog()
		if logCount == before then
			break
		end
		n += 1
	end
	return n
end

-- For the admin console's Travel tab: one of the fallen trees.
function LumberService.FirstLog(): Vector3?
	for _, model in logsFolder:GetChildren() do
		if model:IsA("Model") and model.PrimaryPart then
			return model.PrimaryPart.Position + Vector3.new(0, 0, 6)
		end
	end
	return nil
end

---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Trees placed by hand in Studio
---------------------------------------------------------------------------

-- World-space box around a part, as (min, max).
local function partExtents(part: BasePart): (Vector3, Vector3)
	local cf, half = part.CFrame, part.Size / 2
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	local extent = Vector3.new(
		math.abs(r.X) * half.X + math.abs(u.X) * half.Y + math.abs(l.X) * half.Z,
		math.abs(r.Y) * half.X + math.abs(u.Y) * half.Y + math.abs(l.Y) * half.Z,
		math.abs(r.Z) * half.X + math.abs(u.Z) * half.Y + math.abs(l.Z) * half.Z
	)
	return cf.Position - extent, cf.Position + extent
end

local function boxOf(parts: { BasePart }): (Vector3, Vector3)
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, part in parts do
		local a, b = partExtents(part)
		lo, hi = lo:Min(a), hi:Max(b)
	end
	return lo, hi
end

-- Make one hand-placed tree choppable: tag it and measure its trunk (stored as
-- attributes, see TreeShape). The trunk is a part with "trunk" in its name if
-- there is one, otherwise the thinnest part that stands up from the bottom of
-- the tree. Every part is anchored so nothing falls off when the game starts.
local function setUpCustomTree(tree: Model): boolean
	local parts: { BasePart } = {}
	local named: BasePart? = nil
	for _, d in tree:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
			d.Anchored = true
			if not named and string.find(string.lower(d.Name), "trunk") then
				named = d
			end
		end
	end
	if #parts == 0 then
		return false
	end
	local treeLo, treeHi = boxOf(parts)
	local treeHeight = treeHi.Y - treeLo.Y
	local trunk = named
	if not trunk then
		local bestWidth = math.huge
		for _, part in parts do
			local lo, hi = partExtents(part)
			local width = math.min(hi.X - lo.X, hi.Z - lo.Z)
			if lo.Y - treeLo.Y < 3 and hi.Y - lo.Y >= treeHeight * 0.25 and width < bestWidth then
				trunk, bestWidth = part, width
			end
		end
	end
	local lo, hi = treeLo, treeHi
	local radius
	if trunk then
		lo, hi = partExtents(trunk)
		radius = math.clamp(math.min(hi.X - lo.X, hi.Z - lo.Z) / 2, 0.5, 2)
	else
		radius = math.clamp(math.min(hi.X - lo.X, hi.Z - lo.Z) * 0.08, 0.6, 2)
	end
	local x, z = (lo.X + hi.X) / 2, (lo.Z + hi.Z) / 2
	-- Trees are often sunk a little into the ground: cut where the ground is.
	local bottom = treeLo.Y
	local ground = groundY(x, z)
	if ground > bottom and ground < treeHi.Y - 2 then
		bottom = ground
	end
	if not tree.PrimaryPart then
		tree.PrimaryPart = trunk or parts[1]
	end
	tree:SetAttribute("TreeKind", tree:GetAttribute("TreeKind") or "Custom")
	tree:SetAttribute("TrunkBase", Vector3.new(x, bottom, z))
	tree:SetAttribute("TrunkRadius", radius)
	tree:SetAttribute("TrunkHeight", math.max(treeHi.Y - bottom, 4))
	CollectionService:AddTag(tree, L.TreeTag)
	return true
end

-- Every tree in Workspace > ChoppableTrees (Config.Lumber.CustomTreeFolder).
-- Each child is one tree: a Model, or a single part/mesh (wrapped in a Model
-- here). Folders inside it are searched too, so trees can be grouped.
local function setUpCustomTrees(): number
	local folder = Workspace:FindFirstChild(L.CustomTreeFolder)
	if not folder then
		return 0
	end
	local count = 0
	local function visit(container: Instance)
		for _, child in container:GetChildren() do
			if child:IsA("Folder") then
				visit(child)
			elseif child:IsA("Model") then
				if setUpCustomTree(child) then
					count += 1
				end
			elseif child:IsA("BasePart") then
				local model = Instance.new("Model")
				model.Name = child.Name
				model.Parent = container
				child.Parent = model
				if setUpCustomTree(model) then
					count += 1
				end
			end
		end
	end
	visit(folder)
	print(`[Lumber] {count} hand-placed trees in Workspace > {L.CustomTreeFolder} can be chopped.`)
	return count
end

function LumberService.Init()
	logsFolder = Instance.new("Folder")
	logsFolder.Name = "LumberNodes"
	logsFolder.Parent = Workspace
	choppedFolder = Instance.new("Folder")
	choppedFolder.Name = "ChoppedTrees"
	choppedFolder.Parent = ServerStorage

	LumberService.RefillLogs()
	setUpCustomTrees()

	local remote = Remotes:WaitForChild("LumberAction") :: RemoteEvent
	remote.OnServerEvent:Connect(function(player: Player, action: any, tree: any)
		if action == "Chop" and typeof(tree) == "Instance" and tree:IsA("Model") then
			chop(player, tree)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		for _, state in trees do
			if state.Chopper == player then
				state.Chopper = nil
			end
		end
	end)
end

return LumberService
