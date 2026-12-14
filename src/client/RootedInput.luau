--[[
	RootedInput: while the server holds you in place (the "Rooted" attribute
	on your character, set by the server's Movement module, e.g. while picking
	up a gold piece), pressing a move or jump key tells the server, which
	cancels whatever is rooting you.

	Works for keyboard, gamepad and the phone thumbstick, because it reads the
	same move vector the character controls use. A short grace period after
	being rooted means still holding W from walking up to the spot for a split
	second doesn't cancel straight away; holding it longer does.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("MoveInput") :: RemoteEvent

local GRACE_SECONDS = 0.35
local DEADZONE = 0.2
local RESEND_SECONDS = 0.5

local RootedInput = {}

local controls = nil
local function moveVector(): Vector3
	if controls == nil then
		local ok, result = pcall(function()
			local playerModule = require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule") :: ModuleScript) :: any
			return playerModule:GetControls()
		end)
		controls = if ok and result then result else false
	end
	if controls then
		local ok, vector = pcall(function()
			return controls:GetMoveVector()
		end)
		if ok and typeof(vector) == "Vector3" then
			return vector
		end
	end
	-- fallback: what the humanoid was asked to do
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid then humanoid.MoveDirection else Vector3.zero
end

local function isRooted(): boolean
	local character = player.Character
	return character ~= nil and character:GetAttribute("Rooted") == true
end

function RootedInput.Start()
	local rootedSince: number? = nil
	local lastSent = 0

	local function report()
		if rootedSince and os.clock() - rootedSince >= GRACE_SECONDS and os.clock() - lastSent >= RESEND_SECONDS then
			lastSent = os.clock()
			remote:FireServer()
		end
	end

	RunService.Heartbeat:Connect(function()
		if not isRooted() then
			rootedSince = nil
			return
		end
		if not rootedSince then
			rootedSince = os.clock()
			lastSent = 0
		end
		if moveVector().Magnitude > DEADZONE then
			report()
		end
	end)

	UserInputService.JumpRequest:Connect(function()
		if isRooted() then
			report()
		end
	end)
end

return RootedInput
