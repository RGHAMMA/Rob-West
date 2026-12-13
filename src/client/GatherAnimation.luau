--[[
	GatherAnimation: kneeling to pick up a gold piece, swinging a pickaxe at a
	gold rock, chopping a tree with an axe and lifting lumber off a fallen
	tree. Made in code like CombatAnimation (no animation uploads).

	The server puts GatherAction ("PickUp", "Mine", "Chop", "Haul" or "Process"), GatherStart (server time)
	and GatherPeriod on the character (see ResourceService and LumberService). Every player's
	computer poses the characters near it from those, so everyone sees it.

	  PickUp: kneel on the left knee, reach down to the coin, bring it up to the
	          chest and stand again, over GatherPeriod seconds (3).
	  Chop:   both hands on the axe, twist back and swing it flat into the
	          trunk, once every GatherPeriod seconds (1.1).
	  Haul:   bend at the knees, get both hands under the wood, stand up
	          hugging it to the chest, and again (every 2.6 s).
	  Process: kneel and stay down, hold the catch with the left hand and work
	          a knife in short strokes with the right (traps, every 1.2 s).
	  Mine:   both hands on the pickaxe, raise it over the shoulder and bring it
	          down on the rock, once every GatherPeriod seconds (1.2). The
	          server pays out a strike at the same rate.

	Joints are posed by writing Motor6D.Transform in RunService.PreSimulation
	(after Roblox's own Animator), and put back to rest when the action ends.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local GatherAnimation = {}

local MAX_DISTANCE = 200

type Pose = { [string]: CFrame }

local function rad(d: number): number
	return math.rad(d)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- pitch > 0 swings a limb forward/up (arms: 0 hanging, 90 straight ahead);
-- yaw > 0 swings it toward the character's left
local function limb(pitch: number, yaw: number?): CFrame
	return CFrame.Angles(0, rad(yaw or 0), 0) * CFrame.Angles(rad(pitch), 0, 0)
end

local function bend(degrees: number): CFrame
	return CFrame.Angles(rad(degrees), 0, 0)
end

-- yaw > 0 turns left; pitch < 0 leans forward
local function torso(yaw: number, pitch: number?): CFrame
	return CFrame.Angles(0, rad(yaw), 0) * CFrame.Angles(rad(pitch or 0), 0, 0)
end

---------------------------------------------------------------------------
-- Poses
---------------------------------------------------------------------------

-- p: 0 to 1 over the whole pickup
local function posePickUp(pose: Pose, p: number)
	-- down (0 - 0.3), reach and grab (0.3 - 0.6), bring it up (0.6 - 0.8), stand (0.8 - 1)
	local kneel = smooth(p / 0.3) * (1 - smooth((p - 0.8) / 0.2))
	local reach = smooth((p - 0.25) / 0.25) * (1 - smooth((p - 0.6) / 0.2))
	local lift = smooth((p - 0.6) / 0.15) * (1 - smooth((p - 0.85) / 0.15))

	pose.Root = CFrame.new(0, -1.45 * kneel, 0)
	-- right foot planted in front, left knee on the ground
	pose.RightHip = bend(85 * kneel)
	pose.RightKnee = bend(-88 * kneel)
	pose.LeftHip = bend(-12 * kneel)
	pose.LeftKnee = bend(-95 * kneel)
	pose.LeftAnkle = bend(30 * kneel)
	-- lean over, look down at the coin
	pose.Waist = torso(0, -30 * reach - 8 * kneel)
	pose.Neck = torso(0, -25 * reach)
	-- right hand reaches to the ground in front, then brings the coin up to the chest
	pose.RightShoulder = limb(lerp(lerp(0, 45, reach), 75, lift), -6)
	pose.RightElbow = bend(lerp(lerp(0, 15, reach), 110, lift))
	-- left hand rests on the right knee
	pose.LeftShoulder = limb(35 * kneel, -10)
	pose.LeftElbow = bend(35 * kneel)
end

-- q: 0 to 1 within one swing (strike lands at about 0.8)
local function poseMine(pose: Pose, q: number)
	local raise = smooth(q / 0.6) -- wind up over the right shoulder
	local strike = smooth((q - 0.6) / 0.18) -- bring it down hard
	local armPitch = lerp(lerp(55, 165, raise), 48, strike)
	pose.RightShoulder = limb(armPitch, -12)
	pose.RightElbow = bend(lerp(25, 10, raise))
	pose.LeftShoulder = limb(armPitch - 6, -38)
	pose.LeftElbow = bend(lerp(30, 15, raise))
	pose.Waist = torso(lerp(18, 6, strike), lerp(lerp(-4, 10, raise), -22, strike))
	pose.Neck = torso(-10, lerp(-5, -15, strike))
	-- feet apart, knees a little bent
	pose.Root = CFrame.new(0, -0.25, 0)
	pose.RightHip = limb(14, 0) * CFrame.Angles(0, 0, rad(-6))
	pose.RightKnee = bend(-18)
	pose.LeftHip = limb(-6, 0) * CFrame.Angles(0, 0, rad(6))
	pose.LeftKnee = bend(-12)
end

-- q: 0 to 1 within one axe swing at a tree trunk (LumberService). Wind up
-- over the right shoulder, swing flat into the trunk at about 0.7, pull back.
local function poseChop(pose: Pose, q: number)
	local wind = smooth(q / 0.55)
	local strike = smooth((q - 0.55) / 0.17)
	local back = smooth((q - 0.8) / 0.2)
	local function mix(rest: number, wound: number, hit: number): number
		return lerp(lerp(lerp(rest, wound, wind), hit, strike), rest, back)
	end
	local twist = mix(0, -50, 22) -- turn the shoulders right, then whip left
	pose.Waist = torso(twist, mix(-4, 2, -10))
	pose.Neck = torso(-twist * 0.6, -6)
	-- both hands on the handle, arms swinging across the body
	local armYaw = mix(8, -30, 30)
	pose.RightShoulder = limb(mix(60, 100, 78), armYaw)
	pose.RightElbow = bend(mix(25, 55, 8))
	pose.LeftShoulder = limb(mix(58, 92, 76), armYaw + 28)
	pose.LeftElbow = bend(mix(35, 65, 18))
	-- feet planted wide, knees bent
	pose.Root = CFrame.new(0, -0.3, 0)
	pose.RightHip = limb(16, 0) * CFrame.Angles(0, 0, rad(-8))
	pose.RightKnee = bend(-20)
	pose.LeftHip = limb(-8, 0) * CFrame.Angles(0, 0, rad(8))
	pose.LeftKnee = bend(-14)
end

-- q: 0 to 1 within one lift (repeats): bend at the knees, get both hands under
-- a piece of wood, straighten up and hug it to the chest, then go back down.
local function poseHaul(pose: Pose, q: number)
	local down = smooth(q / 0.3) * (1 - smooth((q - 0.45) / 0.25))
	local lift = smooth((q - 0.4) / 0.25) * (1 - smooth((q - 0.85) / 0.15))
	pose.Root = CFrame.new(0, -1.1 * down, 0)
	pose.RightHip = bend(70 * down)
	pose.RightKnee = bend(-80 * down)
	pose.LeftHip = bend(70 * down)
	pose.LeftKnee = bend(-80 * down)
	pose.Waist = torso(0, -38 * down + 4 * lift) -- lean back a touch with the load
	pose.Neck = torso(0, -20 * down)
	-- arms reach down together, then come up under the wood to the chest
	pose.RightShoulder = limb(lerp(30 * down, 70, lift), 14)
	pose.RightElbow = bend(lerp(10 * down, 95, lift))
	pose.LeftShoulder = limb(lerp(30 * down, 70, lift), -14)
	pose.LeftElbow = bend(lerp(10 * down, 95, lift))
end

-- q: 0 to 1 within one knife stroke (PropertyService, processing rabbits at a
-- trap). Kneels on the left knee and stays down, leans over the catch, the left
-- hand holds it steady on the ground while the right hand works a knife in
-- short strokes. Nothing graphic: it just looks like careful work.
local function poseProcess(pose: Pose, q: number, elapsed: number)
	local down = smooth(elapsed / 0.5) -- kneel down at the start, then stay there
	local stroke = math.sin(q * math.pi * 2) -- back and forth
	pose.Root = CFrame.new(0, -1.45 * down, 0)
	pose.RightHip = bend(85 * down)
	pose.RightKnee = bend(-88 * down)
	pose.LeftHip = bend(-12 * down)
	pose.LeftKnee = bend(-95 * down)
	pose.LeftAnkle = bend(30 * down)
	pose.Waist = torso(-6 * down, -32 * down)
	pose.Neck = torso(4, -28 * down)
	-- left hand down on the ground in front, holding the catch
	pose.LeftShoulder = limb(52 * down, 8)
	pose.LeftElbow = bend(22 * down)
	-- right hand with the knife, short strokes towards the body and back
	pose.RightShoulder = limb((48 + 8 * stroke) * down, -14 + 6 * stroke)
	pose.RightElbow = bend((34 - 14 * stroke) * down)
	pose.RightWrist = CFrame.Angles(rad(-10 * stroke), 0, 0)
end

---------------------------------------------------------------------------
-- Joints
---------------------------------------------------------------------------

local jointCache: { [Model]: { [string]: Instance | false } } = {}
local posed: { [Model]: { [Instance]: boolean } } = {}

local function isJoint(thing: Instance): boolean
	return thing:IsA("Motor6D") or thing.ClassName == "AnimationConstraint"
end

local function joint(character: Model, name: string): Instance?
	local cache = jointCache[character]
	if not cache then
		cache = {}
		jointCache[character] = cache
	end
	local found = cache[name]
	if found == false then
		return nil
	end
	if found and found.Parent then
		return found
	end
	for _, d in character:GetDescendants() do
		if d.Name == name and isJoint(d) then
			cache[name] = d
			return d
		end
	end
	cache[name] = false
	return nil
end

local function rest(character: Model)
	local joints = posed[character]
	if joints then
		for j in joints do
			if j.Parent then
				(j :: any).Transform = CFrame.new()
			end
		end
		posed[character] = nil
	end
end

local function animate(character: Model, now: number)
	local action = character:GetAttribute("GatherAction")
	local start = character:GetAttribute("GatherStart")
	local period = character:GetAttribute("GatherPeriod")
	if typeof(action) ~= "string" or typeof(start) ~= "number" or typeof(period) ~= "number" or period <= 0 then
		rest(character)
		return
	end
	local elapsed = math.max(0, now - start)
	local pose: Pose = {}
	if action == "PickUp" then
		posePickUp(pose, math.clamp(elapsed / period, 0, 1))
	elseif action == "Mine" then
		poseMine(pose, (elapsed / period) % 1)
	elseif action == "Chop" then
		poseChop(pose, (elapsed / period) % 1)
	elseif action == "Haul" then
		poseHaul(pose, (elapsed / period) % 1)
	elseif action == "Process" then
		poseProcess(pose, (elapsed / period) % 1, elapsed)
	else
		rest(character)
		return
	end
	local current = posed[character] or {}
	for name, cf in pose do
		local j = joint(character, name)
		if j then
			(j :: any).Transform = cf
			current[j] = true
		end
	end
	posed[character] = current
end

function GatherAnimation.Start()
	local lastFlush = os.clock()
	RunService.PreSimulation:Connect(function()
		local now = Workspace:GetServerTimeNow()
		local camera = Workspace.CurrentCamera
		local cameraPos = if camera then camera.CFrame.Position else Vector3.zero
		local seen = {}
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if character and root and (root.Position - cameraPos).Magnitude < MAX_DISTANCE then
				seen[character] = true
				animate(character, now)
			end
		end
		for character in posed do
			if not seen[character] then
				if character.Parent then
					rest(character)
				else
					posed[character] = nil
				end
			end
		end
		if os.clock() - lastFlush > 3 then
			lastFlush = os.clock()
			for character in jointCache do
				if not character.Parent then
					jointCache[character] = nil
				end
			end
		end
	end)
end

return GatherAnimation
