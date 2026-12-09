--[[
	WeaponController: when you click or tap with a weapon equipped,
	tell the server what you attacked toward. The server decides what got hit.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Hud = require(script.Parent.Hud)
local ProceduralAnimation = require(script.Parent.ProceduralAnimation)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer
local mouse = player:GetMouse()

local WeaponController = {}

-- Which arm move matches this attack (the server picks the same one)
local function styleFor(weaponName: string, weapon: any, aim: Vector3): string
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if weapon.Throw and root then
		local flat = Vector3.new(aim.X - root.Position.X, 0, aim.Z - root.Position.Z).Magnitude
		if flat > (weapon.Range or 0) + 2 then
			return "Throw"
		end
	end
	if weapon.Kind == "Ranged" then
		return "Shoot"
	elseif weaponName == "Spear" then
		return "Stab"
	end
	return "Slash"
end

local hooked: { [Tool]: boolean } = {}
local lastUse: { [string]: number } = {}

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
		local style = styleFor(weaponName, weapon, aim)
		if player.Character then
			ProceduralAnimation.Play(player.Character, weaponName, style)
		end
		if weapon.Kind == "Melee" and style ~= "Throw" then
			Hud.Flash("Swing!")
		end
		Remotes.Attack:FireServer(weaponName, aim)
	end)

	tool.Destroying:Connect(function()
		hooked[tool] = nil
	end)
end

local function watchCharacter(character: Model)
	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			hookTool(child)
		end
	end
	-- Equipping a tool moves it into the character
	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			hookTool(child)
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
