--[[
	StashUi: the window for your base's stash.

	Press E at the strongbox / chest at your base. The server checks you're
	there (and that the stash isn't locked by unpaid upkeep), then tells us to
	open this. Each resource row shows what you carry and what's stashed, with
	buttons to put in or take out. Below are your weapons: stash the ones you
	carry, take back the stashed ones. What's in the stash is never dropped
	when you go down; only a raid on your base can take some.

	The numbers come from attributes the server sets on you (Stash_<Resource>,
	StashCap, StashWeapons, StashWeaponSlots, OwnedWeapons). The server checks
	every action (Remotes.StashAction).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local StashAction = Remotes:WaitForChild("StashAction") :: RemoteEvent
local player = Players.LocalPlayer

local StashUi = {}

local window: Frame
local capLabel: TextLabel
local rowLabels: { [string]: TextLabel } = {}
local carriedList: Frame
local stashedList: Frame
local weaponsLabel: TextLabel

local ROW_HEIGHT = 40

local function have(resource: string): number
	local leaderstats = player:FindFirstChild("leaderstats")
	local value = leaderstats and leaderstats:FindFirstChild(resource)
	return if value and value:IsA("IntValue") then value.Value else 0
end

local function csv(attribute: string): { string }
	local list = {}
	for _, name in string.split(player:GetAttribute(attribute) or "", ",") do
		if name ~= "" and Config.Weapons[name] then
			table.insert(list, name)
		end
	end
	return list
end

local function fillWeaponButtons(frame: Frame, names: { string }, verb: string, action: string)
	for _, child in frame:GetChildren() do
		if child:IsA("GuiButton") or child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	if #names == 0 then
		Ui.Label({
			Size = UDim2.new(0, 160, 1, 0),
			Text = "(none)",
			TextColor3 = Ui.Colors.Muted,
			MaxTextSize = 16,
			Parent = frame,
		})
		return
	end
	for _, name in names do
		local button = Ui.Button({
			Size = UDim2.new(0, 150, 1, 0),
			BackgroundColor3 = if action == "PutWeapon" then Ui.Colors.Button else Ui.Colors.Good,
			Text = `{verb} {Config.Weapons[name].DisplayName}`,
			MaxTextSize = 15,
			Parent = frame,
		})
		button.Activated:Connect(function()
			StashAction:FireServer(action, name)
		end)
	end
end

local function refresh()
	if not window then
		return
	end
	local cap = player:GetAttribute("StashCap") or 0
	capLabel.Text = `Holds up to {cap} of each resource. Stashed things are safe when you go down; only a raid can take some.`
	for _, resource in Config.Resources do
		local label = rowLabels[resource]
		if label then
			label.Text = `{Config.ResourceInfo[resource].DisplayName}: carrying {have(resource)}, stashed {player:GetAttribute(`Stash_{resource}`) or 0}/{cap}`
		end
	end
	local stashed = csv("StashWeapons")
	local slots = player:GetAttribute("StashWeaponSlots") or 0
	weaponsLabel.Text = `Weapons ({#stashed}/{slots} slots)`
	-- crafted weapons you carry (starter weapons always stay with you)
	fillWeaponButtons(carriedList, csv("OwnedWeapons"), "Stash", "PutWeapon")
	fillWeaponButtons(stashedList, stashed, "Take", "TakeWeapon")
end

local function build(gui: ScreenGui)
	local rows = #Config.Resources
	local height = 70 + rows * (ROW_HEIGHT + 6) + 150 + 60
	window = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(640, height),
		BackgroundColor3 = Ui.Colors.Panel,
		Visible = false,
		Parent = gui,
	}, { Ui.Corner(16), Ui.Padding(14) })

	Ui.Label({ Size = UDim2.new(1, 0, 0, 30), Text = "Base stash", MaxTextSize = 26, Parent = window })
	capLabel = Ui.Label({
		Position = UDim2.fromOffset(0, 32),
		Size = UDim2.new(1, 0, 0, 30),
		Text = "",
		TextColor3 = Ui.Colors.Muted,
		TextWrapped = true,
		MaxTextSize = 14,
		Parent = window,
	})

	for i, resource in Config.Resources do
		local y = 68 + (i - 1) * (ROW_HEIGHT + 6)
		local row = Ui.new("Frame", {
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
			BackgroundColor3 = Ui.Colors.PanelLight,
			Parent = window,
		}, { Ui.Corner(8), Ui.Padding(4) })
		rowLabels[resource] = Ui.Label({
			Size = UDim2.new(0.44, 0, 1, 0),
			Text = resource,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = Config.ResourceInfo[resource].Color:Lerp(Color3.new(1, 1, 1), 0.4),
			MaxTextSize = 16,
			Parent = row,
		})
		local buttons = {
			{ "Put 10", "Put", 10, Ui.Colors.Button },
			{ "Put all", "Put", math.huge, Ui.Colors.Button },
			{ "Take 10", "Take", 10, Ui.Colors.Good },
			{ "Take all", "Take", math.huge, Ui.Colors.Good },
		}
		for k, spec in buttons do
			local button = Ui.Button({
				Position = UDim2.new(0.44 + (k - 1) * 0.14, 4, 0, 0),
				Size = UDim2.new(0.14, -4, 1, 0),
				BackgroundColor3 = spec[4],
				Text = spec[1],
				MaxTextSize = 15,
				Parent = row,
			})
			button.Activated:Connect(function()
				local amount = spec[3]
				if amount == math.huge then
					amount = 1000000
				end
				StashAction:FireServer(spec[2], resource, amount)
			end)
		end
	end

	local weaponsY = 68 + rows * (ROW_HEIGHT + 6) + 4
	weaponsLabel = Ui.Label({
		Position = UDim2.fromOffset(0, weaponsY),
		Size = UDim2.new(1, 0, 0, 24),
		Text = "Weapons",
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 18,
		Parent = window,
	})
	local function listFrame(y: number, title: string): Frame
		Ui.Label({
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.new(0, 110, 0, 40),
			Text = title,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = Ui.Colors.Muted,
			MaxTextSize = 15,
			Parent = window,
		})
		local frame = Ui.new("Frame", {
			Position = UDim2.fromOffset(110, y),
			Size = UDim2.new(1, -110, 0, 40),
			BackgroundTransparency = 1,
			Parent = window,
		}, {
			Ui.new("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				Padding = UDim.new(0, 6),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
		})
		return frame
	end
	carriedList = listFrame(weaponsY + 30, "You carry:")
	stashedList = listFrame(weaponsY + 76, "In the stash:")

	local done = Ui.Button({
		Position = UDim2.new(0, 0, 1, -46),
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundColor3 = Ui.Colors.Bad,
		Text = "Close",
		Parent = window,
	})
	done.Activated:Connect(function()
		window.Visible = false
	end)
end

function StashUi.Start()
	local gui = Ui.ScreenGui("Stash", 5)
	build(gui)

	StashAction.OnClientEvent:Connect(function(action: string)
		if action == "Open" then
			refresh()
			window.Visible = true
		end
	end)

	player.AttributeChanged:Connect(function(name)
		if window.Visible and (string.sub(name, 1, 6) == "Stash_" or name == "StashCap" or name == "StashWeapons" or name == "StashWeaponSlots" or name == "OwnedWeapons") then
			refresh()
		end
		if name == "BaseTier" and not player:GetAttribute("BaseTier") then
			window.Visible = false
		end
	end)
	task.spawn(function()
		local leaderstats = player:WaitForChild("leaderstats", math.huge)
		local function hook(value: Instance)
			if value:IsA("IntValue") then
				value.Changed:Connect(function()
					if window.Visible then
						refresh()
					end
				end)
			end
		end
		for _, value in leaderstats:GetChildren() do
			hook(value)
		end
		leaderstats.ChildAdded:Connect(hook)
	end)
end

return StashUi
