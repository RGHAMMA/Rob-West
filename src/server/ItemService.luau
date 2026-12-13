--[[
	ItemService: moving things between your hotbar and your inventory, and dropping them.

	The hotbar at the bottom of the screen is Roblox's Backpack. "Storing" an item
	moves its Tool into a folder called StoredItems under the player, so it leaves
	the hotbar but stays yours (the Inventory panel lists it). "To hotbar" moves it back.
	Stored items stay stored after respawning (the fresh copy Roblox hands out from
	StarterGear is removed). They go back to the hotbar when you rejoin.

	Dropping puts the item in a loot bag in front of you that anyone can pick up:
	  - crafted weapons and the pickaxe (starter weapons can't be dropped; store them instead)
	  - resources, a few at a time

	Client asks through Remotes.InventoryAction:
	  ("Store", tool) / ("Unstore", tool) / ("Drop", tool) / ("DropResource", name, amount)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local WeaponService = require(script.Parent.WeaponService)
local GearService = require(script.Parent.GearService)
local LootService = require(script.Parent.LootService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local ItemService = {}

local DROP_COOLDOWN = 0.5
local lastDrop: { [Player]: number } = {}

-- What kind of thing a tool is: its Weapon or Item attribute, or its name.
local function keyOf(tool: Tool): string
	return tool:GetAttribute("Weapon") or tool:GetAttribute("Item") or tool.Name
end

local function storedFolder(player: Player): Folder
	local folder = player:FindFirstChild("StoredItems")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "StoredItems"
		folder.Parent = player
	end
	return folder :: Folder
end

local function storedCopy(player: Player, key: string): Tool?
	local folder = player:FindFirstChild("StoredItems")
	if folder then
		for _, tool in folder:GetChildren() do
			if tool:IsA("Tool") and keyOf(tool) == key then
				return tool
			end
		end
	end
	return nil
end

-- True if the tool is in this player's backpack, hands or stored items.
local function carries(player: Player, tool: Instance): boolean
	if typeof(tool) ~= "Instance" or not tool:IsA("Tool") then
		return false
	end
	local parent = tool.Parent
	return parent ~= nil
		and (parent == player:FindFirstChildOfClass("Backpack") or parent == player.Character or parent == player:FindFirstChild("StoredItems"))
end

local function frontOf(player: Player): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = if look.Magnitude > 0.1 then look.Unit else Vector3.new(0, 0, -1)
	return root.Position + look * 5
end

function ItemService.Store(player: Player, tool: Tool)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if tool.Parent == player.Character and humanoid then
		humanoid:UnequipTools()
	end
	tool.Parent = storedFolder(player)
end

function ItemService.Unstore(player: Player, tool: Tool)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		tool.Parent = backpack
	end
end

local function drop(player: Player, tool: Tool)
	local spot = frontOf(player)
	if not spot then
		Notify.Send(player, "You need to be alive to drop things.", "error")
		return
	end
	local weaponName = tool:GetAttribute("Weapon")
	if tool:GetAttribute("Starter") then
		Notify.Send(player, "Starter weapons can't be dropped. Store them in your inventory instead.", "error")
		return
	elseif weaponName and Config.Weapons[weaponName] then
		if not WeaponService.Remove(player, weaponName) then
			return
		end
		tool:Destroy()
		LootService.DropItems(spot, `{player.DisplayName}'s {Config.Weapons[weaponName].DisplayName}`, {}, { weaponName })
	elseif tool:GetAttribute("Item") == "Pickaxe" then
		GearService.Take(player)
		if tool.Parent then
			tool:Destroy()
		end
		LootService.DropItems(spot, `{player.DisplayName}'s pickaxe`, {}, { "Pickaxe" })
	else
		Notify.Send(player, `The {tool.Name} can't be dropped.`, "error")
		return
	end
	Notify.Send(player, `Dropped your {tool.Name}.`)
end

local function dropResource(player: Player, resource: string, amount: number)
	if not table.find(Config.Resources, resource) then
		return
	end
	amount = math.clamp(math.floor(amount), 1, Inventory.Get(player, resource))
	if amount < 1 then
		return
	end
	local spot = frontOf(player)
	if not spot then
		return
	end
	Inventory.Add(player, resource, -amount)
	LootService.DropItems(spot, `{player.DisplayName}'s {resource}`, { [resource] = amount }, {})
	Notify.Send(player, `Dropped {amount} {resource}.`)
end

local function watchBackpack(player: Player, backpack: Instance)
	-- On respawn Roblox hands out fresh copies from StarterGear: keep stored things stored.
	backpack.ChildAdded:Connect(function(child)
		if child:IsA("Tool") and storedCopy(player, keyOf(child)) then
			task.defer(function()
				if child.Parent == backpack and storedCopy(player, keyOf(child)) then
					child:Destroy()
				end
			end)
		end
	end)
end

function ItemService.Init()
	Remotes.InventoryAction.OnServerEvent:Connect(function(player, action, a, b)
		if action == "DropResource" then
			if typeof(a) == "string" and typeof(b) == "number" and b == b then
				local now = os.clock()
				if now - (lastDrop[player] or 0) >= DROP_COOLDOWN then
					lastDrop[player] = now
					dropResource(player, a, b)
				end
			end
			return
		end
		if not carries(player, a) then
			return
		end
		local tool = a :: Tool
		if action == "Store" then
			ItemService.Store(player, tool)
		elseif action == "Unstore" then
			ItemService.Unstore(player, tool)
		elseif action == "Drop" then
			local now = os.clock()
			if now - (lastDrop[player] or 0) >= DROP_COOLDOWN then
				lastDrop[player] = now
				drop(player, tool)
			end
		end
	end)

	local function setup(player: Player)
		storedFolder(player)
		local backpack = player:FindFirstChildOfClass("Backpack")
		if backpack then
			watchBackpack(player, backpack)
		end
		player.ChildAdded:Connect(function(child)
			if child:IsA("Backpack") then
				watchBackpack(player, child)
			end
		end)
	end
	for _, player in Players:GetPlayers() do
		setup(player)
	end
	Players.PlayerAdded:Connect(setup)
	Players.PlayerRemoving:Connect(function(player)
		lastDrop[player] = nil
	end)
end

return ItemService
