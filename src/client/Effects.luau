--[[
	Effects: visual feedback the server asks for (bullet/arrow tracers, hit marker).
	These parts exist only on each player's own screen.
]]

local Debris = game:GetService("Debris")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Hud = require(script.Parent.Hud)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local Effects = {}

local function tracer(weaponName: string, from: Vector3, to: Vector3)
	local weapon = Config.Weapons[weaponName]
	if not weapon then
		return
	end
	local distance = (to - from).Magnitude
	if distance < 0.1 then
		return
	end
	local isArrow = weaponName == "Bow" or weapon.Throw ~= nil
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = weapon.TracerColor or Color3.new(1, 1, 0.6)
	local thickness = weapon.TracerThickness or 0.08
	part.Size = Vector3.new(thickness, thickness, distance)
	part.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -distance / 2)
	part.Parent = Workspace
	Debris:AddItem(part, if isArrow then 0.15 else 0.06)
end

function Effects.Start()
	Remotes.Effect.OnClientEvent:Connect(function(kind: string, ...)
		if kind == "Tracer" then
			tracer(...)
		elseif kind == "Hit" then
			Hud.ShowHit()
		end
	end)
end

return Effects
