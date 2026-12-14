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

return TreeShape
