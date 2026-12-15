--[[
	Rules: faction population balancing, shared by server and client
	(the client uses it to grey out factions you can't join).
]]

local Teams = game:GetService("Teams")

local Config = require(script.Parent.Config)

local Rules = {}

-- "3 Gold, 2 Meat, 2 Hide" (skips zeros). Shared so menus and server messages match.
function Rules.CostText(cost: { [string]: number }): string
	local parts = {}
	for _, resource in Config.Resources do
		if cost[resource] and cost[resource] > 0 then
			table.insert(parts, `{cost[resource]} {Config.ResourceInfo[resource].DisplayName}`)
		end
	end
	return if #parts > 0 then table.concat(parts, ", ") else "nothing"
end

function Rules.GetCounts(): { [string]: number }
	local counts = {}
	for _, name in Config.FactionOrder do
		local team = Teams:FindFirstChild(Config.Factions[name].DisplayName)
		counts[name] = if team and team:IsA("Team") then #team:GetPlayers() else 0
	end
	return counts
end

-- You can't join a faction that's already MaxFactionLead players ahead of the smallest one.
function Rules.CanJoin(counts: { [string]: number }, factionName: string): boolean
	local smallest = math.huge
	for _, name in Config.FactionOrder do
		smallest = math.min(smallest, counts[name])
	end
	return counts[factionName] < smallest + Config.Balance.MaxFactionLead
end

-- The underdog is the one faction that's strictly smaller than both others.
function Rules.IsUnderdog(counts: { [string]: number }, factionName: string): boolean
	for _, name in Config.FactionOrder do
		if name ~= factionName and counts[name] <= counts[factionName] then
			return false
		end
	end
	return true
end

return Rules
