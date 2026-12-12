--[[
	Effects: visual feedback the server asks for (bullet/arrow tracers, hit
	marker, thrown weapons flying through the air).
	These parts exist only on each player's own screen.
]]

local Debris = game:GetService("Debris")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local WeaponLooks = require(ReplicatedStorage.Shared.WeaponLooks)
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
	local isArrow = weaponName == "Bow"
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


local SPINS_PER_SECOND = { Tomahawk = 2.5 } -- end over end; spears fly point first
local LINGER_SECONDS = 3 -- how long a thrown weapon stays where it landed

local function fadeAndRemove(model: Model)
	task.delay(LINGER_SECONDS, function()
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				TweenService:Create(part, TweenInfo.new(0.6), { Transparency = 1 }):Play()
			end
		end
		Debris:AddItem(model, 0.7)
	end)
end

-- Ground (or whatever's there) below a point, ignoring characters
local function groundBelow(position: Vector3, ignore: { Instance }): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local result = Workspace:Raycast(position + Vector3.new(0, 1, 0), Vector3.new(0, -60, 0), params)
	return if result then result.Position else position - Vector3.new(0, 3, 0)
end

-- A thrown weapon (or an arrow) flying in a gentle arc from the thrower's hand to where it lands.
-- sticks = true: it hit the ground or a wall and stays stuck in it.
-- sticks = false: it hit someone, so it bounces off and drops to the ground.
local function thrown(weaponName: string, from: Vector3, to: Vector3, flight: number, sticks: boolean)
	local model = WeaponLooks.BuildProjectile(weaponName)
	if not model or typeof(from) ~= "Vector3" or typeof(to) ~= "Vector3" then
		return
	end
	flight = math.max(tonumber(flight) or 0.3, 0.05)
	local distance = (to - from).Magnitude
	local arc = math.min(distance * (if weaponName == "Arrow" then 0.015 else 0.06), 5)
	local spinRate = (SPINS_PER_SECOND[weaponName] or 0) * math.pi * 2
	local length = (model.PrimaryPart :: BasePart).Size.Z

	local function positionAt(t: number): Vector3
		return from:Lerp(to, t) + Vector3.new(0, arc * 4 * t * (1 - t), 0)
	end
	local function directionAt(t: number): Vector3
		local a, b = positionAt(math.max(t - 0.02, 0)), positionAt(math.min(t + 0.02, 1))
		local d = b - a
		return if d.Magnitude > 1e-3 then d.Unit else (to - from).Unit
	end

	model:PivotTo(CFrame.lookAt(from, from + directionAt(0)))
	model.Parent = Workspace

	local start = os.clock()
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local elapsed = os.clock() - start
		local t = math.min(elapsed / flight, 1)
		local position = positionAt(t)
		local look = CFrame.lookAt(position, position + directionAt(t))
		if spinRate > 0 then
			look *= CFrame.Angles(-elapsed * spinRate, 0, 0)
		end
		model:PivotTo(look)
		if t < 1 then
			return
		end
		connection:Disconnect()

		local dir = directionAt(1)
		if sticks then
			-- bury the front end a little way into whatever it hit
			local stuck = CFrame.lookAt(to, to + dir)
			if spinRate > 0 then
				stuck *= CFrame.Angles(math.rad(-50), 0, 0) -- blade-first
			end
			model:PivotTo(stuck * CFrame.new(0, 0, length / 2 - 0.5))
		else
			-- bounce off and fall flat on the ground
			local ground = groundBelow(to, { model })
			local lying = CFrame.new(ground + Vector3.new(0, 0.2, 0)) * CFrame.lookAt(Vector3.zero, Vector3.new(dir.X, 0, dir.Z) + Vector3.new(0, 0, 1e-3)).Rotation * CFrame.Angles(0, 0, math.rad(90))
			local value = Instance.new("CFrameValue")
			value.Value = model:GetPivot()
			value.Changed:Connect(function(cf)
				if model.Parent then
					model:PivotTo(cf)
				end
			end)
			TweenService:Create(value, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Value = lying }):Play()
			Debris:AddItem(value, 1)
		end
		fadeAndRemove(model)
	end)
end

function Effects.Start()
	Remotes.Effect.OnClientEvent:Connect(function(kind: string, ...)
		if kind == "Tracer" then
			tracer(...)
		elseif kind == "Thrown" then
			thrown(...)
		elseif kind == "Hit" then
			Hud.ShowHit()
		end
	end)
end

return Effects
