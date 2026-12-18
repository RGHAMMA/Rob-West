--[[
	SaddleService: saddles on horses (looks only).

	  - Seven saddles (Config.Saddles.Models), Common to Legendary, each with its
	    own layout. Every saddle has two colours the player picks, Main and
	    Accent, from the colours they own (Config.Saddles.Colors).
	  - Players own saddles and colours (saved). Everyone starts with the
	    Starter saddles and the Starter colours. A shop comes later; until then
	    the admin console gives them.
	  - The chosen saddle and colours show on the player's horse straight away
	    and on every horse they get after.

	How a saddle lands on the horse: the models were made in Blender sitting on
	the store horse. The import (ReplicatedStorage > Assets > Saddles) holds
	every saddle's parts, named <Saddle>_<Slot> (slots Main, Accent, Metal,
	Natural), plus Fit_Torso, a copy of the horse's torso where it was when
	the saddles were made. Each part keeps its place relative to Fit_Torso, and
	that is lined up with the real horse's torso, so the saddle sits exactly
	where it was fitted (and scales with the horse if the import came in at
	another size). If the models or the torso are missing, a plain block saddle
	in the Main colour is used instead.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Config = require(ReplicatedStorage.Shared.Config)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Parts = require(script.Parent.Parts)

local S = Config.Saddles

local SaddleService = {}

-- Fired as (player) when someone's saddle or colours change.
local changedEvent = Instance.new("BindableEvent")
SaddleService.Changed = changedEvent.Event

type Owned = { Saddles: { [string]: boolean }, Colors: { [string]: boolean } }
type Choice = { Saddle: string, Main: string, Accent: string }

local owned: { [Player]: Owned } = {}
local chosen: { [Player]: Choice } = {}

local SLOTS = { "Main", "Accent", "Metal", "Natural" }

---------------------------------------------------------------------------
-- Building a saddle on a horse
---------------------------------------------------------------------------

-- The template parts of one saddle, and the Fit_Torso they were made around.
local function template(name: string): ({ BasePart }, BasePart?)
	local root = Assets.Get("Saddles")
	if not root then
		return {}, nil
	end
	local fit = root:FindFirstChild("Fit_Torso", true)
	local list = {}
	local prefix = name .. "_"
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and string.sub(d.Name, 1, #prefix) == prefix then
			table.insert(list, d)
		end
	end
	return list, if fit and fit:IsA("BasePart") then fit else nil
end

local function colourOf(slot: string, info, main: Color3, accent: Color3): (Color3, Enum.Material)
	if slot == "Main" then
		return main, Enum.Material.Leather
	elseif slot == "Accent" then
		return accent, Enum.Material.Leather
	elseif slot == "Metal" then
		return info.Metal, info.MetalMaterial or Enum.Material.Metal
	end
	return S.Natural, Enum.Material.Fabric
end

local function blockSaddle(body: BasePart, main: Color3): Model
	local model = Instance.new("Model")
	model.Name = "Saddle"
	local part = Parts.Block({
		Name = "Saddle",
		Size = Vector3.new(2.3, 0.4, 2),
		CFrame = body.CFrame * CFrame.new(0, 1.4, 0),
		Color = main,
		Material = Enum.Material.Leather,
		CanCollide = false,
		Parent = model,
	})
	part.Anchored = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = body
	weld.Part1 = part
	weld.Parent = part
	return model
end

-- Puts a saddle on a horse model (replacing any it wears). horse is the
-- horse's Model (with the store horse under it as "Visual"), body its
-- invisible Body part. Returns the saddle Model, parented to the horse.
function SaddleService.Dress(horse: Model, body: BasePart, name: string?, mainName: string?, accentName: string?): Model
	local old = horse:FindFirstChild("Saddle")
	if old then
		old:Destroy()
	end
	name = if name and S.Models[name] then name else S.Default
	assert(name)
	local info = S.Models[name]
	local mainInfo = S.Colors[mainName or ""] or S.Colors[info.Main]
	local accentInfo = S.Colors[accentName or ""] or S.Colors[info.Accent]
	local main, accent = mainInfo.Color, accentInfo.Color

	local visual = horse:FindFirstChild("Visual")
	local torso = visual and visual:FindFirstChild("torso", true)
	local parts, fit = template(name)
	if not (torso and torso:IsA("BasePart") and fit and #parts > 0) then
		local block = blockSaddle(body, main)
		block.Parent = horse
		return block
	end

	-- the import may have come in at another size: scale to the real torso
	local k = torso.Size.Magnitude / fit.Size.Magnitude
	if math.abs(k - 1) < 0.01 then
		k = 1
	end
	-- the horse faces the same way as its Body; the torso's middle is the anchor
	local origin = CFrame.new(torso.Position) * body.CFrame.Rotation * CFrame.new(S.Nudge)
	local fitFrame = fit.CFrame

	local model = Instance.new("Model")
	model.Name = "Saddle"
	model:SetAttribute("Saddle", name)
	for _, p in parts do
		local c = p:Clone()
		for _, d in c:GetDescendants() do
			if d:IsA("SurfaceAppearance") or d:IsA("Decal") or d:IsA("Texture") or d:IsA("LuaSourceContainer") then
				d:Destroy()
			end
		end
		local rel = fitFrame:ToObjectSpace(p.CFrame)
		c.Size = p.Size * k
		c.CFrame = origin * CFrame.new(rel.Position * k) * rel.Rotation
		local slot = string.sub(p.Name, #name + 2)
		if c:IsA("MeshPart") then
			c.TextureID = ""
		end
		c.Color, c.Material = colourOf(slot, info, main, accent)
		c.Anchored = false
		c.CanCollide = false
		c.CanQuery = false -- shots go through to the horse
		c.CanTouch = false
		c.Massless = true
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = torso
		weld.Part1 = c
		weld.Parent = c
		c.Parent = model
	end
	model.Parent = horse
	return model
end

---------------------------------------------------------------------------
-- What players own and wear
---------------------------------------------------------------------------

local function ownedOf(player: Player): Owned
	local o = owned[player]
	if not o then
		o = { Saddles = {}, Colors = {} }
		for _, name in S.Starter do
			o.Saddles[name] = true
		end
		for id, c in S.Colors do
			if c.Starter then
				o.Colors[id] = true
			end
		end
		owned[player] = o
	end
	return o
end

-- The saddle and colours a player's horse wears.
function SaddleService.Get(player: Player): (string, string, string)
	local c = chosen[player]
	if c then
		return c.Saddle, c.Main, c.Accent
	end
	local info = S.Models[S.Default]
	return S.Default, info.Main, info.Accent
end

function SaddleService.OwnsSaddle(player: Player, name: string): boolean
	return ownedOf(player).Saddles[name] == true
end

function SaddleService.OwnsColor(player: Player, id: string): boolean
	return ownedOf(player).Colors[id] == true
end

function SaddleService.GiveSaddle(player: Player, name: string): boolean
	if not S.Models[name] or SaddleService.OwnsSaddle(player, name) then
		return false
	end
	ownedOf(player).Saddles[name] = true
	return true
end

function SaddleService.GiveColor(player: Player, id: string): boolean
	if not S.Colors[id] or SaddleService.OwnsColor(player, id) then
		return false
	end
	ownedOf(player).Colors[id] = true
	return true
end

-- Switch saddle and/or colours (nil keeps that one). The player must own them.
-- A new saddle without colours given comes in its own colours if the player
-- owns those, otherwise keeps their current ones. Returns ok, message.
function SaddleService.Equip(player: Player, name: string?, mainId: string?, accentId: string?): (boolean, string)
	local curSaddle, curMain, curAccent = SaddleService.Get(player)
	local saddle = name or curSaddle
	local info = S.Models[saddle]
	if not info then
		return false, "There's no saddle called that."
	end
	if not SaddleService.OwnsSaddle(player, saddle) then
		return false, `You don't own the {info.DisplayName}.`
	end
	local main, accent = mainId, accentId
	if not main then
		main = if name and SaddleService.OwnsColor(player, info.Main) then info.Main else curMain
	end
	if not accent then
		accent = if name and SaddleService.OwnsColor(player, info.Accent) then info.Accent else curAccent
	end
	for _, id in { main, accent } do
		if not S.Colors[id] then
			return false, "There's no colour called that."
		end
		if not SaddleService.OwnsColor(player, id) then
			return false, `You don't own {S.Colors[id].DisplayName}.`
		end
	end
	chosen[player] = { Saddle = saddle, Main = main, Accent = accent }
	player:SetAttribute("Saddle", saddle)
	changedEvent:Fire(player)
	return true, `{info.DisplayName}: {S.Colors[main].DisplayName} with {S.Colors[accent].DisplayName}.`
end

---------------------------------------------------------------------------
-- Saving
---------------------------------------------------------------------------

function SaddleService.GetSaveData(player: Player)
	local o = ownedOf(player)
	local saddles, colors = {}, {}
	for name in o.Saddles do
		table.insert(saddles, name)
	end
	for id in o.Colors do
		table.insert(colors, id)
	end
	local saddle, main, accent = SaddleService.Get(player)
	return { Owned = saddles, Colors = colors, Saddle = saddle, Main = main, Accent = accent }
end

function SaddleService.Restore(player: Player, data: unknown)
	if typeof(data) ~= "table" then
		return
	end
	local t = data :: any
	if typeof(t.Owned) == "table" then
		for _, name in t.Owned do
			if typeof(name) == "string" then
				SaddleService.GiveSaddle(player, name)
			end
		end
	end
	if typeof(t.Colors) == "table" then
		for _, id in t.Colors do
			if typeof(id) == "string" then
				SaddleService.GiveColor(player, id)
			end
		end
	end
	if typeof(t.Saddle) == "string" and typeof(t.Main) == "string" and typeof(t.Accent) == "string" then
		SaddleService.Equip(player, t.Saddle, t.Main, t.Accent)
	end
end

function SaddleService.Init()
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			owned[player] = nil
			chosen[player] = nil
		end)
	end)
end

return SaddleService
