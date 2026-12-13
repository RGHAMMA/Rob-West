--[[
	WagonTradeUi: the trade window for supply wagons.

	Settlers and Warriors press T next to a supply wagon. The server stops the
	wagon and tells us to open this window. It shows what the wagon has left,
	what you pay (Settlers in gold, Warriors in hide; Config.Wagons.Trade), and
	buttons to buy 1 or 5 gunpowder or metal. Close it (or walk away) and the
	wagon rolls on. The server checks every purchase.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local WagonTrade = Remotes:WaitForChild("WagonTrade") :: RemoteEvent
local localPlayer = Players.LocalPlayer

local WagonTradeUi = {}

local GOODS = { "Gunpowder", "Metal" }

local window: Frame
local stockLabel: TextLabel
local walletLabel: TextLabel
local priceLabels: { [string]: TextLabel } = {}
local openWagon: Model? = nil
local wagonConnection: RBXScriptConnection? = nil

local function have(resource: string): number
	local leaderstats = localPlayer:FindFirstChild("leaderstats")
	local value = leaderstats and leaderstats:FindFirstChild(resource)
	return if value and value:IsA("IntValue") then value.Value else 0
end

local function myTrade()
	local faction = localPlayer:GetAttribute("Faction")
	return faction and Config.Wagons.Trade[faction]
end

local function refresh()
	local wagon = openWagon
	local trade = myTrade()
	if not wagon or not trade then
		return
	end
	stockLabel.Text = `Wagon has: {wagon:GetAttribute("Gunpowder") or 0} gunpowder, {wagon:GetAttribute("Metal") or 0} metal`
	walletLabel.Text = `You have {have(trade.Currency)} {string.lower(trade.Currency)}`
	for _, resource in GOODS do
		priceLabels[resource].Text = `{resource}: {trade.Prices[resource]} {string.lower(trade.Currency)} each`
	end
end

local function close(tellServer: boolean)
	if tellServer and openWagon then
		WagonTrade:FireServer("Close", openWagon)
	end
	openWagon = nil
	if wagonConnection then
		wagonConnection:Disconnect()
		wagonConnection = nil
	end
	window.Visible = false
end

local function open(wagon: Model)
	if wagonConnection then
		wagonConnection:Disconnect()
	end
	openWagon = wagon
	wagonConnection = wagon.AttributeChanged:Connect(refresh)
	refresh()
	window.Visible = true
end

local function build(gui: ScreenGui)
	window = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Size = UDim2.fromOffset(460, 330),
		BackgroundColor3 = Ui.Colors.Panel,
		Visible = false,
		Parent = gui,
	}, { Ui.Corner(16), Ui.Padding(14) })

	Ui.Label({ Size = UDim2.new(1, 0, 0, 34), Text = "Supply wagon", MaxTextSize = 28, Parent = window })
	stockLabel = Ui.Label({
		Position = UDim2.fromOffset(0, 38),
		Size = UDim2.new(1, 0, 0, 24),
		Text = "",
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 18,
		Parent = window,
	})
	walletLabel = Ui.Label({
		Position = UDim2.fromOffset(0, 64),
		Size = UDim2.new(1, 0, 0, 24),
		Text = "",
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 18,
		Parent = window,
	})

	for i, resource in GOODS do
		local y = 96 + (i - 1) * 74
		local row = Ui.new("Frame", {
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.new(1, 0, 0, 66),
			BackgroundColor3 = Ui.Colors.PanelLight,
			Parent = window,
		}, { Ui.Corner(10), Ui.Padding(6) })
		priceLabels[resource] = Ui.Label({
			Size = UDim2.new(0.52, 0, 1, 0),
			Text = resource,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = Config.ResourceInfo[resource].Color:Lerp(Color3.new(1, 1, 1), 0.4),
			MaxTextSize = 20,
			Parent = row,
		})
		for k, count in { 1, 5 } do
			local button = Ui.Button({
				Position = UDim2.new(0.52 + (k - 1) * 0.24, 4, 0, 0),
				Size = UDim2.new(0.24, -4, 1, 0),
				BackgroundColor3 = Ui.Colors.Good,
				Text = `Buy {count}`,
				MaxTextSize = 20,
				Parent = row,
			})
			button.Activated:Connect(function()
				if openWagon then
					WagonTrade:FireServer("Buy", openWagon, resource, count)
				end
			end)
		end
	end

	local done = Ui.Button({
		Position = UDim2.new(0, 0, 1, -50),
		Size = UDim2.new(1, 0, 0, 50),
		BackgroundColor3 = Ui.Colors.Bad,
		Text = "Done trading",
		Parent = window,
	})
	done.Activated:Connect(function()
		close(true)
	end)
end

function WagonTradeUi.Start()
	local gui = Ui.ScreenGui("WagonTrade", 5)
	build(gui)

	WagonTrade.OnClientEvent:Connect(function(action: string, wagon: Model)
		if action == "Open" and typeof(wagon) == "Instance" then
			open(wagon)
		elseif action == "Close" and (wagon == nil or wagon == openWagon) then
			close(false)
		end
	end)

	-- keep "You have ..." up to date as you spend
	task.spawn(function()
		local leaderstats = localPlayer:WaitForChild("leaderstats", math.huge)
		for _, value in leaderstats:GetChildren() do
			if value:IsA("IntValue") then
				value.Changed:Connect(refresh)
			end
		end
		leaderstats.ChildAdded:Connect(function(value)
			if value:IsA("IntValue") then
				value.Changed:Connect(refresh)
			end
		end)
	end)
	localPlayer:GetAttributeChangedSignal("Faction"):Connect(function()
		if openWagon then
			close(true)
		end
	end)
end

return WagonTradeUi
