--[[
	WeaponController: your attacks. Tell the server what you attacked toward;
	the server decides what got hit.

	  - Click / tap (or the controller trigger): strike or shoot with the weapon
	    you're holding.
	  - Throw is its own button: Q on a keyboard, the Throw button on a phone or
	    tablet, or B on a controller. Only shows while you hold a throwable
	    weapon (tomahawk, spear). The weapon is gone from your hand until it
	    "comes back" when the throw cooldown ends.
	  - Aim down the sights with guns and the bow: see AimController.
	  - Guns reload by themselves when empty (six-shooter after 6 shots, rifle
	    after 5, shotgun after 4), or early with R. The rifle bolt and shotgun pump
	    are worked between shots as part of the shot (CombatAnimation).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local WeaponLooks = require(ReplicatedStorage.Shared.WeaponLooks)
local Hud = require(script.Parent.Hud)
local CombatAnimation = require(script.Parent.CombatAnimation)
local AimController = require(script.Parent.AimController)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer
local mouse = player:GetMouse()

local WeaponController = {}

local THROW_ACTION = "RobWestThrow"
WeaponController.THROW_KEY = Enum.KeyCode.Q

local RELOAD_ACTION = "RobWestReload"
local RELOAD_START_DELAY = 0.35 -- matches CombatService: the last shot's recoil plays first

-- Magazines: the server keeps the real count on the Tool ("Ammo", "Reloading").
-- We guess ahead of it here so the reload starts the moment you fire your last shot.
local predictedAmmo: { [Tool]: number } = {}
local reloadingUntil: { [Tool]: number } = {}
local ammoLabel: TextLabel? = nil

local hooked: { [Tool]: boolean } = {}
local lastUse: { [string]: number } = {}
local lastThrow: { [string]: number } = {}

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function equipped(): (Tool?, string?, any)
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	local weaponName = tool and tool:GetAttribute("Weapon")
	return tool, weaponName, weaponName and Config.Weapons[weaponName]
end

-- Where you're aiming a throw: the mouse on a computer, the middle of the
-- screen on a phone or controller
local function throwAim(range: number): Vector3?
	local character = player.Character
	local camera = Workspace.CurrentCamera
	if not character or not camera then
		return nil
	end
	if not isTouch() and UserInputService.MouseEnabled then
		return mouse.Hit.Position
	end
	local size = camera.ViewportSize
	local ray = camera:ViewportPointToRay(size.X / 2, size.Y / 2)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local result = Workspace:Raycast(ray.Origin, ray.Direction * (range + 60), params)
	return if result then result.Position else ray.Origin + ray.Direction * (range + 60)
end

-- Turn to face where you're throwing or shooting (not while riding)
local function face(aim: Vector3)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or character:GetAttribute("Mounted") then
		return
	end
	local flat = Vector3.new(aim.X - root.Position.X, 0, aim.Z - root.Position.Z)
	if flat.Magnitude > 1 then
		root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
	end
end

local function doThrow()
	local tool, weaponName, weapon = equipped()
	local character = player.Character
	if not tool or not weapon or not weapon.Throw or not character then
		return
	end
	if tool:GetAttribute("Thrown") then
		Hud.Flash("Your " .. weapon.DisplayName .. " is coming back...")
		return
	end
	local now = os.clock()
	if now - (lastThrow[weaponName] or 0) < weapon.Throw.Cooldown then
		return
	end
	local aim = throwAim(weapon.Throw.Range)
	if not aim then
		return
	end
	lastThrow[weaponName] = now
	lastUse[weaponName] = now
	face(aim)
	CombatAnimation.Play(character, weaponName, "Throw")
	Remotes.Attack:FireServer(weaponName, aim, true)
end

-- Show the Throw button / Q key only while holding something throwable
local function refreshThrowBinding()
	local _, _, weapon = equipped()
	ContextActionService:UnbindAction(THROW_ACTION)
	if weapon and weapon.Throw then
		ContextActionService:BindAction(THROW_ACTION, function(_, state)
			if state == Enum.UserInputState.Begin then
				doThrow()
			end
			return Enum.ContextActionResult.Sink
		end, true, WeaponController.THROW_KEY, Enum.KeyCode.ButtonB)
		ContextActionService:SetTitle(THROW_ACTION, "Throw")
		ContextActionService:SetPosition(THROW_ACTION, UDim2.new(1, -180, 1, -160))
	end
end

local function ammoOf(tool: Tool, weapon): number
	local predicted = predictedAmmo[tool]
	if predicted then
		return predicted
	end
	local ammo = tool:GetAttribute("Ammo")
	return if typeof(ammo) == "number" then ammo else weapon.MagazineSize
end

local function isReloading(tool: Tool): boolean
	return tool:GetAttribute("Reloading") == true or os.clock() < (reloadingUntil[tool] or 0)
end

local function refreshAmmoLabel()
	local label = ammoLabel
	if not label then
		return
	end
	local tool, _, weapon = equipped()
	if not tool or not weapon or not weapon.MagazineSize then
		label.Visible = false
		return
	end
	label.Visible = true
	label.Text = if isReloading(tool) then "Reloading..." else `{ammoOf(tool, weapon)} / {weapon.MagazineSize}`
end

-- Plays the reload on your screen now, then tells the server (manual) or
-- lets the server start it by itself (after the last shot)
local function beginReload(tool: Tool, weaponName: string, weapon, delaySeconds: number)
	reloadingUntil[tool] = os.clock() + delaySeconds + (weapon.ReloadSeconds or 2)
	task.delay(delaySeconds, function()
		local character = player.Character
		if character and tool.Parent == character then
			CombatAnimation.Play(character, weaponName, "Reload")
		end
	end)
	task.delay(delaySeconds + (weapon.ReloadSeconds or 2), function()
		predictedAmmo[tool] = nil
		refreshAmmoLabel()
	end)
	refreshAmmoLabel()
end

local function manualReload()
	local tool, weaponName, weapon = equipped()
	if not tool or not weapon or not weapon.MagazineSize or isReloading(tool) then
		return
	end
	if ammoOf(tool, weapon) >= weapon.MagazineSize then
		return
	end
	beginReload(tool, weaponName :: string, weapon, 0)
	Remotes.WeaponAction:FireServer("Reload")
end

local function hookTool(tool: Tool)
	if hooked[tool] then
		return
	end
	local weaponName = tool:GetAttribute("Weapon")
	local weapon = weaponName and Config.Weapons[weaponName]
	if not weapon then
		return
	end
	hooked[tool] = true

	tool.Activated:Connect(function()
		local character = player.Character
		if not character then
			return
		end
		if tool:GetAttribute("Thrown") then
			Hud.Flash("Your " .. weapon.DisplayName .. " is coming back...")
			return
		end
		local now = os.clock()
		if now - (lastUse[weaponName] or 0) < weapon.Cooldown then
			return
		end
		if weapon.MagazineSize and not player:GetAttribute("AdminInfiniteAmmo") then
			if isReloading(tool) then
				Hud.Flash("Reloading...")
				return
			end
			local left = ammoOf(tool, weapon) - 1
			if left < 0 then
				return
			end
			predictedAmmo[tool] = left
			if left == 0 then
				beginReload(tool, weaponName, weapon, RELOAD_START_DELAY)
			end
			refreshAmmoLabel()
		end
		lastUse[weaponName] = now

		-- aiming on a phone shoots at the middle of the screen
		local aim = if AimController.IsAiming() and isTouch()
			then throwAim(weapon.Range) or mouse.Hit.Position
			else mouse.Hit.Position
		local style = WeaponLooks.AttackStyle(weaponName, weapon.Kind)
		if weapon.Kind == "Ranged" then
			face(aim)
		else
			Hud.Flash("Swing!")
		end
		CombatAnimation.Play(character, weaponName, style)
		Remotes.Attack:FireServer(weaponName, aim, false)
	end)

	tool.Equipped:Connect(refreshThrowBinding)
	tool.Unequipped:Connect(refreshThrowBinding)
	tool.Equipped:Connect(refreshAmmoLabel)
	tool.Unequipped:Connect(refreshAmmoLabel)
	tool:GetAttributeChangedSignal("Ammo"):Connect(function()
		-- the server caught up: trust its count again
		if not isReloading(tool) then
			predictedAmmo[tool] = nil
		end
		refreshAmmoLabel()
	end)
	tool:GetAttributeChangedSignal("Reloading"):Connect(refreshAmmoLabel)
	tool.Destroying:Connect(function()
		hooked[tool] = nil
		predictedAmmo[tool] = nil
		reloadingUntil[tool] = nil
	end)
end

local function watchCharacter(character: Model)
	refreshThrowBinding()
	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			hookTool(child)
		end
	end
	-- Equipping a tool moves it into the character
	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			hookTool(child)
			task.defer(refreshThrowBinding)
		end
	end)
	character.ChildRemoved:Connect(function(child)
		if child:IsA("Tool") then
			task.defer(refreshThrowBinding)
		end
	end)
end

-- A small "5 / 6" under the middle of the screen while you hold a gun
local function buildAmmoLabel()
	local gui = Instance.new("ScreenGui")
	gui.Name = "AmmoCounter"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	local label = Instance.new("TextLabel")
	label.Name = "Ammo"
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0.5, 26)
	label.Size = UDim2.fromOffset(120, 20)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 15
	label.TextColor3 = Color3.fromRGB(255, 245, 225)
	label.TextStrokeTransparency = 0.4
	label.Visible = false
	label.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	ammoLabel = label
end

function WeaponController.Start()
	CombatAnimation.Start()
	AimController.Start()
	buildAmmoLabel()
	-- R reloads early; it also reloads by itself when empty
	ContextActionService:BindAction(RELOAD_ACTION, function(_, state)
		if state == Enum.UserInputState.Begin then
			local _, _, weapon = equipped()
			if weapon and weapon.MagazineSize then
				manualReload()
				return Enum.ContextActionResult.Sink
			end
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.R)
	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end

return WeaponController
