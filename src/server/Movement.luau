--[[
	Movement: the one place that sets a player's walk speed and jump.

	Before this, several services wrote Humanoid.WalkSpeed / JumpPower directly
	and tried to "save and restore" the old values. They fought each other: the
	nitro check reset WalkSpeed every 0.2 s, so the gold pickup's freeze never
	held (you could walk while kneeling), and because the pickup only put your
	jump back if WalkSpeed was still 0, your jump stayed at 0 for good.

	Now nothing saves or restores. Every service just says what it wants, and
	Movement works the right numbers out from scratch each time:

	  speed = base speed (on foot, or your horse's breed while riding)
	          x admin speed multiplier
	          capped by the lowest speed cap (e.g. carrying nitro)
	          0 while rooted
	  jump  = the normal StarterPlayer jump, or 0 while rooted

	  Movement.SetCap(player, "Nitro", 14)   -- nil clears it
	  local release = Movement.Root(player, "GoldPickup", function()
	      -- the player pressed a move or jump key while rooted (see RootedInput
	      -- on the client); optional
	  end)
	  release()                              -- safe to call more than once

	Roots and caps belong to the current character: dying or respawning clears
	them, so a lock can never outlive what it was for.
]]

local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Movement = {}

type Root = { OnMoveInput: (() -> ())? }

local roots: { [Player]: { [string]: Root } } = {}
local caps: { [Player]: { [string]: number } } = {}

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		return humanoid
	end
	return nil
end

-- Walking speed with no caps or roots: on foot, or the horse's while riding.
function Movement.BaseSpeed(player: Player): number
	local multiplier = player:GetAttribute("AdminSpeed")
	if typeof(multiplier) ~= "number" then
		multiplier = 1
	end
	if player:GetAttribute("Riding") then
		local breed = player:GetAttribute("HorseBreed")
		local info = breed and Config.Horses.Breeds[breed]
		if info then
			return info.Speed * multiplier
		end
	end
	return Config.WalkSpeed * multiplier
end

function Movement.IsRooted(player: Player): boolean
	local list = roots[player]
	return list ~= nil and next(list) ~= nil
end

-- Works out the speed and jump and puts them on the humanoid (only writes
-- what changed). Cheap; call it whenever anything it depends on changes.
function Movement.Refresh(player: Player)
	local humanoid = humanoidOf(player)
	if not humanoid then
		return
	end
	local rooted = Movement.IsRooted(player)
	local speed = Movement.BaseSpeed(player)
	for _, cap in caps[player] or {} do
		speed = math.min(speed, cap)
	end
	if rooted then
		speed = 0
	end
	local jumpHeight = if rooted then 0 else StarterPlayer.CharacterJumpHeight
	local jumpPower = if rooted then 0 else StarterPlayer.CharacterJumpPower

	if humanoid.WalkSpeed ~= speed then
		humanoid.WalkSpeed = speed
	end
	if humanoid.JumpHeight ~= jumpHeight then
		humanoid.JumpHeight = jumpHeight
	end
	if humanoid.JumpPower ~= jumpPower then
		humanoid.JumpPower = jumpPower
	end
	local character = humanoid.Parent :: Model
	if (character:GetAttribute("Rooted") == true) ~= rooted then
		character:SetAttribute("Rooted", if rooted then true else nil)
	end
end

-- A speed limit under a name (nil clears it). The lowest one wins.
function Movement.SetCap(player: Player, key: string, speed: number?)
	local list = caps[player]
	if speed == nil then
		if not list or list[key] == nil then
			return
		end
		list[key] = nil
	else
		if not list then
			list = {}
			caps[player] = list
		end
		if list[key] == speed then
			return
		end
		list[key] = speed
	end
	Movement.Refresh(player)
end

-- Holds the player in place (no walking, no jumping) until the returned
-- function is called, or the character dies or respawns. onMoveInput runs
-- (on the server) if the player presses a move or jump key meanwhile.
function Movement.Root(player: Player, key: string, onMoveInput: (() -> ())?): () -> ()
	local list = roots[player]
	if not list then
		list = {}
		roots[player] = list
	end
	local entry: Root = { OnMoveInput = onMoveInput }
	list[key] = entry
	Movement.Refresh(player)
	local character = player.Character
	return function()
		local current = roots[player]
		if current and current[key] == entry then
			current[key] = nil
		end
		if player.Character == character then
			Movement.Refresh(player)
		end
	end
end

-- Raises the character by `amount` studs above its normal height (riding:
-- you sit up in the saddle). Applied as an offset, never saved and restored:
-- setting 0 takes off exactly what was added, so anything else that changed
-- the height meanwhile (a new outfit, a different body size) is kept. The
-- offset lives on the character, so a new body always starts without it.
function Movement.SetHeightBoost(player: Player, amount: number)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return
	end
	local applied = character:GetAttribute("HeightBoost")
	if typeof(applied) ~= "number" then
		applied = 0
	end
	if amount == applied then
		return
	end
	humanoid.HipHeight += amount - applied
	character:SetAttribute("HeightBoost", if amount ~= 0 then amount else nil)
end

-- Admin console: what's holding a player back right now.
function Movement.Describe(player: Player): string
	local humanoid = humanoidOf(player)
	local rootNames, capNames = {}, {}
	for key in roots[player] or {} do
		table.insert(rootNames, key)
	end
	for key, speed in caps[player] or {} do
		table.insert(capNames, `{key} {speed}`)
	end
	return string.format(
		"Speed %s (base %s), jump height %s. Rooted by: %s. Speed caps: %s.",
		if humanoid then tostring(humanoid.WalkSpeed) else "-",
		tostring(Movement.BaseSpeed(player)),
		if humanoid then tostring(humanoid.JumpHeight) else "-",
		if #rootNames > 0 then table.concat(rootNames, ", ") else "none",
		if #capNames > 0 then table.concat(capNames, ", ") else "none"
	)
end

-- Admin console: drop every root and cap (a stuck player gets moving again).
function Movement.Reset(player: Player)
	roots[player] = nil
	caps[player] = nil
	Movement.Refresh(player)
end

local function clear(player: Player)
	roots[player] = nil
	caps[player] = nil
end

function Movement.Init()
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("MoveInput") :: RemoteEvent
	remote.OnServerEvent:Connect(function(player: Player)
		local list = roots[player]
		if not list then
			return
		end
		local callbacks = {}
		for _, entry in list do
			if entry.OnMoveInput then
				table.insert(callbacks, entry.OnMoveInput)
			end
		end
		for _, callback in callbacks do
			task.spawn(callback)
		end
	end)

	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			clear(player) -- a new body starts free
			local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
			if humanoid and player.Character == character then
				Movement.Refresh(player)
				humanoid.Died:Connect(function()
					if player.Character == character then
						clear(player)
					end
				end)
			end
		end)
		for _, attribute in { "AdminSpeed", "Riding", "HorseBreed" } do
			player:GetAttributeChangedSignal(attribute):Connect(function()
				Movement.Refresh(player)
			end)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(clear)
end

return Movement
