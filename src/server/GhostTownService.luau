--[[
	GhostTownService: an abandoned ghost town and mine in the far corner of
	no-man's-land (design doc section 11). Optional and dangerous.

	A tough gang of ghost outlaws haunts it. Clear them out and the strongbox
	in the mine can be opened: it always holds resources, and sometimes the
	rare Ghost Lantern cosmetic. The gang (and the strongbox) come back a few
	minutes later.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local BanditService = require(script.Parent.BanditService)
local CosmeticService = require(script.Parent.CosmeticService)

local GT = Config.GhostTown

local GhostTownService = {}

local rng = Random.new()

local function center(): Vector3
	return Landscape.SurfaceAt(GT.Position) -- its level ground (up on the land on the coastal map)
end

local function buildTown(folder: Folder)
	local c = center()
	local grey = Color3.fromRGB(110, 100, 90)
	-- crooked old buildings around a dusty street
	for i = 1, 6 do
		local side = if i % 2 == 0 then 1 else -1
		local along = (math.ceil(i / 2) - 2) * 22
		local size = Vector3.new(rng:NextNumber(12, 16), rng:NextNumber(10, 16), rng:NextNumber(10, 14))
		local pos = c + Vector3.new(side * 20, size.Y / 2 - 0.5, along)
		Parts.Block({
			Name = "OldBuilding",
			Size = size,
			CFrame = CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(-0.1, 0.1), math.rad(rng:NextNumber(-4, 4))),
			Color = grey:Lerp(Color3.fromRGB(70, 60, 55), rng:NextNumber()),
			Material = Enum.Material.WoodPlanks,
			Parent = folder,
		})
	end
	-- the mine: a rock hill with a dark entrance
	local minePos = c + Vector3.new(0, 0, -50)
	Parts.Block({
		Name = "MineHill",
		Size = Vector3.new(40, 20, 20),
		CFrame = CFrame.new(minePos + Vector3.new(0, 10, -8)),
		Color = Color3.fromRGB(120, 90, 70),
		Material = Enum.Material.Slate,
		Parent = folder,
	})
	for _, x in { -5, 5 } do
		Parts.Block({
			Name = "MineBeam",
			Size = Vector3.new(1, 10, 1),
			Position = minePos + Vector3.new(x, 5, 2.5),
			Color = Color3.fromRGB(80, 55, 35),
			Material = Enum.Material.Wood,
			Parent = folder,
		})
	end
	Parts.Block({
		Name = "MineBeamTop",
		Size = Vector3.new(12, 1, 1),
		Position = minePos + Vector3.new(0, 10.5, 2.5),
		Color = Color3.fromRGB(80, 55, 35),
		Material = Enum.Material.Wood,
		Parent = folder,
	})
	local sign = Parts.Post(c + Vector3.new(0, 0, 60), 0.4, 8, { Name = "GhostTownSign", Color = grey, Parent = folder })
	Parts.Label(sign, "Ghost Town (danger!)", Color3.fromRGB(170, 255, 210), 250, 5)

	-- strongbox just inside the mine entrance
	local box = Parts.Block({
		Name = "Strongbox",
		Size = Vector3.new(3, 2.5, 2.5),
		Position = minePos + Vector3.new(0, 1.25, 4.5),
		Color = Color3.fromRGB(70, 60, 45),
		Material = Enum.Material.Metal,
		Parent = folder,
	})
	return box
end

function GhostTownService.Init()
	local folder = Instance.new("Folder")
	folder.Name = "GhostTown"
	folder.Parent = Workspace
	local box = buildTown(folder)

	local camp = BanditService.AddCamp({
		Name = "Ghost Town",
		Position = center(),
		Count = GT.GhostOutlaws,
		Health = GT.Health,
		Damage = GT.Damage,
		Look = "Ghost",
		BuildScenery = false,
	})

	local opened = false
	local prompt = FilteredPrompt.Make(box, "StrongboxPrompt", "Open strongbox", "Anyone", 3)
	prompt.ObjectText = "Clear the ghost outlaws first"
	prompt.Triggered:Connect(function(player)
		if not player:GetAttribute("Faction") then
			return
		end
		if not BanditService.IsCleared(camp) then
			Notify.Send(player, "The ghost outlaws are still guarding it!", "error")
			return
		end
		if opened then
			Notify.Send(player, "Someone already emptied it. It refills when the ghosts come back.", "error")
			return
		end
		opened = true
		prompt.ObjectText = "Empty"
		for resource, amount in GT.StrongboxReward do
			Inventory.Add(player, resource, amount)
		end
		if rng:NextNumber() < GT.CosmeticChance and CosmeticService.Give(player, "GhostLantern") then
			Notify.Send(player, "RARE FIND: the Ghost Lantern! It's yours to keep.", "gain")
		else
			Notify.Send(player, `The strongbox had {Inventory.CostText(GT.StrongboxReward)}.`, "gain")
		end
	end)

	-- the box refills when the ghost gang comes back
	BanditService.CampCleared:Connect(function(name)
		if name == "Ghost Town" then
			prompt.ObjectText = "Ready to open!"
			task.delay(Config.Bandits.RespawnSeconds, function()
				opened = false
				prompt.ObjectText = "Clear the ghost outlaws first"
			end)
		end
	end)
end

return GhostTownService
