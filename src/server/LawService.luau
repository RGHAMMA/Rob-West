--[[
	LawService: wanted level and NPC lawmen (design doc section 10).

	  - You become WANTED when you blow up a collector or toll booth, rob the
	    Nitro Express (crack its safe), or steal a horse.
	  - 30 seconds later (no timer on screen) lawmen ride in from well out of
	    sight on common horses, track you down and shoot at you with six-shooters.
	    A faster horse can outrun them.
	  - Get to your own base (or your faction camp if you have no base): a
	    10-minute timer starts. When it runs out you're no longer wanted.
	    You can leave during the timer, but the lawmen stay on you until it ends.
	  - Never go home? Wanted ends after 25 minutes. Dying also clears it.
	  - Lawmen follow you to your base but don't shoot you while you're inside it,
	    unless you shoot at them from there. Then they fire back.
	  - Take the lawmen down and more arrive a minute later.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Notify = require(script.Parent.Notify)
local BaseService = require(script.Parent.BaseService)
local NitroService = require(script.Parent.NitroService)
local HorseService = require(script.Parent.HorseService)
local WeaponLooks = require(ReplicatedStorage.Shared.WeaponLooks)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local L = Config.Law

local LawService = {}

type Lawman = { Model: Model, Humanoid: Humanoid, Root: BasePart, LastShot: number, LastPos: Vector3, Track: AnimationTrack?, Horse: Model? }
type Case = {
	Player: Player,
	StartedAt: number,
	BaseTimerStartedAt: number?,
	Lawmen: { Lawman },
	NextReinforceAt: number?,
	FirstSpawnAt: number?, -- the lawmen haven't shown up yet
	ProvokedUntil: number,
}

local cases: { [Player]: Case } = {}
local folder: Folder
local rng = Random.new()

local RUN_ANIMATION = "rbxassetid://507767714" -- Roblox's default R15 run

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function homePosition(player: Player): Vector3?
	local base = BaseService.GetBasePosition(player)
	if base then
		return base
	end
	local faction = player:GetAttribute("Faction")
	return if faction then Config.Factions[faction].Center else nil
end

local function isAtHome(player: Player): boolean
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local home = homePosition(player)
	if not root or not home then
		return false
	end
	local radius = if BaseService.GetBasePosition(player) then L.BaseRadius else Config.Map.FactionCampRadius
	return (root.Position * Vector3.new(1, 0, 1) - home * Vector3.new(1, 0, 1)).Magnitude <= radius
end

-- How long wanted lasts once you're home: shorter with a tier 5+ base.
local function baseTimerSeconds(player: Player): number
	return BaseService.Perk(player, "WantedClearSeconds") or L.BaseTimerSeconds
end

local function publish(case: Case)
	local player = case.Player
	player:SetAttribute("Wanted", true)
	if case.BaseTimerStartedAt then
		player:SetAttribute("WantedState", "AtBase")
		player:SetAttribute("WantedEndsAt", case.BaseTimerStartedAt + baseTimerSeconds(player))
	else
		player:SetAttribute("WantedState", "Hunted")
		player:SetAttribute("WantedEndsAt", case.StartedAt + L.MaxWantedSeconds)
	end
end

---------------------------------------------------------------------------
-- Lawmen
---------------------------------------------------------------------------

local function spawnPointNear(player: Player): Vector3?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return nil
	end
	-- Prefer behind the player at full distance; near the map edge, try any
	-- direction, then a little closer (never closer than 60% of the distance).
	for attempt = 1, 36 do
		local back = -root.CFrame.LookVector * Vector3.new(1, 0, 1)
		local spread = if attempt <= 12 then 1 else math.pi
		local distance = L.SpawnDistance * (if attempt <= 24 then 1 else 0.6)
		local a = rng:NextNumber(-spread, spread)
		local dir = (CFrame.Angles(0, a, 0) * (if back.Magnitude > 0.1 then back.Unit else Vector3.new(0, 0, 1)))
		local p = root.Position * Vector3.new(1, 0, 1) + dir * distance
		if Landscape.InBounds(p.X, p.Z, 20) and not Zones.IsInTown(p) and Zones.IsFlatGround(p, 6) then
			return Vector3.new(p.X, Zones.GroundY(p.X, p.Z), p.Z)
		end
	end
	return nil
end

local function spawnLawman(case: Case)
	local point = spawnPointNear(case.Player)
	if not point then
		return
	end
	local description = Instance.new("HumanoidDescription")
	description.HeadColor = Color3.fromRGB(230, 190, 150)
	description.LeftArmColor = Color3.fromRGB(230, 190, 150)
	description.RightArmColor = Color3.fromRGB(230, 190, 150)
	description.TorsoColor = Color3.fromRGB(60, 50, 40)
	description.LeftLegColor = Color3.fromRGB(40, 40, 60)
	description.RightLegColor = Color3.fromRGB(40, 40, 60)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("Couldn't create a lawman:", model)
		return
	end
	model.Name = "Lawman"
	model:SetAttribute("Lawman", true)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	humanoid.DisplayName = "Lawman"
	humanoid.MaxHealth = L.LawmanHealth
	humanoid.Health = L.LawmanHealth
	humanoid.WalkSpeed = L.LawmanSpeed

	-- Six-shooter in hand (the only gun lawmen carry)
	local gun = Instance.new("Tool")
	gun.Name = "SixShooter"
	gun.CanBeDropped = false
	gun.RequiresHandle = true
	gun.Grip = WeaponLooks.Grip("SixShooter")
	local handle = WeaponLooks.MakeHandle("SixShooter")
	handle.Massless = true
	handle.CanQuery = false
	handle.Parent = gun
	WeaponLooks.AddExtras("SixShooter", handle, gun, true)
	gun.Parent = model

	-- a star badge so they're easy to spot
	local torso = model:FindFirstChild("UpperTorso") :: BasePart?
	if torso then
		local badge = Instance.new("Part")
		badge.Name = "Badge"
		badge.Shape = Enum.PartType.Ball
		badge.Size = Vector3.new(0.5, 0.5, 0.5)
		badge.Color = Color3.fromRGB(255, 210, 60)
		badge.Material = Enum.Material.Neon
		badge.CanCollide = false
		badge.Massless = true
		badge.CFrame = torso.CFrame * CFrame.new(-0.4, 0.3, -0.55)
		local w = Instance.new("WeldConstraint")
		w.Part0 = torso
		w.Part1 = badge
		w.Parent = badge
		badge.Parent = model
	end

	model:PivotTo(CFrame.new(point + Vector3.new(0, 4, 0)))
	model.Parent = folder
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	humanoid:EquipTool(gun)
	-- and a common horse under them
	local horse = HorseService.MountNpc(model, L.LawmanHorse)
	if horse then
		humanoid.WalkSpeed = Config.Horses.Breeds[L.LawmanHorse].Speed
		humanoid.Died:Connect(function()
			horse:Destroy()
		end)
		model.Destroying:Connect(function()
			horse:Destroy()
		end)
	end

	local lawman: Lawman = { Model = model, Humanoid = humanoid, Root = root, LastShot = 0, LastPos = root.Position, Track = nil, Horse = horse }
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator then
		local animation = Instance.new("Animation")
		animation.AnimationId = RUN_ANIMATION
		local track = animator:LoadAnimation(animation)
		track.Looped = true
		lawman.Track = track
	end
	humanoid.Died:Connect(function()
		task.delay(2, function()
			model:Destroy()
		end)
	end)
	table.insert(case.Lawmen, lawman)
end

local function removeLawmen(case: Case)
	for _, lawman in case.Lawmen do
		lawman.Model:Destroy()
	end
	table.clear(case.Lawmen)
end

local function lawmanThink(case: Case, lawman: Lawman, dt: number)
	local player = case.Player
	local character = player.Character
	local target = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local targetHumanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not target or not targetHumanoid or targetHumanoid.Health <= 0 then
		lawman.Humanoid:MoveTo(lawman.Root.Position)
		return
	end

	local distance = (target.Position - lawman.Root.Position).Magnitude
	-- Close in, but stop at shooting distance
	if distance > L.LawmanRange * 0.6 then
		lawman.Humanoid:MoveTo(target.Position)
		if lawman.Track and not lawman.Horse and not lawman.Track.IsPlaying then
			lawman.Track:Play()
		end
		-- jump if stuck
		if (lawman.Root.Position - lawman.LastPos).Magnitude < 0.5 then
			lawman.Humanoid.Jump = true
		end
	else
		lawman.Humanoid:MoveTo(lawman.Root.Position)
		if lawman.Track and lawman.Track.IsPlaying then
			lawman.Track:Stop()
		end
	end
	lawman.LastPos = lawman.Root.Position

	-- Shoot
	if distance > L.LawmanRange or os.clock() - lawman.LastShot < L.LawmanFireSeconds then
		return
	end
	if Zones.IsInTown(target.Position) then
		return -- no fighting in the Trading Post, even for the law
	end
	if isAtHome(player) and os.clock() > case.ProvokedUntil then
		return -- lawmen don't fire into your base unless you start it
	end
	lawman.LastShot = os.clock()
	local head = lawman.Model:FindFirstChild("Head") :: BasePart?
	local from = if head then head.Position else lawman.Root.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { folder }
	for _, other in case.Lawmen do
		if other.Horse then
			table.insert(ignore, other.Horse)
		end
	end
	params.FilterDescendantsInstances = ignore
	local result = Workspace:Raycast(from, (target.Position - from).Unit * L.LawmanRange, params)
	local hitPos = if result then result.Position else target.Position
	Remotes.Effect:FireAllClients("Tracer", "SixShooter", from, hitPos)
	Remotes.Effect:FireAllClients("Swing", lawman.Model, "SixShooter", "Shoot") -- recoil
	if result and result.Instance:IsDescendantOf(character) then
		if NitroService.Get(player) > 0 then
			NitroService.Detonate(player, nil)
		else
			targetHumanoid:TakeDamage(L.LawmanDamage)
		end
	end
end

---------------------------------------------------------------------------
-- Wanted
---------------------------------------------------------------------------

function LawService.ClearWanted(player: Player, message: string?)
	local case = cases[player]
	if not case then
		return
	end
	cases[player] = nil
	removeLawmen(case)
	player:SetAttribute("Wanted", nil)
	player:SetAttribute("WantedState", nil)
	player:SetAttribute("WantedEndsAt", nil)
	if message and player.Parent then
		Notify.Send(player, message, "gain")
	end
end

-- immediate (admin console) skips the 30-second head start.
function LawService.MakeWanted(player: Player, reason: string, immediate: boolean?)
	if not player.Parent or not player:GetAttribute("Faction") then
		return
	end
	local case = cases[player]
	if case then
		-- Another crime: the clock starts over
		case.StartedAt = now()
		case.BaseTimerStartedAt = nil
		publish(case)
		Notify.Send(player, `More trouble ({reason}). The law's still after you!`, "error")
		return
	end
	case = {
		Player = player,
		StartedAt = now(),
		BaseTimerStartedAt = nil,
		Lawmen = {},
		NextReinforceAt = nil,
		FirstSpawnAt = os.clock() + (if immediate then 0 else L.SpawnDelaySeconds),
		ProvokedUntil = 0,
	}
	cases[player] = case
	publish(case)
	Notify.Send(player, `You're WANTED for {reason}! Lawmen will be coming. Get back to your base.`, "error")
end

-- Called by CombatService when someone hits a lawman.
function LawService.OnLawmanHit(attacker: Player)
	local case = cases[attacker]
	if case and isAtHome(attacker) then
		case.ProvokedUntil = os.clock() + L.ProvokedSeconds
	end
end

function LawService.Init()
	folder = Instance.new("Folder")
	folder.Name = "Lawmen"
	folder.Parent = Workspace

	Players.PlayerRemoving:Connect(function(player)
		LawService.ClearWanted(player, nil)
	end)

	-- Lawmen brains and wanted timers
	task.spawn(function()
		local dt = 0.4
		while true do
			task.wait(dt)
			for player, case in cases do
				-- timers
				if not case.BaseTimerStartedAt and isAtHome(player) then
					-- Outlaws' tier 8 capstone: the law gives up the moment you reach your hideout
					if BaseService.HasCapstone(player, "Hideout") and BaseService.GetBasePosition(player) then
						LawService.ClearWanted(player, "You made it to your hideout. The law can't touch you here: you're no longer wanted.")
						continue
					end
					case.BaseTimerStartedAt = now()
					publish(case)
					Notify.Send(player, `You made it home. Lie low: your wanted status ends in {math.floor(baseTimerSeconds(player) / 60 + 0.5)} minutes.`, "gain")
				end
				local endsAt = player:GetAttribute("WantedEndsAt") or 0
				if now() >= endsAt then
					LawService.ClearWanted(player, "The law has given up on you. You're no longer wanted.")
					continue
				end

				-- lawmen
				for i = #case.Lawmen, 1, -1 do
					local lawman = case.Lawmen[i]
					if not lawman.Model.Parent or lawman.Humanoid.Health <= 0 then
						table.remove(case.Lawmen, i)
					else
						lawmanThink(case, lawman, dt)
					end
				end
				if case.FirstSpawnAt then
					if os.clock() >= case.FirstSpawnAt then
						case.FirstSpawnAt = nil
						for _ = 1, L.LawmenPerChase do
							spawnLawman(case)
						end
						if #case.Lawmen > 0 then
							Notify.Send(player, "Lawmen are riding in after you!", "error")
						end
					end
				elseif #case.Lawmen == 0 then
					if not case.NextReinforceAt then
						case.NextReinforceAt = os.clock() + L.ReinforceSeconds
					elseif os.clock() >= case.NextReinforceAt then
						case.NextReinforceAt = nil
						for _ = 1, L.LawmenPerChase do
							spawnLawman(case)
						end
						Notify.Send(player, "More lawmen are on your trail!", "error")
					end
				end
			end
		end
	end)
end

return LawService
