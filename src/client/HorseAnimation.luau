--[[
	HorseAnimation: horse gaits and the riding pose, made in code (no animation
	uploads needed).

	  - Deer and buffalo (tagged "Gaited" by AnimalModels) use the same gaits,
	    with their legs cycling faster for their size (StrideScale attribute).
	  - Horses: legs, neck and tail swing on Motor6D joints that HorseService
	    builds into every horse. How fast a horse is moving picks the gait:
	      standing  - still legs, a slow tail swish and the odd head dip
	      walk      - four-beat: each leg in turn
	      trot      - diagonal pairs move together
	      gallop    - hind legs then front legs, big strides, head nodding
	  - Riders (players and lawmen): anyone on a horse sits on top of the saddle with their legs down
	    either side of it (hips held at the saddle, thighs out, shins down).

	Like CombatAnimation, every player's computer poses the horses and riders
	near its camera by writing Motor6D.Transform during RunService.PreSimulation,
	so everyone sees the same thing without anything being sent over the network.
	Only the rider's hips, knees and root joint are posed, so arms and the upper
	body stay free for weapons.
]]

local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")

local HorseAnimation = {}

local MAX_DISTANCE = 300 -- don't animate horses far from the camera

-- Speed (studs/second) where each gait starts
local WALK_FROM = 1.5
local TROT_FROM = 20
local GALLOP_FROM = 50

-- Studs travelled per full stride, per gait (sets how fast the legs cycle)
local STRIDE = { Walk = 5, Trot = 8, Gallop = 15 }
-- Leg swing (degrees) per gait
local SWING = { Walk = 18, Trot = 28, Gallop = 42 }
-- When in the stride each leg moves (0..1), per gait
local TIMING = {
	Walk = { HindLeft = 0, FrontLeft = 0.25, HindRight = 0.5, FrontRight = 0.75 },
	Trot = { FrontLeft = 0, HindRight = 0, FrontRight = 0.5, HindLeft = 0.5 },
	Gallop = { HindLeft = 0, HindRight = 0.1, FrontLeft = 0.45, FrontRight = 0.55 },
}
local LEGS = { "FrontLeft", "FrontRight", "HindLeft", "HindRight" }

type HorseState = {
	Joints: { [string]: Motor6D },
	LastPos: Vector3?,
	Speed: number,
	Phase: number,
	Clock: number,
	StrideScale: number,
}

local horses: { [Model]: HorseState } = {}

local function rad(d: number): number
	return math.rad(d)
end

local function setupHorse(model: Model): HorseState?
	local body = model:FindFirstChild("Body")
	if not body then
		return nil
	end
	local joints = {}
	for _, d in body:GetChildren() do
		if d:IsA("Motor6D") then
			joints[d.Name] = d
		end
	end
	for _, leg in LEGS do
		local upper = model:FindFirstChild(leg .. "Leg")
		local knee = upper and upper:FindFirstChild(leg .. "Knee")
		if knee and knee:IsA("Motor6D") then
			joints[leg .. "Knee"] = knee
		end
	end
	if not joints.FrontLeftHip then
		return nil -- an older horse without joints
	end
	return {
		Joints = joints,
		LastPos = nil,
		Speed = 0,
		Phase = 0,
		Clock = math.random() * 10,
		StrideScale = model:GetAttribute("StrideScale") or 1,
	}
end

local function gaitFor(speed: number): string?
	if speed < WALK_FROM then
		return nil
	elseif speed < TROT_FROM then
		return "Walk"
	elseif speed < GALLOP_FROM then
		return "Trot"
	end
	return "Gallop"
end

local function animateHorse(model: Model, state: HorseState, dt: number)
	local body = model.PrimaryPart
	if not body then
		return
	end
	local pos = body.Position
	if state.LastPos and dt > 0 then
		local flat = (pos - state.LastPos) * Vector3.new(1, 0, 1)
		local measured = flat.Magnitude / dt
		if measured > 300 then
			measured = 0 -- a teleport or whistle, not a run
		end
		-- smoothed, because the server moves wild horses in small steps
		state.Speed += (measured - state.Speed) * math.min(1, dt * 6)
	end
	state.LastPos = pos
	state.Clock += dt

	local j = state.Joints
	local speed = state.Speed * state.StrideScale -- small legs cycle faster
	local gait = gaitFor(speed)
	if not gait then
		state.Phase = 0
		for _, leg in LEGS do
			j[leg .. "Hip"].Transform = CFrame.identity
			if j[leg .. "Knee"] then
				j[leg .. "Knee"].Transform = CFrame.identity
			end
		end
		if j.NeckJoint then
			-- a slow graze every few seconds (negative pitch lowers the head)
			local graze = math.max(0, math.sin(state.Clock * 0.5)) ^ 4
			j.NeckJoint.Transform = CFrame.Angles(rad(-40 * graze), 0, 0)
		end
		if j.TailJoint then
			j.TailJoint.Transform = CFrame.Angles(0, 0, rad(12 * math.sin(state.Clock * 1.7)))
		end
		return
	end

	state.Phase = (state.Phase + dt * speed / STRIDE[gait]) % 1
	local swing = SWING[gait]
	for _, leg in LEGS do
		local t = (state.Phase + TIMING[gait][leg]) * math.pi * 2
		-- positive pitch swings the hoof forward (the horse faces -Z)
		j[leg .. "Hip"].Transform = CFrame.Angles(rad(swing * math.sin(t)), 0, 0)
		local knee = j[leg .. "Knee"]
		if knee then
			-- fold the lower leg back and up while the leg swings forward
			local lift = math.max(0, math.cos(t))
			local front = string.sub(leg, 1, 5) == "Front"
			knee.Transform = CFrame.Angles(rad(-swing * (if front then 1.6 else 1.1) * lift), 0, 0)
		end
	end
	if j.NeckJoint then
		local nodPerStride = if gait == "Walk" then 2 else 1
		local nod = if gait == "Gallop" then 10 else 4
		j.NeckJoint.Transform = CFrame.Angles(rad(nod * math.sin(state.Phase * math.pi * 2 * nodPerStride)), 0, 0)
	end
	if j.TailJoint then
		local lift = if gait == "Gallop" then -30 elseif gait == "Trot" then -15 else 0
		j.TailJoint.Transform = CFrame.Angles(rad(lift), 0, rad(8 * math.sin(state.Phase * math.pi * 4)))
	end
end

---------------------------------------------------------------------------
-- Riders
---------------------------------------------------------------------------

local RIDER_POSE = {
	-- hips held level at the saddle (cancels the sit/run animation's dip)
	Root = CFrame.identity,
	-- thighs forward and out around the horse, shins hanging down its sides
	-- (R15 faces -Z: positive pitch swings a foot forward, negative roll moves the left foot out)
	LeftHip = CFrame.Angles(rad(25), 0, rad(-38)),
	RightHip = CFrame.Angles(rad(25), 0, rad(38)),
	LeftKnee = CFrame.Angles(rad(-40), 0, rad(30)),
	RightKnee = CFrame.Angles(rad(-40), 0, rad(-30)),
}

local riderJoints: { [Model]: { [string]: Instance } } = {}

local function isJoint(thing: Instance): boolean
	return thing:IsA("Motor6D") or thing.ClassName == "AnimationConstraint"
end

local function jointsOf(character: Model): { [string]: Instance }
	local found = riderJoints[character]
	if found then
		return found
	end
	found = {}
	for _, d in character:GetDescendants() do
		if RIDER_POSE[d.Name] and isJoint(d) then
			found[d.Name] = d
		end
	end
	riderJoints[character] = found
	return found
end

local posedRiders: { [Model]: boolean } = {}

local function poseRiders(cameraPos: Vector3)
	local seen = {}
	local riders: { Model } = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(riders, other.Character)
		end
	end
	-- lawmen ride too
	local lawmen = Workspace:FindFirstChild("Lawmen")
	if lawmen then
		for _, npc in lawmen:GetChildren() do
			if npc:IsA("Model") then
				table.insert(riders, npc)
			end
		end
	end
	for _, character in riders do
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and character:GetAttribute("Mounted") and (root.Position - cameraPos).Magnitude < MAX_DISTANCE then
			seen[character] = true
			posedRiders[character] = true
			for name, joint in jointsOf(character) do
				(joint :: any).Transform = RIDER_POSE[name]
			end
		end
	end
	-- put the legs back once someone gets off
	for character in posedRiders do
		if not seen[character] then
			posedRiders[character] = nil
			if character.Parent then
				for _, joint in jointsOf(character) do
					(joint :: any).Transform = CFrame.identity
				end
			end
			riderJoints[character] = nil
		end
	end
end

---------------------------------------------------------------------------

function HorseAnimation.Start()
	local folder = Workspace:WaitForChild("Horses", 60)
	if not folder then
		return
	end
	local function track(model: Instance)
		if model:IsA("Model") and not horses[model] then
			-- the parts arrive a moment after the model on a big map
			task.delay(0.5, function()
				if model.Parent and not horses[model] then
					local state = setupHorse(model)
					if state then
						horses[model] = state
					end
				end
			end)
		end
	end
	for _, model in folder:GetChildren() do
		track(model)
	end
	folder.ChildAdded:Connect(track)
	folder.ChildRemoved:Connect(function(model)
		if model:IsA("Model") then
			horses[model] = nil
		end
	end)

	-- deer and buffalo
	CollectionService:GetInstanceAddedSignal("Gaited"):Connect(track)
	for _, model in CollectionService:GetTagged("Gaited") do
		track(model)
	end
	CollectionService:GetInstanceRemovedSignal("Gaited"):Connect(function(model)
		horses[model :: Model] = nil
	end)

	RunService.PreSimulation:Connect(function(dt)
		local camera = Workspace.CurrentCamera
		local cameraPos = if camera then camera.CFrame.Position else Vector3.zero
		for model, state in horses do
			local body = model.PrimaryPart
			if body and (body.Position - cameraPos).Magnitude < MAX_DISTANCE then
				animateHorse(model, state, dt)
			else
				state.LastPos = nil
			end
		end
		poseRiders(cameraPos)
	end)

	Players.PlayerRemoving:Connect(function(other)
		if other.Character then
			riderJoints[other.Character] = nil
			posedRiders[other.Character] = nil
		end
	end)
end

return HorseAnimation
