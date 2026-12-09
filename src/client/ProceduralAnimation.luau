--[[
	ProceduralAnimation: animation made in code, so no animation files need
	uploading to Roblox.

	  - Horse legs: walk, trot and gallop depending on how fast the horse moves,
	    plus a head nod and tail swish.
	  - Riding pose: legs astride the horse, bouncing with the gait.
	  - Weapon moves: knife/tomahawk/axe slash, spear stab, throws, and gun/bow
	    recoil. Aiming pose while holding a bow or gun.
	  - NPCs (bots, bandits, lawmen) raise their gun arm while they're in a fight
	    and kick with recoil when they fire.

	How: every frame, each player's computer bends the joints (Motor6D.Transform)
	of the characters and horses near them. It's purely visual: nothing here
	changes the game rules.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local player = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local ProceduralAnimation = {}

local MAX_DISTANCE = 220 -- don't bother animating things far from the camera
local TWO_PI = math.pi * 2

local function rad(d: number): number
	return math.rad(d)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * math.clamp(t, 0, 1)
end

local function easeOut(t: number): number
	t = math.clamp(t, 0, 1)
	return 1 - (1 - t) * (1 - t)
end

local function nearCamera(position: Vector3): boolean
	local camera = Workspace.CurrentCamera
	return camera ~= nil and (camera.CFrame.Position - position).Magnitude < MAX_DISTANCE
end

---------------------------------------------------------------------------
-- Horses
---------------------------------------------------------------------------

type HorseState = { LastPos: Vector3?, Speed: number, Phase: number }
local horseStates: { [Model]: HorseState } = {}

local GAITS = {
	-- offsets are fractions of a stride for FL, FR, BL, BR
	Walk = { Amplitude = 22, Offsets = { LegFL = 0, LegFR = 0.5, LegBL = 0.75, LegBR = 0.25 } },
	Trot = { Amplitude = 34, Offsets = { LegFL = 0, LegFR = 0.5, LegBL = 0.5, LegBR = 0 } },
	Gallop = { Amplitude = 48, Offsets = { LegFL = 0, LegFR = 0.12, LegBL = 0.5, LegBR = 0.62 } },
}

local function gaitFor(speed: number): (string, number)
	if speed < 12 then
		return "Walk", speed / 5
	elseif speed < 26 then
		return "Trot", speed / 8
	end
	return "Gallop", math.min(speed / 11, 3.6)
end

local function animateHorse(model: Model, dt: number)
	local body = model:FindFirstChild("Body") :: BasePart?
	if not body then
		return
	end
	local pos = body.Position
	if not nearCamera(pos) then
		return
	end
	local state = horseStates[model]
	if not state then
		state = { LastPos = nil, Speed = 0, Phase = 0 }
		horseStates[model] = state
	end
	local rawSpeed = 0
	if state.LastPos and dt > 0 then
		local delta = pos - state.LastPos
		rawSpeed = Vector3.new(delta.X, 0, delta.Z).Magnitude / dt
	end
	state.LastPos = pos
	state.Speed += (rawSpeed - state.Speed) * math.min(1, dt * 6)

	local gaitName, stridesPerSecond = gaitFor(state.Speed)
	local gait = GAITS[gaitName]
	state.Phase = (state.Phase + dt * stridesPerSecond * TWO_PI) % TWO_PI
	local moving = math.clamp(state.Speed / 3, 0, 1) -- fade the motion in and out

	for _, legName in { "LegFL", "LegFR", "LegBL", "LegBR" } do
		local joint = body:FindFirstChild(legName .. "Joint") :: Motor6D?
		if joint then
			local angle = math.sin(state.Phase + gait.Offsets[legName] * TWO_PI) * rad(gait.Amplitude) * moving
			joint.Transform = CFrame.Angles(angle, 0, 0)
		end
	end
	local head = body:FindFirstChild("HeadJoint") :: Motor6D?
	if head then
		head.Transform = CFrame.Angles(math.sin(state.Phase * 2) * rad(6) * moving, 0, 0)
	end
	local tail = body:FindFirstChild("TailJoint") :: Motor6D?
	if tail then
		tail.Transform = CFrame.Angles(0, 0, math.sin(os.clock() * 2.5) * rad(12) + math.sin(state.Phase) * rad(10) * moving)
	end
end

---------------------------------------------------------------------------
-- Characters (players and NPCs)
---------------------------------------------------------------------------

type Swing = { Style: string, Weapon: string, Start: number, Duration: number }
local swings: { [Model]: Swing } = {}

local DURATIONS = { Slash = 0.35, Stab = 0.3, Throw = 0.45, Shoot = 0.2 }

local function joint(character: Model, name: string): Motor6D?
	local found = character:FindFirstChild(name, true)
	return if found and found:IsA("Motor6D") then found else nil
end

local function heldWeapon(character: Model): (string?, any)
	local tool = character:FindFirstChildOfClass("Tool")
	local name = tool and tool:GetAttribute("Weapon")
	return name, name and Config.Weapons[name]
end

-- Aim pitch in degrees for the right arm (90 = straight forward)
local function aimPitch(character: Model): number
	if character == player.Character then
		local camera = Workspace.CurrentCamera
		if camera then
			return 90 + math.deg(math.asin(math.clamp(camera.CFrame.LookVector.Y, -0.9, 0.9)))
		end
	end
	return 90
end

local function poseRiding(character: Model, phase: number, bounce: number)
	local leftHip, rightHip = joint(character, "LeftHip"), joint(character, "RightHip")
	local leftKnee, rightKnee = joint(character, "LeftKnee"), joint(character, "RightKnee")
	local root = joint(character, "Root")
	if leftHip then
		leftHip.Transform = CFrame.Angles(rad(50), 0, rad(-28))
	end
	if rightHip then
		rightHip.Transform = CFrame.Angles(rad(50), 0, rad(28))
	end
	if leftKnee then
		leftKnee.Transform = CFrame.Angles(rad(-65), 0, 0)
	end
	if rightKnee then
		rightKnee.Transform = CFrame.Angles(rad(-65), 0, 0)
	end
	if root then
		root.Transform = CFrame.new(0, math.abs(math.sin(phase)) * 0.35 * bounce, 0) * CFrame.Angles(rad(-5 * bounce), 0, 0)
	end
end

local function poseSwing(character: Model, swing: Swing, now: number): boolean
	local p = (now - swing.Start) / swing.Duration
	if p >= 1 then
		return false
	end
	local shoulder = joint(character, "RightShoulder")
	local elbow = joint(character, "RightElbow")
	if not shoulder then
		return false
	end
	local pitch, roll, elbowPitch = 90, 0, 0
	if swing.Style == "Slash" then
		-- raise the arm, then chop down across the body
		if p < 0.35 then
			pitch = lerp(80, 170, easeOut(p / 0.35))
			elbowPitch = lerp(0, 40, p / 0.35)
		else
			pitch = lerp(170, -10, easeOut((p - 0.35) / 0.65))
			elbowPitch = lerp(40, 0, (p - 0.35) / 0.65)
		end
		roll = -20
	elseif swing.Style == "Stab" then
		-- pull back, then thrust forward
		if p < 0.3 then
			pitch = lerp(80, 40, p / 0.3)
			elbowPitch = lerp(0, 90, p / 0.3)
		else
			pitch = lerp(40, 100, easeOut((p - 0.3) / 0.7))
			elbowPitch = lerp(90, 0, easeOut((p - 0.3) / 0.7))
		end
	elseif swing.Style == "Throw" then
		-- wind up behind the head, then fling
		if p < 0.45 then
			pitch = lerp(90, 200, easeOut(p / 0.45))
			elbowPitch = lerp(0, 70, p / 0.45)
		else
			pitch = lerp(200, 50, easeOut((p - 0.45) / 0.55))
			elbowPitch = lerp(70, 0, (p - 0.45) / 0.55)
		end
	elseif swing.Style == "Shoot" then
		-- kick up, then settle back on target
		pitch = aimPitch(character) + 22 * (1 - p) * (1 - p)
		elbowPitch = 10 * (1 - p)
	end
	shoulder.Transform = CFrame.Angles(rad(pitch), 0, rad(roll))
	if elbow then
		elbow.Transform = CFrame.Angles(rad(elbowPitch), 0, 0)
	end
	return true
end

local function poseAiming(character: Model, weaponName: string?)
	local shoulder = joint(character, "RightShoulder")
	local elbow = joint(character, "RightElbow")
	local pitch = aimPitch(character)
	if weaponName == "Bow" then
		-- bow arm out front, drawing arm pulled back to the chest
		local leftShoulder, leftElbow = joint(character, "LeftShoulder"), joint(character, "LeftElbow")
		if leftShoulder then
			leftShoulder.Transform = CFrame.Angles(rad(pitch), 0, rad(10))
		end
		if leftElbow then
			leftElbow.Transform = CFrame.new()
		end
		if shoulder then
			shoulder.Transform = CFrame.Angles(rad(pitch), rad(35), 0)
		end
		if elbow then
			elbow.Transform = CFrame.Angles(rad(100), 0, 0)
		end
		return
	end
	if shoulder then
		shoulder.Transform = CFrame.Angles(rad(pitch), 0, 0)
	end
	if elbow then
		elbow.Transform = CFrame.new()
	end
end

local function animateCharacter(character: Model, isNpc: boolean, now: number)
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 or not nearCamera(root.Position) then
		return
	end

	-- riding
	if character:GetAttribute("Mounted") then
		local v = root.AssemblyLinearVelocity
		local speed = Vector3.new(v.X, 0, v.Z).Magnitude
		local _, strides = gaitFor(speed)
		local phase = now * strides * TWO_PI
		poseRiding(character, phase, math.clamp(speed / 20, 0, 1))
	end

	-- weapon moves win over the aiming pose
	local swing = swings[character]
	if swing then
		if poseSwing(character, swing, now) then
			return
		end
		swings[character] = nil
	end

	if isNpc then
		if character:GetAttribute("Aiming") then
			poseAiming(character, nil)
		end
	else
		local weaponName, weapon = heldWeapon(character)
		if weapon and weapon.Kind == "Ranged" then
			poseAiming(character, weaponName)
		end
	end
end

---------------------------------------------------------------------------

-- Play a weapon move on a character right away (used for your own attacks,
-- so they feel instant; everyone else gets it from the server).
function ProceduralAnimation.Play(character: Model, weaponName: string, style: string)
	local duration = DURATIONS[style] or 0.3
	if weaponName == "Axe" and style == "Slash" then
		duration = 0.5 -- heavy
	end
	swings[character] = { Style = style, Weapon = weaponName, Start = os.clock(), Duration = duration }
end

function ProceduralAnimation.Start()
	Remotes.Effect.OnClientEvent:Connect(function(kind, model, weaponName, style)
		if kind == "Swing" and typeof(model) == "Instance" and model:IsA("Model") then
			if model == player.Character then
				return -- already played when you clicked
			end
			ProceduralAnimation.Play(model, weaponName, style)
		end
	end)

	local npcFolders = {}
	for _, name in { "Bots", "Lawmen", "BanditCamps" } do
		task.spawn(function()
			table.insert(npcFolders, Workspace:WaitForChild(name))
		end)
	end
	local horsesFolder: Instance? = nil
	task.spawn(function()
		horsesFolder = Workspace:WaitForChild("Horses")
	end)

	RunService.Stepped:Connect(function(_, dt)
		local now = os.clock()
		if horsesFolder then
			for _, model in horsesFolder:GetChildren() do
				if model:IsA("Model") then
					animateHorse(model, dt)
				end
			end
		end
		for model in horseStates do
			if not model.Parent then
				horseStates[model] = nil
			end
		end
		for _, other in Players:GetPlayers() do
			if other.Character then
				animateCharacter(other.Character, false, now)
			end
		end
		for _, folder in npcFolders do
			for _, npc in folder:GetChildren() do
				if npc:IsA("Model") and npc:FindFirstChildOfClass("Humanoid") then
					animateCharacter(npc, true, now)
				end
			end
		end
		for model in swings do
			if not model.Parent then
				swings[model] = nil
			end
		end
	end)
end

return ProceduralAnimation
