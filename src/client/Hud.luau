--[[
	Hud: resource bar, area label, base button and pop-up messages.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local Hud = {}

local toastList: Frame
local hitLabel: TextLabel
local toastCounter = 0

function Hud.Toast(text: string, kind: string?)
	if not toastList then
		return
	end
	toastCounter += 1
	local color = if kind == "error"
		then Ui.Colors.Bad
		elseif kind == "gain" then Ui.Colors.Good
		elseif kind == "event" then Color3.fromRGB(190, 130, 30)
		else Ui.Colors.PanelLight
	local toast = Ui.Label({
		Size = UDim2.fromOffset(460, 34),
		BackgroundTransparency = 0.15,
		BackgroundColor3 = color,
		Text = text,
		MaxTextSize = 20,
		LayoutOrder = toastCounter,
		Parent = toastList,
	})
	Ui.Corner(8).Parent = toast
	Ui.Padding(4).Parent = toast

	-- keep at most 4 on screen
	local toasts = {}
	for _, child in toastList:GetChildren() do
		if child:IsA("TextLabel") then
			table.insert(toasts, child)
		end
	end
	if #toasts > 4 then
		table.sort(toasts, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		toasts[1]:Destroy()
	end
	task.delay(3, function()
		toast:Destroy()
	end)
end

function Hud.ShowHit(keepText: boolean?)
	if not hitLabel then
		return
	end
	if not keepText then
		hitLabel.Text = "HIT"
		hitLabel.TextColor3 = Color3.fromRGB(255, 90, 70)
	else
		hitLabel.TextColor3 = Color3.fromRGB(255, 240, 200)
	end
	hitLabel.Visible = true
	local stamp = os.clock()
	hitLabel:SetAttribute("Stamp", stamp)
	task.delay(0.35, function()
		if hitLabel:GetAttribute("Stamp") == stamp then
			hitLabel.Visible = false
		end
	end)
end

local function buildResourceBar(gui: ScreenGui)
	local bar = Ui.new("Frame", {
		Name = "Resources",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(740, 44),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		Ui.new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})

	local leaderstats = player:WaitForChild("leaderstats")
	for i, resource in Config.Resources do
		local info = Config.ResourceInfo[resource]
		local pill = Ui.new("Frame", {
			Size = UDim2.fromOffset(140, 44),
			BackgroundColor3 = Ui.Colors.Panel,
			BackgroundTransparency = 0.1,
			LayoutOrder = i,
			Parent = bar,
		}, { Ui.Corner(22) })
		Ui.new("Frame", {
			Size = UDim2.fromOffset(26, 26),
			Position = UDim2.fromOffset(10, 9),
			BackgroundColor3 = info.Color,
			Parent = pill,
		}, { Ui.Corner(13) })
		local label = Ui.Label({
			Size = UDim2.new(1, -48, 1, -12),
			Position = UDim2.fromOffset(42, 6),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 22,
			Parent = pill,
		})
		local value = leaderstats:WaitForChild(resource) :: IntValue
		local function refresh()
			label.Text = `{info.DisplayName} {value.Value}`
		end
		refresh()
		value.Changed:Connect(refresh)
	end

	-- Dynamite (only shown when you have some)
	local dynamitePill = Ui.new("Frame", {
		Size = UDim2.fromOffset(120, 44),
		BackgroundColor3 = Color3.fromRGB(150, 35, 30),
		BackgroundTransparency = 0.1,
		LayoutOrder = 10,
		Visible = false,
		Parent = bar,
	}, { Ui.Corner(22) })
	local dynamiteLabel = Ui.Label({
		Size = UDim2.new(1, -16, 1, -12),
		Position = UDim2.fromOffset(8, 6),
		MaxTextSize = 22,
		Parent = dynamitePill,
	})
	-- Nitroglycerin (only shown while you carry some)
	local nitroPill = Ui.new("Frame", {
		Size = UDim2.fromOffset(150, 44),
		BackgroundColor3 = Color3.fromRGB(200, 150, 20),
		BackgroundTransparency = 0.1,
		LayoutOrder = 11,
		Visible = false,
		Parent = bar,
	}, { Ui.Corner(22) })
	local nitroLabel = Ui.Label({
		Size = UDim2.new(1, -16, 1, -12),
		Position = UDim2.fromOffset(8, 6),
		MaxTextSize = 22,
		Parent = nitroPill,
	})
	local function refreshNitro()
		local count = player:GetAttribute("Nitro") or 0
		nitroPill.Visible = count > 0
		nitroLabel.Text = `Nitro {count} (fragile!)`
	end
	refreshNitro()
	player:GetAttributeChangedSignal("Nitro"):Connect(refreshNitro)

	local function refreshDynamite()
		local count = player:GetAttribute("Dynamite") or 0
		dynamitePill.Visible = count > 0
		dynamiteLabel.Text = `Dynamite {count}`
	end
	refreshDynamite()
	player:GetAttributeChangedSignal("Dynamite"):Connect(refreshDynamite)
end

local function buildZoneLabels(gui: ScreenGui)
	local zoneLabel = Ui.Label({
		Name = "Zone",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 58),
		Size = UDim2.fromOffset(420, 28),
		TextStrokeTransparency = 0.4,
		MaxTextSize = 22,
		Text = "",
		Parent = gui,
	})
	local underdogLabel = Ui.Label({
		Name = "Underdog",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 86),
		Size = UDim2.fromOffset(420, 20),
		TextColor3 = Color3.fromRGB(255, 220, 120),
		TextStrokeTransparency = 0.5,
		MaxTextSize = 16,
		Text = `Underdog bonus: +{math.floor(Config.Balance.UnderdogGatherBonus * 100)}% gathering`,
		Visible = false,
		Parent = gui,
	})

	task.spawn(function()
		while true do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local faction = player:GetAttribute("Faction")
			if root and root:IsA("BasePart") then
				zoneLabel.Text = Zones.Describe(root.Position, faction)
			end
			underdogLabel.Visible = faction ~= nil and Rules.IsUnderdog(Rules.GetCounts(), faction)
			task.wait(0.3)
		end
	end)
end

local function buildBaseButton(gui: ScreenGui)
	local holder = Ui.new("Frame", {
		Name = "Base",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -16, 0.42, 0),
		Size = UDim2.fromOffset(220, 110),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	local info = Ui.Label({
		Size = UDim2.new(1, 0, 0, 40),
		TextStrokeTransparency = 0.4,
		MaxTextSize = 16,
		TextWrapped = true,
		Parent = holder,
	})
	local button = Ui.Button({
		Position = UDim2.fromOffset(0, 44),
		Size = UDim2.new(1, 0, 0, 60),
		Text = "",
		Parent = holder,
	})

	local function refresh()
		local faction = player:GetAttribute("Faction")
		holder.Visible = faction ~= nil
		if not faction then
			return
		end
		local names = Config.Bases.TierNames[faction]
		local tier = player:GetAttribute("BaseTier") or 0
		if tier == 0 then
			info.Text = `Stand in {Config.Factions[faction].AreaName}, away from the camp`
			button.Text = `Place {names[1]}`
			button.BackgroundColor3 = Ui.Colors.Button
		elseif tier < Config.Bases.MaxTier then
			local cost = Config.Bases.UpgradeCost[tier + 1]
			info.Text = `Upgrade costs {Rules.CostText(cost)}`
			button.Text = `Upgrade to {names[tier + 1]}`
			button.BackgroundColor3 = Ui.Colors.Good
		else
			info.Text = "More tiers coming soon"
			button.Text = names[tier]
			button.BackgroundColor3 = Ui.Colors.Disabled
		end
	end
	refresh()
	player:GetAttributeChangedSignal("Faction"):Connect(refresh)
	player:GetAttributeChangedSignal("BaseTier"):Connect(refresh)

	button.Activated:Connect(function()
		local tier = player:GetAttribute("BaseTier") or 0
		if tier == 0 then
			Remotes.BaseAction:FireServer("Place")
		elseif tier < Config.Bases.MaxTier then
			Remotes.BaseAction:FireServer("Upgrade")
		end
	end)
end

-- Outlaws only: build a toll booth for passive gunpowder.
local function buildTollBoothButton(gui: ScreenGui)
	local cost = Config.Collectors.Cost
	local button = Ui.Button({
		Name = "TollBooth",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -16, 0.42, 120),
		Size = UDim2.fromOffset(220, 60),
		BackgroundColor3 = Config.Factions.Outlaws.Color,
		Text = `Build toll booth ({cost.Gold} each)`,
		MaxTextSize = 18,
		Visible = false,
		Parent = gui,
	})
	local collectorsLabel = Ui.Label({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0.42, 154),
		Size = UDim2.fromOffset(220, 24),
		TextStrokeTransparency = 0.4,
		MaxTextSize = 15,
		Visible = false,
		Parent = gui,
	})
	local function refresh()
		local faction = player:GetAttribute("Faction")
		button.Visible = faction == "Outlaws"
		local count = player:GetAttribute("Collectors") or 0
		collectorsLabel.Visible = faction ~= nil and count > 0
		collectorsLabel.Position = if faction == "Outlaws" then UDim2.new(1, -16, 0.42, 154) else UDim2.new(1, -16, 0.42, 60)
		collectorsLabel.Text = `Collectors: {count}/{Config.Collectors.MaxPerPlayer}`
	end
	refresh()
	player:GetAttributeChangedSignal("Faction"):Connect(refresh)
	player:GetAttributeChangedSignal("Collectors"):Connect(refresh)
	button.Activated:Connect(function()
		Remotes.CollectorAction:FireServer("TollBooth")
	end)
end

-- Nitro Express countdown, and the Craft dynamite button.
local function buildTrainWidgets(gui: ScreenGui)
	local Workspace = game:GetService("Workspace")
	local trainLabel = Ui.Label({
		Name = "Train",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 108),
		Size = UDim2.fromOffset(420, 22),
		TextColor3 = Color3.fromRGB(255, 200, 110),
		TextStrokeTransparency = 0.4,
		MaxTextSize = 17,
		Text = "",
		Parent = gui,
	})
	task.spawn(function()
		while true do
			local status = Workspace:GetAttribute("TrainStatus")
			local nextAt = Workspace:GetAttribute("TrainNextAt")
			if status == "Running" then
				trainLabel.Text = "The Nitro Express is running!"
			elseif nextAt then
				local left = math.max(0, math.floor(nextAt - Workspace:GetServerTimeNow()))
				trainLabel.Text = string.format("Nitro Express in %d:%02d", left // 60, left % 60)
			else
				trainLabel.Text = ""
			end
			task.wait(1)
		end
	end)

	-- Weekly event line
	local eventLabel = Ui.Label({
		Name = "Event",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 130),
		Size = UDim2.fromOffset(460, 22),
		TextColor3 = Color3.fromRGB(255, 225, 150),
		TextStrokeTransparency = 0.4,
		MaxTextSize = 17,
		Text = "",
		Parent = gui,
	})
	task.spawn(function()
		while true do
			local name = Workspace:GetAttribute("Event")
			local at = Workspace:GetAttribute("EventAt")
			local info = name and Config.Events.Info[name]
			if info and at then
				local left = math.max(0, math.floor(at - Workspace:GetServerTimeNow()))
				local clock = string.format("%d:%02d", left // 60, left % 60)
				if Workspace:GetAttribute("EventActive") then
					eventLabel.Text = `{info.DisplayName} happening now! ({clock} left)`
				else
					eventLabel.Text = `This week: {info.DisplayName}, next in {clock}`
				end
			else
				eventLabel.Text = ""
			end
			task.wait(1)
		end
	end)

	local recipe = Config.DynamiteRecipe
	local craft = Ui.Button({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.42, 66),
		Size = UDim2.fromOffset(170, 56),
		BackgroundColor3 = Color3.fromRGB(170, 40, 35),
		Text = `Craft {recipe.Makes} dynamite ({recipe.Nitro} nitro + {recipe.Gunpowder} gunpowder)`,
		MaxTextSize = 15,
		Visible = false,
		Parent = gui,
	})
	local function refresh()
		craft.Visible = (player:GetAttribute("Nitro") or 0) > 0
	end
	refresh()
	player:GetAttributeChangedSignal("Nitro"):Connect(refresh)
	craft.Activated:Connect(function()
		Remotes.CraftDynamite:FireServer()
	end)
end

-- Red WANTED banner with the time left.
local function buildWantedBanner(gui: ScreenGui)
	local Workspace = game:GetService("Workspace")
	local banner = Ui.Label({
		Name = "Wanted",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 290),
		Size = UDim2.fromOffset(520, 46),
		BackgroundColor3 = Color3.fromRGB(150, 25, 20),
		BackgroundTransparency = 0.1,
		TextWrapped = true,
		MaxTextSize = 20,
		Visible = false,
		Parent = gui,
	})
	Ui.Corner(10).Parent = banner
	Ui.Padding(6).Parent = banner
	task.spawn(function()
		while true do
			local wanted = player:GetAttribute("Wanted") == true
			banner.Visible = wanted
			if wanted then
				local endsAt = player:GetAttribute("WantedEndsAt") or 0
				local left = math.max(0, math.floor(endsAt - Workspace:GetServerTimeNow()))
				local clock = string.format("%d:%02d", left // 60, left % 60)
				if player:GetAttribute("WantedState") == "AtBase" then
					banner.Text = `WANTED - made it home. Clears in {clock}`
				else
					banner.Text = `WANTED - lawmen are hunting you! Get to your base. ({clock})`
				end
			end
			task.wait(0.5)
		end
	end)
end

-- Tells you how to use your weapons, so the controls are obvious.
local function buildWeaponHint(gui: ScreenGui)
	local hint = Ui.Label({
		Name = "WeaponHint",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -100),
		Size = UDim2.fromOffset(560, 40),
		BackgroundColor3 = Ui.Colors.Panel,
		BackgroundTransparency = 0.25,
		TextWrapped = true,
		MaxTextSize = 18,
		Visible = false,
		Parent = gui,
	})
	Ui.Corner(10).Parent = hint
	Ui.Padding(6).Parent = hint

	local function isTouch(): boolean
		return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	end

	local function refresh()
		local faction = player:GetAttribute("Faction")
		local character = player.Character
		if not faction or not character then
			hint.Visible = false
			return
		end
		hint.Visible = true
		local rangedName = if Config.Factions[faction].RangedWeapon == "Bow" then "Bow" else "Six-shooter"
		local tool = character:FindFirstChildOfClass("Tool")
		local weaponName = tool and tool:GetAttribute("Weapon")
		local weapon = weaponName and Config.Weapons[weaponName]
		local action = if isTouch() then "tap" else "click"
		if not weapon then
			hint.Text = if isTouch()
				then `Tap a weapon at the bottom of the screen to hold it (Knife, {rangedName}...)`
				else `Press 1 for Knife, 2 for {rangedName}, 3+ for other weapons (or click them at the bottom)`
		elseif weapon.Throw then
			hint.Text = if isTouch()
				then `{weapon.DisplayName} ready: tap to strike up close, press Throw to throw it`
				else `{weapon.DisplayName} ready: click to strike up close, press Q to throw it`
		elseif weapon.Kind == "Melee" then
			hint.Text = `{weapon.DisplayName} ready: get close and {action} to strike`
		else
			hint.Text = if isTouch()
				then `{weapon.DisplayName} ready: tap Aim to aim, tap to shoot. Shoot deer and buffalo for meat and hides!`
				else `{weapon.DisplayName} ready: hold right-click to aim, click to shoot. Shoot deer and buffalo for meat and hides!`
		end
	end

	local function watch(character: Model)
		refresh()
		character.ChildAdded:Connect(refresh)
		character.ChildRemoved:Connect(refresh)
	end
	if player.Character then
		watch(player.Character)
	end
	player.CharacterAdded:Connect(watch)
	player:GetAttributeChangedSignal("Faction"):Connect(refresh)
end

-- Quick on-screen feedback when you swing or shoot (so you can tell it worked).
function Hud.Flash(text: string)
	if not hitLabel then
		return
	end
	hitLabel.Text = text
	Hud.ShowHit(true)
end

function Hud.Start()
	local gui = Ui.ScreenGui("Hud", 1)

	toastList = Ui.new("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 154),
		Size = UDim2.fromOffset(460, 160),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		Ui.new("UIListLayout", {
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, 4),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})

	hitLabel = Ui.Label({
		Name = "Hit",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(120, 34),
		Text = "HIT",
		TextColor3 = Color3.fromRGB(255, 90, 70),
		TextStrokeTransparency = 0.2,
		Visible = false,
		Parent = gui,
	})

	buildResourceBar(gui)
	buildZoneLabels(gui)
	buildBaseButton(gui)
	buildWeaponHint(gui)
	buildTollBoothButton(gui)
	buildTrainWidgets(gui)
	buildWantedBanner(gui)

	Remotes.Notify.OnClientEvent:Connect(Hud.Toast)
end

return Hud
