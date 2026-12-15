--[[
	FactionPicker: the "choose your faction" screen shown when you join.
	Factions that are too full (population balancing) are greyed out.
]]

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local FactionPicker = {}

local WEAPON_NAMES = { Bow = "Bow", SixShooter = "Single Action" }

function FactionPicker.Start()
	local gui = Ui.ScreenGui("FactionPicker", 10)

	local backdrop = Ui.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		Parent = gui,
	})

	local panel = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(760, 470),
		BackgroundColor3 = Ui.Colors.Panel,
		Parent = backdrop,
	}, { Ui.Corner(16), Ui.Padding(16) })

	Ui.Label({
		Size = UDim2.new(1, 0, 0, 44),
		Text = "Choose your faction",
		MaxTextSize = 36,
		Parent = panel,
	})
	Ui.Label({
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 0, 24),
		Text = "Each faction holds one resource. You'll need all three to build up your base.",
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 18,
		Parent = panel,
	})

	local row = Ui.new("Frame", {
		Position = UDim2.fromOffset(0, 84),
		Size = UDim2.new(1, 0, 1, -84),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		Ui.new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, 14),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})

	local refreshers = {}
	for i, name in Config.FactionOrder do
		local faction = Config.Factions[name]
		local card = Ui.new("Frame", {
			Size = UDim2.new(0, 230, 1, 0),
			BackgroundColor3 = Ui.Colors.PanelLight,
			LayoutOrder = i,
			Parent = row,
		}, { Ui.Corner(12) })
		Ui.new("Frame", {
			Size = UDim2.new(1, 0, 0, 12),
			BackgroundColor3 = faction.Color,
			Parent = card,
		}, { Ui.Corner(6) })
		Ui.Label({
			Position = UDim2.fromOffset(10, 20),
			Size = UDim2.new(1, -20, 0, 36),
			Text = faction.DisplayName,
			TextColor3 = faction.Color:Lerp(Color3.new(1, 1, 1), 0.35),
			MaxTextSize = 30,
			Parent = card,
		})
		Ui.Label({
			Position = UDim2.fromOffset(10, 60),
			Size = UDim2.new(1, -20, 0, 70),
			Text = faction.Blurb,
			TextWrapped = true,
			TextColor3 = Ui.Colors.Muted,
			MaxTextSize = 17,
			Parent = card,
		})
		Ui.Label({
			Position = UDim2.fromOffset(10, 136),
			Size = UDim2.new(1, -20, 0, 50),
			Text = `Resource: {faction.ResourceText or Config.ResourceInfo[faction.Resource].DisplayName}\nStarter: Knife + {WEAPON_NAMES[faction.RangedWeapon]}`,
			TextWrapped = true,
			MaxTextSize = 17,
			Parent = card,
		})
		local countLabel = Ui.Label({
			Position = UDim2.fromOffset(10, 192),
			Size = UDim2.new(1, -20, 0, 24),
			Text = "",
			TextColor3 = Ui.Colors.Muted,
			MaxTextSize = 17,
			Parent = card,
		})
		local join = Ui.Button({
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -12),
			Size = UDim2.new(1, -24, 0, 58),
			Text = "Join",
			MaxTextSize = 26,
			Parent = card,
		})
		join.Activated:Connect(function()
			if Rules.CanJoin(Rules.GetCounts(), name) then
				Remotes.ChooseFaction:FireServer(name)
			end
		end)

		refreshers[name] = function(counts)
			local canJoin = Rules.CanJoin(counts, name)
			countLabel.Text = `{counts[name]} player{if counts[name] == 1 then "" else "s"}`
			join.Text = if canJoin then "Join" else "Full - pick another"
			join.BackgroundColor3 = if canJoin then faction.Color else Ui.Colors.Disabled
			join.AutoButtonColor = canJoin
		end
	end

	local function refresh()
		local counts = Rules.GetCounts()
		for _, fn in refreshers do
			fn(counts)
		end
	end

	for _, name in Config.FactionOrder do
		local team = Teams:WaitForChild(Config.Factions[name].DisplayName) :: Team
		team.PlayerAdded:Connect(refresh)
		team.PlayerRemoved:Connect(refresh)
	end
	refresh()

	local function updateVisible()
		-- wait until saved progress has loaded, so returning players skip this
		gui.Enabled = player:GetAttribute("DataLoaded") == true and player:GetAttribute("Faction") == nil
	end
	updateVisible()
	player:GetAttributeChangedSignal("Faction"):Connect(updateVisible)
	player:GetAttributeChangedSignal("DataLoaded"):Connect(updateVisible)
end

return FactionPicker
