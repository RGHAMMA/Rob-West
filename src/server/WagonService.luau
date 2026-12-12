--[[
	WagonService: gunpowder supply wagons that roll along the road between the
	Trading Post and the Outlaw Badlands (design doc sections 3 and 11).

	Anyone can hold "Raid wagon" on one to grab a crate of gunpowder.
	Each wagon carries a few crates; an empty wagon keeps rolling and leaves.
	A new wagon sets off every minute (max 2 on the road). They alternate:
	one heads out to the Badlands, the next heads back to town.
	No raiding inside the Trading Post.
]]

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)

local W = Config.Wagons

local WagonService = {}

-- Fired as (wagon: Model, arrivedWithCrates: number) when a wagon finishes its trip.
local arrivedEvent = Instance.new("BindableEvent")
WagonService.Arrived = arrivedEvent.Event
-- Fired as (wagon: Model) when a wagon sets off.
local departedEvent = Instance.new("BindableEvent")
WagonService.Departed = departedEvent.Event

local folder: Folder
local active = 0
local outbound = true

local function routeDirection(): Vector3
	local center = Config.Factions.Outlaws.Center
	return Vector3.new(center.X, 0, center.Z).Unit
end

local function buildWagon(cf: CFrame): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "SupplyWagon"
	local bed = Parts.Block({
		Name = "WagonBed",
		Size = Vector3.new(6, 1.5, 10),
		CFrame = cf * CFrame.new(0, 2.5, 0),
		Color = Color3.fromRGB(120, 82, 50),
		Material = Enum.Material.Wood,
		CanCollide = false,
		Parent = model,
	})
	-- canvas cover
	Parts.Block({
		Name = "Cover",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(9, 6, 6),
		CFrame = cf * CFrame.new(0, 3.5, 0.5) * CFrame.Angles(0, math.rad(90), 0),
		Color = Color3.fromRGB(235, 225, 200),
		Material = Enum.Material.Fabric,
		CanCollide = false,
		Parent = model,
	})
	for _, offset in { Vector3.new(3.3, 1.6, 3.5), Vector3.new(-3.3, 1.6, 3.5), Vector3.new(3.3, 1.6, -3.5), Vector3.new(-3.3, 1.6, -3.5) } do
		Parts.Block({
			Name = "Wheel",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.4, 3.2, 3.2),
			CFrame = cf * CFrame.new(offset),
			Color = Color3.fromRGB(70, 50, 30),
			CanCollide = false,
			Parent = model,
		})
	end
	-- the horse pulling it (simple block horse)
	Parts.Block({
		Name = "DraftHorse",
		Size = Vector3.new(2.4, 2.6, 5.5),
		CFrame = cf * CFrame.new(0, 4, -9),
		Color = Color3.fromRGB(100, 70, 45),
		Material = Enum.Material.Fabric,
		CanCollide = false,
		Parent = model,
	})
	model.PrimaryPart = bed
	return model, bed
end

local function launch()
	local dir = routeDirection()
	local from = dir * (if outbound then W.RouteStart else W.RouteEnd)
	local to = dir * (if outbound then W.RouteEnd else W.RouteStart)
	outbound = not outbound

	local travel = to - from
	local startCf = CFrame.lookAt(from, from + travel)
	local model, bed = buildWagon(startCf)
	local pivotStart = bed.CFrame -- the model moves by its wagon bed
	local label = Parts.Label(bed, "Gunpowder wagon", Color3.fromRGB(255, 220, 160), 90, 5)
	local crates = W.Crates
	model:SetAttribute("Crates", crates)

	local prompt = FilteredPrompt.Make(bed, "RaidPrompt", "Raid wagon", "Anyone", W.RaidHoldSeconds)
	prompt.MaxActivationDistance = 12
	prompt.ObjectText = `{crates} crates`
	prompt.Triggered:Connect(function(player)
		if crates <= 0 or not player:GetAttribute("Faction") then
			return
		end
		if Zones.IsInTown(bed.Position) then
			Notify.Send(player, "No raiding inside the Trading Post. Wait till it's out of town!", "error")
			return
		end
		crates -= 1
		model:SetAttribute("Crates", crates)
		Inventory.Add(player, "Gunpowder", W.GunpowderPerCrate)
		Notify.Send(player, `+{W.GunpowderPerCrate} Gunpowder from the wagon!`, "gain")
		prompt.ObjectText = `{crates} crate{if crates == 1 then "" else "s"}`
		if crates <= 0 then
			prompt:SetAttribute("Active", false)
			label.Enabled = false
		end
	end)

	model.Parent = folder
	active += 1
	departedEvent:Fire(model)

	task.spawn(function()
		local distance = travel.Magnitude
		local travelled = 0
		while travelled < distance and model.Parent do
			local dt = task.wait(0.1)
			travelled = math.min(distance, travelled + W.Speed * dt)
			model:PivotTo(pivotStart + travel.Unit * travelled)
		end
		arrivedEvent:Fire(model, crates)
		task.wait(1)
		model:Destroy()
		active -= 1
	end)
end

function WagonService.Init()
	folder = Instance.new("Folder")
	folder.Name = "SupplyWagons"
	folder.Parent = Workspace

	task.spawn(function()
		task.wait(5)
		while true do
			if active < W.MaxAtOnce then
				launch()
			end
			task.wait(W.SpawnEverySeconds)
		end
	end)
end

-- Admin console: sends a supply wagon out right now.
function WagonService.LaunchNow()
	launch()
end

-- For bounty jobs: wagons on the road right now.
function WagonService.GetActive(): { Model }
	return folder:GetChildren() :: { any }
end

return WagonService
