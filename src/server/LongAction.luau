--[[
	LongAction: the one place that says what a player is busy doing (mining,
	picking up gold, chopping, hauling a log, processing rabbits, running pay
	dirt). It owns the character's GatherAction/GatherStart/GatherPeriod
	attributes (posed by the client's GatherAnimation) and the progress bar, so
	only one action can run at a time and one action can never switch off
	another's pose or bar.

	Low level, for actions with their own loop:

	  local finish = LongAction.Begin(player, {
	      Action = "Mine", Period = 1.2, FaceTowards = position,
	      Text = "Mining gold", Seconds = 30,      -- optional progress bar
	  })
	  if not finish then return end                -- already busy
	  ...
	  finish()                                     -- safe to call more than once

	High level, a timed action a player stands still for, in rounds
	(processing rabbits, running pay dirt through a processor). Stops if they
	walk away:

	  LongAction.Run(player, {
	      Action = "Process",          -- GatherAnimation pose
	      Period = 1,                  -- pose loop length in seconds
	      Seconds = 15,                -- how long one round takes
	      Rounds = 4,                  -- how many rounds (e.g. one per rabbit)
	      Text = function(i) return "Processing rabbit " .. i end,
	      FaceTowards = position,
	      KeepGoing = function() return true end,  -- false stops early
	      OnRound = function(i) ... end,           -- after each finished round
	      Prop = function(character) return part end, -- optional held prop (removed after)
	  }) -> number of rounds finished
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Progress = require(script.Parent.Progress)
local Notify = require(script.Parent.Notify)

local LongAction = {}

local function aliveRoot(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return root
end

-- The action each player is doing right now (a token per Begin).
local current: { [Player]: {} } = {}

function LongAction.IsBusy(player: Player): boolean
	local character = player.Character
	return current[player] ~= nil or (character ~= nil and character:GetAttribute("GatherAction") ~= nil)
end

export type BeginOptions = {
	Action: string,
	Period: number,
	FaceTowards: Vector3?,
	Text: string?,
	Seconds: number?,
}

-- Starts an action: poses the character, turns them to face FaceTowards and
-- shows the progress bar if Text and Seconds are given. Returns the function
-- that ends it, or nil if the player can't start one (dead or already busy).
function LongAction.Begin(player: Player, options: BeginOptions): (() -> ())?
	local character = player.Character
	local root = aliveRoot(player)
	if not character or not root or LongAction.IsBusy(player) then
		return nil
	end
	local token = {}
	current[player] = token
	if options.FaceTowards then
		local look = (options.FaceTowards - root.Position) * Vector3.new(1, 0, 1)
		if look.Magnitude > 0.1 then
			root.CFrame = CFrame.lookAt(root.Position, root.Position + look)
		end
	end
	character:SetAttribute("GatherAction", options.Action)
	character:SetAttribute("GatherStart", Workspace:GetServerTimeNow())
	character:SetAttribute("GatherPeriod", options.Period)
	if options.Text and options.Seconds then
		Progress.Start(player, options.Text, options.Seconds)
	end
	return function()
		if current[player] ~= token then
			return -- already ended (or the player respawned)
		end
		current[player] = nil
		Progress.Stop(player)
		if character.Parent then
			character:SetAttribute("GatherAction", nil)
			character:SetAttribute("GatherStart", nil)
			character:SetAttribute("GatherPeriod", nil)
		end
	end
end

-- Can this player start something long right now? Sends the reason if not.
function LongAction.CanStart(player: Player): boolean
	local character = player.Character
	if not aliveRoot(player) or not character then
		return false
	end
	if character:GetAttribute("Mounted") then
		Notify.Send(player, "Get off your horse first.", "error")
		return false
	end
	return not LongAction.IsBusy(player)
end

export type Options = {
	Action: string,
	Period: number,
	Seconds: number,
	Rounds: number,
	Text: (number) -> string,
	FaceTowards: Vector3?,
	KeepGoing: (() -> boolean)?,
	OnRound: ((number) -> ())?,
	Prop: ((Model) -> Instance?)?,
}

function LongAction.Run(player: Player, options: Options): number
	local character = player.Character
	local root = aliveRoot(player)
	if not character or not root then
		return 0
	end
	local prop = if options.Prop then options.Prop(character) else nil
	local finish = LongAction.Begin(player, {
		Action = options.Action,
		Period = options.Period,
		FaceTowards = options.FaceTowards,
	})
	if not finish then
		if prop then
			prop:Destroy()
		end
		return 0
	end

	local startPos = root.Position
	local done = 0
	local stopped = false
	for round = 1, options.Rounds do
		Progress.Start(player, options.Text(round), options.Seconds)
		local started = os.clock()
		while os.clock() - started < options.Seconds do
			task.wait(0.2)
			local r = aliveRoot(player)
			if not r or player.Parent == nil or player.Character ~= character then
				stopped = true
				break
			end
			if ((r.Position - startPos) * Vector3.new(1, 0, 1)).Magnitude > 3 then
				Notify.Send(player, "You walked away, so you stopped.", "info")
				stopped = true
				break
			end
			if options.KeepGoing and not options.KeepGoing() then
				stopped = true
				break
			end
		end
		if stopped then
			break
		end
		done += 1
		if options.OnRound then
			options.OnRound(round)
		end
		if options.KeepGoing and not options.KeepGoing() then
			break
		end
	end

	finish()
	if prop then
		prop:Destroy()
	end
	return done
end

function LongAction.Init()
	local function watch(player: Player)
		player.CharacterAdded:Connect(function()
			if current[player] then
				current[player] = nil -- a new body isn't busy (an old action can't touch it)
				Progress.Stop(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		current[player] = nil
	end)
end

return LongAction
