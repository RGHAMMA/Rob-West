--[[
	AimController: aim down the sights with guns and the bow.

	  - Computer: hold the right mouse button.
	  - Controller: hold L2.
	  - Phone or tablet: tap the Aim button to aim, tap it again to stop.

	While aiming with a gun, the camera sits right behind the gun's iron sights
	(rear notch and front post, see WeaponLooks) and zooms in, so the gun is in
	the middle of the screen. With the bow, the camera sits just left of the
	bow, so the bow is slightly right of centre and the dot stays visible.
	Your mouse turns you, and your head is hidden so it can't block the view.
	Shots are tighter while aiming (the server checks: see CombatService).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local CombatAnimation = require(script.Parent.CombatAnimation)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local AimController = {}

local AIM_ACTION = "RobWestAim"
local ZOOM_FOV = { SixShooter = 50, Rifle = 30, Shotgun = 55, DoubleBarrel = 55, Bow = 42, LeMat = 52, Dragoon = 48, Winchester = 34, Sharps = 24, RollingBlock = 24 } -- default view is 70
-- Gun: how far behind the rear sight your eye is, and how far above its centre
local EYE_BEHIND_SIGHT = 0.9
local EYE_ABOVE_SIGHT = 0 -- studs above the rear sight's top
-- Bow: where the camera sits relative to the bow (behind, left, up), in studs
-- (high enough to look over your bow arm, which is also faded out)
local BOW_CAMERA = Vector3.new(-0.7, 0.95, 2.4)
local BOW_ARM_FADE = { RightUpperArm = 0.85, RightLowerArm = 0.6 }
local ZOOM_TWEEN = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local aiming = false
local baseFov = 70
local baseSensitivity: number? = nil
local crosshair: Frame? = nil
local fovTween: Tween? = nil
-- The normal camera's view, before we move it behind the sights. Roblox's
-- camera reads its own last view back each frame, so we hand this back to it
-- first; otherwise the gap between the sights and your real look direction
-- would add up every frame and the view would drift.
local trueView: CFrame? = nil

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function heldRangedWeapon(): string?
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	local name = tool and tool:GetAttribute("Weapon")
	local weapon = name and Config.Weapons[name]
	if weapon and weapon.Kind == "Ranged" then
		return name
	end
	return nil
end

local function humanoid(): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function tweenFov(fov: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	if fovTween then
		fovTween:Cancel()
	end
	fovTween = TweenService:Create(camera, ZOOM_TWEEN, { FieldOfView = fov })
	fovTween:Play()
end

-- Hide your own head and hat while aiming so they can't block the sights
-- Fade your bow arm while aiming the bow, so it can't cover the view
local function setBowArmFaded(faded: boolean)
	local character = player.Character
	if not character then
		return
	end
	for name, amount in BOW_ARM_FADE do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part.LocalTransparencyModifier = if faded then amount else 0
		end
	end
end

local function setHeadHidden(hidden: boolean)
	local character = player.Character
	if not character then
		return
	end
	local value = if hidden then 1 else 0
	local head = character:FindFirstChild("Head")
	if head then
		for _, thing in head:GetDescendants() do
			if thing:IsA("Decal") then
				thing.LocalTransparencyModifier = value
			end
		end
		(head :: BasePart).LocalTransparencyModifier = value
	end
	for _, accessory in character:GetChildren() do
		if accessory:IsA("Accessory") then
			local handle = accessory:FindFirstChild("Handle")
			local attachment = handle and handle:FindFirstChildOfClass("Attachment")
			-- only things worn on the head (hats, hair, glasses)
			local onHead = attachment and string.find(attachment.Name, "Hat")
				or attachment and string.find(attachment.Name, "Hair")
				or attachment and string.find(attachment.Name, "Face")
			if handle and onHead then
				(handle :: BasePart).LocalTransparencyModifier = value
			end
		end
	end
end

-- Puts the camera behind the sights. Runs after the normal camera each frame.
-- The sight view is smoothed a little so footsteps and the horse's gait
-- don't shake it; aiming still follows the mouse straight away.
local SMOOTHING = 30 -- higher = snappier
local smoothedSight: CFrame? = nil

local function settle(target: CFrame, dt: number): CFrame
	local previous = smoothedSight
	if not previous or (previous.Position - target.Position).Magnitude > 4 then
		smoothedSight = target
		return target
	end
	local alpha = 1 - math.exp(-SMOOTHING * dt)
	-- smooth where the eye is; keep the direction exact so aim isn't sluggish
	local position = previous.Position:Lerp(target.Position, alpha)
	smoothedSight = target.Rotation + position
	return smoothedSight :: CFrame
end

local function sightCamera(camera: Camera, character: Model, dt: number)
	local tool = character:FindFirstChildOfClass("Tool")
	if not tool then
		return
	end
	local front = tool:FindFirstChild("FrontSight") :: BasePart?
	local rearL = tool:FindFirstChild("RearSightL") :: BasePart?
	local rearR = tool:FindFirstChild("RearSightR") :: BasePart?
	local handle = tool:FindFirstChild("Handle") :: BasePart?
	if front and rearL and rearR and handle then
		-- gun: look down the sights, from just behind the rear notch
		-- the eye sits on the line across the tops of the rear notch and the
		-- front post, so the post's tip is right on the crosshair
		local up = handle.CFrame.UpVector
		local rear = (rearL.Position + rearR.Position) / 2 + up * (rearL.Size.Y / 2 + EYE_ABOVE_SIGHT)
		local forward = front.Position + up * (front.Size.Y / 2) - rear
		if forward.Magnitude < 0.1 then
			return
		end
		forward = forward.Unit
		local eye = rear - forward * EYE_BEHIND_SIGHT
		camera.CFrame = settle(CFrame.lookAt(eye, eye + forward, up), dt)
		setHeadHidden(true)
		setBowArmFaded(false)
	elseif tool:GetAttribute("Weapon") == "Bow" and handle then
		-- bow: keep looking where you aim, from just left of and behind the bow
		local rotation = camera.CFrame.Rotation
		camera.CFrame = settle(CFrame.new(handle.Position) * rotation * CFrame.new(BOW_CAMERA), dt)
		setHeadHidden(true)
		setBowArmFaded(true)
	end
end

local function setAiming(on: boolean)
	local weaponName = heldRangedWeapon()
	if on and not weaponName then
		on = false
	end
	if on == aiming then
		return
	end
	aiming = on
	CombatAnimation.SetLocalAiming(on)
	Remotes.WeaponAction:FireServer("Aim", on)

	local h = humanoid()
	local camera = Workspace.CurrentCamera
	if on then
		baseFov = if camera then camera.FieldOfView else 70
		tweenFov(ZOOM_FOV[weaponName :: string] or 50)
		if h then
			-- on foot your body turns with the camera; on a horse the horse
			-- keeps steering and you twist at the waist instead
			h.AutoRotate = player.Character ~= nil and player.Character:GetAttribute("Mounted") == true
		end
		-- slower mouse while zoomed in, so small adjustments are easy
		pcall(function()
			baseSensitivity = UserInputService.MouseDeltaSensitivity
			UserInputService.MouseDeltaSensitivity = (baseSensitivity :: number) * ((ZOOM_FOV[weaponName :: string] or 50) / baseFov)
		end)
	else
		tweenFov(baseFov)
		if h then
			h.AutoRotate = true
		end
		setHeadHidden(false)
		setBowArmFaded(false)
		if baseSensitivity then
			local restore = baseSensitivity
			pcall(function()
				UserInputService.MouseDeltaSensitivity = restore
			end)
			baseSensitivity = nil
		end
		-- (CameraLock unlocks the mouse again if it should be free)
		if trueView and camera then
			camera.CFrame = trueView
		end
		trueView = nil
		smoothedSight = nil
	end
	if crosshair then
		crosshair.Visible = on
	end
end

function AimController.IsAiming(): boolean
	return aiming
end

-- Show the Aim button / right mouse only while holding a gun or the bow
local function refreshBinding()
	if not heldRangedWeapon() then
		setAiming(false)
		ContextActionService:UnbindAction(AIM_ACTION)
		return
	end
	ContextActionService:BindAction(AIM_ACTION, function(_, state, input)
		if input.UserInputType == Enum.UserInputType.Touch then
			-- the on-screen button toggles
			if state == Enum.UserInputState.Begin then
				setAiming(not aiming)
			end
		elseif state == Enum.UserInputState.Begin then
			setAiming(true)
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			setAiming(false)
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.UserInputType.MouseButton2, Enum.KeyCode.ButtonL2)
	ContextActionService:SetTitle(AIM_ACTION, "Aim")
	ContextActionService:SetPosition(AIM_ACTION, UDim2.new(1, -250, 1, -110))
end

local function buildCrosshair()
	local gui = Instance.new("ScreenGui")
	gui.Name = "AimCrosshair"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 5
	local dot = Instance.new("Frame")
	dot.Name = "Dot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(6, 6)
	dot.BackgroundColor3 = Color3.new(1, 1, 1)
	dot.BorderSizePixel = 0
	dot.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = dot
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Thickness = 1.5
	stroke.Parent = dot
	dot.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	crosshair = dot
end

local function watchCharacter(character: Model)
	setAiming(false)
	refreshBinding()
	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			task.defer(refreshBinding)
		end
	end)
	character.ChildRemoved:Connect(function(child)
		if child:IsA("Tool") then
			task.defer(refreshBinding)
		end
	end)
	local h = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if h then
		h.Died:Connect(function()
			setAiming(false)
		end)
	end
end

function AimController.Start()
	buildCrosshair()
	-- just before the normal camera: give it back its own view (see trueView)
	RunService:BindToRenderStep("RobWestAimRestore", Enum.RenderPriority.Camera.Value - 1, function()
		local camera = Workspace.CurrentCamera
		if aiming and trueView and camera then
			camera.CFrame = trueView
		end
	end)
	-- runs after the default camera each frame
	-- On a horse in first person, Roblox normally turns your body (and so the
	-- horse) to wherever the camera looks, which locks your view to the front.
	-- While riding, let the horse face the way it's moving instead, so you can
	-- look around freely.
	local gameSettings = UserSettings():GetService("UserGameSettings")
	RunService:BindToRenderStep("RobWestRideLook", Enum.RenderPriority.Camera.Value + 1, function()
		local character = player.Character
		if character and character:GetAttribute("Mounted") then
			pcall(function()
				if gameSettings.RotationType ~= Enum.RotationType.MovementRelative then
					gameSettings.RotationType = Enum.RotationType.MovementRelative
				end
			end)
		end
	end)

	RunService:BindToRenderStep("RobWestAim", Enum.RenderPriority.Camera.Value + 2, function(dt)
		if not aiming then
			return
		end
		-- (CameraLock keeps the mouse locked in the middle while aiming: the mouse turns you)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local camera = Workspace.CurrentCamera
		if not character or not camera then
			return
		end
		-- where you're really looking (the normal camera), for the aim pose
		trueView = camera.CFrame
		CombatAnimation.SetAimLook(camera.CFrame.LookVector)
		-- face where the camera looks (not while riding: the horse steers)
		if root and not character:GetAttribute("Mounted") then
			local look = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
			if look.Magnitude > 0.1 then
				root.CFrame = CFrame.lookAt(root.Position, root.Position + look)
			end
		end
		sightCamera(camera, character, dt)
	end)
	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end

return AimController
