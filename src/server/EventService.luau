--[[
	EventService: weekly events in no-man's-land (design doc section 11).

	Each week features one event (Gold Rush, then Stampede, then Dust Storm,
	then round again). During that week the event happens every 20 minutes
	and lasts 5 minutes. In Studio it comes much sooner; set
	Config.Events.ForceEvent to pick which one you get.

	  Gold Rush:  gold counts double, and extra rich gold rocks appear in
	              no-man's-land while it lasts.
	  Stampede:   buffalo herds charge across no-man's-land. They hurt anyone
	              they run into, and give meat and hides if you bring one down.
	  Dust Storm: thick dust cuts how far everyone can see.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Parts = require(script.Parent.Parts)
local Notify = require(script.Parent.Notify)
local ResourceService = require(script.Parent.ResourceService)

local E = Config.Events

local EventService = {}

local rng = Random.new()
local folder: Folder
local isStudio = RunService:IsStudio()

local function notifyAll(text: string)
	for _, player in Players:GetPlayers() do
		Notify.Send(player, text, "event")
	end
end

-- Which event this week is about
local function eventOfTheWeek(): string
	if E.ForceEvent then
		return E.ForceEvent
	end
	local week = math.floor(os.time() / (7 * 24 * 60 * 60))
	return E.Rotation[(week % #E.Rotation) + 1]
end

-- A random spot in open no-man's-land (not in town, a faction area or on the railway)
local function randomNoMansLandPoint(): Vector3
	local half = Config.Map.GroundSize / 2 - 40
	for _ = 1, 30 do
		local p = Vector3.new(rng:NextNumber(-half, half), 0, rng:NextNumber(-half, half))
		if Zones.GetZone(p) == "NoMansLand" and not Zones.IsInTown(p) and p.Magnitude > 120 and not Zones.IsNearTrack(p) and Zones.IsFlatGround(p, 10) then
			return p
		end
	end
	return Vector3.new(0, 0, 300)
end

---------------------------------------------------------------------------
-- Gold Rush
---------------------------------------------------------------------------

local function runGoldRush(duration: number)
	local rocks = {}
	for _ = 1, E.GoldRushRocks do
		table.insert(rocks, ResourceService.AddEventGoldRock(randomNoMansLandPoint()))
	end
	task.wait(duration)
	for _, rock in rocks do
		rock:Destroy()
	end
end

---------------------------------------------------------------------------
-- Stampede
---------------------------------------------------------------------------

local function buildBuffalo(cf: CFrame): Model
	local model = Instance.new("Model")
	model.Name = "StampedeBuffalo"
	local color = Color3.fromRGB(70, 50, 35)
	local body = Parts.Block({ Name = "Body", Size = Vector3.new(3.4, 3.4, 7.6), CFrame = cf * CFrame.new(0, 5.4, 0), Color = color, Material = Enum.Material.Fabric, Parent = model })
	Parts.Block({ Name = "Head", Size = Vector3.new(2.2, 2.7, 2.7), CFrame = cf * CFrame.new(0, 7.5, -4.8), Color = color, Material = Enum.Material.Fabric, CanCollide = false, Parent = model })
	for _, z in { -2.9, 2.9 } do
		Parts.Block({ Name = "Legs", Size = Vector3.new(3, 3.7, 1), CFrame = cf * CFrame.new(0, 1.9, z), Color = color:Lerp(Color3.new(), 0.3), CanCollide = false, Parent = model })
	end
	body.CanCollide = false
	model.PrimaryPart = body
	model:SetAttribute("Animal", "Buffalo")
	model:SetAttribute("AnimalHealth", 40)
	model:SetAttribute("AnimalMaxHealth", 40)
	model:SetAttribute("NoRespawn", true)
	return model
end

local function runOneStampede()
	-- charge along one of the stampede lanes across the buffalo prairie
	local lane = E.StampedeLanes[rng:NextInteger(1, #E.StampedeLanes)]
	local from, to = lane[1], lane[2]
	if rng:NextNumber() < 0.5 then
		from, to = to, from
	end
	local tangent = (to - from).Unit
	local across = Vector3.new(-tangent.Z, 0, tangent.X)
	local length = (to - from).Magnitude

	local herd = {}
	for i = 1, E.StampedeBuffalo do
		local offset = across * rng:NextNumber(-18, 18) - tangent * (i * 4)
		local start = from + offset
		local model = buildBuffalo(CFrame.lookAt(start, start + tangent))
		model.Parent = folder
		table.insert(herd, { Model = model, Start = model:GetPivot() })
	end
	-- (no announcement: the small event timer at the top left says it's on)

	local hitCooldown: { [Player]: number } = {}
	local travelled = 0
	while travelled < length + E.StampedeBuffalo * 4 do
		local dt = task.wait(0.1)
		travelled += E.StampedeSpeed * dt
		for _, b in herd do
			if b.Model.Parent then
				b.Model:PivotTo(b.Start + tangent * travelled)
				-- trample anyone in the way
				local pos = b.Model:GetPivot().Position
				for _, player in Players:GetPlayers() do
					local character = player.Character
					local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					if root and humanoid and humanoid.Health > 0 and (root.Position - pos).Magnitude < 6 then
						if os.clock() - (hitCooldown[player] or 0) > 1.5 then
							hitCooldown[player] = os.clock()
							humanoid:TakeDamage(E.StampedeDamage)
							Notify.Send(player, "Trampled by a buffalo!", "error")
						end
					end
				end
			end
		end
	end
	for _, b in herd do
		if b.Model.Parent then
			b.Model:Destroy()
		end
	end
end

local function runStampede(duration: number)
	local endAt = os.clock() + duration
	while os.clock() < endAt do
		task.spawn(runOneStampede)
		task.wait(math.min(E.StampedeEverySeconds, math.max(1, endAt - os.clock())))
	end
end

---------------------------------------------------------------------------
-- Dust Storm
---------------------------------------------------------------------------

local function runDustStorm(duration: number)
	local oldFogEnd, oldFogStart, oldFogColor = Lighting.FogEnd, Lighting.FogStart, Lighting.FogColor
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	local hadAtmosphere = atmosphere ~= nil
	if not atmosphere then
		atmosphere = Instance.new("Atmosphere")
		atmosphere.Density = 0
		atmosphere.Parent = Lighting
	end
	local atmo = atmosphere :: Atmosphere
	local oldDensity, oldHaze, oldColor = atmo.Density, atmo.Haze, atmo.Color

	Lighting.FogStart = 10
	Lighting.FogEnd = E.DustStormFogEnd
	Lighting.FogColor = Color3.fromRGB(190, 150, 100)
	atmo.Density = 0.6
	atmo.Haze = 3
	atmo.Color = Color3.fromRGB(200, 160, 110)

	task.wait(duration)

	Lighting.FogStart, Lighting.FogEnd, Lighting.FogColor = oldFogStart, oldFogEnd, oldFogColor
	if hadAtmosphere then
		atmo.Density, atmo.Haze, atmo.Color = oldDensity, oldHaze, oldColor
	else
		atmo:Destroy()
	end
end

---------------------------------------------------------------------------

local RUNNERS = {
	GoldRush = runGoldRush,
	Stampede = runStampede,
	DustStorm = runDustStorm,
}

-- Admin console: starts an event right now (if none is running).
function EventService.StartNow(name: string): (boolean, string)
	local info = E.Info[name]
	local runner = RUNNERS[name]
	if not info or not runner then
		return false, `No event called {name}.`
	end
	if Workspace:GetAttribute("EventActive") then
		return false, "An event is already running."
	end
	local isStudioRun = isStudio
	local duration = if isStudioRun then E.StudioDurationSeconds else E.DurationSeconds
	local oldName, oldAt = Workspace:GetAttribute("Event"), Workspace:GetAttribute("EventAt")
	task.spawn(function()
		Workspace:SetAttribute("Event", name)
		Workspace:SetAttribute("EventActive", true)
		Workspace:SetAttribute("EventAt", Workspace:GetServerTimeNow() + duration)
		if not info.Quiet then notifyAll(`{info.DisplayName}! {info.Text}`) end
		runner(duration)
		Workspace:SetAttribute("EventActive", false)
		Workspace:SetAttribute("Event", oldName)
		Workspace:SetAttribute("EventAt", oldAt)
		if not info.Quiet then notifyAll(`The {info.DisplayName} is over.`) end
	end)
	return true, `{info.DisplayName} started.`
end

function EventService.Init()
	folder = Instance.new("Folder")
	folder.Name = "Events"
	folder.Parent = Workspace

	local interval = if isStudio then E.StudioIntervalSeconds else E.IntervalSeconds
	local duration = if isStudio then E.StudioDurationSeconds else E.DurationSeconds
	local firstWait = if isStudio then E.StudioFirstSeconds else interval

	task.spawn(function()
		local waitFor = firstWait
		while true do
			local name = eventOfTheWeek()
			Workspace:SetAttribute("Event", name)
			Workspace:SetAttribute("EventActive", false)
			Workspace:SetAttribute("EventAt", Workspace:GetServerTimeNow() + waitFor)
			task.wait(waitFor)

			name = eventOfTheWeek()
			local info = E.Info[name]
			local runner = RUNNERS[name]
			while Workspace:GetAttribute("EventActive") do -- one started from the admin console
				task.wait(1)
			end
			if info and runner then
				Workspace:SetAttribute("Event", name)
				Workspace:SetAttribute("EventActive", true)
				Workspace:SetAttribute("EventAt", Workspace:GetServerTimeNow() + duration)
				if not info.Quiet then notifyAll(`{info.DisplayName}! {info.Text}`) end
				runner(duration)
				Workspace:SetAttribute("EventActive", false)
				if not info.Quiet then notifyAll(`The {info.DisplayName} is over.`) end
			end
			waitFor = math.max(10, interval - duration)
		end
	end)
end

return EventService
