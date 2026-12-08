--[[
	WeaponService: builds placeholder weapon Tools and hands out the starter kit.
	Starter kit (design doc section 4): a knife plus the faction's basic ranged weapon
	(bow for Warriors, six-shooter for Settlers and Outlaws).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local WeaponService = {}

local LOOKS = {
	Knife = { Size = Vector3.new(0.25, 0.4, 1.8), Color = Color3.fromRGB(190, 190, 195), Material = Enum.Material.Metal },
	Bow = { Size = Vector3.new(0.25, 4.2, 0.35), Color = Color3.fromRGB(120, 80, 45), Material = Enum.Material.Wood },
	SixShooter = { Size = Vector3.new(0.3, 0.7, 1.4), Color = Color3.fromRGB(60, 60, 65), Material = Enum.Material.Metal },
}

local function makeTool(weaponName: string): Tool
	local stats = Config.Weapons[weaponName]
	local look = LOOKS[weaponName]

	local tool = Instance.new("Tool")
	tool.Name = stats.DisplayName
	tool.ToolTip = stats.DisplayName
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("Weapon", weaponName)
	tool:SetAttribute("Starter", true) -- starter weapons can't be looted

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = look.Size
	handle.Color = look.Color
	handle.Material = look.Material
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool

	return tool
end

-- Puts the faction's starter weapons in the player's StarterGear,
-- so Roblox gives them out again on every respawn.
function WeaponService.SetStarterKit(player: Player, factionName: string)
	local starterGear = player:WaitForChild("StarterGear")
	starterGear:ClearAllChildren()
	makeTool("Knife").Parent = starterGear
	makeTool(Config.Factions[factionName].RangedWeapon).Parent = starterGear
end

return WeaponService
