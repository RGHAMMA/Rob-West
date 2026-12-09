--[[
	CosmeticService: cosmetic items (looks only). Owned cosmetics are saved and
	worn automatically every time you spawn.
	  Ghost Lantern: a glowing lantern on your hip, from the ghost town strongbox.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local CosmeticService = {}

local owned: { [Player]: { [string]: boolean } } = {}

local function wearGhostLantern(character: Model)
	local hip = character:FindFirstChild("LowerTorso") or character:FindFirstChild("Torso")
	if not hip or not hip:IsA("BasePart") then
		return
	end
	local lantern = Instance.new("Part")
	lantern.Name = "GhostLantern"
	lantern.Size = Vector3.new(0.6, 0.9, 0.6)
	lantern.Color = Color3.fromRGB(150, 255, 200)
	lantern.Material = Enum.Material.Neon
	lantern.Transparency = 0.2
	lantern.CanCollide = false
	lantern.CanQuery = false
	lantern.Massless = true
	lantern.CFrame = hip.CFrame * CFrame.new(1.1, -0.3, 0)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(150, 255, 200)
	light.Range = 10
	light.Brightness = 1.5
	light.Parent = lantern
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = hip
	weld.Part1 = lantern
	weld.Parent = lantern
	lantern.Parent = character
end

local WEAR = {
	GhostLantern = wearGhostLantern,
}

function CosmeticService.Owns(player: Player, name: string): boolean
	return (owned[player] or {})[name] == true
end

function CosmeticService.Give(player: Player, name: string): boolean
	if not Config.Cosmetics[name] or CosmeticService.Owns(player, name) then
		return false
	end
	owned[player] = owned[player] or {}
	owned[player][name] = true
	if player.Character and WEAR[name] then
		WEAR[name](player.Character)
	end
	return true
end

function CosmeticService.GetOwnedList(player: Player): { string }
	local list = {}
	for name in owned[player] or {} do
		table.insert(list, name)
	end
	return list
end

function CosmeticService.OnCharacterAdded(player: Player, character: Model)
	for name in owned[player] or {} do
		if WEAR[name] then
			task.defer(WEAR[name], character)
		end
	end
end

function CosmeticService.Init()
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			owned[player] = nil
		end)
	end)
end

return CosmeticService
