--[[
	Inventory: each player's Gold / Game / Gunpowder, stored in leaderstats
	so they also show up in the player list.
	(Not saved between sessions yet. Saving comes in a later layer.)
]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Inventory = {}

function Inventory.Setup(player: Player)
	local starting = if RunService:IsStudio() then Config.StudioStartingResources else Config.StartingResources
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	for _, resource in Config.Resources do
		local value = Instance.new("IntValue")
		value.Name = resource
		value.Value = starting[resource] or 0
		value.Parent = leaderstats
	end
	leaderstats.Parent = player
	player:SetAttribute("Dynamite", if RunService:IsStudio() then Config.StudioStartingDynamite else 0)
end

function Inventory.GetDynamite(player: Player): number
	return player:GetAttribute("Dynamite") or 0
end

function Inventory.AddDynamite(player: Player, amount: number)
	player:SetAttribute("Dynamite", math.max(0, Inventory.GetDynamite(player) + amount))
end

local function valueObject(player: Player, resource: string): IntValue?
	local leaderstats = player:FindFirstChild("leaderstats")
	local value = leaderstats and leaderstats:FindFirstChild(resource)
	if value and value:IsA("IntValue") then
		return value
	end
	return nil
end

function Inventory.Get(player: Player, resource: string): number
	local value = valueObject(player, resource)
	return if value then value.Value else 0
end

function Inventory.Add(player: Player, resource: string, amount: number)
	local value = valueObject(player, resource)
	if value then
		value.Value = math.max(0, value.Value + amount)
	end
end

function Inventory.CanAfford(player: Player, cost: { [string]: number }): boolean
	for resource, amount in cost do
		if Inventory.Get(player, resource) < amount then
			return false
		end
	end
	return true
end

function Inventory.Spend(player: Player, cost: { [string]: number }): boolean
	if not Inventory.CanAfford(player, cost) then
		return false
	end
	for resource, amount in cost do
		Inventory.Add(player, resource, -amount)
	end
	return true
end

function Inventory.CostText(cost: { [string]: number }): string
	local parts = {}
	for _, resource in Config.Resources do
		if cost[resource] and cost[resource] > 0 then
			table.insert(parts, `{cost[resource]} {Config.ResourceInfo[resource].DisplayName}`)
		end
	end
	return table.concat(parts, ", ")
end

return Inventory
