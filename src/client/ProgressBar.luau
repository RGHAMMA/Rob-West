--[[
	ProgressBar: a bar across the lower middle of the screen for anything that
	takes longer than Config.ProgressBarMinSeconds (2 s):
	  - actions the server runs (chopping a tree, gathering lumber, picking up
	    gold, mining a rock): the server sets ProgressText / ProgressStart /
	    ProgressSeconds on the player (server Progress.luau);
	  - hold-to-use prompts that take longer than that (cracking a safe,
	    taming or stealing a horse, jumping a mine claim...): drawn here while
	    you hold the key.
	It shows what's happening, fills left to right and counts down the seconds.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Ui = require(script.Parent.Ui)

local player = Players.LocalPlayer

local ProgressBar = {}

local frame: Frame
local fill: Frame
local label: TextLabel
local timeLabel: TextLabel

-- The hold prompt being held right now (client-side bar)
local holding: { Text: string, Start: number, Seconds: number }? = nil

local function current(): (string?, number, number)
	local start = player:GetAttribute("ProgressStart")
	local seconds = player:GetAttribute("ProgressSeconds")
	if typeof(start) == "number" and typeof(seconds) == "number" and seconds > 0 then
		local text = player:GetAttribute("ProgressText")
		local p = (Workspace:GetServerTimeNow() - start) / seconds
		return if typeof(text) == "string" then text else "Working", p, seconds * (1 - p)
	end
	if holding then
		local p = (os.clock() - holding.Start) / holding.Seconds
		return holding.Text, p, holding.Seconds * (1 - p)
	end
	return nil, 0, 0
end

local function build()
	local gui = Ui.ScreenGui("ProgressBar", 5)
	frame = Ui.new("Frame", {
		Name = "Bar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(320, 46),
		BackgroundColor3 = Ui.Colors.Panel,
		BackgroundTransparency = 0.25,
		Visible = false,
		Parent = gui,
	}, { Ui.Corner(10) })
	label = Ui.Label({
		Position = UDim2.fromOffset(12, 4),
		Size = UDim2.new(1, -80, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 16,
		Text = "",
		Parent = frame,
	})
	timeLabel = Ui.Label({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 4),
		Size = UDim2.fromOffset(64, 18),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 15,
		Text = "",
		Parent = frame,
	})
	local track = Ui.new("Frame", {
		Position = UDim2.new(0, 12, 0, 27),
		Size = UDim2.new(1, -24, 0, 10),
		BackgroundColor3 = Color3.fromRGB(30, 20, 12),
		BorderSizePixel = 0,
		Parent = frame,
	}, { Ui.Corner(5) })
	fill = Ui.new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Ui.Colors.Button,
		BorderSizePixel = 0,
		Parent = track,
	}, { Ui.Corner(5) })
end

function ProgressBar.Start()
	build()

	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt: ProximityPrompt)
		if prompt.HoldDuration > Config.ProgressBarMinSeconds then
			holding = { Text = prompt.ActionText, Start = os.clock(), Seconds = prompt.HoldDuration }
		end
	end)
	ProximityPromptService.PromptButtonHoldEnded:Connect(function()
		holding = nil
	end)
	ProximityPromptService.PromptTriggered:Connect(function()
		holding = nil
	end)

	RunService.RenderStepped:Connect(function()
		local text, p, left = current()
		if not text or p >= 1 then
			if holding and p >= 1 then
				holding = nil
			end
			frame.Visible = false
			return
		end
		frame.Visible = true
		label.Text = text
		timeLabel.Text = `{math.ceil(math.max(0, left))}s`
		fill.Size = UDim2.fromScale(math.clamp(p, 0, 1), 1)
	end)
end

return ProgressBar
