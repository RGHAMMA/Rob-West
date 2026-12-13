--[[
	HorseControls: the seated upper-body pose and the Dismount / Whistle button.
	(The legs-astride riding pose and horse gaits are in HorseAnimation.)

	The button sits at the top of the right-hand button stack (Hud.StackY.Horse),
	the same size as the others.

	Keyboard: press E (the action key) to get off your horse. If an action
	prompt that uses E is on screen while you ride (e.g. "Hold E to raid"),
	E does that action instead, so you never jump off by accident.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local Ui = require(script.Parent.Ui)
local Hud = require(script.Parent.Hud)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local HorseControls = {}

HorseControls.DISMOUNT_KEY = Enum.KeyCode.E

-- Prompts showing on screen right now that use the dismount key
local keyPromptsShown: { [ProximityPrompt]: boolean } = {}

local function keyIsFree(): boolean
	for prompt in keyPromptsShown do
		if prompt.Parent and prompt.Enabled then
			return false
		end
		keyPromptsShown[prompt] = nil
	end
	return true
end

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
		Name = "Horse",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, Hud.StackX, 0.42, Hud.StackY.Horse),
		Size = Hud.StackButtonSize,
		Text = "",
		MaxTextSize = 16,
		Visible = false,
		Parent = gui,
	})

	local function refresh()
		local hasHorse = player:GetAttribute("HorseBreed") ~= nil
		local riding = player:GetAttribute("Riding") == true
		button.Visible = hasHorse
		local keyHint = if UserInputService.KeyboardEnabled then ` ({HorseControls.DISMOUNT_KEY.Name})` else ""
		button.Text = if riding then `Dismount{keyHint}` else "Whistle for horse"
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

	-- Keyboard: E to get off (unless an E prompt is showing; see the top)
	ProximityPromptService.PromptShown:Connect(function(prompt)
		if prompt.KeyboardKeyCode == HorseControls.DISMOUNT_KEY then
			keyPromptsShown[prompt] = true
		end
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt)
		keyPromptsShown[prompt] = nil
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if input.KeyCode ~= HorseControls.DISMOUNT_KEY or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if processed or not player:GetAttribute("Riding") or not keyIsFree() then
			return
		end
		Remotes.HorseAction:FireServer("Dismount")
	end)

	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end

return HorseControls
