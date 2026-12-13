--[[
	WeaponLooks: what each weapon looks like, how it's held, and which arm move
	it uses. Shared so the server (the Tools you hold) and every player's screen
	(weapons flying through the air) build them the same way.

	A weapon's "front" is its -Z end. With the default grip, -Z points out past
	your fingertips, so blades and barrels point the way your forearm points.
]]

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
	Knife = { Size = Vector3.new(0.25, 0.4, 1.8), Color = Color3.fromRGB(190, 190, 195), Material = Enum.Material.Metal, GripForward = 0.5 },
	Bow = { Size = Vector3.new(0.25, 4.2, 0.35), Color = Color3.fromRGB(120, 80, 45), Material = Enum.Material.Wood },
	-- Default gun skins: dull gray metal, black pistol grip, dull wood-grain stocks.
	-- The handle is the gun's frame; barrels, grips and sights are extras below.
	SixShooter = { Size = Vector3.new(0.26, 0.42, 0.75), Color = Color3.fromRGB(105, 105, 110), Material = Enum.Material.Metal, GripAt = Vector3.new(0, -0.38, 0.3) },
	Tomahawk = { Size = Vector3.new(0.3, 0.3, 2.2), Color = Color3.fromRGB(110, 80, 55), Material = Enum.Material.Wood, GripForward = 0.6 },
	Spear = { Size = Vector3.new(0.3, 0.3, 7), Color = Color3.fromRGB(130, 95, 60), Material = Enum.Material.Wood, GripForward = 1.8 },
	Axe = { Size = Vector3.new(0.4, 1.2, 3), Color = Color3.fromRGB(150, 150, 155), Material = Enum.Material.Metal },
	Shotgun = { Size = Vector3.new(0.32, 0.36, 1.6), Color = Color3.fromRGB(96, 66, 42), Material = Enum.Material.Wood, GripAt = Vector3.new(0, -0.05, 0.55) },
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

type Extra = { Name: string, Size: Vector3, Offset: CFrame, Color: Color3, Material: Enum.Material, Shape: Enum.PartType? }

--[[
	Guns are laid out with -Z as the muzzle end and +Y as the top (where the
	sights are). Every gun has iron sights: a FrontSight post near the muzzle and
	a RearSightL / RearSightR notch further back. AimController lines the camera
	up behind them when you aim down the sights.
]]
local EXTRAS: { [string]: { Extra } } = {
	SixShooter = {
		{ Name = "Cylinder", Size = Vector3.new(0.42, 0.36, 0.36), Offset = CFrame.new(0, 0.03, -0.1) * ALONG, Color = DARK_GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "Barrel", Size = Vector3.new(1, 0.16, 0.16), Offset = CFrame.new(0, 0.1, -0.85) * ALONG, Color = GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "Grip", Size = Vector3.new(0.24, 0.62, 0.3), Offset = CFrame.new(0, -0.38, 0.3) * CFrame.Angles(math.rad(-15), 0, 0), Color = BLACK_GRIP, Material = M.SmoothPlastic },
		{ Name = "TriggerGuard", Size = Vector3.new(0.05, 0.18, 0.3), Offset = CFrame.new(0, -0.24, 0.02), Color = DARK_GUNMETAL, Material = M.Metal },
		{ Name = "Hammer", Size = Vector3.new(0.08, 0.14, 0.1), Offset = CFrame.new(0, 0.25, 0.34), Color = DARK_GUNMETAL, Material = M.Metal },
		{ Name = "FrontSight", Size = Vector3.new(0.05, 0.1, 0.06), Offset = CFrame.new(0, 0.22, -1.3), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightL", Size = Vector3.new(0.05, 0.08, 0.06), Offset = CFrame.new(-0.055, 0.25, 0.24), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightR", Size = Vector3.new(0.05, 0.08, 0.06), Offset = CFrame.new(0.055, 0.25, 0.24), Color = SIGHT, Material = M.Metal },
	},
	-- Lever-action rifle: one long thin barrel with a tube under it, lever loop
	Rifle = {
		{ Name = "Stock", Size = Vector3.new(0.28, 0.62, 1.1), Offset = CFrame.new(0, -0.12, 1.95), Color = RIFLE_WOOD, Material = M.Wood },
		{ Name = "Receiver", Size = Vector3.new(0.27, 0.34, 0.8), Offset = CFrame.new(0, 0.12, 0.25), Color = GUNMETAL, Material = M.Metal },
		{ Name = "Lever", Size = Vector3.new(0.06, 0.3, 0.5), Offset = CFrame.new(0, -0.3, 0.4), Color = DARK_GUNMETAL, Material = M.Metal },
		{ Name = "Barrel", Size = Vector3.new(2.6, 0.13, 0.13), Offset = CFrame.new(0, 0.22, -1.55) * ALONG, Color = GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "Tube", Size = Vector3.new(2, 0.1, 0.1), Offset = CFrame.new(0, 0.1, -1.3) * ALONG, Color = DARK_GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "FrontSight", Size = Vector3.new(0.04, 0.12, 0.06), Offset = CFrame.new(0, 0.33, -2.75), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightL", Size = Vector3.new(0.04, 0.09, 0.06), Offset = CFrame.new(-0.05, 0.33, -0.55), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightR", Size = Vector3.new(0.04, 0.09, 0.06), Offset = CFrame.new(0.05, 0.33, -0.55), Color = SIGHT, Material = M.Metal },
	},
	-- Double-barrel shotgun: shorter, chunkier, two fat barrels side by side, brass bead
	Shotgun = {
		{ Name = "Stock", Size = Vector3.new(0.32, 0.66, 1), Offset = CFrame.new(0, -0.14, 1.25), Color = SHOTGUN_WOOD, Material = M.Wood },
		{ Name = "Action", Size = Vector3.new(0.36, 0.36, 0.5), Offset = CFrame.new(0, 0.14, 0.05), Color = GUNMETAL, Material = M.Metal },
		{ Name = "BarrelL", Size = Vector3.new(2.1, 0.17, 0.17), Offset = CFrame.new(-0.085, 0.24, -1.2) * ALONG, Color = GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "BarrelR", Size = Vector3.new(2.1, 0.17, 0.17), Offset = CFrame.new(0.085, 0.24, -1.2) * ALONG, Color = GUNMETAL, Material = M.Metal, Shape = Enum.PartType.Cylinder },
		{ Name = "Rib", Size = Vector3.new(0.06, 0.05, 2), Offset = CFrame.new(0, 0.33, -1.15), Color = DARK_GUNMETAL, Material = M.Metal },
		{ Name = "FrontSight", Size = Vector3.new(0.09, 0.09, 0.09), Offset = CFrame.new(0, 0.39, -2.12), Color = BRASS, Material = M.Metal, Shape = Enum.PartType.Ball },
		{ Name = "RearSightL", Size = Vector3.new(0.04, 0.06, 0.05), Offset = CFrame.new(-0.045, 0.38, -0.2), Color = SIGHT, Material = M.Metal },
		{ Name = "RearSightR", Size = Vector3.new(0.04, 0.06, 0.05), Offset = CFrame.new(0.045, 0.38, -0.2), Color = SIGHT, Material = M.Metal },
	},
	Tomahawk = {
		{ Name = "Head", Size = Vector3.new(0.18, 0.9, 0.55), Offset = CFrame.new(0, 0.3, -0.85), Color = METAL, Material = Enum.Material.Metal },
	},
	Arrow = {
		{ Name = "Tip", Size = Vector3.new(0.22, 0.22, 0.35), Offset = CFrame.new(0, 0, -1.4) * CFrame.Angles(0, 0, math.rad(45)), Color = METAL, Material = Enum.Material.Metal },
		{ Name = "Fletching", Size = Vector3.new(0.04, 0.3, 0.5), Offset = CFrame.new(0, 0, 1.1), Color = Color3.fromRGB(235, 230, 215), Material = Enum.Material.Fabric },
	},
	Spear = {
		{ Name = "Tip", Size = Vector3.new(0.35, 0.35, 1), Offset = CFrame.new(0, 0, -3.9) * CFrame.Angles(0, 0, math.rad(45)), Color = METAL, Material = Enum.Material.Metal },
	},
}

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

-- Adds the extra pieces to a handle. welded = true for a Tool someone holds;
-- false for an anchored copy (the extras are then placed once and moved with
-- the model by PivotTo).
function WeaponLooks.AddExtras(weaponName: string, handle: BasePart, parent: Instance, welded: boolean)
	for _, extra in EXTRAS[weaponName] or {} do
		local part = newPart(extra.Name, extra.Size, extra.Color, extra.Material)
		if extra.Shape then
			part.Shape = extra.Shape
		end
		part.CFrame = handle.CFrame * extra.Offset
		part.Massless = true
		part.Anchored = not welded
		part.CanQuery = false
		if welded then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = part
			weld.Parent = part
		end
		part.Parent = parent
	end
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
