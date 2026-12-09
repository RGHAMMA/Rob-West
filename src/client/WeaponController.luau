--[[
	WeaponController: when you click or tap with a weapon equipped,
	tell the server what you attacked toward. The server decides what got hit.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Hud = require(script.Parent.Hud)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer
local mouse = player:GetMouse()

local WeaponController = {}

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

		if weapon.Kind == "Melee" then
			-- Plays the default "slash" arm swing
			local anim = Instance.new("StringValue")
			anim.Name = "toolanim"
			anim.Value = "Slash"
			anim.Parent = tool
			Hud.Flash("Swing!")
		end
		Remotes.Attack:FireServer(weaponName, mouse.Hit.Position)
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
