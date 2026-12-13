--[[
	Progress: shows a progress bar on one player's screen for an action that
	takes a while (chopping a tree, gathering lumber, picking up gold, mining).

	The server sets three attributes on the player and the client's
	ProgressBar.luau draws the bar from them:
	  ProgressText    - what's happening ("Chopping tree")
	  ProgressStart   - server time it started
	  ProgressSeconds - how long it takes
	Only actions longer than Config.ProgressBarMinSeconds get a bar.
	Hold-to-use prompts longer than that get the same bar on the client.
]]

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Progress = {}

function Progress.Start(player: Player, text: string, seconds: number)
	if seconds <= Config.ProgressBarMinSeconds then
		return
	end
	player:SetAttribute("ProgressText", text)
	player:SetAttribute("ProgressSeconds", seconds)
	player:SetAttribute("ProgressStart", Workspace:GetServerTimeNow())
end

function Progress.Stop(player: Player)
	player:SetAttribute("ProgressStart", nil)
	player:SetAttribute("ProgressSeconds", nil)
	player:SetAttribute("ProgressText", nil)
end

return Progress
