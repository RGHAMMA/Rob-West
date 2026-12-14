--[[
	LumberControls: the "Chop tree" prompt.

	There are thousands of trees, so instead of a prompt on every one, this
	puts one prompt (made on your own computer) on the nearest tree while you
	own an axe and are on foot. Pressing it asks the server (LumberService) to
	chop that tree; the server checks everything. Fallen trees in the desert
	and sagebrush have their own prompts from the server.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage.Shared.Config)
local TreeShape = require(ReplicatedStorage.Shared.TreeShape)

local L = Config.Lumber
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local LumberControls = {}

local function ownsAxe(): boolean
	local owned = player:GetAttribute("OwnedWeapons")
	if typeof(owned) ~= "string" then
		return false
	end
	return table.find(string.split(owned, ","), L.ToolWeapon) ~= nil
end

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude

local function isTree(model: Model): boolean
	return CollectionService:HasTag(model, L.TreeTag)
end

-- The part the tree's trunk is (MapBuilder trees: "Trunk"; hand-placed trees:
-- their PrimaryPart, or any part of theirs that has streamed in).
local function trunkOf(tree: Model): BasePart?
	local trunk = tree:FindFirstChild("Trunk") or tree.PrimaryPart
	if trunk and trunk:IsA("BasePart") then
		return trunk
	end
	return tree:FindFirstChildWhichIsA("BasePart", true)
end

-- Hand-placed trees (Workspace > ChoppableTrees). Store meshes often can't be
-- found by a part search (CanQuery off), so these are checked from a list by
-- the trunk position the server measured.
local customTrees: { [Model]: boolean } = {}
local function trackTree(tree: Instance)
	if tree:IsA("Model") and tree:GetAttribute("TrunkBase") ~= nil then
		customTrees[tree] = true
	end
end
for _, tree in CollectionService:GetTagged(L.TreeTag) do
	trackTree(tree)
end
CollectionService:GetInstanceAddedSignal(L.TreeTag):Connect(trackTree)
CollectionService:GetInstanceRemovedSignal(L.TreeTag):Connect(function(tree)
	customTrees[tree :: Model] = nil
end)

-- The nearest choppable tree's trunk within reach, if any.
local function nearestTree(root: BasePart): (Model?, BasePart?)
	overlap.FilterDescendantsInstances = { player.Character :: Instance }
	local best, bestTrunk, bestDistance = nil, nil, math.huge
	local seen: { [Model]: boolean } = {}
	local candidates: { Model } = {}
	for _, part in Workspace:GetPartBoundsInRadius(root.Position, L.ChopReach + 2, overlap) do
		local model = TreeShape.TreeOf(part, isTree)
		if model and not seen[model] then
			seen[model] = true
			table.insert(candidates, model)
		end
	end
	for model in customTrees do
		local base = model:GetAttribute("TrunkBase")
		local near = typeof(base) ~= "Vector3" or ((base :: Vector3) - root.Position).Magnitude < L.ChopReach + 12
		if near and not seen[model] and model:IsDescendantOf(Workspace) then
			seen[model] = true
			table.insert(candidates, model)
		end
	end
	for _, model in candidates do
		if not model:GetAttribute("Felled") then -- not falling or lying on the ground
			local trunk = trunkOf(model)
			if trunk then
				local base, radius = TreeShape.Trunk(model, trunk)
				local flat = (base - root.Position) * Vector3.new(1, 0, 1)
				local d = flat.Magnitude - radius
				if d < bestDistance then
					best, bestTrunk, bestDistance = model, trunk, d
				end
			end
		end
	end
	if best and bestDistance <= L.ChopReach then
		return best, bestTrunk
	end
	return nil, nil
end

function LumberControls.Start()
	local attachment = Instance.new("Attachment")
	attachment.Name = "ChopPromptSpot"
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ChopPrompt"
	prompt.ActionText = "Chop tree"
	prompt.ObjectText = `Tree ({L.ChopYield} lumber)`
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = L.ChopReach + 2
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = attachment

	local target: Model? = nil
	local felledWatch: RBXScriptConnection? = nil
	local function hidePrompt()
		target = nil
		prompt.Enabled = false
		attachment.Parent = nil
		if felledWatch then
			felledWatch:Disconnect()
			felledWatch = nil
		end
	end
	prompt.Triggered:Connect(function()
		if target then
			Remotes.LumberAction:FireServer("Chop", target)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(0.25)
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local tree, trunk = nil, nil
			if
				root
				and character
				and player:GetAttribute("Faction")
				and not character:GetAttribute("Mounted")
				and not character:GetAttribute("GatherAction")
				and ownsAxe()
			then
				tree, trunk = nearestTree(root)
			end
			if tree and trunk then
				if target ~= tree then
					-- hide the prompt the moment this tree starts to fall, not on the next check
					if felledWatch then
						felledWatch:Disconnect()
					end
					felledWatch = tree:GetAttributeChangedSignal("Felled"):Connect(function()
						if tree:GetAttribute("Felled") then
							hidePrompt()
						end
					end)
				end
				target = tree
				if attachment.Parent ~= trunk then
					attachment.Parent = trunk
				end
				-- about waist height on the side facing you
				local base, radius = TreeShape.Trunk(tree, trunk)
				local flat = (root.Position - base) * Vector3.new(1, 0, 1)
				local side = if flat.Magnitude > 0.1 then flat.Unit else Vector3.zero
				attachment.WorldPosition = base + Vector3.new(0, 3, 0) + side * radius
				prompt.Enabled = true
			else
				hidePrompt()
			end
		end
	end)
end

return LumberControls
