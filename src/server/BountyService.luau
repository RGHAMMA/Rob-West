--[[
	BountyService: the bounty board in the Trading Post (design doc section 11).

	Walk up to the board and pick ONE job at a time:
	  - Hunt a wanted outlaw: take down any player who is WANTED.
	  - Escort a supply wagon: stay with the next supply wagon and keep at
	    least some cargo on it until its trip ends.
	  - Clear a bandit camp: be there when the last bandit of a camp goes down.
	Rewards are paid in all three resources. Jobs aren't saved.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Town = require(ReplicatedStorage.Shared.Town)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local WagonService = require(script.Parent.WagonService)
local BanditService = require(script.Parent.BanditService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local BountyService = {}

local jobs: { [string]: any } = {}
for _, job in Config.Bounties do
	jobs[job.Id] = job
end

local escortWagon: { [Player]: Model } = {}

local function setJob(player: Player, id: string?)
	player:SetAttribute("Job", id)
	escortWagon[player] = nil
end

local function complete(player: Player)
	local job = jobs[player:GetAttribute("Job")]
	if not job then
		return
	end
	setJob(player, nil)
	for resource, amount in job.Reward do
		Inventory.Add(player, resource, amount)
	end
	Notify.Send(player, `Bounty complete: {job.Title}! Paid {Inventory.CostText(job.Reward)}.`, "gain")
end

local function fail(player: Player, why: string)
	setJob(player, nil)
	Notify.Send(player, `Bounty failed: {why}`, "error")
end

local function anyoneElseWanted(player: Player): boolean
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("Wanted") then
			return true
		end
	end
	return false
end

local function accept(player: Player, id: string)
	local job = jobs[id]
	if not job or not player:GetAttribute("Faction") then
		return
	end
	if player:GetAttribute("Job") then
		Notify.Send(player, "Finish or drop your current job first.", "error")
		return
	end
	if id == "HuntWanted" and not anyoneElseWanted(player) then
		Notify.Send(player, "Nobody is wanted right now. Check back later.", "error")
		return
	end
	setJob(player, id)
	if id == "EscortWagon" then
		Notify.Send(player, "Head out on the road to the Outlaw Badlands. You'll escort the next wagon that sets off.")
	else
		Notify.Send(player, `Job taken: {job.Title}.`)
	end
end

-- Called from Main when a player goes down.
function BountyService.OnPlayerKilled(victim: Player, killer: Player?, wasWanted: boolean)
	if killer and wasWanted and killer:GetAttribute("Job") == "HuntWanted" then
		complete(killer)
	end
	if victim:GetAttribute("Job") == "EscortWagon" then
		fail(victim, "you went down during the escort.")
	end
end

function BountyService.Init()
	-- The board itself, on the boardwalk beside the sheriff's office door, facing the street
	local spot = Town.Spot("BountyBoard")
	local board = Parts.Block({
		Name = "BountyBoard",
		Size = Vector3.new(4.6, 5, 0.6),
		CFrame = spot * CFrame.new(0, 4.6, 0),
		Color = Color3.fromRGB(90, 60, 35),
		Material = Enum.Material.WoodPlanks,
		Parent = Workspace,
	})
	for _, x in { -2, 2 } do
		Parts.Block({
			Name = "BoardLeg",
			Size = Vector3.new(0.5, 2.3, 0.5),
			CFrame = board.CFrame * CFrame.new(x, -3.6, 0),
			Color = Color3.fromRGB(70, 45, 25),
			Parent = Workspace,
		})
	end
	Parts.Label(board, "BOUNTY BOARD", Color3.fromRGB(255, 220, 140), 120, 4)
	local prompt = FilteredPrompt.Make(board, "BountyPrompt", "View jobs", "Anyone", 0)
	prompt.Triggered:Connect(function(player)
		Remotes.BountyAction:FireClient(player, "Open")
	end)

	Remotes.BountyAction.OnServerEvent:Connect(function(player, action, id)
		if action == "Accept" and typeof(id) == "string" then
			accept(player, id)
		elseif action == "Abandon" and player:GetAttribute("Job") then
			setJob(player, nil)
			Notify.Send(player, "You dropped the job.")
		end
	end)

	-- Escort: the next wagon to set off becomes your wagon
	WagonService.Departed:Connect(function(wagon: Model)
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("Job") == "EscortWagon" and not escortWagon[player] then
				escortWagon[player] = wagon
				Notify.Send(player, "A supply wagon is setting off. Stay close and protect its crates!", "event")
			end
		end
	end)
	WagonService.Arrived:Connect(function(wagon: Model, crates: number)
		for player, assigned in escortWagon do
			if assigned == wagon then
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				local close = root and (root.Position - wagon:GetPivot().Position).Magnitude < 60
				if crates > 0 and close then
					complete(player)
				elseif crates <= 0 then
					fail(player, "the wagon was cleaned out.")
				else
					fail(player, "you weren't with the wagon when it arrived.")
				end
			end
		end
	end)

	-- Clear a camp: you got the last kill, or you were there when it fell
	BanditService.CampCleared:Connect(function(_name: string, position: Vector3, killer: Player?)
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("Job") == "ClearCamp" then
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if player == killer or (root and (root.Position - position).Magnitude < 70) then
					complete(player)
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		escortWagon[player] = nil
	end)
end

return BountyService
