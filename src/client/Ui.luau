--[[
	Ui: small helpers for building the on-screen interface in code.
	Everything is sized for a 720-pixel-tall screen and scaled up or down
	with a UIScale, so it fits phones, tablets and PCs.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Ui = {}

Ui.Colors = {
	Panel = Color3.fromRGB(52, 36, 24),
	PanelLight = Color3.fromRGB(84, 60, 40),
	Text = Color3.fromRGB(250, 236, 210),
	Muted = Color3.fromRGB(200, 180, 150),
	Good = Color3.fromRGB(86, 160, 80),
	Bad = Color3.fromRGB(190, 70, 60),
	Button = Color3.fromRGB(196, 140, 70),
	Disabled = Color3.fromRGB(110, 100, 90),
}

Ui.Font = Enum.Font.GothamBold

function Ui.new(className: string, props: { [string]: any }?, children: { Instance }?): any
	local instance = Instance.new(className)
	local parent = nil
	for key, value in props or {} do
		if key == "Parent" then
			parent = value
		else
			(instance :: any)[key] = value
		end
	end
	for _, child in children or {} do
		child.Parent = instance
	end
	instance.Parent = parent
	return instance
end

function Ui.Corner(radius: number?): UICorner
	return Ui.new("UICorner", { CornerRadius = UDim.new(0, radius or 10) })
end

function Ui.Padding(px: number): UIPadding
	return Ui.new("UIPadding", {
		PaddingTop = UDim.new(0, px),
		PaddingBottom = UDim.new(0, px),
		PaddingLeft = UDim.new(0, px),
		PaddingRight = UDim.new(0, px),
	})
end

function Ui.Label(props: { [string]: any }): TextLabel
	local defaults = {
		BackgroundTransparency = 1,
		Font = Ui.Font,
		TextColor3 = Ui.Colors.Text,
		TextScaled = true,
	}
	for key, value in props do
		if key ~= "MaxTextSize" then
			defaults[key] = value
		end
	end
	local label = Ui.new("TextLabel", defaults)
	Ui.new("UITextSizeConstraint", { MaxTextSize = props.MaxTextSize or 28, Parent = label })
	return label
end

function Ui.Button(props: { [string]: any }): TextButton
	local defaults = {
		BackgroundColor3 = Ui.Colors.Button,
		Font = Ui.Font,
		TextColor3 = Color3.new(1, 1, 1),
		TextScaled = true,
		AutoButtonColor = true,
	}
	for key, value in props do
		if key ~= "MaxTextSize" then
			defaults[key] = value
		end
	end
	local button = Ui.new("TextButton", defaults, { Ui.Corner(10), Ui.Padding(6) })
	Ui.new("UITextSizeConstraint", { MaxTextSize = props.MaxTextSize or 24, Parent = button })
	return button
end

-- A ScreenGui that survives respawns and scales with the screen size.
function Ui.ScreenGui(name: string, displayOrder: number?): ScreenGui
	local gui = Ui.new("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = displayOrder or 0,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local scale = Ui.new("UIScale", { Parent = gui })
	local function update()
		local camera = Workspace.CurrentCamera
		if camera then
			local size = camera.ViewportSize
			scale.Scale = math.clamp(math.min(size.Y / 720, size.X / 1000), 0.5, 1.3)
		end
	end
	update()
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	end
	return gui
end

return Ui
