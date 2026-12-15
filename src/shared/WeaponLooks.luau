--[[
	WeaponLooks: what each weapon looks like, how it's held, and which arm move
	it uses. Shared so the server (the Tools you hold) and every player's screen
	(weapons flying through the air) build them the same way.

	A weapon's "front" is its -Z end. With the default grip, -Z points out past
	your fingertips, so blades and barrels point the way your forearm points.
]]

local Config = require(script.Parent.Config)
local Assets = require(script.Parent.Assets)
local GunModels = require(script.Parent.GunModels)

local WeaponLooks = {}

export type Look = {
	Size: Vector3,
	Color: Color3,
	Material: Enum.Material,
	-- Moves the handle along its length in your hand. Positive pushes more of
	-- the weapon out in front of your hand (a spear held near its back end).
	GripForward: number?,
	-- Or: exactly where your hand holds it, relative to the handle's centre
	-- (guns: on the grip / wrist of the stock)
	GripAt: Vector3?,
}

WeaponLooks.Looks = {
	-- Bowie knife: the handle is the wooden grip in your hand; the brass guard,
	-- steel blade, bright edge, clipped tip and pommel are extras below.
	Knife = { Size = Vector3.new(0.2, 0.3, 0.72), Color = Color3.fromRGB(92, 58, 36), Material = Enum.Material.Wood, GripForward = 0.05 },
	Bow = { Size = Vector3.new(0.25, 4.2, 0.35), Color = Color3.fromRGB(120, 80, 45), Material = Enum.Material.Wood },
	-- Default gun skins: dull gray metal, black pistol grip, dull wood-grain stocks.
	-- The handle is the gun's frame; barrels, grips and sights are extras below.
	Tomahawk = { Size = Vector3.new(0.3, 0.3, 2.2), Color = Color3.fromRGB(110, 80, 55), Material = Enum.Material.Wood, GripForward = 0.6 },
	Spear = { Size = Vector3.new(0.3, 0.3, 7), Color = Color3.fromRGB(130, 95, 60), Material = Enum.Material.Wood, GripForward = 1.8 },
	-- wooden haft; the steel head and edge are extras (blade faces down when held)
	Axe = { Size = Vector3.new(0.24, 0.26, 3), Color = Color3.fromRGB(128, 92, 58), Material = Enum.Material.Wood, GripForward = 0.8 },
	Shotgun = { Size = Vector3.new(0.32, 0.36, 1.6), Color = Color3.fromRGB(96, 66, 42), Material = Enum.Material.Wood, GripAt = Vector3.new(0, -0.05, 0.55) },
	DoubleBarrel = { Size = Vector3.new(0.34, 0.36, 1.4), Color = Color3.fromRGB(96, 66, 42), Material = Enum.Material.Wood, GripAt = Vector3.new(0, -0.05, 0.5) },
	Rifle = { Size = Vector3.new(0.24, 0.34, 3), Color = Color3.fromRGB(122, 88, 56), Material = Enum.Material.Wood, GripAt = Vector3.new(0, -0.05, 0.75) },
	-- not a weapon you hold: the arrow the bow shoots
	Arrow = { Size = Vector3.new(0.1, 0.1, 2.6), Color = Color3.fromRGB(150, 115, 75), Material = Enum.Material.Wood },
} :: { [string]: Look }

-- Small extra pieces (an axe head, a spear tip), relative to the handle's centre.
local METAL = Color3.fromRGB(175, 175, 180)
local GUNMETAL = Color3.fromRGB(105, 105, 110) -- dull gray
local DARK_GUNMETAL = Color3.fromRGB(78, 78, 82)
local BLACK_GRIP = Color3.fromRGB(28, 28, 30)
local RIFLE_WOOD = Color3.fromRGB(122, 88, 56)
local SHOTGUN_WOOD = Color3.fromRGB(96, 66, 42)
local SIGHT = Color3.fromRGB(40, 40, 42)
local BRASS = Color3.fromRGB(200, 170, 90)
local M = Enum.Material
-- a cylinder lying along the gun (Roblox cylinders run along X)
local ALONG = CFrame.Angles(0, math.rad(90), 0)

type Extra = {
	Name: string,
	Size: Vector3,
	Offset: CFrame,
	Color: Color3,
	Material: Enum.Material,
	Shape: Enum.PartType?,
	-- Moving parts (rifle bolt, shotgun pump): joined with a Motor6D named
	-- <Name>Joint at Offset, so CombatAnimation can move them. PartFromJoint
	-- is where the part's centre sits relative to that joint.
	Joint: boolean?,
	PartFromJoint: CFrame?,
	-- Welded to another extra instead of the handle (moves with it)
	AttachTo: string?,
	-- Never shown (joint pivots and mount points of the Blender guns)
	Hidden: boolean?,
}

--[[
	Guns are laid out with -Z as the muzzle end and +Y as the top (where the
	sights are). Every gun has iron sights: a FrontSight post near the muzzle and
	a RearSightL / RearSightR notch further back. AimController lines the camera
	up behind them when you aim down the sights.
]]
local EXTRAS: { [string]: { Extra } } = {
	-- SixShooter (the Single Action) and the other Blender guns are built from GunModels below
	-- Bolt-action rifle: long slim barrel, full-length wood stock, bolt handle on the right
	Rifle = {
		{ Name = "Stock", Size = Vector3.new(0.28, 0.62, 1.1), Offset = CFrame.new(0, -0.12, 1.95), Color = RIFLE_WOOD, Material = M.Wood },
		{ Name = "Receiver", Size = Vector3.new(0.25, 0.3, 0.9), Offset = CFrame.new(0, 0.14, 0.2), Color = GUNMETAL, Material = M.Metal },
		{ Name = "Barrel", Size = Vector3.new(2.7, 0.13, 0.13), Offset = CFrame.new(0, 0.2, -1.6) * ALONG, Color = GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "TriggerGuard", Size = Vector3.new(0.05, 0.16, 0.34), Offset = CFrame.new(0, -0.24, 0.55), Color = DARK_GUNMETAL, Material = M.Metal },
		{ Name = "Bolt", Size = Vector3.new(0.34, 0.08, 0.08), Offset = CFrame.new(0, 0.2, 0.45), PartFromJoint = CFrame.new(0.2, 0, 0), Joint = true, Color = DARK_GUNMETAL, Material = M.Metal },
		{ Name = "BoltKnob", Size = Vector3.new(0.14, 0.14, 0.14), Offset = CFrame.new(0.38, 0.2, 0.45), AttachTo = "Bolt", Color = DARK_GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Ball },
		-- iron sights: a front post and a notched rear sight (kept visible over the store model)
		{ Name = "FrontSight", Size = Vector3.new(0.05, 0.14, 0.06), Offset = CFrame.new(0, 0.32, -2.85), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightL", Size = Vector3.new(0.05, 0.11, 0.06), Offset = CFrame.new(-0.055, 0.305, -0.5), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightR", Size = Vector3.new(0.05, 0.11, 0.06), Offset = CFrame.new(0.055, 0.305, -0.5), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightBase", Size = Vector3.new(0.22, 0.05, 0.06), Offset = CFrame.new(0, 0.275, -0.5), Color = SIGHT, Material = M.Metal },
	},
	-- Pump-action shotgun: one fat barrel, magazine tube, sliding wooden pump, brass bead
	Shotgun = {
		{ Name = "Stock", Size = Vector3.new(0.32, 0.66, 1), Offset = CFrame.new(0, -0.14, 1.25), Color = SHOTGUN_WOOD, Material = M.Wood },
		{ Name = "Receiver", Size = Vector3.new(0.34, 0.38, 0.9), Offset = CFrame.new(0, 0.12, 0.15), Color = GUNMETAL, Material = M.Metal },
		{ Name = "Barrel", Size = Vector3.new(2.3, 0.2, 0.2), Offset = CFrame.new(0, 0.24, -1.3) * ALONG, Color = GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "Tube", Size = Vector3.new(1.7, 0.14, 0.14), Offset = CFrame.new(0, 0.05, -1.1) * ALONG, Color = DARK_GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "Pump", Size = Vector3.new(0.27, 0.24, 0.8), Offset = CFrame.new(0, 0.04, -1.05), Joint = true, Color = SHOTGUN_WOOD, Material = M.Wood },
		{ Name = "TriggerGuard", Size = Vector3.new(0.05, 0.16, 0.34), Offset = CFrame.new(0, -0.24, 0.4), Color = DARK_GUNMETAL, Material = M.Metal },
		{ Name = "FrontSight", Size = Vector3.new(0.09, 0.09, 0.09), Offset = CFrame.new(0, 0.385, -2.38), Color = BRASS, Material = M.Metal, Shape = Enum.PartType.Ball },
		{ Name = "RearSightL", Size = Vector3.new(0.04, 0.06, 0.05), Offset = CFrame.new(-0.045, 0.34, -0.25), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightR", Size = Vector3.new(0.04, 0.06, 0.05), Offset = CFrame.new(0.045, 0.34, -0.25), Color = SIGHT, Material = M.Metal },
	},
	-- Break-action double-barrel: two barrels side by side, wooden fore-end, no pump
	DoubleBarrel = {
		{ Name = "Stock", Size = Vector3.new(0.32, 0.66, 1), Offset = CFrame.new(0, -0.14, 1.15), Color = SHOTGUN_WOOD, Material = M.Wood },
		{ Name = "Receiver", Size = Vector3.new(0.36, 0.36, 0.7), Offset = CFrame.new(0, 0.1, 0.1), Color = GUNMETAL, Material = M.Metal },
		{ Name = "BarrelL", Size = Vector3.new(2.2, 0.17, 0.17), Offset = CFrame.new(-0.085, 0.2, -1.3) * ALONG, Color = GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "BarrelR", Size = Vector3.new(2.2, 0.17, 0.17), Offset = CFrame.new(0.085, 0.2, -1.3) * ALONG, Color = GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "ForeEnd", Size = Vector3.new(0.3, 0.2, 0.8), Offset = CFrame.new(0, 0.04, -0.8), Color = SHOTGUN_WOOD, Material = M.Wood },
		{ Name = "TriggerGuard", Size = Vector3.new(0.05, 0.16, 0.34), Offset = CFrame.new(0, -0.24, 0.35), Color = DARK_GUNMETAL, Material = M.Metal },
		{ Name = "FrontSight", Size = Vector3.new(0.08, 0.08, 0.08), Offset = CFrame.new(0, 0.33, -2.33), Color = BRASS, Material = M.Metal, Shape = Enum.PartType.Ball },
		{ Name = "RearSightL", Size = Vector3.new(0.04, 0.06, 0.05), Offset = CFrame.new(-0.045, 0.32, -0.2), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightR", Size = Vector3.new(0.04, 0.06, 0.05), Offset = CFrame.new(0.045, 0.32, -0.2), Color = SIGHT, Material = M.Metal },
	},
	-- Blades face down (-Y) when you hold the weapon, so you chop with the edge
	Axe = {
		{ Name = "Wrap", Size = Vector3.new(0.28, 0.3, 0.55), Offset = CFrame.new(0, 0, 0.95), Color = Color3.fromRGB(70, 45, 30), Material = M.Fabric },
		{ Name = "Head", Size = Vector3.new(0.18, 0.75, 0.62), Offset = CFrame.new(0, -0.3, -1.2), Color = Color3.fromRGB(95, 95, 100), Material = M.Metal },
		{ Name = "Edge", Size = Vector3.new(0.08, 0.12, 0.8), Offset = CFrame.new(0, -0.72, -1.2), Color = Color3.fromRGB(200, 200, 205), Material = M.Metal },
		{ Name = "Poll", Size = Vector3.new(0.24, 0.26, 0.5), Offset = CFrame.new(0, 0.14, -1.2), Color = Color3.fromRGB(80, 80, 85), Material = M.Metal },
	},
	-- Blade edge faces down (-Y) when held; the tip is at -Z.
	Knife = {
		{ Name = "Pommel", Size = Vector3.new(0.26, 0.26, 0.26), Offset = CFrame.new(0, 0, 0.42), Color = BRASS, Material = M.Metal, Shape = Enum.PartType.Ball },
		{ Name = "RivetFront", Size = Vector3.new(0.22, 0.07, 0.07), Offset = CFrame.new(0, 0, -0.18), Color = BRASS, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "RivetBack", Size = Vector3.new(0.22, 0.07, 0.07), Offset = CFrame.new(0, 0, 0.18), Color = BRASS, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "Wrap", Size = Vector3.new(0.22, 0.32, 0.12), Offset = CFrame.new(0, 0, 0.3), Color = Color3.fromRGB(55, 35, 22), Material = M.Leather },
		{ Name = "Guard", Size = Vector3.new(0.24, 0.56, 0.09), Offset = CFrame.new(0, -0.02, -0.4), Color = BRASS, Material = M.Metal },
		{ Name = "Blade", Size = Vector3.new(0.06, 0.3, 1.05), Offset = CFrame.new(0, 0.01, -0.97), Color = Color3.fromRGB(165, 168, 175), Material = M.Metal },
		{ Name = "Edge", Size = Vector3.new(0.04, 0.07, 1.05), Offset = CFrame.new(0, -0.165, -0.97), Color = Color3.fromRGB(228, 230, 235), Material = M.Metal },
		{ Name = "Fuller", Size = Vector3.new(0.07, 0.05, 0.75), Offset = CFrame.new(0, 0.07, -0.92), Color = Color3.fromRGB(110, 112, 118), Material = M.Metal },
		-- wedge: flat along the edge, the spine slopes down to the point
		{ Name = "Tip", Size = Vector3.new(0.06, 0.37, 0.4), Offset = CFrame.new(0, -0.015, -1.695), Color = Color3.fromRGB(165, 168, 175), Material = M.Metal, Shape = Enum.PartType.Wedge },
	},
	Tomahawk = {
		{ Name = "Head", Size = Vector3.new(0.18, 0.9, 0.55), Offset = CFrame.new(0, -0.3, -0.85), Color = METAL, Material = Enum.Material.Metal },
	},
	Arrow = {
		{ Name = "Tip", Size = Vector3.new(0.22, 0.22, 0.35), Offset = CFrame.new(0, 0, -1.4) * CFrame.Angles(0, 0, math.rad(45)), Color = METAL, Material = Enum.Material.Metal },
		{ Name = "Fletching", Size = Vector3.new(0.04, 0.3, 0.5), Offset = CFrame.new(0, 0, 1.1), Color = Color3.fromRGB(235, 230, 215), Material = Enum.Material.Fabric },
	},
	Spear = {
		{ Name = "Tip", Size = Vector3.new(0.35, 0.35, 1), Offset = CFrame.new(0, 0, -3.9) * CFrame.Angles(0, 0, math.rad(45)), Color = METAL, Material = Enum.Material.Metal },
	},
}

--[[
	The Blender guns (Config.Weapons[...].Model, measurements in GunModels).
	Their frame is built from the model's own numbers: the handle sits where
	the hand holds the gun, the sights are exactly where the model's sights
	are, and each moving part (hammer, lever, bolt, cylinder, breech) gets an
	invisible joint at its pivot that the store model's matching part is welded
	to, so CombatAnimation can work it. Until the store model is in the place,
	the frame shows as a simple block gun.
]]
local function gunModel(weaponName: string): GunModels.Gun?
	local weapon = Config.Weapons[weaponName]
	return weapon and weapon.Model and GunModels[weapon.Model] or nil
end
WeaponLooks.GunModel = gunModel

local function blenderFrame(gun: GunModels.Gun): (Look, { Extra })
	local box = gun.Box
	local long = box.Size.Z > 3
	local back = box.Centre.Z + box.Size.Z / 2 -- butt end
	local muzzle = gun.Muzzle
	-- the barrel runs back from the muzzle to the front of the action
	local barrelBack = 0
	for _, j in gun.Joints do
		if j.Kind ~= "Spin" or not long then
			barrelBack = math.min(barrelBack, j.Pivot.Z)
		end
	end
	if gun.Joints.Cylinder then
		barrelBack = gun.Joints.Cylinder.Pivot.Z - 0.12
	end
	local r = math.max(gun.BoreRadius, 0.04)
	local extras: { Extra } = {
		{ Name = "Barrel", Size = Vector3.new(barrelBack - muzzle.Z, r * 2, r * 2), Offset = CFrame.new(0, muzzle.Y, (muzzle.Z + barrelBack) / 2) * ALONG, Color = GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
	}
	-- the action: from the barrel back to just behind the hand
	local top = muzzle.Y + r
	local bottom = if long then -0.05 else 0.15
	table.insert(extras, { Name = "Receiver", Size = Vector3.new(r * 3, top - bottom, 0.08 - barrelBack), Offset = CFrame.new(0, (top + bottom) / 2, (barrelBack + 0.08) / 2), Color = DARK_GUNMETAL, Material = M.Metal })
	if long then
		table.insert(extras, { Name = "Stock", Size = Vector3.new(0.2, 0.55, back - 0.05), Offset = CFrame.new(0, -0.22, (back + 0.05) / 2), Color = RIFLE_WOOD, Material = M.Wood })
	end
	for name, sight in gun.Sights do
		table.insert(extras, { Name = name, Size = sight.Size, Offset = CFrame.new(sight.Centre), Color = SIGHT, Material = M.Metal })
	end
	for name, j in gun.Joints do
		table.insert(extras, { Name = name, Size = Vector3.new(0.05, 0.05, 0.05), Offset = CFrame.new(j.Pivot), Joint = true, Hidden = true, Color = SIGHT, Material = M.Metal })
	end
	if gun.ScopeMount then
		table.insert(extras, { Name = "ScopeMount", Size = Vector3.new(0.05, 0.05, 0.05), Offset = CFrame.new(gun.ScopeMount), Hidden = true, Color = SIGHT, Material = M.Metal })
	end
	local look: Look = if long
		then { Size = Vector3.new(0.18, 0.3, 0.45), Color = RIFLE_WOOD, Material = M.Wood }
		else { Size = Vector3.new(0.17, 0.4, 0.22), Color = BLACK_GRIP, Material = M.SmoothPlastic }
	return look, extras
end

for weaponName in Config.Weapons do
	local gun = gunModel(weaponName)
	if gun then
		WeaponLooks.Looks[weaponName], EXTRAS[weaponName] = blenderFrame(gun)
	end
end

-- The arm move for a normal attack (the throw is always "Throw").
--   Thrust: knife jab straight ahead. SpearThrust: two-handed spear lunge.
--   Chop: tomahawk/axe overhead chop. Shoot: gun/bow recoil.
function WeaponLooks.AttackStyle(weaponName: string, kind: string): string
	if kind == "Ranged" then
		return "Shoot"
	elseif weaponName == "Spear" then
		return "SpearThrust"
	elseif weaponName == "Knife" then
		return "Thrust"
	end
	return "Chop"
end

-- The Tool.Grip for a weapon
function WeaponLooks.Grip(weaponName: string): CFrame
	local look = WeaponLooks.Looks[weaponName]
	if look and look.GripAt then
		return CFrame.new(look.GripAt)
	end
	return CFrame.new(0, 0, if look then look.GripForward or 0 else 0)
end

local function newPart(name: string, size: Vector3, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	part.CanCollide = false
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

-- The handle part (for a Tool, name it "Handle")
function WeaponLooks.MakeHandle(weaponName: string, name: string?): Part
	local look = WeaponLooks.Looks[weaponName]
	return newPart(name or "Handle", look.Size, look.Color, look.Material)
end

local applySkin: (string, BasePart, Instance, number?) -> () -- below

-- Adds the extra pieces to a handle. welded = true for a Tool someone holds;
-- false for an anchored copy (the extras are then placed once and moved with
-- the model by PivotTo). tier = which skin a Blender gun wears (1 to 3).
function WeaponLooks.AddExtras(weaponName: string, handle: BasePart, parent: Instance, welded: boolean, tier: number?)
	local made: { [string]: BasePart } = {}
	for _, extra in EXTRAS[weaponName] or {} do
		local part = newPart(extra.Name, extra.Size, extra.Color, extra.Material)
		if extra.Shape then
			part.Shape = extra.Shape
		end
		if extra.Hidden then
			part.Transparency = 1
		end
		local fromJoint = extra.PartFromJoint or CFrame.new()
		part.CFrame = handle.CFrame * extra.Offset * (if extra.Joint then fromJoint else CFrame.new())
		part.Massless = true
		part.Anchored = not welded
		part.CanQuery = false
		if welded then
			if extra.Joint then
				local motor = Instance.new("Motor6D")
				motor.Name = extra.Name .. "Joint"
				motor.Part0 = handle
				motor.Part1 = part
				motor.C0 = extra.Offset
				motor.C1 = fromJoint:Inverse()
				motor.Parent = part
			else
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = if extra.AttachTo and made[extra.AttachTo] then made[extra.AttachTo] else handle
				weld.Part1 = part
				weld.Parent = part
			end
		end
		made[extra.Name] = part
		part.Parent = parent
	end
	if welded then
		applySkin(weaponName, handle, parent, tier)
	end
end

-- Store-model skin (Config.Assets.WeaponSkins): the block gun stays as an
-- invisible frame, so the grip, sights (aiming) and moving parts keep working,
-- and the model is stretched over it, muzzle to butt, and welded on.
function applySkin(weaponName: string, handle: BasePart, parent: Instance, tier: number?)
	local skinName = Config.Assets.WeaponSkins[weaponName]
	local skin = skinName and Assets.Clone(skinName)
	if not skin then
		return
	end
	local gun = gunModel(weaponName)
	if gun then
		WeaponLooks.FitGun(skin, gun, handle, parent, skinName :: string, tier or 1)
		return
	end
	-- how far the block gun reaches, in the handle's space
	local lo, hi = -handle.Size / 2, handle.Size / 2
	for _, extra in EXTRAS[weaponName] or {} do
		local at = extra.Offset * (extra.PartFromJoint or CFrame.new())
		local c, h = at.Position, extra.Size / 2
		local function abs(v: Vector3): Vector3
			return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
		end
		local half = abs(at.XVector) * h.X + abs(at.YVector) * h.Y + abs(at.ZVector) * h.Z
		lo = lo:Min(c - half)
		hi = hi:Max(c + half)
	end
	local size = Assets.Size(skin)
	local length = hi.Z - lo.Z
	local scale = 1 -- how much the model was stretched to fit
	if size.Z > 0 and math.abs(length / size.Z - 1) > 1e-3 then
		scale = length / size.Z
		skin:ScaleTo(skin:GetScale() * scale)
		size = Assets.Size(skin)
	end
	-- butt and muzzle line up with the block gun's. Its barrel top (SightLine,
	-- measured on the place owner's model) goes where the block gun's barrel meets its
	-- front sight, so the sights you aim with sit on the model's barrel;
	-- without a SightLine the model's top lines up with the sights instead.
	local spec = Config.Assets.Models[skinName :: string] or {}
	local nudge = spec.Offset or Vector3.zero
	local centreY = hi.Y - size.Y / 2
	if spec.SightLine then
		for _, extra in EXTRAS[weaponName] or {} do
			if extra.Name == "FrontSight" then
				local barrelTop = extra.Offset.Y - extra.Size.Y / 2
				centreY = barrelTop - spec.SightLine * scale + size.Y / 2
			end
		end
	end
	local centre = Vector3.new(0, centreY, (lo.Z + hi.Z) / 2) + nudge
	local box = skin:GetBoundingBox() -- lined up with the world axes (Assets.Clone)
	skin:PivotTo(handle.CFrame * CFrame.new(centre) * CFrame.new(skin:GetPivot().Position - box.Position))

	-- hide the block gun (it still does the work), except iron sights the
	-- model doesn't have (Config.Assets.ShowSights)
	local keepSights = Config.Assets.ShowSights and Config.Assets.ShowSights[weaponName]
	handle.Transparency = 1
	for _, child in parent:GetChildren() do
		if child:IsA("BasePart") and child ~= handle then
			local isSight = string.find(child.Name, "Sight") ~= nil
			if not (keepSights and isSight) then
				child.Transparency = 1
			end
		end
	end
	for _, d in skin:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.CastShadow = false
		end
	end
	Assets.WeldTo(skin, handle)
	skin.Name = "Skin"
	skin.Parent = parent
end
WeaponLooks.ApplySkin = applySkin

-- The skin image for a Blender gun at a tier ("" = keep the model's own texture)
function WeaponLooks.SkinImage(skinName: string, tier: number): string
	local images = Config.Assets.GunSkins.Images[skinName]
	local id = images and images[tier]
	if (not id or id == "") and images then
		id = images[1] -- a tier that isn't uploaded yet falls back to the standard skin
	end
	return id or ""
end

-- Puts a skin image on every mesh of a gun model (and drops any
-- SurfaceAppearance the importer made, which would hide it).
function WeaponLooks.PaintGun(model: Instance, image: string)
	if image == "" then
		return
	end
	for _, d in model:GetDescendants() do
		if d:IsA("MeshPart") then
			d.TextureID = image
			local appearance = d:FindFirstChildOfClass("SurfaceAppearance")
			if appearance then
				appearance:Destroy()
			end
		end
	end
end

--[[
	Fits a Blender gun's store model over its frame. The importer can leave a
	model turned any way, so it's turned by its own shape: the longest side is
	the barrel, the next is the height, and the hammer marks the back and the
	top. Then it's scaled to the length the gun was built at and centred on
	the frame's Box. Moving parts (named like the joints: Hammer, Lever, Bolt,
	Cylinder, Breech, BreechBlock) are welded to their joints, the rest to the handle.
]]
function WeaponLooks.FitGun(skin: Model, gun: GunModels.Gun, handle: BasePart, parent: Instance, skinName: string, tier: number)
	local function measure(): (CFrame, { Vector3 }, { number })
		local cf, size = skin:GetBoundingBox()
		return cf, { Vector3.xAxis, Vector3.yAxis, Vector3.zAxis }, { size.X, size.Y, size.Z }
	end
	local _, _, dims = measure()
	local longest = math.max(dims[1], dims[2], dims[3])
	if longest > 0 then
		skin:ScaleTo(skin:GetScale() * gun.Box.Size.Z / longest)
	end
	local cf, axes, sizes = measure()
	local order = { 1, 2, 3 }
	table.sort(order, function(a, b)
		return sizes[a] > sizes[b]
	end)
	local along, tall = axes[order[1]], axes[order[2]]
	local hammer = skin:FindFirstChild("Hammer", true)
	local rel = if hammer and hammer:IsA("BasePart") then hammer.Position - cf.Position else Vector3.new(1, 1, 1)
	local back = if rel:Dot(along) >= 0 then along else -along
	local up = if rel:Dot(tall) >= 0 then tall else -tall
	local right = up:Cross(back)
	local modelFrame = CFrame.fromMatrix(cf.Position, right, up, back)
	local target = handle.CFrame * CFrame.new(gun.Box.Centre)
	skin:PivotTo(target * modelFrame:ToObjectSpace(skin:GetPivot()))

	WeaponLooks.PaintGun(skin, WeaponLooks.SkinImage(skinName, tier))

	-- hide the frame (the model has its own sights)
	handle.Transparency = 1
	for _, child in parent:GetChildren() do
		if child:IsA("BasePart") and child ~= handle then
			child.Transparency = 1
		end
	end
	for _, d in skin:GetDescendants() do
		if d:IsA("JointInstance") or d:IsA("WeldConstraint") or d:IsA("Constraint") or d:IsA("Humanoid") or d:IsA("AnimationController") then
			d:Destroy()
		end
	end
	for _, d in skin:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.CastShadow = false
			d.Massless = true
			local jointPart = gun.Joints[d.Name] and parent:FindFirstChild(d.Name)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = if jointPart and jointPart:IsA("BasePart") then jointPart else handle
			weld.Part1 = d
			weld.Parent = d
		end
	end
	skin.Name = "Skin"
	skin:SetAttribute("Tier", tier)
	skin.Parent = parent
end


-- An anchored copy of the weapon to fly through the air (each screen builds its own)
function WeaponLooks.BuildProjectile(weaponName: string): Model?
	if not WeaponLooks.Looks[weaponName] then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "Thrown" .. weaponName
	local handle = WeaponLooks.MakeHandle(weaponName, "Body")
	handle.Anchored = true
	handle.CanQuery = false
	handle.CFrame = CFrame.new()
	handle.Parent = model
	WeaponLooks.AddExtras(weaponName, handle, model, false)
	model.PrimaryPart = handle
	return model
end

return WeaponLooks
