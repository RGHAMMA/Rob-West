--[[
	TownBuilder: builds the Trading Post town from the layout in Shared/Town.

	A western main street: a wide dirt street east to west, raised plank
	boardwalks, and false-front wooden buildings down both sides. Every
	building has real walls with door and window openings, a floor and a roof,
	so players can walk in. The saloon, general store, auction house and
	stable are furnished; the rest are empty shops with a counter and an
	"opening soon" sign, ready for trader NPCs.

	Called by MapBuilder (as part of the map), and by the admin console's
	"town" command to rebuild just the town.

	Things that do something (the pickaxe counter, the horse trader, the
	bounty board) are added by their own services at the spots named in
	Shared/Town, so they work the same whether the map was built now or saved
	in the place.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage.Shared.Config)
local Rules = require(ReplicatedStorage.Shared.Rules)
local Town = require(ReplicatedStorage.Shared.Town)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Parts = require(script.Parent.Parts)

local TownBuilder = {}

local WT = Town.WallThickness
local H = Town.StoreyHeight
local DOOR_W, DOOR_H = Town.DoorWidth, Town.DoorHeight

local WOOD = Color3.fromRGB(124, 86, 52)
local DARK_WOOD = Color3.fromRGB(78, 52, 32)
local POLISHED = Color3.fromRGB(104, 58, 34)
local FLOOR_WOOD = Color3.fromRGB(112, 80, 54)
local BOARDWALK = Color3.fromRGB(132, 98, 64)
local TRIM = Color3.fromRGB(226, 214, 186)
local ROOF = Color3.fromRGB(70, 60, 54)
local IRON = Color3.fromRGB(48, 46, 44)
local BRASS = Color3.fromRGB(196, 160, 72)
local GLASS = Color3.fromRGB(150, 176, 186)
local STRAW = Color3.fromRGB(212, 182, 104)
local DIRT = Color3.fromRGB(150, 115, 80)
local SIGN_BOARD = Color3.fromRGB(58, 40, 26)
local SIGN_TEXT = Color3.fromRGB(246, 226, 176)

local FACE_PLUS_X, FACE_MINUS_X, FACE_BACK = Town.FacePlusX, Town.FaceMinusX, Town.FaceBack
local ALONG_Z = CFrame.Angles(0, -math.pi / 2, 0) -- turns a part's X axis to run along the building's Z

local rng = Random.new(1876)

-- A copy of one of the place owner's store models standing at cf (nil if it isn't in the place).
local function asset(parent: Instance, name: string, cf: CFrame): Model?
	local copy = Assets.Clone(name)
	if not copy then
		return nil
	end
	copy:PivotTo(cf)
	Assets.SetFlags(copy, { Anchored = true, CanTouch = false })
	copy.Parent = parent
	return copy
end

-- A hitching post with its rail along cf's X (the place owner's model, or posts and a rail).
local function hitchingPost(parent: Instance, cf: CFrame, width: number)
	if asset(parent, "HitchingPost", cf) then
		return
	end
	for _, dx in { -width / 2, width / 2 } do
		Parts.Block({ Name = "HitchPost", Size = Vector3.new(0.5, 3.6, 0.5), CFrame = cf * CFrame.new(dx, 1.8, 0), Color = WOOD, Material = Enum.Material.Wood, Parent = parent })
	end
	Parts.Block({ Name = "HitchRail", Size = Vector3.new(width + 1, 0.35, 0.35), CFrame = cf * CFrame.new(0, 3.2, 0), Color = WOOD, Material = Enum.Material.Wood, CanCollide = false, Parent = parent })
end

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

-- A solid part.
local function solid(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	return Parts.Block({
		Name = name,
		Size = size,
		CFrame = cf,
		Color = color,
		Material = material or Enum.Material.WoodPlanks,
		Parent = parent,
	})
end

-- A decoration: you walk through it and it casts no shadow (cheap).
local function deco(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	return Parts.Block({
		Name = name,
		Size = size,
		CFrame = cf,
		Color = color,
		Material = material or Enum.Material.Wood,
		CanCollide = false,
		CastShadow = false,
		Parent = parent,
	})
end

-- An upright cylinder whose base is at baseCf.
local function cylinder(parent: Instance, name: string, baseCf: CFrame, diameter: number, height: number, color: Color3, material: Enum.Material?, collide: boolean?): BasePart
	return Parts.Make("Part", {
		Name = name,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(height, diameter, diameter),
		CFrame = baseCf * CFrame.new(0, height / 2, 0) * CFrame.Angles(0, 0, math.pi / 2),
		Color = color,
		Material = material or Enum.Material.Wood,
		CanCollide = collide == true,
		CastShadow = collide == true,
		Parent = parent,
	})
end

-- Text painted on a board. face is which side of the board shows it.
local function paint(board: BasePart, lines: { string }, color: Color3?, face: Enum.NormalId?, font: Enum.Font?)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Text"
	gui.Face = face or Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.6
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Vertical
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Parent = gui
	local count = #lines
	for i, line in lines do
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		-- the first line is the big one
		local share = if count == 1 then 0.86 elseif i == 1 then 0.6 else 0.36 / (count - 1)
		label.Size = UDim2.fromScale(0.94, share)
		label.Text = line
		label.TextScaled = true
		label.Font = font or (if i == 1 then Enum.Font.Fantasy else Enum.Font.Garamond)
		label.TextColor3 = color or SIGN_TEXT
		label.LayoutOrder = i
		label.Parent = gui
	end
	gui.Parent = board
end

-- A painted sign board (its Front face shows the text).
local function signBoard(parent: Instance, cf: CFrame, width: number, height: number, lines: { string }, boardColor: Color3?, textColor: Color3?): BasePart
	local board = deco(parent, "Sign", Vector3.new(width, height, 0.3), cf, boardColor or SIGN_BOARD, Enum.Material.Wood)
	paint(board, lines, textColor)
	return board
end

-- A hanging oil lantern that lights the room. cf is where the lantern hangs.
local function lantern(parent: Instance, cf: CFrame, range: number?, chain: number?)
	local glass = deco(parent, "Lantern", Vector3.new(0.8, 1.1, 0.8), cf, Color3.fromRGB(255, 206, 128), Enum.Material.Neon)
	glass.Transparency = 0.15
	deco(parent, "LanternCap", Vector3.new(1, 0.25, 1), cf * CFrame.new(0, 0.65, 0), IRON, Enum.Material.Metal)
	if chain and chain > 0 then
		deco(parent, "LanternChain", Vector3.new(0.12, chain, 0.12), cf * CFrame.new(0, 0.75 + chain / 2, 0), IRON, Enum.Material.Metal)
	end
	local light = Instance.new("PointLight")
	light.Range = range or 20
	light.Brightness = 1.3
	light.Color = Color3.fromRGB(255, 196, 130)
	light.Shadows = false
	light.Parent = glass
end

-- A chandelier: an iron ring of candles with one bright light.
local function chandelier(parent: Instance, cf: CFrame, chain: number)
	local ring = cylinder(parent, "Chandelier", cf, 4, 0.3, IRON, Enum.Material.Metal)
	for i = 0, 5 do
		local a = i * math.pi / 3
		local candle = cylinder(parent, "Candle", cf * CFrame.new(math.cos(a) * 1.8, 0.3, math.sin(a) * 1.8), 0.25, 0.6, Color3.fromRGB(240, 230, 200), Enum.Material.SmoothPlastic)
		candle.CanCollide = false
	end
	deco(parent, "ChandelierChain", Vector3.new(0.15, chain, 0.15), cf * CFrame.new(0, 0.3 + chain / 2, 0), IRON, Enum.Material.Metal)
	local light = Instance.new("PointLight")
	light.Range = 32
	light.Brightness = 1.6
	light.Color = Color3.fromRGB(255, 200, 140)
	light.Shadows = false
	light.Parent = ring
end

-- A chair you can sit on, facing the way cf looks.
local function chair(parent: Instance, cf: CFrame)
	local seat = Parts.Make("Seat", {
		Name = "Chair",
		Size = Vector3.new(1.8, 0.3, 1.8),
		CFrame = cf * CFrame.new(0, 1.75, 0),
		Color = WOOD,
		Material = Enum.Material.Wood,
		Parent = parent,
	})
	deco(parent, "ChairBack", Vector3.new(1.8, 2, 0.25), seat.CFrame * CFrame.new(0, 1.1, 0.8), WOOD)
	deco(parent, "ChairLegs", Vector3.new(1.5, 1.6, 1.5), cf * CFrame.new(0, 0.8, 0), DARK_WOOD)
end

-- A round table with chairs round it.
local function roundTable(parent: Instance, cf: CFrame, chairs: number)
	cylinder(parent, "TableLeg", cf, 0.6, 2.8, DARK_WOOD, Enum.Material.Wood, true)
	cylinder(parent, "TableTop", cf * CFrame.new(0, 2.8, 0), 4.4, 0.3, POLISHED, Enum.Material.Wood, true)
	for i = 0, chairs - 1 do
		local a = i * 2 * math.pi / chairs + math.pi / 4
		local spot = cf * CFrame.new(math.cos(a) * 3.2, 0, math.sin(a) * 3.2)
		chair(parent, CFrame.lookAt(spot.Position, Vector3.new(cf.Position.X, spot.Position.Y, cf.Position.Z)))
	end
end

-- A long bench seat facing the way cf looks.
local function bench(parent: Instance, cf: CFrame, length: number)
	local seat = Parts.Make("Seat", {
		Name = "Bench",
		Size = Vector3.new(length, 0.4, 1.6),
		CFrame = cf * CFrame.new(0, 1.7, 0),
		Color = POLISHED,
		Material = Enum.Material.Wood,
		Parent = parent,
	})
	deco(parent, "BenchBack", Vector3.new(length, 2, 0.3), seat.CFrame * CFrame.new(0, 1.2, 0.75), POLISHED)
	solid(parent, "BenchBase", Vector3.new(length - 0.4, 1.5, 1.2), cf * CFrame.new(0, 0.75, 0), DARK_WOOD, Enum.Material.Wood)
end

-- A plain wooden barrel standing on the floor.
local function barrel(parent: Instance, cf: CFrame, color: Color3?)
	cylinder(parent, "Barrel", cf, 2.2, 3, color or Color3.fromRGB(128, 86, 50), Enum.Material.WoodPlanks, true)
	for _, y in { 0.5, 2.5 } do
		cylinder(parent, "Hoop", cf * CFrame.new(0, y - 0.1, 0), 2.3, 0.2, IRON, Enum.Material.Metal)
	end
end

local function crate(parent: Instance, cf: CFrame, size: number?)
	local s = size or 2.4
	solid(parent, "Crate", Vector3.new(s, s, s), cf * CFrame.new(0, s / 2, 0), Color3.fromRGB(156, 116, 70), Enum.Material.WoodPlanks)
end

-- The place owner's hay bale (from the hay wagon) sized to the town's 3.6-stud bales,
-- or a plain block when it isn't in the place.
local function hayBale(parent: Instance, cf: CFrame)
	local copy = Assets.Clone("HayBale")
	if copy then
		local size = Assets.Size(copy)
		local longest = math.max(size.X, size.Z)
		if longest > 0 then
			copy:ScaleTo(copy:GetScale() * 3.6 / longest)
		end
		copy:PivotTo(cf * (if size.Z > size.X then CFrame.Angles(0, math.pi / 2, 0) else CFrame.identity))
		Assets.SetFlags(copy, { Anchored = true, CanTouch = false })
		copy.Parent = parent
		return
	end
	solid(parent, "HayBale", Vector3.new(3.6, 1.8, 2.2), cf * CFrame.new(0, 0.9, 0), STRAW, Enum.Material.Fabric)
end

-- Goods on a shelf: a row of jars, tins and boxes in shop colours.
local GOODS = {
	Color3.fromRGB(190, 60, 46), Color3.fromRGB(64, 104, 150), Color3.fromRGB(220, 196, 130),
	Color3.fromRGB(86, 130, 74), Color3.fromRGB(150, 96, 52), Color3.fromRGB(230, 228, 214),
	Color3.fromRGB(196, 150, 60),
}
local function goodsRow(parent: Instance, cf: CFrame, length: number, depth: number, spacing: number?)
	local step = spacing or 1.8
	local n = math.max(1, math.floor(length / step))
	for i = 1, n do
		local x = -length / 2 + (i - 0.5) * (length / n)
		local h = rng:NextNumber(0.8, 1.6)
		local w = rng:NextNumber(0.9, 1.4)
		deco(parent, "Goods", Vector3.new(w, h, math.min(depth, rng:NextNumber(0.8, 1.2))), cf * CFrame.new(x, h / 2, 0), GOODS[rng:NextInteger(1, #GOODS)], Enum.Material.SmoothPlastic)
	end
end

-- Shelves against a wall, full of goods. cf: bottom middle of the unit's
-- front, looking out into the room.
local function shelfUnit(parent: Instance, cf: CFrame, length: number, height: number, shelves: number, depth: number?)
	local d = depth or 1.6
	deco(parent, "ShelfBack", Vector3.new(length, height, 0.2), cf * CFrame.new(0, height / 2, d - 0.1), DARK_WOOD)
	for _, x in { -length / 2 + 0.15, length / 2 - 0.15 } do
		deco(parent, "ShelfSide", Vector3.new(0.3, height, d), cf * CFrame.new(x, height / 2, d / 2), DARK_WOOD)
	end
	for i = 0, shelves - 1 do
		local y = 0.6 + i * (height - 0.8) / shelves
		deco(parent, "Shelf", Vector3.new(length, 0.2, d), cf * CFrame.new(0, y, d / 2), WOOD)
		goodsRow(parent, cf * CFrame.new(0, y + 0.1, d / 2), length - 0.8, d - 0.2)
	end
end

-- A shop counter. cf: floor level at the middle of the customer side,
-- looking at the customers. The counter is behind cf (towards +Z of cf).
local function counter(parent: Instance, cf: CFrame, length: number, depth: number?, color: Color3?)
	local d = depth or 2.4
	solid(parent, "Counter", Vector3.new(length, 3.5, d), cf * CFrame.new(0, 1.75, d / 2), color or WOOD, Enum.Material.WoodPlanks)
	deco(parent, "CounterTop", Vector3.new(length + 0.4, 0.3, d + 0.4), cf * CFrame.new(0, 3.65, d / 2), POLISHED, Enum.Material.Wood)
	deco(parent, "CounterKick", Vector3.new(length, 0.6, 0.2), cf * CFrame.new(0, 0.3, -0.05), DARK_WOOD, Enum.Material.Wood)
end

-- Walkable stairs: visible steps on an invisible ramp. cf: bottom of the
-- flight, middle of its width, looking back down it (the steps climb
-- towards +Z of cf).
local function stairs(parent: Instance, cf: CFrame, width: number, rise: number, run: number, color: Color3?)
	local count = math.max(1, math.round(rise))
	local tread = run / count
	local stepRise = rise / count
	for i = 1, count do
		local top = i * stepRise
		deco(parent, "Step", Vector3.new(width, top, tread), cf * CFrame.new(0, top / 2, (i - 0.5) * tread), color or WOOD, Enum.Material.WoodPlanks)
	end
	-- WedgePart: the slope rises towards its +Z
	Parts.Make("WedgePart", {
		Name = "StairRamp",
		Size = Vector3.new(width, rise, run),
		CFrame = cf * CFrame.new(0, rise / 2, run / 2),
		Transparency = 1,
		CanCollide = true,
		CastShadow = false,
		Parent = parent,
	})
end

---------------------------------------------------------------------------
-- Walls with openings
---------------------------------------------------------------------------

type Opening = { X: number, W: number, Bottom: number, Top: number, Kind: string? }

-- A wall along origin's +X from 0 to length, from origin's Y up to height,
-- origin in the middle of the wall's thickness. Openings are cut out
-- (X is the middle of each opening along the wall); windows get glass and
-- frames, doors get a frame.
local function wall(parent: Instance, origin: CFrame, length: number, height: number, openings: { Opening }, color: Color3, material: Enum.Material?)
	-- Cut the wall into vertical strips at every opening edge; each strip is
	-- solid except where openings cross it (openings may sit above each other).
	local edges = { 0, length }
	for _, o in openings do
		table.insert(edges, math.clamp(o.X - o.W / 2, 0, length))
		table.insert(edges, math.clamp(o.X + o.W / 2, 0, length))
	end
	table.sort(edges)
	local function gapsAt(x: number): { { number } }
		local gaps = {}
		for _, o in openings do
			if x > o.X - o.W / 2 and x < o.X + o.W / 2 then
				table.insert(gaps, { o.Bottom, o.Top })
			end
		end
		table.sort(gaps, function(a, b)
			return a[1] < b[1]
		end)
		return gaps
	end
	local function solidRuns(gaps: { { number } }): { { number } }
		local runs, y = {}, 0
		for _, g in gaps do
			if g[1] > y then
				table.insert(runs, { y, g[1] })
			end
			y = math.max(y, g[2])
		end
		if y < height then
			table.insert(runs, { y, height })
		end
		return runs
	end
	local function key(runs: { { number } }): string
		local t = {}
		for _, r in runs do
			table.insert(t, `{r[1]}:{r[2]}`)
		end
		return table.concat(t, ",")
	end
	-- neighbouring strips with the same solid runs become one part
	local startX, current, currentKey = nil, nil, nil
	local function flush(toX: number)
		if startX and current and toX - startX > 0.05 then
			for _, r in current do
				if r[2] - r[1] > 0.05 then
					solid(parent, "Wall", Vector3.new(toX - startX, r[2] - r[1], WT), origin * CFrame.new((startX + toX) / 2, (r[1] + r[2]) / 2, 0), color, material)
				end
			end
		end
	end
	for i = 1, #edges - 1 do
		local x0, x1 = edges[i], edges[i + 1]
		if x1 - x0 > 0.01 then
			local runs = solidRuns(gapsAt((x0 + x1) / 2))
			local k = key(runs)
			if k ~= currentKey then
				flush(x0)
				startX, current, currentKey = x0, runs, k
			end
		end
	end
	flush(length)

	local trimDepth = WT + 0.3
	for _, o in openings do
		local c = origin * CFrame.new(o.X, 0, 0)
		local h = o.Top - o.Bottom
		if o.Kind == "Window" then
			local pane = solid(parent, "WindowGlass", Vector3.new(o.W, h, 0.15), c * CFrame.new(0, o.Bottom + h / 2, 0), GLASS, Enum.Material.Glass)
			pane.Transparency = 0.55
			pane.CastShadow = false
			deco(parent, "WindowHead", Vector3.new(o.W + 0.7, 0.35, trimDepth), c * CFrame.new(0, o.Top + 0.17, 0), TRIM)
			deco(parent, "WindowSill", Vector3.new(o.W + 0.9, 0.3, trimDepth + 0.3), c * CFrame.new(0, o.Bottom - 0.15, 0), TRIM)
			for _, s in { -1, 1 } do
				deco(parent, "WindowJamb", Vector3.new(0.3, h, trimDepth), c * CFrame.new(s * (o.W / 2 + 0.15), o.Bottom + h / 2, 0), TRIM)
			end
			deco(parent, "Mullion", Vector3.new(0.14, h, 0.3), c * CFrame.new(0, o.Bottom + h / 2, 0), TRIM)
			deco(parent, "Mullion", Vector3.new(o.W, 0.14, 0.3), c * CFrame.new(0, o.Bottom + h / 2, 0), TRIM)
		elseif o.Kind == "Door" then
			deco(parent, "DoorHead", Vector3.new(o.W + 0.8, 0.4, trimDepth), c * CFrame.new(0, o.Top + 0.2, 0), TRIM)
			for _, s in { -1, 1 } do
				deco(parent, "DoorJamb", Vector3.new(0.4, h, trimDepth), c * CFrame.new(s * (o.W / 2 + 0.2), o.Bottom + h / 2, 0), TRIM)
			end
		end
	end
end

local function door(x: number, w: number?, h: number?): Opening
	return { X = x, W = w or DOOR_W, Bottom = 0, Top = h or DOOR_H, Kind = "Door" }
end

local function window(x: number, bottom: number, w: number?, h: number?): Opening
	return { X = x, W = w or 3.6, Bottom = bottom, Top = bottom + (h or 4.5), Kind = "Window" }
end

-- Openings are given in building coordinates (x from -Width/2 on the front
-- and back, z from 0 on the sides); these move them to wall coordinates.
local function shifted(openings: { Opening }, by: number): { Opening }
	local out = {}
	for _, o in openings do
		table.insert(out, { X = o.X + by, W = o.W, Bottom = o.Bottom, Top = o.Top, Kind = o.Kind })
	end
	return out
end

---------------------------------------------------------------------------
-- Building shells
---------------------------------------------------------------------------

type ShellOptions = {
	Height: number?, -- wall height (default storeys x 12)
	Front: { Opening }?, -- default: a door in the middle and windows either side
	Back: { Opening }?,
	Left: { Opening }?, -- the side at -X
	Right: { Opening }?,
	NoRoof: boolean?,
	NoFacade: boolean?,
	FloorColor: Color3?,
	FloorMaterial: Enum.Material?,
	Porch: boolean?, -- awning over the boardwalk (default on for boardwalk buildings)
	SignBottom: number?, -- how high the name board starts on the false front
}

type Shell = { Model: Model, B: Town.Building, L: CFrame, W: number, D: number, Height: number, Inner: number }

-- Front windows either side of the door, where they fit.
local function defaultFront(b: Town.Building, storeys: number, wide: boolean?): { Opening }
	local list = { door(0) }
	local ww = if wide then 6 else 3.6
	local x = b.Width / 2 - 2.2 - ww / 2
	if x - ww / 2 >= DOOR_W / 2 + 0.6 then
		table.insert(list, window(-x, 3, ww, if wide then 5 else 4.5))
		table.insert(list, window(x, 3, ww, if wide then 5 else 4.5))
	end
	for s = 2, storeys do
		local y = (s - 1) * H + 2.5
		for _, ux in { -b.Width / 3, 0, b.Width / 3 } do
			table.insert(list, window(ux, y, 3.2, 4.5))
		end
	end
	return list
end

local function sideWindows(depth: number, storeys: number): { Opening }
	local list = {}
	for s = 1, storeys do
		local y = (s - 1) * H + 3.5
		for _, f in { 0.35, 0.72 } do
			table.insert(list, window(depth * f, y, 3, 4))
		end
	end
	return list
end

-- Floor, four walls, roof, false front with its sign, and a porch roof over
-- the boardwalk.
local function shell(parent: Instance, b: Town.Building, opts: ShellOptions?): Shell
	local o: ShellOptions = opts or {}
	local model = Instance.new("Model")
	model.Name = b.Key
	model:SetAttribute("Building", b.Name)
	model.Parent = parent

	local storeys = b.Storeys or 1
	local W, D = b.Width, b.Depth
	local height = o.Height or storeys * H
	local floorY = Town.FloorOf(b)
	local L = Town.Local(b, 0, 0, 0) -- front middle, on the floor
	local material = b.Material or Enum.Material.WoodPlanks
	local color = b.Color

	-- floor (down into the ground, so there's no gap under it)
	local floorThick = floorY + 0.8
	solid(model, "Floor", Vector3.new(W, floorThick, D), L * CFrame.new(0, -floorThick / 2, D / 2), o.FloorColor or FLOOR_WOOD, o.FloorMaterial or Enum.Material.WoodPlanks)

	-- walls
	local facade = if o.NoFacade then height else (b.Facade or height + 3)
	local front = o.Front or defaultFront(b, storeys)
	wall(model, L * CFrame.new(-W / 2, 0, WT / 2), W, facade, shifted(front, W / 2), color, material)
	wall(model, L * CFrame.new(-W / 2, 0, D - WT / 2), W, height, shifted(o.Back or {}, W / 2), color, material)
	wall(model, L * CFrame.new(-W / 2 + WT / 2, 0, 0) * ALONG_Z, D, height, o.Left or sideWindows(D, storeys), color, material)
	wall(model, L * CFrame.new(W / 2 - WT / 2, 0, 0) * ALONG_Z, D, height, o.Right or sideWindows(D, storeys), color, material)

	-- flat roof, hidden behind the false front from the street
	if not o.NoRoof then
		solid(model, "Roof", Vector3.new(W + 1, 0.8, D + 0.6), L * CFrame.new(0, height + 0.4, D / 2 + 0.3), ROOF, Enum.Material.WoodPlanks)
	end

	-- false front trim: corner boards, a cornice along the top and the sign
	if not o.NoFacade then
		for _, s in { -1, 1 } do
			deco(model, "CornerBoard", Vector3.new(0.8, facade, 0.6), L * CFrame.new(s * (W / 2 - 0.4), facade / 2, -0.3), TRIM)
		end
		deco(model, "Cornice", Vector3.new(W + 1, 0.9, 1.4), L * CFrame.new(0, facade - 0.45, -0.3), TRIM)
		deco(model, "CorniceTop", Vector3.new(W + 1.4, 0.3, 1.8), L * CFrame.new(0, facade + 0.15, -0.3), color:Lerp(Color3.new(0, 0, 0), 0.3))
		local lines = { b.Name }
		if b.Sign then
			table.insert(lines, b.Sign)
		end
		local bottom = o.SignBottom or (if storeys >= 2 then storeys * H - H + 10.5 else 11)
		local signH = math.min(facade - bottom - 1.6, if b.Sign then 5 else 3.6)
		if signH > 1.5 then
			signBoard(model, L * CFrame.new(0, bottom + 0.6 + signH / 2, -0.55), math.min(W - 3, 26), signH, lines)
		end
	end

	-- porch roof over the boardwalk, on posts at the kerb
	local porch = o.Porch
	if porch == nil then
		porch = b.Boardwalk ~= false and storeys == 1
	end
	if porch then
		local out = Town.BoardwalkWidth - 0.4
		local postXs = { -W / 2 + 0.5, W / 2 - 0.5 }
		if W > 24 then
			table.insert(postXs, -W / 4 - 1)
			table.insert(postXs, W / 4 + 1)
		end
		for _, x in postXs do
			solid(model, "PorchPost", Vector3.new(0.6, 9.6, 0.6), L * CFrame.new(x, 4.8, -out), WOOD, Enum.Material.Wood)
		end
		deco(model, "PorchBeam", Vector3.new(W, 0.6, 0.6), L * CFrame.new(0, 9.5, -out), WOOD)
		local drop = 0.9
		local tilt = -math.atan(drop / (out + 0.6))
		deco(model, "PorchRoof", Vector3.new(W + 0.4, 0.3, out + 1), L * CFrame.new(0, 10.3 - drop / 2, -(out + 1) / 2 + 0.2) * CFrame.Angles(tilt, 0, 0), ROOF, Enum.Material.WoodPlanks)
	end

	return { Model = model, B = b, L = L, W = W, D = D, Height = height, Inner = W / 2 - WT }
end

-- An upstairs balcony across the front, on posts at the kerb (two-storey buildings).
local function balcony(s: Shell)
	local L, W = s.L, s.W
	local out = Town.BoardwalkWidth - 0.4
	for _, x in { -W / 2 + 0.5, -W / 6, W / 6, W / 2 - 0.5 } do
		solid(s.Model, "BalconyPost", Vector3.new(0.7, H, 0.7), L * CFrame.new(x, H / 2, -out), WOOD, Enum.Material.Wood)
	end
	solid(s.Model, "BalconyFloor", Vector3.new(W, 0.6, out + 0.6), L * CFrame.new(0, H - 0.3, -(out + 0.6) / 2), WOOD, Enum.Material.WoodPlanks)
	deco(s.Model, "BalconyRail", Vector3.new(W, 0.3, 0.35), L * CFrame.new(0, H + 3.2, -out), TRIM)
	local n = math.floor(W / 1.6)
	for i = 0, n do
		local x = -W / 2 + 0.3 + i * (W - 0.6) / n
		deco(s.Model, "Baluster", Vector3.new(0.22, 3, 0.22), L * CFrame.new(x, H + 1.6, -out), TRIM)
	end
	-- the rail stops people walking off (but you can still jump down)
	local railBlock = solid(s.Model, "BalconyGuard", Vector3.new(W, 3.4, 0.3), L * CFrame.new(0, H + 1.7, -out), TRIM)
	railBlock.Transparency = 1
	-- a little roof over it
	deco(s.Model, "BalconyRoof", Vector3.new(W + 0.4, 0.3, out + 1), L * CFrame.new(0, 2 * H - 2.4, -(out + 1) / 2 + 0.2) * CFrame.Angles(-0.12, 0, 0), ROOF, Enum.Material.WoodPlanks)
end

-- A door leaf standing open against the wall inside (just for looks).
local function openDoor(s: Shell, x: number)
	deco(s.Model, "DoorLeaf", Vector3.new(0.25, DOOR_H - 0.2, DOOR_W - 0.3), s.L * CFrame.new(x - DOOR_W / 2 + 0.2, (DOOR_H - 0.2) / 2, WT + (DOOR_W - 0.3) / 2), DARK_WOOD)
end

-- A trader's spot (an invisible marker the future trader NPCs will stand on).
local function traderSpot(s: Shell)
	local cf = Town.TraderSpot(s.B)
	local marker = Parts.Block({
		Name = "TraderSpot",
		Size = Vector3.new(2, 0.2, 2),
		CFrame = cf * CFrame.new(0, 0.1, 0),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Parent = s.Model,
	})
	marker:SetAttribute("Building", s.B.Key)
	CollectionService:AddTag(marker, "TraderSpot")
end

---------------------------------------------------------------------------
-- The four main buildings
---------------------------------------------------------------------------

local function buildSaloon(parent: Instance, b: Town.Building)
	local W, D = b.Width, b.Depth
	-- side windows clear of the bar and the stairs
	local sides = { window(24.5, 3.5, 3, 4), window(9, H + 3.5, 3, 4), window(29.5, H + 3.5, 3, 4) }
	local s = shell(parent, b, { Front = defaultFront(b, 2), Back = { window(8, 3.5, 3, 4) }, Left = sides, Right = sides })
	local m, L = s.Model, s.L
	local inner = s.Inner
	balcony(s)

	-- swinging half doors
	for _, side in { -1, 1 } do
		deco(m, "BatwingDoor", Vector3.new(DOOR_W / 2 - 0.2, 3.6, 0.2), L * CFrame.new(side * (DOOR_W / 4), 4, WT / 2) * CFrame.Angles(0, side * 0.25, 0), POLISHED)
	end

	-- upstairs gallery across the back half, reached by stairs on the right
	local galleryZ = 16
	local stairW = 4.5
	local stairX = inner - stairW / 2
	solid(m, "Gallery", Vector3.new(inner * 2, 1, D - WT - galleryZ), L * CFrame.new(0, H - 0.5, (galleryZ + D - WT) / 2), FLOOR_WOOD, Enum.Material.WoodPlanks)
	stairs(m, L * CFrame.new(stairX, 0, galleryZ - 14.5), stairW, H, 14.5, DARK_WOOD)
	-- gallery rail (with an invisible guard so nobody walks off it)
	local railLen = inner * 2 - stairW
	local railX = -inner + railLen / 2
	deco(m, "GalleryRail", Vector3.new(railLen, 0.3, 0.35), L * CFrame.new(railX, H + 3.2, galleryZ), POLISHED)
	for i = 0, math.floor(railLen / 1.6) do
		deco(m, "Baluster", Vector3.new(0.22, 3, 0.22), L * CFrame.new(-inner + 0.3 + i * 1.6, H + 1.6, galleryZ), POLISHED)
	end
	local guard = solid(m, "GalleryGuard", Vector3.new(railLen, 3.4, 0.3), L * CFrame.new(railX, H + 1.7, galleryZ), POLISHED)
	guard.Transparency = 1
	-- rooms upstairs (doors shut for now)
	local roomZ = 26
	wall(m, L * CFrame.new(-inner, H, roomZ), inner * 2, H, shifted({ door(-10, 4), door(0, 4), door(10, 4) }, inner), Color3.fromRGB(150, 96, 70))
	for i, x in { -10, 0, 10 } do
		local leaf = solid(m, "RoomDoor", Vector3.new(3.8, 7.8, 0.3), L * CFrame.new(x, H + 3.9, roomZ), DARK_WOOD, Enum.Material.Wood)
		signBoard(m, leaf.CFrame * CFrame.new(0, 2.6, -0.2), 0.9, 0.9, { tostring(i) }, BRASS, DARK_WOOD)
	end

	-- the bar down the left wall
	local barX = -inner + 4.4
	local barZ0, barZ1 = 5, 21
	local barLen = barZ1 - barZ0
	solid(m, "Bar", Vector3.new(2.2, 3.6, barLen), L * CFrame.new(barX, 1.8, (barZ0 + barZ1) / 2), POLISHED, Enum.Material.WoodPlanks)
	deco(m, "BarTop", Vector3.new(2.8, 0.3, barLen + 0.4), L * CFrame.new(barX, 3.75, (barZ0 + barZ1) / 2), Color3.fromRGB(84, 44, 26))
	deco(m, "FootRail", Vector3.new(0.25, 0.25, barLen), L * CFrame.new(barX + 1.5, 0.6, (barZ0 + barZ1) / 2), BRASS, Enum.Material.Metal)
	-- back bar: a cabinet, shelves of bottles and a big mirror
	local backX = -inner + 0.8
	deco(m, "BackBar", Vector3.new(1.4, 3.4, barLen - 1), L * CFrame.new(backX, 1.7, (barZ0 + barZ1) / 2), POLISHED)
	for _, y in { 5.2, 7 } do
		deco(m, "BottleShelf", Vector3.new(1.2, 0.2, barLen - 3), L * CFrame.new(-inner + 0.6, y, (barZ0 + barZ1) / 2), POLISHED)
	end
	local bottleColors = { Color3.fromRGB(70, 110, 60), Color3.fromRGB(120, 70, 30), Color3.fromRGB(190, 140, 60), Color3.fromRGB(60, 40, 30) }
	for _, y in { 3.4, 5.3, 7.1 } do
		for i = 0, 6 do
			local z = barZ0 + 2 + i * (barLen - 4) / 6
			cylinder(m, "Bottle", L * CFrame.new(-inner + 0.6, y, z), 0.4, 1.1, bottleColors[(i % #bottleColors) + 1], Enum.Material.Glass)
		end
	end
	local mirror = deco(m, "Mirror", Vector3.new(0.15, 2.6, 9), L * CFrame.new(-inner + 0.1, 9.4, (barZ0 + barZ1) / 2 - 1), Color3.fromRGB(190, 200, 205), Enum.Material.Glass)
	mirror.Reflectance = 0.5
	for i = 0, 4 do
		chair(m, L * CFrame.new(barX + 2.6, -0.4, barZ0 + 1.5 + i * 3.2) * FACE_MINUS_X)
	end

	-- tables and chairs
	for _, p in { { -6, 7 }, { 6, 7.5 }, { -5, 14 }, { 6, 14 } } do
		roundTable(m, L * CFrame.new(p[1], 0, p[2]), 4)
	end
	-- the card table under the gallery
	roundTable(m, L * CFrame.new(2, 0, 21.5), 4)
	for i = 0, 4 do
		deco(m, "Card", Vector3.new(0.5, 0.05, 0.7), L * CFrame.new(2 + (i - 2) * 0.7, 3.0, 21.5 + (i % 2) * 0.4) * CFrame.Angles(0, i * 0.4, 0), Color3.fromRGB(240, 236, 226), Enum.Material.SmoothPlastic)
	end

	-- upright piano against the back wall
	local pianoCf = L * CFrame.new(-6, 0, D - WT - 1.2) * FACE_BACK
	solid(m, "Piano", Vector3.new(6, 4.6, 2.2), pianoCf * CFrame.new(0, 2.3, 0), Color3.fromRGB(46, 28, 20), Enum.Material.Wood)
	deco(m, "PianoKeys", Vector3.new(5, 0.2, 0.9), pianoCf * CFrame.new(0, 2.8, 1.4), Color3.fromRGB(240, 236, 226), Enum.Material.SmoothPlastic)
	chair(m, pianoCf * CFrame.new(0, -0.3, 3))

	-- lights: a chandelier in the tall front room, lanterns under the gallery and upstairs
	chandelier(m, L * CFrame.new(0, 2 * H - 6, 8), 5.5)
	lantern(m, L * CFrame.new(-5, H - 1.9, 21), 22, 0.2)
	lantern(m, L * CFrame.new(8, H - 1.9, 21), 22, 0.2)
	lantern(m, L * CFrame.new(0, 2 * H - 2.4, 21), 22, 1.4)

	-- hitching rail out front
	for _, x in { -W / 2 + 4, W / 2 - 4 } do
		local railCf = L * CFrame.new(x, 0, -(Town.BoardwalkWidth + 2))
		hitchingPost(m, railCf * CFrame.new(0, -Town.FloorOf(b), 0), 5)
	end

	traderSpot(s)
end

local function buildGeneralStore(parent: Instance, b: Town.Building)
	local W, D = b.Width, b.Depth
	local s = shell(parent, b, { Front = defaultFront(b, 1, true), Back = {} })
	local m, L = s.Model, s.L
	local inner = s.Inner
	openDoor(s, 0)

	-- counter across the shop, shelves of goods behind it
	local counterZ = 16.5
	counter(m, L * CFrame.new(0, 0, counterZ), 16, 2.6)
	shelfUnit(m, L * CFrame.new(0, 0, D - WT - 1.7), inner * 2 - 1, 9, 4)
	-- cash register and scales on the counter
	local top = 3.8
	solid(m, "CashRegister", Vector3.new(1.6, 1.3, 1.2), L * CFrame.new(5, top + 0.65, counterZ + 1.3), BRASS, Enum.Material.Metal)
	deco(m, "Scales", Vector3.new(2, 0.2, 0.8), L * CFrame.new(-5, top + 1.2, counterZ + 1.3), BRASS, Enum.Material.Metal)
	deco(m, "ScalesPost", Vector3.new(0.2, 1.2, 0.2), L * CFrame.new(-5, top + 0.6, counterZ + 1.3), BRASS, Enum.Material.Metal)
	-- pickaxes and shovels leaning on the counter (pickaxes are sold here)
	for i, x in { 6.5, 7.3 } do
		deco(m, "ToolHandle", Vector3.new(0.3, 3.4, 0.3), L * CFrame.new(x, 1.7, counterZ - 0.3) * CFrame.Angles(0.2, 0, 0), WOOD)
		deco(m, if i == 1 then "PickaxeHead" else "ShovelBlade", if i == 1 then Vector3.new(2, 0.3, 0.3) else Vector3.new(0.9, 1.1, 0.15), L * CFrame.new(x, if i == 1 then 3.4 else 0.4, counterZ - 0.6) * CFrame.Angles(0.2, 0, 0), IRON, Enum.Material.Metal)
	end
	signBoard(m, L * CFrame.new(5.5, 4.45, counterZ + 0.4), 3.4, 1.2, { "PICKAXES" }, SIGN_BOARD)

	-- low shelves down both side walls, display tables, barrels and sacks
	for _, side in { -1, 1 } do
		shelfUnit(m, L * CFrame.new(side * (inner - 2), 0, 8.5) * (if side < 0 then FACE_PLUS_X else FACE_MINUS_X), 9, 6, 2)
		local tableCf = L * CFrame.new(side * 5, 0, 9)
		solid(m, "DisplayTable", Vector3.new(4, 2.8, 2.6), tableCf * CFrame.new(0, 1.4, 0), WOOD, Enum.Material.WoodPlanks)
		goodsRow(m, tableCf * CFrame.new(0, 2.8, 0), 3.4, 2.2, 1.2)
		barrel(m, L * CFrame.new(side * (inner - 1.6), 0, 2.2))
	end
	for i = 0, 2 do
		solid(m, "FlourSack", Vector3.new(2.2, 1, 1.4), L * CFrame.new(inner - 4.5, 0.5 + i * 1, 14.5) * CFrame.Angles(0, i * 0.3, 0), Color3.fromRGB(226, 216, 190), Enum.Material.Fabric)
	end
	crate(m, L * CFrame.new(-inner + 3.2, 0, 14.5))

	lantern(m, L * CFrame.new(0, H - 2, 7), 24, 1)
	lantern(m, L * CFrame.new(0, H - 2, 21), 24, 1)

	-- goods out front on the boardwalk
	local walk = L * CFrame.new(0, 0, -2.2)
	barrel(m, walk * CFrame.new(-W / 2 + 2, 0, 0), Color3.fromRGB(150, 104, 60))
	crate(m, walk * CFrame.new(-W / 2 + 4.8, 0, 0.3), 2)
	crate(m, walk * CFrame.new(W / 2 - 2.5, 0, 0))
	traderSpot(s)
end

local function buildAuctionHouse(parent: Instance, b: Town.Building)
	local D = b.Depth
	local height = 16
	local front = { door(0, 7, 10) }
	for _, x in { -12.5, 12.5 } do
		table.insert(front, window(x, 3, 4, 8))
	end
	local s = shell(parent, b, {
		Height = height,
		Front = front,
		Back = {},
		Left = { window(19, 4, 3.4, 8), window(28, 4, 3.4, 8) },
		Right = { window(9, 4, 3.4, 8), window(19, 4, 3.4, 8), window(28, 4, 3.4, 8) },
		FloorColor = Color3.fromRGB(96, 64, 44),
		Porch = false,
		SignBottom = 12.5,
	})
	local m, L = s.Model, s.L
	local inner = s.Inner
	-- double doors standing open, stone steps and columns either side
	for _, side in { -1, 1 } do
		deco(m, "DoorLeaf", Vector3.new(0.25, 9.8, 3.3), L * CFrame.new(side * 3.3, 4.9, WT + 1.7), DARK_WOOD)
		solid(m, "Column", Vector3.new(1.4, 10.6, 1.4), L * CFrame.new(side * 5.4, 5.3, -0.8), TRIM, Enum.Material.Concrete)
		deco(m, "ColumnCap", Vector3.new(2, 0.5, 2), L * CFrame.new(side * 5.4, 10.75, -0.8), TRIM, Enum.Material.Concrete)
	end
	deco(m, "Lintel", Vector3.new(13, 0.9, 2), L * CFrame.new(0, 11.45, -0.8), TRIM, Enum.Material.Concrete)

	-- the stage at the back, with steps and the auctioneer's lectern
	local stageDepth = 10
	local stageZ0 = D - WT - stageDepth
	solid(m, "Stage", Vector3.new(24, 2, stageDepth), L * CFrame.new(0, 1, stageZ0 + stageDepth / 2), POLISHED, Enum.Material.WoodPlanks)
	deco(m, "StageEdge", Vector3.new(24.2, 0.4, 0.4), L * CFrame.new(0, 2, stageZ0), BRASS, Enum.Material.Metal)
	stairs(m, L * CFrame.new(0, 0, stageZ0 - 2), 6, 2, 2, POLISHED)
	local lecternCf = L * CFrame.new(0, 2, stageZ0 + 3.5)
	solid(m, "Lectern", Vector3.new(3, 3.6, 1.6), lecternCf * CFrame.new(0, 1.8, 0), DARK_WOOD, Enum.Material.Wood)
	deco(m, "LecternTop", Vector3.new(3.4, 0.3, 2), lecternCf * CFrame.new(0, 3.7, 0.1) * CFrame.Angles(-0.25, 0, 0), POLISHED)
	deco(m, "Gavel", Vector3.new(0.9, 0.4, 0.4), lecternCf * CFrame.new(0.8, 3.95, 0.3), DARK_WOOD)
	-- curtains and the banner on the back wall
	for _, side in { -1, 1 } do
		deco(m, "Curtain", Vector3.new(4, 12, 0.4), L * CFrame.new(side * 10, 8, D - WT - 0.4), Color3.fromRGB(130, 30, 34), Enum.Material.Fabric)
	end
	signBoard(m, L * CFrame.new(0, 10, D - WT - 0.3), 15, 4.4, { "AUCTION", "Sold to the highest bidder" }, Color3.fromRGB(110, 28, 30), Color3.fromRGB(250, 220, 140))

	-- benches facing the stage, with an aisle up the middle
	for row = 0, 3 do
		for _, side in { -1, 1 } do
			bench(m, L * CFrame.new(side * 7.5, 0, 7 + row * 3.6) * FACE_BACK, 9)
		end
	end

	-- the lots board on the left wall
	signBoard(m, L * CFrame.new(-inner + 0.25, 7.5, 9) * FACE_PLUS_X, 10, 6, { "TODAY'S LOTS", "Auctions open soon", "Bring your goods to the auctioneer" }, Color3.fromRGB(36, 44, 36), Color3.fromRGB(236, 232, 214))

	chandelier(m, L * CFrame.new(0, height - 3.4, 10), 2.6)
	chandelier(m, L * CFrame.new(0, height - 3.4, 20), 2.6)
	traderSpot(s)
end

local function buildStable(parent: Instance, b: Town.Building)
	local W, D = b.Width, b.Depth
	local height = 14
	local doorW, doorH = 12, 11
	local stallWindows = {}
	for _, z in { 15.5, 22.5, 29.5 } do
		table.insert(stallWindows, window(z, 7, 2.6, 2.6))
	end
	local s = shell(parent, b, {
		Height = height,
		Front = { door(0, doorW, doorH) },
		Back = {},
		Left = stallWindows,
		Right = stallWindows,
		NoFacade = true,
		Porch = false,
		FloorColor = Color3.fromRGB(122, 96, 66),
		FloorMaterial = Enum.Material.Ground,
	})
	local m, L = s.Model, s.L
	local inner = s.Inner
	local color = b.Color

	-- gable ends and a pitched roof
	local rise = 8
	for _, z in { WT / 2, D - WT / 2 } do
		for _, side in { -1, 1 } do
			-- a wedge's slope rises towards its +Z, so turn that to face the ridge
			Parts.Make("WedgePart", {
				Name = "Gable",
				Size = Vector3.new(WT, rise, W / 2),
				CFrame = L * CFrame.new(side * W / 4, height + rise / 2, z) * CFrame.Angles(0, side * -math.pi / 2, 0),
				Color = color,
				Material = Enum.Material.WoodPlanks,
				Parent = m,
			})
		end
	end
	local slope = math.atan(rise / (W / 2))
	local slab = math.sqrt((W / 2) ^ 2 + rise ^ 2) + 1.2
	for _, side in { -1, 1 } do
		solid(m, "Roof", Vector3.new(slab, 0.7, D + 1.6), L * CFrame.new(side * W / 4, height + rise / 2 + 0.4, D / 2) * CFrame.Angles(0, 0, side * -slope), ROOF, Enum.Material.WoodPlanks)
	end
	deco(m, "Ridge", Vector3.new(1, 0.6, D + 1.8), L * CFrame.new(0, height + rise + 0.5, D / 2), DARK_WOOD)
	-- hayloft door and white trim on the front
	deco(m, "HayloftDoor", Vector3.new(4.4, 4.4, 0.25), L * CFrame.new(0, height + 2.6, -0.2), DARK_WOOD)
	for _, a in { 0.785, -0.785 } do
		deco(m, "Brace", Vector3.new(0.3, 6, 0.3), L * CFrame.new(0, height + 2.6, -0.35) * CFrame.Angles(0, 0, a), TRIM)
	end
	-- the big doors swung open against the front wall, with white X braces
	for _, side in { -1, 1 } do
		local leafCf = L * CFrame.new(side * (doorW / 2 + 3.1), doorH / 2, -0.45)
		deco(m, "BarnDoor", Vector3.new(6, doorH, 0.3), leafCf, color:Lerp(Color3.new(0, 0, 0), 0.15))
		for _, a in { 1.07, -1.07 } do
			deco(m, "Brace", Vector3.new(0.35, 12.4, 0.2), leafCf * CFrame.new(0, 0, -0.2) * CFrame.Angles(0, 0, a), TRIM)
		end
	end
	signBoard(m, L * CFrame.new(0, doorH + 1.6, -0.55), 15, 2.6, { b.Name, b.Sign or "" })

	-- stalls down both sides of a central aisle
	local aisle = 6
	local stallZ0 = 12
	local stallLen = (D - WT - stallZ0) / 3
	for _, side in { -1, 1 } do
		local stallX = side * (aisle + (inner - aisle) / 2)
		for i = 0, 2 do
			local z0 = stallZ0 + i * stallLen
			solid(m, "StallWall", Vector3.new(inner - aisle, 5, 0.4), L * CFrame.new(stallX, 2.5, z0), WOOD, Enum.Material.WoodPlanks)
			-- half-height front with a gap to walk in
			solid(m, "StallFront", Vector3.new(0.4, 4.2, stallLen - 4), L * CFrame.new(side * aisle, 2.1, z0 + (stallLen - 4) / 2), WOOD, Enum.Material.WoodPlanks)
			solid(m, "StallPost", Vector3.new(0.5, 6, 0.5), L * CFrame.new(side * aisle, 3, z0), DARK_WOOD, Enum.Material.Wood)
			solid(m, "Trough", Vector3.new(1.6, 2, 4), L * CFrame.new(side * (inner - 0.9), 1, z0 + stallLen / 2), DARK_WOOD, Enum.Material.Wood)
			deco(m, "Hay", Vector3.new(inner - aisle - 1, 0.12, stallLen - 1), L * CFrame.new(stallX, 0.06, z0 + stallLen / 2), STRAW, Enum.Material.Fabric)
		end
	end
	-- the horse trader's counter just inside the doors, saddles on the wall
	local counterCf = Town.Spot("StableCounter")
	counter(m, counterCf, 6, 2.4, DARK_WOOD)
	for i, z in { 2.5, 5 } do
		solid(m, "SaddleRack", Vector3.new(1.4, 0.4, 0.4), L * CFrame.new(-inner + 0.7, 4.2 + i * 1.6, z + 6), DARK_WOOD, Enum.Material.Wood)
		deco(m, "Saddle", Vector3.new(1.6, 0.9, 1.8), L * CFrame.new(-inner + 1, 4.8 + i * 1.6, z + 6), Color3.fromRGB(110, 62, 34), Enum.Material.Leather)
	end
	local prices = { "HORSES FOR SALE" }
	for _, breed in { "Common", "Mustang" } do
		local cost = Config.Horses.ForSale[breed]
		if cost then
			table.insert(prices, `{Config.Horses.Breeds[breed].DisplayName}: {Rules.CostText(cost)}`)
		end
	end
	table.insert(prices, "We buy horses: bring yours to the rail out front")
	signBoard(m, L * CFrame.new(-inner + 0.25, 7.2, 4) * FACE_PLUS_X, 7, 4.2, prices, Color3.fromRGB(44, 34, 26))
	-- hay bales by the door
	for i = 0, 2 do
		hayBale(m, L * CFrame.new(inner - 2.4, i * 1.8, 4 + (i % 2) * 0.6) * CFrame.Angles(0, math.pi / 2, 0))
	end
	hayBale(m, L * CFrame.new(inner - 2.4, 0, 8) * CFrame.Angles(0, math.pi / 2, 0))

	lantern(m, L * CFrame.new(0, height - 2.2, 9), 26, 1)
	lantern(m, L * CFrame.new(0, height - 2.2, 24), 26, 1)

	-- hitching rail and water trough out front (sell your horse here)
	local rail = Town.Spot("StableHitchRail")
	hitchingPost(m, rail, 6)
	solid(m, "WaterTrough", Vector3.new(5, 1.6, 1.8), rail * CFrame.new(0, 0.8, -2), DARK_WOOD, Enum.Material.Wood)
	local water = deco(m, "Water", Vector3.new(4.6, 0.1, 1.4), rail * CFrame.new(0, 1.5, -2), Color3.fromRGB(70, 110, 120), Enum.Material.Glass)
	water.Transparency = 0.3
	traderSpot(s)
end

-- A post-and-rail paddock beside the stable, with a gate on the street.
local function buildCorral(parent: Instance, b: Town.Building)
	local model = Instance.new("Model")
	model.Name = b.Key
	model:SetAttribute("Building", b.Name)
	model.Parent = parent
	local W, D = b.Width, b.Depth
	local L = Town.Local(b, 0, 0, 0)
	deco(model, "CorralDirt", Vector3.new(W, 0.1, D), L * CFrame.new(0, -0.2, D / 2), Color3.fromRGB(140, 104, 70), Enum.Material.Ground)
	local gate = 8
	local function run(a: Vector3, c: Vector3)
		local length = (c - a).Magnitude
		local mid = (a + c) / 2
		local cf = L * CFrame.lookAt(mid, c)
		for _, y in { 1.8, 3.4 } do
			solid(model, "Rail", Vector3.new(0.35, 0.35, length), cf * CFrame.new(0, y, 0), WOOD, Enum.Material.Wood)
		end
		local posts = math.max(1, math.ceil(length / 6))
		for i = 0, posts do
			local p = a:Lerp(c, i / posts)
			solid(model, "FencePost", Vector3.new(0.6, 4.4, 0.6), L * CFrame.new(p + Vector3.new(0, 2.2, 0)), DARK_WOOD, Enum.Material.Wood)
		end
	end
	local x, d = W / 2, D
	run(Vector3.new(-x, 0, 0), Vector3.new(-gate / 2, 0, 0))
	run(Vector3.new(gate / 2, 0, 0), Vector3.new(x, 0, 0))
	run(Vector3.new(-x, 0, 0), Vector3.new(-x, 0, d))
	run(Vector3.new(x, 0, 0), Vector3.new(x, 0, d))
	run(Vector3.new(-x, 0, d), Vector3.new(x, 0, d))
	-- an open gate
	solid(model, "Gate", Vector3.new(0.3, 3, gate / 2), L * CFrame.new(gate / 2, 2, gate / 4 + 0.2), WOOD, Enum.Material.Wood)
	solid(model, "Trough", Vector3.new(6, 1.6, 2), L * CFrame.new(-x + 2, 0.8, d - 5) * CFrame.Angles(0, math.pi / 2, 0), DARK_WOOD, Enum.Material.Wood)
	hayBale(model, L * CFrame.new(x - 3, 0, d - 3))
	hayBale(model, L * CFrame.new(x - 3, 1.8, d - 3) * CFrame.Angles(0, 0.4, 0))
	signBoard(model, L * CFrame.new(-gate / 2 - 3.5, 2.6, -0.4), 5, 1.6, { b.Name })
end

---------------------------------------------------------------------------
-- Placeholder shops (enterable, a counter and a few things that say what
-- they'll be; trader NPCs will move in later)
---------------------------------------------------------------------------

local function comingSoon(s: Shell, z: number)
	signBoard(s.Model, s.L * CFrame.new(0, 4.5, z + 0.6), 4.6, 1.4, { "OPENING SOON", "Trader wanted" }, Color3.fromRGB(230, 220, 196), Color3.fromRGB(60, 40, 26))
end

local function placeholder(parent: Instance, b: Town.Building)
	local storeys = b.Storeys or 1
	local kind = b.Kind
	local opts: ShellOptions = {}
	local open = kind == "Blacksmith"
	if open then
		-- a forge: wide open front, no false front
		opts.Front = { door(0, b.Width - 6, 10) }
		opts.FloorColor = Color3.fromRGB(90, 80, 72)
		opts.FloorMaterial = Enum.Material.Slate
		opts.Porch = false
	elseif kind == "Church" then
		opts.Front = { door(0, 6, 9), window(-6.5, 4, 2.4, 6), window(6.5, 4, 2.4, 6) }
		opts.Left = { window(9, 4, 2.4, 6), window(17, 4, 2.4, 6), window(25, 4, 2.4, 6) }
		opts.Right = opts.Left
		opts.NoFacade = true
		opts.NoRoof = true
		opts.Height = 13
		opts.Porch = false
	end
	local s = shell(parent, b, opts)
	local m, L, W, D, inner = s.Model, s.L, s.W, s.D, s.Inner
	local counterZ = Town.CounterZ(b)

	if kind == "Church" then
		-- gable roof, bell tower, pews and an altar
		local height, rise = 13, 7
		for _, z in { WT / 2, D - WT / 2 } do
			for _, side in { -1, 1 } do
				Parts.Make("WedgePart", {
					Name = "Gable",
					Size = Vector3.new(WT, rise, W / 2),
					CFrame = L * CFrame.new(side * W / 4, height + rise / 2, z) * CFrame.Angles(0, side * -math.pi / 2, 0),
					Color = b.Color,
					Material = Enum.Material.WoodPlanks,
					Parent = m,
				})
			end
		end
		local slope = math.atan(rise / (W / 2))
		local slab = math.sqrt((W / 2) ^ 2 + rise ^ 2) + 1
		for _, side in { -1, 1 } do
			solid(m, "Roof", Vector3.new(slab, 0.6, D + 1.4), L * CFrame.new(side * W / 4, height + rise / 2 + 0.35, D / 2) * CFrame.Angles(0, 0, side * -slope), ROOF, Enum.Material.WoodPlanks)
		end
		local towerCf = L * CFrame.new(0, height, 3)
		solid(m, "BellTower", Vector3.new(6, 10, 6), towerCf * CFrame.new(0, rise + 5, 0), b.Color, Enum.Material.WoodPlanks)
		deco(m, "Belfry", Vector3.new(6.4, 0.4, 6.4), towerCf * CFrame.new(0, rise + 10.2, 0), TRIM)
		cylinder(m, "Spire", towerCf * CFrame.new(0, rise + 10.4, 0), 4.6, 1, ROOF, Enum.Material.WoodPlanks, true)
		cylinder(m, "SpireTop", towerCf * CFrame.new(0, rise + 11.4, 0), 2.6, 4, ROOF, Enum.Material.WoodPlanks, true)
		deco(m, "Cross", Vector3.new(0.4, 3, 0.4), towerCf * CFrame.new(0, rise + 16.9, 0), TRIM)
		deco(m, "Cross", Vector3.new(1.8, 0.4, 0.4), towerCf * CFrame.new(0, rise + 17.6, 0), TRIM)
		signBoard(m, L * CFrame.new(0, 10.6, -0.55), 8, 1.8, { b.Name })
		for row = 0, 4 do
			for _, side in { -1, 1 } do
				bench(m, L * CFrame.new(side * 4.6, 0, 7 + row * 3.6) * FACE_BACK, 6.4)
			end
		end
		solid(m, "Altar", Vector3.new(6, 3.4, 2.4), L * CFrame.new(0, 1.7, D - 4), TRIM, Enum.Material.Wood)
		deco(m, "AltarCross", Vector3.new(0.4, 4, 0.3), L * CFrame.new(0, 8, D - WT - 0.3), BRASS, Enum.Material.Metal)
		deco(m, "AltarCross", Vector3.new(2.4, 0.4, 0.3), L * CFrame.new(0, 8.8, D - WT - 0.3), BRASS, Enum.Material.Metal)
		lantern(m, L * CFrame.new(0, 10.5, D / 2), 26, 1.5)
		return
	end

	if not open then
		openDoor(s, 0)
	end
	if storeys >= 2 then
		-- upstairs isn't open yet: a ceiling across the ground floor
		solid(m, "Ceiling", Vector3.new(inner * 2, 1, D - 2 * WT), L * CFrame.new(0, H - 0.5, D / 2), FLOOR_WOOD, Enum.Material.WoodPlanks)
		balcony(s)
	end

	if kind == "Blacksmith" then
		-- forge with glowing coals, a chimney, anvil, quench barrel and tool rack
		local forgeCf = L * CFrame.new(-W / 2 + 4.5, 0, D - 5)
		solid(m, "Forge", Vector3.new(5, 3, 4), forgeCf * CFrame.new(0, 1.5, 0), Color3.fromRGB(110, 70, 56), Enum.Material.Brick)
		local coals = deco(m, "Coals", Vector3.new(3.6, 0.3, 2.6), forgeCf * CFrame.new(0, 3.1, 0), Color3.fromRGB(255, 120, 40), Enum.Material.Neon)
		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(255, 130, 60)
		glow.Range = 16
		glow.Brightness = 2
		glow.Parent = coals
		solid(m, "Hood", Vector3.new(4, 2.4, 3.4), forgeCf * CFrame.new(0, 7.2, 0.2), Color3.fromRGB(96, 62, 50), Enum.Material.Brick)
		solid(m, "Chimney", Vector3.new(2.2, 9, 2.2), forgeCf * CFrame.new(0, 12.9, 0.6), Color3.fromRGB(110, 70, 56), Enum.Material.Brick)
		local anvilCf = L * CFrame.new(0, 0, D - 9)
		cylinder(m, "Stump", anvilCf, 2, 2, Color3.fromRGB(100, 72, 48), Enum.Material.Wood, true)
		solid(m, "Anvil", Vector3.new(2.6, 1, 1), anvilCf * CFrame.new(0, 2.5, 0), IRON, Enum.Material.Metal)
		barrel(m, L * CFrame.new(W / 2 - 3, 0, D - 4), Color3.fromRGB(90, 66, 44))
		solid(m, "ToolRack", Vector3.new(0.4, 4, 8), L * CFrame.new(inner - 0.3, 5, D / 2), DARK_WOOD, Enum.Material.Wood)
		for i = 0, 3 do
			deco(m, "Tongs", Vector3.new(0.2, 2.6, 0.2), L * CFrame.new(inner - 0.6, 4.8, D / 2 - 3 + i * 2), IRON, Enum.Material.Metal)
		end
		traderSpot(s)
		return
	end

	counter(m, L * CFrame.new(0, 0, counterZ), math.min(W - 6, 14), 2.4)
	comingSoon(s, counterZ)
	lantern(m, L * CFrame.new(0, H - 2, D / 2), 22, 1)

	if kind == "Bank" then
		-- teller bars on the counter and a big safe at the back
		for i = -3, 3 do
			deco(m, "TellerBar", Vector3.new(0.12, 2.6, 0.12), L * CFrame.new(i * 1.6, 5.1, counterZ + 1.2), BRASS, Enum.Material.Metal)
		end
		local safeCf = L * CFrame.new(-inner + 3, 0, D - WT - 2)
		solid(m, "Safe", Vector3.new(5, 6.5, 3), safeCf * CFrame.new(0, 3.25, 0), Color3.fromRGB(40, 44, 40), Enum.Material.Metal)
		cylinder(m, "SafeDial", safeCf * CFrame.new(0, 3.6, -1.6) * CFrame.Angles(math.pi / 2, 0, 0), 1.4, 0.2, BRASS, Enum.Material.Metal)
	elseif kind == "Sheriff" then
		-- a jail cell in the back corner and wanted posters
		local cellX0 = 3
		local cellZ = D - 8
		for i = 0, math.floor((inner - cellX0) / 0.8) do
			solid(m, "CellBar", Vector3.new(0.2, 9, 0.2), L * CFrame.new(cellX0 + i * 0.8, 4.5, cellZ), IRON, Enum.Material.Metal)
		end
		for i = 0, 8 do
			solid(m, "CellBar", Vector3.new(0.2, 9, 0.2), L * CFrame.new(cellX0, 4.5, cellZ + i * 0.8), IRON, Enum.Material.Metal)
		end
		bench(m, L * CFrame.new(inner - 1.6, 0, D - 4) * FACE_MINUS_X, 4)
		for i = 0, 2 do
			signBoard(m, L * CFrame.new(-inner + 0.2, 6.5, 4 + i * 2.6) * FACE_PLUS_X, 2, 2.6, { "WANTED", "Dead or alive" }, Color3.fromRGB(226, 212, 176), Color3.fromRGB(60, 30, 20))
		end
	elseif kind == "PostOffice" then
		-- pigeonholes behind the counter
		local wallCf = L * CFrame.new(0, 0, D - WT - 0.6)
		solid(m, "Pigeonholes", Vector3.new(10, 6, 1.2), wallCf * CFrame.new(0, 5, 0), DARK_WOOD, Enum.Material.Wood)
		for row = 0, 3 do
			for col = 0, 5 do
				if (row + col) % 3 ~= 0 then
					deco(m, "Letter", Vector3.new(1.2, 0.6, 0.2), wallCf * CFrame.new(-4.2 + col * 1.7, 2.9 + row * 1.4 + 0.3, -0.62), Color3.fromRGB(236, 228, 206), Enum.Material.SmoothPlastic)
				end
			end
		end
	elseif kind == "Hotel" then
		-- a key board behind the front desk and a couch
		solid(m, "KeyBoard", Vector3.new(6, 3, 0.3), L * CFrame.new(0, 6, D - WT - 0.2), DARK_WOOD, Enum.Material.Wood)
		bench(m, L * CFrame.new(-inner + 1.6, 0, 6) * FACE_PLUS_X, 6)
		solid(m, "StairsUp", Vector3.new(4, 11, 6), L * CFrame.new(inner - 2, 5.5, D - WT - 3), DARK_WOOD, Enum.Material.WoodPlanks)
	elseif kind == "Assay" then
		deco(m, "Scales", Vector3.new(2.4, 0.2, 1), L * CFrame.new(0, 4.6, counterZ + 1.2), BRASS, Enum.Material.Metal)
		deco(m, "ScalesPost", Vector3.new(0.2, 1, 0.2), L * CFrame.new(0, 4.1, counterZ + 1.2), BRASS, Enum.Material.Metal)
		for i = 0, 3 do
			deco(m, "Nugget", Vector3.new(0.5, 0.4, 0.5), L * CFrame.new(-3 + i * 0.6, 3.95, counterZ + 1) * CFrame.Angles(0, i, 0), Color3.fromRGB(232, 190, 60), Enum.Material.Metal)
		end
	elseif kind == "Barber" then
		-- a barber's chair, a mirror and a striped pole out front
		local seat = Parts.Make("Seat", {
			Name = "BarberChair",
			Size = Vector3.new(2.2, 0.5, 2.2),
			CFrame = L * CFrame.new(-3, 2.2, D - 5),
			Color = Color3.fromRGB(140, 30, 30),
			Material = Enum.Material.Leather,
			Parent = m,
		})
		deco(m, "ChairBack", Vector3.new(2.2, 3, 0.4), seat.CFrame * CFrame.new(0, 1.6, 1), Color3.fromRGB(140, 30, 30), Enum.Material.Leather)
		cylinder(m, "ChairBase", L * CFrame.new(-3, 0, D - 5), 1.4, 2, IRON, Enum.Material.Metal, true)
		local mirror = deco(m, "Mirror", Vector3.new(4, 3, 0.15), L * CFrame.new(-3, 6.5, D - WT - 0.1), Color3.fromRGB(190, 200, 205), Enum.Material.Glass)
		mirror.Reflectance = 0.5
		local poleCf = L * CFrame.new(W / 2 - 1.2, 0, -1.2)
		for i = 0, 5 do
			cylinder(m, "BarberPole", poleCf * CFrame.new(0, 3 + i * 0.6, 0), 0.6, 0.6, if i % 2 == 0 then Color3.fromRGB(190, 30, 30) else Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic)
		end
	elseif kind == "Gunsmith" then
		-- rifles on a rack behind the counter
		for i = 0, 4 do
			deco(m, "RackedRifle", Vector3.new(0.3, 5, 0.3), L * CFrame.new(-4 + i * 2, 6, D - WT - 0.4) * CFrame.Angles(0, 0, 0.12), Color3.fromRGB(60, 40, 28))
			deco(m, "RackedBarrel", Vector3.new(0.18, 2.6, 0.18), L * CFrame.new(-4 + i * 2 + 0.28, 8.9, D - WT - 0.4) * CFrame.Angles(0, 0, 0.12), IRON, Enum.Material.Metal)
		end
		deco(m, "GunRack", Vector3.new(11, 0.4, 0.8), L * CFrame.new(0, 3.6, D - WT - 0.5), DARK_WOOD)
	elseif kind == "Doctor" then
		solid(m, "Cot", Vector3.new(7, 2, 3), L * CFrame.new(-4, 1, D - WT - 1.6), Color3.fromRGB(226, 222, 210), Enum.Material.Fabric)
		solid(m, "Cabinet", Vector3.new(4, 7, 1.4), L * CFrame.new(inner - 3, 3.5, D - WT - 0.7), Color3.fromRGB(220, 214, 200), Enum.Material.Wood)
		for i = 0, 4 do
			cylinder(m, "Bottle", L * CFrame.new(inner - 4.6 + i * 0.8, 7, D - WT - 1.5), 0.4, 0.9, Color3.fromRGB(70, 110, 140), Enum.Material.Glass)
		end
	elseif kind == "Undertaker" then
		for i = 0, 2 do
			solid(m, "Coffin", Vector3.new(2.4, 6.4, 1), L * CFrame.new(-inner + 2 + i * 3, 3.3, D - WT - 1) * CFrame.Angles(-0.12, 0, 0), Color3.fromRGB(70, 46, 32), Enum.Material.Wood)
		end
	elseif kind == "Trading" then
		-- hides on the wall, crates and kegs of powder
		for i = 0, 2 do
			deco(m, "Hide", Vector3.new(0.15, 4, 3), L * CFrame.new(-inner + 0.2, 6.5, 4 + i * 4) * CFrame.Angles(0.1 * i, 0, 0), Color3.fromRGB(150, 110, 72), Enum.Material.Fabric)
		end
		crate(m, L * CFrame.new(inner - 2.5, 0, 5))
		crate(m, L * CFrame.new(inner - 2.5, 2.4, 5), 2)
		Parts.Barrel(L * CFrame.new(inner - 2.5, 0, 9), { Parent = m })
	end
	traderSpot(s)
end

---------------------------------------------------------------------------
-- Street, boardwalks, arches and odds and ends
---------------------------------------------------------------------------

-- Plank walks in front of the buildings that have them, merged across alleys.
local function buildBoardwalks(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Boardwalks"
	folder.Parent = parent
	for _, side in { "North", "South" } do
		local spans = {}
		for _, b in Town.Buildings do
			if b.Side == side and b.Boardwalk ~= false then
				table.insert(spans, { b.X - b.Width / 2 - 1.5, b.X + b.Width / 2 + 1.5 })
			end
		end
		table.sort(spans, function(a, c)
			return a[1] < c[1]
		end)
		local merged = {}
		for _, sp in spans do
			local last = merged[#merged]
			if last and sp[1] - last[2] < 8 then
				last[2] = math.max(last[2], sp[2])
			else
				table.insert(merged, { sp[1], sp[2] })
			end
		end
		local sign = if side == "North" then -1 else 1
		local zMid = sign * (Town.StreetWidth / 2 + Town.BoardwalkWidth / 2)
		local fy = Town.FloorY
		for _, sp in merged do
			local len = sp[2] - sp[1]
			local xMid = (sp[1] + sp[2]) / 2
			solid(folder, "Boardwalk", Vector3.new(len, fy + 0.6, Town.BoardwalkWidth), CFrame.new(xMid, (fy - 0.6) / 2, zMid), BOARDWALK, Enum.Material.WoodPlanks)
			-- a step along the street edge and at each end
			solid(folder, "BoardwalkStep", Vector3.new(len, fy / 2 + 0.6, 1.2), CFrame.new(xMid, (fy / 2 - 0.6) / 2, sign * (Town.StreetWidth / 2 - 0.6)), BOARDWALK:Lerp(Color3.new(0, 0, 0), 0.1), Enum.Material.WoodPlanks)
			for _, x in { sp[1] - 0.6, sp[2] + 0.6 } do
				solid(folder, "BoardwalkStep", Vector3.new(1.2, fy / 2 + 0.6, Town.BoardwalkWidth), CFrame.new(x, (fy / 2 - 0.6) / 2, zMid), BOARDWALK:Lerp(Color3.new(0, 0, 0), 0.1), Enum.Material.WoodPlanks)
			end
		end
	end
end

-- The welcome arch over each end of the street.
local function buildArch(parent: Instance, x: number)
	local half = Town.StreetWidth / 2 + 1.5
	for _, z in { -half, half } do
		solid(parent, "ArchPost", Vector3.new(1.6, 20, 1.6), CFrame.new(x, 10, z), DARK_WOOD, Enum.Material.Wood)
	end
	solid(parent, "ArchBeam", Vector3.new(1.4, 1.4, half * 2 + 4), CFrame.new(x, 19.5, 0), DARK_WOOD, Enum.Material.Wood)
	-- the board spans the street; its faces look east and west
	local board = deco(parent, "ArchSign", Vector3.new(22, 4.4, 0.4), CFrame.new(x, 16.4, 0) * CFrame.Angles(0, math.pi / 2, 0), SIGN_BOARD, Enum.Material.Wood)
	paint(board, { "TRADING POST", "No fighting in town" }, nil, Enum.NormalId.Front)
	paint(board, { "TRADING POST", "No fighting in town" }, nil, Enum.NormalId.Back)
	for _, z in { -6, 6 } do
		deco(parent, "ArchChain", Vector3.new(0.12, 2.3, 0.12), CFrame.new(x, 17.9 + 0.5, z), IRON, Enum.Material.Metal)
	end
end

local function buildWaterTower(parent: Instance, pos: Vector3)
	local base = CFrame.new(pos)
	for _, dx in { -3, 3 } do
		for _, dz in { -3, 3 } do
			solid(parent, "TowerLeg", Vector3.new(0.8, 16, 0.8), base * CFrame.new(dx, 8, dz), DARK_WOOD, Enum.Material.Wood)
		end
	end
	solid(parent, "TowerDeck", Vector3.new(8, 0.6, 8), base * CFrame.new(0, 16.3, 0), WOOD, Enum.Material.WoodPlanks)
	cylinder(parent, "Tank", base * CFrame.new(0, 16.6, 0), 7.4, 7, Color3.fromRGB(120, 84, 54), Enum.Material.WoodPlanks, true)
	for _, y in { 1.5, 4, 6.4 } do
		cylinder(parent, "TankHoop", base * CFrame.new(0, 16.6 + y, 0), 7.6, 0.25, IRON, Enum.Material.Metal)
	end
	cylinder(parent, "TankLid", base * CFrame.new(0, 23.6, 0), 8, 0.4, ROOF, Enum.Material.WoodPlanks, true)
end

local BUILDERS = {
	Saloon = buildSaloon,
	GeneralStore = buildGeneralStore,
	AuctionHouse = buildAuctionHouse,
	Stable = buildStable,
	Corral = buildCorral,
}

-- Builds the whole town into a "TradingPost" folder under map (the roads
-- out of town are added by MapBuilder).
function TownBuilder.Build(map: Instance): Folder
	rng = Random.new(1876) -- same goods on the shelves every build
	local town = Instance.new("Folder")
	town.Name = "TradingPost"
	town.Parent = map

	-- bare dirt under the whole town, and the main street
	deco(town, "TownGround", Vector3.new(Town.StreetHalfLength * 2 - 20, 0.2, 2 * (Town.FrontZ + 38)), CFrame.new(0, 0.02, 0), Color3.fromRGB(166, 132, 94), Enum.Material.Ground)
	deco(town, "MainStreet", Vector3.new(Town.StreetHalfLength * 2, 0.2, Town.StreetWidth), CFrame.new(0, 0.06, 0), DIRT, Enum.Material.Ground)

	-- Lobby spawn for players who haven't picked a faction yet (middle of the street)
	local lobby = Instance.new("SpawnLocation")
	lobby.Name = "LobbySpawn"
	lobby.Anchored = true
	lobby.Size = Vector3.new(12, 1, 12)
	lobby.Position = Vector3.new(0, 0.5, 0)
	lobby.Neutral = false
	lobby.TeamColor = BrickColor.new(Config.ChoosingTeam.TeamColor)
	lobby.AllowTeamChangeOnTouch = false
	lobby.Duration = 0
	lobby.Color = Color3.fromRGB(160, 122, 84)
	lobby.Material = Enum.Material.WoodPlanks
	lobby.Parent = town

	local buildings = Instance.new("Folder")
	buildings.Name = "Buildings"
	buildings.Parent = town
	for _, b in Town.Buildings do
		local builder = BUILDERS[b.Kind]
		if builder then
			builder(buildings, b)
		else
			placeholder(buildings, b)
		end
	end
	buildBoardwalks(town)

	local extras = Instance.new("Folder")
	extras.Name = "StreetProps"
	extras.Parent = town
	buildArch(extras, -Town.EntranceX)
	buildArch(extras, Town.EntranceX)
	buildWaterTower(extras, Vector3.new(118, 0, -36))
	-- hitching posts along the street in front of the shops (the place owner's model)
	for _, key in { "GeneralStore", "Bank", "SheriffOffice", "PostOffice", "Hotel", "AssayOffice", "AuctionHouse", "Gunsmith", "TradingCompany" } do
		local b = Town.Get(key)
		if b then
			local side = if b.Side == "North" then -1 else 1
			hitchingPost(extras, CFrame.new(b.X, 0, side * (Town.StreetWidth / 2 - 2.5)), 5)
		end
	end
	-- stacks of crates by the blacksmith, the water tower and both ends of the street
	for _, spot in {
		CFrame.new(-55, 0, -18) * CFrame.Angles(0, math.rad(8), 0),
		CFrame.new(-40, 0, -18.5) * CFrame.Angles(0, math.rad(-80), 0),
		CFrame.new(111, 0, -25) * CFrame.Angles(0, math.rad(30), 0),
		CFrame.new(-124, 0, 20) * CFrame.Angles(0, math.rad(95), 0),
		CFrame.new(122, 0, 22) * CFrame.Angles(0, math.rad(-15), 0),
	} do
		asset(extras, "Crates", spot)
	end
	-- a few barrels and a water trough along the street
	for _, p in { Vector3.new(-30, 0, -13), Vector3.new(36, 0, 13), Vector3.new(-62, 0, 13) } do
		solid(extras, "StreetTrough", Vector3.new(5, 1.6, 1.8), CFrame.new(p + Vector3.new(0, 0.8, 0)), DARK_WOOD, Enum.Material.Wood)
		local water = deco(extras, "Water", Vector3.new(4.6, 0.1, 1.4), CFrame.new(p + Vector3.new(0, 1.5, 0)), Color3.fromRGB(70, 110, 120), Enum.Material.Glass)
		water.Transparency = 0.3
	end
	return town
end

return TownBuilder
