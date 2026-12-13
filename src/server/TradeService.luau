--[[
	TradeService: simple player-to-player trading (design doc section 8).

	1. Walk up to another player and press the Trade prompt (T key, or tap it on a phone).
	2. They accept or decline.
	3. Both put resources in the trade window.
	4. When BOTH press Ready, a 7-second countdown starts. Either player can
	   press Cancel or Not ready to stop it; when it runs out the trade happens.
	   Changing either offer un-readies both players and stops the countdown,
	   so nobody can swap the offer at the last second.

	Only resources can be traded for now. Weapons and horses come later.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TradeEvent = Remotes.TradeEvent :: RemoteEvent
local T = Config.Trading

local TradeService = {}

type Offer = { [string]: number }
type Trade = {
	A: Player,
	B: Player,
	Offers: { [Player]: Offer },
	Ready: { [Player]: boolean },
	CountdownEndsAt: number?, -- server time when the trade goes through (both ready)
	CountdownId: number,
}

local activeTrade: { [Player]: Trade } = {}
local pendingRequests: { [Player]: { [Player]: number } } = {} -- target -> requester -> time

local function emptyOffer(): Offer
	local offer = {}
	for _, resource in Config.Resources do
		offer[resource] = 0
	end
	return offer
end

local function other(trade: Trade, player: Player): Player
	return if trade.A == player then trade.B else trade.A
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function distanceBetween(a: Player, b: Player): number
	local ra, rb = rootOf(a), rootOf(b)
	if not ra or not rb then
		return math.huge
	end
	return (ra.Position - rb.Position).Magnitude
end

local function sendState(trade: Trade)
	for _, player in { trade.A, trade.B } do
		local partner = other(trade, player)
		TradeEvent:FireClient(player, "Update", {
			PartnerName = partner.DisplayName,
			Mine = trade.Offers[player],
			Theirs = trade.Offers[partner],
			MyReady = trade.Ready[player] == true,
			TheirReady = trade.Ready[partner] == true,
			CountdownEndsAt = trade.CountdownEndsAt,
		})
	end
end

local function closeTrade(trade: Trade, reason: string)
	for _, player in { trade.A, trade.B } do
		if activeTrade[player] == trade then
			activeTrade[player] = nil
		end
		if player.Parent then
			TradeEvent:FireClient(player, "Closed", reason)
		end
	end
end

function TradeService.CancelFor(player: Player, reason: string)
	local trade = activeTrade[player]
	if trade then
		closeTrade(trade, reason)
	end
end

local function complete(trade: Trade)
	local a, b = trade.A, trade.B
	local offerA, offerB = trade.Offers[a], trade.Offers[b]
	if not Inventory.CanAfford(a, offerA) or not Inventory.CanAfford(b, offerB) then
		closeTrade(trade, "Trade cancelled: someone no longer has what they offered.")
		return
	end
	Inventory.Spend(a, offerA)
	Inventory.Spend(b, offerB)
	for resource, amount in offerA do
		Inventory.Add(b, resource, amount)
	end
	for resource, amount in offerB do
		Inventory.Add(a, resource, amount)
	end
	closeTrade(trade, "Trade complete!")
end

local function onRequest(player: Player, target: unknown)
	if typeof(target) ~= "Instance" or not target:IsA("Player") or target == player then
		return
	end
	local targetPlayer = target :: Player
	if not player:GetAttribute("Faction") or not targetPlayer:GetAttribute("Faction") then
		return
	end
	if activeTrade[player] or activeTrade[targetPlayer] then
		Notify.Send(player, `{targetPlayer.DisplayName} is busy trading.`, "error")
		return
	end
	if distanceBetween(player, targetPlayer) > T.PromptDistance + 4 then
		Notify.Send(player, "Get closer to trade.", "error")
		return
	end
	pendingRequests[targetPlayer] = pendingRequests[targetPlayer] or {}
	pendingRequests[targetPlayer][player] = os.clock()
	TradeEvent:FireClient(targetPlayer, "Incoming", player)
	Notify.Send(player, `Trade request sent to {targetPlayer.DisplayName}.`)
end

local function onRespond(player: Player, requester: unknown, accepted: unknown)
	if typeof(requester) ~= "Instance" or not requester:IsA("Player") then
		return
	end
	local fromPlayer = requester :: Player
	local requests = pendingRequests[player]
	local sentAt = requests and requests[fromPlayer]
	if not sentAt then
		return
	end
	requests[fromPlayer] = nil
	if os.clock() - sentAt > T.RequestTimeoutSeconds + 2 then
		return
	end
	if accepted ~= true then
		Notify.Send(fromPlayer, `{player.DisplayName} declined the trade.`)
		return
	end
	if not fromPlayer.Parent or activeTrade[player] or activeTrade[fromPlayer] then
		Notify.Send(player, "That trade isn't available any more.", "error")
		return
	end
	local trade: Trade = {
		A = fromPlayer,
		B = player,
		Offers = { [fromPlayer] = emptyOffer(), [player] = emptyOffer() },
		Ready = {},
		CountdownEndsAt = nil,
		CountdownId = 0,
	}
	activeTrade[fromPlayer] = trade
	activeTrade[player] = trade
	sendState(trade)
end

local function onOffer(player: Player, offer: unknown)
	local trade = activeTrade[player]
	if not trade or typeof(offer) ~= "table" then
		return
	end
	local clean = emptyOffer()
	for _, resource in Config.Resources do
		local amount = (offer :: any)[resource]
		if typeof(amount) == "number" and amount == amount then -- (amount == amount filters out NaN)
			clean[resource] = math.clamp(math.floor(amount), 0, Inventory.Get(player, resource))
		end
	end
	trade.Offers[player] = clean
	-- any change un-readies both sides and stops a countdown
	trade.Ready = {}
	trade.CountdownEndsAt = nil
	trade.CountdownId += 1
	sendState(trade)
end

local function onReady(player: Player, ready: unknown)
	local trade = activeTrade[player]
	if not trade then
		return
	end
	trade.Ready[player] = ready == true
	if trade.Ready[trade.A] and trade.Ready[trade.B] then
		if not trade.CountdownEndsAt then
			trade.CountdownId += 1
			local id = trade.CountdownId
			trade.CountdownEndsAt = Workspace:GetServerTimeNow() + T.CountdownSeconds
			task.delay(T.CountdownSeconds, function()
				-- still the same trade, still both ready, nothing changed?
				if activeTrade[trade.A] == trade and trade.CountdownId == id and trade.Ready[trade.A] and trade.Ready[trade.B] then
					complete(trade)
				end
			end)
		end
	else
		trade.CountdownEndsAt = nil
		trade.CountdownId += 1
	end
	sendState(trade)
end

function TradeService.Init()
	Remotes.TradeAction.OnServerEvent:Connect(function(player: Player, action: unknown, arg1: unknown, arg2: unknown)
		if action == "Request" then
			onRequest(player, arg1)
		elseif action == "Respond" then
			onRespond(player, arg1, arg2)
		elseif action == "Offer" then
			onOffer(player, arg1)
		elseif action == "Ready" then
			onReady(player, arg1)
		elseif action == "Cancel" then
			TradeService.CancelFor(player, `{player.DisplayName} cancelled the trade.`)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		TradeService.CancelFor(player, `{player.DisplayName} left the game.`)
		pendingRequests[player] = nil
	end)

	-- Cancel trades if players walk too far apart
	task.spawn(function()
		while true do
			task.wait(1)
			local checked = {}
			for _, trade in activeTrade do
				if not checked[trade] then
					checked[trade] = true
					if distanceBetween(trade.A, trade.B) > T.MaxDistance then
						closeTrade(trade, "Trade cancelled: you walked too far apart.")
					end
				end
			end
		end
	end)
end

return TradeService
