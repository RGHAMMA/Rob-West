-- Notify: sends a short on-screen message to one player.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NotifyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Notify") :: RemoteEvent

local Notify = {}

function Notify.Send(player: Player, text: string, kind: string?)
	NotifyRemote:FireClient(player, text, kind or "info")
end

return Notify
