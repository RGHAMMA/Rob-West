--[[
	WeaponsMenu: the "Weapons" button and the crafting list.
	Shows your faction's craftable weapons, what they cost, and whether you own them.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local WeaponsMenu = {}

local ROLES = {
	Tomahawk = "Hits hard up close. Press Q (or Throw) to throw it.",
	Spear = "Long reach. Press Q (or Throw) to throw it.",
	Axe = "Hits hard up close.",
	Shotgun = "Devastating up close.",
	DoubleBarrel = "Two big blasts up close, then reload.",
	Rifle = "Slow, but long range.",
	LeMat = "Five balls of shot in a tight spread, nine shots.",
	Dragoon = "A heavy revolver: slow, but hits hard.",
	Winchester = "Lever-action repeater: eight quick, accurate shots.",
	Sharps = "Sniper: one huge shot, then reload.",
	RollingBlock = "Sniper: one huge shot, quick to reload.",
}

local function ownedSet(): { [string]: boolean }
	local set = {}
	local text = player:GetAttribute("OwnedWeapons") or ""
	for name in string.gmatch(text, "[^,]+") do
		set[name] = true
	end
	return set
end

function WeaponsMenu.Start()
	local gui = Ui.ScreenGui("WeaponsMenu", 4)

	local open = Ui.Button({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.42, -66),
		Size = UDim2.fromOffset(170, 56),
		BackgroundColor3 = Color3.fromRGB(90, 70, 50),
		Text = "Weapons",
		Visible = false,
		Parent = gui,
	})

	local panel = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(620, 420),
		BackgroundColor3 = Ui.Colors.Panel,
		Visible = false,
		Parent = gui,
	}, { Ui.Corner(16), Ui.Padding(14) })
	Ui.Label({ Size = UDim2.new(1, -60, 0, 36), Text = "Craft weapons", MaxTextSize = 28, Parent = panel })
	local close = Ui.Button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(48, 40),
		BackgroundColor3 = Ui.Colors.Bad,
		Text = "X",
		Parent = panel,
	})
	-- scrolls: some factions can craft more weapons than fit
	local list = Ui.new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 1, -46),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 8,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Parent = panel,
	}, {
		Ui.new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})

	local function rebuild()
		for _, child in list:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		local faction = player:GetAttribute("Faction")
		if not faction then
			return
		end
		local owned = ownedSet()
		local tier = player:GetAttribute("BaseTier") or 0
		for i, name in Config.CraftableWeaponOrder do
			local weapon = Config.Weapons[name]
			if weapon.CraftableBy and table.find(weapon.CraftableBy, faction) then
				local row = Ui.new("Frame", {
					Size = UDim2.new(1, -12, 0, 70),
					BackgroundColor3 = Ui.Colors.PanelLight,
					LayoutOrder = i,
					Parent = list,
				}, { Ui.Corner(10) })
				Ui.Label({
					Position = UDim2.fromOffset(10, 4),
					Size = UDim2.new(0.6, -10, 0, 30),
					Text = weapon.DisplayName,
					TextXAlignment = Enum.TextXAlignment.Left,
					MaxTextSize = 22,
					Parent = row,
				})
				local cost = weapon.CraftCost
				Ui.Label({
					Position = UDim2.fromOffset(10, 36),
					Size = UDim2.new(0.6, -10, 0, 28),
					Text = `{ROLES[name] or ""}  Cost: {Rules.CostText(cost)}`,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = true,
					TextColor3 = Ui.Colors.Muted,
					MaxTextSize = 14,
					Parent = row,
				})
				local status: string
				local canCraft = false
				if owned[name] then
					status = "Owned"
				elseif tier < (weapon.RequiresTier or 0) then
					status = `Needs base tier {weapon.RequiresTier}`
				else
					status = "Craft"
					canCraft = true
				end
				local button = Ui.Button({
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -8, 0.5, 0),
					Size = UDim2.new(0.36, 0, 0, 52),
					BackgroundColor3 = if canCraft then Ui.Colors.Good else Ui.Colors.Disabled,
					AutoButtonColor = canCraft,
					Text = status,
					MaxTextSize = 20,
					Parent = row,
				})
				button.Activated:Connect(function()
					if canCraft then
						Remotes.WeaponAction:FireServer("Craft", name)
					end
				end)
			end
		end
	end

	local function refreshButton()
		open.Visible = player:GetAttribute("Faction") ~= nil
	end
	refreshButton()

	open.Activated:Connect(function()
		panel.Visible = not panel.Visible
		if panel.Visible then
			rebuild()
		end
	end)
	close.Activated:Connect(function()
		panel.Visible = false
	end)
	for _, attribute in { "Faction", "OwnedWeapons", "BaseTier" } do
		player:GetAttributeChangedSignal(attribute):Connect(function()
			refreshButton()
			if panel.Visible then
				rebuild()
			end
		end)
	end
end

return WeaponsMenu
