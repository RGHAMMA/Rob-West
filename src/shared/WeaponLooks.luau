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
}

WeaponLooks.Looks = {
	Knife = { Size = Vector3.new(0.25, 0.4, 1.8), Color = Color3.fromRGB(190, 190, 195), Material = Enum.Material.Metal, GripForward = 0.5 },
	Bow = { Size = Vector3.new(0.25, 4.2, 0.35), Color = Color3.fromRGB(120, 80, 45), Material = Enum.Material.Wood },
	SixShooter = { Size = Vector3.new(0.3, 0.7, 1.4), Color = Color3.fromRGB(60, 60, 65), Material = Enum.Material.Metal, GripForward = 0.3 },
	Tomahawk = { Size = Vector3.new(0.3, 0.3, 2.2), Color = Color3.fromRGB(110, 80, 55), Material = Enum.Material.Wood, GripForward = 0.6 },
	Spear = { Size = Vector3.new(0.3, 0.3, 7), Color = Color3.fromRGB(130, 95, 60), Material = Enum.Material.Wood, GripForward = 1.8 },
	Axe = { Size = Vector3.new(0.4, 1.2, 3), Color = Color3.fromRGB(150, 150, 155), Material = Enum.Material.Metal },
	Shotgun = { Size = Vector3.new(0.35, 0.6, 3.4), Color = Color3.fromRGB(80, 55, 35), Material = Enum.Material.Wood, GripForward = 0.8 },
	Rifle = { Size = Vector3.new(0.3, 0.5, 4.6), Color = Color3.fromRGB(90, 60, 40), Material = Enum.Material.Wood, GripForward = 1 },
	-- not a weapon you hold: the arrow the bow shoots
	Arrow = { Size = Vector3.new(0.1, 0.1, 2.6), Color = Color3.fromRGB(150, 115, 75), Material = Enum.Material.Wood },
} :: { [string]: Look }

-- Small extra pieces (an axe head, a spear tip), relative to the handle's centre.
local METAL = Color3.fromRGB(175, 175, 180)
local EXTRAS: { [string]: { { Name: string, Size: Vector3, Offset: CFrame, Color: Color3, Material: Enum.Material } } } = {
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
