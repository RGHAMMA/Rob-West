--[[
	MineService: gold mines, the new way to get gold passively.

	Two hilly diggings sit next to Settler Valley (Config.Mines.Areas, shapes in
	Landscape.MinePlots). Each has a few mine plots cut into the hillside.

	  - Buy: hold E on a plot's "for sale" sign (Config.Mines.Cost).
	    Max Config.Mines.MaxPerPlayer mines per player.
	  - Your mine digs Config.Mines.GoldPerTick gold every TickSeconds while
	    you're in the server, up to StorageCap. Hold E at it to collect.
	  - Claim jumping: someone from another faction can hold F at your mine for
	    JumpHoldSeconds to take it over (and whatever gold is stored in it).
	    Anyone can go there, but the Settlers live right next door, so it's
	    easiest for them to hold.
	  - When you leave, your mine goes back up for sale and you keep a free
	    "mine credit" (saved), so next time buying a mine costs nothing.

	Init() is called by ResourceService.Init().
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)

local M = Config.Mines

local MineService = {}

type Mine = {
	Plot: any, -- an entry of Landscape.MinePlots
	Key: string,
	Model: Model,
	Owner: Player?,
	Stored: number,
	Building: Model?,
	Sign: BasePart,
	BuyPrompt: ProximityPrompt,
	CollectPrompt: ProximityPrompt,
	JumpPrompt: ProximityPrompt,
}

local mines: { Mine } = {}
local folder: Folder

local WOOD = Color3.fromRGB(110, 80, 50)
local DARK_WOOD = Color3.fromRGB(70, 50, 32)

local function countOwned(player: Player): number
	local n = 0
	for _, mine in mines do
		if mine.Owner == player then
			n += 1
		end
	end
	return n
end

local function groundAt(p: Vector3): number
	return Landscape.GroundY(p.X, p.Z)
end

local function refresh(mine: Mine)
	local label = mine.Sign:FindFirstChildOfClass("BillboardGui")
	local text = label and label:FindFirstChildOfClass("TextLabel")
	if mine.Owner then
		local faction = mine.Owner:GetAttribute("Faction")
		if text then
			text.Text = `{mine.Owner.DisplayName}'s mine ({faction or "?"})\n{mine.Stored}/{M.StorageCap} gold`
		end
		mine.Model:SetAttribute("OwnerUserId", mine.Owner.UserId)
		mine.Model:SetAttribute("Stored", mine.Stored)
		mine.BuyPrompt:SetAttribute("Active", false)
		mine.CollectPrompt:SetAttribute("Active", true)
		mine.CollectPrompt.ObjectText = `{mine.Stored} gold stored`
		mine.JumpPrompt:SetAttribute("Active", true)
	else
		if text then
			text.Text = `Mine claim for sale\n{Inventory.CostText(M.Cost)}`
		end
		mine.Model:SetAttribute("OwnerUserId", nil)
		mine.Model:SetAttribute("Stored", 0)
		mine.BuyPrompt:SetAttribute("Active", true)
		mine.CollectPrompt:SetAttribute("Active", false)
		mine.JumpPrompt:SetAttribute("Active", false)
	end
	-- each player's screen shows only the prompts meant for them (see PromptFilter)
	for _, prompt in { mine.BuyPrompt, mine.CollectPrompt, mine.JumpPrompt } do
		prompt:SetAttribute("OwnerUserId", if mine.Owner then mine.Owner.UserId else nil)
		prompt:SetAttribute("OwnerFaction", if mine.Owner then mine.Owner:GetAttribute("Faction") else nil)
	end
end

-- The mine entrance: a timber frame in the hillside, a dark shaft and an ore cart.
local function buildEntrance(mine: Mine)
	if mine.Building then
		mine.Building:Destroy()
	end
	local plot = mine.Plot
	local building = Instance.new("Model")
	building.Name = "MineEntrance"
	local back = plot.Position + plot.Facing * (M.PlotRadius - 2)
	local y = groundAt(back)
	local cf = CFrame.lookAt(Vector3.new(back.X, y, back.Z), Vector3.new(back.X, y, back.Z) - plot.Facing)
	Parts.Block({
		Name = "Shaft",
		Size = Vector3.new(7, 8, 6),
		CFrame = cf * CFrame.new(0, 4, 3),
		Color = Color3.fromRGB(20, 18, 16),
		Material = Enum.Material.Slate,
		Parent = building,
	})
	for _, side in { -1, 1 } do
		Parts.Block({
			Name = "Post",
			Size = Vector3.new(0.9, 9, 0.9),
			CFrame = cf * CFrame.new(side * 3.9, 4.5, 0),
			Color = WOOD,
			Material = Enum.Material.Wood,
			Parent = building,
		})
	end
	Parts.Block({
		Name = "Lintel",
		Size = Vector3.new(9.6, 1, 1.1),
		CFrame = cf * CFrame.new(0, 9.2, 0),
		Color = WOOD,
		Material = Enum.Material.Wood,
		Parent = building,
	})
	-- ore cart on a short bit of track
	for _, side in { -1, 1 } do
		Parts.Block({
			Name = "CartRail",
			Size = Vector3.new(0.3, 0.3, 8),
			CFrame = cf * CFrame.new(side * 1.2, 0.15, -3),
			Color = Color3.fromRGB(90, 90, 95),
			Material = Enum.Material.Metal,
			CanCollide = false,
			Parent = building,
		})
	end
	Parts.Block({
		Name = "OreCart",
		Size = Vector3.new(3.4, 2, 4),
		CFrame = cf * CFrame.new(0, 1.3, -4),
		Color = DARK_WOOD,
		Material = Enum.Material.WoodPlanks,
		Parent = building,
	})
	Parts.Block({
		Name = "Ore",
		Size = Vector3.new(3, 0.6, 3.6),
		CFrame = cf * CFrame.new(0, 2.4, -4),
		Color = Config.ResourceInfo.Gold.Color,
		Material = Enum.Material.Slate,
		Parent = building,
	})
	building.Parent = mine.Model
	mine.Building = building
end

local function release(mine: Mine)
	mine.Owner = nil
	mine.Stored = 0
	if mine.Building then
		mine.Building:Destroy()
		mine.Building = nil
	end
	refresh(mine)
end

local function giveTo(mine: Mine, player: Player)
	mine.Owner = player
	mine.Stored = 0
	buildEntrance(mine)
	refresh(mine)
end

local function canAct(player: Player): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	return player:GetAttribute("Faction") ~= nil and humanoid ~= nil and humanoid.Health > 0
end

local function buy(mine: Mine, player: Player)
	if mine.Owner or not canAct(player) then
		return
	end
	if countOwned(player) >= M.MaxPerPlayer then
		Notify.Send(player, `You can own {M.MaxPerPlayer} mines at most.`, "error")
		return
	end
	local credits = player:GetAttribute("MineCredits") or 0
	if credits > 0 then
		player:SetAttribute("MineCredits", credits - 1)
	elseif not Inventory.Spend(player, M.Cost) then
		Notify.Send(player, `A mine costs {Inventory.CostText(M.Cost)}.`, "error")
		return
	end
	giveTo(mine, player)
	Notify.Send(player, "You own this mine now! It digs gold while you're in the server. Come back to collect it.", "gain")
end

local function collect(mine: Mine, player: Player)
	if mine.Owner ~= player or not canAct(player) then
		return
	end
	if mine.Stored <= 0 then
		Notify.Send(player, "Nothing dug up yet. Check back soon.", "error")
		return
	end
	local amount = mine.Stored
	mine.Stored = 0
	Inventory.Add(player, "Gold", amount)
	Notify.Send(player, `+{amount} Gold from your mine`, "gain")
	refresh(mine)
end

local function jump(mine: Mine, player: Player)
	local owner = mine.Owner
	if not owner or owner == player or not canAct(player) then
		return
	end
	if owner:GetAttribute("Faction") == player:GetAttribute("Faction") then
		Notify.Send(player, "That mine belongs to your own faction.", "error")
		return
	end
	if countOwned(player) >= M.MaxPerPlayer then
		Notify.Send(player, `You can own {M.MaxPerPlayer} mines at most.`, "error")
		return
	end
	local loot = math.floor(mine.Stored * M.JumpLootFraction)
	giveTo(mine, player)
	if loot > 0 then
		Inventory.Add(player, "Gold", loot)
	end
	Notify.Send(player, `You jumped {owner.DisplayName}'s claim! The mine is yours{if loot > 0 then ` and so is the {loot} gold in it` else ""}.`, "gain")
	Notify.Send(owner, `{player.DisplayName} jumped your claim at the {mine.Plot.AreaName}!`, "error")
end

local function buildPlot(plot): Mine
	local model = Instance.new("Model")
	model.Name = `Mine_{plot.Area}_{plot.Index}`
	model:SetAttribute("MineArea", plot.Area)
	local front = plot.Position - plot.Facing * (M.PlotRadius - 2)
	local sign = Parts.Post(Vector3.new(front.X, groundAt(front), front.Z), 0.35, 5, {
		Name = "MineSign",
		Color = WOOD,
		Material = Enum.Material.Wood,
		Parent = model,
	})
	Parts.Label(sign, "", Color3.fromRGB(255, 225, 140), 90, 4)
	local mine: Mine = {
		Plot = plot,
		Key = model.Name,
		Model = model,
		Owner = nil,
		Stored = 0,
		Building = nil,
		Sign = sign,
		BuyPrompt = FilteredPrompt.Make(sign, "BuyMine", "Buy mine", "Anyone", 1),
		CollectPrompt = FilteredPrompt.Make(sign, "CollectMine", "Collect gold", "Owner", 0.5),
		JumpPrompt = FilteredPrompt.Make(sign, "JumpMine", "Jump claim", "OtherFaction", M.JumpHoldSeconds, Enum.KeyCode.F),
	}
	mine.BuyPrompt.ObjectText = Inventory.CostText(M.Cost)
	mine.JumpPrompt.ObjectText = "Take this mine"
	mine.BuyPrompt.Triggered:Connect(function(player)
		buy(mine, player)
	end)
	mine.CollectPrompt.Triggered:Connect(function(player)
		collect(mine, player)
	end)
	mine.JumpPrompt.Triggered:Connect(function(player)
		jump(mine, player)
	end)
	model.Parent = folder
	refresh(mine)
	return mine
end

-- How many mines the player owns right now (for saving as credits).
function MineService.CountOwned(player: Player): number
	return countOwned(player)
end

-- Admin console: give the player the nearest free mine (free of charge).
function MineService.AdminGiveNearest(player: Player, position: Vector3): (boolean, string)
	local best, bestD = nil, math.huge
	for _, mine in mines do
		if not mine.Owner then
			local d = (mine.Plot.Position - position).Magnitude
			if d < bestD then
				best, bestD = mine, d
			end
		end
	end
	if not best then
		return false, "Every mine is owned. Type 'mine release' to free yours."
	end
	giveTo(best, player)
	return true, `You own a mine at the {best.Plot.AreaName} now. Type 'tp {best.Plot.Area}' to go there.`
end

-- Admin console: fill your mines' storage to the cap.
function MineService.AdminFill(player: Player): number
	local n = 0
	for _, mine in mines do
		if mine.Owner == player then
			mine.Stored = M.StorageCap
			refresh(mine)
			n += 1
		end
	end
	return n
end

-- Admin console: put your mines back up for sale.
function MineService.AdminRelease(player: Player): number
	local n = 0
	for _, mine in mines do
		if mine.Owner == player then
			release(mine)
			n += 1
		end
	end
	return n
end

function MineService.Init()
	folder = Instance.new("Folder")
	folder.Name = "Mines"
	folder.Parent = Workspace
	for _, plot in Landscape.MinePlots do
		table.insert(mines, buildPlot(plot))
	end

	Players.PlayerRemoving:Connect(function(player)
		-- deferred so the save system can count the player's mines first
		task.defer(function()
			for _, mine in mines do
				if mine.Owner == player then
					release(mine)
				end
			end
		end)
	end)

	task.spawn(function()
		while true do
			task.wait(M.TickSeconds)
			for _, mine in mines do
				if mine.Owner and mine.Owner.Parent and mine.Stored < M.StorageCap then
					mine.Stored = math.min(M.StorageCap, mine.Stored + M.GoldPerTick)
					refresh(mine)
				end
			end
		end
	end)
end

return MineService
