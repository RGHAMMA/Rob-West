--[[
	PromptUi: smaller, see-through action prompts ("Hold E to pick up gold" etc.).

	Roblox's own prompt is a big dark box that hides what's behind it. This
	switches every ProximityPrompt to the Custom style on this client and draws a
	compact pill instead: the key on the left, the action and the object's name
	on the right, and a thin bar that fills while you hold.

	Keyboard and gamepad keys still work exactly as before. On phones the whole
	pill is the button (about 44 pixels tall, a comfortable tap size): touch and
	hold it like the old prompt.

	Several prompts on the same spot (a property sign's Collect, Stock up and
	Upgrade, a wagon's Raid and Trade) share one billboard and stack in a
	tidy column instead of drawing on top of each other. They're ordered by
	the prompt's UIOffset.Y, so the server can still say which goes first.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local Ui = require(script.Parent.Ui)

local player = Players.LocalPlayer

local PromptUi = {}

local HEIGHT = 44
local BACKGROUND_TRANSPARENCY = 0.45

local MAX_ROWS = 6 -- room for this many stacked prompts on one spot

type Group = { Gui: BillboardGui, Count: number }

-- one billboard per spot (part or attachment); its prompts stack inside it
local groups: { [Instance]: Group } = {}
local shown: { [ProximityPrompt]: { Adornee: Instance, Pill: GuiObject, Bar: Frame, Connections: { RBXScriptConnection } } } = {}

local function groupFor(adornee: Instance, touch: boolean): Group
	local group = groups[adornee]
	if group then
		if touch then
			group.Gui.Active = true
		end
		return group
	end
	local gui = Ui.new("BillboardGui", {
		Name = "Prompt",
		Adornee = adornee,
		AlwaysOnTop = true,
		Active = touch,
		Size = UDim2.fromOffset(260, HEIGHT * MAX_ROWS),
		StudsOffset = Vector3.new(0, 1.5, 0),
		ResetOnSpawn = false,
		Parent = player:WaitForChild("PlayerGui"),
	}, {
		Ui.new("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	group = { Gui = gui, Count = 0 }
	groups[adornee] = group
	return group
end

local function releaseGroup(adornee: Instance)
	local group = groups[adornee]
	if not group then
		return
	end
	group.Count -= 1
	if group.Count <= 0 then
		groups[adornee] = nil
		group.Gui:Destroy()
	end
end

local function keyText(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType): string
	if inputType == Enum.ProximityPromptInputType.Touch then
		return "Tap"
	elseif inputType == Enum.ProximityPromptInputType.Gamepad then
		return (string.gsub(prompt.GamepadKeyCode.Name, "^Button", ""))
	end
	local ok, text = pcall(function()
		return UserInputService:GetStringForKeyCode(prompt.KeyboardKeyCode)
	end)
	return if ok and text and text ~= "" then string.upper(text) else prompt.KeyboardKeyCode.Name
end

local function hide(prompt: ProximityPrompt)
	local entry = shown[prompt]
	if not entry then
		return
	end
	shown[prompt] = nil
	for _, connection in entry.Connections do
		connection:Disconnect()
	end
	entry.Pill:Destroy()
	releaseGroup(entry.Adornee)
end

local function show(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	hide(prompt)
	local adornee = prompt.Parent
	if not adornee or not (adornee:IsA("BasePart") or adornee:IsA("Attachment")) then
		return
	end
	local touch = inputType == Enum.ProximityPromptInputType.Touch

	local group = groupFor(adornee, touch)
	group.Count += 1
	local pill = Ui.new(if touch then "TextButton" else "Frame", {
		Name = prompt.Name,
		Size = UDim2.fromOffset(0, HEIGHT - 6),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Color3.fromRGB(25, 18, 12),
		BackgroundTransparency = BACKGROUND_TRANSPARENCY,
		LayoutOrder = math.floor(prompt.UIOffset.Y),
		Parent = group.Gui,
	}, {
		Ui.new("UICorner", { CornerRadius = UDim.new(0, 10) }),
		Ui.new("UIPadding", { PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 10) }),
		Ui.new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 7),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	if touch then
		(pill :: TextButton).Text = ""
		(pill :: TextButton).AutoButtonColor = false
	end

	local key = Ui.new("TextLabel", {
		Size = UDim2.fromOffset(0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Color3.fromRGB(250, 236, 210),
		BackgroundTransparency = 0.1,
		Font = Ui.Font,
		Text = keyText(prompt, inputType),
		TextSize = 15,
		TextColor3 = Color3.fromRGB(30, 20, 10),
		LayoutOrder = 1,
		Parent = pill,
	}, {
		Ui.new("UICorner", { CornerRadius = UDim.new(0, 6) }),
		Ui.new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }),
		Ui.new("UISizeConstraint", { MinSize = Vector2.new(28, 28) }),
	})

	local texts = Ui.new("Frame", {
		Size = UDim2.fromOffset(0, HEIGHT - 10),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
		Parent = pill,
	}, {
		Ui.new("UIListLayout", {
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	local action = prompt.ActionText
	if prompt.HoldDuration > 0 and not touch then
		action = "Hold: " .. action
	end
	Ui.new("TextLabel", {
		Size = UDim2.fromOffset(0, 16),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Font = Ui.Font,
		Text = action,
		TextSize = 14,
		TextColor3 = Color3.new(1, 1, 1),
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 1,
		Parent = texts,
	})
	if prompt.ObjectText ~= "" then
		Ui.new("TextLabel", {
			Size = UDim2.fromOffset(0, 13),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = prompt.ObjectText,
			TextSize = 11,
			TextColor3 = Color3.fromRGB(215, 200, 175),
			TextXAlignment = Enum.TextXAlignment.Left,
			LayoutOrder = 2,
			Parent = texts,
		})
	end

	-- hold progress: a thin bar along the bottom of the pill
	local bar = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(0, 0, 0, 3),
		BackgroundColor3 = Color3.fromRGB(255, 205, 90),
		BorderSizePixel = 0,
		Parent = key,
	})

	local connections = {}
	table.insert(connections, prompt:GetPropertyChangedSignal("UIOffset"):Connect(function()
		pill.LayoutOrder = math.floor(prompt.UIOffset.Y)
	end))
	local holdTween: Tween? = nil
	table.insert(connections, prompt.PromptButtonHoldBegan:Connect(function()
		if prompt.HoldDuration > 0 then
			bar.Size = UDim2.new(0, 0, 0, 3)
			holdTween = TweenService:Create(bar, TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear), { Size = UDim2.new(1, 0, 0, 3) })
			holdTween:Play()
		end
	end))
	table.insert(connections, prompt.PromptButtonHoldEnded:Connect(function()
		if holdTween then
			holdTween:Cancel()
			holdTween = nil
		end
		bar.Size = UDim2.new(0, 0, 0, 3)
	end))
	table.insert(connections, prompt.Destroying:Connect(function()
		task.defer(hide, prompt)
	end))
	table.insert(connections, prompt.Triggered:Connect(function()
		pill.BackgroundTransparency = 0.1
		TweenService:Create(pill, TweenInfo.new(0.25), { BackgroundTransparency = BACKGROUND_TRANSPARENCY }):Play()
	end))
	if touch then
		table.insert(connections, pill.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				prompt:InputHoldBegin()
			end
		end))
		table.insert(connections, pill.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				prompt:InputHoldEnd()
			end
		end))
	end

	shown[prompt] = { Adornee = adornee, Pill = pill, Bar = bar, Connections = connections }
end

local function makeCustom(instance: Instance)
	if instance:IsA("ProximityPrompt") then
		instance.Style = Enum.ProximityPromptStyle.Custom
	end
end

function PromptUi.Start()
	for _, descendant in Workspace:GetDescendants() do
		makeCustom(descendant)
	end
	Workspace.DescendantAdded:Connect(makeCustom)
	ProximityPromptService.PromptShown:Connect(function(prompt, inputType)
		makeCustom(prompt)
		show(prompt, inputType)
	end)
	ProximityPromptService.PromptHidden:Connect(hide)
end

return PromptUi
