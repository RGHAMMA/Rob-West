--[[
	WeaponController: when you click or tap with a weapon equipped,
	tell the server what you attacked toward. The server decides what got hit.

	Tomahawks and spears are thrown with their own button: Q on a keyboard,
	the Throw button on a phone, or Y on a controller.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Hud = require(script.Parent.Hud)
local ProceduralAnimation = require(script.Parent.ProceduralAnimation)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer
local mouse = player:GetMouse()

local WeaponController = {}

local THROW_ACTION = "RobWestThrow"

local hooked: { [Tool]: boolean } = {}
local lastUse: { [string]: number } = {}

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

-- Where to throw: the mouse on a computer, the middle of the screen on a phone
local function throwAim(range: number): Vector3?
	local character = player.Character
	local camera = Workspace.CurrentCamera
	if not character or not camera then
		return nil
	end
	if not isTouch() then
		return mouse.Hit.Position
	end
	local size = camera.ViewportSize
	local ray = camera:ViewportPointToRay(size.X / 2, size.Y / 2)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local result = Workspace:Raycast(ray.Origin, ray.Direction * (range + 40), params)
	return if result then result.Position else ray.Origin + ray.Direction * (range + 40)
end

local function equippedTool(): (Tool?, string?, any)
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	local weaponName = tool and tool:GetAttribute("Weapon")
	return tool, weaponName, weaponName and Config.Weapons[weaponName]
end

local function doThrow()
	local _, weaponName, weapon = equippedTool()
	if not weapon or not weapon.Throw or not player.Character then
		return
	end
	local now = os.clock()
	if now - (lastUse[weaponName] or 0) < weapon.Throw.Cooldown then
		return
	end
	lastUse[weaponName] = now
	local aim = throwAim(weapon.Throw.Range)
	if not aim then
		return
	end
	ProceduralAnimation.Play(player.Character, weaponName, "Throw")
	Remotes.Attack:FireServer(weaponName, aim, true)
end

-- Show the Throw button / Q key only while holding something throwable
local function refreshThrowBinding()
	local _, _, weapon = equippedTool()
	ContextActionService:UnbindAction(THROW_ACTION)
	if weapon and weapon.Throw then
		ContextActionService:BindAction(THROW_ACTION, function(_, state)
			if state == Enum.UserInputState.Begin then
				doThrow()
			end
			return Enum.ContextActionResult.Sink
		end, true, Enum.KeyCode.Q, Enum.KeyCode.ButtonY)
		ContextActionService:SetTitle(THROW_ACTION, "Throw")
		ContextActionService:SetPosition(THROW_ACTION, UDim2.new(1, -170, 1, -150))
	end
end

local function hookTool(tool: Tool)
	if hooked[tool] then
		return
	end
	local weaponName = tool:GetAttribute("Weapon")
	local weapon = weaponName and Config.Weapons[weaponName]
	if not weapon then
		return
	end
	hooked[tool] = true

	tool.Activated:Connect(function()
		local now = os.clock()
		if now - (lastUse[weaponName] or 0) < weapon.Cooldown then
			return
		end
		lastUse[weaponName] = now

		local aim = mouse.Hit.Position
		local style = if weapon.Kind == "Ranged" then "Shoot" elseif weaponName == "Spear" then "Stab" else "Slash"
		if player.Character then
			ProceduralAnimation.Play(player.Character, weaponName, style)
		end
		if weapon.Kind == "Melee" then
			Hud.Flash("Swing!")
		end
		Remotes.Attack:FireServer(weaponName, aim, false)
	end)

	tool.Equipped:Connect(refreshThrowBinding)
	tool.Unequipped:Connect(refreshThrowBinding)
	tool.Destroying:Connect(function()
		hooked[tool] = nil
	end)
end

local function watchCharacter(character: Model)
	refreshThrowBinding()
	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			hookTool(child)
		end
	end
	-- Equipping a tool moves it into the character
	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			hookTool(child)
			task.defer(refreshThrowBinding)
		end
	end)
	character.ChildRemoved:Connect(function(child)
		if child:IsA("Tool") then
			task.defer(refreshThrowBinding)
		end
	end)
end

function WeaponController.Start()
	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end

return WeaponController
