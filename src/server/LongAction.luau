--[[
	LongAction: a timed action a player stands still for (processing rabbits,
	running pay dirt through a processor). Poses the character with the client's
	GatherAnimation, shows the progress bar, and stops if they walk away.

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

local Workspace = game:GetService("Workspace")

local Progress = require(script.Parent.Progress)
local Notify = require(script.Parent.Notify)

local LongAction = {}

local busy: { [Player]: boolean } = {}

local function aliveRoot(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return root
end

function LongAction.IsBusy(player: Player): boolean
	local character = player.Character
	return busy[player] == true or (character ~= nil and character:GetAttribute("GatherAction") ~= nil)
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
	if not character or not root or busy[player] then
		return 0
	end
	busy[player] = true
	if options.FaceTowards then
		local look = (options.FaceTowards - root.Position) * Vector3.new(1, 0, 1)
		if look.Magnitude > 0.1 then
			root.CFrame = CFrame.lookAt(root.Position, root.Position + look)
		end
	end
	local prop = if options.Prop then options.Prop(character) else nil
	character:SetAttribute("GatherAction", options.Action)
	character:SetAttribute("GatherStart", Workspace:GetServerTimeNow())
	character:SetAttribute("GatherPeriod", options.Period)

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

	Progress.Stop(player)
	if character.Parent then
		character:SetAttribute("GatherAction", nil)
		character:SetAttribute("GatherStart", nil)
		character:SetAttribute("GatherPeriod", nil)
	end
	if prop then
		prop:Destroy()
	end
	busy[player] = nil
	return done
end

return LongAction
