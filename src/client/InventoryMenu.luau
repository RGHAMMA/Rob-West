--[[
	InventoryMenu: the "Inventory" button (or press B) and the inventory panel.

	Replaces the old resource bar across the top of the screen. The panel shows:
	  - your hotbar: every weapon and tool in it. Hold one, Store it (moves it out of
	    the hotbar into your inventory), or Drop it in a loot bag
	  - your inventory: things you stored. Move them back To hotbar, or Drop them
	  - how much of each resource you have (Drop 5 at a time), plus dynamite and nitro
	Storing and dropping run on the server (ItemService). Starter weapons can be
	stored but not dropped.

	Weapons and tools are read straight from your Backpack and character, so any
	new Tool (like the pickaxe) shows up here on its own. Resources come from
	Config.Resources, so new resources show up too.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ui = require(script.Parent.Ui)

local player = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local DROP_RESOURCE_AMOUNT = 5

local InventoryMenu = {}

local TOGGLE_KEY = Enum.KeyCode.B

local panel: Frame
local weaponList: ScrollingFrame
local resourceGrid: Frame
local emptyLabel: TextLabel

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

-- One line about a weapon: what kind it is and how hard it hits.
local function describe(tool: Tool): string
	local name = tool:GetAttribute("Weapon")
	local weapon = name and Config.Weapons[name]
	if not weapon then
		return if tool.ToolTip ~= "" and tool.ToolTip ~= tool.Name then tool.ToolTip else "Tool"
	end
	local parts = {}
	if weapon.Kind == "Ranged" then
		local damage = if weapon.Pellets then `{weapon.Damage}x{weapon.Pellets}` else tostring(weapon.Damage)
		table.insert(parts, if name == "Bow" then "Bow" else "Gun")
		table.insert(parts, `{damage} damage`)
		table.insert(parts, `{weapon.Range} range`)
	else
		table.insert(parts, "Melee")
		table.insert(parts, `{weapon.Damage} damage`)
		if weapon.Throw then
			table.insert(parts, "can be thrown")
		end
	end
	if tool:GetAttribute("Starter") then
		table.insert(parts, "starter")
	end
	return table.concat(parts, "  ·  ")
end

local function displayName(tool: Tool): string
	local name = tool:GetAttribute("Weapon")
	local weapon = name and Config.Weapons[name]
	return if weapon then weapon.DisplayName else tool.Name
end

local function sortTools(tools: { Tool })
	-- Starter weapons first, then the rest by name
	table.sort(tools, function(a, b)
		local sa, sb = a:GetAttribute("Starter") == true, b:GetAttribute("Starter") == true
		if sa ~= sb then
			return sa
		end
		return displayName(a) < displayName(b)
	end)
end

local function toolsIn(containers: { Instance? }): { Tool }
	local tools = {}
	local seen = {}
	for _, container in containers do
		if container then
			for _, child in container:GetChildren() do
				if child:IsA("Tool") and not seen[child] then
					seen[child] = true
					table.insert(tools, child)
				end
			end
		end
	end
	sortTools(tools)
	return tools
end

local function inventoryAction(action: string, tool: Tool)
	Remotes.InventoryAction:FireServer(action, tool)
end

local function sectionHeader(text: string, order: number)
	Ui.Label({
		Name = "Header",
		Size = UDim2.new(1, -8, 0, 22),
		Text = text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 16,
		LayoutOrder = order,
		Parent = weaponList,
	})
end

local function smallButton(row: Frame, x: number, text: string, color: Color3, onClick: () -> ())
	local button = Ui.Button({
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, x, 0.5, 0),
		Size = UDim2.fromOffset(72, 40),
		BackgroundColor3 = color,
		Text = text,
		MaxTextSize = 15,
		Parent = row,
	})
	button.Activated:Connect(onClick)
end

local function toolRow(tool: Tool, order: number, stored: boolean)
	local character = player.Character
	local held = not stored and character ~= nil and tool.Parent == character
	local row = Ui.new("Frame", {
		Name = tool.Name,
		Size = UDim2.new(1, -8, 0, 58),
		BackgroundColor3 = if held then Color3.fromRGB(110, 82, 50) else Ui.Colors.PanelLight,
		LayoutOrder = order,
		Parent = weaponList,
	}, { Ui.Corner(10) })
	local buttonsWidth = if stored then 160 else 238
	Ui.Label({
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -(buttonsWidth + 16), 0, 26),
		Text = displayName(tool),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 20,
		Parent = row,
	})
	Ui.Label({
		Position = UDim2.fromOffset(10, 31),
		Size = UDim2.new(1, -(buttonsWidth + 16), 0, 20),
		Text = describe(tool),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 13,
		Parent = row,
	})

	local canDrop = not tool:GetAttribute("Starter")
	local x = -6
	if canDrop then
		smallButton(row, x, "Drop", Ui.Colors.Bad, function()
			inventoryAction("Drop", tool)
		end)
	end
	x -= 78
	if stored then
		smallButton(row, x, "To hotbar", Ui.Colors.Button, function()
			inventoryAction("Unstore", tool)
		end)
	else
		smallButton(row, x, "Store", Color3.fromRGB(110, 95, 75), function()
			inventoryAction("Store", tool)
		end)
		x -= 78
		smallButton(row, x, if held then "Holding" else "Hold", if held then Ui.Colors.Good else Ui.Colors.Button, function()
			local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if not humanoid or humanoid.Health <= 0 or tool.Parent == nil then
				return
			end
			if tool.Parent == player.Character then
				humanoid:UnequipTools()
			else
				humanoid:EquipTool(tool)
			end
		end)
	end
end

local function rebuildWeapons()
	if not panel or not panel.Visible then
		return
	end
	for _, child in weaponList:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local hotbar = toolsIn({ player.Character, player:FindFirstChildOfClass("Backpack") })
	local stored = toolsIn({ player:FindFirstChild("StoredItems") })
	emptyLabel.Visible = #hotbar == 0 and #stored == 0
	if emptyLabel.Visible then
		return
	end
	local order = 0
	sectionHeader(`Hotbar ({#hotbar})`, order)
	for _, tool in hotbar do
		order += 1
		toolRow(tool, order, false)
	end
	order += 1
	sectionHeader(if #stored > 0 then `Inventory ({#stored})` else "Inventory: empty. Store things to take them off your hotbar.", order)
	for _, tool in stored do
		order += 1
		toolRow(tool, order, true)
	end
end

local function addResourceTile(order: number, name: string, color: Color3, getCount: () -> number, note: string?, dropKey: string?)
	local tile = Ui.new("Frame", {
		Name = name,
		BackgroundColor3 = Ui.Colors.PanelLight,
		LayoutOrder = order,
		Parent = resourceGrid,
	}, { Ui.Corner(10) })
	Ui.new("Frame", {
		Size = UDim2.fromOffset(26, 26),
		Position = UDim2.fromOffset(10, 9),
		BackgroundColor3 = color,
		Parent = tile,
	}, { Ui.Corner(13) })
	Ui.Label({
		Position = UDim2.fromOffset(44, 4),
		Size = UDim2.new(1, -52, 0, 20),
		Text = name,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 15,
		Parent = tile,
	})
	local count = Ui.Label({
		Position = UDim2.fromOffset(44, 22),
		Size = UDim2.new(1, if dropKey then -100 else -52, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 22,
		Parent = tile,
	})
	if dropKey then
		local drop = Ui.Button({
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -4, 1, -4),
			Size = UDim2.fromOffset(50, 24),
			BackgroundColor3 = Ui.Colors.Bad,
			Text = `Drop {DROP_RESOURCE_AMOUNT}`,
			MaxTextSize = 12,
			Parent = tile,
		})
		drop.Activated:Connect(function()
			Remotes.InventoryAction:FireServer("DropResource", dropKey, DROP_RESOURCE_AMOUNT)
		end)
	end
	local function refresh()
		local n = getCount()
		count.Text = if note and note ~= "" and n > 0 then `{n}  {note}` else tostring(n)
		tile.Visible = n > 0 or note == nil -- extras only show while you have some
	end
	refresh()
	return refresh
end

local function buildResources()
	local leaderstats = player:WaitForChild("leaderstats")
	for i, resource in Config.Resources do
		local info = Config.ResourceInfo[resource] or { DisplayName = resource, Color = Ui.Colors.Muted }
		local value = leaderstats:WaitForChild(resource, 10) :: IntValue?
		if value then
			local refresh = addResourceTile(i, info.DisplayName, info.Color, function()
				return value.Value
			end, nil, resource)
			value.Changed:Connect(refresh)
		end
	end
	local extras = {
		{ Attribute = "Dynamite", Color = Color3.fromRGB(170, 40, 35) },
		{ Attribute = "Nitro", Color = Color3.fromRGB(200, 150, 20), Note = "(fragile!)" },
	}
	for i, extra in extras do
		local refresh = addResourceTile(100 + i, extra.Attribute, extra.Color, function()
			return player:GetAttribute(extra.Attribute) or 0
		end, extra.Note or "")
		player:GetAttributeChangedSignal(extra.Attribute):Connect(refresh)
	end
end

function InventoryMenu.IsOpen(): boolean
	return panel ~= nil and panel.Visible
end

function InventoryMenu.SetOpen(open: boolean)
	if not panel then
		return
	end
	panel.Visible = open
	if open then
		rebuildWeapons()
	end
end

function InventoryMenu.Toggle()
	InventoryMenu.SetOpen(not InventoryMenu.IsOpen())
end

function InventoryMenu.Start()
	local gui = Ui.ScreenGui("InventoryMenu", 5)

	local open = Ui.Button({
		Name = "InventoryButton",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0.42, -120), -- top of the right-hand stack (see Hud.StackY)
		Size = UDim2.fromOffset(130, 44),
		BackgroundColor3 = Color3.fromRGB(90, 70, 50),
		Text = if isTouch() then "Inventory" else "Inventory (B)",
		MaxTextSize = 16,
		Visible = false,
		Parent = gui,
	})

	panel = Ui.new("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(820, 460),
		BackgroundColor3 = Ui.Colors.Panel,
		Visible = false,
		Active = true,
		Parent = gui,
	}, { Ui.Corner(16), Ui.Padding(14) })
	Ui.Label({ Size = UDim2.new(1, -60, 0, 36), Text = "Inventory", MaxTextSize = 28, Parent = panel })
	local close = Ui.Button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(48, 40),
		BackgroundColor3 = Ui.Colors.Bad,
		Text = "X",
		Parent = panel,
	})

	-- Weapons (left)
	Ui.Label({
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(0.58, -8, 0, 26),
		Text = "Weapons and tools",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 18,
		Parent = panel,
	})
	weaponList = Ui.new("ScrollingFrame", {
		Name = "Weapons",
		Position = UDim2.fromOffset(0, 76),
		Size = UDim2.new(0.58, -8, 1, -76),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Parent = panel,
	}, {
		Ui.new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	emptyLabel = Ui.Label({
		Position = UDim2.fromOffset(0, 80),
		Size = UDim2.new(0.58, -8, 0, 24),
		Text = "Nothing yet. Pick a faction to get your weapons.",
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 16,
		Visible = false,
		Parent = panel,
	})

	-- Resources (right)
	Ui.Label({
		Position = UDim2.new(0.58, 8, 0, 46),
		Size = UDim2.new(0.42, -8, 0, 26),
		Text = "Resources",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 18,
		Parent = panel,
	})
	resourceGrid = Ui.new("Frame", {
		Name = "Resources",
		Position = UDim2.new(0.58, 8, 0, 76),
		Size = UDim2.new(0.42, -8, 1, -76),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		Ui.new("UIGridLayout", {
			CellSize = UDim2.new(0.5, -4, 0, 52),
			CellPadding = UDim2.fromOffset(8, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	task.spawn(buildResources)

	open.Activated:Connect(InventoryMenu.Toggle)
	close.Activated:Connect(function()
		InventoryMenu.SetOpen(false)
	end)

	local function refreshButton()
		open.Visible = player:GetAttribute("Faction") ~= nil
	end
	refreshButton()
	player:GetAttributeChangedSignal("Faction"):Connect(refreshButton)

	UserInputService.InputBegan:Connect(function(inputObject, processed)
		if processed or UserInputService:GetFocusedTextBox() then
			return
		end
		if inputObject.KeyCode == TOGGLE_KEY then
			InventoryMenu.Toggle()
		end
	end)

	-- Keep the weapon list up to date while it's open
	local function watchContainer(container: Instance)
		container.ChildAdded:Connect(function(child)
			if child:IsA("Tool") then
				task.defer(rebuildWeapons)
			end
		end)
		container.ChildRemoved:Connect(function(child)
			if child:IsA("Tool") then
				task.defer(rebuildWeapons)
			end
		end)
	end
	local function watchBackpack()
		local backpack = player:FindFirstChildOfClass("Backpack")
		if backpack then
			watchContainer(backpack)
		end
	end
	player.ChildAdded:Connect(function(child)
		if child:IsA("Backpack") or child.Name == "StoredItems" then
			watchContainer(child)
			task.defer(rebuildWeapons)
		end
	end)
	local storedItems = player:FindFirstChild("StoredItems")
	if storedItems then
		watchContainer(storedItems)
	end
	watchBackpack()
	if player.Character then
		watchContainer(player.Character)
	end
	player.CharacterAdded:Connect(function(character)
		watchContainer(character)
		task.defer(rebuildWeapons)
	end)
end

return InventoryMenu
