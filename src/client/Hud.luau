--[[
	Hud: area label, base button and pop-up messages.
	(Resources, dynamite and nitro are in the Inventory panel: InventoryMenu.)
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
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

-- Fades a label (and its background) out over `seconds`, then hides it.
-- Returns straight away; showing the label again cancels the fade.
local function fadeOut(label: TextLabel, seconds: number, backgroundTransparency: number?)
	local stamp = os.clock()
	label:SetAttribute("FadeStamp", stamp)
	local goal: { [string]: any } = { TextTransparency = 1, TextStrokeTransparency = 1 }
	if backgroundTransparency then
		goal.BackgroundTransparency = 1
	end
	local tween = TweenService:Create(label, TweenInfo.new(seconds), goal)
	tween:Play()
	tween.Completed:Connect(function()
		if label:GetAttribute("FadeStamp") == stamp then
			label.Visible = false
		end
	end)
end

-- Shows a label fully, then fades it after `holdSeconds`.
local function flashLabel(label: TextLabel, holdSeconds: number, strokeTransparency: number, backgroundTransparency: number?)
	local stamp = os.clock()
	label:SetAttribute("FadeStamp", stamp)
	label.TextTransparency = 0
	label.TextStrokeTransparency = strokeTransparency
	if backgroundTransparency then
		label.BackgroundTransparency = backgroundTransparency
	end
	label.Visible = true
	task.delay(holdSeconds, function()
		if label:GetAttribute("FadeStamp") == stamp then
			fadeOut(label, 1, backgroundTransparency)
		end
	end)
end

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
		Size = UDim2.fromOffset(360, 26),
		BackgroundTransparency = 0.2,
		BackgroundColor3 = color,
		Text = text,
		MaxTextSize = 16,
		LayoutOrder = toastCounter,
		Parent = toastList,
	})
	Ui.Corner(6).Parent = toast
	Ui.Padding(3).Parent = toast

	-- keep at most 3 on screen
	local toasts = {}
	for _, child in toastList:GetChildren() do
		if child:IsA("TextLabel") then
			table.insert(toasts, child)
		end
	end
	if #toasts > 3 then
		table.sort(toasts, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		toasts[1]:Destroy()
	end
	task.delay(3, function()
		if toast.Parent then
			TweenService:Create(toast, TweenInfo.new(0.6), { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
		end
	end)
	task.delay(3.6, function()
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

-- The area name pops up when you walk into a new area, stays 7 seconds, then fades.
local AREA_TITLE_SECONDS = 7

local function buildZoneLabels(gui: ScreenGui)
	local zoneLabel = Ui.Label({
		Name = "Zone",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 100),
		Size = UDim2.fromOffset(460, 32),
		TextStrokeTransparency = 0.4,
		MaxTextSize = 26,
		Text = "",
		Visible = false,
		Parent = gui,
	})
	local underdogLabel = Ui.Label({
		Name = "Underdog",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 132),
		Size = UDim2.fromOffset(420, 18),
		TextColor3 = Color3.fromRGB(255, 220, 120),
		TextStrokeTransparency = 0.5,
		MaxTextSize = 15,
		Text = `Underdog bonus: +{math.floor(Config.Balance.UnderdogGatherBonus * 100)}% gathering`,
		Visible = false,
		Parent = gui,
	})

	local lastText = ""
	local function flash()
		flashLabel(zoneLabel, AREA_TITLE_SECONDS, 0.4)
		local faction = player:GetAttribute("Faction")
		if faction ~= nil and Rules.IsUnderdog(Rules.GetCounts(), faction) then
			flashLabel(underdogLabel, AREA_TITLE_SECONDS, 0.5)
		end
	end
	-- Show it again after respawning or switching faction
	player.CharacterAdded:Connect(function()
		lastText = ""
	end)
	player:GetAttributeChangedSignal("Faction"):Connect(function()
		lastText = ""
	end)

	task.spawn(function()
		while true do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local faction = player:GetAttribute("Faction")
			if root and root:IsA("BasePart") and faction then
				local text = Zones.Describe(root.Position, faction)
				if text ~= lastText then
					lastText = text
					zoneLabel.Text = text
					flash()
				end
			end
			task.wait(0.3)
		end
	end)
end

-- Right-hand button stack (Inventory, Map and Horse are made by their own modules):
--   Horse      y = -170  (Dismount / Whistle for horse, only if you own a horse)
--   Inventory  y = -120
--   Map        y = -70
--   Base       y = -20   (Place only shows inside your faction's area)
--   Toll booth y = +30   (Outlaws)
Hud.StackButtonSize = UDim2.fromOffset(130, 44)
Hud.StackX = -16
Hud.StackY = { Horse = -170, Inventory = -120, Map = -70, Base = -20, TollBooth = 30 }

local function buildBaseButton(gui: ScreenGui)
	local button = Ui.Button({
		Name = "Base",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, Hud.StackX, 0.42, Hud.StackY.Base),
		Size = Hud.StackButtonSize,
		Text = "",
		MaxTextSize = 16,
		Visible = false,
		Parent = gui,
	})

	local inArea = false
	local function refresh()
		local faction = player:GetAttribute("Faction")
		if not faction then
			button.Visible = false
			return
		end
		local names = Config.Bases.TierNames[faction]
		local tier = player:GetAttribute("BaseTier") or 0
		if tier == 0 then
			-- only inside your own faction's area, where it can go
			button.Visible = inArea
			button.Text = `Place {names[1]}`
			button.BackgroundColor3 = Ui.Colors.Button
		elseif tier < Config.Bases.MaxTier then
			button.Visible = true
			button.Text = "Upgrade base"
			button.BackgroundColor3 = Ui.Colors.Good
		else
			button.Visible = false
		end
	end
	refresh()
	player:GetAttributeChangedSignal("Faction"):Connect(refresh)
	player:GetAttributeChangedSignal("BaseTier"):Connect(refresh)

	task.spawn(function()
		while true do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local faction = player:GetAttribute("Faction")
			local now = false
			if faction and root and root:IsA("BasePart") then
				now = Zones.GetZone(root.Position) == faction
			end
			if now ~= inArea then
				inArea = now
				refresh()
			end
			task.wait(0.4)
		end
	end)

	button.Activated:Connect(function()
		local tier = player:GetAttribute("BaseTier") or 0
		if tier == 0 then
			Remotes.BaseAction:FireServer("Place")
		elseif tier < Config.Bases.MaxTier then
			local cost = Config.Bases.UpgradeCost[tier + 1]
			Hud.Toast(`Upgrading costs {Rules.CostText(cost)}`)
			Remotes.BaseAction:FireServer("Upgrade")
		end
	end)
end

-- Outlaws only: build a toll booth for passive gunpowder.
local function buildTollBoothButton(gui: ScreenGui)
	local cost = Config.Collectors.Cost
	local button = Ui.Button({
		Name = "TollBooth",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, Hud.StackX, 0.42, Hud.StackY.TollBooth),
		Size = Hud.StackButtonSize,
		BackgroundColor3 = Config.Factions.Outlaws.Color,
		Text = `Toll booth ({cost.Gold} each)`,
		MaxTextSize = 15,
		Visible = false,
		Parent = gui,
	})
	local collectorsLabel = Ui.Label({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, Hud.StackX, 0.42, Hud.StackY.TollBooth + 48),
		Size = UDim2.fromOffset(130, 20),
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
		collectorsLabel.Position = UDim2.new(1, Hud.StackX, 0.42, if faction == "Outlaws" then Hud.StackY.TollBooth + 48 else Hud.StackY.TollBooth)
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
	-- Small timer pills in Roblox's top bar, just right of the menu and chat buttons.
	-- GuiService.TopbarInset is the free space in the top bar, so this follows
	-- the chat button on PC, phone and tablet.
	local GuiService = game:GetService("GuiService")
	local topGui = Ui.new("ScreenGui", {
		Name = "HudTopbar",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 1,
		Parent = player:WaitForChild("PlayerGui"),
	})
	local timers = Ui.new("Frame", {
		Name = "Timers",
		BackgroundTransparency = 1,
		Parent = topGui,
	}, {
		Ui.new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	local function placeTimers()
		local inset = GuiService.TopbarInset
		local height = if inset.Height > 0 then inset.Height else 36
		timers.Position = UDim2.fromOffset(inset.Min.X + 6, inset.Min.Y)
		timers.Size = UDim2.fromOffset(math.max(200, inset.Width - 12), height)
	end
	placeTimers()
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(placeTimers)
	local function pill(name: string, order: number, color: Color3): TextLabel
		local label = Ui.Label({
			Name = name,
			Size = UDim2.fromOffset(0, 28),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = Ui.Colors.Panel,
			BackgroundTransparency = 0.35,
			TextColor3 = color,
			TextScaled = false,
			TextSize = 14,
			LayoutOrder = order,
			Text = "",
			Visible = false,
			Parent = timers,
		})
		Ui.Corner(14).Parent = label
		Ui.new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), Parent = label })
		return label
	end
	local trainLabel = pill("Train", 1, Color3.fromRGB(255, 200, 110))
	task.spawn(function()
		while true do
			local status = Workspace:GetAttribute("TrainStatus")
			local nextAt = Workspace:GetAttribute("TrainNextAt")
			if status == "Running" then
				trainLabel.Text = "Nitro Express: running!"
			elseif nextAt then
				local left = math.max(0, math.floor(nextAt - Workspace:GetServerTimeNow()))
				trainLabel.Text = string.format("Nitro Express %d:%02d", left // 60, left % 60)
			else
				trainLabel.Text = ""
			end
			trainLabel.Visible = trainLabel.Text ~= ""
			task.wait(1)
		end
	end)

	-- Weekly event line
	local eventLabel = pill("Event", 2, Color3.fromRGB(255, 225, 150))
	task.spawn(function()
		while true do
			local name = Workspace:GetAttribute("Event")
			local at = Workspace:GetAttribute("EventAt")
			local info = name and Config.Events.Info[name]
			if info and at then
				local left = math.max(0, math.floor(at - Workspace:GetServerTimeNow()))
				local clock = string.format("%d:%02d", left // 60, left % 60)
				if Workspace:GetAttribute("EventActive") then
					eventLabel.Text = `{info.DisplayName} now! {clock}`
					eventLabel.TextColor3 = Color3.fromRGB(255, 170, 90)
				else
					eventLabel.Text = `{info.DisplayName} {clock}`
					eventLabel.TextColor3 = Color3.fromRGB(255, 225, 150)
				end
			else
				eventLabel.Text = ""
			end
			eventLabel.Visible = eventLabel.Text ~= ""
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
		Position = UDim2.new(0.5, 0, 0, 154),
		Size = UDim2.fromOffset(340, 26),
		BackgroundColor3 = Color3.fromRGB(150, 25, 20),
		BackgroundTransparency = 0.15,
		MaxTextSize = 15,
		Visible = false,
		Parent = gui,
	})
	Ui.Corner(6).Parent = banner
	Ui.Padding(3).Parent = banner
	task.spawn(function()
		while true do
			local wanted = player:GetAttribute("Wanted") == true
			banner.Visible = wanted
			if wanted then
				local endsAt = player:GetAttribute("WantedEndsAt") or 0
				local left = math.max(0, math.floor(endsAt - Workspace:GetServerTimeNow()))
				local clock = string.format("%d:%02d", left // 60, left % 60)
				if player:GetAttribute("WantedState") == "AtBase" then
					banner.Text = `WANTED - safe at home, clears in {clock}`
				else
					banner.Text = `WANTED - get to your base! {clock}`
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
		Size = UDim2.fromOffset(480, 30),
		BackgroundColor3 = Ui.Colors.Panel,
		BackgroundTransparency = 0.3,
		TextWrapped = true,
		MaxTextSize = 15,
		Visible = false,
		Parent = gui,
	})
	Ui.Corner(8).Parent = hint
	Ui.Padding(4).Parent = hint
	local HINT_SECONDS = 4 -- the hint shows when you switch weapons, then fades
	local lastHint = ""

	local function isTouch(): boolean
		return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	end

	local function refresh()
		local faction = player:GetAttribute("Faction")
		local character = player.Character
		if not faction or not character then
			hint.Visible = false
			lastHint = ""
			return
		end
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
				else `{weapon.DisplayName} ready: hold right-click to aim, click to shoot, R to reload. Shoot deer and buffalo for meat and hides!`
		end
	end

	local function show()
		refresh()
		if hint.Text ~= lastHint and player:GetAttribute("Faction") and player.Character then
			lastHint = hint.Text
			flashLabel(hint, HINT_SECONDS, 1, 0.3)
		end
	end

	local function watch(character: Model)
		lastHint = ""
		show()
		character.ChildAdded:Connect(show)
		character.ChildRemoved:Connect(show)
	end
	if player.Character then
		watch(player.Character)
	end
	player.CharacterAdded:Connect(watch)
	player:GetAttributeChangedSignal("Faction"):Connect(show)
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
		Position = UDim2.new(0.5, 0, 0, 4),
		Size = UDim2.fromOffset(360, 90),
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

	buildZoneLabels(gui)
	buildBaseButton(gui)
	buildWeaponHint(gui)
	buildTollBoothButton(gui)
	buildTrainWidgets(gui)
	buildWantedBanner(gui)

	Remotes.Notify.OnClientEvent:Connect(Hud.Toast)
end

return Hud
