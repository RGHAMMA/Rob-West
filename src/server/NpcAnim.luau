--[[
	NpcAnim: the standard Roblox run and idle loops for NPCs (bots, lawmen,
	bandits). Call Moving / Stopped and it swaps between them.
]]

local RUN_ANIMATION = "rbxassetid://507767714"
local IDLE_ANIMATION = "rbxassetid://507766388"

export type Anims = { Run: AnimationTrack?, Idle: AnimationTrack? }

local NpcAnim = {}

local function load(animator: Animator, id: string, priority: Enum.AnimationPriority): AnimationTrack?
	local animation = Instance.new("Animation")
	animation.AnimationId = id
	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	if not ok or not track then
		return nil
	end
	track.Looped = true
	track.Priority = priority
	return track
end

function NpcAnim.Setup(humanoid: Humanoid): Anims
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	local anims: Anims = {
		Run = load(animator :: Animator, RUN_ANIMATION, Enum.AnimationPriority.Movement),
		Idle = load(animator :: Animator, IDLE_ANIMATION, Enum.AnimationPriority.Idle),
	}
	NpcAnim.Stopped(anims)
	return anims
end

function NpcAnim.Moving(anims: Anims)
	if anims.Idle and anims.Idle.IsPlaying then
		anims.Idle:Stop(0.2)
	end
	if anims.Run and not anims.Run.IsPlaying then
		anims.Run:Play(0.2)
	end
end

function NpcAnim.Stopped(anims: Anims)
	if anims.Run and anims.Run.IsPlaying then
		anims.Run:Stop(0.2)
	end
	if anims.Idle and not anims.Idle.IsPlaying then
		anims.Idle:Play(0.3)
	end
end

return NpcAnim
