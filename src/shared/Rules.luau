--[[
	Rules: faction population balancing, shared by server and client
	(the client uses it to grey out factions you can't join).
]]

local Teams = game:GetService("Teams")

local Config = require(script.Parent.Config)

local Rules = {}

function Rules.GetCounts(): { [string]: number }
	local counts = {}
	for _, name in Config.FactionOrder do
		local team = Teams:FindFirstChild(name)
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
