--[[
	BountyBoard: the jobs window that opens at the bounty board in town,
	plus a small "Current job" line on screen while you have one.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local BountyBoard = {}

local function rewardText(reward): string
	return Rules.CostText(reward)
end

function BountyBoard.Start()
	local gui = Ui.ScreenGui("BountyBoard", 6)

	local current = Ui.Label({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0.42, 190),
		Size = UDim2.fromOffset(240, 40),
		TextColor3 = Color3.fromRGB(255, 220, 140),
		TextStrokeTransparency = 0.4,
		TextWrapped = true,
		MaxTextSize = 15,
		Visible = false,
		Parent = gui,
	})

	local panel = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(640, 420),
		BackgroundColor3 = Ui.Colors.Panel,
		Visible = false,
		Parent = gui,
	}, { Ui.Corner(16), Ui.Padding(14) })
	Ui.Label({ Size = UDim2.new(1, -60, 0, 36), Text = "Bounty Board", MaxTextSize = 28, Parent = panel })
	local close = Ui.Button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(48, 40),
		BackgroundColor3 = Ui.Colors.Bad,
		Text = "X",
		Parent = panel,
	})
	local list = Ui.new("Frame", {
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 1, -46),
		BackgroundTransparency = 1,
		Parent = panel,
	}, { Ui.new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }) })

	local function rebuild()
		for _, child in list:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		local active = player:GetAttribute("Job")
		for i, job in Config.Bounties do
			local row = Ui.new("Frame", {
				Size = UDim2.new(1, 0, 0, 100),
				BackgroundColor3 = Ui.Colors.PanelLight,
				LayoutOrder = i,
				Parent = list,
			}, { Ui.Corner(10) })
			Ui.Label({
				Position = UDim2.fromOffset(10, 4),
				Size = UDim2.new(0.64, -10, 0, 28),
				Text = job.Title,
				TextXAlignment = Enum.TextXAlignment.Left,
				MaxTextSize = 20,
				Parent = row,
			})
			Ui.Label({
				Position = UDim2.fromOffset(10, 34),
				Size = UDim2.new(0.64, -10, 0, 62),
				Text = `{job.Text}\nReward: {rewardText(job.Reward)}`,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
				TextWrapped = true,
				TextColor3 = Ui.Colors.Muted,
				MaxTextSize = 14,
				Parent = row,
			})
			local isActive = active == job.Id
			local button = Ui.Button({
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -8, 0.5, 0),
				Size = UDim2.new(0.32, 0, 0, 56),
				BackgroundColor3 = if isActive then Ui.Colors.Bad elseif active then Ui.Colors.Disabled else Ui.Colors.Good,
				Text = if isActive then "Drop job" elseif active then "Busy" else "Take job",
				MaxTextSize = 20,
				Parent = row,
			})
			button.Activated:Connect(function()
				if isActive then
					Remotes.BountyAction:FireServer("Abandon")
				elseif not active then
					Remotes.BountyAction:FireServer("Accept", job.Id)
				end
			end)
		end
	end

	local function refreshCurrent()
		local id = player:GetAttribute("Job")
		local title = nil
		for _, job in Config.Bounties do
			if job.Id == id then
				title = job.Title
			end
		end
		current.Visible = title ~= nil
		current.Text = if title then `Job: {title}` else ""
		if panel.Visible then
			rebuild()
		end
	end
	refreshCurrent()
	player:GetAttributeChangedSignal("Job"):Connect(refreshCurrent)

	Remotes.BountyAction.OnClientEvent:Connect(function(action)
		if action == "Open" then
			rebuild()
			panel.Visible = true
		end
	end)
	close.Activated:Connect(function()
		panel.Visible = false
	end)
end

return BountyBoard
