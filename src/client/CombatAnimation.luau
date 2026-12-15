--[[
	CombatAnimation: weapon moves made in code (no animation uploads needed).

	  - Knife: a quick jab straight ahead (Thrust).
	  - Spear: held level in both hands, then a lunging two-handed thrust.
	  - Tomahawk / axe: overhead chop.
	  - Throw: wind up behind the head and hurl (the weapon itself is drawn
	    flying by Effects.luau).
	  - Guns: the arm kicks up, the shoulders rock back, and your own camera
	    jumps a little (recoil). Rifles and shotguns are held in both hands.
	  - Bow: stand side-on, draw the string to your chin and loose (the arrow
	    is drawn flying by Effects.luau).
	  - Aiming down the sights: weapon up at eye level, following the camera.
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
local WeaponSounds = require(ReplicatedStorage.Shared.WeaponSounds)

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

local HEAVY_GUNS = { Rifle = true, Shotgun = true, DoubleBarrel = true, Winchester = true, Sharps = true, RollingBlock = true }
-- Rifle and shotgun: recoil, then you work the bolt / pump before the next shot
local HEAVY_KICK_SECONDS = 0.45
-- (the snipers reload after every shot instead, so they have nothing to work here)
local CYCLE_SECONDS = { Rifle = 0.6, Shotgun = 0.5, DoubleBarrel = 0, Winchester = 0.55, Sharps = 0, RollingBlock = 0 }
local CAMERA_KICK = { SixShooter = 2, Rifle = 3.5, Shotgun = 7, DoubleBarrel = 8, Bow = 0.8, Winchester = 3, Sharps = 6, RollingBlock = 6, LeMat = 3.5, Dragoon = 4.5 } -- degrees
-- How hard each gun kicks the arms (shotgun is the heaviest)
local BODY_KICK = { SixShooter = 0.7, Rifle = 0.7, Shotgun = 1.3, DoubleBarrel = 1.4, Winchester = 0.75, Sharps = 1.1, RollingBlock = 1.1, LeMat = 0.9, Dragoon = 1.15 }

--[[
	Moving parts of the Blender guns (GunModels joints; Config.Weapons Action).
	Angles in degrees; slides in studs. Same moves as the Blender animations
	(assets/guns: the Winchester's Fire and LeverReload).
]]
local HAMMER_COCK = 34 -- hammer pulled back, ready to fire (its resting pose)
local LEVER_OPEN = 45 -- Winchester lever swung down
local WINCHESTER_BOLT = 0.224 -- the bolt slides back this far as the lever opens
local SHARPS_LEVER = 55 -- Sharps trigger-guard lever swung down
local SHARPS_DROP = 0.11 -- the Sharps breech block drops this far
local ROLLING_OPEN = 75 -- the rolling block rolls back this far
local CHAMBERS = { SixShooter = 6, Dragoon = 6, LeMat = 9 } -- a revolver turns one chamber per shot
-- gun joints live on the Tool, which comes and goes: always look them up again
local GUN_JOINTS = { HammerJoint = true, LeverJoint = true, BoltJoint = true, PumpJoint = true, CylinderJoint = true, BreechJoint = true, BreechBlockJoint = true }

local function action(weaponName: string): string?
	local weapon = Config.Weapons[weaponName]
	return weapon and weapon.Action
end
local BOW_SHOT_SECONDS = 0.5
CombatAnimation.BOW_RELEASE = 0.45 -- server waits 0.5 * 0.45 = 0.22 s (CombatService)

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

local localAiming = false -- you're aiming down the sights (set by AimController)
-- While aiming, AimController moves the camera behind the sights, so it tells
-- us where the player is really looking (the normal camera, before the move).
local aimLook: Vector3? = nil

-- How far up or down you're looking, in degrees above level
local function cameraPitch(): number
	local camera = Workspace.CurrentCamera
	local look = aimLook or (camera and camera.CFrame.LookVector)
	if not look then
		return 0
	end
	return math.clamp(math.deg(math.asin(math.clamp(look.Y, -0.95, 0.95))), -50, 50)
end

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
	if found == false and not GUN_JOINTS[name] then
		return nil -- this rig doesn't have it
	end
	if found and found:IsDescendantOf(character) then
		return found -- (tools come and go, so check it's still on this character)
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
local function longGunHold(pose: Pose, kick: number, aimPitch: number?)
	local k = kick
	local a = aimPitch or 0
	pose.RightShoulder = limb(78 + a + 35 * k, -18)
	pose.RightElbow = bend(28 + 25 * k)
	pose.LeftShoulder = limb(86 + a + 28 * k, -48)
	pose.LeftElbow = bend(18 + 10 * k)
	pose.Waist = torso(18, 9 * k)
	pose.Neck = torso(-18, -5 * k)
	if k > 0 then
		pose.Root = CFrame.new(0, 0, 0.45 * k) -- shoved back by the stock
	end
end

-- Bow held up side-on (the bow is in the right hand). draw: 0 = hand on the
-- string at the bow, 1 = string pulled back to the chin.
local function bowPose(pose: Pose, a: number, draw: number)
	pose.Waist = torso(40)
	pose.Neck = torso(-40)
	pose.RightShoulder = limb(90 + a, -40)
	pose.RightElbow = bend(0)
	pose.LeftShoulder = limb(90 + a, lerp(-58, -28, draw))
	pose.LeftElbow = bend(lerp(8, 125, draw))
end

-- Aiming down the sights: weapon up at eye level, pointed where you look
local function aimPose(pose: Pose, weaponName: string, a: number)
	if weaponName == "Bow" then
		bowPose(pose, a, 0.35)
	elseif HEAVY_GUNS[weaponName] then
		-- stock in the shoulder, barrel level with your eye (forearms level)
		pose.RightShoulder = limb(72 + a, -16)
		pose.RightElbow = bend(18)
		pose.LeftShoulder = limb(86 + a, -46)
		pose.LeftElbow = bend(4)
		pose.Waist = torso(16)
		pose.Neck = torso(-16, -8) -- cheek down to the stock
	else
		-- pistol in both hands
		pose.RightShoulder = limb(90 + a, -12)
		pose.RightElbow = bend(0)
		pose.LeftShoulder = limb(86 + a, -48)
		pose.LeftElbow = bend(30)
		pose.Waist = torso(10)
		pose.Neck = torso(-10)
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

-- 0 -> 1 -> 0 over a move, with quick ramps in and out (for reloads)
local function envelope(p: number, ramp: number): number
	if p < ramp then
		return smooth(p / ramp)
	elseif p > 1 - ramp then
		return smooth((1 - p) / ramp)
	end
	return 1
end

-- Rifle bolt: lift the handle, pull it back, push it forward, turn it down.
-- open: 0 = closed, 1 = fully back
local function boltTransform(lift: number, back: number): CFrame
	return CFrame.new(0, 0, 0.35 * back) * CFrame.Angles(0, 0, math.rad(70 * lift))
end

local function turn(degrees: number): CFrame
	return CFrame.Angles(rad(degrees), 0, 0)
end

-- Revolver: thumb the hammer back, which turns the cylinder one chamber.
-- c: 0 = hammer down (just fired), 1 = cocked again.
local function cockHammer(pose: Pose, weaponName: string, c: number)
	pose.HammerJoint = turn(HAMMER_COCK * c)
	pose.CylinderJoint = CFrame.Angles(0, 0, rad(360 / (CHAMBERS[weaponName] or 6) * c))
end

-- Winchester lever: down and back up (open 0 -> 1 -> 0)
local function leverOpen(pose: Pose, open: number)
	pose.LeverJoint = turn(LEVER_OPEN * open)
	pose.BoltJoint = CFrame.new(0, 0, WINCHESTER_BOLT * open)
	pose.HammerJoint = turn(HAMMER_COCK + 6 * open) -- the bolt pushes the hammer back
end

-- c: 0 -> 1 through working the action between shots
local function poseCycle(pose: Pose, weaponName: string, c: number, a: number)
	if weaponName == "Winchester" then
		-- swing the lever down and back up with the shooting hand
		local open = if c < 0.4 then ease(c / 0.4) elseif c < 0.5 then 1 else 1 - ease((c - 0.5) / 0.5)
		leverOpen(pose, open)
		pose.RightShoulder = limb(78 + a - 8 * open, -18)
		pose.RightElbow = bend(28 + 22 * open)
	elseif weaponName == "Rifle" then
		local lift = if c < 0.2 then ease(c / 0.2) elseif c < 0.8 then 1 else 1 - ease((c - 0.8) / 0.2)
		local back = if c < 0.2 then 0 elseif c < 0.5 then ease((c - 0.2) / 0.3) elseif c < 0.8 then 1 - ease((c - 0.5) / 0.3) else 0
		pose.BoltJoint = boltTransform(lift, back)
		-- left hand comes off the stock to the bolt and works it
		local reach = math.sin(math.pi * math.clamp(c, 0, 1))
		pose.LeftShoulder = limb(78 + a - 8 * reach, -48 - 30 * reach)
		pose.LeftElbow = bend(18 + 85 * reach + 15 * back)
	elseif weaponName == "Shotgun" then
		-- rack the pump back and forward
		local slide = if c < 0.5 then ease(c / 0.5) else 1 - ease((c - 0.5) / 0.5)
		pose.PumpJoint = CFrame.new(0, 0, 0.4 * slide)
		pose.LeftShoulder = limb(86 + a - 12 * slide, -48)
		pose.LeftElbow = bend(18 + 30 * slide)
	end
end

local function poseReload(pose: Pose, weaponName: string, p: number, a: number)
	local w = envelope(p, 0.12)
	-- loading rounds one at a time
	local magazine = Config.Weapons[weaponName] and Config.Weapons[weaponName].MagazineSize
	local rounds = magazine or 5
	local q = math.clamp((p - 0.15) / 0.65, 0, 1)
	local push = if q > 0 and q < 1 then 0.5 - 0.5 * math.cos(q * rounds * math.pi * 2) else 0
	pose.Neck = torso(0, -18 * w) -- look down at the gun
	local act = action(weaponName)
	if act == "Hammer" then
		-- the cylinder turns a chamber for each round pushed in
		local chambers = CHAMBERS[weaponName] or 6
		local loaded = math.floor(q * rounds)
		pose.CylinderJoint = CFrame.Angles(0, 0, rad(360 / chambers * loaded))
	end
	if act == "Hammer" or weaponName == "SixShooter" then
		-- gun up by the chest, muzzle up, other hand feeding the cylinder
		pose.RightShoulder = limb(lerp(90, 50, w), lerp(-8, 15, w))
		pose.RightElbow = bend(lerp(0, 80, w))
		pose.LeftShoulder = limb(lerp(0, 50, w), lerp(0, -50, w))
		pose.LeftElbow = bend(lerp(0, 95, w) + 12 * push * w)
		pose.Waist = torso(10 * w, -6 * w)
		return
	end
	-- long guns: lowered and tilted in, other hand pushing rounds/shells in
	pose.RightShoulder = limb(lerp(78, 48, w), -18)
	pose.RightElbow = bend(lerp(28, 60, w))
	pose.Waist = torso(lerp(18, 25, w), -6 * w)
	if weaponName == "Rifle" then
		pose.LeftShoulder = limb(lerp(86, 62, w), lerp(-48, -72, w))
		pose.LeftElbow = bend(lerp(18, 100, w) + 14 * push * w)
		-- bolt open while loading
		local open = if p < 0.12 then ease(p / 0.12) elseif p > 0.86 then 1 - ease((p - 0.86) / 0.1) else 1
		pose.BoltJoint = boltTransform(math.min(open * 2, 1), math.max(open * 2 - 1, 0))
	elseif weaponName == "Winchester" then
		-- rounds pushed in through the loading gate on the right, then a lever stroke
		pose.LeftShoulder = limb(lerp(86, 58, w), lerp(-48, -40, w))
		pose.LeftElbow = bend(lerp(18, 95, w) + 14 * push * w)
		pose.HammerJoint = turn(HAMMER_COCK)
		if p > 0.82 then
			local c = (p - 0.82) / 0.18
			leverOpen(pose, if c < 0.45 then ease(c / 0.45) else 1 - ease((c - 0.45) / 0.55))
		end
	elseif act == "FallingBlock" then
		-- Sharps: lever down (the breech block drops), one round in, lever up, thumb the hammer back
		local open = if p < 0.18 then ease(p / 0.18) elseif p < 0.62 then 1 elseif p < 0.78 then 1 - ease((p - 0.62) / 0.16) else 0
		pose.LeverJoint = turn(SHARPS_LEVER * open)
		pose.BreechBlockJoint = CFrame.new(0, -SHARPS_DROP * open, 0)
		pose.HammerJoint = turn(if p < 0.8 then 0 else HAMMER_COCK * ease((p - 0.8) / 0.15))
		local load = if p > 0.25 and p < 0.6 then math.sin(math.pi * (p - 0.25) / 0.35) else 0
		pose.LeftShoulder = limb(lerp(86, 60, w), lerp(-48, -62, w))
		pose.LeftElbow = bend(lerp(18, 85, w) + 22 * load)
		pose.RightElbow = bend(lerp(28, 60, w) + 10 * open)
	elseif act == "RollingBlock" then
		-- Remington: thumb the hammer back, roll the block open, one round in, roll it shut
		local cock = if p < 0.15 then ease(p / 0.15) else 1
		local open = if p < 0.15 then 0 elseif p < 0.3 then ease((p - 0.15) / 0.15) elseif p < 0.7 then 1 elseif p < 0.82 then 1 - ease((p - 0.7) / 0.12) else 0
		pose.HammerJoint = turn(HAMMER_COCK * cock)
		pose.BreechJoint = turn(ROLLING_OPEN * open)
		local load = if p > 0.33 and p < 0.66 then math.sin(math.pi * (p - 0.33) / 0.33) else 0
		pose.LeftShoulder = limb(lerp(86, 60, w), lerp(-48, -62, w))
		pose.LeftElbow = bend(lerp(18, 85, w) + 22 * load)
	else
		pose.LeftShoulder = limb(lerp(86, 52, w), lerp(-48, -58, w))
		pose.LeftElbow = bend(lerp(18, 82, w) + 14 * push * w)
		-- finish with a pump
		if p > 0.82 then
			local c = (p - 0.82) / 0.18
			local slide = if c < 0.5 then ease(c / 0.5) else 1 - ease((c - 0.5) / 0.5)
			pose.PumpJoint = CFrame.new(0, 0, 0.4 * slide)
		end
	end
end

local function poseShoot(pose: Pose, p: number, weaponName: string, a: number, aiming: boolean, elapsed: number)
	if weaponName == "Bow" then
		-- draw the string back, loose, then settle
		local release = CombatAnimation.BOW_RELEASE
		local start = if aiming then 0.35 else 0
		if p < release then
			bowPose(pose, a, lerp(start, 1, ease(p / release)))
		elseif p < release + 0.15 then
			-- string hand flies back past the ear
			local t = ease((p - release) / 0.15)
			bowPose(pose, a + 3 * (1 - t), 1)
			pose.LeftShoulder = limb(90 + a + 8 * t, -28 + 18 * t)
			pose.LeftElbow = bend(125 + 20 * t)
		else
			local t = smooth((p - release - 0.15) / (1 - release - 0.15))
			bowPose(pose, a, lerp(1, start, t))
		end
		return
	end
	if HEAVY_GUNS[weaponName] and action(weaponName) then
		pose.HammerJoint = turn(0) -- the hammer falls; the lever or the reload cocks it again
	end
	if HEAVY_GUNS[weaponName] then
		local k = if elapsed < HEAVY_KICK_SECONDS
			then kickCurve(elapsed / HEAVY_KICK_SECONDS) * (BODY_KICK[weaponName] or 0.8)
			else 0
		if aiming then
			aimPose(pose, weaponName, a + 14 * k) -- the view follows the sights, so keep it modest
			pose.Waist = torso(16, 8 * k)
			pose.Root = CFrame.new(0, 0, 0.35 * k)
		else
			longGunHold(pose, k, a)
		end
		if elapsed >= HEAVY_KICK_SECONDS then
			poseCycle(pose, weaponName, (elapsed - HEAVY_KICK_SECONDS) / (CYCLE_SECONDS[weaponName] or 0.5), a)
		end
		return
	end
	-- (a hammer revolver's move also covers cocking it, so its kick is timed on its own)
	local kickP = if action(weaponName) == "Hammer" then math.min(elapsed / DURATIONS.Shoot, 1) else p
	local k = kickCurve(kickP) * (BODY_KICK[weaponName] or 0.8)
	-- pistol (and NPC guns): arm straight out, kicks up and settles
	if aiming then
		-- the view follows the sights, so the kick is smaller and the wrist stays straight
		pose.RightShoulder = limb(90 + a + 16 * k, -12)
		pose.RightElbow = bend(8 * k)
		pose.LeftShoulder = limb(86 + a + 14 * k, -48)
		pose.LeftElbow = bend(30 + 6 * k)
	else
		pose.RightShoulder = limb(90 + a + 50 * k, -8)
		pose.RightElbow = bend(30 * k)
		pose.RightWrist = bend(25 * k)
	end
	pose.Waist = torso(if aiming then 10 else 15, 8 * k)
	pose.Neck = torso(if aiming then -10 else -15, -5 * k)
	if action(weaponName) == "Hammer" then
		-- the hammer falls, then the thumb hauls it back (that's the wait between shots)
		local c = if p < 0.3 then 0 elseif p < 0.85 then smooth((p - 0.3) / 0.55) else 1
		cockHammer(pose, weaponName, c)
		if not aiming then
			pose.RightWrist = bend(25 * k - 8 * math.sin(math.pi * math.clamp((p - 0.3) / 0.55, 0, 1)))
		end
	end
end

local function poseMove(pose: Pose, move: Move, now: number, a: number, aiming: boolean): boolean
	local elapsed = now - move.Start
	local p = elapsed / move.Duration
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
		poseShoot(pose, p, move.Weapon, a, aiming, elapsed)
	elseif move.Style == "Reload" then
		poseReload(pose, move.Weapon, p, a)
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
	local isMe = character == player.Character
	local weapon = weaponName and Config.Weapons[weaponName]
	local aiming = weapon ~= nil
		and weapon.Kind == "Ranged"
		and (if isMe then localAiming else character:GetAttribute("Aiming") == true)
	local a = if aiming and isMe then cameraPitch() else 0
	-- holding poses (only while not riding, so the riding pose stays intact)
	if weaponName and not character:GetAttribute("Mounted") then
		if weaponName == "Spear" then
			spearHold(pose)
		elseif HEAVY_GUNS[weaponName] then
			longGunHold(pose, 0)
		end
	end
	if aiming then
		aimPose(pose, weaponName :: string, a)
	end
	if weaponName and action(weaponName) then
		pose.HammerJoint = turn(HAMMER_COCK) -- ready to fire
	end
	local move = moves[character]
	if move and not poseMove(pose, move, now, a, aiming) then
		moves[character] = nil
	end
	if aiming and isMe then
		if character:GetAttribute("Mounted") then
			-- on a horse, twist at the waist to aim where you look, whichever
			-- way the horse is facing
			local look = aimLook or camera.CFrame.LookVector
			local l = root.CFrame:VectorToObjectSpace(Vector3.new(look.X, 0, look.Z))
			if l.Magnitude > 0.1 then
				local yaw = math.clamp(math.atan2(-l.X, -l.Z), math.rad(-160), math.rad(160))
				pose.Waist = CFrame.Angles(0, yaw, 0) * (pose.Waist or CFrame.new())
			end
		elseif not pose.Root then
			-- hold the upper body steady (no running bob) so the sights don't shake
			pose.Root = CFrame.new()
		end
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
-- Plays a sound at a character (everyone hears it from where they stand).
-- Skipped if a newer move has replaced this one by the time it's due.
local function playSound(character: Model, spec: WeaponSounds.SoundSpec?, delaySeconds: number, move: Move?)
	if not spec then
		return
	end
	task.delay(delaySeconds, function()
		if move and moves[character] ~= move then
			return
		end
		local root = character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
		if not root then
			return
		end
		local sound = Instance.new("Sound")
		sound.SoundId = spec.Id
		sound.Volume = spec.Volume
		sound.PlaybackSpeed = spec.Speed or 1
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = 12
		sound.RollOffMaxDistance = spec.Range or 200
		sound.Parent = root
		sound.Ended:Connect(function()
			sound:Destroy()
		end)
		sound:Play()
		WeaponSounds.Trim(sound, spec)
	end)
end

local function moveDuration(weaponName: string, style: string): number
	if style == "Shoot" and weaponName == "Bow" then
		return BOW_SHOT_SECONDS
	elseif style == "Shoot" and HEAVY_GUNS[weaponName] then
		return HEAVY_KICK_SECONDS + (CYCLE_SECONDS[weaponName] or 0.5)
	elseif style == "Shoot" and action(weaponName) == "Hammer" then
		-- the whole wait between shots: kick, then cock the hammer
		return math.max(Config.Weapons[weaponName].Cooldown * 0.95, 0.35)
	elseif style == "Reload" then
		local weapon = Config.Weapons[weaponName]
		return weapon and weapon.ReloadSeconds or 2
	end
	return DURATIONS[style] or 0.35
end

-- Plays a weapon move on a character right now. Used straight away for your
-- own attacks so they feel instant; everyone else's arrive from the server.
function CombatAnimation.Play(character: Model, weaponName: string, style: string)
	local move: Move = {
		Style = style,
		Weapon = weaponName,
		Start = os.clock(),
		Duration = moveDuration(weaponName, style),
	}
	moves[character] = move
	if style == "Shoot" and character == player.Character then
		cameraKickStart = os.clock()
		cameraKickSize = CAMERA_KICK[weaponName] or 2
	end
	if style == "Shoot" and weaponName ~= "Bow" then
		CombatAnimation.MuzzleFlash(character)
	end

	-- sounds
	if style == "Shoot" then
		local release = if weaponName == "Bow" then BOW_SHOT_SECONDS * CombatAnimation.BOW_RELEASE else 0
		playSound(character, WeaponSounds.Fire[weaponName], release, nil)
		if weaponName == "Rifle" then
			playSound(character, WeaponSounds.Bolt, HEAVY_KICK_SECONDS + 0.05, move)
		elseif weaponName == "Shotgun" then
			playSound(character, WeaponSounds.Pump, HEAVY_KICK_SECONDS, move)
		elseif weaponName == "Winchester" then
			playSound(character, WeaponSounds.Lever, HEAVY_KICK_SECONDS, move)
		elseif action(weaponName) == "Hammer" then
			playSound(character, WeaponSounds.Hammer, move.Duration * 0.75, move)
		end
	elseif style == "Throw" then
		playSound(character, WeaponSounds.Throw[weaponName], move.Duration * CombatAnimation.THROW_RELEASE, nil)
	elseif style == "Reload" then
		local d = move.Duration
		local act = action(weaponName)
		if act == "Hammer" then
			playSound(character, WeaponSounds.Reload[weaponName] or WeaponSounds.Reload.SixShooter, d * 0.15, move)
		elseif act == "FallingBlock" or act == "RollingBlock" then
			playSound(character, WeaponSounds.Lever, d * 0.05, move)
			playSound(character, WeaponSounds.Reload[weaponName], d * 0.45, move)
			playSound(character, WeaponSounds.Lever, d * 0.72, move)
			playSound(character, WeaponSounds.Hammer, if act == "FallingBlock" then d * 0.88 else d * 0.08, move)
		else
			if weaponName == "Rifle" then
				playSound(character, WeaponSounds.Bolt, d * 0.03, move)
			end
			local rounds = Config.Weapons[weaponName].MagazineSize or 5
			for i = 1, rounds do
				-- one click per round, in time with the hand pushing it in
				playSound(character, WeaponSounds.Reload[weaponName], d * (0.15 + 0.65 * (i - 0.5) / rounds), move)
			end
			if weaponName == "Rifle" then
				playSound(character, WeaponSounds.Bolt, d * 0.86, move)
			elseif weaponName == "Shotgun" then
				playSound(character, WeaponSounds.Pump, d * 0.82, move)
			elseif weaponName == "Winchester" then
				playSound(character, WeaponSounds.Lever, d * 0.84, move)
			end
		end
	else
		-- melee: the whoosh as the strike comes through
		playSound(character, WeaponSounds.Swing[weaponName], move.Duration * 0.3, nil)
	end
end

function CombatAnimation.SetLocalAiming(aiming: boolean)
	localAiming = aiming
	if not aiming then
		aimLook = nil
	end
end

function CombatAnimation.SetAimLook(look: Vector3?)
	aimLook = look
end

-- A brief flash and light at the front of the gun
function CombatAnimation.MuzzleFlash(character: Model)
	local tool = character:FindFirstChildOfClass("Tool")
	local barrel = tool and (tool:FindFirstChild("Barrel") or tool:FindFirstChild("BarrelL")) :: BasePart?
	local handle = tool and tool:FindFirstChild("Handle") :: BasePart?
	local hand = character:FindFirstChild("RightHand") :: BasePart?
	local at: CFrame
	if barrel then
		-- barrels are cylinders lying along the gun: their X axis points out the muzzle
		at = CFrame.new(barrel.Position + barrel.CFrame.RightVector * (barrel.Size.X / 2 + 0.25))
	elseif handle then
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
