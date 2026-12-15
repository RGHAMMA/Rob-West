--[[
	AnimalModels: deer and buffalo. When the place owner's store models are in
	ReplicatedStorage > Assets (Deer, Buffalo) those are used (see meshAnimal);
	otherwise they're built from parts, shaped like the real animals:

	  Deer:    slim tan body with a pale belly and white tail, long thin legs,
	           neck held up, big ears; about half are bucks with antlers.
	  Buffalo: big and heavy, a tall shoulder hump under a shaggy dark coat,
	           low head with a beard and short curved horns, tufted tail.

	Legs, neck and tail hang on Motor6D joints named like the horses' ones, and
	the model is tagged "Gaited", so every player's screen animates the walk,
	trot and gallop (see client HorseAnimation). Only the body is anchored.

	BodyHeight (an attribute) is how far the body's centre sits above the
	ground; whoever moves the animal keeps it that high over the terrain.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Parts = require(script.Parent.Parts)
local Assets = require(ReplicatedStorage.Shared.Assets)

local AnimalModels = {}

AnimalModels.GaitTag = "Gaited"

type Spec = {
	Name: string,
	Body: Vector3,
	Color: Color3,
	LegColor: Color3,
	HoofColor: Color3,
	UpperLeg: Vector3,
	LowerLeg: Vector3,
	LegX: number,
	FrontZ: number,
	HindZ: number,
	StrideScale: number, -- how much faster its legs cycle than a horse's at the same speed
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- Builds the body and four jointed legs. Returns the model, body and helpers
-- for adding the rest (in the body's space).
local function quadruped(spec: Spec, cf: CFrame)
	local model = Instance.new("Model")
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- arrives whole, legs and all
	model.Name = spec.Name
	local hoofHeight = 0.25
	local bodyHeight = spec.Body.Y / 2 - 0.15 + spec.UpperLeg.Y + spec.LowerLeg.Y + hoofHeight - 0.1
	local body = Parts.Block({
		Name = "Body",
		Size = spec.Body,
		CFrame = cf * CFrame.new(0, bodyHeight, 0),
		Color = spec.Color,
		Material = Enum.Material.Fabric,
		Parent = model,
	})

	local function part(name: string, size: Vector3, offset: CFrame, color: Color3, shape: Enum.PartType?): BasePart
		local p = Parts.Block({
			Name = name,
			Size = size,
			CFrame = body.CFrame * offset,
			Color = color,
			Material = Enum.Material.Fabric,
			CanCollide = false,
			Parent = model,
		})
		if shape then
			p.Shape = shape
		end
		return p
	end
	local function weldTo(base: BasePart, p: BasePart)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = base
		weld.Part1 = p
		weld.Parent = p
	end
	local function motor(name: string, base: BasePart, p: BasePart, pivotInBody: CFrame)
		local m = Instance.new("Motor6D")
		m.Name = name
		m.Part0 = base
		m.Part1 = p
		m.C0 = base.CFrame:ToObjectSpace(body.CFrame * pivotInBody)
		m.C1 = p.CFrame:ToObjectSpace(body.CFrame * pivotInBody)
		m.Parent = base
	end

	local hipY = -spec.Body.Y / 2 + 0.15
	for _, x in { -spec.LegX, spec.LegX } do
		for _, z in { spec.FrontZ, spec.HindZ } do
			local side = if x < 0 then "Left" else "Right"
			local ends = if z == spec.FrontZ then "Front" else "Hind"
			local upperY = hipY - spec.UpperLeg.Y / 2
			local kneeY = hipY - spec.UpperLeg.Y
			local lowerY = kneeY - spec.LowerLeg.Y / 2
			local upper = part(`{ends}{side}Leg`, spec.UpperLeg, CFrame.new(x, upperY, z), spec.LegColor)
			motor(`{ends}{side}Hip`, body, upper, CFrame.new(x, hipY, z))
			local lower = part(`{ends}{side}Shin`, spec.LowerLeg, CFrame.new(x, lowerY, z), spec.LegColor)
			motor(`{ends}{side}Knee`, upper, lower, CFrame.new(x, kneeY, z))
			local hoof = part(
				"Hoof",
				Vector3.new(spec.LowerLeg.X * 1.1, hoofHeight, spec.LowerLeg.Z * 1.25),
				CFrame.new(x, kneeY - spec.LowerLeg.Y - hoofHeight / 2 + 0.05, z - 0.03),
				spec.HoofColor
			)
			weldTo(lower, hoof)
		end
	end

	model.PrimaryPart = body
	model:SetAttribute("BodyHeight", bodyHeight)
	model:SetAttribute("StrideScale", spec.StrideScale)
	return model, body, part, weldTo, motor
end

-- Anchor only the body so the jointed parts can swing.
local function finish(model: Model)
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = p.Name == "Body"
			p.CanCollide = p.Name == "Body"
		end
	end
	CollectionService:AddTag(model, AnimalModels.GaitTag)
end

-- The store model (ReplicatedStorage > Assets), if it's there: an invisible
-- Body box carries the game logic (it's what gets moved, anchored and
-- collides), and the model is welded on with its feet on the ground. If the
-- model is rigged (Config.Assets.Models[name].Rig), every player's screen
-- animates its legs like the horses' (client HorseAnimation).
local function meshAnimal(name: string, assetName: string, cf: CFrame, scale: number?, strideScale: number): Model?
	local visual = Assets.Clone(assetName, scale)
	if not visual then
		return nil
	end
	local size = Assets.Size(visual)
	local model = Instance.new("Model")
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- arrives whole, legs and all
	model.Name = name
	local bodyHeight = size.Y * 0.5
	local body = Parts.Block({
		Name = "Body",
		Size = Vector3.new(size.X * 0.8, size.Y * 0.45, size.Z * 0.75),
		CFrame = cf * CFrame.new(0, bodyHeight, 0),
		Color = Color3.new(1, 1, 1),
		Parent = model,
	})
	body.Transparency = 1
	body.Anchored = true
	body.CanCollide = true
	visual:PivotTo(cf)
	Assets.WeldTo(visual, body)
	visual.Name = "Visual"
	visual.Parent = model
	model.PrimaryPart = body
	model:SetAttribute("BodyHeight", bodyHeight)
	model:SetAttribute("StrideScale", strideScale)
	model:SetAttribute("AssetName", assetName)
	CollectionService:AddTag(model, AnimalModels.GaitTag)
	return model
end

---------------------------------------------------------------------------

function AnimalModels.Deer(cf: CFrame, rng: Random): Model
	local mesh = meshAnimal("Deer", "Deer", cf, rng:NextNumber(0.92, 1.05), 1.8)
	if mesh then
		return mesh
	end
	local coat = rgb(160, 108, 64):Lerp(rgb(130, 90, 58), rng:NextNumber(0, 1))
	local pale = rgb(236, 226, 206)
	local spec: Spec = {
		Name = "Deer",
		Body = Vector3.new(1.3, 1.5, 3.4),
		Color = coat,
		LegColor = coat:Lerp(rgb(70, 50, 36), 0.25),
		HoofColor = rgb(40, 32, 28),
		UpperLeg = Vector3.new(0.38, 1.35, 0.42),
		LowerLeg = Vector3.new(0.24, 1.4, 0.26),
		LegX = 0.42,
		FrontZ = -1.3,
		HindZ = 1.25,
		StrideScale = 1.8,
	}
	local model, body, part, weldTo, motor = quadruped(spec, cf)
	weldTo(body, part("Belly", Vector3.new(1.1, 0.3, 2.6), CFrame.new(0, -0.66, 0), pale))
	weldTo(body, part("Haunch", Vector3.new(1.4, 1.4, 1.2), CFrame.new(0, 0.08, 1.2), coat))

	-- neck up and forward; the head, ears and antlers ride on it
	local neck = part("Neck", Vector3.new(0.6, 1.7, 0.7), CFrame.new(0, 0.95, -1.75) * CFrame.Angles(math.rad(-28), 0, 0), coat)
	motor("NeckJoint", body, neck, CFrame.new(0, 0.4, -1.45))
	local head = part("Head", Vector3.new(0.62, 0.62, 1.0), CFrame.new(0, 1.85, -2.3), coat)
	weldTo(neck, head)
	weldTo(neck, part("Muzzle", Vector3.new(0.42, 0.4, 0.55), CFrame.new(0, 1.72, -2.95), coat:Lerp(rgb(60, 44, 34), 0.3)))
	weldTo(neck, part("Nose", Vector3.new(0.3, 0.2, 0.1), CFrame.new(0, 1.8, -3.24), rgb(30, 26, 24)))
	weldTo(neck, part("Throat", Vector3.new(0.45, 0.5, 0.2), CFrame.new(0, 1.15, -2.05) * CFrame.Angles(math.rad(-28), 0, 0), pale))
	for _, side in { -1, 1 } do
		weldTo(neck, part("Ear", Vector3.new(0.12, 0.55, 0.32), CFrame.new(side * 0.42, 2.25, -2.05) * CFrame.Angles(0, 0, math.rad(side * -40)), coat))
		weldTo(neck, part("Eye", Vector3.new(0.08, 0.12, 0.12), CFrame.new(side * 0.31, 1.95, -2.5), rgb(20, 18, 18)))
	end
	if rng:NextNumber() < 0.5 then
		-- a buck: two branching antlers
		local antler = rgb(214, 196, 160)
		for _, side in { -1, 1 } do
			local beam = part("Antler", Vector3.new(0.1, 1.0, 0.1), CFrame.new(side * 0.32, 2.55, -2.15) * CFrame.Angles(math.rad(-15), 0, math.rad(side * -25)), antler)
			weldTo(neck, beam)
			weldTo(neck, part("Antler", Vector3.new(0.09, 0.5, 0.09), CFrame.new(side * 0.4, 2.75, -2.45) * CFrame.Angles(math.rad(-55), 0, math.rad(side * -10)), antler))
			weldTo(neck, part("Antler", Vector3.new(0.09, 0.45, 0.09), CFrame.new(side * 0.6, 3.0, -2.1) * CFrame.Angles(math.rad(10), 0, math.rad(side * -45)), antler))
		end
		model:SetAttribute("Buck", true)
	end
	local tail = part("Tail", Vector3.new(0.3, 0.5, 0.2), CFrame.new(0, 0.45, 1.85) * CFrame.Angles(math.rad(30), 0, 0), pale)
	motor("TailJoint", body, tail, CFrame.new(0, 0.6, 1.75))

	finish(model)
	return model
end

function AnimalModels.Buffalo(cf: CFrame, rng: Random, scale: number?): Model
	local mesh = meshAnimal("Buffalo", "Buffalo", cf, rng:NextNumber(0.92, 1.08), 1.6)
	if mesh then
		return mesh
	end
	local s = scale or 1
	local coat = rgb(84, 60, 40):Lerp(rgb(70, 50, 34), rng:NextNumber(0, 1))
	local shag = rgb(52, 38, 28)
	local spec: Spec = {
		Name = "Buffalo",
		Body = Vector3.new(3.2, 3.2, 6.4) * s,
		Color = coat,
		LegColor = shag,
		HoofColor = rgb(30, 26, 24),
		UpperLeg = Vector3.new(0.9, 1.7, 1.0) * s,
		LowerLeg = Vector3.new(0.65, 1.6, 0.7) * s,
		LegX = 1.0 * s,
		FrontZ = -2.2 * s,
		HindZ = 2.2 * s,
		StrideScale = 1.6,
	}
	local model, body, part, weldTo, motor = quadruped(spec, cf)
	local function v(x: number, y: number, z: number): Vector3
		return Vector3.new(x, y, z) * s
	end
	local function at(x: number, y: number, z: number): CFrame
		return CFrame.new(x * s, y * s, z * s)
	end
	-- the shaggy front half and the shoulder hump
	weldTo(body, part("Shag", v(3.7, 3.7, 3.2), at(0, 0.15, -1.5), shag))
	weldTo(body, part("Hump", v(2.6, 1.6, 2.4), at(0, 2.0, -1.3) * CFrame.Angles(math.rad(-12), 0, 0), shag))
	weldTo(body, part("Haunch", v(2.9, 2.6, 2.0), at(0, -0.1, 2.3), coat))
	for _, x in { -1.0, 1.0 } do
		-- shaggy "chaps" over the front legs
		weldTo(body, part("Chaps", v(1.1, 1.4, 1.2), at(x, -1.9, -2.2), shag))
	end

	-- big head carried low, with beard and horns
	local neck = part("Neck", v(2.0, 2.0, 1.4), at(0, 0.3, -3.5) * CFrame.Angles(math.rad(20), 0, 0), shag)
	motor("NeckJoint", body, neck, at(0, 0.6, -3.0))
	weldTo(neck, part("Head", v(1.7, 1.9, 1.8), at(0, -0.4, -4.4), shag))
	weldTo(neck, part("Muzzle", v(1.2, 1.0, 0.8), at(0, -0.95, -5.4), rgb(40, 32, 26)))
	weldTo(neck, part("Beard", v(1.0, 1.1, 0.7), at(0, -1.7, -4.7), shag))
	for _, side in { -1, 1 } do
		local base = part("Horn", v(0.7, 0.28, 0.28), at(side * 1.05, 0.2, -4.4), rgb(36, 32, 30), Enum.PartType.Cylinder)
		weldTo(neck, base)
		weldTo(neck, part("Horn", v(0.22, 0.55, 0.22), at(side * 1.4, 0.48, -4.45) * CFrame.Angles(0, 0, math.rad(side * -20)), rgb(28, 26, 24)))
		weldTo(neck, part("Eye", v(0.1, 0.18, 0.18), at(side * 0.86, -0.3, -5.0), rgb(16, 14, 14)))
	end
	local tail = part("Tail", v(0.22, 1.6, 0.22), at(0, 0.3, 3.35) * CFrame.Angles(math.rad(15), 0, 0), coat)
	motor("TailJoint", body, tail, at(0, 1.0, 3.25))
	weldTo(tail, part("TailTuft", v(0.4, 0.5, 0.4), at(0, -0.55, 3.55), shag))

	finish(model)
	return model
end

return AnimalModels
