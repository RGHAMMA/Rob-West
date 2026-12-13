--[[
	NpcOutfits: faction looks for the bots, built from simple parts welded to
	an R15 character (no catalog items needed).

	  Outlaws:  black leather, black cowboy hat, a bandana over the face in the
	            Outlaw crimson, and a bullet bandolier across the chest.
	  Warriors: buckskin, a bone breastplate, face paint, and either a feathered
	            war bonnet or a headband with a feather or two (orange accents).
	  Settlers: half cowboys (hat, vest, neckerchief, jeans) and half farmers
	            (straw hat, denim overalls), with Settler blue shirts in the mix.

	Each bot gets a random variation (skin tone, colours, headgear), so a group
	of them doesn't look cloned. Use NpcOutfits.Describe for the body colours
	before the model is built, then NpcOutfits.Dress once it exists.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local NpcOutfits = {}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local function pick<T>(rng: Random, list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local SKIN = {
	Default = { rgb(234, 192, 160), rgb(214, 170, 130), rgb(188, 140, 102), rgb(150, 104, 72), rgb(110, 74, 52) },
	Warriors = { rgb(176, 120, 84), rgb(158, 104, 72), rgb(140, 92, 62), rgb(190, 134, 96) },
}

local BLACK_LEATHER = rgb(28, 25, 25)
local DARK_LEATHER = rgb(48, 38, 34)
local BRASS = rgb(196, 160, 72)
local BUCKSKIN = rgb(186, 146, 100)
local BUCKSKIN_DARK = rgb(150, 112, 74)
local BONE = rgb(232, 222, 196)
local DENIM = rgb(62, 80, 120)
local STRAW = rgb(214, 186, 112)

---------------------------------------------------------------------------
-- Body colours (HumanoidDescription), decided before the model is built
---------------------------------------------------------------------------

export type Look = {
	Faction: string,
	Variant: string, -- "Outlaw", "Bonnet", "Headband", "Cowboy", "Farmer"
	Skin: Color3,
	Shirt: Color3,
	Arms: Color3,
	Legs: Color3,
}

function NpcOutfits.Describe(faction: string, rng: Random, description: HumanoidDescription): Look
	local factionColor = Config.Factions[faction] and Config.Factions[faction].Color or rgb(120, 100, 80)
	local look: Look
	if faction == "Outlaws" then
		local skin = pick(rng, SKIN.Default)
		look = {
			Faction = faction,
			Variant = "Outlaw",
			Skin = skin,
			Shirt = BLACK_LEATHER,
			Arms = if rng:NextNumber() < 0.6 then BLACK_LEATHER else skin, -- leather coat or rolled sleeves
			Legs = pick(rng, { rgb(36, 32, 30), DARK_LEATHER, rgb(54, 48, 44) }),
		}
	elseif faction == "Warriors" then
		local skin = pick(rng, SKIN.Warriors)
		look = {
			Faction = faction,
			Variant = if rng:NextNumber() < 0.45 then "Bonnet" else "Headband",
			Skin = skin,
			Shirt = if rng:NextNumber() < 0.5 then BUCKSKIN else skin, -- buckskin shirt or bare chest
			Arms = skin,
			Legs = pick(rng, { BUCKSKIN_DARK, BUCKSKIN, rgb(128, 92, 60) }),
		}
	else
		local skin = pick(rng, SKIN.Default)
		local farmer = rng:NextNumber() < 0.5
		local shirt = pick(rng, { factionColor, factionColor, rgb(160, 52, 46), rgb(222, 208, 176), rgb(118, 140, 96) })
		look = {
			Faction = faction,
			Variant = if farmer then "Farmer" else "Cowboy",
			Skin = skin,
			Shirt = shirt,
			Arms = shirt, -- long sleeves
			Legs = if farmer then DENIM else pick(rng, { DENIM, rgb(110, 84, 60), rgb(84, 70, 58) }),
		}
	end

	description.HeadColor = look.Skin
	description.TorsoColor = look.Shirt
	description.LeftArmColor = look.Arms
	description.RightArmColor = look.Arms
	description.LeftLegColor = look.Legs
	description.RightLegColor = look.Legs
	return look
end

---------------------------------------------------------------------------
-- Pieces welded onto the character
---------------------------------------------------------------------------

local function attach(
	to: BasePart,
	name: string,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material?,
	shape: Enum.PartType?
): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Shape = shape or Enum.PartType.Block
	part.Color = color
	part.Material = material or Enum.Material.Fabric
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = false
	part.CanQuery = false -- shots hit the body, not the hat
	part.CanTouch = false
	part.Massless = true
	part.CFrame = to.CFrame * offset
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = to
	weld.Part1 = part
	weld.Parent = part
	part.Parent = to.Parent
	return part
end

-- A flat disc lying level on top of `to` (for hat brims).
local function disc(to: BasePart, name: string, diameter: number, thickness: number, offset: CFrame, color: Color3, material: Enum.Material?)
	return attach(
		to,
		name,
		Vector3.new(thickness, diameter, diameter),
		offset * CFrame.Angles(0, 0, math.rad(90)),
		color,
		material,
		Enum.PartType.Cylinder
	)
end

local function cowboyHat(head: BasePart, color: Color3, bandColor: Color3)
	local h = head.Size
	local top = h.Y / 2
	disc(head, "HatBrim", h.X * 2.05, 0.12, CFrame.new(0, top - 0.02, 0) * CFrame.Angles(math.rad(-4), 0, 0), color, Enum.Material.Leather)
	-- brim edges curled up at the sides
	for _, side in { -1, 1 } do
		attach(head, "HatBrimCurl", Vector3.new(0.12, 0.3, h.Z * 1.3), CFrame.new(side * h.X * 0.98, top + 0.1, 0) * CFrame.Angles(0, 0, math.rad(side * -25)), color, Enum.Material.Leather)
	end
	attach(head, "HatCrown", Vector3.new(h.X * 0.95, h.Y * 0.62, h.Z * 1.0), CFrame.new(0, top + h.Y * 0.3, 0.02), color, Enum.Material.Leather)
	attach(head, "HatDent", Vector3.new(h.X * 0.3, 0.1, h.Z * 0.75), CFrame.new(0, top + h.Y * 0.62, 0.02), color:Lerp(Color3.new(0, 0, 0), 0.25), Enum.Material.Leather)
	attach(head, "HatBand", Vector3.new(h.X * 0.98, 0.14, h.Z * 1.03), CFrame.new(0, top + 0.12, 0.02), bandColor, Enum.Material.Fabric)
end

local function strawHat(head: BasePart)
	local h = head.Size
	local top = h.Y / 2
	disc(head, "HatBrim", h.X * 2.4, 0.1, CFrame.new(0, top - 0.04, 0), STRAW, Enum.Material.Fabric)
	attach(
		head,
		"HatCrown",
		Vector3.new(h.Y * 0.5, h.X * 0.95, h.X * 0.95),
		CFrame.new(0, top + h.Y * 0.23, 0) * CFrame.Angles(0, 0, math.rad(90)),
		STRAW,
		Enum.Material.Fabric,
		Enum.PartType.Cylinder
	)
	attach(head, "HatBand", Vector3.new(0.13, h.X * 0.97, h.X * 0.97), CFrame.new(0, top + 0.08, 0) * CFrame.Angles(0, 0, math.rad(90)), rgb(150, 60, 40), Enum.Material.Fabric, Enum.PartType.Cylinder)
end

-- A cloth over the nose and mouth, knotted behind, with a point hanging under the chin.
local function bandana(head: BasePart, color: Color3)
	local h = head.Size
	attach(head, "Bandana", Vector3.new(h.X * 1.06, h.Y * 0.4, h.Z * 1.06), CFrame.new(0, -h.Y * 0.22, 0), color, Enum.Material.Fabric)
	attach(head, "BandanaTip", Vector3.new(h.X * 0.5, h.Y * 0.35, 0.1), CFrame.new(0, -h.Y * 0.5, -h.Z * 0.5) * CFrame.Angles(0, 0, math.rad(45)), color, Enum.Material.Fabric)
	attach(head, "BandanaKnot", Vector3.new(0.25, 0.25, 0.2), CFrame.new(0, -h.Y * 0.1, h.Z * 0.55), color, Enum.Material.Fabric)
end

-- A small kerchief tied at the neck.
local function neckerchief(torso: BasePart, color: Color3)
	local t = torso.Size
	attach(torso, "Neckerchief", Vector3.new(t.X * 0.42, t.X * 0.42, 0.1), CFrame.new(0, t.Y * 0.38, -t.Z / 2 - 0.05) * CFrame.Angles(0, 0, math.rad(45)), color, Enum.Material.Fabric)
end

local function belt(lower: BasePart, color: Color3)
	local l = lower.Size
	attach(lower, "Belt", Vector3.new(l.X * 1.05, 0.25, l.Z * 1.08), CFrame.new(0, l.Y * 0.3, 0), color, Enum.Material.Leather)
	attach(lower, "Buckle", Vector3.new(0.35, 0.28, 0.08), CFrame.new(0, l.Y * 0.3, -l.Z * 0.56), BRASS, Enum.Material.Metal)
end

-- A cartridge belt from the right shoulder down to the left hip, front and back.
local function bandolier(torso: BasePart)
	local t = torso.Size
	local angle = math.rad(-35)
	local strapLength = t.Y * 1.25
	attach(torso, "Bandolier", Vector3.new(0.32, strapLength, t.Z * 1.08), CFrame.Angles(0, 0, angle), DARK_LEATHER, Enum.Material.Leather)
	-- brass cartridges on the front of the strap
	local up = Vector3.new(-math.sin(angle), math.cos(angle), 0)
	for i = -3, 3 do
		local along = up * (i * strapLength / 8)
		attach(
			torso,
			"Cartridge",
			Vector3.new(0.12, 0.26, 0.1),
			CFrame.new(along.X, along.Y, -t.Z * 0.56) * CFrame.Angles(0, 0, angle + math.rad(90)),
			BRASS,
			Enum.Material.Metal
		)
	end
end

-- Face paint drawn on the front of the head.
local function facePaint(head: BasePart, rng: Random, accent: Color3)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "FacePaint"
	gui.Face = Enum.NormalId.Front
	gui.LightInfluence = 1
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.CanvasSize = Vector2.new(100, 100)
	gui.Adornee = head
	local function stripe(x: number, y: number, w: number, hgt: number, color: Color3)
		local f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.BackgroundColor3 = color
		f.Position = UDim2.fromScale(x, y)
		f.Size = UDim2.fromScale(w, hgt)
		f.Parent = gui
	end
	local style = rng:NextInteger(1, 3)
	if style == 1 then
		-- a dark band across the eyes
		stripe(0.08, 0.3, 0.84, 0.14, rgb(24, 22, 22))
	elseif style == 2 then
		-- two stripes on each cheek
		for _, x in { 0.12, 0.7 } do
			stripe(x, 0.5, 0.18, 0.05, accent)
			stripe(x, 0.6, 0.18, 0.05, rgb(240, 236, 226))
		end
	else
		-- a red band below the eyes and a line down the chin
		stripe(0.1, 0.48, 0.8, 0.08, rgb(170, 36, 30))
		stripe(0.46, 0.72, 0.08, 0.2, rgb(240, 236, 226))
	end
	gui.Parent = head
end

local function headband(head: BasePart, color: Color3)
	local h = head.Size
	attach(head, "Headband", Vector3.new(h.X * 1.04, 0.18, h.Z * 1.04), CFrame.new(0, h.Y * 0.22, 0), color, Enum.Material.Fabric)
end

local function feather(head: BasePart, offset: CFrame, length: number)
	local f = attach(head, "Feather", Vector3.new(0.1, length, 0.32), offset, rgb(244, 240, 230), Enum.Material.Fabric)
	attach(f, "FeatherTip", Vector3.new(0.11, length * 0.25, 0.33), CFrame.new(0, length * 0.38, 0), rgb(32, 28, 28), Enum.Material.Fabric)
	return f
end

-- A war bonnet: a beaded band with a ring of feathers fanned up and back.
local function warBonnet(head: BasePart, accent: Color3)
	local h = head.Size
	headband(head, accent)
	local count = 11
	local length = h.Y * 1.05
	for i = 0, count - 1 do
		local a = math.rad(-80 + 160 * i / (count - 1)) -- around the back half of the head
		local x = math.sin(a) * h.X * 0.5
		local z = math.cos(a) * h.Z * 0.5 + 0.05
		local offset = CFrame.new(x, h.Y * 0.32 + length * 0.42, z) * CFrame.Angles(0, a, 0) * CFrame.Angles(math.rad(25), 0, 0)
		feather(head, offset, length)
	end
end

local function breastplate(torso: BasePart)
	local t = torso.Size
	for row = 0, 4 do
		local y = t.Y * 0.3 - row * t.Y * 0.13
		for _, side in { -1, 1 } do
			attach(
				torso,
				"Hairpipe",
				Vector3.new(t.X * 0.32, 0.11, 0.11),
				CFrame.new(side * t.X * 0.2, y, -t.Z / 2 - 0.06), -- a cylinder lies along X already
				BONE,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Cylinder
			)
		end
	end
	attach(torso, "BreastplateCenter", Vector3.new(0.12, t.Y * 0.62, 0.08), CFrame.new(0, t.Y * 0.04, -t.Z / 2 - 0.08), rgb(150, 60, 40), Enum.Material.Leather)
end

local function vest(torso: BasePart, color: Color3)
	local t = torso.Size
	for _, side in { -1, 1 } do
		attach(torso, "Vest", Vector3.new(t.X * 0.36, t.Y * 0.95, 0.1), CFrame.new(side * t.X * 0.31, 0, -t.Z / 2 - 0.04), color, Enum.Material.Leather)
	end
	attach(torso, "VestBack", Vector3.new(t.X * 1.0, t.Y * 0.95, 0.1), CFrame.new(0, 0, t.Z / 2 + 0.04), color, Enum.Material.Leather)
end

local function overalls(torso: BasePart, lower: BasePart)
	local t = torso.Size
	attach(torso, "OverallBib", Vector3.new(t.X * 0.55, t.Y * 0.5, 0.1), CFrame.new(0, -t.Y * 0.2, -t.Z / 2 - 0.04), DENIM, Enum.Material.Fabric)
	for _, side in { -1, 1 } do
		attach(torso, "OverallStrap", Vector3.new(0.2, t.Y * 0.55, 0.1), CFrame.new(side * t.X * 0.22, t.Y * 0.23, -t.Z / 2 - 0.04), DENIM, Enum.Material.Fabric)
		attach(torso, "OverallStrapBack", Vector3.new(0.2, t.Y * 0.9, 0.1), CFrame.new(side * t.X * 0.22, 0, t.Z / 2 + 0.04), DENIM, Enum.Material.Fabric)
		attach(torso, "OverallButton", Vector3.new(0.14, 0.14, 0.06), CFrame.new(side * t.X * 0.22, t.Y * 0.0, -t.Z / 2 - 0.1), BRASS, Enum.Material.Metal)
	end
	local l = lower.Size
	attach(lower, "OverallWaist", Vector3.new(l.X * 1.04, l.Y * 0.9, l.Z * 1.06), CFrame.new(0, 0, 0), DENIM, Enum.Material.Fabric)
end

local function setMaterial(model: Model, names: { string }, material: Enum.Material)
	for _, name in names do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part.Material = material
		end
	end
end

local TORSO = { "UpperTorso", "LowerTorso" }
local ARMS = { "LeftUpperArm", "LeftLowerArm", "RightUpperArm", "RightLowerArm" }
local LEGS = { "LeftUpperLeg", "LeftLowerLeg", "RightUpperLeg", "RightLowerLeg" }

---------------------------------------------------------------------------

-- Puts the faction outfit on a freshly built R15 bot.
function NpcOutfits.Dress(model: Model, look: Look, rng: Random)
	local head = model:FindFirstChild("Head") :: BasePart?
	local torso = model:FindFirstChild("UpperTorso") :: BasePart?
	local lower = model:FindFirstChild("LowerTorso") :: BasePart?
	if not head or not torso or not lower then
		return -- not an R15 rig
	end
	local factionColor = Config.Factions[look.Faction] and Config.Factions[look.Faction].Color or rgb(120, 100, 80)

	if look.Variant == "Outlaw" then
		setMaterial(model, TORSO, Enum.Material.Leather)
		setMaterial(model, LEGS, Enum.Material.Leather)
		if look.Arms == BLACK_LEATHER then
			setMaterial(model, ARMS, Enum.Material.Leather)
		end
		cowboyHat(head, pick(rng, { rgb(22, 20, 20), rgb(34, 30, 28), rgb(44, 36, 32) }), rgb(70, 60, 54))
		bandana(head, pick(rng, { factionColor, factionColor, rgb(30, 28, 28) }))
		bandolier(torso)
		belt(lower, DARK_LEATHER)
	elseif look.Variant == "Bonnet" or look.Variant == "Headband" then
		if look.Shirt == BUCKSKIN then
			setMaterial(model, TORSO, Enum.Material.Leather)
		end
		setMaterial(model, LEGS, Enum.Material.Leather)
		facePaint(head, rng, factionColor)
		if look.Variant == "Bonnet" then
			warBonnet(head, factionColor)
		else
			local h = head.Size
			headband(head, pick(rng, { factionColor, rgb(170, 40, 36), rgb(64, 160, 160) }))
			feather(head, CFrame.new(0.1, h.Y * 0.55, h.Z * 0.45) * CFrame.Angles(math.rad(15), 0, math.rad(8)), h.Y * 0.9)
			if rng:NextNumber() < 0.5 then
				feather(head, CFrame.new(-0.15, h.Y * 0.5, h.Z * 0.45) * CFrame.Angles(math.rad(15), 0, math.rad(-14)), h.Y * 0.8)
			end
		end
		breastplate(torso)
		belt(lower, BUCKSKIN_DARK)
	elseif look.Variant == "Cowboy" then
		setMaterial(model, LEGS, Enum.Material.Fabric)
		cowboyHat(head, pick(rng, { rgb(150, 110, 70), rgb(120, 86, 56), rgb(196, 170, 128) }), rgb(80, 56, 40))
		if rng:NextNumber() < 0.7 then
			vest(torso, pick(rng, { rgb(96, 64, 42), rgb(70, 52, 40), rgb(128, 96, 64) }))
		end
		neckerchief(torso, pick(rng, { factionColor, rgb(170, 40, 36) }))
		belt(lower, rgb(90, 60, 40))
	else -- Farmer
		setMaterial(model, LEGS, Enum.Material.Fabric)
		strawHat(head)
		overalls(torso, lower)
	end
end

return NpcOutfits
