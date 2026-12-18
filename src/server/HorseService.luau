--[[
	HorseService: horses (design doc section 5).

	  - Wild horses roam the wild horse plains in no-man's-land, by the Warrior
	    border. Hold the Tame prompt to try to tame one. Warriors tame faster and
	    succeed more often. Rare breeds are only found wild (or by stealing).
	  - The horse trader in the Trading Post sells common horses and mustangs.
	  - Ride your horse (hold E on it). You can use your weapons while riding.
	    Press Dismount (top of the right-hand button stack) or E to get off. Whistle brings your horse to you.
	  - Stealing: hold the Steal prompt on someone's unattended horse. The owner
	    gets an alert. Outlaws steal faster. (Thieves will become wanted once
	    the lawmen are in.)
	  - Four breeds, slowest/commonest first: Common (1.5x walking speed),
	    Mustang (2x), Quarter Horse (2.5x) and Appaloosa (3x).
	  - Horses have big health pools that grow once tamed; rarer breeds have
	    more. Wild horses can be shot by anyone (one that dies comes back
	    somewhere else later). Owned horses can be shot by other factions and
	    heal slowly when left alone. A horse that dies comes back at its
	    owner's base after a minute, so it's never lost for good.
	  - One horse per player for now. Horses aren't saved between sessions yet.

	How riding works: the horse is welded under the player and the player's
	walking speed goes up, so the normal controls work on every device.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Town = require(ReplicatedStorage.Shared.Town)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Parts = require(script.Parent.Parts)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local Movement = require(script.Parent.Movement)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local BaseService = require(script.Parent.BaseService)
local SaddleService = require(script.Parent.SaddleService)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local H = Config.Horses

local HorseService = {}

-- Fired as (thief: Player, owner: Player). The wanted-level system will listen.
local stolenEvent = Instance.new("BindableEvent")
HorseService.Stolen = stolenEvent.Event

type Horse = {
	Model: Model,
	Body: BasePart,
	Breed: string,
	Owner: Player,
	Rider: Player?,
	Weld: WeldConstraint?,
	Label: TextLabel,
	Prompts: { [string]: ProximityPrompt },
	Dead: boolean,
}

local horses: { [Player]: Horse } = {} -- owner -> horse
local folder: Folder
local rng = Random.new()
local lastWhistle: { [Player]: number } = {}
local lastHit: { [Model]: number } = {} -- when each owned horse was last hurt (for healing)
local B = Config.Bases
-- Warriors' tier 8 corral: breeds of the horses waiting in it
local corrals: { [Player]: { string } } = {}
local corralModels: { [Player]: Model } = {}
local refreshCorral: (Player) -> ()

local BODY_HEIGHT = 4.2 -- body centre above the ground
-- The rider's HumanoidRootPart sits this far above the horse's body centre:
-- the seat is on top of the saddle, and the client riding pose (HorseAnimation)
-- keeps the hips there with the legs down either side.
local RIDER_HEIGHT = 2.15

---------------------------------------------------------------------------
-- Model
---------------------------------------------------------------------------

-- Dress the store horse in its breed's skin (Config.Horses.Breeds[breed].Skin).
-- Every part of the store horse uses the same side-view photo layout, so one
-- image covers the whole horse. A SurfaceAppearance can't be changed from a
-- script, so any is removed in favour of the plain texture.
local function applySkin(visual: Instance, breed: string)
	local skin = H.Breeds[breed].Skin
	if not skin or skin == "" then
		return
	end
	for _, d in visual:GetDescendants() do
		if d:IsA("SurfaceAppearance") then
			d:Destroy()
		end
	end
	for _, d in visual:GetDescendants() do
		if d:IsA("MeshPart") then
			d.TextureID = skin
		elseif d:IsA("SpecialMesh") then
			d.TextureId = skin
		end
	end
end

-- The legs, neck and tail hang off Motor6D joints so every player's computer
-- can animate the walk, trot and gallop (see client HorseAnimation). The
-- server never moves the joints, so the horse looks still to it.
local function buildHorseModel(breed: string, cf: CFrame): (Model, BasePart)
	-- The place owner's store horse (ReplicatedStorage > Assets > Horse), the same
	-- model for every breed, wearing the breed's skin. An invisible Body box does the work (riding, collisions,
	-- prompts) and the rigged model is welded under it; HorseAnimation moves
	-- its legs, neck and tail (Config.Assets.Models.Horse.Rig).
	local visual = Assets.Clone("Horse")
	if visual then
		applySkin(visual, breed)
		local model = Instance.new("Model")
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- arrives whole, legs and all
		model.Name = breed
		local body = Parts.Block({
			Name = "Body",
			Size = Vector3.new(2.1, 2.6, 6),
			CFrame = cf * CFrame.new(0, BODY_HEIGHT, 0),
			Color = H.Breeds[breed].Color,
			Parent = model,
		})
		body.Transparency = 1
		visual:PivotTo(cf)
		Assets.WeldTo(visual, body)
		visual.Name = "Visual"
		visual.Parent = model
		model:SetAttribute("AssetName", "Horse")
		model.PrimaryPart = body
		return model, body
	end

	local info = H.Breeds[breed]
	local color = info.Color
	local dark = color:Lerp(Color3.new(0, 0, 0), 0.45)
	local hoofColor = Color3.fromRGB(40, 34, 30)
	local model = Instance.new("Model")
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- arrives whole, legs and all
	model.Name = breed

	local body = Parts.Block({
		Name = "Body",
		Size = Vector3.new(2.1, 2.6, 6),
		CFrame = cf * CFrame.new(0, BODY_HEIGHT, 0),
		Color = color,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	local function part(name: string, size: Vector3, worldCf: CFrame, partColor: Color3): BasePart
		return Parts.Block({
			Name = name,
			Size = size,
			CFrame = worldCf,
			Color = partColor,
			Material = Enum.Material.Fabric,
			CanCollide = false,
			Parent = model,
		})
	end
	local function weldTo(base: BasePart, p: BasePart)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = base
		weld.Part1 = p
		weld.Parent = p
	end
	-- A joint at `pivot` (in base's space). p must already be in place.
	local function motor(name: string, base: BasePart, p: BasePart, pivot: CFrame)
		local m = Instance.new("Motor6D")
		m.Name = name
		m.Part0 = base
		m.Part1 = p
		m.C0 = pivot
		m.C1 = p.CFrame:ToObjectSpace(base.CFrame * pivot)
		m.Parent = base
	end

	-- Neck swings at its base; the head and mane ride on it.
	local neck = part("Neck", Vector3.new(1.2, 2.8, 1.4), body.CFrame * CFrame.new(0, 1.6, -3) * CFrame.Angles(math.rad(-30), 0, 0), color)
	motor("NeckJoint", body, neck, CFrame.new(0, 0.5, -2.6))
	weldTo(neck, part("Head", Vector3.new(1.1, 1.2, 2.6), body.CFrame * CFrame.new(0, 2.8, -4.3), color))
	weldTo(neck, part("Mane", Vector3.new(0.4, 2.4, 1), body.CFrame * CFrame.new(0, 2, -2.6) * CFrame.Angles(math.rad(-30), 0, 0), dark))
	local tail = part("Tail", Vector3.new(0.5, 2.4, 0.5), body.CFrame * CFrame.new(0, -0.2, 3.2) * CFrame.Angles(math.rad(25), 0, 0), dark)
	motor("TailJoint", body, tail, CFrame.new(0, 0.9, 3))

	-- Four legs: upper leg on a hip/shoulder joint, lower leg on a knee joint.
	for _, x in { -0.65, 0.65 } do
		for _, z in { -2.3, 2.3 } do
			local side = if x < 0 then "Left" else "Right"
			local ends = if z < 0 then "Front" else "Hind"
			local upper = part(`{ends}{side}Leg`, Vector3.new(0.6, 1.7, 0.6), body.CFrame * CFrame.new(x, -1.95, z), color)
			motor(`{ends}{side}Hip`, body, upper, CFrame.new(x, -1.15, z))
			local lower = part(`{ends}{side}Shin`, Vector3.new(0.5, 1.7, 0.5), body.CFrame * CFrame.new(x, -3.6, z), dark)
			motor(`{ends}{side}Knee`, upper, lower, CFrame.new(0, -0.8, 0))
			weldTo(lower, part("Hoof", Vector3.new(0.6, 0.3, 0.7), body.CFrame * CFrame.new(x, -4.45, z - 0.05), hoofColor))
		end
	end
	model.PrimaryPart = body
	return model, body
end

local function setAnchored(model: Model, anchored: boolean)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = anchored and part.Name == "Body"
			part.Massless = not anchored
			-- only the standing horse's body blocks things; a ridden horse doesn't
			part.CanCollide = anchored and part.Name == "Body"
		end
	end
end

local function standAt(h: Horse, position: Vector3, facing: Vector3?)
	local flat = Vector3.new(position.X, Zones.GroundY(position.X, position.Z, position.Y + 10), position.Z)
	local look = facing and Vector3.new(facing.X, 0, facing.Z) or Vector3.new(0, 0, -1)
	if look.Magnitude < 0.1 then
		look = Vector3.new(0, 0, -1)
	end
	setAnchored(h.Model, true)
	h.Model:PivotTo(CFrame.lookAt(flat + Vector3.new(0, BODY_HEIGHT, 0), flat + Vector3.new(0, BODY_HEIGHT, 0) + look))
end

-- " (320/550)" while a horse is hurt, nothing at full health.
local function healthText(model: Model): string
	local health = model:GetAttribute("Health") or 0
	local max = model:GetAttribute("MaxHealth") or health
	if health >= max then
		return ""
	end
	return ` ({math.max(0, math.ceil(health))}/{max})`
end

local function setHealth(model: Model, max: number)
	model:SetAttribute("MaxHealth", max)
	model:SetAttribute("Health", max)
end

local function refreshLabel(h: Horse)
	local breed = H.Breeds[h.Breed]
	h.Label.Text = `{h.Owner.DisplayName}'s {breed.DisplayName}{healthText(h.Model)}`
end

local function refreshPrompts(h: Horse)
	local free = h.Rider == nil and not h.Dead
	h.Prompts.Ride:SetAttribute("Active", free)
	h.Prompts.Steal:SetAttribute("Active", free)
	for _, prompt in h.Prompts do
		prompt:SetAttribute("OwnerUserId", h.Owner.UserId)
		prompt:SetAttribute("OwnerFaction", h.Owner:GetAttribute("Faction"))
	end
end

---------------------------------------------------------------------------
-- Riding
---------------------------------------------------------------------------

local function dismount(player: Player)
	local h = horses[player]
	if not h or h.Rider ~= player then
		return
	end
	if h.Weld then
		h.Weld:Destroy()
		h.Weld = nil
	end
	h.Rider = nil
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	Movement.SetHeightBoost(player, 0) -- back down out of the saddle
	if character then
		character:SetAttribute("Mounted", nil)
	end
	player:SetAttribute("Riding", false)
	Movement.Refresh(player) -- back to walking speed
	if h.Model.Parent and not h.Dead then
		if root then
			standAt(h, root.Position + root.CFrame.RightVector * 4, root.CFrame.LookVector)
		else
			standAt(h, h.Body.Position, h.Body.CFrame.LookVector)
		end
	end
	refreshPrompts(h)
end

local function mount(player: Player, h: Horse)
	if h.Owner ~= player or h.Rider or h.Dead then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not humanoid or not root or humanoid.Health <= 0 then
		return
	end
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		Notify.Send(player, "Riding needs R15 avatars (Game Settings > Avatar).", "error")
		return
	end

	-- Lift the player up to saddle height, then hang the horse under them
	root.CFrame = CFrame.new(h.Body.Position + Vector3.new(0, RIDER_HEIGHT, 0)) * h.Body.CFrame.Rotation
	Movement.SetHeightBoost(player, H.MountedHipHeightBoost)

	setAnchored(h.Model, false)
	h.Model:PivotTo(root.CFrame * CFrame.new(0, -RIDER_HEIGHT, 0))
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = h.Body
	weld.Parent = h.Body
	h.Weld = weld
	h.Rider = player
	character:SetAttribute("Mounted", true)
	player:SetAttribute("Riding", true)
	Movement.Refresh(player) -- the horse's speed (Movement reads Riding and HorseBreed)
	refreshPrompts(h)
end

---------------------------------------------------------------------------
-- Owning, stealing, dying
---------------------------------------------------------------------------

local function removeHorse(player: Player)
	local h = horses[player]
	if not h then
		return
	end
	dismount(player)
	lastHit[h.Model] = nil
	h.Model:Destroy()
	horses[player] = nil
	player:SetAttribute("HorseBreed", nil)
end

local giveHorse: (Player, string, CFrame) -> Horse

local function steal(thief: Player, h: Horse)
	local owner = h.Owner
	if thief == owner or h.Rider or h.Dead or not thief:GetAttribute("Faction") then
		return
	end
	-- (Horses kept in a base's stable tier will be safe once that tier exists.)
	local spot = h.Body.CFrame
	local breed = h.Breed
	lastHit[h.Model] = nil
	h.Model:Destroy()
	horses[owner] = nil
	owner:SetAttribute("HorseBreed", nil)
	removeHorse(thief) -- a thief keeps only the stolen horse
	giveHorse(thief, breed, spot * CFrame.new(0, -BODY_HEIGHT, 0))
	Notify.Send(thief, `You stole {owner.DisplayName}'s {H.Breeds[breed].DisplayName}!`, "gain")
	if owner.Parent then
		Notify.Send(owner, `{thief.DisplayName} stole your horse!`, "error")
	end
	stolenEvent:Fire(thief, owner)
end

local function respawnPoint(player: Player): CFrame
	local base = BaseService.GetSpawnCFrame(player)
	if base then
		return CFrame.new(base.Position * Vector3.new(1, 0, 1) + base.RightVector * 6)
	end
	local faction = player:GetAttribute("Faction")
	local center = if faction then Config.Factions[faction].Center else Vector3.zero
	return CFrame.new(center + Vector3.new(14, 0, -14))
end

local function killHorse(h: Horse, attacker: Player)
	if h.Dead then
		return
	end
	if h.Rider then
		dismount(h.Rider)
	end
	h.Dead = true
	setAnchored(h.Model, true)
	h.Model.Parent = nil
	refreshPrompts(h)
	local owner = h.Owner
	-- tier 3+ bases bring it back sooner
	local respawn = BaseService.Perk(owner, "HorseRespawnSeconds") or H.RespawnSeconds
	Notify.Send(attacker, `You took down {owner.DisplayName}'s horse.`)
	if owner.Parent then
		Notify.Send(owner, `Your horse went down! It'll be back at your base in {respawn} seconds.`, "error")
	end
	task.delay(respawn, function()
		if horses[owner] ~= h or not owner.Parent then
			return
		end
		h.Dead = false
		setHealth(h.Model, H.Breeds[h.Breed].TamedHealth)
		refreshLabel(h)
		h.Model.Parent = folder
		standAt(h, respawnPoint(owner).Position, nil)
		refreshPrompts(h)
	end)
end

local spawnWildHorse: (Vector3?, string?) -> ()

-- A wild horse that's shot down drops where it stands; a new one turns up
-- somewhere else later (unless it was spawned from the admin console).
local function damageWildHorse(model: Model, damage: number, attacker: Player): boolean
	if not model.Parent or model:GetAttribute("Dead") then
		return false
	end
	local health = (model:GetAttribute("Health") or 0) - damage
	model:SetAttribute("Health", health)
	local breed = H.Breeds[model.Name]
	local label = model:FindFirstChild("Label", true) :: BillboardGui?
	local text = label and label:FindFirstChildOfClass("TextLabel")
	if text and breed then
		text.Text = `Wild {breed.DisplayName}{healthText(model)}`
	end
	if health <= 0 then
		local adminSpawned = model:GetAttribute("AdminSpawned")
		model:SetAttribute("Dead", true)
		model:Destroy()
		Notify.Send(attacker, `You took down a wild {if breed then breed.DisplayName else "horse"}.`)
		if not adminSpawned then
			task.delay(H.WildRespawnSeconds, spawnWildHorse)
		end
	end
	return true
end

-- Called by CombatService when a weapon hits a horse (wild or owned).
function HorseService.DamageHorse(model: Model, damage: number, attacker: Player): boolean
	if model:GetAttribute("WildHorse") then
		return damageWildHorse(model, damage, attacker)
	end
	local h: Horse? = nil
	for _, candidate in horses do
		if candidate.Model == model then
			h = candidate
			break
		end
	end
	if not h or h.Dead then
		return false
	end
	local attackerFaction = attacker:GetAttribute("Faction")
	if attacker == h.Owner or attackerFaction == h.Owner:GetAttribute("Faction") then
		return false
	end
	if Zones.IsInTown(h.Body.Position) then
		return false
	end
	local health = (model:GetAttribute("Health") or 0) - damage
	model:SetAttribute("Health", health)
	lastHit[model] = os.clock()
	if health <= 0 then
		killHorse(h, attacker)
	end
	refreshLabel(h)
	return true
end

-- The horse a player is riding (so their own shots don't hit it).
function HorseService.GetRiddenHorse(player: Player): Model?
	local h = horses[player]
	if h and h.Rider == player then
		return h.Model
	end
	return nil
end

-- Gets a player off their horse (e.g. climbing onto the train from the saddle).
function HorseService.Dismount(player: Player)
	dismount(player)
end

giveHorse = function(player: Player, breed: string, cf: CFrame): Horse
	local model, body = buildHorseModel(breed, cf)
	-- the owner's saddle, in their colours (SaddleService)
	SaddleService.Dress(model, body, SaddleService.Get(player))

	model:SetAttribute("Horse", true)
	setHealth(model, H.Breeds[breed].TamedHealth)
	local labelGui = Parts.Label(body, "", Color3.fromRGB(255, 235, 200), 60, 4)

	local h: Horse = {
		Model = model,
		Body = body,
		Breed = breed,
		Owner = player,
		Rider = nil,
		Weld = nil,
		Label = labelGui:FindFirstChildOfClass("TextLabel") :: TextLabel,
		Prompts = {},
		Dead = false,
	}
	h.Prompts.Ride = FilteredPrompt.Make(body, "RidePrompt", "Ride", "Owner", 0)
	h.Prompts.Steal = FilteredPrompt.Make(body, "StealPrompt", "Steal horse", "NotOwner", H.StealHoldSeconds, Enum.KeyCode.F)
	h.Prompts.Steal:SetAttribute("HoldFor_Outlaws", H.OutlawStealHoldSeconds)
	h.Prompts.Ride.Triggered:Connect(function(p)
		mount(p, h)
	end)
	h.Prompts.Steal.Triggered:Connect(function(p)
		steal(p, h)
	end)

	model.Parent = folder
	standAt(h, cf.Position, cf.LookVector)
	horses[player] = h
	player:SetAttribute("HorseBreed", breed)
	refreshLabel(h)
	refreshPrompts(h)
	return h
end

---------------------------------------------------------------------------
-- Wild horses and the horse trader
---------------------------------------------------------------------------

-- A home spot for a wild horse of this breed: anywhere in the prairie for
-- Commons, north of the river for Mustangs, on the river and lake banks for
-- Quarter Horses, near the mountains for Appaloosas.
local function rangePoint(breed: string): Vector3
	local p = Landscape.RandomFlatPoint(rng, function(q)
		return Landscape.IsHorseRange(breed, q)
	end, H.WanderRadius + 10)
	if p then
		return p
	end
	-- fall back to any prairie spot if the range is crowded
	return Landscape.RandomFlatPoint(rng, function(q)
		return Landscape.IsHorseRange("Common", q)
	end, H.WanderRadius + 10) or Vector3.new(0, 0, -200)
end

local function randomBreed(): string
	local roll = rng:NextNumber()
	local total = 0
	for _, breed in H.BreedOrder do
		total += H.WildBreedChances[breed] or 0
		if roll <= total then
			return breed
		end
	end
	return "Common"
end

-- Wild horses follow the ground (hills, banks) as they wander, so they
-- never sink into it or float above it.
local function groundedCf(x: number, z: number, look: Vector3): CFrame
	local y = Zones.GroundY(x, z) + BODY_HEIGHT
	local p = Vector3.new(x, y, z)
	return CFrame.lookAt(p, p + Vector3.new(look.X, 0, look.Z))
end

local function wildWander(model: Model, home: Vector3)
	while model.Parent do
		task.wait(rng:NextNumber(2, 5))
		if not model.Parent or model:GetAttribute("Bolting") then
			continue
		end
		local current = model:GetPivot().Position
		local a = rng:NextNumber(0, math.pi * 2)
		local target = home + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, H.WanderRadius)
		local flat = Vector3.new(target.X - current.X, 0, target.Z - current.Z)
		if flat.Magnitude > 1 then
			local steps = math.max(1, math.floor(flat.Magnitude / 8 / 0.1))
			for i = 1, steps do
				if not model.Parent then
					return
				end
				local t = i / steps
				model:PivotTo(groundedCf(current.X + flat.X * t, current.Z + flat.Z * t, flat))
				task.wait(0.1)
			end
		end
	end
end

-- at/forceBreed are for the admin console: a wild horse at a spot that isn't replaced once tamed.
spawnWildHorse = function(at: Vector3?, forceBreed: string?)
	local breed = forceBreed or randomBreed()
	local home = if at then at * Vector3.new(1, 0, 1) else rangePoint(breed)
	local spot = Vector3.new(home.X, Zones.GroundY(home.X, home.Z), home.Z)
	local model, body = buildHorseModel(breed, CFrame.new(spot) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0))
	setAnchored(model, true) -- only the body is anchored, so the legs can move
	model:SetAttribute("WildHorse", true)
	model:SetAttribute("AdminSpawned", at ~= nil)
	setHealth(model, H.Breeds[breed].WildHealth)
	Parts.Label(body, `Wild {H.Breeds[breed].DisplayName}`, Color3.fromRGB(240, 230, 210), 50, 3)

	local prompt = FilteredPrompt.Make(body, "TamePrompt", "Tame", "Anyone", H.TameHoldSeconds)
	prompt.ObjectText = if H.Breeds[breed].Rare then "Rare breed!" else H.Breeds[breed].DisplayName
	prompt:SetAttribute("HoldFor_Warriors", H.WarriorTameHoldSeconds)
	local busy = false
	prompt.Triggered:Connect(function(player)
		if busy or not model.Parent or not player:GetAttribute("Faction") then
			return
		end
		local toCorral = false
		if horses[player] then
			-- Warriors with a tier 8 base can tame more: extras go to the corral
			if not (BaseService.HasCapstone(player, "Corral") and #(corrals[player] or {}) < B.CorralSize) then
				Notify.Send(player, if BaseService.HasCapstone(player, "Corral") then "You already have a horse and your corral is full." else "You already have a horse.", "error")
				return
			end
			toCorral = true
		end
		busy = true
		local chance = if player:GetAttribute("Faction") == "Warriors" then H.WarriorTameChance else H.TameChance
		if rng:NextNumber() <= chance then
			local spotCf = CFrame.new(model:GetPivot().Position * Vector3.new(1, 0, 1)) * model:GetPivot().Rotation
			model:Destroy()
			if toCorral then
				corrals[player] = corrals[player] or {}
				table.insert(corrals[player], breed)
				refreshCorral(player)
				Notify.Send(player, `You tamed a {H.Breeds[breed].DisplayName}! It's waiting in your corral.`, "gain")
			else
				giveHorse(player, breed, spotCf)
				Notify.Send(player, `You tamed a {H.Breeds[breed].DisplayName}! Hold E on it to ride.`, "gain")
			end
			if not at then
				task.delay(H.WildRespawnSeconds, spawnWildHorse)
			end
		else
			Notify.Send(player, "The horse bucked and got away! Try again in a moment.", "error")
			prompt:SetAttribute("Active", false)
			task.delay(5, function()
				prompt:SetAttribute("Active", true)
				busy = false
			end)
		end
	end)

	model.Parent = folder
	task.spawn(wildWander, model, home)
end

-- The horse trader works the counter just inside the town's stable doors
-- (the counter itself is part of the town; these are invisible prompt spots
-- on it, side by side so the two prompts don't overlap). Out front at the
-- hitching rail, the stable buys horses back.
local function promptSpot(name: string, cf: CFrame): BasePart
	return Parts.Block({
		Name = name,
		Size = Vector3.new(1, 1, 1),
		CFrame = cf,
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = folder,
	})
end

local function sellHorse(player: Player, rail: CFrame)
	local h = horses[player]
	if not h then
		Notify.Send(player, "You don't have a horse to sell.", "error")
		return
	end
	if h.Dead then
		Notify.Send(player, "Your horse is down. Wait for it to come back first.", "error")
		return
	end
	local flat = (h.Body.Position - rail.Position) * Vector3.new(1, 0, 1)
	if flat.Magnitude > H.SellDistance then
		Notify.Send(player, "Bring your horse to the stable's hitching rail first (ride it here or whistle for it).", "error")
		return
	end
	local price = H.SellPrices[h.Breed]
	if not price then
		return
	end
	local name = H.Breeds[h.Breed].DisplayName
	removeHorse(player)
	for resource, amount in price do
		Inventory.Add(player, resource, amount)
	end
	Notify.Send(player, `You sold your {name} for {Inventory.CostText(price)}.`, "gain")
end

local function buildHorseTrader()
	local counterCf = Town.Spot("StableCounter")
	for i, breed in { "Common", "Mustang" } do
		local cost = H.ForSale[breed]
		-- one prompt spot each, 1.5 studs either side of the counter's middle
		local stand = promptSpot(`HorseTrader{breed}`, counterCf * CFrame.new((i - 1.5) * 3, 4.2, 1))
		if i == 1 then
			Parts.Label(stand, "Horse Trader", Color3.fromRGB(255, 235, 200), 60, 2.5)
		end
		local prompt = FilteredPrompt.Make(stand, `Buy{breed}`, `Buy {H.Breeds[breed].DisplayName}`, "Anyone", 0.5, if i == 1 then Enum.KeyCode.E else Enum.KeyCode.F)
		prompt.ObjectText = Inventory.CostText(cost)
		prompt.Triggered:Connect(function(player)
			if horses[player] then
				Notify.Send(player, "You already have a horse. Sell it at the hitching rail out front first.", "error")
				return
			end
			if not Inventory.Spend(player, cost) then
				Notify.Send(player, `A {H.Breeds[breed].DisplayName} costs {Inventory.CostText(cost)}.`, "error")
				return
			end
			-- it waits for you in the stable's aisle
			local spot = counterCf * CFrame.new(0, 0, -5)
			giveHorse(player, breed, CFrame.lookAt(spot.Position * Vector3.new(1, 0, 1), (spot.Position + counterCf.RightVector) * Vector3.new(1, 0, 1)))
			Notify.Send(player, `You bought a {H.Breeds[breed].DisplayName}! It's waiting in the stable. Hold E on it to ride.`, "gain")
		end)
	end

	local rail = Town.Spot("StableHitchRail")
	local post = promptSpot("HorseBuyer", rail * CFrame.new(0, 3.2, 0))
	Parts.Label(post, "Sell your horse here", Color3.fromRGB(255, 235, 200), 60, 2)
	local sell = FilteredPrompt.Make(post, "SellHorse", "Sell horse", "Anyone", H.SellHoldSeconds)
	sell.ObjectText = "Stable buys horses"
	sell.MaxActivationDistance = 12
	sell.Triggered:Connect(function(player)
		sellHorse(player, rail)
	end)
end

---------------------------------------------------------------------------

-- Admin console: a random spot in a breed's wild range.
function HorseService.RangePoint(breed: string): Vector3
	return rangePoint(breed)
end

---------------------------------------------------------------------------
-- The Warriors' corral (tier 8 base capstone)
---------------------------------------------------------------------------

local function corralCf(player: Player): CFrame?
	local _, origin = BaseService.GetInfo(player)
	if not origin then
		return nil
	end
	local p = (origin * CFrame.new(0, 0, -15)).Position
	return CFrame.new(p.X, Landscape.GroundY(p.X, p.Z, p.Y + 10), p.Z) * origin.Rotation
end

local function swapHorse(player: Player)
	local list = corrals[player]
	local cf = corralCf(player)
	if not list or #list == 0 or not cf or not BaseService.HasCapstone(player, "Corral") then
		Notify.Send(player, "Your corral is empty. Tame a wild horse to fill it.", "error")
		return
	end
	local h = horses[player]
	if h and (h.Rider or h.Dead) then
		Notify.Send(player, "Your horse has to be standing here (not ridden or down) to swap it.", "error")
		return
	end
	local breed = table.remove(list, 1) :: string
	if h then
		table.insert(list, h.Breed)
		removeHorse(player)
	end
	giveHorse(player, breed, cf * CFrame.new(0, 0, -7))
	refreshCorral(player)
	Notify.Send(player, `You saddled your {H.Breeds[breed].DisplayName}.`, "gain")
end

refreshCorral = function(player: Player)
	local old = corralModels[player]
	if old then
		old:Destroy()
		corralModels[player] = nil
	end
	local baseModel = BaseService.GetInfo(player)
	local cf = corralCf(player)
	if not baseModel or not cf or not BaseService.HasCapstone(player, "Corral") then
		return
	end
	local model = Instance.new("Model")
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- arrives whole, legs and all
	model.Name = "Corral"
	local wood = Color3.fromRGB(100, 70, 45)
	local w, d = 12, 8
	for _, x in { -w / 2, 0, w / 2 } do
		for _, z in { -d / 2, d / 2 } do
			Parts.Post((cf * CFrame.new(x, 0, z)).Position, 0.25, 4, { Name = "Post", Color = wood, Material = Enum.Material.Wood, Parent = model })
		end
	end
	for _, rail in { { 0, -d / 2, w, 0 }, { 0, d / 2, w, 0 }, { -w / 2, 0, 0, d }, { w / 2, 0, 0, d } } do
		local x, z, sx, sz = rail[1], rail[2], rail[3], rail[4]
		for _, y in { 1.5, 3 } do
			Parts.Block({
				Name = "Rail",
				Size = Vector3.new(math.max(sx, 0.25), 0.3, math.max(sz, 0.25)),
				CFrame = cf * CFrame.new(x, y, z),
				Color = wood,
				Material = Enum.Material.Wood,
				Parent = model,
			})
		end
	end
	local sign = Parts.Post((cf * CFrame.new(w / 2 + 1.5, 0, -d / 2)).Position, 0.25, 4, { Name = "CorralSign", Color = wood, Material = Enum.Material.Wood, Parent = model })
	local list = corrals[player] or {}
	local names = {}
	for _, breed in list do
		table.insert(names, H.Breeds[breed].DisplayName)
	end
	Parts.Label(sign, `Corral ({#list}/{B.CorralSize})` .. (if #names > 0 then "\n" .. table.concat(names, ", ") else ""), Color3.fromRGB(255, 235, 200), 60, 3)
	local prompt = FilteredPrompt.Make(sign, "SwapHorse", "Swap horse", "Owner", 1)
	prompt:SetAttribute("OwnerUserId", player.UserId)
	prompt.ObjectText = if #list > 0 then `Saddle the {H.Breeds[list[1]].DisplayName}` else "Corral is empty"
	prompt.Triggered:Connect(function(who)
		if who == player then
			swapHorse(player)
		end
	end)
	model.Parent = baseModel
	corralModels[player] = model
end

-- For saving: breeds waiting in the corral.
function HorseService.GetCorral(player: Player): { string }?
	local list = corrals[player]
	return if list and #list > 0 then table.clone(list) else nil
end

-- For loading: put saved horses back in the corral.
function HorseService.SetCorral(player: Player, list: unknown)
	if typeof(list) ~= "table" then
		return
	end
	local clean = {}
	for _, breed in list :: { any } do
		if typeof(breed) == "string" and H.Breeds[breed] and #clean < B.CorralSize then
			table.insert(clean, breed)
		end
	end
	corrals[player] = clean
	refreshCorral(player)
end

-- For saving: the breed of the player's horse (nil if none).
function HorseService.GetSaveData(player: Player): string?
	local h = horses[player]
	return if h then h.Breed else nil
end

-- For loading: give back a saved horse, standing by your base or camp.
function HorseService.Restore(player: Player, breed: unknown)
	if typeof(breed) ~= "string" or not H.Breeds[breed] or horses[player] then
		return
	end
	giveHorse(player, breed, respawnPoint(player))
end

-- Admin console: replaces the player's horse with a new one of this breed, standing beside them.
function HorseService.AdminGive(player: Player, breed: string, cf: CFrame)
	removeHorse(player)
	giveHorse(player, breed, cf)
end

-- Admin console: take health off your own horse (it can die and respawn as normal).
function HorseService.AdminHurt(player: Player, amount: number): (boolean, string)
	local h = horses[player]
	if not h or h.Dead then
		return false, "You don't have a horse out."
	end
	local health = (h.Model:GetAttribute("Health") or 0) - amount
	h.Model:SetAttribute("Health", health)
	lastHit[h.Model] = os.clock()
	if health <= 0 then
		killHorse(h, player)
		return true, "Your horse went down."
	end
	refreshLabel(h)
	return true, `Horse health {math.ceil(health)}/{h.Model:GetAttribute("MaxHealth")}. It heals after {H.RegenDelaySeconds}s without being hit.`
end

-- An NPC (lawman) on horseback: builds a horse of this breed under the NPC and
-- welds it on, like a player riding. The NPC's WalkSpeed is left to the caller.
-- Returns the horse model (destroy it when the NPC goes).
function HorseService.MountNpc(npc: Model, breed: string): Model?
	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not humanoid or not root or not H.Breeds[breed] or humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		return nil
	end
	local model, body = buildHorseModel(breed, root.CFrame * CFrame.new(0, -RIDER_HEIGHT - BODY_HEIGHT, 0))
	local lawSaddle = Config.Saddles.Lawman
	SaddleService.Dress(model, body, lawSaddle.Saddle, lawSaddle.Main, lawSaddle.Accent)
	model:SetAttribute("NpcHorse", true)
	humanoid.HipHeight += H.MountedHipHeightBoost
	root.CFrame += Vector3.new(0, H.MountedHipHeightBoost, 0)
	setAnchored(model, false)
	model:PivotTo(root.CFrame * CFrame.new(0, -RIDER_HEIGHT, 0))
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = body
	weld.Parent = body
	model.Parent = folder -- in the Horses folder so every screen animates its legs
	npc:SetAttribute("Mounted", true)
	return model
end

-- Admin console: a tameable wild horse at a spot.
function HorseService.AdminSpawnWild(position: Vector3, breed: string?)
	spawnWildHorse(position, breed)
end

function HorseService.OnCharacterDied(player: Player)
	dismount(player)
end

function HorseService.Init()
	folder = Instance.new("Folder")
	folder.Name = "Horses"
	folder.Parent = Workspace

	for _ = 1, H.WildHorses do
		spawnWildHorse()
	end
	buildHorseTrader()

	BaseService.Changed:Connect(function(player)
		if player.Parent then
			refreshCorral(player)
		end
	end)
	-- a new saddle or colours show on the player's horse straight away
	SaddleService.Changed:Connect(function(player)
		local h = horses[player]
		if h and not h.Dead and h.Model.Parent then
			SaddleService.Dress(h.Model, h.Body, SaddleService.Get(player))
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			corrals[player] = nil
			corralModels[player] = nil
		end)
	end)

	-- Owned horses heal slowly once they haven't been hit for a while
	task.spawn(function()
		while true do
			task.wait(1)
			local now = os.clock()
			for _, h in horses do
				local model = h.Model
				local health = model:GetAttribute("Health") or 0
				local max = model:GetAttribute("MaxHealth") or health
				if not h.Dead and health < max and now - (lastHit[model] or 0) >= H.RegenDelaySeconds then
					model:SetAttribute("Health", math.min(max, health + max * H.RegenPercentPerSecond))
					refreshLabel(h)
				end
			end
		end
	end)

	Remotes.HorseAction.OnServerEvent:Connect(function(player, action)
		if action == "Dismount" then
			dismount(player)
		elseif action == "Whistle" then
			local h = horses[player]
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not h or h.Rider or h.Dead or not root then
				return
			end
			local now = os.clock()
			local last = lastWhistle[player]
			if last and now - last < H.WhistleCooldownSeconds then
				Notify.Send(player, `Your horse is tired. Whistle again in {math.ceil(H.WhistleCooldownSeconds - (now - last))}s.`, "error")
				return
			end
			lastWhistle[player] = now
			standAt(h, root.Position + root.CFrame.RightVector * 5, root.CFrame.LookVector)
			Notify.Send(player, "Your horse came running.", "gain")
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		-- deferred so the save system can read the horse first
		task.defer(function()
			removeHorse(player)
			lastWhistle[player] = nil
		end)
	end)
end

return HorseService
