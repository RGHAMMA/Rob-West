--[[
	SaveService: saves each player's progress with Roblox DataStores.

	Saved: faction, Gold / Meat / Hide / Gunpowder, dynamite, pickaxe, base (spot,
	tier, land claim tier, stash, supplies, busted or not; a base looted while
	its owner is offline is written in straight away),
	horse (breed), toll booths, game traps and mines (tier, what's stored,
	supplies and wear; they catch up on what they made while you were away,
	see PropertyService) and the dirt processor add-on. Weapons and cosmetics
	are added from Main.server.
	Not saved: nitroglycerin (too fragile to keep!) and wanted status.

	When: on joining (load), every few minutes, when you leave, and when the
	server shuts down.

	In Studio this only works if "Enable Studio Access to API Services" is on
	(Home > Game Settings > Security). Without it the game still runs, it just
	doesn't save, and prints a warning in Output.
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local BaseService = require(script.Parent.BaseService)
local HorseService = require(script.Parent.HorseService)
local GearService = require(script.Parent.GearService)
local PropertyService = require(script.Parent.PropertyService)

local SaveService = {}

local STORE_NAME = "RobWest_PlayerData_v1"
local AUTOSAVE_SECONDS = 180

local store: DataStore? = nil
local loaded: { [Player]: boolean } = {} -- only save players whose data loaded fine
local extraSavers: { (Player, { [string]: any }) -> () } = {}
local extraLoaders: { (Player, { [string]: any }) -> () } = {}

local function key(player: Player): string
	return "player_" .. player.UserId
end

-- A base standing on this server while its owner is offline was looted:
-- write just its base into the owner's save.
local function writeOfflineBase(userId: number, baseData: { [string]: any })
	if not store then
		return
	end
	local ok, err = pcall(function()
		(store :: DataStore):UpdateAsync("player_" .. userId, function(old)
			if typeof(old) ~= "table" then
				return nil -- nothing saved for them: leave it alone
			end
			old.Base = baseData
			return old
		end)
	end)
	if not ok then
		warn(`[Save] Couldn't save the offline base of user {userId}: {err}`)
	end
end

-- Other services can add their own fields (e.g. unlocked weapons).
function SaveService.AddField(saver: (Player, { [string]: any }) -> (), loader: (Player, { [string]: any }) -> ())
	table.insert(extraSavers, saver)
	table.insert(extraLoaders, loader)
end

local function snapshot(player: Player): { [string]: any }
	local resources = {}
	for _, resource in Config.Resources do
		resources[resource] = Inventory.Get(player, resource)
	end
	local data = {
		Version = 1,
		Faction = player:GetAttribute("Faction"),
		Resources = resources,
		Dynamite = Inventory.GetDynamite(player),
		Base = BaseService.GetSaveData(player),
		PendingBaseTier = player:GetAttribute("PendingBaseTier"),
		PendingClaimTier = player:GetAttribute("PendingClaimTier"),
		Pickaxe = if GearService.Has(player) then true else nil,
		-- toll booths, traps and mines, with their stock, supplies and wear
		Properties = PropertyService.GetSaveData(player),
		DirtProcessor = if player:GetAttribute("HasDirtProcessor") then true else nil,
		Horse = HorseService.GetSaveData(player),
	}
	for _, saver in extraSavers do
		saver(player, data)
	end
	return data
end

local function write(player: Player, data: { [string]: any })
	if not store or not loaded[player] then
		return
	end
	local ok, err = pcall(function()
		(store :: DataStore):UpdateAsync(key(player), function()
			return data
		end)
	end)
	if not ok then
		warn(`[Save] Couldn't save {player.Name}: {err}`)
	end
end

function SaveService.Save(player: Player)
	write(player, snapshot(player))
end

-- Loads saved data. Returns the data table, or nil for a new player
-- (or if saving is unavailable).
function SaveService.Load(player: Player): { [string]: any }?
	if not store then
		return nil
	end
	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return (store :: DataStore):GetAsync(key(player))
		end)
		if ok then
			loaded[player] = true
			return if typeof(result) == "table" then result else nil
		end
		warn(`[Save] Load attempt {attempt} failed for {player.Name}: {result}`)
		task.wait(2)
	end
	-- Don't save over their real data if we couldn't read it
	Notify.Send(player, "Couldn't load your saved progress, so this session won't be saved.", "error")
	return nil
end

-- Applies everything except the faction-dependent parts (base, horse),
-- which need the player to be in their faction first.
function SaveService.ApplyBasics(player: Player, data: { [string]: any })
	if typeof(data.Resources) == "table" then
		-- Old saves had one "Game" resource; it's now Meat and Hide, split in half (rounded up).
		local oldGame = tonumber(data.Resources.Game)
		if oldGame and data.Resources.Meat == nil and data.Resources.Hide == nil then
			local half = math.ceil(math.max(0, oldGame) / 2)
			data.Resources.Meat = half
			data.Resources.Hide = half
		end
		for _, resource in Config.Resources do
			local amount = tonumber(data.Resources[resource])
			if amount then
				Inventory.Add(player, resource, math.floor(amount) - Inventory.Get(player, resource))
			end
		end
	end
	local dynamite = tonumber(data.Dynamite)
	if dynamite then
		player:SetAttribute("Dynamite", math.max(0, math.floor(dynamite)))
	end
	local pendingTier = tonumber(data.PendingBaseTier)
	if pendingTier then
		player:SetAttribute("PendingBaseTier", pendingTier)
	end
	local pendingClaim = tonumber(data.PendingClaimTier)
	if pendingClaim then
		player:SetAttribute("PendingClaimTier", pendingClaim)
	end
	if data.Pickaxe == true then
		GearService.Give(player)
	end
	-- (old saves' CollectorCredits and MineCredits are from the old cheap
	-- collectors and mines, and are no longer used)
	PropertyService.SetPending(player, data.Properties)
	if data.DirtProcessor == true then
		player:SetAttribute("HasDirtProcessor", true)
	end
	for _, loader in extraLoaders do
		loader(player, data)
	end
end

function SaveService.ApplyFactionStuff(player: Player, data: { [string]: any })
	if data.Base then
		BaseService.Restore(player, data.Base)
	end
	if data.Horse then
		HorseService.Restore(player, data.Horse)
	end
	PropertyService.RestorePending(player)
end

function SaveService.Init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		-- Quick test read: in Studio without API access this fails straight away
		local probeOk, probeErr = pcall(function()
			return result:GetAsync("probe")
		end)
		if probeOk then
			store = result
		else
			warn("[Save] Saving is OFF: " .. tostring(probeErr))
			warn("[Save] In Studio, turn on Home > Game Settings > Security > Enable Studio Access to API Services.")
		end
	else
		warn("[Save] Saving is OFF: " .. tostring(result))
		warn("[Save] In Studio, turn on Home > Game Settings > Security > Enable Studio Access to API Services.")
	end

	BaseService.SetOfflineSaver(writeOfflineBase)

	Players.PlayerRemoving:Connect(function(player)
		-- take the snapshot right away, before other systems clean up
		local data = snapshot(player)
		task.spawn(function()
			write(player, data)
			loaded[player] = nil
		end)
	end)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for _, player in Players:GetPlayers() do
				task.spawn(SaveService.Save, player)
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for _, player in Players:GetPlayers() do
			pending += 1
			task.spawn(function()
				SaveService.Save(player)
				pending -= 1
			end)
		end
		local waited = 0
		while pending > 0 and waited < 25 do
			task.wait(0.5)
			waited += 0.5
		end
	end)
end

return SaveService
