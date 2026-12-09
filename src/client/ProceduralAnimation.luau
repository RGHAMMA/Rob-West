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
--[[
	Angles used below, in degrees, for an R15 body:
	  arm pitch: 0 = hanging down, 90 = pointing straight ahead, 180 = straight up
	  yaw: positive turns toward the character's left
	  waist pitch: negative leans forward
	Each frame we build a "pose" (joint name -> CFrame), then write it to the
	joints. Joints we posed last frame but not this one are put back to rest, so
	nothing gets stuck when a move ends.
]]

type Swing = { Style: string, Weapon: string, Start: number, Duration: number }
local swings: { [Model]: Swing } = {}

local DURATIONS = { Slash = 0.35, Stab = 0.42, Throw = 0.6, Shoot = 0.25 }
local HEAVY_GUNS = { Rifle = true, Shotgun = true }

type Pose = { [string]: CFrame }

local jointCache: { [Model]: { [string]: Motor6D } } = {}
local posedLastFrame: { [Model]: { [Motor6D]: boolean } } = {}

local function joint(character: Model, name: string): Motor6D?
	local cache = jointCache[character]
	if not cache then
		cache = {}
		jointCache[character] = cache
	end
	local found = cache[name]
	if found and found.Parent then
		return found
	end
	local search = character:FindFirstChild(name, true)
	if search and search:IsA("Motor6D") then
		cache[name] = search
		return search
	end
	return nil
end

local function heldWeapon(character: Model): (string?, any)
	local tool = character:FindFirstChildOfClass("Tool")
	local name = tool and tool:GetAttribute("Weapon")
	return name, name and Config.Weapons[name]
end

-- an arm (or leg) rotation: turn by yaw, then swing up by pitch
local function limb(pitch: number, yaw: number?): CFrame
	return CFrame.Angles(0, rad(yaw or 0), 0) * CFrame.Angles(rad(pitch), 0, 0)
end

local function bend(degrees: number): CFrame
	return CFrame.Angles(rad(degrees), 0, 0)
end

local function torso(yaw: number, pitch: number?): CFrame
	return CFrame.Angles(0, rad(yaw), 0) * CFrame.Angles(rad(pitch or 0), 0, 0)
end

-- How far up or down you're aiming, in degrees above level
local function aimUp(character: Model): number
	if character == player.Character then
		local camera = Workspace.CurrentCamera
		if camera then
			return math.clamp(math.deg(math.asin(math.clamp(camera.CFrame.LookVector.Y, -0.95, 0.95))), -45, 45)
		end
	end
	return 0
end

-- Holding a gun or bow up, ready to fire. kick (0..1) adds recoil.
local function poseAim(pose: Pose, character: Model, weaponName: string?, kick: number)
	local a = aimUp(character)
	if weaponName == "Bow" then
		-- side-on archer stance: bow arm out at the target, drawing hand back at the chin
		local k = kick * 25
		pose.Waist = torso(-55, kick * 4)
		pose.Neck = torso(50)
		pose.LeftShoulder = limb(90 + a, 55)
		pose.LeftElbow = bend(0)
		pose.RightShoulder = limb(95 + a + k, 85)
		pose.RightElbow = bend(math.max(0, 125 - kick * 125))
		return
	end
	if weaponName and HEAVY_GUNS[weaponName] then
		-- long gun: both hands on it, stock at the shoulder
		local k = kick * 40
		pose.Waist = torso(25, kick * 10)
		pose.Neck = torso(-25, -kick * 6)
		pose.RightShoulder = limb(75 + a + k, -20)
		pose.RightElbow = bend(45 + k * 0.4)
		pose.LeftShoulder = limb(90 + a + k * 0.8, -40)
		pose.LeftElbow = bend(15 + k * 0.3)
		return
	end
	-- pistol: duelist stance, gun arm straight out at the target
	local k = kick * 35
	pose.Waist = torso(30, kick * 6)
	pose.Neck = torso(-30)
	pose.RightShoulder = limb(90 + a + k, -30)
	pose.RightElbow = bend(k * 0.6)
	pose.LeftShoulder = limb(-8, 0)
	pose.LeftElbow = bend(10)
end

local function poseRiding(pose: Pose, character: Model, phase: number, bounce: number, handsFree: boolean)
	pose.LeftHip = CFrame.Angles(rad(55), 0, rad(-30))
	pose.RightHip = CFrame.Angles(rad(55), 0, rad(30))
	pose.LeftKnee = bend(-70)
	pose.RightKnee = bend(-70)
	pose.LeftAnkle = bend(15)
	pose.RightAnkle = bend(15)
	pose.Root = CFrame.new(0, math.abs(math.sin(phase)) * 0.4 * bounce, 0) * CFrame.Angles(rad(-6 * bounce), 0, 0)
	if handsFree then
		-- holding the reins
		pose.LeftShoulder = limb(35, -10)
		pose.LeftElbow = bend(55)
		pose.RightShoulder = limb(35, 10)
		pose.RightElbow = bend(55)
	end
end

-- returns false once the move has finished
local function poseSwing(pose: Pose, character: Model, swing: Swing, now: number): boolean
	local p = (now - swing.Start) / swing.Duration
	if p >= 1 then
		return false
	end
	if swing.Style == "Slash" then
		-- raise the arm up and back, then chop down and across the body
		if p < 0.35 then
			local t = easeOut(p / 0.35)
			pose.RightShoulder = limb(lerp(80, 175, t), lerp(0, -25, t))
			pose.RightElbow = bend(lerp(0, 50, t))
			pose.Waist = torso(lerp(0, -25, t), lerp(0, 6, t))
		else
			local t = easeOut((p - 0.35) / 0.65)
			pose.RightShoulder = limb(lerp(175, -5, t), lerp(-25, 40, t))
			pose.RightElbow = bend(lerp(50, 5, t))
			pose.Waist = torso(lerp(-25, 25, t), lerp(6, -12, t))
		end
	elseif swing.Style == "Stab" then
		-- spear held level at the hip, pulled back, then driven straight ahead
		local back, thrust
		if p < 0.35 then
			back, thrust = easeOut(p / 0.35), 0
		elseif p < 0.6 then
			back, thrust = 1, easeOut((p - 0.35) / 0.25)
		else
			back, thrust = 1, 1 - easeOut((p - 0.6) / 0.4) * 0.6
		end
		-- the upper arm and forearm angles always add up to 90, so the spear stays level
		local upper = lerp(lerp(60, 10, back), 90, thrust)
		local slide = lerp(lerp(0, 0.7, back), -0.9, thrust)
		pose.RightShoulder = CFrame.new(0, 0, slide) * limb(upper, 10)
		pose.RightElbow = bend(90 - upper)
		pose.LeftShoulder = CFrame.new(0, 0, slide * 0.6) * limb(upper * 0.8, -35)
		pose.LeftElbow = bend(40)
		pose.Waist = torso(lerp(lerp(0, -30, back), 20, thrust), lerp(0, -15, thrust))
	elseif swing.Style == "Throw" then
		-- wind up with the weapon behind the head, other arm pointing ahead, then hurl it
		if p < 0.4 then
			local t = easeOut(p / 0.4)
			pose.RightShoulder = limb(lerp(60, 205, t), lerp(0, -30, t))
			pose.RightElbow = bend(lerp(0, 85, t))
			pose.LeftShoulder = limb(lerp(0, 105, t), lerp(0, 10, t))
			pose.Waist = torso(lerp(0, -40, t), lerp(0, 10, t))
		elseif p < 0.65 then
			local t = easeOut((p - 0.4) / 0.25)
			pose.RightShoulder = limb(lerp(205, 70, t), lerp(-30, 30, t))
			pose.RightElbow = bend(lerp(85, 0, t))
			pose.LeftShoulder = limb(lerp(105, 20, t), 10)
			pose.Waist = torso(lerp(-40, 30, t), lerp(10, -18, t))
		else
			local t = (p - 0.65) / 0.35
			pose.RightShoulder = limb(lerp(70, 20, t), lerp(30, 0, t))
			pose.RightElbow = bend(0)
			pose.LeftShoulder = limb(lerp(20, 0, t), 0)
			pose.Waist = torso(lerp(30, 0, t), lerp(-18, 0, t))
		end
	elseif swing.Style == "Shoot" then
		-- aim, then kick back and settle
		poseAim(pose, character, swing.Weapon, (1 - p) * (1 - p))
	end
	return true
end

local function applyPose(character: Model, pose: Pose)
	local previous = posedLastFrame[character]
	local current: { [Motor6D]: boolean } = {}
	for name, cf in pose do
		local j = joint(character, name)
		if j then
			j.Transform = cf
			current[j] = true
		end
	end
	if previous then
		for j in previous do
			if not current[j] and j.Parent then
				j.Transform = CFrame.new() -- back to rest; the normal animations take over
			end
		end
	end
	posedLastFrame[character] = if next(current) then current else nil
end

local function animateCharacter(character: Model, isNpc: boolean, now: number)
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 or not nearCamera(root.Position) then
		return
	end
	local pose: Pose = {}
	local weaponName, weapon = heldWeapon(character)

	if character:GetAttribute("Mounted") then
		local v = root.AssemblyLinearVelocity
		local speed = Vector3.new(v.X, 0, v.Z).Magnitude
		local _, strides = gaitFor(speed)
		poseRiding(pose, character, now * strides * TWO_PI, math.clamp(speed / 20, 0, 1), weapon == nil)
	end

	if isNpc then
		if character:GetAttribute("Aiming") then
			poseAim(pose, character, nil, 0)
		end
	elseif weapon and weapon.Kind == "Ranged" then
		poseAim(pose, character, weaponName, 0)
	end

	-- weapon moves win over everything else
	local swing = swings[character]
	if swing and not poseSwing(pose, character, swing, now) then
		swings[character] = nil
	end

	applyPose(character, pose)
end

---------------------------------------------------------------------------

-- Play a weapon move on a character right away (used for your own attacks,
-- so they feel instant; everyone else gets it from the server).
function ProceduralAnimation.Play(character: Model, weaponName: string, style: string)
	local duration = DURATIONS[style] or 0.3
	if weaponName == "Axe" and style == "Slash" then
		duration = 0.5 -- heavy
	elseif style == "Shoot" and HEAVY_GUNS[weaponName] then
		duration = 0.35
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
		for model in jointCache do
			if not model.Parent then
				jointCache[model] = nil
				posedLastFrame[model] = nil
			end
		end
	end)
end

return ProceduralAnimation
