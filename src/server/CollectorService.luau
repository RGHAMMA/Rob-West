--[[
	CollectorService: passive resource collectors (design doc section 3).

	  - Anyone can place a collector on a free node, in any area:
	      game trail -> trap line. (Gold rocks no longer take collectors:
	      passive gold comes from mines now, see MineService.)
	  - Outlaws build a toll booth in the Outlaw Badlands for passive gunpowder.
	  - Collectors fill up over time; the owner walks up and presses Collect.
	  - Players from OTHER factions can plant dynamite on them. On contested
	    rich nodes in no-man's-land, anyone but the owner can.
	  - A blown-up collector becomes wreckage. The attacker takes half of what
	    was stored. The owner can repair it for 25% of the cost, or for free
	    after 10 minutes if it was bought with Robux.
	  - Settler collectors are tougher: they take 2 dynamite.

	Prompt visibility (who sees "Collect", "Plant dynamite", "Repair") is
	filtered on each player's screen by PromptFilter.luau on the client,
	using the attributes set on each prompt here. The server re-checks everything.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local WeaponSounds = require(ReplicatedStorage.Shared.WeaponSounds)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local ResourceService = require(script.Parent.ResourceService)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local NitroService = require(script.Parent.NitroService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local C = Config.Collectors

local CollectorService = {}

-- Fired as (attacker: Player, owner: Player) when a collector or toll booth is
-- wrecked. The wanted-level system will listen to this.
local destroyedEvent = Instance.new("BindableEvent")
CollectorService.Destroyed = destroyedEvent.Event

type Collector = {
	Owner: Player,
	OwnerFaction: string,
	Resource: string,
	Kind: string, -- "Collector" or "TollBooth"
	Rich: boolean,
	Contested: boolean,
	Robux: boolean,
	Node: Model?,
	Model: Model,
	Body: BasePart,
	Label: TextLabel,
	Stored: number,
	Wrecked: boolean,
	WreckedAt: number,
	HitsLeft: number,
	Fused: boolean,
	Prompts: { [string]: ProximityPrompt },
}

local collectors: { Collector } = {}
local folder: Folder
local pendingRobuxNode: { [Player]: Model } = {}
local processedReceipts: { [string]: boolean } = {}


---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function countFor(player: Player): number
	local n = 0
	for _, c in collectors do
		if c.Owner == player then
			n += 1
		end
	end
	return n
end

local function repairCost(): { [string]: number }
	local cost = {}
	for resource, amount in C.Cost do
		cost[resource] = math.ceil(amount * C.RepairFraction)
	end
	return cost
end

local function maxHits(faction: string): number
	return if faction == "Settlers" then C.SettlerDynamiteHits else 1
end

local function makePrompt(parent: BasePart, name: string, actionText: string, audience: string, hold: number, key: Enum.KeyCode?): ProximityPrompt
	return FilteredPrompt.Make(parent, name, actionText, audience, hold, key)
end

local function setPromptOwner(prompt: ProximityPrompt, c: Collector)
	prompt:SetAttribute("OwnerUserId", c.Owner.UserId)
	prompt:SetAttribute("OwnerFaction", c.OwnerFaction)
	prompt:SetAttribute("Contested", c.Contested)
end

local function refreshLabel(c: Collector)
	local name = if c.Kind == "TollBooth" then "Toll Booth" elseif c.Resource == "Meat" then "Trap" else `{Config.ResourceInfo[c.Resource].DisplayName} Collector`
	if c.Wrecked then
		c.Label.Text = `{c.Owner.DisplayName}'s {name}\n(WRECKED)`
		c.Label.TextColor3 = Color3.fromRGB(255, 120, 100)
	else
		c.Label.Text = `{c.Owner.DisplayName}'s {name}\n{c.Stored}/{C.StorageCap} stored`
		c.Label.TextColor3 = Config.Factions[c.OwnerFaction].Color:Lerp(Color3.new(1, 1, 1), 0.4)
	end
end

local function refreshPrompts(c: Collector)
	c.Prompts.Collect:SetAttribute("Active", not c.Wrecked)
	c.Prompts.Dynamite:SetAttribute("Active", not c.Wrecked and not c.Fused)
	c.Prompts.Repair:SetAttribute("Active", c.Wrecked)
	local cost = repairCost()
	c.Prompts.Repair.ObjectText = if c.Robux then "Free after 10 min (Robux)" else Inventory.CostText(cost)
end

local function setWreckLook(c: Collector, wrecked: boolean)
	for _, part in c.Model:GetDescendants() do
		if part:IsA("BasePart") then
			if part:GetAttribute("OriginalColor") == nil then
				part:SetAttribute("OriginalColor", part.Color)
			end
			part.Color = if wrecked then Color3.fromRGB(45, 40, 38) else part:GetAttribute("OriginalColor")
		end
	end
	local smoke = c.Body:FindFirstChild("WreckSmoke")
	if wrecked and not smoke then
		local s = Instance.new("Smoke")
		s.Name = "WreckSmoke"
		s.Color = Color3.fromRGB(60, 60, 60)
		s.RiseVelocity = 4
		s.Size = 3
		s.Parent = c.Body
	elseif not wrecked and smoke then
		smoke:Destroy()
	end
end

---------------------------------------------------------------------------
-- Building the models
---------------------------------------------------------------------------

local function buildCollectorModel(resource: string, faction: string, cf: CFrame): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = resource .. "Collector"
	local factionColor = Config.Factions[faction].Color
	local body = Parts.Block({
		Name = "Body",
		Size = Vector3.new(4, 4, 4),
		CFrame = cf * CFrame.new(0, 2, 0),
		Color = Color3.fromRGB(110, 80, 50),
		Material = Enum.Material.WoodPlanks,
		Parent = model,
	})
	Parts.Block({
		Name = "Trim",
		Size = Vector3.new(4.2, 0.6, 4.2),
		CFrame = cf * CFrame.new(0, 4.2, 0),
		Color = factionColor,
		Parent = model,
	})
	Parts.Block({
		Name = "Hopper",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * 2.2,
		CFrame = cf * CFrame.new(0, 5.4, 0),
		Color = Config.ResourceInfo[resource].Color,
		Material = if resource == "Gold" then Enum.Material.Metal else Enum.Material.Fabric,
		Parent = model,
	})
	model.PrimaryPart = body
	return model, body
end

local function buildTollBoothModel(faction: string, cf: CFrame): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "TollBooth"
	local factionColor = Config.Factions[faction].Color
	local body = Parts.Block({
		Name = "Booth",
		Size = Vector3.new(5, 7, 5),
		CFrame = cf * CFrame.new(0, 3.5, 0),
		Color = Color3.fromRGB(120, 85, 55),
		Material = Enum.Material.WoodPlanks,
		Parent = model,
	})
	Parts.Block({
		Name = "Roof",
		Size = Vector3.new(6.5, 0.6, 6.5),
		CFrame = cf * CFrame.new(0, 7.3, 0),
		Color = factionColor,
		Parent = model,
	})
	Parts.Post((cf * CFrame.new(4, 0, 0)).Position, 0.3, 3.5, {
		Name = "GatePost",
		Color = Color3.fromRGB(90, 65, 40),
		Parent = model,
	})
	Parts.Block({
		Name = "GateArm",
		Size = Vector3.new(10, 0.4, 0.4),
		CFrame = cf * CFrame.new(9, 3.3, 0),
		Color = Color3.fromRGB(230, 60, 50),
		Parent = model,
	})
	model.PrimaryPart = body
	return model, body
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

local onCollect, onPlantDynamite, onRepair, hurtPlayersNear

local function createCollector(owner: Player, kind: string, resource: string, cf: CFrame, node: Model?, robux: boolean)
	local faction = owner:GetAttribute("Faction")
	local rich = node ~= nil and node:GetAttribute("Rich") == true
	local model, body
	if kind == "TollBooth" then
		model, body = buildTollBoothModel(faction, cf)
	else
		model, body = buildCollectorModel(resource, faction, cf)
	end

	local labelGui = Parts.Label(body, "", Color3.new(1, 1, 1), 80, 6)
	labelGui.Size = UDim2.fromOffset(240, 60)

	local c: Collector = {
		Owner = owner,
		OwnerFaction = faction,
		Resource = resource,
		Kind = kind,
		Rich = rich,
		Contested = rich, -- rich no-man's-land nodes can't be protected by any faction
		Robux = robux,
		Node = node,
		Model = model,
		Body = body,
		Label = labelGui:FindFirstChildOfClass("TextLabel") :: TextLabel,
		Stored = 0,
		Wrecked = false,
		WreckedAt = 0,
		HitsLeft = maxHits(faction),
		Fused = false,
		Prompts = {},
	}
	c.Prompts.Collect = makePrompt(body, "CollectPrompt", "Collect", "Owner", 0.3)
	c.Prompts.Dynamite = makePrompt(body, "DynamitePrompt", "Plant dynamite", "Enemy", Config.Dynamite.PlantHoldSeconds)
	c.Prompts.Repair = makePrompt(body, "RepairPrompt", "Repair", "Owner", 1)
	for _, prompt in c.Prompts do
		setPromptOwner(prompt, c)
	end
	c.Prompts.Collect.Triggered:Connect(function(player)
		onCollect(c, player)
	end)
	c.Prompts.Dynamite.Triggered:Connect(function(player)
		onPlantDynamite(c, player)
	end)
	c.Prompts.Repair.Triggered:Connect(function(player)
		onRepair(c, player)
	end)

	model.Parent = folder
	if node then
		node:SetAttribute("Occupied", true)
		local placePrompt = node:FindFirstChild("PlaceCollectorPrompt", true)
		local robuxPrompt = node:FindFirstChild("RobuxCollectorPrompt", true)
		if placePrompt then
			placePrompt:SetAttribute("Active", false)
		end
		if robuxPrompt then
			robuxPrompt:SetAttribute("Active", false)
		end
	end
	table.insert(collectors, c)
	refreshLabel(c)
	refreshPrompts(c)
	owner:SetAttribute("Collectors", countFor(owner))
	return c
end

local function removeCollector(c: Collector)
	local index = table.find(collectors, c)
	if index then
		table.remove(collectors, index)
	end
	if c.Node then
		c.Node:SetAttribute("Occupied", false)
		for _, name in { "PlaceCollectorPrompt", "RobuxCollectorPrompt" } do
			local prompt = c.Node:FindFirstChild(name, true)
			if prompt then
				prompt:SetAttribute("Active", true)
			end
		end
	end
	c.Model:Destroy()
end

-- Gives `amount` of what a collector makes. Traps on game trails make meat and hides
-- (half each); everything else makes its one resource. Returns text like "3 Meat, 2 Hide".
local function payOut(c: Collector, player: Player, amount: number): string
	if c.Resource == "Meat" then
		local meat = math.ceil(amount / 2)
		local hide = amount - meat
		Inventory.Add(player, "Meat", meat)
		if hide > 0 then
			Inventory.Add(player, "Hide", hide)
		end
		return `{meat} Meat, {hide} Hide`
	end
	Inventory.Add(player, c.Resource, amount)
	return `{amount} {Config.ResourceInfo[c.Resource].DisplayName}`
end

onCollect = function(c: Collector, player: Player)
	if player ~= c.Owner or c.Wrecked or c.Stored <= 0 then
		return
	end
	local amount = c.Stored
	c.Stored = 0
	local text = payOut(c, player, amount)
	Notify.Send(player, `+{text} from your collector`, "gain")
	refreshLabel(c)
end

local function canAttack(c: Collector, player: Player): boolean
	local faction = player:GetAttribute("Faction")
	if not faction or player == c.Owner then
		return false
	end
	return c.Contested or faction ~= c.OwnerFaction
end

local function wreck(c: Collector, attacker: Player)
	c.Wrecked = true
	c.WreckedAt = os.clock()
	local loot = math.floor(c.Stored * C.AttackerLootFraction)
	c.Stored = 0
	local lootText = ""
	if attacker.Parent and loot > 0 then
		lootText = payOut(c, attacker, loot)
	end
	setWreckLook(c, true)
	refreshLabel(c)
	refreshPrompts(c)
	local what = if c.Kind == "TollBooth" then "toll booth" else "collector"
	if attacker.Parent then
		Notify.Send(attacker, `You wrecked {c.Owner.DisplayName}'s {what}` .. (if lootText ~= "" then ` and took {lootText}!` else "!"), "gain")
	end
	if c.Owner.Parent then
		Notify.Send(c.Owner, `{attacker.DisplayName} blew up your {what}! Go back to repair it.`, "error")
	end
	destroyedEvent:Fire(attacker, c.Owner)
end

-- Dynamite hurts every player in the blast (less damage further out).
-- Anyone carrying nitroglycerin in the blast sets that off too.
hurtPlayersNear = function(position: Vector3, planter: Player)
	local D = Config.Dynamite
	for _, other in Players:GetPlayers() do
		local character = other.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid and humanoid.Health > 0 and not Zones.IsInTown(root.Position) then
			local distance = (root.Position - position).Magnitude
			if distance <= D.BlastRadius then
				if NitroService.Get(other) > 0 then
					NitroService.Detonate(other, planter)
				else
					local falloff = 1 - 0.5 * (distance / D.BlastRadius)
					humanoid:TakeDamage(D.BlastDamage * falloff)
				end
			end
		end
	end
end

onPlantDynamite = function(c: Collector, player: Player)
	if c.Wrecked or c.Fused or not canAttack(c, player) then
		return
	end
	if Inventory.GetDynamite(player) < 1 then
		Notify.Send(player, "You don't have any dynamite.", "error")
		return
	end
	Inventory.AddDynamite(player, -1)
	c.Fused = true
	refreshPrompts(c)
	if c.Owner.Parent then
		Notify.Send(c.Owner, `Someone planted dynamite on your {if c.Kind == "TollBooth" then "toll booth" else "collector"}!`, "error")
	end
	Notify.Send(player, `Dynamite planted! Get back, it blows in {Config.Dynamite.FuseSeconds} seconds.`)

	-- A lit stick of dynamite on the collector
	local stick = Parts.Block({
		Name = "Dynamite",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.4, 0.5, 0.5),
		CFrame = c.Body.CFrame * CFrame.new(0, 0, -(c.Body.Size.Z / 2 + 0.3)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(200, 40, 40),
		CanCollide = false,
		Parent = c.Model,
	})
	local sparks = Instance.new("Sparkles")
	sparks.SparkleColor = Color3.fromRGB(255, 200, 80)
	sparks.Parent = stick

	task.delay(Config.Dynamite.FuseSeconds, function()
		stick:Destroy()
		if not c.Model.Parent then
			return
		end
		local boom = Instance.new("Explosion")
		boom.Position = c.Body.Position
		boom.BlastRadius = 8
		boom.BlastPressure = 0 -- visual only: doesn't fling or kill
		boom.DestroyJointRadiusPercent = 0
		boom.Parent = Workspace
		WeaponSounds.PlayAt(c.Body.Position, WeaponSounds.Explosion)
		hurtPlayersNear(c.Body.Position, player)

		c.Fused = false
		c.HitsLeft -= 1
		if c.HitsLeft <= 0 then
			wreck(c, player)
		else
			refreshPrompts(c)
			if player.Parent then
				Notify.Send(player, `Settler collectors are tough. {c.HitsLeft} more dynamite to wreck it.`)
			end
		end
	end)
end

onRepair = function(c: Collector, player: Player)
	if player ~= c.Owner or not c.Wrecked then
		return
	end
	if c.Robux then
		local waited = os.clock() - c.WreckedAt
		if waited < C.RobuxFreeRepairSeconds then
			local left = math.ceil((C.RobuxFreeRepairSeconds - waited) / 60)
			Notify.Send(player, `Free repair ready in about {left} minute{if left == 1 then "" else "s"}.`, "error")
			return
		end
	else
		local cost = repairCost()
		if not Inventory.Spend(player, cost) then
			Notify.Send(player, `Repairing costs {Inventory.CostText(cost)}.`, "error")
			return
		end
	end
	c.Wrecked = false
	c.HitsLeft = maxHits(c.OwnerFaction)
	setWreckLook(c, false)
	refreshLabel(c)
	refreshPrompts(c)
	Notify.Send(player, "Repaired! It's collecting again.", "gain")
end

---------------------------------------------------------------------------
-- Placing
---------------------------------------------------------------------------

local function canOwnAnother(player: Player): boolean
	if countFor(player) >= C.MaxPerPlayer then
		Notify.Send(player, `You can only have {C.MaxPerPlayer} collectors and toll booths.`, "error")
		return false
	end
	return true
end

local function nodeSpot(node: Model): CFrame
	local pivot = node:GetPivot().Position
	local base = Vector3.new(pivot.X, 0, pivot.Z)
	local offset = if node:GetAttribute("CollectorResource") == "Gold" then Vector3.new(0, 0, 6) else Vector3.new(0, 0, 3)
	return CFrame.new(base + offset)
end

local function placeOnNode(player: Player, node: Model, robux: boolean): boolean
	if not player:GetAttribute("Faction") then
		return false
	end
	if node:GetAttribute("Occupied") then
		Notify.Send(player, "Someone already has a collector here.", "error")
		return false
	end
	if node:GetAttribute("Depleted") then
		Notify.Send(player, "This spot is used up right now. Try again soon.", "error")
		return false
	end
	if not canOwnAnother(player) then
		return false
	end
	local credits = player:GetAttribute("CollectorCredits") or 0
	if not robux and credits > 0 then
		-- a Robux collector bought earlier whose spot got taken
		player:SetAttribute("CollectorCredits", credits - 1)
		robux = true
	end
	if not robux and not Inventory.Spend(player, C.Cost) then
		Notify.Send(player, `A collector costs {Inventory.CostText(C.Cost)}.`, "error")
		return false
	end
	local resource = node:GetAttribute("CollectorResource")
	createCollector(player, "Collector", resource, nodeSpot(node), node, robux)
	Notify.Send(player, "Collector placed! Come back to collect what it makes.", "gain")
	return true
end

local function buildTollBooth(player: Player)
	local faction = player:GetAttribute("Faction")
	if faction ~= "Outlaws" then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local pos = root.Position
	if Zones.GetZone(pos) ~= "Outlaws" or Zones.IsInFactionCamp(pos, "Outlaws") then
		Notify.Send(player, "Toll booths go in the Outlaw Badlands, away from the camp.", "error")
		return
	end
	if Zones.IsNearTrack(pos) then
		Notify.Send(player, "Too close to the railway.", "error")
		return
	end
	for _, c in collectors do
		if (c.Body.Position - pos).Magnitude < 20 then
			Notify.Send(player, "Too close to another collector.", "error")
			return
		end
	end
	if not canOwnAnother(player) then
		return
	end
	local credits = player:GetAttribute("CollectorCredits") or 0
	if credits > 0 then
		player:SetAttribute("CollectorCredits", credits - 1)
	elseif not Inventory.Spend(player, C.Cost) then
		Notify.Send(player, `A toll booth costs {Inventory.CostText(C.Cost)}.`, "error")
		return
	end
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	local spot = Vector3.new(pos.X, 0, pos.Z) + (if look.Magnitude > 0.1 then look.Unit else Vector3.new(0, 0, -1)) * 6
	spot = Vector3.new(spot.X, Zones.GroundY(spot.X, spot.Z, pos.Y + 10), spot.Z)
	createCollector(player, "TollBooth", "Gunpowder", CFrame.new(spot), nil, false)
	Notify.Send(player, "Toll booth built! It collects gunpowder from passing wagons.", "gain")
end

local function setUpNode(node: Model)
	local main = node.PrimaryPart
	if not main then
		return
	end
	local place = makePrompt(main, "PlaceCollectorPrompt", "Place collector", "Anyone", 1, Enum.KeyCode.F)
	place.ObjectText = Inventory.CostText(C.Cost)
	place.UIOffset = Vector2.new(0, 60) -- sits below the gather prompt
	place.Triggered:Connect(function(player)
		placeOnNode(player, node, false)
	end)

	if C.RobuxProductId ~= 0 then
		local buy = makePrompt(main, "RobuxCollectorPrompt", "Buy collector (Robux)", "Anyone", 1, Enum.KeyCode.G)
		buy.UIOffset = Vector2.new(0, 120)
		buy.Triggered:Connect(function(player)
			if node:GetAttribute("Occupied") or not player:GetAttribute("Faction") or not canOwnAnother(player) then
				return
			end
			pendingRobuxNode[player] = node
			MarketplaceService:PromptProductPurchase(player, C.RobuxProductId)
		end)
	end
end

local function processReceipt(receipt)
	if processedReceipts[receipt.PurchaseId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if receipt.ProductId == C.RobuxProductId then
		local node = pendingRobuxNode[player]
		pendingRobuxNode[player] = nil
		if node and not node:GetAttribute("Occupied") and placeOnNode(player, node, true) then
			-- placed
		else
			-- The spot was taken while paying: keep a credit to use on any free node.
			player:SetAttribute("CollectorCredits", (player:GetAttribute("CollectorCredits") or 0) + 1)
			Notify.Send(player, "That spot was taken, so you have a free collector to place on any free spot.", "gain")
		end
	end
	processedReceipts[receipt.PurchaseId] = true
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- For bots: where each working collector is, and whose faction it belongs to.
function CollectorService.GetActiveSpots(): { { Position: Vector3, Faction: string } }
	local spots = {}
	for _, c in collectors do
		if not c.Wrecked then
			table.insert(spots, { Position = c.Body.Position, Faction = c.OwnerFaction })
		end
	end
	return spots
end

-- For saving. Collectors can't stay on the map while you're offline (nodes are
-- different on every server), so each working one is saved as a free
-- collector "credit" you can place again next time.
function CollectorService.CountWorking(player: Player): number
	local n = 0
	for _, c in collectors do
		if c.Owner == player and not c.Wrecked then
			n += 1
		end
	end
	return n
end

---------------------------------------------------------------------------

function CollectorService.Init()
	folder = Instance.new("Folder")
	folder.Name = "Collectors"
	folder.Parent = Workspace

	for _, node in ResourceService.GetCollectorNodes() do
		setUpNode(node)
	end

	Remotes.CollectorAction.OnServerEvent:Connect(function(player, action)
		if action == "TollBooth" then
			buildTollBooth(player)
		end
	end)

	if C.RobuxProductId ~= 0 then
		MarketplaceService.ProcessReceipt = processReceipt
	end

	Players.PlayerRemoving:Connect(function(player)
		pendingRobuxNode[player] = nil
		-- deferred so the save system can count the collectors first
		task.defer(function()
			for i = #collectors, 1, -1 do
				if collectors[i].Owner == player then
					removeCollector(collectors[i])
				end
			end
		end)
	end)

	-- Production
	task.spawn(function()
		while true do
			task.wait(C.TickSeconds)
			for _, c in collectors do
				if not c.Wrecked and c.Stored < C.StorageCap then
					c.Stored = math.min(C.StorageCap, c.Stored + (if c.Rich then 2 else 1))
					refreshLabel(c)
				end
			end
		end
	end)
end

return CollectorService
