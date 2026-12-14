--[[
	CameraLock: the camera follows the mouse (no need to hold right-click), like
	most shooters. The cursor sits in the middle of the screen as your aim point.

	Getting the cursor back:
	  - It frees itself while any menu is open (Inventory, Map, Weapons, Trade,
	    Bounty board, Admin console, faction picker, Roblox's own menu).
	  - Press Alt (left or right) to free it, e.g. to click the buttons on the
	    side of the screen. Press Alt again to lock it.

	Hiding the cursor when it isn't in use:
	  - Locked in the middle: always hidden, with or without a weapon or tool
	    in your hands (taking one out never brings the cursor back; aiming
	    down the sights shows the sight dot).
	  - Freed with Alt: shown, but it hides after a few seconds without moving
	    the mouse (Config.Cursor.IdleHideSeconds) and comes back when you move it.
	  - Menus open: always shown.
	The admin console's "cursorhide" command turns the hiding off and on.

	Only for mouse and keyboard. Phones and gamepads already turn the camera by
	dragging or with the stick, so nothing changes for them.
	The admin console's "mouselock" command turns the whole thing off and on.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ui = require(script.Parent.Ui)
local AimController = require(script.Parent.AimController)

local player = Players.LocalPlayer

local CameraLock = {}

local TOGGLE_KEYS = { [Enum.KeyCode.LeftAlt] = true, [Enum.KeyCode.RightAlt] = true }
local MENU_SCAN_SECONDS = 0.15
local IGNORED_GUIS = { Hud = true, HudTopbar = true, Freecam = true }

local enabled = true -- switched off with the admin "mouselock" command
local freedByKey = false
local menuOpen = false
local hint: TextLabel
local autoHide = true -- switched off with the admin "cursorhide" command
local lastMouseMove = os.clock()

local function usesMouse(): boolean
	return UserInputService.MouseEnabled and UserInputService.KeyboardEnabled
end

-- True if any of our menus (a big panel with a background) is showing.
local function anyMenuOpen(): boolean
	if GuiService.MenuIsOpen then
		return true
	end
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return false
	end
	for _, gui in playerGui:GetChildren() do
		if gui:IsA("ScreenGui") and gui.Enabled and not IGNORED_GUIS[gui.Name] then
			for _, child in gui:GetChildren() do
				if child:IsA("Frame") and child.Visible and child.BackgroundTransparency < 0.9 then
					local size = child.AbsoluteSize
					if size.X >= 300 and size.Y >= 200 then
						return true
					end
				end
			end
		end
	end
	return false
end

function CameraLock.IsLocked(): boolean
	return enabled and usesMouse() and not freedByKey and not menuOpen
end

function CameraLock.SetEnabled(on: boolean)
	enabled = on
	if not on then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
end

function CameraLock.IsEnabled(): boolean
	return enabled
end

function CameraLock.SetCursorAutoHide(on: boolean)
	autoHide = on
end

function CameraLock.IsCursorAutoHide(): boolean
	return autoHide
end

-- Should the mouse pointer be drawn right now?
local function cursorWanted(): boolean
	if not autoHide or not usesMouse() or player:GetAttribute("Faction") == nil then
		return true
	end
	if menuOpen or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() ~= nil then
		return true
	end
	if AimController.IsAiming() then
		return false -- the sight dot is the aim point
	end
	if enabled and not freedByKey then
		return false -- locked in the middle: never drawn, even holding a weapon or tool
	end
	-- free cursor (Alt, or mouse lock switched off): hide it while idle
	return os.clock() - lastMouseMove < Config.Cursor.IdleHideSeconds
end

local function refreshHint()
	if not hint then
		return
	end
	hint.Visible = enabled and usesMouse() and not menuOpen and player:GetAttribute("Faction") ~= nil
	hint.Text = if freedByKey then "Alt: lock mouse" else "Alt: free mouse"
end

function CameraLock.Start()
	local gui = Ui.ScreenGui("CameraLock", 1)
	hint = Ui.Label({
		Name = "MouseHint",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -8),
		Size = UDim2.fromOffset(120, 18),
		TextColor3 = Ui.Colors.Muted,
		TextStrokeTransparency = 0.6,
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 13,
		Visible = false,
		Parent = gui,
	})
	refreshHint()
	player:GetAttributeChangedSignal("Faction"):Connect(refreshHint)

	UserInputService.InputBegan:Connect(function(input)
		if TOGGLE_KEYS[input.KeyCode] and UserInputService:GetFocusedTextBox() == nil then
			freedByKey = not freedByKey
			lastMouseMove = os.clock() -- show the freed cursor straight away
			refreshHint()
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			lastMouseMove = os.clock()
		end
	end)

	task.spawn(function()
		while true do
			local now = anyMenuOpen()
			if now ~= menuOpen then
				menuOpen = now
				refreshHint()
			end
			task.wait(MENU_SCAN_SECONDS)
		end
	end)

	-- After the camera and the aim controller each frame. This is the only
	-- code that locks or frees the mouse: aiming down the sights asks for it
	-- through AimController.IsAiming() instead of setting it itself.
	local wasLocked = false
	local iconShown = true
	RunService:BindToRenderStep("RobWestCameraLock", Enum.RenderPriority.Camera.Value + 3, function()
		local want = cursorWanted()
		if want ~= iconShown then
			iconShown = want
			UserInputService.MouseIconEnabled = want
		end
		local isTouchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		if AimController.IsAiming() and not isTouchOnly then
			-- aiming down the sights: the mouse turns you
			wasLocked = true
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
			return
		end
		if not enabled or not usesMouse() or player:GetAttribute("Faction") == nil then
			-- not ours to manage: free it once, then leave it to Roblox
			if wasLocked then
				wasLocked = false
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end
			return
		end
		if CameraLock.IsLocked() then
			wasLocked = true
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		elseif not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
			-- freed (menu or Alt); holding right-click still turns the camera
			wasLocked = false
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end)
end

return CameraLock
