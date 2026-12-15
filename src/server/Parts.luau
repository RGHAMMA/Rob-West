-- Parts: small helpers for building placeholder art out of primitive parts.
local Parts = {}

function Parts.Make(className: string, props: { [string]: any }): BasePart
	local p = Instance.new(className) :: BasePart
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local parent = props.Parent
	for key, value in props do
		if key ~= "Parent" then
			(p :: any)[key] = value
		end
	end
	p.Parent = parent
	return p
end

function Parts.Block(props: { [string]: any }): BasePart
	return Parts.Make("Part", props)
end

-- A flat disc lying on the ground. topY is where its top surface sits.
function Parts.Disc(center: Vector3, radius: number, thickness: number, topY: number, props: { [string]: any }): BasePart
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(thickness, radius * 2, radius * 2)
	props.CFrame = CFrame.new(center.X, topY - thickness / 2, center.Z) * CFrame.Angles(0, 0, math.rad(90))
	return Parts.Make("Part", props)
end

-- An upright cylinder (posts, trunks, cacti) standing on the ground at baseY.
function Parts.Post(base: Vector3, radius: number, height: number, props: { [string]: any }): BasePart
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(height, radius * 2, radius * 2)
	props.CFrame = CFrame.new(base + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	return Parts.Make("Part", props)
end

-- A powder-keg barrel standing upright. cf is the centre of its base; the
-- barrel is about 3.4 studs tall at scale 1 (bulging staves, iron hoops, a
-- red powder band and a stencilled plate). Returns the main body part.
-- opts: Parent (required), Scale, Label (plate text), Band (Color3), Lying (on its side)
function Parts.Barrel(cf: CFrame, opts: { [string]: any }): BasePart
	local s = opts.Scale or 1
	local parent = opts.Parent
	local height = 3.4 * s
	local base = if opts.Lying then cf * CFrame.new(0, 1.45 * s, 0) * CFrame.Angles(math.rad(90), 0, 0) * CFrame.new(0, -height / 2, 0) else cf
	local function ring(y: number, diameter: number, thick: number, props)
		props.Shape = Enum.PartType.Cylinder
		props.Size = Vector3.new(thick, diameter, diameter)
		props.CFrame = base * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.rad(90))
		props.Parent = parent
		props.CanCollide = props.CanCollide or false
		return Parts.Make("Part", props)
	end
	local oak = Color3.fromRGB(120, 78, 44)
	local iron = Color3.fromRGB(48, 46, 44)
	-- staves: a slim cylinder with a fatter belly in the middle
	local body = ring(height / 2, 2.5 * s, height, { Name = "PowderKeg", Color = oak, Material = Enum.Material.WoodPlanks, CanCollide = true })
	ring(height / 2, 2.8 * s, height * 0.5, { Name = "Belly", Color = oak, Material = Enum.Material.WoodPlanks })
	ring(height / 2, 2.68 * s, height * 0.72, { Name = "Staves", Color = oak:Lerp(Color3.new(0, 0, 0), 0.08), Material = Enum.Material.WoodPlanks })
	-- iron hoops near each end and either side of the belly
	for _, y in { 0.2, height - 0.2 } do
		ring(y * 1, 2.62 * s, 0.22 * s, { Name = "Hoop", Color = iron, Material = Enum.Material.Metal })
	end
	for _, y in { height * 0.3, height * 0.7 } do
		ring(y, 2.86 * s, 0.2 * s, { Name = "Hoop", Color = iron, Material = Enum.Material.Metal })
	end
	-- red powder band round the middle
	ring(height / 2, 2.84 * s, 0.55 * s, { Name = "PowderBand", Color = opts.Band or Color3.fromRGB(160, 32, 28), Material = Enum.Material.SmoothPlastic })
	-- lid with a bung
	ring(height + 0.03 * s, 2.2 * s, 0.1 * s, { Name = "Lid", Color = oak:Lerp(Color3.new(0, 0, 0), 0.25), Material = Enum.Material.Wood })
	Parts.Make("Part", {
		Name = "Bung",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.22 * s, 0.45 * s, 0.45 * s),
		CFrame = base * CFrame.new(0.55 * s, height + 0.12 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(70, 50, 30),
		Material = Enum.Material.Wood,
		CanCollide = false,
		Parent = parent,
	})
	-- stencilled plate on the belly
	local plate = Parts.Make("Part", {
		Name = "KegPlate",
		Size = Vector3.new(1.3 * s, 0.75 * s, 0.05),
		CFrame = base * CFrame.new(0, height / 2, -1.43 * s),
		Color = Color3.fromRGB(222, 200, 150),
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
		Parent = parent,
	})
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.PixelsPerStud = 60
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.LightInfluence = 1
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = opts.Label or "XXX\nPOWDER"
	text.TextScaled = true
	text.Font = Enum.Font.Fondamento
	text.TextColor3 = Color3.fromRGB(120, 20, 15)
	text.Parent = gui
	gui.Parent = plate
	return body
end

-- A floating text label above a part.
function Parts.Label(adornee: BasePart, text: string, color: Color3?, maxDistance: number?, heightOffset: number?)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(220, 50)
	gui.StudsOffset = Vector3.new(0, heightOffset or 3, 0)
	gui.AlwaysOnTop = false
	gui.MaxDistance = maxDistance or 120
	gui.Adornee = adornee
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = color or Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Parent = gui
	gui.Parent = adornee
	return gui
end

-- A lit bundle of dynamite at cf (the place owner's Dynamite model, its fuse already
-- burning; a red stick with sparks if the model isn't in the place).
-- Destroy what it returns when it goes off.
function Parts.PlantedDynamite(cf: CFrame, parent: Instance): Instance
	local Assets = require(game:GetService("ReplicatedStorage").Shared.Assets)
	local bundle = Assets.Clone("Dynamite")
	if bundle then
		bundle:PivotTo(cf * CFrame.new(0, -0.7, 0))
		Assets.SetFlags(bundle, { Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false })
		bundle.Name = "Dynamite"
		bundle.Parent = parent
		return bundle
	end
	local stick = Parts.Block({
		Name = "Dynamite",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.4, 0.5, 0.5),
		CFrame = cf,
		Color = Color3.fromRGB(200, 40, 40),
		CanCollide = false,
		Parent = parent,
	})
	local sparks = Instance.new("Sparkles")
	sparks.SparkleColor = Color3.fromRGB(255, 200, 80)
	sparks.Parent = stick
	return stick
end

return Parts
