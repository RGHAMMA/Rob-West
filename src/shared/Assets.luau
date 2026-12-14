--[[
	Assets: the store models Roy added in Studio (cactus, rocks, teepees, gun
	skins, animals...). One copy of each lives in ReplicatedStorage > Assets and
	the game clones it wherever it's needed. The folder belongs to the place
	file, not to Rojo, so Rojo never touches it.

	If a model is missing, the game falls back to the old placeholder blocks, so
	nothing breaks while an asset is being swapped.

	How each model sits (which way it faces, how big it is) is in Config.Assets.
	The names below are the ones the game looks for. Assets.Collect() (run from
	the Command Bar in edit mode) finds the models in Workspace under the names
	Roy gave them, strips any scripts and moves them into the folder.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Config)

local Assets = {}

Assets.FolderName = "Assets"

-- The name the game uses -> other names the model may have in the place.
Assets.Aliases = {
	Cactuses = { "Cactuses", "Cacti", "Cactus Group", "CactusGroup" },
	Campfire = { "Campfire", "Camp Fire", "CampFire" },
	Crates = { "Crates", "Crate" },
	DesertCactus = { "DesertCactus", "Desert Cactus" },
	HitchingPost = { "HitchingPost", "Hitching Post", "Hitch Post", "HitchPost" },
	DesertRock = { "DesertRock", "Desert Rock" },
	Deer = { "Deer" },
	DoubleBarrelShotgun = { "DoubleBarrelShotgun", "Double Barrel Shotgun", "Double-Barrel Shotgun", "Double Barreled Shotgun", "Double-Barreled Shotgun", "DoubleBarreledShotgun" },
	Dynamite = { "Dynamite" },
	LargeTeepee = { "LargeTeepee", "Large Teepee", "Large Tepee", "Large Tipi" },
	Revolver = { "Revolver" },
	OpenTeepee = { "OpenTeepee", "Open Teepee", "Open Tepee", "Open Tipi" },
	Shotgun = { "Shotgun" },
	SpikeCactus = { "SpikeCactus", "Spike Cactus", "Spiked Cactus" },
	SmallTeepee = { "SmallTeepee", "Small Teepee", "Small Tepee", "Small Tipi" },
	Teepee = { "Teepee", "Tepee", "Tipi", "Medium Teepee", "MediumTeepee" },
	WinchesterRepeater = { "WinchesterRepeater", "Winchester Repeater", "Winchester" },
	Buffalo = { "Buffalo", "Bison" },
	Horse = { "Horse" },
	Repeater = { "Repeater" },
	Tumbleweed = { "Tumbleweed", "Tumble Weed" },
	Pickaxe = { "Pickaxe", "Pick Axe", "PickAxe" },
	Wheat = { "Wheat" },
	-- trees (Roy keeps the originals in Workspace > ChoppableTrees)
	PrairieOak = { "PrairieOak", "Oak Tree Prairie", "OakTreePrairie", "Prairie Oak" },
	HugeOak = { "HugeOak", "Huge Oak Tree", "HugeOakTree" },
	BgTree = { "BgTree", "BG Tree" },
	FatSpruce = { "FatSpruce", "Fat Spruce" },
	TallSpruce = { "TallSpruce", "Tall Spruce" },
	MediumSpruce = { "MediumSpruce", "Medium Spruce" },
	ShortSpruce = { "ShortSpruce", "Short Spruce" },
	ShortTree = { "ShortTree", "Short Tree" },
	MediumTree = { "MediumTree", "Medium Tree" },
}
for i = 1, 6 do
	if i <= 5 then
		Assets.Aliases[`GreyPine{i}`] = { `GreyPine{i}`, `GreyPineF{i}`, `GreyPineTreeF{i}`, `GrayPineF{i}`, `GrayPineTreeF{i}`, `Grey Pine F{i}` }
	end
	Assets.Aliases[`RedPine{i}`] = { `RedPine{i}`, `RedPineF{i}`, `RedPineTreeF{i}`, `Red Pine F{i}` }
end
for i = 1, 5 do
	Assets.Aliases[`Birch{i}`] = { `Birch{i}`, `BirchTreePrairie{i}`, `BirchTree{i}`, `Birch Tree {i}` }
end

local function folder(): Instance?
	return ReplicatedStorage:FindFirstChild(Assets.FolderName)
end

-- The template, or nil if it isn't in the place.
function Assets.Get(name: string): Instance?
	local f = folder()
	return f and f:FindFirstChild(name)
end

function Assets.Has(name: string): boolean
	return Assets.Get(name) ~= nil
end

export type Spec = {
	Yaw: number?, -- degrees to turn the model so it faces -Z (forwards) once placed
	Pitch: number?, -- degrees, for models stored lying down
	Roll: number?,
	Scale: number?, -- size relative to the model as it is in the folder
	Length: number?, -- or: scale it so its longest side (after turning) is this many studs
	Sink: number?, -- studs pushed into the ground (hides gaps on slopes)
}

local function spec(name: string): Spec
	return (Config.Assets and Config.Assets.Models[name]) or {}
end

-- A fresh copy as a Model (a lone part gets wrapped in one), turned to face -Z
-- and scaled per Config.Assets, with its pivot at the middle of its base.
-- Scripts are never copied. Returns nil if the template is missing.
function Assets.Clone(name: string, extraScale: number?): Model?
	local template = Assets.Get(name)
	if not template then
		return nil
	end
	local copy = template:Clone()
	local model: Model
	if copy:IsA("Model") then
		model = copy
	else
		model = Instance.new("Model")
		copy.Parent = model
	end
	model.Name = name
	model.PrimaryPart = nil -- so the bounds below line up with the world axes
	for _, d in model:GetDescendants() do
		-- no scripts, and none of the saved animation data the rigs carry around
		if d:IsA("LuaSourceContainer") or d:IsA("KeyframeSequence") or (d:IsA("Folder") and d.Name == "InitialPoses") or (d:IsA("Model") and d.Name == "AnimSaves") then
			d:Destroy()
		end
	end

	local s = spec(name)
	-- turn it so it faces -Z
	local cf, size = model:GetBoundingBox()
	local turn = CFrame.Angles(math.rad(s.Pitch or 0), math.rad(s.Yaw or 0), math.rad(s.Roll or 0))
	model.WorldPivot = CFrame.new(cf.Position)
	model:PivotTo(CFrame.new(cf.Position) * turn)
	model.WorldPivot = CFrame.new(cf.Position) -- measure along the world axes from here on

	-- scale
	local scale = (s.Scale or 1) * (extraScale or 1)
	if s.Length then
		local _, turned = model:GetBoundingBox()
		local longest = math.max(turned.X, turned.Y, turned.Z)
		if longest > 0 then
			scale = s.Length / longest * (extraScale or 1)
		end
	end
	if math.abs(scale - 1) > 1e-3 then
		model:ScaleTo(model:GetScale() * scale)
	end

	-- pivot at the middle of the bottom of the (axis-aligned) bounds
	cf, size = model:GetBoundingBox()
	model.WorldPivot = CFrame.new(cf.Position - Vector3.new(0, size.Y / 2 - (s.Sink or 0), 0))
	model:PivotTo(CFrame.identity)
	return model
end

-- Sets the usual flags on every part of a copy.
export type PartFlags = {
	Anchored: boolean?,
	CanCollide: boolean?,
	CanQuery: boolean?,
	CanTouch: boolean?,
	CastShadow: boolean?,
	Massless: boolean?,
}
function Assets.SetFlags(model: Instance, flags: PartFlags)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			for k, v in flags :: any do
				(d :: any)[k] = v
			end
		end
	end
end

-- Welds the model to `root` (which stays put). Its parts become unanchored,
-- massless and don't collide. Parts moved by a Motor6D (a rig's legs, neck)
-- keep their joints and aren't welded, so they can still be animated.
function Assets.WeldTo(model: Instance, root: BasePart)
	local driven: { [BasePart]: boolean } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") then
			if d.Part1 then
				driven[d.Part1] = true
			end
		elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") or d:IsA("Constraint") then
			d:Destroy() -- the model's own welds would fight the new ones
		elseif d:IsA("Humanoid") or d:IsA("AnimationController") then
			d:Destroy() -- a Humanoid would try to walk the model about
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= root then
			d.Anchored = false
			d.CanCollide = false
			d.CanTouch = false
			d.Massless = true
			if not driven[d] then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = root
				weld.Part1 = d
				weld.Parent = d
			end
		end
	end
end

-- Size of a copy after Assets.Clone (axis-aligned).
function Assets.Size(model: Model): Vector3
	local _, size = model:GetBoundingBox()
	return size
end

---------------------------------------------------------------------------
-- Edit mode: gathering the models into the folder
---------------------------------------------------------------------------

local function lower(s: string): string
	return string.lower((string.gsub(s, "[%s%-_]", "")))
end

--[[
	Run in the Command Bar (edit mode):
	    require(game.ReplicatedStorage.Shared.Assets).Collect()
	Finds each model at the top of Workspace (or in Workspace > ChoppableTrees,
	for the trees) by any of its
	names, removes scripts inside it, renames it to the game's name and moves
	it into ReplicatedStorage > Assets. Prints what it did and what's missing.
]]
function Assets.Collect(quiet: boolean?)
	local target = folder()
	if not target then
		local f = Instance.new("Folder")
		f.Name = Assets.FolderName
		f.Parent = ReplicatedStorage
		target = f
	end
	assert(target)

	local lookup: { [string]: string } = {}
	for name, aliases in Assets.Aliases do
		lookup[lower(name)] = name
		for _, alias in aliases do
			lookup[lower(alias)] = name
		end
	end

	local candidates = Workspace:GetChildren()
	-- the tree models sit in Workspace > ChoppableTrees (some in folders)
	local trees = Workspace:FindFirstChild(Config.Lumber.CustomTreeFolder)
	if trees then
		for _, d in trees:GetDescendants() do
			if d:IsA("Model") and not d.Parent:IsA("Model") then
				table.insert(candidates, d)
			end
		end
	end

	local found: { [string]: boolean } = {}
	for _, inst in candidates do
		local name = lookup[lower(inst.Name)]
		if name and not found[name] and not target:FindFirstChild(name) and (inst:IsA("Model") or inst:IsA("BasePart") or inst:IsA("Tool")) then
			local removed = 0
			for _, d in inst:GetDescendants() do
				if d:IsA("LuaSourceContainer") then
					print(`[Assets] removed {d.ClassName} {d:GetFullName()}`)
					d:Destroy()
					removed += 1
				end
			end
			inst.Name = name
			inst.Parent = target
			found[name] = true
			print(`[Assets] {name} <- moved in ({removed} scripts removed)`)
		end
	end
	for name in Assets.Aliases do
		if not target:FindFirstChild(name) and not quiet then
			warn(`[Assets] {name} not found`)
		end
	end
	if not quiet or next(found) then
		print("[Assets] Done. Press Ctrl+S to save the place.")
	end
end

-- Called before the map is built: if the folder doesn't exist yet but the
-- models are still lying in Workspace, gather them first.
-- Also picks up models added later (the trees) if they're still in Workspace.
function Assets.EnsureCollected()
	Assets.Collect(folder() ~= nil)
end

return Assets
