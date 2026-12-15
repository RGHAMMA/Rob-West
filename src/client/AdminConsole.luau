--[[
	AdminConsole: the developer cheat console (client side).

	Press ` (the key left of 1) or click the "Admin" button at the top left.
	Use the buttons, or type a command in the bar at the bottom and press Enter
	(type "help" for the full list). Up/Down in the bar goes through past commands.

	Only shows up for players the server marked as admins (everyone in Studio).
	Every command except fly, noclip and click-teleport runs on the server,
	which checks again that you're allowed.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ui = require(script.Parent.Ui)
local MapScreen = require(script.Parent.MapScreen)
local InventoryMenu = require(script.Parent.InventoryMenu)
local CameraLock = require(script.Parent.CameraLock)

local player = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local AdminConsole = {}

local TOGGLE_KEY = Enum.KeyCode.Backquote
local LOG_LIMIT = 60

local remote: RemoteFunction
local gui: ScreenGui
local panel: Frame
local logFrame: ScrollingFrame
local input: TextBox
local pages: { [string]: ScrollingFrame } = {}
local tabButtons: { [string]: TextButton } = {}
local toggleButtons: { [string]: TextButton } = {}
local history: { string } = {}
local historyIndex = 0
local logCount = 0

-- movement cheats (client side)
local flying = false
local flySpeed = 80
local flyConnection: RBXScriptConnection? = nil
local flyParts: { Instance } = {}
local noclip = false
local noclipConnection: RBXScriptConnection? = nil
local noclipSaved: { [BasePart]: boolean } = {}
local clickTp = false

---------------------------------------------------------------------------
-- Log
---------------------------------------------------------------------------

local function log(text: string, kind: string?)
	logCount += 1
	local color = if kind == "error"
		then Color3.fromRGB(255, 140, 120)
		elseif kind == "you" then Ui.Colors.Muted
		else Color3.fromRGB(200, 240, 190)
	Ui.new("TextLabel", {
		Name = string.format("%05d", logCount),
		LayoutOrder = logCount,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Font = Enum.Font.Code,
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = color,
		Text = text,
		Parent = logFrame,
	})
	local lines = {}
	for _, child in logFrame:GetChildren() do
		if child:IsA("TextLabel") then
			table.insert(lines, child)
		end
	end
	table.sort(lines, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	for i = 1, #lines - LOG_LIMIT do
		lines[i]:Destroy()
	end
	task.defer(function()
		logFrame.CanvasPosition = Vector2.new(0, math.huge)
	end)
end

---------------------------------------------------------------------------
-- Movement cheats
---------------------------------------------------------------------------

local function character(): (Model?, Humanoid?, BasePart?)
	local c = player.Character
	local humanoid = c and c:FindFirstChildOfClass("Humanoid")
	local root = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
	if c and humanoid and humanoid.Health > 0 and root then
		return c, humanoid, root
	end
	return nil, nil, nil
end

local function setToggleLook(name: string, on: boolean)
	local button = toggleButtons[name]
	if button then
		button.BackgroundColor3 = if on then Ui.Colors.Good else Ui.Colors.Button
	end
end

local controls = nil
local function moveVector(): Vector3
	if not controls then
		local ok, module = pcall(function()
			return require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule") :: ModuleScript):GetControls()
		end)
		controls = if ok then module else false
	end
	if controls then
		local ok, vector = pcall(function()
			return controls:GetMoveVector()
		end)
		if ok and typeof(vector) == "Vector3" and vector.Magnitude > 0.05 then
			return vector
		end
	end
	-- fallback: read WASD / the arrow keys straight from the keyboard
	if UserInputService:GetFocusedTextBox() then
		return Vector3.zero
	end
	local function down(a: Enum.KeyCode, b: Enum.KeyCode): number
		return if UserInputService:IsKeyDown(a) or UserInputService:IsKeyDown(b) then 1 else 0
	end
	return Vector3.new(
		down(Enum.KeyCode.D, Enum.KeyCode.Right) - down(Enum.KeyCode.A, Enum.KeyCode.Left),
		0,
		down(Enum.KeyCode.S, Enum.KeyCode.Down) - down(Enum.KeyCode.W, Enum.KeyCode.Up)
	)
end

local function stopFlying()
	flying = false
	if flyConnection then
		flyConnection:Disconnect()
		flyConnection = nil
	end
	for _, thing in flyParts do
		thing:Destroy()
	end
	table.clear(flyParts)
	local _, humanoid = character()
	if humanoid then
		humanoid.PlatformStand = false
		humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
	end
	setToggleLook("fly", false)
end

local function startFlying(): (boolean, string)
	local _, humanoid, root = character()
	if not humanoid or not root then
		return false, "You need to be alive to fly."
	end
	local attachment = Ui.new("Attachment", { Name = "AdminFly", Parent = root })
	local velocity = Ui.new("LinearVelocity", {
		Name = "AdminFlyVelocity",
		Attachment0 = attachment,
		MaxForce = 1e7, -- plenty (an endless force can upset the physics)
		RelativeTo = Enum.ActuatorRelativeTo.World,
		VectorVelocity = Vector3.zero,
		Parent = root,
	})
	local orient = Ui.new("AlignOrientation", {
		Name = "AdminFlyOrientation",
		Mode = Enum.OrientationAlignmentMode.OneAttachment,
		Attachment0 = attachment,
		MaxTorque = 1e7,
		Responsiveness = 60,
		CFrame = root.CFrame.Rotation,
		Parent = root,
	})
	flyParts = { attachment, velocity, orient }
	humanoid.PlatformStand = true
	flying = true
	setToggleLook("fly", true)

	flyConnection = RunService.RenderStepped:Connect(function()
		if not root.Parent or humanoid.Health <= 0 then
			stopFlying()
			return
		end
		local camera = Workspace.CurrentCamera
		local move = moveVector()
		local look = camera.CFrame.LookVector
		local direction = camera.CFrame.RightVector * move.X + look * -move.Z
		if not UserInputService:GetFocusedTextBox() then
			if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
				direction += Vector3.yAxis
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then
				direction -= Vector3.yAxis
			end
		end
		velocity.VectorVelocity = if direction.Magnitude > 0.05 then direction.Unit * flySpeed else Vector3.zero
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude > 0.05 then
			orient.CFrame = CFrame.lookAt(Vector3.zero, flat)
		end
	end)
	return true, `Flying at speed {flySpeed}. WASD to move, Space up, Shift down.`
end

local function setNoclip(on: boolean)
	noclip = on
	setToggleLook("noclip", on)
	if noclipConnection then
		noclipConnection:Disconnect()
		noclipConnection = nil
	end
	if on then
		noclipConnection = RunService.Stepped:Connect(function()
			local c = player.Character
			if not c then
				return
			end
			for _, part in c:GetDescendants() do
				if part:IsA("BasePart") and part.CanCollide then
					if noclipSaved[part] == nil then
						noclipSaved[part] = true
					end
					part.CanCollide = false
				end
			end
		end)
	else
		for part in noclipSaved do
			if part.Parent then
				part.CanCollide = true
			end
		end
		table.clear(noclipSaved)
	end
end

local function setClickTp(on: boolean)
	clickTp = on
	setToggleLook("clicktp", on)
end

---------------------------------------------------------------------------
-- Running commands
---------------------------------------------------------------------------

-- Commands handled right here (movement). Returns nil if it's a server command.
local function runLocal(name: string, args: { string }): (boolean?, string?)
	if name == "fly" then
		local speed = tonumber(args[1])
		if speed then
			flySpeed = math.clamp(speed, 10, 600)
			if flying then
				return true, `Fly speed {flySpeed}.`
			end
		end
		if flying then
			stopFlying()
			return true, "Stopped flying."
		end
		local ok, message = startFlying()
		if ok then
			-- Close the console so the keys fly you instead of typing into the
			-- command bar (it used to stay open and swallow WASD, Space and
			-- Shift, so you hovered in the flying pose and couldn't move).
			panel.Visible = false
			input:ReleaseFocus()
			message ..= " (Console closed so your keys fly you: press ` to open it again.)"
		end
		return ok, message
	elseif name == "noclip" then
		setNoclip(not noclip)
		return true, if noclip then "Noclip on: you walk through walls (and the ground, if you fly down)." else "Noclip off."
	elseif name == "clicktp" then
		setClickTp(not clickTp)
		return true, if clickTp then "Click-teleport on: hold Ctrl and click where you want to go." else "Click-teleport off."
	elseif name == "mouselock" then
		CameraLock.SetEnabled(not CameraLock.IsEnabled())
		setToggleLook("mouselock", CameraLock.IsEnabled())
		return true, if CameraLock.IsEnabled()
			then "Mouse lock on: the camera follows the mouse (Alt frees the cursor)."
			else "Mouse lock off: hold right-click to turn the camera, like before."
	elseif name == "cursorhide" then
		CameraLock.SetCursorAutoHide(not CameraLock.IsCursorAutoHide())
		setToggleLook("cursorhide", CameraLock.IsCursorAutoHide())
		return true, if CameraLock.IsCursorAutoHide()
			then "Cursor auto-hide on: the cursor hides when you aren't using it."
			else "Cursor auto-hide off: the cursor always shows."
	elseif name == "map" then
		MapScreen.SetOpen(true)
		return true, "Map open: click anywhere on it to teleport there."
	elseif name == "inv" or name == "inventory" then
		InventoryMenu.SetOpen(true)
		return true, "Inventory open."
	elseif name == "cls" then
		for _, child in logFrame:GetChildren() do
			if child:IsA("TextLabel") then
				child:Destroy()
			end
		end
		return true, "Log cleared."
	end
	return nil, nil
end

local function runCommand(text: string, echo: boolean?)
	text = string.gsub(text, "^%s+", "")
	text = string.gsub(text, "%s+$", "")
	text = string.gsub(text, "`", "")
	if text == "" then
		return
	end
	if echo ~= false then
		log("> " .. text, "you")
	end
	local args = string.split(text, " ")
	local name = string.lower(table.remove(args, 1) or "")
	local ok, message = runLocal(name, args)
	if ok == nil then
		local success, a, b = pcall(function()
			return remote:InvokeServer(text)
		end)
		if success then
			ok, message = a, b
		else
			ok, message = false, "Couldn't reach the server."
		end
	end
	log(tostring(message or ""), if ok then nil else "error")
end

---------------------------------------------------------------------------
-- Interface
---------------------------------------------------------------------------

local function showPage(name: string)
	for pageName, page in pages do
		page.Visible = pageName == name
		tabButtons[pageName].BackgroundColor3 = if pageName == name then Ui.Colors.Button else Ui.Colors.PanelLight
	end
end

local function makePage(name: string, order: number): ScrollingFrame
	local page = Ui.new("ScrollingFrame", {
		Name = name,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, 86),
		Size = UDim2.new(1, -20, 0, 250),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Visible = false,
		Parent = panel,
	}, {
		Ui.new("UIGridLayout", {
			CellSize = UDim2.fromOffset(136, 34),
			CellPadding = UDim2.fromOffset(6, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	pages[name] = page
	tabButtons[name] = Ui.Button({
		Name = name .. "Tab",
		Text = name,
		Size = UDim2.fromOffset(104, 30),
		Position = UDim2.fromOffset(10 + (order - 1) * 111, 48),
		BackgroundColor3 = Ui.Colors.PanelLight,
		MaxTextSize = 18,
		Parent = panel,
	})
	tabButtons[name].Activated:Connect(function()
		showPage(name)
	end)
	return page
end

local buttonOrder = 0
local function addButton(page: ScrollingFrame, label: string, command: string, toggleName: string?): TextButton
	buttonOrder += 1
	local button = Ui.Button({
		Name = label,
		Text = label,
		LayoutOrder = buttonOrder,
		MaxTextSize = 16,
		Parent = page,
	})
	button.Activated:Connect(function()
		runCommand(command)
	end)
	if toggleName then
		toggleButtons[toggleName] = button
	end
	return button
end

local function prettyPlace(name: string): string
	return (string.gsub(name, "(%l)(%u)", "%1 %2"))
end

local playerButtons: { TextButton } = {}
local function refreshPlayers(page: ScrollingFrame)
	for _, button in playerButtons do
		button:Destroy()
	end
	table.clear(playerButtons)
	for _, other in Players:GetPlayers() do
		if other ~= player then
			table.insert(playerButtons, addButton(page, "To " .. other.DisplayName, "tp " .. other.Name))
			table.insert(playerButtons, addButton(page, "Bring " .. other.DisplayName, "bring " .. other.Name))
		end
	end
end

local function setOpen(open: boolean)
	panel.Visible = open
	if open then
		task.defer(function()
			input:CaptureFocus()
		end)
	else
		input:ReleaseFocus()
	end
end

local function build()
	gui = Ui.ScreenGui("AdminConsole", 50)

	local openButton = Ui.Button({
		Name = "AdminButton",
		Text = "Admin (`)",
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.fromOffset(16, 8),
		Size = UDim2.fromOffset(110, 32),
		BackgroundColor3 = Color3.fromRGB(120, 60, 140),
		MaxTextSize = 16,
		Parent = gui,
	})

	panel = Ui.new("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0),
		Size = UDim2.fromOffset(456, 600),
		BackgroundColor3 = Ui.Colors.Panel,
		BackgroundTransparency = 0.05,
		Visible = false,
		Active = true,
		Parent = gui,
	}, { Ui.Corner(12) })

	Ui.Label({
		Text = "Admin console",
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -70, 0, 32),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 24,
		Parent = panel,
	})
	local close = Ui.Button({
		Text = "X",
		Position = UDim2.new(1, -46, 0, 8),
		Size = UDim2.fromOffset(36, 32),
		BackgroundColor3 = Ui.Colors.Bad,
		MaxTextSize = 18,
		Parent = panel,
	})

	local spawnPage = makePage("Spawn", 1)
	local travelPage = makePage("Travel", 2)
	local mePage = makePage("Me", 3)
	local worldPage = makePage("World", 4)

	-- Spawn
	addButton(spawnPage, "+100 of each", "give all 100")
	addButton(spawnPage, "+5 Dynamite", "give dynamite 5")
	addButton(spawnPage, "+3 Nitro", "give nitro 3")
	addButton(spawnPage, "+50 Meat & Hide", "give game 50")
	addButton(spawnPage, "+20 Metal", "give metal 20")
	addButton(spawnPage, "Open inventory", "inv")
	addButton(spawnPage, "All weapons", "weapon all")
	addButton(spawnPage, "Tomahawk (throw)", "weapon tomahawk")
	addButton(spawnPage, "Spear (throw)", "weapon spear")
	addButton(spawnPage, "Axe", "weapon axe")
	addButton(spawnPage, "Shotgun", "weapon shotgun")
	addButton(spawnPage, "Double-barrel", "weapon doublebarrel")
	addButton(spawnPage, "Rifle", "weapon rifle")
	addButton(spawnPage, "Bow (arrows)", "weapon bow")
	addButton(spawnPage, "Six-shooter", "weapon sixshooter")
	addButton(spawnPage, "Target dummy", "dummy 1")
	addButton(spawnPage, "3 Target dummies", "dummy 3")
	addButton(spawnPage, "Range dummies", "rangedummies")
	addButton(spawnPage, "Horse: Common", "horse common")
	addButton(spawnPage, "Horse: Mustang", "horse mustang")
	addButton(spawnPage, "Horse: Quarter Horse", "horse quarterhorse")
	addButton(spawnPage, "Horse: Appaloosa", "horse appaloosa")
	addButton(spawnPage, "Hurt my horse 200", "hurthorse 200")
	addButton(spawnPage, "All saddles + colours", "saddle all")
	addButton(spawnPage, "Saddle: Flat (Common)", "saddle flat")
	addButton(spawnPage, "Saddle: Trail (Common)", "saddle trail")
	addButton(spawnPage, "Saddle: Wade (Uncommon)", "saddle wade")
	addButton(spawnPage, "Saddle: Roper (Rare)", "saddle roper")
	addButton(spawnPage, "Saddle: Vaquero (Rare)", "saddle vaquero")
	addButton(spawnPage, "Saddle: Barrel Racer (Epic)", "saddle barrelracer")
	addButton(spawnPage, "Saddle: Parade (Legendary)", "saddle parade")
	addButton(spawnPage, "Saddle colours: Black + Turquoise", "saddlecolor black turquoise")
	addButton(spawnPage, "Saddle colours: Bone + Crimson", "saddlecolor bone crimson")
	addButton(spawnPage, "My saddles", "saddles")
	addButton(spawnPage, "Wild horse", "wildhorse")
	addButton(spawnPage, "Wild Mustang", "wildhorse mustang")
	addButton(spawnPage, "Wild Quarter Horse", "wildhorse quarterhorse")
	addButton(spawnPage, "Wild Appaloosa", "wildhorse appaloosa")
	addButton(spawnPage, "3 Braves bots", "bot braves 3")
	addButton(spawnPage, "3 Settler bots", "bot settlers 3")
	addButton(spawnPage, "3 Outlaw bots", "bot outlaws 3")
	addButton(spawnPage, "Outlaw outfits", "outfits outlaws")
	addButton(spawnPage, "Braves outfits", "outfits braves")
	addButton(spawnPage, "Settler outfits", "outfits settlers")
	addButton(spawnPage, "3 Bandits", "bandit 3")
	addButton(spawnPage, "3 Ghost outlaws", "ghost 3")
	addButton(spawnPage, "Wanted (lawmen in 30s)", "lawmen")
	addButton(spawnPage, "Wanted (lawmen now)", "lawmennow")
	addButton(spawnPage, "Clear wanted", "clearwanted")
	addButton(spawnPage, "3 Deer", "animal deer 3")
	addButton(spawnPage, "3 Buffalo", "animal buffalo 3")
	addButton(spawnPage, "Buffalo charges me", "charge")
	addButton(spawnPage, "Rich gold rock", "goldrock")
	addButton(spawnPage, "Powder kegs", "kegs")
	addButton(spawnPage, "Pickaxe", "pickaxe")
	addButton(spawnPage, "Toll booth (tier 1)", "tollbooth 1")
	addButton(spawnPage, "Toll house (tier 2)", "tollbooth 2")
	addButton(spawnPage, "Snare trap (tier 1)", "trap 1")
	addButton(spawnPage, "Lean-to trap (tier 2)", "trap 2")
	addButton(spawnPage, "Mining pit (tier 1)", "mine 1")
	addButton(spawnPage, "Mine shaft (tier 2)", "mine 2")
	addButton(spawnPage, "Base to tier 2", "basetier 2")
	addButton(spawnPage, "Base to tier 4", "basetier 4")
	addButton(spawnPage, "Base to tier 6", "basetier 6")
	addButton(spawnPage, "Base to tier 8", "basetier 8")
	addButton(spawnPage, "Base status", "base")
	addButton(spawnPage, "Fill stash", "stash")
	addButton(spawnPage, "Supplies run dry", "supplies 0")
	addButton(spawnPage, "Supplies full", "supplies 7")
	addButton(spawnPage, "Bust my base", "basebust")
	addButton(spawnPage, "Loot my base", "baseloot")
	addButton(spawnPage, "Base offline rules on", "baseoffline on")
	addButton(spawnPage, "Base offline rules off", "baseoffline off")
	addButton(spawnPage, "+5 Dynamite", "give dynamite 5")
	addButton(spawnPage, "Dirt processor", "processor")
	addButton(spawnPage, "+10 Pay dirt", "give paydirt 10")
	addButton(spawnPage, "Give up properties", "prop release")
	addButton(spawnPage, "Take pickaxe", "pickaxe off")
	addButton(spawnPage, "3 Gold pieces", "goldpiece 3")
	addButton(spawnPage, "+20 Lumber", "give lumber 20")
	addButton(spawnPage, "Axe (chop trees)", "weapon axe")
	addButton(spawnPage, "Tree to chop", "tree")
	addButton(spawnPage, "Grey pine", "tree greypine")
	addButton(spawnPage, "Red pine", "tree redpine")
	addButton(spawnPage, "Prairie oak", "tree oak")
	addButton(spawnPage, "Spruce", "tree spruce")
	addButton(spawnPage, "Fallen tree", "fallentree")
	addButton(spawnPage, "Store models list", "asset list")
	addButton(spawnPage, "Desert cactus", "asset desertcactus")
	addButton(spawnPage, "Desert rock", "asset desertrock")
	addButton(spawnPage, "Big desert rock", "asset desertrock 1 2")
	addButton(spawnPage, "Wheat", "asset wheat 3")
	addButton(spawnPage, "Tumbleweed", "asset tumbleweed")
	addButton(spawnPage, "Small teepee", "asset smallteepee")
	addButton(spawnPage, "Medium teepee", "asset teepee")
	addButton(spawnPage, "Open teepee", "asset openteepee")
	addButton(spawnPage, "Large teepee", "asset largeteepee")
	addButton(spawnPage, "Test land claim", "testclaim")
	addButton(spawnPage, "Claim tier 1", "claimtier 1")
	addButton(spawnPage, "Claim tier 2", "claimtier 2")
	addButton(spawnPage, "Claim tier 3", "claimtier 3")
	addButton(spawnPage, "Claim tier 4", "claimtier 4")
	addButton(spawnPage, "Loot bag", "lootbag 20")
	addButton(spawnPage, "Ghost Lantern", "cosmetic ghostlantern")
	addButton(spawnPage, "Remove spawned", "clear")

	-- Travel
	addButton(travelPage, "Ctrl+click TP", "clicktp", "clicktp")
	addButton(travelPage, "Map (click TP)", "map")
	local placeList = player:GetAttribute("AdminPlaces")
	if typeof(placeList) == "string" then
		for _, place in string.split(placeList, ",") do
			addButton(travelPage, prettyPlace(place), "tp " .. place)
		end
	end
	refreshPlayers(travelPage)
	Players.PlayerAdded:Connect(function()
		refreshPlayers(travelPage)
	end)
	Players.PlayerRemoving:Connect(function()
		task.defer(refreshPlayers, travelPage)
	end)

	-- Me
	addButton(mePage, "Fly", "fly", "fly")
	addButton(mePage, "Mouse lock", "mouselock", "mouselock")
	setToggleLook("mouselock", CameraLock.IsEnabled())
	addButton(mePage, "Hide cursor", "cursorhide", "cursorhide")
	setToggleLook("cursorhide", CameraLock.IsCursorAutoHide())
	addButton(mePage, "Noclip", "noclip", "noclip")
	addButton(mePage, "God mode", "god", "god")
	setToggleLook("god", player:GetAttribute("AdminGod") == true)
	player:GetAttributeChangedSignal("AdminGod"):Connect(function()
		setToggleLook("god", player:GetAttribute("AdminGod") == true)
	end)
	addButton(mePage, "Infinite ammo", "ammo", "ammo")
	addButton(mePage, "Movement check", "movement")
	addButton(mePage, "Unroot", "unroot")
	setToggleLook("ammo", player:GetAttribute("AdminInfiniteAmmo") == true)
	player:GetAttributeChangedSignal("AdminInfiniteAmmo"):Connect(function()
		setToggleLook("ammo", player:GetAttribute("AdminInfiniteAmmo") == true)
	end)
	addButton(mePage, "Heal", "heal")
	addButton(mePage, "Speed x2", "speed 2")
	addButton(mePage, "Speed x4", "speed 4")
	addButton(mePage, "Normal speed", "speed 1")
	addButton(mePage, "Fly fast (200)", "fly 200")
	addButton(mePage, "Join Braves", "faction braves")
	addButton(mePage, "Join Settlers", "faction settlers")
	addButton(mePage, "Join Outlaws", "faction outlaws")

	-- World
	addButton(worldPage, "Train now", "train")
	addButton(worldPage, "Train ladder", "trainladder")
	for _, route in Config.Wagons.Routes do
		addButton(worldPage, `Wagon ({string.lower(route.Name)} trail)`, "wagon " .. string.lower(route.Name))
	end
	addButton(worldPage, "Break nearest wagon", "wagonbreak")
	addButton(worldPage, "Trade with nearest wagon", "wagontrade")
	addButton(worldPage, "Refill nearest wagon", "wagonfill")
	addButton(worldPage, "Nearest wagon info", "wagoninfo")
	addButton(worldPage, "Forget my wagon trades", "wagonforget")
	addButton(worldPage, "Refill camps", "refill")
	addButton(worldPage, "Refill river gold", "refillgold")
	addButton(worldPage, "Refill gold rocks", "refillrocks")
	addButton(worldPage, "Regrow trees", "regrowtrees")
	addButton(worldPage, "Refill fallen trees", "refilllogs")
	addButton(worldPage, "Fast lumber (3s)", "fastlumber")
	addButton(worldPage, "Check railway", "railcheck")
	addButton(worldPage, "Rebuild town", "town")
	addButton(worldPage, "Refresh scenery", "rescenery")
	addButton(worldPage, "Rebuild horizon", "horizon")
	addButton(worldPage, "Horizon off", "horizon off")
	addButton(worldPage, "Show trader spots", "traderspots")
	addButton(worldPage, "My properties", "prop list")
	addButton(worldPage, "Fast-forward 1 hour", "prop ff 1")
	addButton(worldPage, "Fast-forward 5 hours", "prop ff 5")
	addButton(worldPage, "Fast-forward 1 day", "prop ff 24")
	addButton(worldPage, "Fill storage", "prop fill")
	addButton(worldPage, "Fill supplies", "prop stock")
	addButton(worldPage, "Empty supplies", "prop empty")
	addButton(worldPage, "Needs repair", "prop break")
	addButton(worldPage, "Spring traps", "prop spring")
	addButton(worldPage, "Fix all (free)", "prop fix")
	addButton(worldPage, "Wreck (dynamite)", "prop wreck")
	addButton(worldPage, "Upgrade all (free)", "prop upgrade")
	addButton(worldPage, "Gold Rush", "event goldrush")
	addButton(worldPage, "Stampede", "event stampede")
	addButton(worldPage, "Dust Storm", "event duststorm")
	addButton(worldPage, "Daytime", "time 13")
	addButton(worldPage, "Night", "time 22")
	addButton(worldPage, "Animal count", "animals")
	addButton(worldPage, "Which map?", "mapinfo")
	addButton(worldPage, "Command list", "help")

	-- Output log
	logFrame = Ui.new("ScrollingFrame", {
		Name = "Log",
		BackgroundColor3 = Color3.fromRGB(25, 18, 12),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, 344),
		Size = UDim2.new(1, -20, 0, 200),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Parent = panel,
	}, {
		Ui.Corner(8),
		Ui.Padding(6),
		Ui.new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }),
	})

	-- Command bar
	input = Ui.new("TextBox", {
		Name = "CommandBar",
		Position = UDim2.new(0, 10, 1, -48),
		Size = UDim2.new(1, -20, 0, 38),
		BackgroundColor3 = Color3.fromRGB(245, 235, 215),
		TextColor3 = Color3.fromRGB(30, 20, 10),
		PlaceholderText = "Type a command (help) and press Enter",
		PlaceholderColor3 = Color3.fromRGB(130, 110, 90),
		Font = Enum.Font.Code,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		Text = "",
		Parent = panel,
	}, { Ui.Corner(8), Ui.Padding(8) })

	input.FocusLost:Connect(function(enterPressed)
		if not enterPressed then
			return
		end
		local text = input.Text
		input.Text = ""
		if string.gsub(text, "%s", "") ~= "" then
			table.insert(history, text)
			historyIndex = #history + 1
			runCommand(text)
		end
		if panel.Visible then
			task.defer(function()
				input:CaptureFocus()
			end)
		end
	end)
	-- The toggle key types a ` into the box: strip it
	input:GetPropertyChangedSignal("Text"):Connect(function()
		if string.find(input.Text, "`", 1, true) then
			input.Text = string.gsub(input.Text, "`", "")
		end
	end)

	openButton.Activated:Connect(function()
		setOpen(not panel.Visible)
	end)
	close.Activated:Connect(function()
		setOpen(false)
	end)

	showPage("Spawn")
	log("Admin console ready. Click a button or type 'help'.")
end

---------------------------------------------------------------------------

local function enable()
	remote = Remotes:WaitForChild("AdminCommand") :: RemoteFunction
	if not player:GetAttribute("AdminPlaces") then
		task.wait(1) -- the list of places arrives with the admin flag
	end
	build()

	UserInputService.InputBegan:Connect(function(inputObject, processed)
		if inputObject.KeyCode == TOGGLE_KEY then
			-- (works even while typing in the command bar)
			if processed and UserInputService:GetFocusedTextBox() ~= input then
				return
			end
			setOpen(not panel.Visible)
			return
		end
		if panel.Visible and UserInputService:GetFocusedTextBox() == input then
			if inputObject.KeyCode == Enum.KeyCode.Up and #history > 0 then
				historyIndex = math.max(1, historyIndex - 1)
				input.Text = history[historyIndex]
				input.CursorPosition = #input.Text + 1
			elseif inputObject.KeyCode == Enum.KeyCode.Down and #history > 0 then
				historyIndex = math.min(#history + 1, historyIndex + 1)
				input.Text = history[historyIndex] or ""
				input.CursorPosition = #input.Text + 1
			end
			return
		end
		if processed then
			return
		end
		-- Ctrl+click teleport
		if clickTp and inputObject.UserInputType == Enum.UserInputType.MouseButton1
			and (UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl))
		then
			local camera = Workspace.CurrentCamera
			local mouse = UserInputService:GetMouseLocation()
			local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { player.Character :: any }
			local hit = Workspace:Raycast(ray.Origin, ray.Direction * 3000, params)
			if hit then
				local p = hit.Position
				runCommand(string.format("tppos %.1f %.1f %.1f", p.X, p.Y, p.Z), false)
			end
		end
	end)

	-- A new character starts with movement cheats off
	player.CharacterAdded:Connect(function()
		if flying then
			stopFlying()
		end
		table.clear(noclipSaved)
	end)
end

function AdminConsole.Start()
	if player:GetAttribute("IsAdmin") then
		enable()
		return
	end
	local connection
	connection = player:GetAttributeChangedSignal("IsAdmin"):Connect(function()
		if player:GetAttribute("IsAdmin") then
			connection:Disconnect()
			enable()
		end
	end)
end

return AdminConsole
