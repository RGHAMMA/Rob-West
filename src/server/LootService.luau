--[[
	LootService: loot bags. When a player goes down, a bag drops where they fell
	holding 20% of each of their resources and every weapon they own
	(starter weapons don't drop). Anyone can pick it up, from any faction.
	Weapons the picker already owns stay in the bag for someone else.
	Bags vanish after 2 minutes.
]]

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local WeaponService = require(script.Parent.WeaponService)
local GearService = require(script.Parent.GearService)

local LootService = {}

local folder: Folder

local function contentsText(resources: { [string]: number }, weapons: { string }): string
	local parts = {}
	local resourceText = Inventory.CostText(resources)
	if resourceText ~= "" then
		table.insert(parts, resourceText)
	end
	for _, name in weapons do
		local weapon = Config.Weapons[name]
		table.insert(parts, if weapon then weapon.DisplayName else name)
	end
	return table.concat(parts, ", ")
end

local function makeBag(position: Vector3, title: string, resources: { [string]: number }, weapons: { string })
	local bag = Parts.Block({
		Name = "LootBag",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(2.2, 2.2, 2.2),
		Position = Vector3.new(position.X, 1.2, position.Z),
		Color = Color3.fromRGB(150, 115, 70),
		Material = Enum.Material.Fabric,
		CanCollide = false,
		Parent = folder,
	})
	local label = Parts.Label(bag, title, Color3.fromRGB(255, 230, 160), 60, 2.5)
	local prompt = FilteredPrompt.Make(bag, "LootPrompt", "Pick up loot", "Anyone", 0.5)
	prompt.ObjectText = contentsText(resources, weapons)

	prompt.Triggered:Connect(function(picker: Player)
		if not bag.Parent then
			return
		end
		for resource, amount in resources do
			Inventory.Add(picker, resource, amount)
		end
		resources = {}
		local left = {}
		local got = {}
		for _, name in weapons do
			if name == "Pickaxe" then
				-- a dropped pickaxe (see ItemService)
				if GearService.Give(picker) then
					table.insert(got, "Pickaxe")
				else
					table.insert(left, name)
				end
			elseif WeaponService.Give(picker, name) then
				table.insert(got, Config.Weapons[name].DisplayName)
			else
				table.insert(left, name)
			end
		end
		weapons = left
		Notify.Send(picker, if #got > 0 then `Looted! New: {table.concat(got, ", ")}.` else "Looted!", "gain")
		if #weapons == 0 then
			bag:Destroy()
		else
			prompt.ObjectText = contentsText(resources, weapons)
			label.Enabled = true
		end
	end)

	task.delay(Config.Combat.LootBagSeconds, function()
		if bag.Parent then
			bag:Destroy()
		end
	end)
end


function LootService.DropOnDeath(player: Player, position: Vector3)
	local resources = {}
	local any = false
	for _, resource in Config.Resources do
		local amount = math.floor(Inventory.Get(player, resource) * Config.Combat.KillLootFraction)
		if amount > 0 then
			Inventory.Add(player, resource, -amount)
			resources[resource] = amount
			any = true
		end
	end
	local weapons = WeaponService.TakeAll(player)
	if not any and #weapons == 0 then
		return
	end

	makeBag(position, `{player.DisplayName}'s loot`, resources, weapons)
end

-- Something a player dropped from their inventory (ItemService).
-- `items` are weapon names or "Pickaxe".
function LootService.DropItems(position: Vector3, title: string, resources: { [string]: number }, items: { string })
	makeBag(position, title, resources, items)
end

-- Bots drop a small bag of resources (never weapons).
function LootService.DropBotLoot(position: Vector3, resource: string, amount: number, title: string?)
	makeBag(position, title or "Bot loot", { [resource] = amount }, {})
end

function LootService.Init()
	folder = Instance.new("Folder")
	folder.Name = "LootBags"
	folder.Parent = Workspace
end

return LootService
