--[[
	NpcGun: shared "shoot at this target" for non-player gunmen (bandits, ghost gang).
	Draws a tracer for everyone, checks line of sight, applies the usual rules
	(no fighting in town, defenders take less damage at home, nitro carriers go boom).
]]

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local NitroService = require(script.Parent.NitroService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local NpcGun = {}

local rng = Random.new()

-- Returns true if the shot hit.
function NpcGun.Shoot(shooter: Model, target: Model, targetPlayer: Player?, damage: number, range: number, spreadDegrees: number): boolean
	local head = shooter:FindFirstChild("Head") :: BasePart?
	local root = target:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = target:FindFirstChildOfClass("Humanoid")
	if not head or not root or not humanoid or humanoid.Health <= 0 then
		return false
	end
	if Zones.IsInTown(head.Position) or Zones.IsInTown(root.Position) then
		return false
	end
	local spread = math.rad(spreadDegrees)
	local direction = (CFrame.lookAt(head.Position, root.Position) * CFrame.Angles(rng:NextNumber(-spread, spread), rng:NextNumber(-spread, spread), 0)).LookVector
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { shooter }
	local result = Workspace:Raycast(head.Position, direction * range, params)
	local hitPos = if result then result.Position else head.Position + direction * range
	Remotes.Effect:FireAllClients("Tracer", "SixShooter", head.Position, hitPos)
	Remotes.Effect:FireAllClients("Swing", shooter, "SixShooter", "Shoot") -- recoil
	if not result or not result.Instance:IsDescendantOf(target) then
		return false
	end
	if targetPlayer then
		if NitroService.Get(targetPlayer) > 0 then
			NitroService.Detonate(targetPlayer, nil)
			return true
		end
		if Zones.GetZone(root.Position) == targetPlayer:GetAttribute("Faction") then
			damage *= (1 - Config.Balance.DefenderDamageReduction)
		end
	end
	humanoid:TakeDamage(damage)
	return true
end

return NpcGun
