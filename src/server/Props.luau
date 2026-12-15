--[[
	Props: the place owner's fences, hay wagon and hay bales (store models in
	ReplicatedStorage > Assets, see Shared/Assets), used by the map's scenery
	(MapBuilder) and the player bases (BaseModels).

	  PicketFence  "fence 3-post lightwood picket"  Settlers
	  DarkFence    "fence 5-post darkwood"          Outlaws, barn paddocks
	  StickFence   "stick fence"                    Braves
	  HayWagon     "wagon with hay bales"
	  HayBale      one bale, taken out of the hay wagon by Assets.Collect

	Every function quietly falls back to plain blocks (or nothing, for the
	wagon) when a model isn't in the place, so the game still builds.
	Numbers are in Config.Assets.Farm.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Parts = require(script.Parent.Parts)

local F = Config.Assets.Farm

local Props = {}

local WOOD = Color3.fromRGB(124, 86, 52)
local HAY = Color3.fromRGB(222, 190, 100)

export type Ground = (x: number, z: number) -> number

-- How a fence piece sits: its length along the run, and whether it has to be
-- turned a quarter so the run lies along its X axis. Measured once per model.
local fenceShape: { [string]: { Length: number, Quarter: boolean, Width: number } } = {}
local function shapeOf(name: string): { Length: number, Quarter: boolean, Width: number }?
	local known = fenceShape[name]
	if known then
		return known
	end
	local copy = Assets.Clone(name)
	if not copy then
		return nil
	end
	local size = Assets.Size(copy)
	copy:Destroy()
	local quarter = size.Z > size.X
	known = {
		Length = math.max(size.X, size.Z),
		Width = math.min(size.X, size.Z),
		Quarter = quarter,
	}
	fenceShape[name] = known
	return known
end

-- Length of one piece of that fence (studs), or the fallback rail length.
function Props.FenceLength(name: string): number
	local shape = shapeOf(name)
	return if shape then shape.Length else F.FallbackLength
end

local function flags(model: Instance)
	Assets.SetFlags(model, { Anchored = true, CanCollide = true, CanTouch = false })
end

-- One fence piece centred on `mid` (on the ground), running along `dir`.
local function piece(parent: Instance, name: string, mid: Vector3, dir: Vector3)
	dir = Vector3.new(dir.X, 0, dir.Z)
	if dir.Magnitude < 1e-3 then
		dir = Vector3.xAxis
	end
	dir = dir.Unit
	local frame = CFrame.fromMatrix(mid, dir, Vector3.yAxis)
	local shape = shapeOf(name)
	local copy = shape and Assets.Clone(name)
	if shape and copy then
		-- (Config.Assets.Models[name].Sink already pushes it into the ground a little)
		copy:PivotTo(frame * (if shape.Quarter then CFrame.Angles(0, math.pi / 2, 0) else CFrame.identity))
		flags(copy)
		copy.Parent = parent
		return
	end
	-- fallback: a post and a rail
	local length = F.FallbackLength
	Parts.Post(mid - dir * length / 2, 0.25, 4, { Name = "FencePost", Color = WOOD, Material = Enum.Material.Wood, Parent = parent })
	Parts.Block({
		Name = "FenceRail",
		Size = Vector3.new(length, 0.4, 0.25),
		CFrame = frame * CFrame.new(0, 2.8, 0),
		Color = WOOD,
		Material = Enum.Material.Wood,
		Parent = parent,
	})
end

-- A straight fence from `a` to `b` made of whole pieces laid end to end, each
-- standing on the ground at its middle. Returns the pieces' model.
function Props.FenceRun(parent: Instance, name: string, a: Vector3, b: Vector3, ground: Ground): Model
	local run = Instance.new("Model")
	run.Name = name .. "Run"
	local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local dist = flat.Magnitude
	local dir = if dist > 1e-3 then flat.Unit else Vector3.xAxis
	local step = Props.FenceLength(name) * (1 - F.Overlap)
	local n = math.max(1, math.floor(dist / step + 0.5))
	for i = 0, n - 1 do
		local m = Vector3.new(a.X, 0, a.Z) + dir * (step * (i + 0.5))
		piece(run, name, Vector3.new(m.X, ground(m.X, m.Z), m.Z), dir)
	end
	run.Parent = parent
	return run
end

-- A ring of fence pieces round `origin` (its Y is the ground), leaving a gap
-- `gate` studs wide at the front (-Z of origin). For the bases, where the
-- ground is the base's own level.
function Props.FenceRing(parent: Instance, name: string, origin: CFrame, radius: number, gate: number)
	local length = Props.FenceLength(name)
	local n = math.max(6, math.ceil(2 * math.pi * radius / (length * (1 - F.Overlap))))
	local chord = 2 * radius * math.sin(math.pi / n)
	for i = 0, n - 1 do
		local a = (i + 0.5) / n * math.pi * 2
		local x, z = math.sin(a) * radius * math.cos(math.pi / n), math.cos(a) * radius * math.cos(math.pi / n)
		-- the gap at the front (the camp faces -Z)
		if not (z < 0 and math.abs(x) < gate / 2 + chord / 2) then
			local mid = origin * CFrame.new(x, 0, z)
			local tangent = origin:VectorToWorldSpace(Vector3.new(math.cos(a), 0, -math.sin(a)))
			piece(parent, name, mid.Position, tangent)
		end
	end
end

-- One hay bale (the one from the place owner's wagon), sitting with its base at cf.
local function bale(parent: Instance, cf: CFrame)
	local copy = Assets.Clone("HayBale")
	if copy then
		copy:PivotTo(cf)
		flags(copy)
		copy.Parent = parent
		return
	end
	Parts.Block({
		Name = "HayBale",
		Size = Vector3.new(4, 3, 6),
		CFrame = cf * CFrame.new(0, 1.5, 0),
		Color = HAY,
		Material = Enum.Material.Fabric,
		Parent = parent,
	})
end

local measuredBale: Vector3? = nil
local function baleSize(): Vector3
	if not measuredBale then
		local copy = Assets.Clone("HayBale")
		measuredBale = if copy then Assets.Size(copy) else Vector3.new(4, 3, 6)
		if copy then
			copy:Destroy()
		end
	end
	return measuredBale :: Vector3
end

-- Hay bales at `pos` (on the ground): one on its own, a row of two, a stack
-- of three (two with one on top) or a stack of six (three, two, one).
function Props.HayStack(parent: Instance, pos: Vector3, rng: Random, count: number?): Model
	local stack = Instance.new("Model")
	stack.Name = "HayBales"
	local cf = CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	count = count or ({ 1, 1, 2, 3, 3, 6 })[rng:NextInteger(1, 6)]
	local rows = if count >= 6 then { 3, 2, 1 } elseif count >= 3 then { 2, 1 } elseif count == 2 then { 2 } else { 1 }
	local size = baleSize()
	local y = 0
	for _, inRow in rows do
		for i = 1, inRow do
			local x = (i - (inRow + 1) / 2) * size.X * 1.02
			bale(stack, cf * CFrame.new(x, y, 0) * CFrame.Angles(0, rng:NextNumber(-0.05, 0.05), 0))
		end
		y += size.Y * 0.98
	end
	stack.Parent = parent
	return stack
end

-- The place owner's wagon with its hay bales, standing at cf. Nil if it isn't in the place.
function Props.HayWagon(parent: Instance, cf: CFrame): Model?
	local copy = Assets.Clone("HayWagon")
	if not copy then
		return nil
	end
	copy:PivotTo(cf)
	flags(copy)
	copy.Parent = parent
	return copy
end

return Props
