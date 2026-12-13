--[[
	CameraLock: the camera follows the mouse (no need to hold right-click), like
	most shooters. The cursor sits in the middle of the screen as your aim point.

	Getting the cursor back:
	  - It frees itself while any menu is open (Inventory, Map, Weapons, Trade,
	    Bounty board, Admin console, faction picker, Roblox's own menu).
	  - Press Alt (left or right) to free it, e.g. to click the buttons on the
	    side of the screen. Press Alt again to lock it.

	Only for mouse and keyboard. Phones and gamepads already turn the camera by
	dragging or with the stick, so nothing changes for them.
	The admin console's "mouselock" command turns the whole thing off and on.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Ui = require(script.Parent.Ui)

local player = Players.LocalPlayer

local CameraLock = {}

local TOGGLE_KEYS = { [Enum.KeyCode.LeftAlt] = true, [Enum.KeyCode.RightAlt] = true }
local MENU_SCAN_SECONDS = 0.15
local IGNORED_GUIS = { Hud = true, HudTopbar = true, Freecam = true }

local enabled = true -- switched off with the admin "mouselock" command
local freedByKey = false
local menuOpen = false
local hint: TextLabel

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
			refreshHint()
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

	-- After the camera and the aim controller each frame
	local wasLocked = false
	RunService:BindToRenderStep("RobWestCameraLock", Enum.RenderPriority.Camera.Value + 3, function()
		if not enabled or not usesMouse() or player:GetAttribute("Faction") == nil then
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
			-- (holding right-click still aims down sights, which locks the mouse itself)
			wasLocked = false
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end)
end

return CameraLock
