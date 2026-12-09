--[[
	HorseControls: the Dismount / Whistle button. (The riding pose lives in ProceduralAnimation.)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local HorseControls = {}

function HorseControls.Start()
	local gui = Ui.ScreenGui("HorseControls", 2)
	local button = Ui.Button({
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.42, 0),
		Size = UDim2.fromOffset(170, 56),
		Text = "",
		Visible = false,
		Parent = gui,
	})

	local function refresh()
		local hasHorse = player:GetAttribute("HorseBreed") ~= nil
		local riding = player:GetAttribute("Riding") == true
		button.Visible = hasHorse
		button.Text = if riding then "Dismount" else "Whistle for horse"
		button.BackgroundColor3 = if riding then Ui.Colors.Bad else Ui.Colors.Button
	end
	refresh()
	player:GetAttributeChangedSignal("HorseBreed"):Connect(refresh)
	player:GetAttributeChangedSignal("Riding"):Connect(refresh)

	button.Activated:Connect(function()
		if player:GetAttribute("Riding") then
			Remotes.HorseAction:FireServer("Dismount")
		else
			Remotes.HorseAction:FireServer("Whistle")
		end
	end)
end

return HorseControls
