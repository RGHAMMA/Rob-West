--[[
	TradeUi: player-to-player trading on the client.
	  - Puts a "Trade" prompt over every other player (T key, or tap on a phone).
	  - Shows the "X wants to trade" pop-up.
	  - Shows the trade window: set what you give, see what they give, press Ready.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ui = require(script.Parent.Ui)
local Hud = require(script.Parent.Hud)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TradeAction = Remotes:WaitForChild("TradeAction") :: RemoteEvent
local TradeEvent = Remotes:WaitForChild("TradeEvent") :: RemoteEvent
local localPlayer = Players.LocalPlayer

local TradeUi = {}

local window: Frame
local myOffer: { [string]: number } = {}
local myAmountLabels: { [string]: TextLabel } = {}
local theirAmountLabels: { [string]: TextLabel } = {}
local titleLabel: TextLabel
local statusLabel: TextLabel
local readyButton: TextButton
local amReady = false
local countdownEndsAt: number? = nil
local countdownToken = 0

---------------------------------------------------------------------------
-- Trade prompts over other players
---------------------------------------------------------------------------

local function addPrompt(other: Player, character: Model)
	-- With streaming on, far-away characters arrive later, so wait as long as needed
	local root = character:WaitForChild("HumanoidRootPart", math.huge)
	if not root or not character.Parent then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TradePrompt"
	prompt.ActionText = "Trade"
	prompt.ObjectText = other.DisplayName
	prompt.KeyboardKeyCode = Enum.KeyCode.T
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.Trading.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = root

	local function refresh()
		prompt.Enabled = localPlayer:GetAttribute("Faction") ~= nil and other:GetAttribute("Faction") ~= nil
	end
	refresh()
	local connections = {
		localPlayer:GetAttributeChangedSignal("Faction"):Connect(refresh),
		other:GetAttributeChangedSignal("Faction"):Connect(refresh),
	}
	prompt.Destroying:Connect(function()
		for _, connection in connections do
			connection:Disconnect()
		end
	end)

	prompt.Triggered:Connect(function()
		TradeAction:FireServer("Request", other)
	end)
end

local function watchPlayer(other: Player)
	if other == localPlayer then
		return
	end
	if other.Character then
		task.spawn(addPrompt, other, other.Character)
	end
	other.CharacterAdded:Connect(function(character)
		addPrompt(other, character)
	end)
end

---------------------------------------------------------------------------
-- Incoming request pop-up
---------------------------------------------------------------------------

local function showIncoming(gui: ScreenGui, from: Player)
	local popup = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 280),
		Size = UDim2.fromOffset(420, 130),
		BackgroundColor3 = Ui.Colors.Panel,
		Parent = gui,
	}, { Ui.Corner(14), Ui.Padding(12) })
	Ui.Label({
		Size = UDim2.new(1, 0, 0, 40),
		Text = `{from.DisplayName} wants to trade`,
		MaxTextSize = 24,
		Parent = popup,
	})
	local accept = Ui.Button({
		Position = UDim2.new(0, 0, 1, -56),
		Size = UDim2.new(0.5, -6, 0, 56),
		BackgroundColor3 = Ui.Colors.Good,
		Text = "Accept",
		Parent = popup,
	})
	local decline = Ui.Button({
		Position = UDim2.new(0.5, 6, 1, -56),
		Size = UDim2.new(0.5, -6, 0, 56),
		BackgroundColor3 = Ui.Colors.Bad,
		Text = "Decline",
		Parent = popup,
	})

	local answered = false
	local function answer(yes: boolean)
		if answered then
			return
		end
		answered = true
		TradeAction:FireServer("Respond", from, yes)
		popup:Destroy()
	end
	accept.Activated:Connect(function()
		answer(true)
	end)
	decline.Activated:Connect(function()
		answer(false)
	end)
	task.delay(Config.Trading.RequestTimeoutSeconds, function()
		answer(false)
	end)
end

---------------------------------------------------------------------------
-- Trade window
---------------------------------------------------------------------------

local function sendOffer()
	TradeAction:FireServer("Offer", myOffer)
end

local function changeOffer(resource: string, delta: number)
	local have = 0
	local leaderstats = localPlayer:FindFirstChild("leaderstats")
	local value = leaderstats and leaderstats:FindFirstChild(resource)
	if value and value:IsA("IntValue") then
		have = value.Value
	end
	myOffer[resource] = math.clamp((myOffer[resource] or 0) + delta, 0, have)
	myAmountLabels[resource].Text = tostring(myOffer[resource])
	sendOffer()
end

local function buildWindow(gui: ScreenGui)
	window = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Size = UDim2.fromOffset(640, 380 + (#Config.Resources - 3) * 62),
		BackgroundColor3 = Ui.Colors.Panel,
		Visible = false,
		Parent = gui,
	}, { Ui.Corner(16), Ui.Padding(14) })

	titleLabel = Ui.Label({ Size = UDim2.new(1, 0, 0, 36), Text = "Trading", MaxTextSize = 28, Parent = window })

	Ui.Label({
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.new(0.62, 0, 0, 26),
		Text = "You give",
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 20,
		Parent = window,
	})
	Ui.Label({
		Position = UDim2.new(0.64, 0, 0, 42),
		Size = UDim2.new(0.36, 0, 0, 26),
		Text = "They give",
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 20,
		Parent = window,
	})

	for i, resource in Config.Resources do
		local info = Config.ResourceInfo[resource]
		local y = 74 + (i - 1) * 62

		-- My side: name, -5, -, amount, +, +5
		local mine = Ui.new("Frame", {
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.new(0.62, 0, 0, 54),
			BackgroundColor3 = Ui.Colors.PanelLight,
			Parent = window,
		}, { Ui.Corner(10) })
		Ui.Label({
			Position = UDim2.fromOffset(8, 0),
			Size = UDim2.new(0, 110, 1, 0),
			Text = info.DisplayName,
			TextColor3 = info.Color,
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 20,
			Parent = mine,
		})
		local buttons = {
			{ "-5", -5, 120 },
			{ "-", -1, 170 },
			{ "+", 1, 290 },
			{ "+5", 5, 340 },
		}
		for _, b in buttons do
			local button = Ui.Button({
				Position = UDim2.fromOffset(b[3], 5),
				Size = UDim2.fromOffset(44, 44),
				Text = b[1],
				Parent = mine,
			})
			button.Activated:Connect(function()
				changeOffer(resource, b[2])
			end)
		end
		myAmountLabels[resource] = Ui.Label({
			Position = UDim2.fromOffset(220, 5),
			Size = UDim2.fromOffset(64, 44),
			Text = "0",
			MaxTextSize = 24,
			Parent = mine,
		})

		-- Their side
		local theirs = Ui.new("Frame", {
			Position = UDim2.new(0.64, 0, 0, y),
			Size = UDim2.new(0.36, 0, 0, 54),
			BackgroundColor3 = Ui.Colors.PanelLight,
			Parent = window,
		}, { Ui.Corner(10) })
		Ui.Label({
			Position = UDim2.fromOffset(8, 0),
			Size = UDim2.new(0.6, 0, 1, 0),
			Text = info.DisplayName,
			TextColor3 = info.Color,
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 20,
			Parent = theirs,
		})
		theirAmountLabels[resource] = Ui.Label({
			Position = UDim2.new(0.6, 0, 0, 0),
			Size = UDim2.new(0.4, -8, 1, 0),
			Text = "0",
			MaxTextSize = 24,
			Parent = theirs,
		})
	end

	statusLabel = Ui.Label({
		Position = UDim2.new(0, 0, 1, -100),
		Size = UDim2.new(1, 0, 0, 30),
		Text = "",
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 18,
		Parent = window,
	})
	readyButton = Ui.Button({
		Position = UDim2.new(0, 0, 1, -60),
		Size = UDim2.new(0.6, -6, 0, 60),
		BackgroundColor3 = Ui.Colors.Good,
		Text = "Ready",
		Parent = window,
	})
	local cancel = Ui.Button({
		Position = UDim2.new(0.6, 6, 1, -60),
		Size = UDim2.new(0.4, -6, 0, 60),
		BackgroundColor3 = Ui.Colors.Bad,
		Text = "Cancel",
		Parent = window,
	})

	readyButton.Activated:Connect(function()
		TradeAction:FireServer("Ready", not amReady)
	end)
	cancel.Activated:Connect(function()
		TradeAction:FireServer("Cancel")
	end)
end

local function applyState(state)
	window.Visible = true
	titleLabel.Text = `Trading with {state.PartnerName}`
	for _, resource in Config.Resources do
		myOffer[resource] = state.Mine[resource] or 0
		myAmountLabels[resource].Text = tostring(myOffer[resource])
		theirAmountLabels[resource].Text = tostring(state.Theirs[resource] or 0)
	end
	amReady = state.MyReady
	readyButton.Text = if amReady then "Not ready" else "Ready"
	readyButton.BackgroundColor3 = if amReady then Ui.Colors.Disabled else Ui.Colors.Good
	countdownToken += 1
	countdownEndsAt = state.CountdownEndsAt
	if countdownEndsAt then
		-- both ready: count down to the trade; Cancel or Not ready stops it
		local token = countdownToken
		task.spawn(function()
			while countdownToken == token and window.Visible and countdownEndsAt do
				local left = math.max(0, math.ceil(countdownEndsAt - Workspace:GetServerTimeNow()))
				statusLabel.Text = `Trading in {left}... Press Cancel or Not ready to stop it.`
				task.wait(0.2)
			end
		end)
	elseif state.MyReady and not state.TheirReady then
		statusLabel.Text = `Waiting for {state.PartnerName} to press Ready...`
	elseif state.TheirReady and not state.MyReady then
		statusLabel.Text = `{state.PartnerName} is ready. Press Ready to trade.`
	else
		statusLabel.Text = "The trade happens when you both press Ready."
	end
end

function TradeUi.Start()
	local gui = Ui.ScreenGui("Trade", 5)
	buildWindow(gui)

	for _, other in Players:GetPlayers() do
		watchPlayer(other)
	end
	Players.PlayerAdded:Connect(watchPlayer)

	TradeEvent.OnClientEvent:Connect(function(kind: string, data)
		if kind == "Incoming" then
			showIncoming(gui, data)
		elseif kind == "Update" then
			applyState(data)
		elseif kind == "Closed" then
			window.Visible = false
			amReady = false
			countdownToken += 1
			countdownEndsAt = nil
			Hud.Toast(data, if data == "Trade complete!" then "gain" else "info")
		end
	end)
end

return TradeUi
