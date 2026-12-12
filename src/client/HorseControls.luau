--[[
	HorseControls: the seated upper-body pose and the Dismount / Whistle buttons.
	(The legs-astride riding pose and horse gaits are in HorseAnimation.)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ui = require(script.Parent.Ui)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local HorseControls = {}

local sitTrack: AnimationTrack? = nil

local function findSitAnimation(character: Model): Animation?
	local animate = character:FindFirstChild("Animate")
	local sit = animate and animate:FindFirstChild("sit")
	return sit and sit:FindFirstChildOfClass("Animation")
end

local function updatePose(character: Model)
	local mounted = character:GetAttribute("Mounted") == true
	if mounted and not sitTrack then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
		local animation = findSitAnimation(character)
		if animator and animation then
			local track = animator:LoadAnimation(animation)
			track.Priority = Enum.AnimationPriority.Action
			track.Looped = true
			track:Play()
			sitTrack = track
		end
	elseif not mounted and sitTrack then
		sitTrack:Stop()
		sitTrack = nil
	end
end

local function watchCharacter(character: Model)
	sitTrack = nil
	updatePose(character)
	character:GetAttributeChangedSignal("Mounted"):Connect(function()
		updatePose(character)
	end)
end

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

	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end

return HorseControls
