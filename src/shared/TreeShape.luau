--[[
	TreeShape: where a choppable tree's trunk stands and how thick it is.

	Trees that MapBuilder builds have a "Trunk" part made with Parts.Post: a
	cylinder stood upright, so its length is Size.X and its thickness Size.Y.

	Trees placed by hand in Studio (Workspace > ChoppableTrees, see
	LumberService) can be any model or mesh. For those the server measures the
	trunk once when the game starts and stores it on the tree as attributes:
	  TrunkBase   (Vector3) the bottom middle of the trunk
	  TrunkRadius (number)
	  TrunkHeight (number)
	Both the server and every player's computer read the trunk through here, so
	the "Chop tree" prompt, the reach check and the stump agree.
]]

local TreeShape = {}

-- (base, radius, height) of the tree's trunk.
function TreeShape.Trunk(tree: Model, trunk: BasePart): (Vector3, number, number)
	local base = tree:GetAttribute("TrunkBase")
	if typeof(base) == "Vector3" then
		local radius = tree:GetAttribute("TrunkRadius")
		local height = tree:GetAttribute("TrunkHeight")
		return base, if typeof(radius) == "number" then radius else 1, if typeof(height) == "number" then height else 10
	end
	return trunk.Position - Vector3.new(0, trunk.Size.X / 2, 0), trunk.Size.Y / 2, trunk.Size.X
end

-- The tagged tree Model a part belongs to (the part itself may sit a few levels down).
function TreeShape.TreeOf(part: Instance, isTree: (Model) -> boolean): Model?
	local node = part.Parent
	for _ = 1, 6 do
		if not node or node:IsA("Workspace") then
			return nil
		end
		if node:IsA("Model") and isTree(node) then
			return node
		end
		node = node.Parent
	end
	return nil
end

-- World-space box around a part, as (min, max).
local function partExtents(part: BasePart): (Vector3, Vector3)
	local cf, half = part.CFrame, part.Size / 2
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	local extent = Vector3.new(
		math.abs(r.X) * half.X + math.abs(u.X) * half.Y + math.abs(l.X) * half.Z,
		math.abs(r.Y) * half.X + math.abs(u.Y) * half.Y + math.abs(l.Y) * half.Z,
		math.abs(r.Z) * half.X + math.abs(u.Z) * half.Y + math.abs(l.Z) * half.Z
	)
	return cf.Position - extent, cf.Position + extent
end

local function boxOf(parts: { BasePart }): (Vector3, Vector3)
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, part in parts do
		local a, b = partExtents(part)
		lo, hi = lo:Min(a), hi:Max(b)
	end
	return lo, hi
end

-- Measure a tree model's trunk and store it as the attributes above. The
-- trunk is a part with "trunk" in its name if
-- there is one, otherwise the thinnest part that stands up from the bottom of
-- the tree. Every part is anchored so nothing falls off when the game starts.
function TreeShape.Measure(tree: Model, groundY: (number, number) -> number): boolean
	local parts: { BasePart } = {}
	local named: BasePart? = nil
	for _, d in tree:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
			d.Anchored = true
			if not named and string.find(string.lower(d.Name), "trunk") then
				named = d
			end
		end
	end
	if #parts == 0 then
		return false
	end
	local treeLo, treeHi = boxOf(parts)
	local treeHeight = treeHi.Y - treeLo.Y
	local trunk = named
	if not trunk then
		local bestWidth = math.huge
		for _, part in parts do
			local lo, hi = partExtents(part)
			local width = math.min(hi.X - lo.X, hi.Z - lo.Z)
			if lo.Y - treeLo.Y < 3 and hi.Y - lo.Y >= treeHeight * 0.25 and width < bestWidth then
				trunk, bestWidth = part, width
			end
		end
	end
	local lo, hi = treeLo, treeHi
	local radius
	if trunk then
		lo, hi = partExtents(trunk)
		radius = math.clamp(math.min(hi.X - lo.X, hi.Z - lo.Z) / 2, 0.5, 2)
	else
		radius = math.clamp(math.min(hi.X - lo.X, hi.Z - lo.Z) * 0.08, 0.6, 2)
	end
	local x, z = (lo.X + hi.X) / 2, (lo.Z + hi.Z) / 2
	-- Trees are often sunk a little into the ground: cut where the ground is.
	local bottom = treeLo.Y
	local ground = groundY(x, z)
	if ground > bottom and ground < treeHi.Y - 2 then
		bottom = ground
	end
	if not tree.PrimaryPart then
		tree.PrimaryPart = trunk or parts[1]
	end
	tree:SetAttribute("TreeKind", tree:GetAttribute("TreeKind") or "Custom")
	tree:SetAttribute("TrunkBase", Vector3.new(x, bottom, z))
	tree:SetAttribute("TrunkRadius", radius)
	tree:SetAttribute("TrunkHeight", math.max(treeHi.Y - bottom, 4))
	return true
end

return TreeShape

