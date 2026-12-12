--[[
	AimController: aim down the sights with guns and the bow.

	  - Computer: hold the right mouse button.
	  - Controller: hold L2.
	  - Phone or tablet: tap the Aim button to aim, tap it again to stop.

	While aiming the camera zooms in (more for the rifle), moves over your
	shoulder, your mouse turns you, a dot marks the middle of the screen,
	and your weapon comes up to eye level. Shots are tighter while aiming
	(the server checks: see CombatService).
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
local ZOOM_FOV = { SixShooter = 50, Rifle = 30, Shotgun = 55, Bow = 42 } -- default view is 70
local SHOULDER_OFFSET = Vector3.new(1.7, 0.4, 0)
local ZOOM_TWEEN = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local aiming = false
local baseFov = 70
local baseSensitivity: number? = nil
local crosshair: Frame? = nil
local fovTween: Tween? = nil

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
			h.AutoRotate = false
			TweenService:Create(h, ZOOM_TWEEN, { CameraOffset = SHOULDER_OFFSET }):Play()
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
			TweenService:Create(h, ZOOM_TWEEN, { CameraOffset = Vector3.zero }):Play()
		end
		if baseSensitivity then
			local restore = baseSensitivity
			pcall(function()
				UserInputService.MouseDeltaSensitivity = restore
			end)
			baseSensitivity = nil
		end
		if not isTouch() then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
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
	-- runs after the default camera each frame
	RunService:BindToRenderStep("RobWestAim", Enum.RenderPriority.Camera.Value + 2, function()
		if not aiming then
			return
		end
		if not isTouch() then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter -- the mouse turns you
		end
		-- face where the camera looks (not while riding: the horse steers)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local camera = Workspace.CurrentCamera
		if root and camera and not character:GetAttribute("Mounted") then
			local look = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
			if look.Magnitude > 0.1 then
				root.CFrame = CFrame.lookAt(root.Position, root.Position + look)
			end
		end
	end)
	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end

return AimController
