--[[
	NpcOutfits: faction looks for the bots, built from simple parts welded to
	an R15 character (no catalog items needed).

	  Outlaws:  Outlaw (black leather, cowboy hat, crimson bandana, bandolier),
	            Duster (long black coat, flat hat), Desperado (sombrero, striped
	            serape, crossed bandoliers).
	  Warriors: buckskin, bone breastplates and face paint, with a feathered war
	            Bonnet, a feathered Headband, a Roach crest with armbands, or as a
	            Hunter in long buckskins with a fur mantle and quiver.
	  Settlers: Cowboy (hat, vest, neckerchief, jeans), Farmer (straw hat,
	            overalls), Prospector (slouch hat, beard, red flannel, suspenders),
	            Homesteader (sun bonnet, long dress and apron). Settler blue is
	            mixed into the shirts.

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
	-- Outlaws: "Outlaw", "Duster", "Desperado"
	-- Warriors: "Bonnet", "Headband", "Roach", "Hunter"
	-- Settlers: "Cowboy", "Farmer", "Prospector", "Homesteader"
	Variant: string,
	Skin: Color3,
	Shirt: Color3,
	Arms: Color3,
	Legs: Color3,
}

-- Each bot gets one of its faction's outfits at random.
NpcOutfits.Variants = {
	Outlaws = { "Outlaw", "Outlaw", "Duster", "Desperado" },
	Warriors = { "Bonnet", "Headband", "Roach", "Hunter" },
	Settlers = { "Cowboy", "Farmer", "Prospector", "Homesteader" },
}

function NpcOutfits.Describe(faction: string, rng: Random, description: HumanoidDescription, variant: string?): Look
	local factionColor = Config.Factions[faction] and Config.Factions[faction].Color or rgb(120, 100, 80)
	local variants = NpcOutfits.Variants[faction] or NpcOutfits.Variants.Settlers
	variant = variant or pick(rng, variants)
	local look: Look
	if faction == "Outlaws" then
		local skin = pick(rng, SKIN.Default)
		look = {
			Faction = faction,
			Variant = variant :: string,
			Skin = skin,
			Shirt = BLACK_LEATHER,
			Arms = if rng:NextNumber() < 0.6 then BLACK_LEATHER else skin, -- leather coat or rolled sleeves
			Legs = pick(rng, { rgb(36, 32, 30), DARK_LEATHER, rgb(54, 48, 44) }),
		}
		if variant == "Duster" then
			look.Shirt = pick(rng, { rgb(60, 56, 54), rgb(120, 34, 34), rgb(84, 76, 66) }) -- waistcoat/shirt under the coat
			look.Arms = BLACK_LEATHER -- coat sleeves
		elseif variant == "Desperado" then
			look.Shirt = pick(rng, { rgb(214, 200, 170), rgb(70, 62, 56) })
			look.Arms = look.Shirt
			look.Legs = pick(rng, { rgb(36, 32, 30), rgb(96, 70, 48) })
		end
	elseif faction == "Warriors" then
		local skin = pick(rng, SKIN.Warriors)
		look = {
			Faction = faction,
			Variant = variant :: string,
			Skin = skin,
			Shirt = if rng:NextNumber() < 0.5 then BUCKSKIN else skin, -- buckskin shirt or bare chest
			Arms = skin,
			Legs = pick(rng, { BUCKSKIN_DARK, BUCKSKIN, rgb(128, 92, 60) }),
		}
		if variant == "Hunter" then
			look.Shirt = BUCKSKIN
			look.Arms = BUCKSKIN -- long buckskin sleeves for the hunt
		end
	else
		local skin = pick(rng, SKIN.Default)
		local shirt = pick(rng, { factionColor, factionColor, rgb(160, 52, 46), rgb(222, 208, 176), rgb(118, 140, 96) })
		look = {
			Faction = faction,
			Variant = variant :: string,
			Skin = skin,
			Shirt = shirt,
			Arms = shirt, -- long sleeves
			Legs = if variant == "Farmer" then DENIM else pick(rng, { DENIM, rgb(110, 84, 60), rgb(84, 70, 58) }),
		}
		if variant == "Prospector" then
			look.Shirt = pick(rng, { rgb(170, 52, 44), rgb(150, 60, 50) }) -- red flannel
			look.Arms = look.Shirt
			look.Legs = pick(rng, { rgb(110, 92, 70), rgb(92, 80, 64) })
		elseif variant == "Homesteader" then
			look.Shirt = pick(rng, { factionColor, rgb(120, 70, 90), rgb(90, 110, 80), rgb(200, 180, 150) })
			look.Arms = look.Shirt
			look.Legs = look.Shirt -- long dress
		end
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

-- A long coat: panels hanging from the shoulders past the knees.
local function duster(torso: BasePart, lower: BasePart, color: Color3)
	local t = torso.Size
	for _, side in { -1, 1 } do
		attach(torso, "Duster", Vector3.new(t.X * 0.3, t.Y * 1.05, 0.12), CFrame.new(side * t.X * 0.37, 0, -t.Z / 2 - 0.06), color, Enum.Material.Leather)
		attach(torso, "DusterSide", Vector3.new(0.12, t.Y * 1.05, t.Z * 1.05), CFrame.new(side * (t.X / 2 + 0.06), 0, 0), color, Enum.Material.Leather)
		attach(lower, "DusterTail", Vector3.new(t.X * 0.5, 2.3, 0.12), CFrame.new(side * t.X * 0.27, -1.0, -lower.Size.Z / 2 - 0.1), color, Enum.Material.Leather)
	end
	attach(torso, "DusterBack", Vector3.new(t.X * 1.05, t.Y * 1.05, 0.12), CFrame.new(0, 0, t.Z / 2 + 0.06), color, Enum.Material.Leather)
	attach(lower, "DusterBackTail", Vector3.new(t.X * 1.05, 2.3, 0.12), CFrame.new(0, -1.0, lower.Size.Z / 2 + 0.1), color, Enum.Material.Leather)
	attach(torso, "Collar", Vector3.new(t.X * 0.9, 0.3, t.Z * 1.1), CFrame.new(0, t.Y / 2 + 0.05, 0.05), color, Enum.Material.Leather)
end

-- A low flat-crowned hat with a wide stiff brim.
local function flatHat(head: BasePart, color: Color3)
	local h = head.Size
	local top = h.Y / 2
	disc(head, "HatBrim", h.X * 2.1, 0.1, CFrame.new(0, top - 0.02, 0), color, Enum.Material.Leather)
	attach(head, "HatCrown", Vector3.new(h.Y * 0.4, h.X * 0.95, h.X * 0.95), CFrame.new(0, top + h.Y * 0.18, 0) * CFrame.Angles(0, 0, math.rad(90)), color, Enum.Material.Leather, Enum.PartType.Cylinder)
end

-- A tall sombrero with a very wide brim.
local function sombrero(head: BasePart, color: Color3, bandColor: Color3)
	local h = head.Size
	local top = h.Y / 2
	disc(head, "HatBrim", h.X * 3.0, 0.12, CFrame.new(0, top - 0.02, 0), color, Enum.Material.Fabric)
	for _, side in { -1, 1 } do
		attach(head, "HatBrimCurl", Vector3.new(0.12, 0.35, h.Z * 1.8), CFrame.new(side * h.X * 1.45, top + 0.12, 0) * CFrame.Angles(0, 0, math.rad(side * -30)), color, Enum.Material.Fabric)
	end
	attach(head, "HatCrown", Vector3.new(h.Y * 0.9, h.X * 0.9, h.X * 0.9), CFrame.new(0, top + h.Y * 0.42, 0) * CFrame.Angles(0, 0, math.rad(90)), color, Enum.Material.Fabric, Enum.PartType.Cylinder)
	attach(head, "HatBand", Vector3.new(0.18, h.X * 0.92, h.X * 0.92), CFrame.new(0, top + h.Y * 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), bandColor, Enum.Material.Fabric, Enum.PartType.Cylinder)
end

-- A striped blanket over one shoulder.
local function serape(torso: BasePart, color: Color3)
	local t = torso.Size
	local stripes = { color, rgb(230, 210, 160), color, rgb(40, 34, 30) }
	for i, c in stripes do
		attach(torso, "Serape", Vector3.new(0.3, t.Y * 1.3, t.Z * 1.12), CFrame.Angles(0, 0, math.rad(40)) * CFrame.new((i - 2.5) * 0.3, 0, 0), c, Enum.Material.Fabric)
	end
end

-- A crossed pair of bandoliers.
local function crossedBandoliers(torso: BasePart)
	bandolier(torso)
	local t = torso.Size
	attach(torso, "Bandolier", Vector3.new(0.32, t.Y * 1.25, t.Z * 1.1), CFrame.Angles(0, 0, math.rad(35)), DARK_LEATHER, Enum.Material.Leather)
end

-- A Plains-style roach headpiece: a crest of stiff red and black hair along the top of the head.
local function roach(head: BasePart, accent: Color3)
	local h = head.Size
	for i = 0, 6 do
		local z = h.Z * (-0.35 + i * 0.12)
		local height = h.Y * (0.35 + 0.08 * (3 - math.abs(i - 3)))
		attach(head, "Roach", Vector3.new(0.14, height, 0.2), CFrame.new(-0.05, h.Y / 2 + height / 2 - 0.05, z), accent, Enum.Material.Fabric)
		attach(head, "Roach", Vector3.new(0.14, height * 0.8, 0.2), CFrame.new(0.07, h.Y / 2 + height * 0.4 - 0.05, z), rgb(30, 26, 26), Enum.Material.Fabric)
	end
	feather(head, CFrame.new(0, h.Y * 0.95, -h.Z * 0.1) * CFrame.Angles(math.rad(20), 0, 0), h.Y * 0.7)
end

-- Beaded bands around the upper arms.
local function armbands(model: Model, color: Color3)
	for _, name in { "LeftUpperArm", "RightUpperArm" } do
		local arm = model:FindFirstChild(name) :: BasePart?
		if arm then
			attach(arm, "Armband", Vector3.new(arm.Size.X * 1.1, 0.2, arm.Size.Z * 1.1), CFrame.new(0, arm.Size.Y * 0.2, 0), color, Enum.Material.Fabric)
		end
	end
end

-- A fur mantle over the shoulders and a quiver on the back.
local function hunterGear(torso: BasePart)
	local t = torso.Size
	local fur = rgb(96, 72, 52)
	attach(torso, "Mantle", Vector3.new(t.X * 1.12, t.Y * 0.35, t.Z * 1.2), CFrame.new(0, t.Y * 0.38, 0), fur, Enum.Material.Fabric)
	attach(torso, "Quiver", Vector3.new(0.5, t.Y * 1.1, 0.5), CFrame.new(t.X * 0.15, t.Y * 0.15, t.Z / 2 + 0.3) * CFrame.Angles(0, 0, math.rad(-20)), BUCKSKIN_DARK, Enum.Material.Leather, Enum.PartType.Block)
	for i = -1, 1 do
		attach(torso, "Arrow", Vector3.new(0.06, 0.7, 0.06), CFrame.new(t.X * 0.15 + i * 0.12 + 0.25, t.Y * 0.75, t.Z / 2 + 0.3) * CFrame.Angles(0, 0, math.rad(-20)), rgb(236, 230, 220), Enum.Material.Fabric)
	end
end

-- A floppy, battered slouch hat.
local function slouchHat(head: BasePart, color: Color3)
	local h = head.Size
	local top = h.Y / 2
	disc(head, "HatBrim", h.X * 1.9, 0.1, CFrame.new(0, top - 0.08, 0) * CFrame.Angles(math.rad(10), 0, math.rad(6)), color, Enum.Material.Fabric)
	attach(head, "HatCrown", Vector3.new(h.X * 0.95, h.Y * 0.55, h.Z * 0.95), CFrame.new(0, top + h.Y * 0.22, 0) * CFrame.Angles(math.rad(-6), 0, math.rad(5)), color, Enum.Material.Fabric)
end

local function beard(head: BasePart, color: Color3)
	local h = head.Size
	attach(head, "Beard", Vector3.new(h.X * 0.85, h.Y * 0.5, h.Z * 0.4), CFrame.new(0, -h.Y * 0.32, -h.Z * 0.35), color, Enum.Material.Fabric)
	attach(head, "Moustache", Vector3.new(h.X * 0.6, h.Y * 0.1, 0.1), CFrame.new(0, -h.Y * 0.08, -h.Z * 0.52), color, Enum.Material.Fabric)
end

local function suspenders(torso: BasePart, color: Color3)
	local t = torso.Size
	for _, side in { -1, 1 } do
		attach(torso, "Suspender", Vector3.new(0.16, t.Y * 1.0, 0.08), CFrame.new(side * t.X * 0.24, 0, -t.Z / 2 - 0.04), color, Enum.Material.Leather)
		attach(torso, "SuspenderBack", Vector3.new(0.16, t.Y * 1.0, 0.08), CFrame.new(side * t.X * 0.12, 0, t.Z / 2 + 0.04) * CFrame.Angles(0, 0, math.rad(side * 15)), color, Enum.Material.Leather)
	end
end

-- Sun bonnet and a long skirt with an apron.
local function homesteader(head: BasePart, torso: BasePart, lower: BasePart, dress: Color3)
	local h = head.Size
	attach(head, "Bonnet", Vector3.new(h.X * 1.12, h.Y * 0.95, h.Z * 0.95), CFrame.new(0, h.Y * 0.12, h.Z * 0.12), dress:Lerp(rgb(240, 236, 224), 0.4), Enum.Material.Fabric)
	attach(head, "BonnetBrim", Vector3.new(h.X * 1.25, h.Y * 1.05, 0.12), CFrame.new(0, h.Y * 0.12, -h.Z * 0.38), dress:Lerp(rgb(240, 236, 224), 0.4), Enum.Material.Fabric)
	local l = lower.Size
	attach(lower, "Skirt", Vector3.new(l.X * 1.25, 3.0, l.Z * 1.6), CFrame.new(0, -1.35, 0), dress, Enum.Material.Fabric)
	attach(lower, "Apron", Vector3.new(l.X * 0.9, 2.6, 0.1), CFrame.new(0, -1.15, -l.Z * 0.82), rgb(238, 232, 218), Enum.Material.Fabric)
	local t = torso.Size
	attach(torso, "ApronBib", Vector3.new(t.X * 0.5, t.Y * 0.5, 0.1), CFrame.new(0, -t.Y * 0.2, -t.Z / 2 - 0.04), rgb(238, 232, 218), Enum.Material.Fabric)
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

	if look.Variant == "Duster" then
		setMaterial(model, ARMS, Enum.Material.Leather)
		setMaterial(model, LEGS, Enum.Material.Leather)
		flatHat(head, pick(rng, { rgb(24, 22, 22), rgb(40, 34, 30) }))
		duster(torso, lower, pick(rng, { rgb(30, 27, 26), rgb(58, 44, 34) }))
		belt(lower, DARK_LEATHER)
		if rng:NextNumber() < 0.5 then
			bandana(head, factionColor)
		end
	elseif look.Variant == "Desperado" then
		setMaterial(model, LEGS, Enum.Material.Leather)
		sombrero(head, pick(rng, { rgb(40, 34, 30), rgb(150, 120, 80) }), factionColor)
		serape(torso, factionColor)
		crossedBandoliers(torso)
		belt(lower, DARK_LEATHER)
	elseif look.Variant == "Roach" then
		setMaterial(model, LEGS, Enum.Material.Leather)
		facePaint(head, rng, factionColor)
		roach(head, rgb(170, 40, 36))
		armbands(model, factionColor)
		breastplate(torso)
		belt(lower, BUCKSKIN_DARK)
	elseif look.Variant == "Hunter" then
		setMaterial(model, TORSO, Enum.Material.Leather)
		setMaterial(model, ARMS, Enum.Material.Leather)
		setMaterial(model, LEGS, Enum.Material.Leather)
		local h = head.Size
		headband(head, pick(rng, { factionColor, rgb(64, 160, 160) }))
		feather(head, CFrame.new(0.1, h.Y * 0.55, h.Z * 0.45) * CFrame.Angles(math.rad(15), 0, math.rad(8)), h.Y * 0.8)
		hunterGear(torso)
		belt(lower, BUCKSKIN_DARK)
	elseif look.Variant == "Prospector" then
		slouchHat(head, pick(rng, { rgb(110, 92, 70), rgb(80, 70, 60) }))
		beard(head, pick(rng, { rgb(120, 110, 100), rgb(80, 56, 40), rgb(170, 160, 150) }))
		suspenders(torso, rgb(70, 52, 40))
		belt(lower, rgb(90, 60, 40))
	elseif look.Variant == "Homesteader" then
		homesteader(head, torso, lower, look.Shirt)
	elseif look.Variant == "Outlaw" then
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

---------------------------------------------------------------------------
-- Hired miner (PropertyService): stands at your mine.
--   Tier 1 (mining pit): battered slouch hat, grey beard, red flannel,
--     suspenders, dusty neck rag, patched canvas trousers.
--   Tier 2 (mine shaft): a leather miner's cap with a lit lamp on the front,
--     a canvas work coat, leather gloves, knee pads and a tool belt.
---------------------------------------------------------------------------

local function minerHelmet(head: BasePart)
	local h = head.Size
	local top = h.Y / 2
	local leather = rgb(92, 64, 40)
	attach(head, "HelmetDome", Vector3.new(h.Y * 0.62, h.X * 1.05, h.X * 1.05), CFrame.new(0, top + h.Y * 0.12, 0) * CFrame.Angles(0, 0, math.rad(90)), leather, Enum.Material.Leather, Enum.PartType.Cylinder)
	attach(head, "HelmetTop", Vector3.one * h.X * 1.02, CFrame.new(0, top + h.Y * 0.3, 0), leather, Enum.Material.Leather, Enum.PartType.Ball)
	disc(head, "HelmetBrim", h.X * 1.35, 0.1, CFrame.new(0, top - 0.12, -0.12), leather:Lerp(Color3.new(0, 0, 0), 0.2), Enum.Material.Leather)
	attach(head, "LampMount", Vector3.new(0.3, 0.4, 0.12), CFrame.new(0, top + h.Y * 0.2, -h.Z * 0.55), BRASS, Enum.Material.Metal)
	local lamp = attach(head, "Lamp", Vector3.new(0.35, 0.3, 0.3), CFrame.new(0, top + h.Y * 0.22, -h.Z * 0.66) * CFrame.Angles(0, math.rad(90), 0), BRASS, Enum.Material.Metal, Enum.PartType.Cylinder)
	local lens = attach(head, "LampLens", Vector3.new(0.05, 0.26, 0.26), CFrame.new(0, top + h.Y * 0.22, -h.Z * 0.66 - 0.18) * CFrame.Angles(0, math.rad(90), 0), rgb(255, 230, 150), Enum.Material.Neon, Enum.PartType.Cylinder)
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Left
	light.Color = rgb(255, 220, 150)
	light.Range = 18
	light.Brightness = 2
	light.Parent = lens
	return lamp
end

local function workCoat(model: Model, torso: BasePart, lower: BasePart, color: Color3)
	local t = torso.Size
	for _, side in { -1, 1 } do
		attach(torso, "CoatFront", Vector3.new(t.X * 0.42, t.Y * 1.02, 0.12), CFrame.new(side * t.X * 0.29, 0, -t.Z / 2 - 0.05), color, Enum.Material.Fabric)
		attach(torso, "CoatPocket", Vector3.new(t.X * 0.22, t.Y * 0.2, 0.08), CFrame.new(side * t.X * 0.27, -t.Y * 0.25, -t.Z / 2 - 0.13), color:Lerp(Color3.new(0, 0, 0), 0.15), Enum.Material.Fabric)
	end
	attach(torso, "CoatBack", Vector3.new(t.X * 1.04, t.Y * 1.02, 0.12), CFrame.new(0, 0, t.Z / 2 + 0.05), color, Enum.Material.Fabric)
	local l = lower.Size
	attach(lower, "CoatSkirt", Vector3.new(l.X * 1.1, l.Y * 0.9, l.Z * 1.12), CFrame.new(0, -l.Y * 0.1, 0), color, Enum.Material.Fabric)
	for _, name in { "LeftUpperArm", "RightUpperArm" } do
		local arm = model:FindFirstChild(name) :: BasePart?
		if arm then
			arm.Color = color
			arm.Material = Enum.Material.Fabric
		end
	end
end

local function gloves(model: Model, color: Color3)
	for _, name in { "LeftHand", "RightHand" } do
		local hand = model:FindFirstChild(name) :: BasePart?
		if hand then
			attach(hand, "Glove", hand.Size * 1.12, CFrame.new(), color, Enum.Material.Leather)
		end
	end
end

local function kneePads(model: Model, color: Color3)
	for _, name in { "LeftLowerLeg", "RightLowerLeg" } do
		local leg = model:FindFirstChild(name) :: BasePart?
		if leg then
			local s = leg.Size
			attach(leg, "KneePad", Vector3.new(s.X * 0.9, s.Y * 0.35, 0.15), CFrame.new(0, s.Y * 0.3, -s.Z / 2 - 0.06), color, Enum.Material.Leather)
		end
	end
end

local function toolBelt(lower: BasePart)
	local l = lower.Size
	attach(lower, "ToolBelt", Vector3.new(l.X * 1.12, 0.3, l.Z * 1.14), CFrame.new(0, l.Y * 0.28, 0), rgb(70, 48, 30), Enum.Material.Leather)
	attach(lower, "Pouch", Vector3.new(0.45, 0.5, 0.3), CFrame.new(-l.X * 0.45, l.Y * 0.05, -l.Z * 0.45), rgb(90, 62, 38), Enum.Material.Leather)
	attach(lower, "HammerHandle", Vector3.new(0.12, 0.8, 0.12), CFrame.new(l.X * 0.5, 0, -l.Z * 0.2), rgb(120, 86, 52), Enum.Material.Wood)
	attach(lower, "HammerHead", Vector3.new(0.4, 0.16, 0.16), CFrame.new(l.X * 0.5, 0.38, -l.Z * 0.2), rgb(90, 90, 95), Enum.Material.Metal)
end

-- Body colours for a miner. Call before the model is built.
function NpcOutfits.DescribeMiner(rng: Random, description: HumanoidDescription, tier: number): Look
	local skin = pick(rng, SKIN.Default)
	local look: Look = {
		Faction = "Settlers",
		Variant = if tier >= 2 then "Miner2" else "Miner",
		Skin = skin,
		Shirt = pick(rng, { rgb(170, 52, 44), rgb(150, 60, 50), rgb(120, 70, 50) }), -- flannel
		Arms = rgb(170, 52, 44),
		Legs = pick(rng, { rgb(120, 104, 80), rgb(96, 84, 66) }), -- dusty canvas
	}
	look.Arms = look.Shirt
	description.HeadColor = look.Skin
	description.TorsoColor = look.Shirt
	description.LeftArmColor = look.Arms
	description.RightArmColor = look.Arms
	description.LeftLegColor = look.Legs
	description.RightLegColor = look.Legs
	return look
end

-- Puts the miner's outfit on (tier 2 is the upgraded kit), with a pickaxe on the shoulder.
function NpcOutfits.DressMiner(model: Model, tier: number, rng: Random)
	local head = model:FindFirstChild("Head") :: BasePart?
	local torso = model:FindFirstChild("UpperTorso") :: BasePart?
	local lower = model:FindFirstChild("LowerTorso") :: BasePart?
	if not head or not torso or not lower then
		return
	end
	local dust = rgb(150, 132, 104)
	beard(head, pick(rng, { rgb(120, 110, 100), rgb(80, 56, 40), rgb(170, 160, 150) }))
	if tier >= 2 then
		minerHelmet(head)
		workCoat(model, torso, lower, pick(rng, { rgb(150, 128, 88), rgb(128, 112, 80) }))
		gloves(model, rgb(84, 58, 36))
		kneePads(model, rgb(60, 42, 28))
		toolBelt(lower)
		neckerchief(torso, rgb(60, 80, 130))
	else
		slouchHat(head, pick(rng, { rgb(110, 92, 70), rgb(80, 70, 60) }))
		suspenders(torso, rgb(70, 52, 40))
		neckerchief(torso, dust)
		belt(lower, rgb(90, 60, 40))
		-- a patch on one knee
		local leg = model:FindFirstChild("RightUpperLeg") :: BasePart?
		if leg then
			attach(leg, "Patch", Vector3.new(leg.Size.X * 0.6, leg.Size.Y * 0.35, 0.08), CFrame.new(0, -leg.Size.Y * 0.25, -leg.Size.Z / 2 - 0.03), rgb(140, 110, 70), Enum.Material.Fabric)
		end
	end
	-- pickaxe resting on the right shoulder
	local t = torso.Size
	local handle = attach(torso, "PickaxeHandle", Vector3.new(0.18, 3.2, 0.18), CFrame.new(t.X * 0.42, t.Y * 0.55, t.Z * 0.3) * CFrame.Angles(math.rad(-60), 0, math.rad(-12)), rgb(120, 86, 52), Enum.Material.Wood)
	attach(handle, "PickaxeHead", Vector3.new(0.22, 0.22, 2.2), CFrame.new(0, 1.55, 0), rgb(96, 96, 104), Enum.Material.Metal)
end

-- A toll booth keeper: an Outlaw outfit (the booth is an Outlaw racket).
function NpcOutfits.DescribeKeeper(rng: Random, description: HumanoidDescription): Look
	return NpcOutfits.Describe("Outlaws", rng, description, "Outlaw")
end

return NpcOutfits
