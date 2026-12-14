--[[
	MapScreen: the "Map" button (or press M) and the full map of the frontier.

	The map is drawn from Shared/Landscape, the same layout MapBuilder builds the
	world from, so it stays right when the map changes: biomes (shaded by height),
	the river and spring, the railway, roads, faction home areas, town and every
	landmark. On top of that it shows you (an arrow pointing the way you face),
	your faction mates, and your base once you've seen it.

	Admins can click anywhere on the map to teleport there (uses "tpmap" on the server).
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Ui = require(script.Parent.Ui)

local player = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local MapScreen = {}

local TOGGLE_KEY = Enum.KeyCode.M
local MAP_PIXELS = 560 -- the map's longer side, before UIScale
local CELLS = 60 -- terrain squares along the map's longer side

-- The map's edges (the coastal map is taller than it is wide)
local BOUNDS = Config.Map.Bounds
local WORLD_W, WORLD_H = BOUNDS.MaxX - BOUNDS.MinX, BOUNDS.MaxZ - BOUNDS.MinZ
local LONGEST = math.max(WORLD_W, WORLD_H)
local MAP_W = math.floor(MAP_PIXELS * WORLD_W / LONGEST + 0.5)
local MAP_H = math.floor(MAP_PIXELS * WORLD_H / LONGEST + 0.5)
local MAP_SIZE = Vector2.new(MAP_W, MAP_H)
local COLS = math.max(1, math.floor(CELLS * WORLD_W / LONGEST + 0.5))
local ROWS = math.max(1, math.floor(CELLS * WORLD_H / LONGEST + 0.5))

local WATER = Color3.fromRGB(70, 130, 190)

local gui: ScreenGui
local panel: Frame
local mapFrame: Frame
local overlay: Frame
local youArrow: TextLabel
local footer: TextLabel
local baseMarker: TextLabel
local mateMarkers: { [Player]: Frame } = {}
local drawn = false
local updateConnection: RBXScriptConnection? = nil
local lastBasePosition: Vector3? = nil

---------------------------------------------------------------------------
-- World <-> map
---------------------------------------------------------------------------

-- 0..1 across the map (north / -Z at the top)
local function toMap(x: number, z: number): Vector2
	return Vector2.new((x - BOUNDS.MinX) / WORLD_W, (z - BOUNDS.MinZ) / WORLD_H)
end

local function toWorld(u: number, v: number): (number, number)
	return BOUNDS.MinX + u * WORLD_W, BOUNDS.MinZ + v * WORLD_H
end

local function studsToPixels(studs: number): number
	return studs / LONGEST * MAP_PIXELS
end

---------------------------------------------------------------------------
-- Drawing helpers (everything in pixels inside the map square)
---------------------------------------------------------------------------

local function line(parent: Instance, a: Vector2, b: Vector2, thickness: number, color: Color3, z: number)
	local pa, pb = a * MAP_SIZE, b * MAP_SIZE
	local mid = (pa + pb) / 2
	local delta = pb - pa
	Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(mid.X, mid.Y),
		Size = UDim2.fromOffset(delta.Magnitude + thickness * 0.6, thickness),
		Rotation = math.deg(math.atan2(delta.Y, delta.X)),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	})
end

local function polyline(parent: Instance, points: { Vector3 }, thickness: number, color: Color3, z: number, every: number?)
	local step = every or 1
	for i = 1, #points - 1, step do
		local a, b = points[i], points[math.min(#points, i + step)]
		line(parent, toMap(a.X, a.Z), toMap(b.X, b.Z), thickness, color, z)
	end
end

local function circle(parent: Instance, center: Vector2, radiusPx: number, color: Color3, transparency: number, z: number): Frame
	return Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(center.X, center.Y),
		Size = UDim2.fromOffset(radiusPx * 2, radiusPx * 2),
		BackgroundColor3 = color,
		BackgroundTransparency = transparency,
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	}, { Ui.new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
end

local function mapLabel(parent: Instance, center: Vector2, text: string, size: number, color: Color3, z: number, offsetY: number?): TextLabel
	return Ui.new("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(center.X, 0, center.Y, offsetY or 0),
		Size = UDim2.fromOffset(160, size + 4),
		BackgroundTransparency = 1,
		Font = Ui.Font,
		Text = text,
		TextSize = size,
		TextColor3 = color,
		TextStrokeTransparency = 0.35,
		TextStrokeColor3 = Color3.fromRGB(30, 20, 10),
		ZIndex = z,
		Parent = parent,
	})
end

---------------------------------------------------------------------------
-- Building the map picture (once, the first time it's opened)
---------------------------------------------------------------------------

local function shade(color: Color3, height: number, isSea: boolean?): Color3
	if isSea then
		-- deeper water is darker
		return color:Lerp(Color3.fromRGB(20, 50, 100), math.clamp((-height - 6) / 40, 0, 0.6))
	elseif height < 0 then
		return color:Lerp(WATER, 0.6)
	end
	-- high ground gets lighter and greyer, like snow-dusted rock
	local t = math.clamp(height / 160, 0, 1)
	return color:Lerp(Color3.fromRGB(215, 210, 205), t * 0.75)
end

local function drawTerrain()
	local cellW, cellH = MAP_W / COLS, MAP_H / ROWS
	local terrain = Ui.new("Frame", {
		Name = "Terrain",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 1,
		Parent = mapFrame,
	})
	for row = 0, ROWS - 1 do
		for col = 0, COLS - 1 do
			local x, z = toWorld((col + 0.5) / COLS, (row + 0.5) / ROWS)
			local biome = Landscape.Biomes[Landscape.BiomeAt(x, z)]
			local base = if biome then biome.MapColor or biome.Color else Color3.fromRGB(150, 160, 86)
			local color = shade(base, Landscape.HeightAt(x, z), biome and biome.IsSea)
			-- faction home areas are tinted in the faction's colour
			local faction = Landscape.FactionAt(x, z)
			if faction then
				color = color:Lerp(Config.Factions[faction].Color, 0.4)
			end
			Ui.new("Frame", {
				Position = UDim2.fromOffset(col * cellW, row * cellH),
				Size = UDim2.fromOffset(math.ceil(cellW), math.ceil(cellH)),
				BackgroundColor3 = color,
				BorderSizePixel = 0,
				ZIndex = 1,
				Parent = terrain,
			})
		end
		if row % 8 == 7 then
			task.wait() -- spread the work out so opening the map doesn't hitch
		end
	end
end

local function drawFeatures()
	local features = Ui.new("Frame", {
		Name = "Features",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = mapFrame,
	})

	-- Faction home areas are tinted into the terrain (drawTerrain)

	-- Roads and the wagon trail
	for _, road in Landscape.Roads do
		local color = if road.Name == "WagonTrail" then Color3.fromRGB(150, 120, 80) else Color3.fromRGB(196, 170, 120)
		line(features, toMap(road.A.X, road.A.Z), toMap(road.B.X, road.B.Z), 2, color, 3)
	end

	-- River and spring
	-- (the river widens as it flows, so each stretch is drawn at its own width)
	local riverPoints = Landscape.River.Points
	for i = 1, #riverPoints - 1 do
		local a, b = riverPoints[i], riverPoints[i + 1]
		local mid = (a + b) / 2
		line(features, toMap(a.X, a.Z), toMap(b.X, b.Z), math.max(3, studsToPixels(Landscape.RiverWidthAt(mid.X, mid.Z))), WATER, 4)
	end
	for _, c in Landscape.Lake.Circles do
		circle(features, toMap(c.X, c.Z), math.max(4, studsToPixels(c.Radius)), WATER, 0, 4)
	end
	-- creeks (coastal map)
	for _, creek in Landscape.Creeks do
		polyline(features, creek.Points, 2, WATER, 4, 2)
	end

	-- Railway: dark line with ties
	polyline(features, Landscape.Railway, 2, Color3.fromRGB(55, 40, 30), 5)
	for i = 1, #Landscape.Railway - 1, 3 do
		local a, b = Landscape.Railway[i], Landscape.Railway[i + 1]
		local along = Vector2.new(b.X - a.X, b.Z - a.Z)
		if along.Magnitude > 0 then
			local side = Vector2.new(-along.Y, along.X).Unit * 9
			line(features, toMap(a.X - side.X, a.Z - side.Y), toMap(a.X + side.X, a.Z + side.Y), 1.5, Color3.fromRGB(55, 40, 30), 5)
		end
	end

	-- Rocks, buttes and mesas
	for _, r in Landscape.Rocks do
		circle(features, toMap(r.X, r.Z), math.max(2.5, studsToPixels(r.Radius)), Color3.fromRGB(110, 60, 40), 0.05, 6)
	end

	-- Town
	local town = toMap(0, 0)
	circle(features, town, math.max(6, studsToPixels(Config.Map.TownRadius)), Color3.fromRGB(240, 220, 170), 0.1, 7)
	mapLabel(features, town, "Town", 15, Color3.new(1, 1, 1), 9, -16)
	-- other no-fighting zones (the coastal map's Port Landing)
	for _, zone in Config.Map.SafeZones do
		circle(features, toMap(zone.Center.X, zone.Center.Z), math.max(4, studsToPixels(zone.Radius)), Color3.fromRGB(240, 220, 170), 0.3, 7)
	end

	-- Faction names on top of their areas
	for _, name in Config.FactionOrder do
		local f = Config.Factions[name]
		mapLabel(features, toMap(f.Center.X, f.Center.Z), f.AreaName, 15, Color3.new(1, 1, 1), 9)
	end

	-- Landmarks
	for _, landmark in Landscape.Landmarks do
		local p = toMap(landmark.Position.X, landmark.Position.Z)
		if landmark.Region then
			local label = mapLabel(features, p, string.upper(landmark.Name), 12, Color3.fromRGB(255, 245, 225), 8)
			label.TextTransparency = 0.25
		else
			circle(features, p, 3, Color3.fromRGB(255, 240, 200), 0, 8)
			mapLabel(features, p, landmark.Name, 11, Color3.fromRGB(255, 240, 200), 8, 10)
		end
	end
end

---------------------------------------------------------------------------
-- Live markers: you, your faction mates, your base
---------------------------------------------------------------------------

local function rootOf(other: Player): BasePart?
	local character = other.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function findBase(): Vector3?
	local folder = Workspace:FindFirstChild("Bases")
	if folder then
		for _, model in folder:GetChildren() do
			if model:IsA("Model") and model:GetAttribute("OwnerUserId") == player.UserId then
				local spawnPoint = model:FindFirstChild("SpawnPoint", true)
				if spawnPoint and spawnPoint:IsA("BasePart") then
					return spawnPoint.Position
				end
				local ok, pivot = pcall(function()
					return model:GetPivot()
				end)
				if ok then
					return pivot.Position
				end
			end
		end
	end
	return nil
end

local function updateMarkers()
	local root = rootOf(player)
	if root then
		local p = toMap(root.Position.X, root.Position.Z)
		youArrow.Visible = true
		youArrow.Position = UDim2.fromScale(math.clamp(p.X, 0, 1), math.clamp(p.Y, 0, 1))
		local look = root.CFrame.LookVector
		youArrow.Rotation = math.deg(math.atan2(look.X, -look.Z))
		footer.Text = `You are in {Landscape.BiomeName(root.Position)}  ({math.floor(root.Position.X)}, {math.floor(root.Position.Z)})`
	else
		youArrow.Visible = false
		footer.Text = "You're not spawned in."
	end

	-- faction mates
	local faction = player:GetAttribute("Faction")
	local seen = {}
	for _, other in Players:GetPlayers() do
		local otherRoot = other ~= player and faction and other:GetAttribute("Faction") == faction and rootOf(other)
		if otherRoot then
			seen[other] = true
			local marker = mateMarkers[other]
			if not marker then
				marker = circle(overlay, Vector2.zero, 4, Config.Factions[faction] and Config.Factions[faction].Color or Color3.new(1, 1, 1), 0, 20)
				Ui.new("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 1, Parent = marker })
				mapLabel(marker, Vector2.new(0.5, 0.5), other.DisplayName, 11, Color3.new(1, 1, 1), 21, 11)
				mateMarkers[other] = marker
			end
			local p = toMap(otherRoot.Position.X, otherRoot.Position.Z)
			marker.Position = UDim2.fromScale(p.X, p.Y)
		end
	end
	for other, marker in mateMarkers do
		if not seen[other] then
			marker:Destroy()
			mateMarkers[other] = nil
		end
	end

	-- your base (remembered once it has streamed in near you)
	if (player:GetAttribute("BaseTier") or 0) <= 0 then
		lastBasePosition = nil
	else
		lastBasePosition = findBase() or lastBasePosition
	end
	if lastBasePosition then
		local p = toMap(lastBasePosition.X, lastBasePosition.Z)
		baseMarker.Position = UDim2.fromScale(p.X, p.Y)
		baseMarker.Visible = true
	else
		baseMarker.Visible = false
	end
end

---------------------------------------------------------------------------
-- Opening and closing
---------------------------------------------------------------------------

function MapScreen.IsOpen(): boolean
	return panel ~= nil and panel.Visible
end

function MapScreen.SetOpen(open: boolean)
	if not panel then
		return
	end
	panel.Visible = open
	if updateConnection then
		updateConnection:Disconnect()
		updateConnection = nil
	end
	if not open then
		return
	end
	if not drawn then
		drawn = true
		task.spawn(function()
			drawFeatures()
			drawTerrain()
		end)
	end
	local elapsed = 0
	updateMarkers()
	updateConnection = RunService.RenderStepped:Connect(function(dt)
		elapsed += dt
		if elapsed >= 0.1 then
			elapsed = 0
			updateMarkers()
		end
	end)
end

function MapScreen.Toggle()
	MapScreen.SetOpen(not MapScreen.IsOpen())
end

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function legendRow(parent: Instance, order: number, color: Color3, text: string, round: boolean?)
	local row = Ui.new("Frame", {
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		LayoutOrder = order,
		Parent = parent,
	})
	Ui.new("Frame", {
		Position = UDim2.fromOffset(0, 3),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = row,
	}, { Ui.new("UICorner", { CornerRadius = if round then UDim.new(1, 0) else UDim.new(0, 3) }) })
	Ui.Label({
		Position = UDim2.fromOffset(20, 0),
		Size = UDim2.new(1, -20, 1, 0),
		Text = text,
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 13,
		Parent = row,
	})
end

function MapScreen.Start()
	gui = Ui.ScreenGui("MapScreen", 6)

	local open = Ui.Button({
		Name = "MapButton",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0.42, -70), -- under Inventory (see Hud.StackY)
		Size = UDim2.fromOffset(130, 44),
		BackgroundColor3 = Color3.fromRGB(70, 90, 60),
		Text = if isTouch() then "Map" else "Map (M)",
		MaxTextSize = 16,
		Visible = false,
		Parent = gui,
	})

	panel = Ui.new("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(MAP_W + 200, MAP_H + 90),
		BackgroundColor3 = Ui.Colors.Panel,
		Visible = false,
		Active = true,
		Parent = gui,
	}, { Ui.Corner(16), Ui.Padding(12) })
	Ui.Label({
		Size = UDim2.new(1, -60, 0, 34),
		Text = "Map of the frontier",
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 26,
		Parent = panel,
	})
	local close = Ui.Button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(48, 38),
		BackgroundColor3 = Ui.Colors.Bad,
		Text = "X",
		Parent = panel,
	})

	mapFrame = Ui.new("Frame", {
		Name = "Map",
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.fromOffset(MAP_W, MAP_H),
		BackgroundColor3 = Color3.fromRGB(150, 160, 86),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Active = true,
		Parent = panel,
	}, { Ui.new("UIStroke", { Color = Color3.fromRGB(30, 20, 10), Thickness = 3 }) })

	overlay = Ui.new("Frame", {
		Name = "Markers",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 20,
		Parent = mapFrame,
	})
	baseMarker = Ui.new("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(60, 16),
		BackgroundTransparency = 1,
		Font = Ui.Font,
		Text = "★ Base",
		TextSize = 13,
		TextColor3 = Color3.fromRGB(255, 225, 90),
		TextStrokeTransparency = 0.2,
		ZIndex = 21,
		Visible = false,
		Parent = overlay,
	})
	youArrow = Ui.new("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBlack,
		Text = "▲",
		TextSize = 20,
		TextColor3 = Color3.fromRGB(255, 240, 60),
		TextStrokeTransparency = 0,
		ZIndex = 25,
		Visible = false,
		Parent = overlay,
	})

	-- Legend and compass on the right
	local side = Ui.new("Frame", {
		Position = UDim2.fromOffset(MAP_W + 14, 42),
		Size = UDim2.new(1, -(MAP_W + 14), 0, MAP_H),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		Ui.new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	Ui.Label({ Size = UDim2.new(1, 0, 0, 22), Text = "N  ↑", MaxTextSize = 18, LayoutOrder = 0, Parent = side })
	legendRow(side, 1, Color3.fromRGB(255, 240, 60), "You (arrow)", true)
	legendRow(side, 2, Color3.fromRGB(255, 225, 90), "Your base", true)
	legendRow(side, 3, Color3.new(1, 1, 1), "Faction mates", true)
	legendRow(side, 4, WATER, "River and spring")
	legendRow(side, 5, Color3.fromRGB(55, 40, 30), "Railway")
	legendRow(side, 6, Color3.fromRGB(196, 170, 120), "Roads")
	legendRow(side, 7, Color3.fromRGB(110, 60, 40), "Rocks and mesas", true)
	local order = 10
	for _, name in Config.FactionOrder do
		order += 1
		legendRow(side, order, Config.Factions[name].Color, Config.Factions[name].AreaName, true)
	end
	local biomeKeys = {}
	for key in Landscape.Biomes do
		table.insert(biomeKeys, key)
	end
	table.sort(biomeKeys)
	for _, key in biomeKeys do
		order += 1
		legendRow(side, order, Landscape.Biomes[key].Color, Landscape.Biomes[key].DisplayName)
	end
	local adminHint = Ui.Label({
		Size = UDim2.new(1, 0, 0, 40),
		Text = "Admin: click the map to teleport there",
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(220, 170, 255),
		MaxTextSize = 13,
		LayoutOrder = 200,
		Visible = player:GetAttribute("IsAdmin") == true,
		Parent = side,
	})
	player:GetAttributeChangedSignal("IsAdmin"):Connect(function()
		adminHint.Visible = player:GetAttribute("IsAdmin") == true
	end)

	footer = Ui.Label({
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 24),
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Ui.Colors.Muted,
		MaxTextSize = 16,
		Parent = panel,
	})

	-- Admin click-to-teleport
	mapFrame.InputBegan:Connect(function(inputObject)
		local kind = inputObject.UserInputType
		if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then
			return
		end
		if not player:GetAttribute("IsAdmin") then
			return
		end
		local remote = Remotes:FindFirstChild("AdminCommand")
		if not remote or not remote:IsA("RemoteFunction") then
			return
		end
		local rel = (Vector2.new(inputObject.Position.X, inputObject.Position.Y) - mapFrame.AbsolutePosition) / mapFrame.AbsoluteSize
		if rel.X < 0 or rel.X > 1 or rel.Y < 0 or rel.Y > 1 then
			return
		end
		local x, z = toWorld(rel.X, rel.Y)
		task.spawn(function()
			local ok, message = pcall(function()
				return remote:InvokeServer(string.format("tpmap %.1f %.1f", x, z))
			end)
			footer.Text = if ok then tostring(message or "") else "Couldn't reach the server."
		end)
	end)

	open.Activated:Connect(MapScreen.Toggle)
	close.Activated:Connect(function()
		MapScreen.SetOpen(false)
	end)

	local function refreshButton()
		open.Visible = player:GetAttribute("Faction") ~= nil
	end
	refreshButton()
	player:GetAttributeChangedSignal("Faction"):Connect(refreshButton)

	UserInputService.InputBegan:Connect(function(inputObject, processed)
		if processed or UserInputService:GetFocusedTextBox() then
			return
		end
		if inputObject.KeyCode == TOGGLE_KEY then
			MapScreen.Toggle()
		end
	end)
end

return MapScreen
