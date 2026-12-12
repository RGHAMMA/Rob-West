--[[
	CombatAnimation: weapon moves made in code (no animation uploads needed).

	  - Knife: a quick jab straight ahead (Thrust).
	  - Spear: held level in both hands, then a lunging two-handed thrust.
	  - Tomahawk / axe: overhead chop.
	  - Throw: wind up behind the head and hurl (the weapon itself is drawn
	    flying by Effects.luau).
	  - Guns and bow: the arm kicks up, the shoulders rock back, and your own
	    camera jumps a little (recoil). Rifles and shotguns are held in both hands.
	  - Bots, bandits and lawmen kick back the same way when they fire.

	How it works: every frame, each player's computer bends the joints of the
	characters near it by writing Motor6D.Transform during
	RunService.PreSimulation. Roblox's own Animator writes Transform just before
	PreSimulation, so whatever we write there is what gets drawn that frame.
	Joints we stop posing are put back to rest and the normal walk/idle/hold
	animations take over again.

	Why the earlier animation pass looked broken (rolled back on Dec 12):
	  - The spear "chopped" because clicking far away turned into a throw, and
	    the throw was an overhead arc. Throwing now has its own button.
	  - "Aiming" used almost the same pose as Roblox's default tool-holding
	    pose, so it looked like nothing changed, and recoil was a short 35 degree
	    arm twitch with no camera kick. Recoil is now bigger, longer, moves the
	    whole upper body and kicks your camera.
	  - The joint lookup only accepted Motor6D. Places that use Roblox's newer
	    avatar joints (AnimationConstraint) would silently get no animation at
	    all. Both kinds are accepted now.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local player = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local CombatAnimation = {}

local MAX_DISTANCE = 250 -- don't bother animating characters far from the camera

local DURATIONS = {
	Thrust = 0.36,
	SpearThrust = 0.55,
	Chop = 0.45,
	Throw = 0.55,
	Shoot = 0.32,
}
-- Fraction of the throw move at which the weapon leaves the hand.
-- The server waits THROW_RELEASE_SECONDS before launching it (see CombatService).
CombatAnimation.THROW_RELEASE = 0.42

local HEAVY_GUNS = { Rifle = true, Shotgun = true }
local CAMERA_KICK = { SixShooter = 3, Rifle = 5, Shotgun = 7, Bow = 1 } -- degrees

local function rad(d: number): number
	return math.rad(d)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function ease(t: number): number
	t = math.clamp(t, 0, 1)
	return 1 - (1 - t) * (1 - t)
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

---------------------------------------------------------------------------
-- Joints
---------------------------------------------------------------------------
--[[
	R15 angles used below, in degrees:
	  arm pitch: 0 = hanging down, 90 = pointing straight ahead, 180 = straight up
	  arm yaw: positive swings the arm toward the character's left (across the body)
	  elbow: positive bends the forearm forward
	  waist yaw: positive turns the chest left, bringing the right shoulder forward
	  waist pitch: negative leans forward, positive rocks back
	A weapon in your hand points the way your forearm points (shoulder pitch +
	elbow bend = 90 means the weapon is level).
]]

type Pose = { [string]: CFrame }

local function limb(pitch: number, yaw: number?): CFrame
	return CFrame.Angles(0, rad(yaw or 0), 0) * CFrame.Angles(rad(pitch), 0, 0)
end

local function bend(degrees: number): CFrame
	return CFrame.Angles(rad(degrees), 0, 0)
end

local function torso(yaw: number, pitch: number?): CFrame
	return CFrame.Angles(0, rad(yaw), 0) * CFrame.Angles(rad(pitch or 0), 0, 0)
end

local jointCache: { [Model]: { [string]: Instance | false } } = {}
local posedLastFrame: { [Model]: { [Instance]: boolean } } = {}

local function isJoint(thing: Instance): boolean
	-- Motor6D on classic rigs; AnimationConstraint on Roblox's upgraded avatar joints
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
		return nil -- this rig doesn't have it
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

---------------------------------------------------------------------------
-- Holding poses (while the weapon is equipped)
---------------------------------------------------------------------------

-- Spear held level at the hip in both hands, point forward
local function spearHold(pose: Pose)
	pose.RightShoulder = limb(22, -8)
	pose.RightElbow = bend(68)
	pose.LeftShoulder = limb(60, -42)
	pose.LeftElbow = bend(40)
	pose.Waist = torso(-12)
end

-- Rifle or shotgun: stock at the shoulder, other hand under the barrel
local function longGunHold(pose: Pose, kick: number)
	local k = kick
	pose.RightShoulder = limb(78 + 35 * k, -18)
	pose.RightElbow = bend(28 + 25 * k)
	pose.LeftShoulder = limb(86 + 28 * k, -48)
	pose.LeftElbow = bend(18 + 10 * k)
	pose.Waist = torso(18, 9 * k)
	pose.Neck = torso(-18, -5 * k)
	if k > 0 then
		pose.Root = CFrame.new(0, 0, 0.45 * k) -- shoved back by the stock
	end
end

---------------------------------------------------------------------------
-- Moves
---------------------------------------------------------------------------

type Move = { Style: string, Weapon: string, Start: number, Duration: number }
local moves: { [Model]: Move } = {}

-- 0 -> 1 quickly, then eases back to 0: the shape of a recoil kick
local function kickCurve(p: number): number
	if p < 0.12 then
		return ease(p / 0.12)
	end
	local t = (p - 0.12) / 0.88
	return (1 - t) * (1 - t)
end

local function poseThrust(pose: Pose, p: number)
	-- from the normal hold (arm forward) pull the hand back to the hip with the
	-- blade level, jab it straight out with the hips turning in, then recover
	local shoulder, yaw, elbow, waistYaw, waistPitch, lunge, leftArm
	if p < 0.3 then
		local t = ease(p / 0.3)
		shoulder, yaw, elbow = lerp(85, 22, t), lerp(0, -18, t), lerp(5, 68, t)
		waistYaw, waistPitch, lunge, leftArm = lerp(0, -22, t), 0, 0, lerp(10, 35, t)
	elseif p < 0.55 then
		local t = ease((p - 0.3) / 0.25)
		shoulder, yaw, elbow = lerp(22, 90, t), lerp(-18, 6, t), lerp(68, 0, t)
		waistYaw, waistPitch, lunge, leftArm = lerp(-22, 28, t), lerp(0, -12, t), lerp(0, 0.7, t), lerp(35, -25, t)
	else
		local t = smooth((p - 0.55) / 0.45)
		shoulder, yaw, elbow = lerp(90, 85, t), lerp(6, 0, t), lerp(0, 5, t)
		waistYaw, waistPitch, lunge, leftArm = lerp(28, 0, t), lerp(-12, 0, t), lerp(0.7, 0, t), lerp(-25, 0, t)
	end
	pose.RightShoulder = limb(shoulder, yaw)
	pose.RightElbow = bend(elbow)
	pose.RightWrist = bend(0)
	pose.LeftShoulder = limb(leftArm, 0)
	pose.Waist = torso(waistYaw, waistPitch)
	pose.Neck = torso(-waistYaw * 0.6)
	pose.Root = CFrame.new(0, -0.15 * lunge, -lunge)
end

local function poseSpearThrust(pose: Pose, p: number)
	-- spear stays level the whole time (shoulder + elbow = 90 for the back hand)
	local back, thrust
	if p < 0.32 then
		back, thrust = ease(p / 0.32), 0
	elseif p < 0.55 then
		back, thrust = 1, ease((p - 0.32) / 0.23)
	else
		back, thrust = 1 - smooth((p - 0.55) / 0.45), 1 - smooth((p - 0.55) / 0.45)
	end
	local rShoulder = lerp(lerp(22, 8, back), 88, thrust)
	local lShoulder = lerp(lerp(60, 45, back), 92, thrust)
	pose.RightShoulder = limb(rShoulder, lerp(lerp(-8, -14, back), 4, thrust))
	pose.RightElbow = bend(90 - rShoulder)
	pose.LeftShoulder = limb(lShoulder, lerp(-42, -25, thrust))
	pose.LeftElbow = bend(lerp(lerp(40, 55, back), 6, thrust))
	local waistYaw = lerp(lerp(-12, -32, back), 26, thrust)
	pose.Waist = torso(waistYaw, lerp(0, -16, thrust))
	pose.Neck = torso(-waistYaw * 0.6)
	local lunge = lerp(lerp(0, -0.4, back), 1.3, thrust)
	pose.Root = CFrame.new(0, -0.35 * math.max(thrust, 0), -lunge)
	-- step forward with the left foot
	pose.LeftHip = CFrame.Angles(rad(35 * thrust), 0, 0)
	pose.LeftKnee = bend(-25 * thrust)
	pose.RightHip = CFrame.Angles(rad(-20 * thrust), 0, 0)
end

local function poseChop(pose: Pose, p: number)
	-- raise the weapon up and back, then chop down and across the body
	if p < 0.35 then
		local t = ease(p / 0.35)
		pose.RightShoulder = limb(lerp(85, 175, t), lerp(0, -20, t))
		pose.RightElbow = bend(lerp(5, 55, t))
		pose.Waist = torso(lerp(0, -25, t), lerp(0, 6, t))
	elseif p < 0.65 then
		local t = ease((p - 0.35) / 0.3)
		pose.RightShoulder = limb(lerp(175, 20, t), lerp(-20, 35, t))
		pose.RightElbow = bend(lerp(55, 5, t))
		pose.Waist = torso(lerp(-25, 25, t), lerp(6, -14, t))
	else
		local t = smooth((p - 0.65) / 0.35)
		pose.RightShoulder = limb(lerp(20, 85, t), lerp(35, 0, t))
		pose.RightElbow = bend(5)
		pose.Waist = torso(lerp(25, 0, t), lerp(-14, 0, t))
	end
end

local function poseThrow(pose: Pose, p: number, weaponName: string)
	local release = CombatAnimation.THROW_RELEASE
	local spear = weaponName == "Spear"
	-- a spear is held back high and level (javelin); a tomahawk goes behind the head
	local backPitch = if spear then 165 else 200
	local backElbow = if spear then 35 else 95
	if p < release then
		local t = ease(p / release)
		pose.RightShoulder = limb(lerp(85, backPitch, t), lerp(0, -30, t))
		pose.RightElbow = bend(lerp(5, backElbow, t))
		pose.LeftShoulder = limb(lerp(0, 100, t), lerp(0, 12, t)) -- point at the target
		pose.Waist = torso(lerp(0, -45, t), lerp(0, 10, t))
		pose.Neck = torso(lerp(0, 35, t))
		pose.Root = CFrame.new(0, 0, lerp(0, 0.4, t))
	elseif p < release + 0.22 then
		local t = ease((p - release) / 0.22)
		pose.RightShoulder = limb(lerp(backPitch, 60, t), lerp(-30, 30, t))
		pose.RightElbow = bend(lerp(backElbow, 0, t))
		pose.LeftShoulder = limb(lerp(100, 15, t), 12)
		pose.Waist = torso(lerp(-45, 32, t), lerp(10, -20, t))
		pose.Neck = torso(lerp(35, -20, t))
		pose.Root = CFrame.new(0, -0.2 * t, lerp(0.4, -0.8, t))
	else
		local t = smooth((p - release - 0.22) / (1 - release - 0.22))
		pose.RightShoulder = limb(lerp(60, 85, t), lerp(30, 0, t))
		pose.RightElbow = bend(lerp(0, 5, t))
		pose.LeftShoulder = limb(lerp(15, 0, t), 0)
		pose.Waist = torso(lerp(32, 0, t), lerp(-20, 0, t))
		pose.Neck = torso(lerp(-20, 0, t))
		pose.Root = CFrame.new(0, -0.2 * (1 - t), lerp(-0.8, 0, t))
	end
end

local function poseShoot(pose: Pose, p: number, weaponName: string)
	local k = kickCurve(p)
	if HEAVY_GUNS[weaponName] then
		longGunHold(pose, k * (if weaponName == "Shotgun" then 1.3 else 1))
		return
	end
	if weaponName == "Bow" then
		-- release: drawing hand flies back, bow arm stays on target
		pose.LeftShoulder = limb(90, -10)
		pose.RightShoulder = limb(90 + 10 * k, 15 - 40 * k)
		pose.RightElbow = bend(90 * (1 - k))
		pose.Waist = torso(-35, 3 * k)
		return
	end
	-- pistol (and NPC guns): arm straight out, kicks up hard and settles
	pose.RightShoulder = limb(90 + 50 * k, -8)
	pose.RightElbow = bend(30 * k)
	pose.RightWrist = bend(25 * k)
	pose.Waist = torso(15, 8 * k)
	pose.Neck = torso(-15, -5 * k)
end

local function poseMove(pose: Pose, move: Move, now: number): boolean
	local p = (now - move.Start) / move.Duration
	if p >= 1 then
		return false
	end
	if move.Style == "Thrust" then
		poseThrust(pose, p)
	elseif move.Style == "SpearThrust" then
		poseSpearThrust(pose, p)
	elseif move.Style == "Chop" then
		poseChop(pose, p)
	elseif move.Style == "Throw" then
		poseThrow(pose, p, move.Weapon)
	elseif move.Style == "Shoot" then
		poseShoot(pose, p, move.Weapon)
	end
	return true
end

---------------------------------------------------------------------------

local function applyPose(character: Model, pose: Pose)
	local previous = posedLastFrame[character]
	local current: { [Instance]: boolean } = {}
	for name, cf in pose do
		local j = joint(character, name)
		if j then
			(j :: any).Transform = cf
			current[j] = true
		end
	end
	if previous then
		for j in previous do
			if not current[j] and j.Parent then
				(j :: any).Transform = CFrame.new() -- back to rest; the normal animations take over
			end
		end
	end
	posedLastFrame[character] = if next(current) then current else nil
end

local function heldWeapon(character: Model): string?
	local tool = character:FindFirstChildOfClass("Tool")
	local name = tool and tool:GetAttribute("Weapon")
	if typeof(name) == "string" and Config.Weapons[name] then
		return name
	end
	return nil
end

local function animate(character: Model, now: number)
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local camera = Workspace.CurrentCamera
	if not root or not humanoid or humanoid.Health <= 0 or not camera then
		applyPose(character, {})
		return
	end
	if (camera.CFrame.Position - root.Position).Magnitude > MAX_DISTANCE then
		return
	end
	local pose: Pose = {}
	local weaponName = heldWeapon(character)
	-- holding poses (only while not riding, so the riding pose stays intact)
	if weaponName and not character:GetAttribute("Mounted") then
		if weaponName == "Spear" then
			spearHold(pose)
		elseif HEAVY_GUNS[weaponName] then
			longGunHold(pose, 0)
		end
	end
	local move = moves[character]
	if move and not poseMove(pose, move, now) then
		moves[character] = nil
	end
	applyPose(character, pose)
end

---------------------------------------------------------------------------
-- Camera recoil (your own shots only)
---------------------------------------------------------------------------

local cameraKickStart = 0
local cameraKickSize = 0
local CAMERA_KICK_SECONDS = 0.35

local function cameraRecoil()
	local camera = Workspace.CurrentCamera
	if not camera or cameraKickSize == 0 then
		return
	end
	local p = (os.clock() - cameraKickStart) / CAMERA_KICK_SECONDS
	if p >= 1 then
		cameraKickSize = 0
		return
	end
	local k = kickCurve(p)
	-- the default camera rebuilds its CFrame every frame, so this offset
	-- doesn't pile up: it fades out on its own
	camera.CFrame *= CFrame.Angles(rad(cameraKickSize * k), rad(cameraKickSize * 0.15 * k * math.sin(cameraKickStart * 97)), 0)
end

---------------------------------------------------------------------------

-- Plays a weapon move on a character right now. Used straight away for your
-- own attacks so they feel instant; everyone else's arrive from the server.
function CombatAnimation.Play(character: Model, weaponName: string, style: string)
	moves[character] = {
		Style = style,
		Weapon = weaponName,
		Start = os.clock(),
		Duration = (DURATIONS[style] or 0.35) * (if style == "Shoot" and HEAVY_GUNS[weaponName] then 1.4 else 1),
	}
	if style == "Shoot" and character == player.Character then
		cameraKickStart = os.clock()
		cameraKickSize = CAMERA_KICK[weaponName] or 2
	end
	if style == "Shoot" and weaponName ~= "Bow" then
		CombatAnimation.MuzzleFlash(character)
	end
end

-- A brief flash and light at the front of the gun
function CombatAnimation.MuzzleFlash(character: Model)
	local tool = character:FindFirstChildOfClass("Tool")
	local handle = tool and tool:FindFirstChild("Handle") :: BasePart?
	local hand = character:FindFirstChild("RightHand") :: BasePart?
	local at: CFrame
	if handle then
		at = handle.CFrame * CFrame.new(0, 0, -handle.Size.Z / 2 - 0.3)
	elseif hand then
		at = hand.CFrame * CFrame.new(0, -0.6, 0) -- NPCs with no gun model
	else
		return
	end
	local flash = Instance.new("Part")
	flash.Name = "MuzzleFlash"
	flash.Shape = Enum.PartType.Ball
	flash.Size = Vector3.new(0.7, 0.7, 0.7)
	flash.Material = Enum.Material.Neon
	flash.Color = Color3.fromRGB(255, 200, 90)
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.CastShadow = false
	flash.CFrame = at
	local light = Instance.new("PointLight")
	light.Color = flash.Color
	light.Range = 10
	light.Brightness = 3
	light.Parent = flash
	flash.Parent = Workspace
	task.delay(0.06, function()
		flash:Destroy()
	end)
end

function CombatAnimation.Start()
	Remotes.Effect.OnClientEvent:Connect(function(kind, model, weaponName, style)
		if kind ~= "Swing" or typeof(model) ~= "Instance" or not model:IsA("Model") then
			return
		end
		if model == player.Character then
			return -- already played when you attacked
		end
		if typeof(weaponName) == "string" and typeof(style) == "string" then
			CombatAnimation.Play(model, weaponName, style)
		end
	end)

	local lastCacheFlush = os.clock()
	RunService.PreSimulation:Connect(function()
		local now = os.clock()
		for _, other in Players:GetPlayers() do
			local character = other.Character
			if character then
				animate(character, now)
			end
		end
		-- NPCs only get poses while they're in the middle of a move
		for model in moves do
			if not model.Parent then
				moves[model] = nil
			elseif not Players:GetPlayerFromCharacter(model) then
				animate(model, now)
			end
		end
		for model, joints in posedLastFrame do
			if not model.Parent then
				posedLastFrame[model] = nil
				jointCache[model] = nil
			elseif not moves[model] and not Players:GetPlayerFromCharacter(model) then
				-- an NPC's move just finished: put its joints back
				for j in joints do
					if j.Parent then
						(j :: any).Transform = CFrame.new()
					end
				end
				posedLastFrame[model] = nil
			end
		end
		-- forget joint lookups now and then (characters still loading, rigs swapped)
		if now - lastCacheFlush > 2 then
			lastCacheFlush = now
			table.clear(jointCache)
		end
	end)

	RunService:BindToRenderStep("RobWestCameraRecoil", Enum.RenderPriority.Camera.Value + 1, cameraRecoil)
end

return CombatAnimation
