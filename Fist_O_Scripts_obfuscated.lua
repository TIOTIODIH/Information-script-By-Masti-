-- Fist O Scripts UI library
-- Put this in a LocalScript inside StarterPlayer > StarterPlayerScripts

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local THEME = {
	bg = Color3.fromRGB(18, 14, 16),
	header = Color3.fromRGB(150, 22, 28),
	gold = Color3.fromRGB(255, 196, 46),
	rope = Color3.fromRGB(235, 235, 235),
	text = Color3.fromRGB(255, 255, 255),
}

-- Auto-Farm configuration
local FOLLOW_GAP = 5
local VERTICAL_OFFSET = 0
local GOTO_WALKSPEED = 25
local MIMIC_MOVEMENT = true
local SWITCH_COOLDOWN = 0.25

local HITBOX_ENABLED = true
local HITBOX_SIZE = 10
local HITBOX_TRANSPARENCY = 0.7

local autoFarmEnabled = false
local defaultWalkSpeed: number? = nil
local currentTarget: Player? = nil
local lastSwitchTime = 0

local originalRootSizes: { [BasePart]: Vector3 } = {}
local originalRootTransparencies: { [BasePart]: number } = {}

-- Auto-Weave state
local autoWeaveEnabled = false
local autoWeaveThread: thread? = nil

local function getWeaveRemote(): RemoteEvent?
	local modules = ReplicatedStorage:FindFirstChild("Modules")
	local sharedFolder = modules and modules:FindFirstChild("Shared")
	local remoteEvents = sharedFolder and sharedFolder:FindFirstChild("RemoteEvents")
	local bufferFolder = remoteEvents and remoteEvents:FindFirstChild("Buffer")
	local remoteEvent = bufferFolder and bufferFolder:FindFirstChild("RemoteEvent")
	if remoteEvent and remoteEvent:IsA("RemoteEvent") then
		return remoteEvent
	end
	return nil
end

local function setAutoWeave(active: boolean, gui: ScreenGui?)
	autoWeaveEnabled = active
	if not active then
		autoWeaveThread = nil
		return
	end

	if autoWeaveThread then
		return
	end

	autoWeaveThread = task.spawn(function()
		while autoWeaveEnabled and (not gui or gui.Parent ~= nil) do
			local event = getWeaveRemote()
			if event then
				local b = buffer.create(1)
				buffer.writeu8(b, 0, 9)
				event:FireServer(b)
			end
			task.wait(0.01)
		end
		autoWeaveThread = nil
	end)
end

-- Anti-Ragdoll + No Blur state
local antiRagdollEnabled = false
local antiRagdollConn: RBXScriptConnection? = nil
local blurAddedConn: RBXScriptConnection? = nil
local disabledBlurs: { [BlurEffect]: boolean } = {}

local function runAntiRagdollStep()
	if not antiRagdollEnabled then
		return
	end

	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")

	if not humanoid or humanoid.Health <= 0 then
		return
	end

	humanoid.PlatformStand = false
	humanoid.Sit = false

	local state = humanoid:GetState()

	if state == Enum.HumanoidStateType.Ragdoll
		or state == Enum.HumanoidStateType.FallingDown
		or state == Enum.HumanoidStateType.Physics then
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
end

local function disableBlurObject(object: Instance)
	if object:IsA("BlurEffect") and object.Name ~= "FistOBlur" then
		if object.Enabled then
			disabledBlurs[object] = true
			object.Enabled = false
		end
	end
end

local function setAntiRagdoll(active: boolean)
	antiRagdollEnabled = active

	if active then
		if not antiRagdollConn then
			antiRagdollConn = RunService.Heartbeat:Connect(runAntiRagdollStep)
		end

		for _, object in ipairs(game:GetDescendants()) do
			disableBlurObject(object)
		end

		if not blurAddedConn then
			blurAddedConn = game.DescendantAdded:Connect(function(object)
				if antiRagdollEnabled then
					disableBlurObject(object)
				end
			end)
		end
	else
		if antiRagdollConn then
			antiRagdollConn:Disconnect()
			antiRagdollConn = nil
		end

		if blurAddedConn then
			blurAddedConn:Disconnect()
			blurAddedConn = nil
		end

		for blur in pairs(disabledBlurs) do
			if blur and blur.Parent then
				blur.Enabled = true
			end
			disabledBlurs[blur] = nil
		end
	end
end

local function getCharacterParts(player: Player?): (Model?, BasePart?, Humanoid?)
	if not player then
		return nil, nil, nil
	end

	local char = player.Character
	if not char then
		return nil, nil, nil
	end

	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = char:FindFirstChildOfClass("Humanoid")

	return char, root, humanoid
end

local function updateHitboxes(active: boolean)
	local expandedVec = Vector3.new(HITBOX_SIZE, HITBOX_SIZE, HITBOX_SIZE)

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= localPlayer then
			local _, root = getCharacterParts(player)

			if root then
				if active then
					if originalRootSizes[root] == nil then
						originalRootSizes[root] = root.Size
						originalRootTransparencies[root] = root.Transparency
					end

					pcall(function()
						root.Size = expandedVec
						root.Transparency = HITBOX_TRANSPARENCY
						root.CanCollide = false
					end)
				else
					if originalRootSizes[root] then
						pcall(function()
							root.Size = originalRootSizes[root]
							root.Transparency = originalRootTransparencies[root] or 1
						end)

						originalRootSizes[root] = nil
						originalRootTransparencies[root] = nil
					end
				end
			end
		end
	end
end

local function applyWalkSpeed(active: boolean)
	local _, _, humanoid = getCharacterParts(localPlayer)

	if not humanoid then
		return
	end

	if active then
		if defaultWalkSpeed == nil then
			defaultWalkSpeed = humanoid.WalkSpeed
		end

		humanoid.WalkSpeed = GOTO_WALKSPEED
	else
		if defaultWalkSpeed ~= nil then
			humanoid.WalkSpeed = defaultWalkSpeed
			defaultWalkSpeed = nil
		end
	end
end

local function isAlive(player: Player): (boolean, number)
	local _, root, humanoid = getCharacterParts(player)

	if not root or not humanoid then
		return false, math.huge
	end

	if humanoid.Health <= 0 or humanoid:GetState() == Enum.HumanoidStateType.Dead then
		return false, math.huge
	end

	return true, humanoid.Health
end

local function findLowestHealthPlayer(excludePlayer: Player?): Player?
	local bestPlayer: Player? = nil
	local lowestHealth = math.huge

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= localPlayer and player ~= excludePlayer then
			local alive, health = isAlive(player)

			if alive and health < lowestHealth then
				lowestHealth = health
				bestPlayer = player
			end
		end
	end

	if not bestPlayer and excludePlayer then
		local alive = isAlive(excludePlayer)

		if alive then
			bestPlayer = excludePlayer
		end
	end

	return bestPlayer
end

local function ensureTarget()
	if not currentTarget or not currentTarget.Parent then
		currentTarget = findLowestHealthPlayer(currentTarget)
		lastSwitchTime = os.clock()
		return
	end

	local alive = isAlive(currentTarget)

	if not alive and os.clock() - lastSwitchTime >= SWITCH_COOLDOWN then
		currentTarget = findLowestHealthPlayer(currentTarget)
		lastSwitchTime = os.clock()
	end
end

local function setAutoFarm(active: boolean)
	autoFarmEnabled = active
	if active then
		applyWalkSpeed(true)
		if HITBOX_ENABLED then
			updateHitboxes(true)
		end
	else
		currentTarget = nil
		applyWalkSpeed(false)
		updateHitboxes(false)
	end
end

RunService.Heartbeat:Connect(function()
	if not autoFarmEnabled then
		return
	end

	if HITBOX_ENABLED then
		updateHitboxes(true)
	end

	applyWalkSpeed(true)
	ensureTarget()

	local _, myRoot, myHumanoid = getCharacterParts(localPlayer)

	if not myRoot or not myHumanoid or myHumanoid.Health <= 0 then
		return
	end

	if not currentTarget then
		return
	end

	local _, targetRoot, targetHumanoid = getCharacterParts(currentTarget)

	if not targetRoot or not targetHumanoid then
		return
	end

	local goalPos = (
		targetRoot.CFrame * CFrame.new(0, VERTICAL_OFFSET, FOLLOW_GAP)
	).Position

	myHumanoid:MoveTo(goalPos)

	if MIMIC_MOVEMENT then
		if targetHumanoid:GetState() == Enum.HumanoidStateType.Jumping then
			myHumanoid:ChangeState(Enum.HumanoidStateType.Jumping)
		end

		local distToGoal = (goalPos - myRoot.Position).Magnitude

		if distToGoal <= FOLLOW_GAP + 1
			and targetHumanoid.MoveDirection.Magnitude > 0.01 then

			myHumanoid:Move(targetHumanoid.MoveDirection, false)
		end
	end
end)

local function make(class, props, parent)
	local obj = Instance.new(class)
	for key, value in pairs(props) do
		obj[key] = value
	end
	obj.Parent = parent
	return obj
end

local function tween(obj, time, goal, style)
	local t = TweenService:Create(obj, TweenInfo.new(time, style or Enum.EasingStyle.Quad), goal)
	t:Play()
	return t
end

-- square studs: a shadow square with a lighter square on top
local function studs(parent, width, height, base, top, shadow)
	local layer = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = base,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, parent)
	local shade = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = 3,
	}, layer)
	make("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new(0.92, 0.6),
	}, shade)
	for x = 4, width - 12, 16 do
		for y = 4, height - 12, 16 do
			make("Frame", {
				Position = UDim2.fromOffset(x + 2, y + 2),
				Size = UDim2.fromOffset(8, 8),
				BackgroundColor3 = shadow,
				BorderSizePixel = 0,
			}, layer)
			make("Frame", {
				Position = UDim2.fromOffset(x, y),
				Size = UDim2.fromOffset(8, 8),
				BackgroundColor3 = top,
				BorderSizePixel = 0,
				ZIndex = 2,
			}, layer)
		end
	end
end

-- classic bevel: light top/left edge, dark bottom/right edge
local function bevel(obj, sunken)
	local light = Color3.new(1, 1, 1)
	local dark = Color3.new(0, 0, 0)
	local first, second = light, dark
	if sunken then
		first, second = dark, light
	end
	local edges = {
		{ UDim2.new(), UDim2.new(1, 0, 0, 2), first },
		{ UDim2.new(), UDim2.new(0, 2, 1, 0), first },
		{ UDim2.new(0, 0, 1, -2), UDim2.new(1, 0, 0, 2), second },
		{ UDim2.new(1, -2, 0, 0), UDim2.new(0, 2, 1, 0), second },
	}
	for _, edge in ipairs(edges) do
		make("Frame", {
			Position = edge[1],
			Size = edge[2],
			BackgroundColor3 = edge[3],
			BackgroundTransparency = 0.5,
			BorderSizePixel = 0,
			ZIndex = 5,
		}, obj)
	end
end

local Library = {}

-- rbxthumb works with decal IDs as well as image IDs
local FIST_IMAGE = "rbxthumb://type=Asset&id=115979735514544&w=420&h=420"

local function playIntro(gui)
	local oldBlur = Lighting:FindFirstChild("FistOBlur")
	if oldBlur then
		oldBlur:Destroy()
	end
	local blur = make("BlurEffect", { Name = "FistOBlur", Size = 0 }, Lighting)
	tween(blur, 0.3, { Size = 20 })

	local fist = make("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(180, 180),
		BackgroundTransparency = 1,
		Image = FIST_IMAGE,
		ImageTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
	}, gui)

	-- one slow full turn
	local spin = TweenService:Create(fist, TweenInfo.new(4, Enum.EasingStyle.Linear), { Rotation = 360 })
	spin:Play()
	tween(fist, 0.4, { ImageTransparency = 0 })
	task.wait(3.6)
	tween(fist, 0.4, { ImageTransparency = 1 })
	tween(blur, 0.4, { Size = 0 }).Completed:Wait()

	fist:Destroy()
	blur:Destroy()
end

function Library:CreateWindow(title)
	local old = playerGui:FindFirstChild("FistOScripts")
	if old then
		old:Destroy()
	end

	local gui = make("ScreenGui", {
		Name = "FistOScripts",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	playIntro(gui)
	if not gui.Parent then
		return
	end

	local WIDTH, HEADER, BODY = 260, 32, 174

	local window = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.3, 0),
		Size = UDim2.fromOffset(WIDTH, HEADER + BODY),
		BackgroundColor3 = THEME.bg,
		ClipsDescendants = true,
	}, gui)
	make("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 2, Transparency = 0.7 }, window)

	local header = make("Frame", {
		Size = UDim2.new(1, 0, 0, HEADER),
		BackgroundColor3 = THEME.header,
		BorderSizePixel = 0,
		Active = true,
	}, window)
	studs(header, WIDTH, HEADER, Color3.fromRGB(46, 160, 67),
		Color3.fromRGB(70, 190, 90), Color3.fromRGB(30, 115, 46))

	make("TextLabel", {
		Position = UDim2.fromOffset(36, 0),
		Size = UDim2.new(1, -96, 1, 0),
		BackgroundTransparency = 1,
		Text = title,
		TextColor3 = THEME.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.SourceSansBold,
		TextSize = 19,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.7,
	}, header)

	make("ImageLabel", {
		Position = UDim2.fromOffset(5, 3),
		Size = UDim2.fromOffset(26, 26),
		BackgroundTransparency = 1,
		Image = "rbxthumb://type=Asset&id=3352337139&w=150&h=150",
		ScaleType = Enum.ScaleType.Fit,
	}, header)

	local function headerButton(text, offset)
		local button = make("TextButton", {
			Position = UDim2.new(1, offset, 0.5, -11),
			Size = UDim2.fromOffset(24, 22),
			BackgroundColor3 = THEME.bg,
			Text = text,
			TextColor3 = THEME.gold,
			Font = Enum.Font.SourceSansBold,
			TextSize = 14,
		}, header)
		button.BorderSizePixel = 0
		button.TextColor3 = Color3.new(1, 1, 1)
		bevel(button)
		return button
	end

	local minimize = headerButton("–", -56)
	local close = headerButton("X", -28)
	minimize.BackgroundColor3 = Color3.fromRGB(110, 114, 122)
	close.BackgroundColor3 = Color3.fromRGB(196, 40, 28)

	local body = make("Frame", {
		Position = UDim2.fromOffset(0, HEADER),
		Size = UDim2.fromOffset(WIDTH, BODY),
		BackgroundTransparency = 1,
	}, window)
	studs(body, WIDTH, BODY, Color3.fromRGB(190, 192, 196),
		Color3.fromRGB(232, 233, 236), Color3.fromRGB(150, 152, 158))

	-- toggles
	local function addToggle(index, name, callback)
		local on = false
		local button = make("TextButton", {
			Position = UDim2.fromOffset(10, 12 + (index - 1) * 44),
			Size = UDim2.new(1, -20, 0, 34),
			BackgroundColor3 = Color3.fromRGB(105, 108, 116),
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = name .. ": OFF",
			TextColor3 = THEME.text,
			TextStrokeTransparency = 0.7,
			Font = Enum.Font.SourceSansBold,
			TextSize = 17,
		}, body)
		bevel(button)

		local function set(state)
			if state == on then
				return
			end
			on = state
			button.Text = name .. (on and ": ON" or ": OFF")
			button.BackgroundColor3 = on and Color3.fromRGB(46, 160, 67) or Color3.fromRGB(105, 108, 116)
			callback(on)
		end

		button.Activated:Connect(function()
			set(not on)
		end)
		-- switch off (and restore settings) when the window closes
		gui.Destroying:Connect(function()
			set(false)
		end)
	end

	addToggle(1, "Auto-Farm", function(on)
		setAutoFarm(on)
	end)
	addToggle(2, "Anti-ragdoll", function(on)
		setAntiRagdoll(on)
	end)
	addToggle(3, "Auto-weave", function(on)
		setAutoWeave(on, gui)
	end)

	-- credits label
	make("TextLabel", {
		Position = UDim2.new(0, 0, 1, -24),
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = "MADE BY TIOTIODIOMIO (Noez)",
		TextColor3 = THEME.gold,
		Font = Enum.Font.SourceSansBold,
		TextSize = 13,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.5,
		ZIndex = 4,
	}, body)

	local minimized = false
	minimize.Activated:Connect(function()
		minimized = not minimized
		minimize.Text = minimized and "+" or "–"
		tween(window, 0.25, {
			Size = UDim2.fromOffset(WIDTH, minimized and HEADER or HEADER + BODY),
		})
	end)

	-- dragging (mouse and touch)
	local dragInput, dragStart, startPos
	header.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragInput, dragStart, startPos = input, input.Position, window.Position
		end
	end)

	local moved = UserInputService.InputChanged:Connect(function(input)
		if not dragInput then
			return
		end
		local isMouse = dragInput.UserInputType == Enum.UserInputType.MouseButton1
			and input.UserInputType == Enum.UserInputType.MouseMovement
		local isTouch = dragInput.UserInputType == Enum.UserInputType.Touch
			and input.UserInputType == Enum.UserInputType.Touch
		if isMouse or isTouch then
			local delta = input.Position - dragStart
			window.Position = UDim2.new(
				startPos.X.Scale, startPos.X.Offset + delta.X,
				startPos.Y.Scale, startPos.Y.Offset + delta.Y
			)
		end
	end)

	local ended = UserInputService.InputEnded:Connect(function(input)
		if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragInput = nil
		end
	end)

	gui.Destroying:Connect(function()
		moved:Disconnect()
		ended:Disconnect()
	end)

	close.Activated:Connect(function()
		gui:Destroy()
	end)

	return { Gui = gui, Window = window, Body = body }
end

Library:CreateWindow("Fist O Scripts")
