--[[
	HorseService: horses (design doc section 5).

	  - Wild horses roam the wild horse plains in no-man's-land, by the Warrior
	    border. Hold the Tame prompt to try to tame one. Warriors tame faster and
	    succeed more often. Rare breeds are only found wild (or by stealing).
	  - The horse trader in the Trading Post sells common horses and mustangs.
	  - Ride your horse (hold E on it). You can use your weapons while riding.
	    Press Dismount on screen to get off. Whistle brings your horse to you.
	  - Stealing: hold the Steal prompt on someone's unattended horse. The owner
	    gets an alert. Outlaws steal faster. (Thieves will become wanted once
	    the lawmen are in.)
	  - Horses can be shot by other factions. A horse that dies comes back at
	    its owner's base after a minute, so it's never lost for good.
	  - One horse per player for now. Horses aren't saved between sessions yet.

	How riding works: the horse is welded under the player and the player's
	walking speed goes up, so the normal controls work on every device.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local BaseService = require(script.Parent.BaseService)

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
local savedHumanoid: { [Player]: { HipHeight: number, WalkSpeed: number } } = {}

local BODY_HEIGHT = 4.2 -- body centre above the ground

---------------------------------------------------------------------------
-- Model
---------------------------------------------------------------------------

local function buildHorseModel(breed: string, cf: CFrame): (Model, BasePart)
	local info = H.Breeds[breed]
	local color = info.Color
	local dark = color:Lerp(Color3.new(0, 0, 0), 0.45)
	local model = Instance.new("Model")
	model.Name = breed

	local body = Parts.Block({
		Name = "Body",
		Size = Vector3.new(2.4, 2.6, 6),
		CFrame = cf * CFrame.new(0, BODY_HEIGHT, 0),
		Color = color,
		Material = Enum.Material.Fabric,
		Parent = model,
	})
	local function add(name: string, size: Vector3, offset: CFrame, partColor: Color3)
		local part = Parts.Block({
			Name = name,
			Size = size,
			CFrame = body.CFrame * offset,
			Color = partColor,
			Material = Enum.Material.Fabric,
			CanCollide = false,
			Parent = model,
		})
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = body
		weld.Part1 = part
		weld.Parent = part
		return part
	end
	add("Neck", Vector3.new(1.3, 2.8, 1.4), CFrame.new(0, 1.6, -3) * CFrame.Angles(math.rad(-30), 0, 0), color)
	add("Mane", Vector3.new(0.4, 2.4, 1), CFrame.new(0, 2, -2.6) * CFrame.Angles(math.rad(-30), 0, 0), dark)

	-- Moving parts are joined with Motor6Ds so each player's screen can animate
	-- them (legs, head nod, tail swish). See client ProceduralAnimation.luau.
	-- joint: where the joint sits on the body; hang: where the part's centre is from the joint.
	local function addJointed(name: string, size: Vector3, joint: CFrame, hang: CFrame, partColor: Color3)
		local part = Parts.Block({
			Name = name,
			Size = size,
			CFrame = body.CFrame * joint * hang,
			Color = partColor,
			Material = Enum.Material.Fabric,
			CanCollide = false,
			Parent = model,
		})
		local motor = Instance.new("Motor6D")
		motor.Name = name .. "Joint"
		motor.Part0 = body
		motor.Part1 = part
		motor.C0 = joint
		motor.C1 = hang:Inverse()
		motor.Parent = body
		return part
	end
	addJointed("Head", Vector3.new(1.2, 1.2, 2.6), CFrame.new(0, 2.8, -3.4), CFrame.new(0, 0, -0.9), color)
	addJointed("Tail", Vector3.new(0.5, 2.4, 0.5), CFrame.new(0, 0.9, 3) * CFrame.Angles(math.rad(25), 0, 0), CFrame.new(0, -1.1, 0), dark)
	for _, leg in { { "LegFL", -0.8, -2.3 }, { "LegFR", 0.8, -2.3 }, { "LegBL", -0.8, 2.3 }, { "LegBR", 0.8, 2.3 } } do
		addJointed(leg[1], Vector3.new(0.6, 3.2, 0.6), CFrame.new(leg[2], -1.3, leg[3]), CFrame.new(0, -1.6, 0), dark)
	end
	model.PrimaryPart = body
	-- an Animator makes sure every player's screen updates the leg joints,
	-- even while the horse's body is anchored
	local controller = Instance.new("AnimationController")
	controller.Parent = model
	Instance.new("Animator").Parent = controller
	-- only the body is anchored; everything else hangs off it
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part ~= body then
			part.Anchored = false
			part.Massless = true
		end
	end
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
	local flat = Vector3.new(position.X, 0, position.Z)
	local look = facing and Vector3.new(facing.X, 0, facing.Z) or Vector3.new(0, 0, -1)
	if look.Magnitude < 0.1 then
		look = Vector3.new(0, 0, -1)
	end
	setAnchored(h.Model, true)
	h.Model:PivotTo(CFrame.lookAt(flat + Vector3.new(0, BODY_HEIGHT, 0), flat + Vector3.new(0, BODY_HEIGHT, 0) + look))
end

local function refreshLabel(h: Horse)
	local breed = H.Breeds[h.Breed]
	h.Label.Text = `{h.Owner.DisplayName}'s {breed.DisplayName}`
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
	local saved = savedHumanoid[player]
	if humanoid and saved then
		humanoid.HipHeight = saved.HipHeight
		humanoid.WalkSpeed = saved.WalkSpeed
	end
	savedHumanoid[player] = nil
	if character then
		character:SetAttribute("Mounted", nil)
	end
	player:SetAttribute("Riding", false)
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

	savedHumanoid[player] = { HipHeight = humanoid.HipHeight, WalkSpeed = humanoid.WalkSpeed }
	-- Lift the player up to saddle height, then hang the horse under them
	root.CFrame = CFrame.new(h.Body.Position + Vector3.new(0, 2, 0)) * h.Body.CFrame.Rotation
	humanoid.HipHeight += H.MountedHipHeightBoost
	humanoid.WalkSpeed = H.Breeds[h.Breed].Speed

	setAnchored(h.Model, false)
	h.Model:PivotTo(root.CFrame * CFrame.new(0, -1.4, 0))
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = h.Body
	weld.Parent = h.Body
	h.Weld = weld
	h.Rider = player
	character:SetAttribute("Mounted", true)
	player:SetAttribute("Riding", true)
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
	Notify.Send(attacker, `You took down {owner.DisplayName}'s horse.`)
	if owner.Parent then
		Notify.Send(owner, `Your horse went down! It'll be back at your base in {H.RespawnSeconds} seconds.`, "error")
	end
	task.delay(H.RespawnSeconds, function()
		if horses[owner] ~= h or not owner.Parent then
			return
		end
		h.Dead = false
		h.Model:SetAttribute("Health", H.Health)
		h.Model.Parent = folder
		standAt(h, respawnPoint(owner).Position, nil)
		refreshPrompts(h)
	end)
end

-- Called by CombatService when a weapon hits an owned horse.
function HorseService.DamageHorse(model: Model, damage: number, attacker: Player): boolean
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
	local health = (model:GetAttribute("Health") or H.Health) - damage
	model:SetAttribute("Health", health)
	if health <= 0 then
		killHorse(h, attacker)
	end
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

giveHorse = function(player: Player, breed: string, cf: CFrame): Horse
	local model, body = buildHorseModel(breed, cf)
	-- saddle in the owner's faction colour
	local faction = player:GetAttribute("Faction")
	local saddle = Parts.Block({
		Name = "Saddle",
		Size = Vector3.new(2.6, 0.4, 2),
		CFrame = body.CFrame * CFrame.new(0, 1.4, 0),
		Color = if faction then Config.Factions[faction].Color else Color3.fromRGB(90, 50, 30),
		Material = Enum.Material.Leather,
		CanCollide = false,
		Parent = model,
	})
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = body
	weld.Part1 = saddle
	weld.Parent = saddle

	model:SetAttribute("Horse", true)
	model:SetAttribute("Health", H.Health)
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

local function plainsCenter(): Vector3
	local a = math.rad(H.PlainsAngleDegrees)
	return Vector3.new(math.cos(a), 0, math.sin(a)) * H.PlainsDistance
end

local function randomBreed(): string
	local roll = rng:NextNumber()
	local total = 0
	for _, breed in { "Common", "Mustang", "Appaloosa" } do
		total += H.WildBreedChances[breed]
		if roll <= total then
			return breed
		end
	end
	return "Common"
end

local spawnWildHorse: () -> ()

local function wildWander(model: Model, home: Vector3)
	while model.Parent do
		task.wait(rng:NextNumber(2, 5))
		if not model.Parent or model:GetAttribute("Bolting") then
			continue
		end
		local current = model:GetPivot().Position
		local a = rng:NextNumber(0, math.pi * 2)
		local target = home + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, H.PlainsRadius)
		target = Vector3.new(target.X, BODY_HEIGHT, target.Z)
		local flat = Vector3.new(target.X - current.X, 0, target.Z - current.Z)
		if flat.Magnitude > 1 then
			local startCf = CFrame.lookAt(current, current + flat)
			local endCf = CFrame.lookAt(target, target + flat)
			local steps = math.max(1, math.floor(flat.Magnitude / 8 / 0.1))
			for i = 1, steps do
				if not model.Parent then
					return
				end
				model:PivotTo(startCf:Lerp(endCf, i / steps))
				task.wait(0.1)
			end
		end
	end
end

spawnWildHorse = function()
	local home = plainsCenter()
	local a = rng:NextNumber(0, math.pi * 2)
	local spot = home + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:NextNumber(0, H.PlainsRadius)
	local breed = randomBreed()
	local model, body = buildHorseModel(breed, CFrame.new(spot) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0))
	model:SetAttribute("WildHorse", true)
	Parts.Label(body, `Wild {H.Breeds[breed].DisplayName}`, Color3.fromRGB(240, 230, 210), 50, 3)

	local prompt = FilteredPrompt.Make(body, "TamePrompt", "Tame", "Anyone", H.TameHoldSeconds)
	prompt.ObjectText = if H.Breeds[breed].Rare then "Rare breed!" else H.Breeds[breed].DisplayName
	prompt:SetAttribute("HoldFor_Warriors", H.WarriorTameHoldSeconds)
	local busy = false
	prompt.Triggered:Connect(function(player)
		if busy or not model.Parent or not player:GetAttribute("Faction") then
			return
		end
		if horses[player] then
			Notify.Send(player, "You already have a horse.", "error")
			return
		end
		busy = true
		local chance = if player:GetAttribute("Faction") == "Warriors" then H.WarriorTameChance else H.TameChance
		if rng:NextNumber() <= chance then
			local spotCf = CFrame.new(model:GetPivot().Position * Vector3.new(1, 0, 1)) * model:GetPivot().Rotation
			model:Destroy()
			giveHorse(player, breed, spotCf)
			Notify.Send(player, `You tamed a {H.Breeds[breed].DisplayName}! Hold E on it to ride.`, "gain")
			task.delay(H.WildRespawnSeconds, spawnWildHorse)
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

local function buildHorseTrader()
	local a = math.rad(330)
	local pos = Vector3.new(math.cos(a), 0, math.sin(a)) * 30
	local stand = Parts.Block({
		Name = "HorseTrader",
		Size = Vector3.new(6, 3.5, 3),
		CFrame = CFrame.lookAt(pos + Vector3.new(0, 1.75, 0), Vector3.new(0, 1.75, 0)),
		Color = Color3.fromRGB(130, 90, 55),
		Material = Enum.Material.WoodPlanks,
		Parent = folder,
	})
	Parts.Label(stand, "Horse Trader", Color3.fromRGB(255, 235, 200), 80, 4)
	for i, breed in { "Common", "Mustang" } do
		local cost = H.ForSale[breed]
		local prompt = FilteredPrompt.Make(stand, `Buy{breed}`, `Buy {H.Breeds[breed].DisplayName}`, "Anyone", 0.5, if i == 1 then Enum.KeyCode.E else Enum.KeyCode.F)
		prompt.ObjectText = Inventory.CostText(cost)
		prompt.UIOffset = Vector2.new(0, (i - 1) * 60)
		prompt.Triggered:Connect(function(player)
			if horses[player] then
				Notify.Send(player, "You already have a horse.", "error")
				return
			end
			if not Inventory.Spend(player, cost) then
				Notify.Send(player, `A {H.Breeds[breed].DisplayName} costs {Inventory.CostText(cost)}.`, "error")
				return
			end
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local spot = if root then root.Position + root.CFrame.RightVector * 5 else pos + Vector3.new(0, 0, 6)
			giveHorse(player, breed, CFrame.new(spot * Vector3.new(1, 0, 1)))
			Notify.Send(player, `You bought a {H.Breeds[breed].DisplayName}! Hold E on it to ride.`, "gain")
		end)
	end
end

local function plainsSign()
	local p = plainsCenter()
	local toCenter = -p.Unit
	local post = Parts.Post(p + toCenter * (H.PlainsRadius + 10), 0.5, 8, {
		Name = "PlainsSign",
		Color = Color3.fromRGB(110, 80, 50),
		Parent = folder,
	})
	Parts.Label(post, "Wild Horse Plains", Color3.fromRGB(255, 235, 200), 200, 5)
end

---------------------------------------------------------------------------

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
	plainsSign()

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
