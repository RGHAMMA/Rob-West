--[[
	PropertyService: toll booths, game traps and mines. One system runs all
	three (numbers in Config.Properties):

	  - Sites: each kind has fixed spots with a sign. Toll booth sites sit beside
	    the wagon trails (Landscape.TollBoothSites, Outlaws only), traps go on game
	    trails (ResourceService), mines on the plots at the diggings.
	  - Buy at the sign (E). Tier 2 is an upgrade of the one you own (U).
	  - Production: each property makes its items on a timer (Produce) and holds
	    up to Storage of each. Collect at the sign (E).
	      Toll booth: gunpowder, metal and gold, collected straight away.
	      Game trap:  rabbits. Collecting kneels and processes each rabbit with a
	                  knife (15 s each) into 1 meat and 1 hide.
	      Mine:       sacks of pay dirt. A dirt processor at a tier 2 base turns
	                  them into gold (DirtProcessorService).
	  - Upkeep: some eat meat and gunpowder every day from their own supplies.
	    Stock them up at the sign (G). Out of supplies = stops working.
	  - Repairs: some break down every few days (RepairEvery) and stop until
	    repaired at the sign (F) for RepairCost.
	  - Traps spring (ResetEvery) and stop until you reset them (F, free).
	  - Enemies can dynamite toll booths and traps (wrecked: half the stored
	    goods go to the attacker, repair to fix). Other factions can jump a
	    mine's claim (hold F) and take it over.
	  - Saving: properties are saved with you. When you come back they go back on
	    their site (or the nearest free one) and catch up on everything they
	    made and ate while you were away (up to 30 days).

	Prompt visibility is filtered per player by the client's PromptFilter.
	The server checks everything again here.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Landscape = require(ReplicatedStorage.Shared.Landscape)
local Zones = require(ReplicatedStorage.Shared.Zones)
local WeaponSounds = require(ReplicatedStorage.Shared.WeaponSounds)
local Parts = require(script.Parent.Parts)
local Inventory = require(script.Parent.Inventory)
local Notify = require(script.Parent.Notify)
local FilteredPrompt = require(script.Parent.FilteredPrompt)
local ResourceService = require(script.Parent.ResourceService)
local NitroService = require(script.Parent.NitroService)
local LongAction = require(script.Parent.LongAction)
local PropertyModels = require(script.Parent.PropertyModels)
local BaseService = require(script.Parent.BaseService)

local P = Config.Properties
local KINDS = { "TollBooth", "GameTrail", "Mine" }
local DAY = 24 * 3600
local STEP = 60 -- simulation step in seconds

local PropertyService = {}

-- Fired as (attacker: Player, owner: Player) when a toll booth or trap is
-- blown up. Main.server makes the attacker wanted.
local destroyedEvent = Instance.new("BindableEvent")
PropertyService.Destroyed = destroyedEvent.Event

type Site = {
	Kind: string,
	Key: string,
	Name: string, -- "East trail", "North Diggings", "Warrior Lands"
	CFrame: CFrame, -- where the model goes (on the ground, facing the right way)
	Sign: BasePart,
	Label: TextLabel,
	Contested: boolean, -- anyone but the owner may dynamite it
	Prompts: { [string]: ProximityPrompt },
	Prop: any,
	Plot: any?,
}

type Prop = {
	Kind: string,
	Tier: number,
	Owner: Player,
	OwnerFaction: string,
	Site: Site,
	Model: Model?,
	Stored: { [string]: number },
	Supplies: { [string]: number },
	Progress: { [string]: number },
	SinceRepair: number,
	SinceReset: number,
	Wrecked: boolean,
	HitsLeft: number,
	Fused: boolean,
	Busy: boolean, -- the owner is processing rabbits at it
}

local sites: { [string]: { Site } } = { TollBooth = {}, GameTrail = {}, Mine = {} }
local props: { Prop } = {}
local parked: { [Player]: { any } } = {} -- saved properties waiting for a free site
local pending: { [Player]: { any } } = {} -- loaded from the save, placed once the player is in their faction
local folder: Folder

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function tierInfo(p: Prop)
	return P[p.Kind].Tiers[p.Tier]
end

local function itemName(item: string): string
	if item == "Rabbit" then
		return "Rabbits"
	end
	local info = Config.ResourceInfo[item]
	return if info then info.DisplayName else item
end

local function plural(n: number, word: string): string
	return `{n} {word}{if n == 1 then "" else "s"}`
end

local function duration(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local d = math.floor(seconds / DAY)
	local h = math.floor((seconds % DAY) / 3600)
	local m = math.floor((seconds % 3600) / 60)
	if d > 0 then
		return `{d}d {h}h`
	elseif h > 0 then
		return `{h}h {m}m`
	end
	return `{m}m`
end

local function countOwned(player: Player, kind: string): number
	local n = 0
	for _, p in props do
		if p.Owner == player and p.Kind == kind then
			n += 1
		end
	end
	for _, data in parked[player] or {} do
		if data.Kind == kind then
			n += 1
		end
	end
	return n
end

local function updateOwnerAttributes(player: Player)
	for _, kind in KINDS do
		player:SetAttribute(`Owned{kind}`, countOwned(player, kind))
		player:SetAttribute(`Max{kind}`, P[kind].MaxPerPlayer + (BaseService.Perk(player, "ExtraPropertySlots") or 0))
	end
end

local function isBroken(p: Prop): boolean
	local t = tierInfo(p)
	return p.Wrecked or (t.RepairEvery ~= nil and p.SinceRepair >= t.RepairEvery)
end

local function isSprung(p: Prop): boolean
	local t = tierInfo(p)
	return t.ResetEvery ~= nil and p.SinceReset >= t.ResetEvery
end

local function outOfSupplies(p: Prop): boolean
	for item in tierInfo(p).Upkeep or {} do
		if (p.Supplies[item] or 0) <= 0 then
			return true
		end
	end
	return false
end

local function storedTotal(p: Prop): number
	local n = 0
	for _, amount in p.Stored do
		n += amount
	end
	return n
end

local function maxHits(faction: string): number
	return if faction == "Settlers" then P.SettlerDynamiteHits else 1
end

-- How many of this kind the player may own (tier 7+ bases add a slot).
local function maxOwned(player: Player, kind: string): number
	return P[kind].MaxPerPlayer + (BaseService.Perk(player, "ExtraPropertySlots") or 0)
end

-- True if the player's base is at least `tier`; tells them if not.
local function hasBaseTier(player: Player, tier: number?, what: string): boolean
	if tier and BaseService.GetTier(player) < tier then
		Notify.Send(player, `{what} needs a tier {tier} base. Upgrade your base first.`, "error")
		return false
	end
	return true
end

local function canAct(player: Player): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	return player:GetAttribute("Faction") ~= nil and humanoid ~= nil and humanoid.Health > 0
end

---------------------------------------------------------------------------
-- Simulation: production, upkeep, wear
---------------------------------------------------------------------------

local function step(p: Prop, dt: number)
	local t = tierInfo(p)
	local working = not (isBroken(p) or isSprung(p) or outOfSupplies(p))
	-- wear and the trap timer run on the clock, working or not
	if t.RepairEvery and not p.Wrecked then
		p.SinceRepair = math.min(p.SinceRepair + dt, t.RepairEvery)
	end
	if t.ResetEvery then
		p.SinceReset = math.min(p.SinceReset + dt, t.ResetEvery)
	end
	if not working then
		return
	end
	-- the workers eat whether or not there's room for more
	for item, perDay in t.Upkeep or {} do
		p.Supplies[item] = math.max(0, (p.Supplies[item] or 0) - perDay * dt / DAY)
	end
	for _, rule in t.Produce do
		local cap = t.Storage[rule.Item] or math.huge
		local have = p.Stored[rule.Item] or 0
		if have < cap then
			local progress = (p.Progress[rule.Item] or 0) + dt
			while progress >= rule.Every and have < cap do
				progress -= rule.Every
				have = math.min(cap, have + rule.Amount)
			end
			p.Progress[rule.Item] = if have >= cap then 0 else progress
			p.Stored[rule.Item] = have
		end
	end
end

-- Runs the property forward by `seconds` (in STEP-sized pieces).
local function advance(p: Prop, seconds: number)
	local left = math.clamp(seconds, 0, P.OfflineCatchUpMaxSeconds)
	while left > 0 do
		local dt = math.min(left, STEP)
		step(p, dt)
		left -= dt
	end
end

---------------------------------------------------------------------------
-- Looks: label, prompts, model
---------------------------------------------------------------------------

local function statusLine(p: Prop): string
	local t = tierInfo(p)
	if p.Wrecked then
		return "WRECKED: repair it"
	elseif isBroken(p) then
		return "NEEDS REPAIR"
	elseif isSprung(p) then
		return "TRAP SPRUNG: reset it"
	elseif outOfSupplies(p) then
		return "OUT OF SUPPLIES: stock it up"
	end
	local parts = {}
	if t.ResetEvery then
		table.insert(parts, `reset in {duration(t.ResetEvery - p.SinceReset)}`)
	end
	if t.RepairEvery then
		table.insert(parts, `repair in {duration(t.RepairEvery - p.SinceRepair)}`)
	end
	return if #parts > 0 then "Working, " .. table.concat(parts, ", ") else "Working"
end

local function suppliesLine(p: Prop): string?
	local t = tierInfo(p)
	if not t.Upkeep then
		return nil
	end
	local parts = {}
	local lasts = math.huge
	for item, perDay in t.Upkeep do
		local have = p.Supplies[item] or 0
		table.insert(parts, `{math.floor(have)}/{t.Supplies[item]} {itemName(item)}`)
		lasts = math.min(lasts, have / perDay * DAY)
	end
	table.sort(parts)
	return `Supplies: {table.concat(parts, ", ")} ({duration(lasts)} left)`
end

local function storedLine(p: Prop): string
	local t = tierInfo(p)
	local parts = {}
	for _, rule in t.Produce do
		table.insert(parts, `{p.Stored[rule.Item] or 0}/{t.Storage[rule.Item]} {itemName(rule.Item)}`)
	end
	return "Stored: " .. table.concat(parts, ", ")
end

local function forSaleText(kind: string, site: Site): string
	local cost = Inventory.CostText(P[kind].Tiers[1].Cost)
	if kind == "TollBooth" then
		return `Toll booth site for sale (Outlaws)\n{site.Name}\n{cost}`
	elseif kind == "GameTrail" then
		return `Game trail{if site.Contested then " (rich)" else ""}\nSet a snare: {cost}`
	end
	return `Mine claim for sale\n{cost}`
end

local OWNER_PROMPTS = { "Collect", "Fix", "Stock", "Upgrade" }

local function refreshSite(site: Site)
	local p: Prop? = site.Prop
	local prompts = site.Prompts
	if not p then
		site.Label.Text = forSaleText(site.Kind, site)
		site.Label.TextColor3 = Color3.fromRGB(255, 225, 140)
		prompts.Buy:SetAttribute("Active", true)
		for _, name in { "Collect", "Fix", "Stock", "Upgrade", "Dynamite", "Jump" } do
			if prompts[name] then
				prompts[name]:SetAttribute("Active", false)
			end
		end
		for _, prompt in prompts do
			prompt:SetAttribute("OwnerUserId", nil)
			prompt:SetAttribute("OwnerFaction", nil)
		end
		return
	end
	local t = tierInfo(p)
	local kindInfo = P[p.Kind]
	local lines = { `{p.Owner.DisplayName}'s {t.Name} (tier {p.Tier})`, storedLine(p) }
	local supplies = suppliesLine(p)
	if supplies then
		table.insert(lines, supplies)
	end
	table.insert(lines, statusLine(p))
	site.Label.Text = table.concat(lines, "\n")
	site.Label.TextColor3 = if isBroken(p) or isSprung(p) or outOfSupplies(p)
		then Color3.fromRGB(255, 140, 110)
		else (Config.Factions[p.OwnerFaction] and Config.Factions[p.OwnerFaction].Color or Color3.new(1, 1, 1)):Lerp(Color3.new(1, 1, 1), 0.5)

	prompts.Buy:SetAttribute("Active", false)
	prompts.Collect:SetAttribute("Active", not p.Wrecked and not p.Busy)
	prompts.Collect.ObjectText = if p.Kind == "GameTrail"
		then `{plural(p.Stored.Rabbit or 0, "rabbit")} ({kindInfo.ProcessSeconds}s each)`
		else storedLine(p)
	if isBroken(p) then
		prompts.Fix.ActionText = "Repair"
		prompts.Fix.ObjectText = Inventory.CostText(t.RepairCost)
		prompts.Fix:SetAttribute("Active", true)
	elseif isSprung(p) then
		prompts.Fix.ActionText = "Reset trap"
		prompts.Fix.ObjectText = "Free"
		prompts.Fix:SetAttribute("Active", true)
	else
		prompts.Fix:SetAttribute("Active", false)
	end
	prompts.Stock:SetAttribute("Active", t.Upkeep ~= nil)
	prompts.Stock.ObjectText = supplies or ""
	local nextTier = kindInfo.Tiers[p.Tier + 1]
	prompts.Upgrade:SetAttribute("Active", nextTier ~= nil and not isBroken(p))
	if nextTier then
		prompts.Upgrade.ActionText = `Upgrade to {nextTier.Name}`
		prompts.Upgrade.ObjectText = Inventory.CostText(nextTier.Cost)
			.. (if nextTier.RequiresBaseTier then ` (needs a tier {nextTier.RequiresBaseTier} base)` else "")
	end
	if prompts.Dynamite then
		prompts.Dynamite:SetAttribute("Active", not p.Wrecked and not p.Fused)
	end
	if prompts.Jump then
		prompts.Jump:SetAttribute("Active", true)
	end
	-- stack the owner's prompts without gaps
	local row = 0
	for _, name in OWNER_PROMPTS do
		local prompt = prompts[name]
		if prompt:GetAttribute("Active") then
			prompt.UIOffset = Vector2.new(0, row * 64)
			row += 1
		end
	end
	for _, prompt in prompts do
		prompt:SetAttribute("OwnerUserId", p.Owner.UserId)
		prompt:SetAttribute("OwnerFaction", p.OwnerFaction)
		prompt:SetAttribute("Contested", site.Contested)
	end
	-- goods piled up beside it
	if p.Model then
		if p.Kind == "GameTrail" then
			PropertyModels.ShowRabbits(p.Model, site.CFrame, p.Stored.Rabbit or 0)
		elseif p.Kind == "Mine" then
			PropertyModels.ShowSacks(p.Model, site.CFrame * CFrame.new(0, 0, Config.Mines.PlotRadius - 3.5), p.Stored.PayDirt or 0)
		end
	end
end

local function setWreckLook(p: Prop, wrecked: boolean)
	local model = p.Model
	if not model then
		return
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and not part:FindFirstAncestorWhichIsA("Model"):GetAttribute("PropertyWorker") then
			if part:GetAttribute("OriginalColor") == nil then
				part:SetAttribute("OriginalColor", part.Color)
			end
			part.Color = if wrecked then Color3.fromRGB(45, 40, 38) else part:GetAttribute("OriginalColor")
		end
	end
	local smoke = p.Site.Sign:FindFirstChild("WreckSmoke")
	if wrecked and not smoke then
		local s = Instance.new("Smoke")
		s.Name = "WreckSmoke"
		s.Color = Color3.fromRGB(60, 60, 60)
		s.RiseVelocity = 4
		s.Size = 3
		s.Parent = p.Site.Sign
	elseif not wrecked and smoke then
		smoke:Destroy()
	end
end

local function buildModel(p: Prop)
	if p.Model then
		p.Model:Destroy()
		p.Model = nil
	end
	local site = p.Site
	local model
	if p.Kind == "TollBooth" then
		model = PropertyModels.TollBooth(p.Tier, p.OwnerFaction, site.CFrame)
	elseif p.Kind == "GameTrail" then
		model = PropertyModels.Trap(p.Tier, site.CFrame)
	else
		model = PropertyModels.Mine(p.Tier, site.Plot)
	end
	model.Name = `{p.Owner.Name}_{p.Kind}`
	model:SetAttribute("OwnerUserId", p.Owner.UserId)
	model.Parent = folder
	p.Model = model
	if p.Wrecked then
		setWreckLook(p, true)
	end
end

---------------------------------------------------------------------------
-- Owning
---------------------------------------------------------------------------

local function newProp(owner: Player, kind: string, tier: number, site: Site): Prop
	local t = P[kind].Tiers[tier]
	local p: Prop = {
		Kind = kind,
		Tier = tier,
		Owner = owner,
		OwnerFaction = owner:GetAttribute("Faction") or "Settlers",
		Site = site,
		Model = nil,
		Stored = {},
		Supplies = table.clone(t.StartSupplies or {}),
		Progress = {},
		SinceRepair = 0,
		SinceReset = 0,
		Wrecked = false,
		HitsLeft = maxHits(owner:GetAttribute("Faction") or ""),
		Fused = false,
		Busy = false,
	}
	return p
end

local function place(p: Prop, site: Site)
	p.Site = site
	site.Prop = p
	table.insert(props, p)
	buildModel(p)
	refreshSite(site)
	updateOwnerAttributes(p.Owner)
end

local function remove(p: Prop)
	local index = table.find(props, p)
	if index then
		table.remove(props, index)
	end
	if p.Model then
		p.Model:Destroy()
		p.Model = nil
	end
	local smoke = p.Site.Sign:FindFirstChild("WreckSmoke")
	if smoke then
		smoke:Destroy()
	end
	if p.Site.Prop == p then
		p.Site.Prop = nil
		refreshSite(p.Site)
	end
	if p.Owner.Parent then
		updateOwnerAttributes(p.Owner)
	end
end

local function nearestFreeSite(kind: string, position: Vector3?, preferKey: string?): Site?
	local best, bestD = nil, math.huge
	for _, site in sites[kind] do
		if not site.Prop then
			if preferKey and site.Key == preferKey then
				return site
			end
			local d = if position then ((site.CFrame.Position - position) * Vector3.new(1, 0, 1)).Magnitude else 0
			if d < bestD then
				best, bestD = site, d
			end
		end
	end
	return best
end

---------------------------------------------------------------------------
-- Actions at the sign
---------------------------------------------------------------------------

local function buy(site: Site, player: Player)
	local kind = site.Kind
	local info = P[kind]
	if site.Prop or not canAct(player) then
		return
	end
	if info.Faction and player:GetAttribute("Faction") ~= info.Faction then
		Notify.Send(player, `Only {Config.Factions[info.Faction].DisplayName} can run a {string.lower(info.DisplayName)}.`, "error")
		return
	end
	if not hasBaseTier(player, info.RequiresBaseTier, `A {string.lower(info.DisplayName)}`) then
		return
	end
	if countOwned(player, kind) >= maxOwned(player, kind) then
		Notify.Send(player, `You can own {maxOwned(player, kind)} {string.lower(info.DisplayName)}s at most.`, "error")
		return
	end
	local cost = info.Tiers[1].Cost
	if not Inventory.Spend(player, cost) then
		Notify.Send(player, `A {string.lower(info.Tiers[1].Name)} costs {Inventory.CostText(cost)}.`, "error")
		return
	end
	place(newProp(player, kind, 1, site), site)
	local tips = {
		TollBooth = "It takes a cut of gunpowder, metal and gold from the trail. Keep it stocked with meat and gunpowder.",
		GameTrail = "It catches rabbits. Come back to process them, and reset the snare every few hours.",
		Mine = "Your miner digs sacks of pay dirt. A dirt processor at a tier 2 base turns them into gold.",
	}
	Notify.Send(player, `{info.Tiers[1].Name} bought! {tips[kind]}`, "gain")
end

local function knife(character: Model): Instance?
	local hand = character:FindFirstChild("RightHand") :: BasePart?
	if not hand then
		return nil
	end
	local holder = Instance.new("Model")
	holder.Name = "ProcessKnife"
	local function piece(name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material)
		local part = Instance.new("Part")
		part.Name = name
		part.Size = size
		part.Color = color
		part.Material = material
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.CFrame = hand.CFrame * offset
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = hand
		weld.Part1 = part
		weld.Parent = part
		part.Parent = holder
	end
	local grip = CFrame.new(0, -0.15, -0.1) * CFrame.Angles(math.rad(-90), 0, 0)
	piece("Handle", Vector3.new(0.18, 0.5, 0.22), grip, Color3.fromRGB(90, 60, 36), Enum.Material.Wood)
	piece("Blade", Vector3.new(0.06, 0.8, 0.2), grip * CFrame.new(0, 0.62, 0), Color3.fromRGB(200, 200, 205), Enum.Material.Metal)
	holder.Parent = character
	return holder
end

local function collect(site: Site, player: Player)
	local p: Prop? = site.Prop
	if not p or p.Owner ~= player or p.Wrecked or p.Busy or not canAct(player) then
		return
	end
	if storedTotal(p) <= 0 then
		Notify.Send(player, "Nothing to collect yet. Check back soon.", "error")
		return
	end
	if p.Kind == "GameTrail" then
		if not LongAction.CanStart(player) then
			return
		end
		local gives = P.GameTrail.RabbitGives
		p.Busy = true
		refreshSite(site)
		local total = p.Stored.Rabbit or 0
		local done = LongAction.Run(player, {
			Action = "Process",
			Period = 1.2,
			Seconds = P.GameTrail.ProcessSeconds,
			Rounds = total,
			Text = function(i)
				return `Processing rabbit {i} of {total}`
			end,
			FaceTowards = site.CFrame.Position,
			KeepGoing = function()
				return site.Prop == p and not p.Wrecked and (p.Stored.Rabbit or 0) > 0
			end,
			OnRound = function()
				if site.Prop ~= p or (p.Stored.Rabbit or 0) <= 0 then
					return
				end
				p.Stored.Rabbit -= 1
				for item, amount in gives do
					Inventory.Add(player, item, amount)
				end
				refreshSite(site)
			end,
			Prop = knife,
		})
		p.Busy = false
		if site.Prop == p then
			refreshSite(site)
		end
		if done > 0 then
			local parts = {}
			for item, amount in gives do
				table.insert(parts, `{amount * done} {itemName(item)}`)
			end
			table.sort(parts)
			Notify.Send(player, `Processed {plural(done, "rabbit")}: +{table.concat(parts, ", ")}`, "gain")
		end
		return
	end
	local parts = {}
	for item, amount in p.Stored do
		if amount > 0 then
			Inventory.Add(player, item, amount)
			table.insert(parts, `{amount} {itemName(item)}`)
			p.Stored[item] = 0
		end
	end
	table.sort(parts)
	Notify.Send(player, `+{table.concat(parts, ", ")} from your {string.lower(tierInfo(p).Name)}`, "gain")
	refreshSite(site)
end

local function fix(site: Site, player: Player)
	local p: Prop? = site.Prop
	if not p or p.Owner ~= player or not canAct(player) then
		return
	end
	local t = tierInfo(p)
	if isBroken(p) then
		if not Inventory.Spend(player, t.RepairCost) then
			Notify.Send(player, `Repairing costs {Inventory.CostText(t.RepairCost)}.`, "error")
			return
		end
		local wasWrecked = p.Wrecked
		p.Wrecked = false
		p.SinceRepair = 0
		p.HitsLeft = maxHits(p.OwnerFaction)
		if wasWrecked then
			setWreckLook(p, false)
		end
		Notify.Send(player, "Repaired! It's working again.", "gain")
	elseif isSprung(p) then
		p.SinceReset = 0
		Notify.Send(player, "Trap reset. It'll catch rabbits again.", "gain")
	end
	refreshSite(site)
end

local function stock(site: Site, player: Player)
	local p: Prop? = site.Prop
	if not p or p.Owner ~= player or not canAct(player) then
		return
	end
	local t = tierInfo(p)
	if not t.Upkeep then
		return
	end
	local added = {}
	local full = true
	for item in t.Upkeep do
		local room = math.floor(t.Supplies[item] - (p.Supplies[item] or 0))
		if room > 0 then
			full = false
			local give = math.min(room, Inventory.Get(player, item))
			if give > 0 then
				Inventory.Add(player, item, -give)
				p.Supplies[item] = (p.Supplies[item] or 0) + give
				table.insert(added, `{give} {itemName(item)}`)
			end
		end
	end
	if full then
		Notify.Send(player, "Its supplies are already full.", "info")
	elseif #added == 0 then
		local needs = {}
		for item in t.Upkeep do
			table.insert(needs, itemName(item))
		end
		table.sort(needs)
		Notify.Send(player, `You need {table.concat(needs, " and ")} to stock it up.`, "error")
	else
		table.sort(added)
		Notify.Send(player, `Stocked up: {table.concat(added, ", ")}.`, "gain")
	end
	refreshSite(site)
end

local function applyUpgrade(p: Prop)
	p.Tier += 1
	local t = tierInfo(p)
	-- what's left is kept up to what the new tier holds, then topped up to its
	-- starting supplies, which can be more than it holds (a grace period after upgrading)
	for item, cap in t.Supplies or {} do
		p.Supplies[item] = math.min(cap, p.Supplies[item] or 0)
	end
	for item, amount in t.StartSupplies or {} do
		p.Supplies[item] = math.max(p.Supplies[item] or 0, amount)
	end
	p.SinceRepair = 0
	p.SinceReset = 0
	buildModel(p)
	refreshSite(p.Site)
end

local function upgrade(site: Site, player: Player)
	local p: Prop? = site.Prop
	if not p or p.Owner ~= player or not canAct(player) then
		return
	end
	local nextTier = P[p.Kind].Tiers[p.Tier + 1]
	if not nextTier then
		return
	end
	if isBroken(p) then
		Notify.Send(player, "Repair it before you upgrade it.", "error")
		return
	end
	if not hasBaseTier(player, nextTier.RequiresBaseTier, `A {string.lower(nextTier.Name)}`) then
		return
	end
	if not Inventory.Spend(player, nextTier.Cost) then
		Notify.Send(player, `Upgrading costs {Inventory.CostText(nextTier.Cost)}.`, "error")
		return
	end
	applyUpgrade(p)
	Notify.Send(player, `Upgraded to a {string.lower(nextTier.Name)}!`, "gain")
end

-- Takes `fraction` of what's stored (rabbits come as meat and hide) for an attacker.
local function takeLoot(p: Prop, player: Player, fraction: number): string
	local parts = {}
	for item, amount in p.Stored do
		local take = math.floor(amount * fraction)
		if take > 0 then
			if item == "Rabbit" then
				for give, per in P.GameTrail.RabbitGives do
					Inventory.Add(player, give, take * per)
				end
				table.insert(parts, `{take} {itemName("Meat")}, {take} {itemName("Hide")}`)
			else
				Inventory.Add(player, item, take)
				table.insert(parts, `{take} {itemName(item)}`)
			end
		end
	end
	return table.concat(parts, ", ")
end

local function wreck(p: Prop, attacker: Player)
	p.Wrecked = true
	local loot = if attacker.Parent then takeLoot(p, attacker, P.AttackerLootFraction) else ""
	p.Stored = {}
	setWreckLook(p, true)
	refreshSite(p.Site)
	local what = string.lower(tierInfo(p).Name)
	if attacker.Parent then
		Notify.Send(attacker, `You wrecked {p.Owner.DisplayName}'s {what}` .. (if loot ~= "" then ` and took {loot}!` else "!"), "gain")
	end
	if p.Owner.Parent then
		Notify.Send(p.Owner, `{attacker.DisplayName} blew up your {what}! Go back to repair it.`, "error")
	end
	destroyedEvent:Fire(attacker, p.Owner)
end

-- Dynamite hurts every player in the blast (less further out) and sets off nitro.
local function hurtPlayersNear(position: Vector3, planter: Player)
	local D = Config.Dynamite
	for _, other in Players:GetPlayers() do
		local character = other.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid and humanoid.Health > 0 and not Zones.IsInTown(root.Position) then
			local distance = (root.Position - position).Magnitude
			if distance <= D.BlastRadius then
				if NitroService.Get(other) > 0 then
					NitroService.Detonate(other, planter)
				else
					humanoid:TakeDamage(D.BlastDamage * (1 - 0.5 * (distance / D.BlastRadius)))
				end
			end
		end
	end
end

local function plantDynamite(site: Site, player: Player)
	local p: Prop? = site.Prop
	if not p or p.Wrecked or p.Fused or not P[p.Kind].CanDynamite or not canAct(player) then
		return
	end
	local faction = player:GetAttribute("Faction")
	if player == p.Owner or not (site.Contested or faction ~= p.OwnerFaction) then
		return
	end
	if Inventory.GetDynamite(player) < 1 then
		Notify.Send(player, "You don't have any dynamite.", "error")
		return
	end
	Inventory.AddDynamite(player, -1)
	p.Fused = true
	refreshSite(site)
	local what = string.lower(tierInfo(p).Name)
	if p.Owner.Parent then
		Notify.Send(p.Owner, `Someone planted dynamite on your {what}!`, "error")
	end
	Notify.Send(player, `Dynamite planted! Get back, it blows in {Config.Dynamite.FuseSeconds} seconds.`)
	local stick = Parts.Block({
		Name = "Dynamite",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.4, 0.5, 0.5),
		CFrame = site.Sign.CFrame * CFrame.new(0, 0, -0.6),
		Color = Color3.fromRGB(200, 40, 40),
		CanCollide = false,
		Parent = site.Sign,
	})
	local sparks = Instance.new("Sparkles")
	sparks.SparkleColor = Color3.fromRGB(255, 200, 80)
	sparks.Parent = stick
	task.delay(Config.Dynamite.FuseSeconds, function()
		stick:Destroy()
		if site.Prop ~= p then
			return
		end
		local at = site.CFrame.Position + Vector3.new(0, 2, 0)
		local boom = Instance.new("Explosion")
		boom.Position = at
		boom.BlastRadius = 8
		boom.BlastPressure = 0 -- visual only
		boom.DestroyJointRadiusPercent = 0
		boom.Parent = Workspace
		WeaponSounds.PlayAt(at, WeaponSounds.Explosion)
		hurtPlayersNear(at, player)
		p.Fused = false
		p.HitsLeft -= 1
		if p.HitsLeft <= 0 then
			wreck(p, player)
		else
			refreshSite(site)
			if player.Parent then
				Notify.Send(player, `Settler property is tough. {p.HitsLeft} more dynamite to wreck it.`)
			end
		end
	end)
end

local function jump(site: Site, player: Player)
	local p: Prop? = site.Prop
	if not p or p.Kind ~= "Mine" or p.Owner == player or not canAct(player) then
		return
	end
	local owner = p.Owner
	if owner:GetAttribute("Faction") == player:GetAttribute("Faction") then
		Notify.Send(player, "That mine belongs to your own faction.", "error")
		return
	end
	if countOwned(player, "Mine") >= maxOwned(player, "Mine") then
		Notify.Send(player, `You can own {maxOwned(player, "Mine")} mines at most.`, "error")
		return
	end
	local loot = takeLoot(p, player, P.Mine.JumpLootFraction)
	p.Stored = {}
	p.Owner = player
	p.OwnerFaction = player:GetAttribute("Faction")
	buildModel(p)
	refreshSite(site)
	updateOwnerAttributes(owner)
	updateOwnerAttributes(player)
	Notify.Send(player, `You jumped {owner.DisplayName}'s claim! The {string.lower(tierInfo(p).Name)} is yours{if loot ~= "" then ` and so is the {loot} in it` else ""}.`, "gain")
	Notify.Send(owner, `{player.DisplayName} jumped your claim at the {site.Name}!`, "error")
end

---------------------------------------------------------------------------
-- Sites
---------------------------------------------------------------------------

local function makePrompts(site: Site)
	local info = P[site.Kind]
	local sign = site.Sign
	local buyPrompt = FilteredPrompt.Make(sign, "BuyProperty", `Buy {string.lower(info.Tiers[1].Name)}`, if info.Faction then "Faction" else "Anyone", 1)
	buyPrompt:SetAttribute("ForFaction", info.Faction)
	buyPrompt.ObjectText = Inventory.CostText(info.Tiers[1].Cost)
		.. (if info.RequiresBaseTier then ` (needs a tier {info.RequiresBaseTier} base)` else "")
	site.Prompts.Buy = buyPrompt
	site.Prompts.Collect = FilteredPrompt.Make(sign, "CollectProperty", if site.Kind == "GameTrail" then "Process rabbits" else "Collect", "Owner", 0.3)
	site.Prompts.Fix = FilteredPrompt.Make(sign, "FixProperty", "Repair", "Owner", 1, Enum.KeyCode.F)
	site.Prompts.Stock = FilteredPrompt.Make(sign, "StockProperty", "Stock up supplies", "Owner", 0.5, Enum.KeyCode.G)
	site.Prompts.Upgrade = FilteredPrompt.Make(sign, "UpgradeProperty", "Upgrade", "Owner", 1.5, Enum.KeyCode.U)
	if info.CanDynamite then
		site.Prompts.Dynamite = FilteredPrompt.Make(sign, "DynamiteProperty", "Plant dynamite", "Enemy", Config.Dynamite.PlantHoldSeconds, Enum.KeyCode.F)
	end
	if site.Kind == "Mine" then
		site.Prompts.Jump = FilteredPrompt.Make(sign, "JumpMine", "Jump claim", "OtherFaction", P.Mine.JumpHoldSeconds, Enum.KeyCode.F)
		site.Prompts.Jump.ObjectText = "Take this mine"
	end
	local handlers = { Buy = buy, Collect = collect, Fix = fix, Stock = stock, Upgrade = upgrade, Dynamite = plantDynamite, Jump = jump }
	for name, prompt in site.Prompts do
		local handler = handlers[name]
		prompt.Triggered:Connect(function(player)
			handler(site, player)
		end)
	end
end

local function newSite(kind: string, key: string, name: string, cf: CFrame, sign: BasePart, label: TextLabel, contested: boolean, plot: any?): Site
	local site: Site = {
		Kind = kind,
		Key = key,
		Name = name,
		CFrame = cf,
		Sign = sign,
		Label = label,
		Contested = contested,
		Prompts = {},
		Prop = nil,
		Plot = plot,
	}
	makePrompts(site)
	refreshSite(site)
	table.insert(sites[kind], site)
	return site
end

local function signPost(parent: Instance, position: Vector3): (BasePart, TextLabel)
	local y = Landscape.GroundY(position.X, position.Z)
	local sign = Parts.Post(Vector3.new(position.X, y, position.Z), 0.35, 5, {
		Name = "PropertySign",
		Color = Color3.fromRGB(110, 80, 50),
		Material = Enum.Material.Wood,
		Parent = parent,
	})
	local gui = Parts.Label(sign, "", Color3.fromRGB(255, 225, 140), 90, 5)
	gui.Size = UDim2.fromOffset(300, 96)
	return sign, gui:FindFirstChildOfClass("TextLabel") :: TextLabel
end

local function groundCf(position: Vector3, facing: Vector3): CFrame
	local at = Vector3.new(position.X, Landscape.GroundY(position.X, position.Z), position.Z)
	return CFrame.lookAt(at, at + facing)
end

local function buildSites()
	local signs = Instance.new("Folder")
	signs.Name = "Sites"
	signs.Parent = folder

	for _, s in Landscape.TollBoothSites do
		local cf = groundCf(s.Position, s.Facing)
		local sign, label = signPost(signs, (cf * CFrame.new(7, 0, -2)).Position)
		newSite("TollBooth", s.Key, `{s.Route} wagon trail`, cf, sign, label, false)
	end

	for i, node in ResourceService.GetCollectorNodes() do
		if node:GetAttribute("CollectorResource") == "Meat" then
			local pos = node:GetPivot().Position
			local rich = node:GetAttribute("Rich") == true
			-- the trap sits on the trail; the sign is the trail's marker post
			local cf = groundCf(pos + Vector3.new(3.5, 0, 0), Vector3.new(0, 0, -1))
			local sign = node:FindFirstChild("TrailMarker") :: BasePart?
			local label: TextLabel
			if sign then
				local gui = sign:FindFirstChild("Label") :: BillboardGui?
				if gui then
					gui.Size = UDim2.fromOffset(300, 96)
					gui.StudsOffset = Vector3.new(0, 5, 0)
					label = gui:FindFirstChildOfClass("TextLabel") :: TextLabel
				end
			else
				sign = signPost(node, pos + Vector3.new(-3, 0, 0))
			end
			if not label then
				local gui = Parts.Label(sign :: BasePart, "", Color3.fromRGB(255, 225, 140), 90, 5)
				gui.Size = UDim2.fromOffset(300, 96)
				label = gui:FindFirstChildOfClass("TextLabel") :: TextLabel
			end
			newSite("GameTrail", `Trail_{i}`, if rich then "buffalo range" else "Warrior Lands", cf, sign :: BasePart, label, rich)
		end
	end

	for _, plot in Landscape.MinePlots do
		local cf = groundCf(plot.Position, plot.Facing)
		local front = plot.Position - plot.Facing * (Config.Mines.PlotRadius - 2)
		local sign, label = signPost(signs, front)
		newSite("Mine", `Mine_{plot.Area}_{plot.Index}`, plot.AreaName, cf, sign, label, false, plot)
	end
end

---------------------------------------------------------------------------
-- Saving
---------------------------------------------------------------------------

local function toSave(p: Prop): { [string]: any }
	local pos = p.Site.CFrame.Position
	return {
		Kind = p.Kind,
		Tier = p.Tier,
		Site = p.Site.Key,
		X = math.floor(pos.X),
		Z = math.floor(pos.Z),
		Stored = table.clone(p.Stored),
		Supplies = table.clone(p.Supplies),
		Progress = table.clone(p.Progress),
		SinceRepair = p.SinceRepair,
		SinceReset = p.SinceReset,
		Wrecked = if p.Wrecked then true else nil,
		SavedAt = os.time(),
	}
end

function PropertyService.GetSaveData(player: Player): { any }?
	local list = {}
	for _, p in props do
		if p.Owner == player then
			table.insert(list, toSave(p))
		end
	end
	for _, data in parked[player] or {} do
		table.insert(list, data)
	end
	return if #list > 0 then list else nil
end

local function numberTable(t: any, allowed: { [string]: any }?): { [string]: number }
	local out = {}
	if typeof(t) == "table" then
		for k, v in t do
			if typeof(k) == "string" and typeof(v) == "number" and v == v and (not allowed or allowed[k] ~= nil) then
				out[k] = math.max(0, v)
			end
		end
	end
	return out
end

-- Puts a saved property back on the map (or parks it if every site is taken).
local function restoreOne(player: Player, data: any): boolean
	local kind = data.Kind
	local info = P[kind]
	if not info then
		return true -- unknown kind: drop it
	end
	local x, z = tonumber(data.X), tonumber(data.Z)
	local site = nearestFreeSite(kind, if x and z then Vector3.new(x, 0, z) else nil, data.Site)
	if not site then
		return false
	end
	local tier = math.clamp(math.floor(tonumber(data.Tier) or 1), 1, #info.Tiers)
	local p = newProp(player, kind, tier, site)
	local t = info.Tiers[tier]
	p.Stored = numberTable(data.Stored, t.Storage)
	for item, amount in p.Stored do
		p.Stored[item] = math.min(math.floor(amount), t.Storage[item])
	end
	p.Supplies = numberTable(data.Supplies, t.Supplies or {})
	p.Progress = numberTable(data.Progress)
	p.SinceRepair = tonumber(data.SinceRepair) or 0
	p.SinceReset = tonumber(data.SinceReset) or 0
	p.Wrecked = data.Wrecked == true
	local away = os.time() - (tonumber(data.SavedAt) or os.time())
	advance(p, away)
	place(p, site)
	return true
end

-- Called with what the save had (before the player is in their faction).
function PropertyService.SetPending(player: Player, list: any)
	if typeof(list) == "table" then
		pending[player] = list
	end
end

-- Called once the player is in their faction: put their properties back.
function PropertyService.RestorePending(player: Player)
	local list = pending[player]
	pending[player] = nil
	if not list then
		return
	end
	local placed, waiting = 0, {}
	for _, data in list do
		if typeof(data) == "table" then
			if restoreOne(player, data) then
				placed += 1
			else
				table.insert(waiting, data)
			end
		end
	end
	if #waiting > 0 then
		parked[player] = waiting
		Notify.Send(player, `Every site was taken, so {plural(#waiting, "property")} will go back up as soon as a spot is free.`, "error")
	end
	if placed > 0 then
		Notify.Send(player, `Your {if placed == 1 then "property is" else `{placed} properties are`} back, with everything made while you were away.`, "gain")
	end
	updateOwnerAttributes(player)
end

---------------------------------------------------------------------------
-- For other services
---------------------------------------------------------------------------

-- For bots: where each working toll booth and trap is, and whose faction it belongs to.
function PropertyService.GetActiveSpots(): { { Position: Vector3, Faction: string } }
	local spots = {}
	for _, p in props do
		if P[p.Kind].CanDynamite and not p.Wrecked then
			table.insert(spots, { Position = p.Site.CFrame.Position, Faction = p.OwnerFaction })
		end
	end
	return spots
end

---------------------------------------------------------------------------
-- Admin console
---------------------------------------------------------------------------

function PropertyService.Kinds(): { string }
	return KINDS
end

-- Turns what was typed ("toll", "trap", "mine") into a kind, or nil.
function PropertyService.MatchKind(typed: string?): string?
	if not typed or typed == "" then
		return nil
	end
	local t = string.lower(typed)
	if string.sub(t, 1, 4) == "toll" or t == "booth" then
		return "TollBooth"
	elseif string.find(t, "trap") or string.find(t, "trail") or t == "snare" or t == "game" then
		return "GameTrail"
	elseif string.sub(t, 1, 4) == "mine" or t == "pit" or t == "shaft" then
		return "Mine"
	end
	return nil
end

-- Gives the player one for free on the nearest free site, at `tier`.
function PropertyService.AdminGive(player: Player, kind: string, tier: number, position: Vector3): (boolean, string)
	if not player:GetAttribute("Faction") then
		return false, "Pick a faction first."
	end
	local site = nearestFreeSite(kind, position)
	if not site then
		return false, `Every {string.lower(P[kind].DisplayName)} site is taken. Try 'prop release'.`
	end
	local p = newProp(player, kind, 1, site)
	place(p, site)
	for _ = 2, math.clamp(tier, 1, #P[kind].Tiers) do
		applyUpgrade(p)
	end
	local note = if P[kind].Faction and player:GetAttribute("Faction") ~= P[kind].Faction then ` (normally {P[kind].Faction} only)` else ""
	return true, `You own a {string.lower(tierInfo(p).Name)} at the {site.Name}{note}. Type 'prop tp {string.lower(kind)}' to go there.`
end

local function mine(player: Player, kind: string?): { Prop }
	local list = {}
	for _, p in props do
		if p.Owner == player and (kind == nil or p.Kind == kind) then
			table.insert(list, p)
		end
	end
	return list
end

-- Runs fn on each of the player's properties (of one kind, or all). Returns how many.
function PropertyService.AdminEach(player: Player, kind: string?, action: string, amount: number?): number
	local list = mine(player, kind)
	for _, p in list do
		local t = tierInfo(p)
		if action == "fill" then
			for item, cap in t.Storage do
				p.Stored[item] = cap
			end
		elseif action == "ff" then
			advance(p, amount or 3600)
		elseif action == "break" then
			if t.RepairEvery then
				p.SinceRepair = t.RepairEvery
			end
		elseif action == "spring" then
			if t.ResetEvery then
				p.SinceReset = t.ResetEvery
			end
		elseif action == "empty" then
			for item in t.Upkeep or {} do
				p.Supplies[item] = 0
			end
		elseif action == "stock" then
			for item, cap in t.Supplies or {} do
				p.Supplies[item] = cap
			end
		elseif action == "fix" then
			if p.Wrecked then
				setWreckLook(p, false)
			end
			p.Wrecked = false
			p.SinceRepair = 0
			p.SinceReset = 0
			p.HitsLeft = maxHits(p.OwnerFaction)
		elseif action == "upgrade" then
			if P[p.Kind].Tiers[p.Tier + 1] then
				applyUpgrade(p)
			end
		elseif action == "wreck" then
			if P[p.Kind].CanDynamite and not p.Wrecked then
				p.Wrecked = true
				p.Stored = {}
				setWreckLook(p, true)
			end
		elseif action == "release" then
			remove(p)
		end
		if action ~= "release" then
			refreshSite(p.Site)
		end
	end
	if action == "release" then
		local keep = {}
		for _, data in parked[player] or {} do
			if kind and data.Kind ~= kind then
				table.insert(keep, data)
			end
		end
		parked[player] = if #keep > 0 then keep else nil
		updateOwnerAttributes(player)
	end
	return #list
end

-- One line per property the player owns.
function PropertyService.AdminList(player: Player): string
	local lines = {}
	for _, p in mine(player, nil) do
		table.insert(lines, `{tierInfo(p).Name} (tier {p.Tier}) at the {p.Site.Name}: {storedLine(p)}. {suppliesLine(p) or "No upkeep"}. {statusLine(p)}`)
	end
	for _, data in parked[player] or {} do
		table.insert(lines, `{data.Kind} waiting for a free site`)
	end
	return if #lines > 0 then table.concat(lines, "\n") else "You don't own any toll booths, traps or mines."
end

-- Where the player's property of this kind is (for 'prop tp').
function PropertyService.AdminPosition(player: Player, kind: string?): Vector3?
	local list = mine(player, kind)
	local p = list[1]
	if not p then
		return nil
	end
	return p.Site.Sign.Position + (p.Site.CFrame.Position - p.Site.Sign.Position) * Vector3.new(1, 0, 1) * 0.3 + Vector3.new(0, 1, 0)
end

-- A site of this kind to travel to (free ones first), for the Travel tab.
function PropertyService.SitePosition(kind: string, nameContains: string?): Vector3?
	local fallback = nil
	for _, site in sites[kind] do
		if not nameContains or string.find(string.lower(site.Name), string.lower(nameContains), 1, true) then
			local spot = site.Sign.Position + Vector3.new(3, 1, 3)
			if not site.Prop then
				return spot
			end
			fallback = fallback or spot
		end
	end
	return fallback
end

---------------------------------------------------------------------------

function PropertyService.Init()
	folder = Instance.new("Folder")
	folder.Name = "Properties"
	folder.Parent = Workspace
	buildSites()

	-- a tier 7 base adds a property slot of each kind
	BaseService.Changed:Connect(function(player)
		if player.Parent then
			updateOwnerAttributes(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		-- deferred so the save system can read the properties first
		task.defer(function()
			for i = #props, 1, -1 do
				local p = props[i]
				if p and p.Owner == player then
					remove(p)
				end
			end
			parked[player] = nil
			pending[player] = nil
		end)
	end)

	-- Live ticking while the owner is in the server
	task.spawn(function()
		local last = os.clock()
		local retryAt = 0
		while true do
			task.wait(5)
			local now = os.clock()
			local dt = now - last
			last = now
			for _, p in props do
				advance(p, dt)
				refreshSite(p.Site)
			end
			-- put parked properties back once a site frees up
			if now >= retryAt then
				retryAt = now + 30
				for player, list in parked do
					local waiting = {}
					for _, data in list do
						if not restoreOne(player, data) then
							table.insert(waiting, data)
						end
					end
					parked[player] = if #waiting > 0 then waiting else nil
					if #waiting < #list then
						Notify.Send(player, "A site came free, so your property is back on the map.", "gain")
						updateOwnerAttributes(player)
					end
				end
			end
		end
	end)
end

return PropertyService
