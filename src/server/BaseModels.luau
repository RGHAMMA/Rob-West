--[[
	BaseModels: the look of a player's base at each tier (placeholder blocks).

	Warriors use the place owner's teepee models instead of the block tipis: a small
	teepee at tier 2, the medium teepee at tier 4, the open teepee at tier 6 and
	the large lodge at tier 8 (Config.Assets.Models sets their sizes).

	Tier 1  shelter, bedroll, campfire and a small strongbox (the stash)
	Tier 2  lean-to roof with a storage chest under it, cooking rack
	Tier 3+ a dwelling behind the camp that grows with each tier
	Tier 4+ a supply box (upkeep)
	Tier 6+ a barn or second lodge
	Tier 6+ Settlers: a stack of hay bales
	Tier 7+ a fence around the camp (the place owner's picket, stick or darkwood fence, Server/Props)
	Tier 8  a faction banner

	Layout around the origin (it faces the player who placed it, so -Z is the
	front): campfire at the front, the lean-to on +X, the dwelling behind (+Z),
	the dirt processor spot on -X (DirtProcessorService), the Warriors' corral
	in front (HorseService).

	BaseModels.Build returns the parts other code hangs prompts and labels on.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Parts = require(script.Parent.Parts)
local Props = require(script.Parent.Props)

local B = Config.Bases

local BaseModels = {}

export type Built = {
	Marker: BasePart, -- spawn point marker, carries the name label
	Stash: BasePart, -- strongbox or chest
	Supply: BasePart?, -- supply box (tier 4 up)
	Core: BasePart, -- invisible, middle of the camp: dynamite, loot and repair prompts
}

local LOOKS = {
	Settlers = {
		Color = Color3.fromRGB(230, 220, 195),
		Material = Enum.Material.Fabric,
		Wall = Color3.fromRGB(150, 110, 70),
		WallMaterial = Enum.Material.WoodPlanks,
		Roof = Color3.fromRGB(95, 70, 50),
		RoofMaterial = Enum.Material.WoodPlanks,
	},
	Warriors = {
		Color = Color3.fromRGB(110, 125, 70),
		Material = Enum.Material.Grass,
		Wall = Color3.fromRGB(196, 160, 112),
		WallMaterial = Enum.Material.Fabric,
		Roof = Color3.fromRGB(150, 110, 70),
		RoofMaterial = Enum.Material.Fabric,
	},
	Outlaws = {
		Color = Color3.fromRGB(140, 120, 90),
		Material = Enum.Material.Fabric,
		Wall = Color3.fromRGB(120, 85, 60),
		WallMaterial = Enum.Material.WoodPlanks,
		Roof = Color3.fromRGB(90, 80, 75),
		RoofMaterial = Enum.Material.CorrodedMetal,
	},
}

local WOOD = Color3.fromRGB(100, 70, 45)

local function block(model: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, collide: boolean?): BasePart
	return Parts.Block({
		Name = name,
		Size = size,
		CFrame = cf,
		Color = color,
		Material = material,
		CanCollide = if collide == nil then true else collide,
		Parent = model,
	})
end

-- An A-frame shelter: two slanted panels meeting at the top.
local function aFrame(model: Instance, origin: CFrame, halfWidth: number, height: number, depth: number, color: Color3, material: Enum.Material)
	local slope = math.sqrt(halfWidth * halfWidth + height * height)
	local angle = math.atan2(height, halfWidth)
	for _, side in { -1, 1 } do
		block(
			model,
			"TentPanel",
			Vector3.new(slope, 0.25, depth),
			origin * CFrame.new(side * halfWidth / 2, height / 2, 0) * CFrame.Angles(0, 0, -side * angle),
			color,
			material
		)
	end
end

-- A copy of one of the place owner's store models standing at cf (nil if it isn't in the place).
local function asset(model: Instance, name: string, cf: CFrame): Model?
	local copy = Assets.Clone(name)
	if not copy then
		return nil
	end
	copy:PivotTo(cf)
	Assets.SetFlags(copy, { Anchored = true, CanTouch = false })
	copy.Parent = model
	return copy
end
BaseModels.Asset = asset

local function campfire(model: Instance, cf: CFrame)
	if asset(model, "Campfire", cf) then
		return
	end
	local pit = Parts.Block({
		Name = "Campfire",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 3, 3),
		CFrame = cf * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(60, 55, 50),
		Material = Enum.Material.Slate,
		Parent = model,
	})
	local fire = Instance.new("Fire")
	fire.Size = 4
	fire.Heat = 6
	fire.Parent = pit
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 170, 80)
	light.Range = 14
	light.Parent = pit
end

-- A cabin or lodge: four walls with a doorway at the front (-Z) and a pitched roof.
-- cf is the centre of its floor.
local function dwelling(model: Instance, cf: CFrame, width: number, depth: number, height: number, look)
	local t = 0.5
	local door = 4
	-- back and sides
	block(model, "Wall", Vector3.new(width, height, t), cf * CFrame.new(0, height / 2, depth / 2), look.Wall, look.WallMaterial)
	for _, side in { -1, 1 } do
		block(model, "Wall", Vector3.new(t, height, depth), cf * CFrame.new(side * width / 2, height / 2, 0), look.Wall, look.WallMaterial)
	end
	-- front, either side of the doorway, and a lintel over it
	local piece = (width - door) / 2
	for _, side in { -1, 1 } do
		block(model, "Wall", Vector3.new(piece, height, t), cf * CFrame.new(side * (door / 2 + piece / 2), height / 2, -depth / 2), look.Wall, look.WallMaterial)
	end
	block(model, "Wall", Vector3.new(door, height - 7, t), cf * CFrame.new(0, 7 + (height - 7) / 2, -depth / 2), look.Wall, look.WallMaterial)
	-- floor
	block(model, "Floor", Vector3.new(width, 0.3, depth), cf * CFrame.new(0, 0.15, 0), look.Wall:Lerp(Color3.new(0, 0, 0), 0.3), look.WallMaterial)
	-- pitched roof over the width
	local rise = width * 0.3
	local half = width / 2 + 0.8
	local slope = math.sqrt(half * half + rise * rise)
	local angle = math.atan2(rise, half)
	for _, side in { -1, 1 } do
		block(
			model,
			"Roof",
			Vector3.new(slope, 0.4, depth + 1.6),
			cf * CFrame.new(side * half / 2, height + rise / 2, 0) * CFrame.Angles(0, 0, -side * angle),
			look.Roof,
			look.RoofMaterial
		)
	end
end

-- A tipi: slanted hide panels around a ring, poles sticking out the top.
local function tipi(model: Instance, cf: CFrame, radius: number, height: number, look)
	local panels = 8
	local slope = math.sqrt(radius * radius + height * height)
	local lean = math.atan2(radius, height)
	local width = 2 * radius * math.tan(math.pi / panels) * 0.95
	for i = 0, panels - 1 do
		if i ~= 0 then -- gap at the front for the door
			local a = math.pi + i / panels * math.pi * 2
			local out = cf * CFrame.Angles(0, a, 0)
			block(model, "TipiPanel", Vector3.new(width, slope, 0.25), out * CFrame.new(0, height / 2, radius / 2) * CFrame.Angles(-lean, 0, 0), look.Wall, look.WallMaterial)
		end
	end
	for i = 0, 3 do
		local a = i / 4 * math.pi * 2
		Parts.Block({
			Name = "Pole",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(slope + 3, 0.25, 0.25),
			CFrame = cf * CFrame.Angles(0, a, 0) * CFrame.new(0, height / 2 + 1.2, radius / 2 - 1.2 * radius / height) * CFrame.Angles(-lean, 0, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color = WOOD,
			Material = Enum.Material.Wood,
			CanCollide = false,
			Parent = model,
		})
	end
end

local function fenceRing(model: Instance, origin: CFrame, radius: number, faction: string)
	-- The place owner's fences: picket (Settlers), stick (Braves), darkwood (Outlaws)
	local fence = Config.Assets.Farm.Fences[faction]
	if fence and Assets.Has(fence) then
		Props.FenceRing(model, fence, origin, radius, 12)
		return
	end
	local palisade = faction ~= "Settlers"
	local n = math.floor(2 * math.pi * radius / (if palisade then 1.6 else 6))
	for i = 0, n - 1 do
		local a = i / n * math.pi * 2
		-- leave the front open (the camp faces -Z)
		local x, z = math.sin(a) * radius, math.cos(a) * radius
		if not (z < 0 and math.abs(x) < 6) then
			if palisade then
				Parts.Post((origin * CFrame.new(x, 0, z)).Position, 0.75, 7, {
					Name = "Palisade",
					Color = WOOD,
					Material = Enum.Material.Wood,
					Parent = model,
				})
			else
				Parts.Post((origin * CFrame.new(x, 0, z)).Position, 0.25, 4, {
					Name = "FencePost",
					Color = WOOD,
					Material = Enum.Material.Wood,
					Parent = model,
				})
				local b = (i + 1) / n * math.pi * 2
				local x2, z2 = math.sin(b) * radius, math.cos(b) * radius
				if not (z2 < 0 and math.abs(x2) < 6) then
					local p1 = (origin * CFrame.new(x, 2.8, z)).Position
					local p2 = (origin * CFrame.new(x2, 2.8, z2)).Position
					block(model, "FenceRail", Vector3.new(0.25, 0.4, (p2 - p1).Magnitude), CFrame.lookAt((p1 + p2) / 2, p2), WOOD, Enum.Material.Wood)
				end
			end
		end
	end
end

local function banner(model: Instance, cf: CFrame, faction: string)
	Parts.Post(cf.Position, 0.2, 12, { Name = "BannerPole", Color = WOOD, Material = Enum.Material.Wood, Parent = model })
	block(model, "Banner", Vector3.new(0.15, 3, 4.5), cf * CFrame.new(0, 10, 2.4), Config.Factions[faction].Color, Enum.Material.Fabric, false)
end

-- Builds every part of a base at `tier` into `model` (which should be empty).
function BaseModels.Build(model: Model, origin: CFrame, faction: string, tier: number, ownerName: string): Built
	local look = LOOKS[faction] or LOOKS.Settlers

	-- Warriors' teepees (the place owner's models, Config.Bases.WarriorTeepees): each
	-- upgrade swaps in a bigger one (small, medium, open, the big lodge).
	local teepees = faction == "Warriors" and Assets.Has("SmallTeepee")

	-- Tier 1: shelter, bedroll, campfire
	if teepees and tier >= 2 then
		-- one teepee at a time, behind the camp with its door to the front
		local name = Config.Bases.WarriorTeepees[tier] or "SmallTeepee"
		local copy = asset(model, name, CFrame.identity)
		if copy then
			local _, size = copy:GetBoundingBox()
			copy:PivotTo(origin * CFrame.new(0, 0, 3 + size.Z / 2))
			if (Config.Assets.Models[name] or {}).WalkThrough then
				-- a single mesh can't have a doorway you can walk through, so its walls don't block
				Assets.SetFlags(copy, { CanCollide = false })
			end
		end
	elseif faction == "Outlaws" then
		block(model, "Tarp", Vector3.new(6, 0.25, 7), origin * CFrame.new(0, 2.2, 0) * CFrame.Angles(0, 0, math.rad(35)), look.Color, look.Material)
	else
		aFrame(model, origin, if faction == "Warriors" then 2.6 else 3, if faction == "Warriors" then 3.6 else 4.2, 7, look.Color, look.Material)
	end
	block(model, "Bedroll", Vector3.new(2.2, 0.5, 5), origin * CFrame.new(0, 0.25, 0), Color3.fromRGB(150, 50, 45), Enum.Material.Fabric, false)
	campfire(model, origin * CFrame.new(0, 0, -5))

	local marker = block(model, "SpawnPoint", Vector3.new(2, 0.2, 2), origin * CFrame.new(4, 0.1, -4), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, false)
	marker.Transparency = 1
	Parts.Label(marker, `{ownerName}'s {B.TierNames[faction][tier]}`, Config.Factions[faction].Color, 80, 7)

	local core = block(model, "BaseCore", Vector3.new(2, 2, 2), origin * CFrame.new(0, 2.5, -1), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, false)
	core.Transparency = 1
	core.CanQuery = false

	local stash: BasePart
	if tier >= 2 then
		-- Lean-to roof on posts beside the shelter, with the storage chest under it
		for _, x in { 5, 9 } do
			for _, z in { -2, 2 } do
				Parts.Post((origin * CFrame.new(x, 0, z)).Position, 0.25, 4.5, {
					Name = "Post",
					Color = WOOD,
					Material = Enum.Material.Wood,
					Parent = model,
				})
			end
		end
		block(model, "LeanToRoof", Vector3.new(6, 0.25, 6), origin * CFrame.new(7, 4.6, 0) * CFrame.Angles(0, 0, math.rad(12)), look.Color, look.Material)
		stash = block(model, "StorageChest", Vector3.new(3, 2, 2), origin * CFrame.new(7, 1, 0), Color3.fromRGB(110, 75, 40), Enum.Material.WoodPlanks)
		block(model, "CookingRack", Vector3.new(4, 0.25, 0.25), origin * CFrame.new(0, 3, -5), Color3.fromRGB(60, 45, 30), Enum.Material.Wood)
	else
		stash = block(model, "Strongbox", Vector3.new(1.8, 1.2, 1.2), origin * CFrame.new(7, 0.6, 0), Color3.fromRGB(110, 75, 40), Enum.Material.WoodPlanks)
	end

	-- Tier 3 up: a dwelling behind the camp that grows with each tier
	if tier >= 3 and not teepees then
		local size = ({ [3] = 8, [4] = 10, [5] = 12, [6] = 12, [7] = 14, [8] = 14 })[tier] or 14
		local height = ({ [3] = 8, [4] = 8, [5] = 9, [6] = 9, [7] = 10, [8] = 11 })[tier] or 10
		local at = origin * CFrame.new(0, 0, 4 + size / 2 + 1)
		if faction == "Warriors" then
			tipi(model, at, size / 2, height + size * 0.3, look)
		else
			dwelling(model, at, size, size, height, look)
		end
	end

	local supply: BasePart? = nil
	if tier >= 4 then
		supply = block(model, "SupplyBox", Vector3.new(2.4, 1.6, 1.6), origin * CFrame.new(-5, 0.8, -2), Color3.fromRGB(140, 100, 60), Enum.Material.WoodPlanks)
		block(model, "Firewood", Vector3.new(2.4, 0.6, 1.6), origin * CFrame.new(-5, 1.9, -2), Color3.fromRGB(120, 80, 45), Enum.Material.Wood, false)
	end

	-- Tier 6 up: a barn (Settlers), a second lodge (Warriors), a stable shed (Outlaws)
	if tier >= 6 and not teepees then
		local at = origin * CFrame.new(13, 0, 11)
		if faction == "Warriors" then
			tipi(model, at, 4, 9, look)
		else
			dwelling(model, at, 8, 9, 8, look)
		end
	end

	-- Settlers keep hay by the barn (tier 6 up)
	if tier >= 6 and faction == "Settlers" then
		Props.HayStack(model, (origin * CFrame.new(-11, 0, 13)).Position, Random.new(tier), 3)
	end

	-- Tier 7 up: a fence round the camp with the front open (the place owner's fences;
	-- a plain fence or palisade when they're not in the place)
	if tier >= 7 then
		fenceRing(model, origin, if teepees then 36 else 21, faction)
	end

	-- Tier 8: the faction's banner
	if tier >= 8 then
		banner(model, origin * CFrame.new(-6, 0, -7), faction)
	end

	return { Marker = marker, Stash = stash, Supply = supply, Core = core }
end

return BaseModels
