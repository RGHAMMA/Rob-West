--[[
	GearService: non-weapon gear. For now that's the pickaxe.

	  Pickaxe - needed to mine gold rocks (ResourceService checks Has()).
	            Settlers get one free when they join. Everyone else buys one
	            at the counter in front of the General Store in town.
	            It's a Tool with the attribute Item = "Pickaxe" (no "Weapon"
	            attribute, so the weapon scripts ignore it). It isn't lost on
	            death. Saved by SaveService.

	Init() is called by ResourceService.Init().
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)

local P = Config.Pickaxe

local GearService = {}

local hasPickaxe: { [Player]: boolean } = {}

local WOOD = Color3.fromRGB(120, 85, 50)
local IRON = Color3.fromRGB(95, 95, 100)

local function makePickaxeTool(): Tool
	local tool = Instance.new("Tool")
	tool.Name = P.DisplayName
	tool.ToolTip = "Mine gold rocks"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("Item", "Pickaxe")

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.3, 3, 0.3)
	handle.Color = WOOD
	handle.Material = Enum.Material.Wood
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(2.2, 0.35, 0.35)
	head.Color = IRON
	head.Material = Enum.Material.Metal
	head.CanCollide = false
	head.Massless = true
	head.CFrame = handle.CFrame * CFrame.new(0, 1.35, 0)
	head.Parent = tool
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = head
	weld.Parent = head

	-- hold it near the bottom of the shaft, head up
	tool.Grip = CFrame.new(0, -1, 0)
	return tool
end

local function removeTools(player: Player)
	for _, container in { player:FindFirstChild("StarterGear"), player:FindFirstChildOfClass("Backpack"), player.Character } do
		if container then
			for _, tool in container:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("Item") == "Pickaxe" then
					tool:Destroy()
				end
			end
		end
	end
end

function GearService.Has(player: Player): boolean
	return hasPickaxe[player] == true
end

-- Gives a pickaxe (in StarterGear so it comes back after respawning, and in
-- the backpack now). Returns false if they already have one.
function GearService.Give(player: Player): boolean
	if hasPickaxe[player] then
		return false
	end
	hasPickaxe[player] = true
	player:SetAttribute("HasPickaxe", true)
	local starterGear = player:FindFirstChild("StarterGear")
	if starterGear then
		makePickaxeTool().Parent = starterGear
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		makePickaxeTool().Parent = backpack
	end
	return true
end

-- Admin console: take the pickaxe away (to test mining without one).
function GearService.Take(player: Player)
	hasPickaxe[player] = nil
	player:SetAttribute("HasPickaxe", false)
	removeTools(player)
end

-- Where the pickaxe counter is (for the admin console's Travel tab).
function GearService.ShopPosition(): Vector3
	local a = math.rad(P.ShopAngleDegrees)
	return Vector3.new(math.cos(a), 0, math.sin(a)) * P.ShopDistance
end

local function buildShop()
	local folder = Instance.new("Folder")
	folder.Name = "PickaxeShop"
	folder.Parent = Workspace
	local pos = GearService.ShopPosition()
	local counter = Parts.Block({
		Name = "PickaxeCounter",
		Size = Vector3.new(6, 3.5, 3),
		CFrame = CFrame.lookAt(pos + Vector3.new(0, 1.75, 0), Vector3.new(0, 1.75, 0)),
		Color = Color3.fromRGB(150, 110, 65),
		Material = Enum.Material.WoodPlanks,
		Parent = folder,
	})
	-- a pickaxe leaning on the counter
	Parts.Block({
		Name = "DisplayShaft",
		Size = Vector3.new(0.3, 3, 0.3),
		CFrame = counter.CFrame * CFrame.new(2.2, 1.2, -1.7) * CFrame.Angles(0, 0, math.rad(15)),
		Color = WOOD,
		Material = Enum.Material.Wood,
		CanCollide = false,
		Parent = folder,
	})
	Parts.Label(counter, "Pickaxes", Color3.fromRGB(255, 235, 200), 80, 4)

	local prompt = FilteredPrompt.Make(counter, "BuyPickaxe", "Buy pickaxe", "Anyone", 0.5)
	prompt.ObjectText = Inventory.CostText(P.Cost)
	prompt.Triggered:Connect(function(player: Player)
		if hasPickaxe[player] then
			Notify.Send(player, "You already have a pickaxe.", "error")
			return
		end
		if not Inventory.Spend(player, P.Cost) then
			Notify.Send(player, `A pickaxe costs {Inventory.CostText(P.Cost)}. Pick up gold pieces along the river to afford one.`, "error")
			return
		end
		GearService.Give(player)
		Notify.Send(player, "You bought a pickaxe! Now you can mine gold rocks.", "gain")
	end)
end

local function watchPlayer(player: Player)
	local function onFaction()
		local faction = player:GetAttribute("Faction")
		if faction and P.FreeFor[faction] and not hasPickaxe[player] then
			GearService.Give(player)
			Notify.Send(player, "Settlers start with a pickaxe. Use it on gold rocks.", "gain")
		end
	end
	player:GetAttributeChangedSignal("Faction"):Connect(onFaction)
	-- StarterGear may arrive a moment after the faction, so make sure the tool is there
	player.ChildAdded:Connect(function(child)
		if child.Name == "StarterGear" and hasPickaxe[player] and not child:FindFirstChild(P.DisplayName) then
			makePickaxeTool().Parent = child
		end
	end)
	onFaction()
end

function GearService.Init()
	buildShop()
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		-- deferred so the save system can read it first
		task.defer(function()
			hasPickaxe[player] = nil
		end)
	end)
end

return GearService
