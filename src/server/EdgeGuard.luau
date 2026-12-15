--[[
	EdgeGuard: the safety net behind the map's edge walls.

	The walls (MapBuilder) should stop anyone walking, riding or swimming off
	the map. In case anything ever gets past them (a fast horse clipping a
	corner, an admin flying over the top, a gap we haven't found), the server
	checks every player twice a second: anyone past the edge, or fallen
	under the map, is put straight back inside, a little in from the edge, on
	top of the ground or the water. Numbers in Config.Map.EdgeGuard.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Notify = require(script.Parent.Notify)

local EdgeGuard = {}

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include
rayParams.IgnoreWater = false -- land on top of the sea, not on its floor

-- True if this spot is past the map's edge (by more than the slack) or under the map.
function EdgeGuard.IsOutside(position: Vector3): boolean
	local G = Config.Map.EdgeGuard
	local b = Config.Map.Bounds
	local slack = G.Slack
	return position.X < b.MinX - slack
		or position.X > b.MaxX + slack
		or position.Z < b.MinZ - slack
		or position.Z > b.MaxZ + slack
		or position.Y < G.LowestY
end

-- The nearest safe spot inside the map: pulled in from the edge, on the ground or water.
function EdgeGuard.SafeSpot(position: Vector3): Vector3
	local G = Config.Map.EdgeGuard
	local b = Config.Map.Bounds
	local x = math.clamp(position.X, b.MinX + G.Inset, b.MaxX - G.Inset)
	local z = math.clamp(position.Z, b.MinZ + G.Inset, b.MaxZ - G.Inset)
	rayParams.FilterDescendantsInstances = { Workspace.Terrain }
	local hit = Workspace:Raycast(Vector3.new(x, 1000, z), Vector3.new(0, -1300, 0), rayParams)
	local y = if hit then hit.Position.Y else math.max(Landscape.HeightAt(x, z), Landscape.WaterLevel)
	return Vector3.new(x, y + 5, z)
end

local function check(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not root or not humanoid or humanoid.Health <= 0 then
		return
	end
	if not EdgeGuard.IsOutside(root.Position) then
		return
	end
	local spot = EdgeGuard.SafeSpot(root.Position)
	root.AssemblyLinearVelocity = Vector3.zero
	-- (a rider is welded to their horse, so the horse comes back too)
	character:PivotTo(CFrame.new(spot) * root.CFrame.Rotation)
	Notify.Send(player, "That's the edge of the map. You've been put back inside.")
end

function EdgeGuard.Init()
	task.spawn(function()
		while true do
			task.wait(Config.Map.EdgeGuard.CheckEvery)
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(check, player)
				if not ok then
					warn("[EdgeGuard]", err)
				end
			end
		end
	end)
end

return EdgeGuard
