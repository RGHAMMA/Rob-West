--[[
	DirtProcessorService: the dirt processor, an add-on for tier 2 bases.

	  - Once your base is tier 2, a marked spot beside it lets you build a dirt
	    processor (hold E, Config.DirtProcessor.Cost).
	  - At the processor, hold E to run your pay dirt (from mines) through it:
	    each sack takes SecondsPerBag and gives GoldPerBag gold. Walk away to stop.
	  - Owning one is saved (HasDirtProcessor) and it comes back with your base.
	  - A tier 6+ base runs it faster (ProcessorSpeed in Config.Bases.Tiers).
	  - Settlers' tier 8 capstone: a second processor beside it, so two sacks
	    go through at a time.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local BaseService = require(script.Parent.BaseService)
local LongAction = require(script.Parent.LongAction)
local PropertyModels = require(script.Parent.PropertyModels)

local D = Config.DirtProcessor

local DirtProcessorService = {}

local built: { [Player]: { Model: Instance, At: CFrame } } = {}

local function spotCf(origin: CFrame): CFrame
	local p = (origin * CFrame.new(-12, 0, 1)).Position
	local y = Landscape.GroundY(p.X, p.Z, p.Y + 10)
	return CFrame.new(p.X, y, p.Z) * origin.Rotation
end

local function ownerPrompt(parent: Instance, player: Player, name: string, text: string, hold: number): ProximityPrompt
	local prompt = FilteredPrompt.Make(parent, name, text, "Owner", hold)
	prompt:SetAttribute("OwnerUserId", player.UserId)
	return prompt
end

local process

local function rebuild(player: Player)
	local old = built[player]
	if old then
		old.Model:Destroy()
		built[player] = nil
	end
	local baseModel, origin, tier = BaseService.GetInfo(player)
	if not baseModel or not origin or tier < 2 or not player.Parent then
		return
	end
	local cf = spotCf(origin)
	if player:GetAttribute("HasDirtProcessor") then
		local model, main = PropertyModels.DirtProcessor(cf)
		local prompt = ownerPrompt(main, player, "ProcessPayDirt", "Process pay dirt", 0.5)
		prompt.ObjectText = `{D.GoldPerBag} gold a sack, {D.SecondsPerBag / (BaseService.Perk(player, "ProcessorSpeed") or 1)}s each`
		prompt.Triggered:Connect(function(who)
			if who == player then
				process(player, cf)
			end
		end)
		Parts.Label(main, `{player.DisplayName}'s dirt processor`, Color3.fromRGB(255, 225, 140), 60, 4)
		if BaseService.HasCapstone(player, "SecondProcessor") then
			local second = PropertyModels.DirtProcessor(cf * CFrame.new(0, 0, 7))
			second.Name = "SecondDirtProcessor"
			second.Parent = model
		end
		model.Parent = baseModel
		built[player] = { Model = model, At = cf }
	else
		-- a staked-out spot with a sign, to build one
		local spot = Instance.new("Model")
		spot.Name = "DirtProcessorSpot"
		for _, x in { -3, 3 } do
			for _, z in { -1.5, 1.5 } do
				Parts.Post((cf * CFrame.new(x, 0, z)).Position, 0.12, 1.2, { Name = "Stake", Color = Color3.fromRGB(230, 225, 210), Parent = spot })
			end
		end
		local sign = Parts.Post(cf.Position, 0.3, 3.5, { Name = "Sign", Color = Color3.fromRGB(110, 80, 50), Material = Enum.Material.Wood, Parent = spot })
		Parts.Label(sign, "Dirt processor spot\n(turns pay dirt into gold)", Color3.fromRGB(255, 225, 140), 50, 3)
		local prompt = ownerPrompt(sign, player, "BuildDirtProcessor", "Build dirt processor", 1)
		prompt.ObjectText = Inventory.CostText(D.Cost)
		prompt.Triggered:Connect(function(who)
			if who ~= player or player:GetAttribute("HasDirtProcessor") then
				return
			end
			if not Inventory.Spend(player, D.Cost) then
				Notify.Send(player, `A dirt processor costs {Inventory.CostText(D.Cost)}.`, "error")
				return
			end
			player:SetAttribute("HasDirtProcessor", true)
			rebuild(player)
			Notify.Send(player, `Dirt processor built! Bring pay dirt from a mine here for {D.GoldPerBag} gold a sack.`, "gain")
		end)
		spot.Parent = baseModel
		built[player] = { Model = spot, At = cf }
	end
end

process = function(player: Player, cf: CFrame)
	local bags = Inventory.Get(player, "PayDirt")
	if bags <= 0 then
		Notify.Send(player, "You don't have any pay dirt. Mines dig it up.", "error")
		return
	end
	if not LongAction.CanStart(player) then
		return
	end
	local seconds = D.SecondsPerBag / (BaseService.Perk(player, "ProcessorSpeed") or 1)
	local perRound = if BaseService.HasCapstone(player, "SecondProcessor") then 2 else 1
	local rounds = math.ceil(bags / perRound)
	local processed = 0
	LongAction.Run(player, {
		Action = "Haul",
		Period = 2.6,
		Seconds = seconds,
		Rounds = rounds,
		Text = function(i)
			return `Processing pay dirt ({i} of {rounds})`
		end,
		FaceTowards = cf.Position,
		KeepGoing = function()
			return Inventory.Get(player, "PayDirt") > 0 and built[player] ~= nil
		end,
		OnRound = function()
			local n = math.min(perRound, Inventory.Get(player, "PayDirt"))
			if n > 0 then
				Inventory.Add(player, "PayDirt", -n)
				Inventory.Add(player, "Gold", n * D.GoldPerBag)
				processed += n
			end
		end,
	})
	local done = processed
	if done > 0 then
		Notify.Send(player, `Processed {done} sack{if done == 1 then "" else "s"} of pay dirt: +{done * D.GoldPerBag} Gold`, "gain")
	end
end

-- Admin console: give the player a dirt processor (free).
function DirtProcessorService.AdminGive(player: Player): (boolean, string)
	player:SetAttribute("HasDirtProcessor", true)
	rebuild(player)
	local _, _, tier = BaseService.GetInfo(player)
	if tier < 2 then
		return true, "You have a dirt processor. It shows up once your base is tier 2 ('basetier 2')."
	end
	return true, "Dirt processor added beside your base. Type 'tp processor' to go there."
end

-- Where the player's processor (or its build spot) is, for 'tp processor'.
function DirtProcessorService.Position(player: Player): Vector3?
	local b = built[player]
	return if b then (b.At * CFrame.new(0, 0, -4)).Position else nil
end

function DirtProcessorService.Init()
	BaseService.Changed:Connect(rebuild)
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			built[player] = nil
		end)
	end)
end

return DirtProcessorService
