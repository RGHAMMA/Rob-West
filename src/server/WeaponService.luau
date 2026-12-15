--[[
	WeaponService: builds the weapon Tools, hands out weapons, and crafting.

	Starter kit (design doc section 4): a knife plus the faction's basic ranged
	weapon (bow for Warriors, six-shooter for Settlers and Outlaws). Starter
	weapons can't be looted.

	Other weapons are items you own:
	  - Craft them from the Weapons menu with all three resources. Each faction
	    can only craft its own weapons (see CraftableBy in Config.Weapons).
	  - Upgrading your base to tier 2 gives your faction's signature weapon free.
	  - When you go down, the weapons you own drop in your loot bag, and whoever
	    picks it up can use them, whatever their faction.
	Owned weapons are saved between sessions.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local WeaponLooks = require(ReplicatedStorage.Shared.WeaponLooks)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local WeaponService = {}

local owned: { [Player]: { [string]: boolean } } = {}

-- Which skin tier a player's Blender gun wears (1 = standard). Tiers 2 and 3
-- will be bought in game later; for now the admin command gunskin sets them.
function WeaponService.SkinTier(player: Player?, weaponName: string): number
	local tier = player and player:GetAttribute("SkinTier_" .. weaponName)
	return if typeof(tier) == "number" then math.clamp(math.floor(tier), 1, 3) else 1
end

local function makeTool(weaponName: string, starter: boolean, player: Player?): Tool
	local stats = Config.Weapons[weaponName]

	local tool = Instance.new("Tool")
	tool.Name = stats.DisplayName
	tool.ToolTip = stats.DisplayName
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("Weapon", weaponName)
	tool:SetAttribute("Starter", starter)

	tool.Grip = WeaponLooks.Grip(weaponName)

	local handle = WeaponLooks.MakeHandle(weaponName)
	handle.Massless = true
	handle.Parent = tool
	WeaponLooks.AddExtras(weaponName, handle, tool, true, WeaponService.SkinTier(player, weaponName))

	return tool
end

local function publishOwned(player: Player)
	local list = {}
	for name in owned[player] or {} do
		table.insert(list, name)
	end
	table.sort(list)
	player:SetAttribute("OwnedWeapons", table.concat(list, ","))
end

-- Puts the faction's starter weapons in the player's StarterGear,
-- so Roblox gives them out again on every respawn.
function WeaponService.SetStarterKit(player: Player, factionName: string)
	local starterGear = player:WaitForChild("StarterGear")
	for _, tool in starterGear:GetChildren() do
		if tool:GetAttribute("Starter") then
			tool:Destroy()
		end
	end
	makeTool("Knife", true, player).Parent = starterGear
	makeTool(Config.Factions[factionName].RangedWeapon, true, player).Parent = starterGear
end

function WeaponService.Owns(player: Player, weaponName: string): boolean
	return (owned[player] or {})[weaponName] == true
end

-- Gives a non-starter weapon. Returns false if they already have one.
function WeaponService.Give(player: Player, weaponName: string): boolean
	if not Config.Weapons[weaponName] or WeaponService.Owns(player, weaponName) then
		return false
	end
	owned[player] = owned[player] or {}
	owned[player][weaponName] = true
	-- in StarterGear so it comes back after respawning, and in the backpack right now
	local starterGear = player:FindFirstChild("StarterGear")
	if starterGear then
		makeTool(weaponName, false, player).Parent = starterGear
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		makeTool(weaponName, false, player).Parent = backpack
	end
	publishOwned(player)
	return true
end

-- Takes one non-starter weapon away (dropping it). Returns false if they don't own it.
function WeaponService.Remove(player: Player, weaponName: string): boolean
	if not WeaponService.Owns(player, weaponName) then
		return false
	end
	owned[player][weaponName] = nil
	for _, container in { player:FindFirstChild("StarterGear"), player:FindFirstChildOfClass("Backpack"), player.Character, player:FindFirstChild("StoredItems") } do
		if container then
			for _, tool in container:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("Weapon") == weaponName and not tool:GetAttribute("Starter") then
					tool:Destroy()
				end
			end
		end
	end
	publishOwned(player)
	return true
end

-- Removes every non-starter weapon (for the loot bag) and returns their names.
function WeaponService.TakeAll(player: Player): { string }
	local taken = {}
	for name in owned[player] or {} do
		table.insert(taken, name)
	end
	owned[player] = {}
	for _, container in { player:FindFirstChild("StarterGear"), player:FindFirstChildOfClass("Backpack"), player.Character, player:FindFirstChild("StoredItems") } do
		if container then
			for _, tool in container:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("Weapon") and not tool:GetAttribute("Starter") then
					tool:Destroy()
				end
			end
		end
	end
	publishOwned(player)
	return taken
end

-- Sets the skin tier a player's gun wears and swaps the gun they carry for
-- one in the new skin (keeps whether it's a starter gun and its ammo).
function WeaponService.SetSkinTier(player: Player, weaponName: string, tier: number)
	player:SetAttribute("SkinTier_" .. weaponName, math.clamp(math.floor(tier), 1, 3))
	for _, container in { player:FindFirstChild("StarterGear"), player:FindFirstChildOfClass("Backpack"), player.Character } do
		if container then
			for _, tool in container:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("Weapon") == weaponName then
					local fresh = makeTool(weaponName, tool:GetAttribute("Starter") == true, player)
					fresh:SetAttribute("Ammo", tool:GetAttribute("Ammo"))
					tool:Destroy()
					fresh.Parent = container
				end
			end
		end
	end
end

function WeaponService.GetOwnedList(player: Player): { string }
	local list = {}
	for name in owned[player] or {} do
		table.insert(list, name)
	end
	return list
end

local function craft(player: Player, weaponName: string)
	local weapon = Config.Weapons[weaponName]
	local faction = player:GetAttribute("Faction")
	if not weapon or not weapon.CraftableBy or not faction then
		return
	end
	if not table.find(weapon.CraftableBy, faction) then
		Notify.Send(player, `Only {table.concat(weapon.CraftableBy, ", ")} can craft a {weapon.DisplayName}.`, "error")
		return
	end
	if WeaponService.Owns(player, weaponName) then
		Notify.Send(player, `You already have a {weapon.DisplayName}.`, "error")
		return
	end
	local tier = player:GetAttribute("BaseTier") or 0
	if tier < (weapon.RequiresTier or 0) then
		Notify.Send(player, `Upgrade your base to tier {weapon.RequiresTier} to craft a {weapon.DisplayName}.`, "error")
		return
	end
	if not Inventory.Spend(player, weapon.CraftCost) then
		Notify.Send(player, `A {weapon.DisplayName} costs {Inventory.CostText(weapon.CraftCost)}.`, "error")
		return
	end
	WeaponService.Give(player, weaponName)
	Notify.Send(player, `Crafted a {weapon.DisplayName}! It's in your weapon bar.`, "gain")
end

-- Base tier rewards (e.g. tier 2 gives the faction's signature weapon)
function WeaponService.OnBaseTier(player: Player, tier: number)
	local rewards = Config.TierRewards[tier]
	local faction = player:GetAttribute("Faction")
	local weaponName = rewards and faction and rewards[faction]
	if weaponName and WeaponService.Give(player, weaponName) then
		Notify.Send(player, `Your new base comes with a {Config.Weapons[weaponName].DisplayName}!`, "gain")
	end
end

function WeaponService.Init()
	Remotes.WeaponAction.OnServerEvent:Connect(function(player, action, weaponName)
		if action == "Craft" and typeof(weaponName) == "string" then
			craft(player, weaponName)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			owned[player] = nil
		end)
	end)
end

return WeaponService
