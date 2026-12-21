--========================================================
-- BLUE MOB FINDER | ENGLISH UI + SEPARATE BLACKLIST TAB
-- StarterPlayer > StarterPlayerScripts > LocalScript
--========================================================

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local PathfindingService = game:GetService("PathfindingService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- SETTINGS
local SEARCH_INTERVAL = 1.0

local TELEPORT_INTERVAL = 0.10
local MIN_TP_INTERVAL = 0.01
local MAX_TP_INTERVAL = 1.00
local TELEPORT_DISTANCE = 5
local HEIGHT_OFFSET = 5
local MIN_TELEPORT_DISTANCE = 1
local MAX_TELEPORT_DISTANCE = 30
local TELEPORT_DISTANCE_STEP = 1
local POSITION_MODE = "DOWN"

local MIN_WIDTH, MIN_HEIGHT = 340, 900
local MAX_WIDTH, MAX_HEIGHT = 650, 1000

local scanning = false
local repeatingTeleport = false
local movementMode = "TELEPORT"
local selectedMob = nil
local foundMobs = {}
local blacklistedMobs = setmetatable({}, {__mode = "k"})
local teleportToken = 0

local dragging = false
local resizing = false
local sliderDragging = false
local distanceSliderDragging = false
local dragStart, startPosition
local resizeStart, startSize
local dragInput, resizeInput, sliderInput, distanceSliderInput

local restoreIsDragging = false
local restoreDidMove = false
local restoreDragStart
local restoreOriginalPosition
local restoreTouchInput

-- BODY ORIENTATION MODE
-- Use an AlignOrientation constraint instead of rewriting RootPart.CFrame
-- every render frame. This avoids fighting the physics solver.
local applyBodyAngle

local function removeDownOrientation(character)
    character = character or player.Character
    if not character then return end
    local root = character:FindFirstChild("HumanoidRootPart")
    if root then
        local align = root:FindFirstChild("BlueMobDownOrientation")
        if align then align:Destroy() end
        local attachment = root:FindFirstChild("BlueMobDownAttachment")
        if attachment then attachment:Destroy() end
    end
end

applyBodyAngle = function()
    local character = player.Character
    if not character then return end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root or humanoid.Health <= 0 then return end

    if POSITION_MODE == "NORMAL" then
        removeDownOrientation(character)
        humanoid.AutoRotate = true
        return
    end

    humanoid.AutoRotate = false

    local attachment = root:FindFirstChild("BlueMobDownAttachment")
    if not attachment then
        attachment = Instance.new("Attachment")
        attachment.Name = "BlueMobDownAttachment"
        attachment.Parent = root
    end

    local align = root:FindFirstChild("BlueMobDownOrientation")
    if not align then
        align = Instance.new("AlignOrientation")
        align.Name = "BlueMobDownOrientation"
        align.Mode = Enum.OrientationAlignmentMode.OneAttachment
        align.Attachment0 = attachment
        align.RigidityEnabled = false
        align.Responsiveness = 45
        align.MaxTorque = 1000000
        align.Parent = root
    end

    local look = root.CFrame.LookVector
    local flatLook = Vector3.new(look.X, 0, look.Z)
    if flatLook.Magnitude < 0.001 then
        flatLook = Vector3.new(0, 0, -1)
    else
        flatLook = flatLook.Unit
    end

    -- Keep world gravity unchanged; only align the character orientation.
    align.CFrame = CFrame.lookAt(
        Vector3.zero,
        Vector3.new(0, -1, 0),
        flatLook
    )
end

player.CharacterAdded:Connect(function(character)
    local humanoid = character:WaitForChild("Humanoid", 10)
    if humanoid then
        task.wait(0.2)
        applyBodyAngle()
    end
end)

-- COLORS
local C = {
    Background = Color3.fromRGB(229, 240, 255),
    Light = Color3.fromRGB(248, 252, 255),
    Blue = Color3.fromRGB(115, 165, 245),
    BlueDark = Color3.fromRGB(91, 132, 218),
    Lavender = Color3.fromRGB(194, 190, 255),
    Text = Color3.fromRGB(55, 78, 115),
    SubText = Color3.fromRGB(115, 135, 170),
    White = Color3.fromRGB(255, 255, 255),
    Green = Color3.fromRGB(115, 190, 160),
    Red = Color3.fromRGB(225, 125, 145)
}

-- GUI RESET
for _, name in ipairs({
    "PastelGlassMobFinder",
    "MobFinderRestoreGui"
}) do
    local old = playerGui:FindFirstChild(name)
    if old then old:Destroy() end
end

local gui = Instance.new("ScreenGui")
gui.Name = "PastelGlassMobFinder"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 100
gui.Parent = playerGui

-- HELPERS
local function corner(obj, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = obj
end

local function stroke(obj, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness
    s.Transparency = transparency or 0
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = obj
end

local function gradient(obj, a, b, rotation)
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new(a, b)
    g.Rotation = rotation or 45
    g.Parent = obj
end

local function tween(obj, props, duration)
    local t = TweenService:Create(
        obj,
        TweenInfo.new(
            duration or 0.2,
            Enum.EasingStyle.Quad,
            Enum.EasingDirection.Out
        ),
        props
    )
    t:Play()
    return t
end

local function label(parent, text, size, pos, textSize, color)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Size = size
    l.Position = pos
    l.Font = Enum.Font.GothamMedium
    l.Text = text
    l.TextSize = textSize or 13
    l.TextColor3 = color or C.Text
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.Parent = parent
    return l
end

local function button(parent, text, size, pos, color)
    local b = Instance.new("TextButton")
    b.Size = size
    b.Position = pos
    b.BackgroundColor3 = color or C.Blue
    b.BackgroundTransparency = 0.08
    b.BorderSizePixel = 0
    b.Text = text
    b.TextColor3 = C.White
    b.TextSize = 13
    b.Font = Enum.Font.GothamBold
    b.AutoButtonColor = false
    b.Parent = parent

    corner(b, 12)
    stroke(b, C.White, 1, 0.55)

    b.MouseEnter:Connect(function()
        tween(b, {BackgroundTransparency = 0}, 0.12)
    end)

    b.MouseLeave:Connect(function()
        tween(b, {BackgroundTransparency = 0.08}, 0.12)
    end)

    return b
end

local function card(parent, name, pos, size)
    local f = Instance.new("Frame")
    f.Name = name
    f.Size = size
    f.Position = pos
    f.BackgroundColor3 = C.Light
    f.BackgroundTransparency = 0.18
    f.BorderSizePixel = 0
    f.Parent = parent

    corner(f, 17)
    stroke(f, C.White, 1.2, 0.25)
    gradient(f, C.Light, C.Background, 35)

    return f
end

-- MAIN WINDOW
local main = Instance.new("Frame")
main.Name = "MainWindow"
main.Size = UDim2.fromOffset(390, 900)
main.Position = UDim2.new(0.5, -195, 0.5, -450)
main.BackgroundColor3 = C.Background
main.BackgroundTransparency = 0.04
main.BorderSizePixel = 0
main.ClipsDescendants = true
main.Active = true
main.Parent = gui

corner(main, 25)
stroke(main, C.Blue, 2, 0.05)
gradient(
    main,
    Color3.fromRGB(244, 250, 255),
    Color3.fromRGB(210, 226, 255),
    45
)

-- HEADER
local header = Instance.new("Frame")
header.Name = "Header"
header.Size = UDim2.new(1, -12, 0, 72)
header.Position = UDim2.fromOffset(6, 5)
header.BackgroundTransparency = 1
header.BorderSizePixel = 0
header.Active = true
header.Parent = main

local title = label(
    header,
    "BLUE MOB FINDER",
    UDim2.new(1, -65, 0, 27),
    UDim2.fromOffset(13, 12),
    18,
    C.BlueDark
)
title.Font = Enum.Font.GothamBold

label(
    header,
    "PASTEL GLASS  •  STUDIO EDITION",
    UDim2.new(1, -70, 0, 18),
    UDim2.fromOffset(14, 40),
    9,
    C.SubText
)

local minimizeButton = button(
    header,
    "−",
    UDim2.fromOffset(34, 30),
    UDim2.new(1, -43, 0, 17),
    C.Blue
)
minimizeButton.TextSize = 20

-- CONTENT
local content = Instance.new("Frame")
content.Name = "Content"
content.Size = UDim2.new(1, -30, 1, -105)
content.Position = UDim2.fromOffset(15, 88)
content.BackgroundTransparency = 1
content.Parent = main

local tabBar = Instance.new("Frame")
tabBar.Name = "TabBar"
tabBar.Size = UDim2.new(1, 0, 0, 32)
tabBar.BackgroundTransparency = 1
tabBar.Parent = content

local finderTab = button(tabBar, "FINDER", UDim2.new(0.5, -4, 1, 0), UDim2.fromOffset(0, 0), C.Blue)
local blacklistTab = button(tabBar, "BLACKLIST", UDim2.new(0.5, -4, 1, 0), UDim2.new(0.5, 4, 0, 0), C.Lavender)
blacklistTab.TextColor3 = C.Text

local finderPage = Instance.new("Frame")
finderPage.Name = "FinderPage"
finderPage.Size = UDim2.new(1, 0, 1, -38)
finderPage.Position = UDim2.fromOffset(0, 38)
finderPage.BackgroundTransparency = 1
finderPage.Parent = content

local blacklistPage = Instance.new("Frame")
blacklistPage.Name = "BlacklistPage"
blacklistPage.Size = UDim2.new(1, 0, 1, -38)
blacklistPage.Position = UDim2.fromOffset(0, 38)
blacklistPage.BackgroundTransparency = 1
blacklistPage.Visible = false
blacklistPage.Parent = content

local function setActiveTab(tabName)
    local showFinder = tabName == "FINDER"
    finderPage.Visible = showFinder
    blacklistPage.Visible = not showFinder
    finderTab.BackgroundColor3 = showFinder and C.Blue or C.Lavender
    finderTab.TextColor3 = showFinder and C.White or C.Text
    blacklistTab.BackgroundColor3 = showFinder and C.Lavender or C.Blue
    blacklistTab.TextColor3 = showFinder and C.Text or C.White
end

finderTab.MouseButton1Click:Connect(function()
    setActiveTab("FINDER")
end)

-- SEARCH CARD
local searchCard = card(
    finderPage,
    "SearchCard",
    UDim2.fromOffset(0, 0),
    UDim2.new(1, 0, 0, 105)
)

label(
    searchCard,
    "TARGET SEARCH",
    UDim2.new(1, -20, 0, 20),
    UDim2.fromOffset(15, 10),
    11,
    C.BlueDark
)

local searchBox = Instance.new("TextBox")
searchBox.Name = "SearchInput"
searchBox.Size = UDim2.new(1, -30, 0, 35)
searchBox.Position = UDim2.fromOffset(15, 37)
searchBox.BackgroundColor3 = C.White
searchBox.BackgroundTransparency = 0.15
searchBox.BorderSizePixel = 0
searchBox.PlaceholderText = "Enter mob name..."
searchBox.PlaceholderColor3 = C.SubText
searchBox.Text = ""
searchBox.TextColor3 = C.Text
searchBox.TextSize = 13
searchBox.Font = Enum.Font.GothamMedium
searchBox.ClearTextOnFocus = false
searchBox.Parent = searchCard
corner(searchBox, 10)
stroke(searchBox, C.Blue, 1, 0.55)

-- TELEPORT SLIDER CARD
local intervalCard = card(
    finderPage,
    "TeleportSliderCard",
    UDim2.fromOffset(0, 115),
    UDim2.new(1, 0, 0, 195)
)

label(
    intervalCard,
    "TELEPORT SPEED",
    UDim2.new(0.65, 0, 0, 20),
    UDim2.fromOffset(15, 10),
    11,
    C.BlueDark
)

local intervalValue = label(
    intervalCard,
    "0.10 sec",
    UDim2.new(0, 85, 0, 20),
    UDim2.new(1, -100, 0, 10),
    12,
    C.BlueDark
)
intervalValue.TextXAlignment = Enum.TextXAlignment.Right

local sliderBack = Instance.new("Frame")
sliderBack.Name = "TeleportSlider"
sliderBack.Size = UDim2.new(1, -35, 0, 7)
sliderBack.Position = UDim2.fromOffset(17, 54)
sliderBack.BackgroundColor3 = Color3.fromRGB(198, 216, 245)
sliderBack.BorderSizePixel = 0
sliderBack.Parent = intervalCard
corner(sliderBack, 10)

local function sliderPercent()
    return (TELEPORT_INTERVAL - MIN_TP_INTERVAL)
        / (MAX_TP_INTERVAL - MIN_TP_INTERVAL)
end

local sliderFill = Instance.new("Frame")
sliderFill.Size = UDim2.new(sliderPercent(), 0, 1, 0)
sliderFill.BackgroundColor3 = C.Blue
sliderFill.BorderSizePixel = 0
sliderFill.Parent = sliderBack
corner(sliderFill, 10)
gradient(sliderFill, C.Blue, C.Lavender, 0)

local sliderKnob = Instance.new("Frame")
sliderKnob.Size = UDim2.fromOffset(17, 17)
sliderKnob.AnchorPoint = Vector2.new(0.5, 0.5)
sliderKnob.Position = UDim2.new(sliderPercent(), 0, 0.5, 0)
sliderKnob.BackgroundColor3 = C.White
sliderKnob.BorderSizePixel = 0
sliderKnob.Parent = sliderBack
corner(sliderKnob, 20)
stroke(sliderKnob, C.Blue, 2, 0)

local sliderHitbox = Instance.new("TextButton")
sliderHitbox.Name = "SliderHitbox"
sliderHitbox.Size = UDim2.new(1, 0, 0, 32)
sliderHitbox.Position = UDim2.fromOffset(0, -13)
sliderHitbox.BackgroundTransparency = 1
sliderHitbox.Text = ""
sliderHitbox.Parent = sliderBack

local distanceTitle = label(
    intervalCard,
    "TELEPORT DISTANCE",
    UDim2.new(0.65, 0, 0, 20),
    UDim2.fromOffset(15, 77),
    11,
    C.BlueDark
)

local distanceValue = label(
    intervalCard,
    tostring(TELEPORT_DISTANCE) .. " studs",
    UDim2.new(0, 100, 0, 20),
    UDim2.new(1, -115, 0, 77),
    12,
    C.BlueDark
)
distanceValue.TextXAlignment = Enum.TextXAlignment.Right

local distanceSliderBack = Instance.new("Frame")
distanceSliderBack.Name = "DistanceSlider"
distanceSliderBack.Size = UDim2.new(1, -35, 0, 7)
distanceSliderBack.Position = UDim2.fromOffset(17, 117)
distanceSliderBack.BackgroundColor3 = Color3.fromRGB(198, 216, 245)
distanceSliderBack.BorderSizePixel = 0
distanceSliderBack.Parent = intervalCard
corner(distanceSliderBack, 10)

local function distanceSliderPercent()
    local value = POSITION_MODE == "DOWN" and HEIGHT_OFFSET or TELEPORT_DISTANCE
    return (value - MIN_TELEPORT_DISTANCE)
        / (MAX_TELEPORT_DISTANCE - MIN_TELEPORT_DISTANCE)
end

local distanceSliderFill = Instance.new("Frame")
distanceSliderFill.Size = UDim2.new(distanceSliderPercent(), 0, 1, 0)
distanceSliderFill.BackgroundColor3 = C.Blue
distanceSliderFill.BorderSizePixel = 0
distanceSliderFill.Parent = distanceSliderBack
corner(distanceSliderFill, 10)
gradient(distanceSliderFill, C.Blue, C.Lavender, 0)

local distanceSliderKnob = Instance.new("Frame")
distanceSliderKnob.Size = UDim2.fromOffset(17, 17)
distanceSliderKnob.AnchorPoint = Vector2.new(0.5, 0.5)
distanceSliderKnob.Position = UDim2.new(distanceSliderPercent(), 0, 0.5, 0)
distanceSliderKnob.BackgroundColor3 = C.White
distanceSliderKnob.BorderSizePixel = 0
distanceSliderKnob.Parent = distanceSliderBack
corner(distanceSliderKnob, 20)
stroke(distanceSliderKnob, C.Blue, 2, 0)

local distanceSliderHitbox = Instance.new("TextButton")
distanceSliderHitbox.Name = "DistanceSliderHitbox"
distanceSliderHitbox.Size = UDim2.new(1, 0, 0, 32)
distanceSliderHitbox.Position = UDim2.fromOffset(0, -13)
distanceSliderHitbox.BackgroundTransparency = 1
distanceSliderHitbox.Text = ""
distanceSliderHitbox.Parent = distanceSliderBack

local function updateDistanceSlider(inputX)
    local width = distanceSliderBack.AbsoluteSize.X
    if width <= 0 then return end

    local relative = math.clamp(
        (inputX - distanceSliderBack.AbsolutePosition.X) / width,
        0,
        1
    )

    local newValue = math.clamp(
        math.floor(
            MIN_TELEPORT_DISTANCE
                + relative * (MAX_TELEPORT_DISTANCE - MIN_TELEPORT_DISTANCE)
                + 0.5
        ),
        MIN_TELEPORT_DISTANCE,
        MAX_TELEPORT_DISTANCE
    )

    if POSITION_MODE == "DOWN" then
        HEIGHT_OFFSET = newValue
    else
        TELEPORT_DISTANCE = newValue
    end

    local p = distanceSliderPercent()
    distanceSliderFill.Size = UDim2.new(p, 0, 1, 0)
    distanceSliderKnob.Position = UDim2.new(p, 0, 0.5, 0)
    distanceValue.Text = tostring(newValue) .. " studs"
end

distanceSliderHitbox.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then

        distanceSliderDragging = true
        distanceSliderInput =
            input.UserInputType == Enum.UserInputType.Touch
            and input or nil

        updateDistanceSlider(input.Position.X)
    end
end)

local positionModeLabel = label(
    intervalCard,
    "POSITION MODE",
    UDim2.new(0.65, 0, 0, 20),
    UDim2.fromOffset(15, 143),
    11,
    C.BlueDark
)

local downModeButton = button(
    intervalCard,
    "DOWN",
    UDim2.new(0.5, -22, 0, 30),
    UDim2.fromOffset(12, 165),
    C.BlueDark
)

local normalModeButton = button(
    intervalCard,
    "NORMAL",
    UDim2.new(0.5, -22, 0, 30),
    UDim2.new(0.5, 10, 0, 165),
    C.Lavender
)
normalModeButton.TextColor3 = C.Text

local function refreshPositionControls()
    local downMode = POSITION_MODE == "DOWN"
    downModeButton.BackgroundColor3 = downMode and C.BlueDark or C.White
    downModeButton.TextColor3 = downMode and C.White or C.Text
    normalModeButton.BackgroundColor3 = downMode and C.Lavender or C.BlueDark
    normalModeButton.TextColor3 = downMode and C.Text or C.White

    local value = downMode and HEIGHT_OFFSET or TELEPORT_DISTANCE
    distanceTitle.Text = downMode and "HEIGHT OFFSET" or "TELEPORT DISTANCE"
    distanceValue.Text = tostring(value) .. " studs"
    local p = distanceSliderPercent()
    distanceSliderFill.Size = UDim2.new(p, 0, 1, 0)
    distanceSliderKnob.Position = UDim2.new(p, 0, 0.5, 0)
end

local function setPositionMode(mode)
    if mode ~= "DOWN" and mode ~= "NORMAL" then return end
    POSITION_MODE = mode
    refreshPositionControls()
    applyBodyAngle()
end

downModeButton.MouseButton1Click:Connect(function()
    setPositionMode("DOWN")
end)

normalModeButton.MouseButton1Click:Connect(function()
    setPositionMode("NORMAL")
end)

local function updateSlider(inputX)
    local width = sliderBack.AbsoluteSize.X
    if width <= 0 then return end

    local relative = math.clamp(
        (inputX - sliderBack.AbsolutePosition.X) / width,
        0,
        1
    )

    local raw = MIN_TP_INTERVAL
        + relative * (MAX_TP_INTERVAL - MIN_TP_INTERVAL)

    TELEPORT_INTERVAL = math.clamp(
        math.floor(raw * 100 + 0.5) / 100,
        MIN_TP_INTERVAL,
        MAX_TP_INTERVAL
    )

    local p = sliderPercent()

    sliderFill.Size = UDim2.new(p, 0, 1, 0)
    sliderKnob.Position = UDim2.new(p, 0, 0.5, 0)

    intervalValue.Text = string.format(
        "%.2f sec",
        TELEPORT_INTERVAL
    )
end

sliderHitbox.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then

        sliderDragging = true
        sliderInput =
            input.UserInputType == Enum.UserInputType.Touch
            and input or nil

        updateSlider(input.Position.X)
    end
end)

-- CONTROL CARD
local controlCard = card(
    finderPage,
    "ControlCard",
    UDim2.fromOffset(0, 320),
    UDim2.new(1, 0, 0, 130)
)

local scanButton = button(
    controlCard,
    "START SCANNING",
    UDim2.new(0.5, -20, 0, 38),
    UDim2.fromOffset(12, 15),
    C.Blue
)

local moveButton = button(
    controlCard,
    "MOVE TO MOB",
    UDim2.new(0.5, -20, 0, 38),
    UDim2.new(0.5, 8, 0, 15),
    C.Lavender
)
moveButton.TextColor3 = C.Text

local teleportModeButton = button(
    controlCard,
    "TELEPORT",
    UDim2.new(0.5, -20, 0, 32),
    UDim2.fromOffset(12, 75),
    C.BlueDark
)

local walkModeButton = button(
    controlCard,
    "WALK",
    UDim2.new(0.5, -20, 0, 32),
    UDim2.new(0.5, 8, 0, 75),
    C.Lavender
)
walkModeButton.TextColor3 = C.Text

-- CANDIDATE CARD
local candidateCard = card(
    finderPage,
    "CandidateCard",
    UDim2.fromOffset(0, 460),
    UDim2.new(1, 0, 0, 155)
)

label(
    candidateCard,
    "SCAN CANDIDATES",
    UDim2.new(0.65, 0, 0, 20),
    UDim2.fromOffset(13, 8),
    11,
    C.BlueDark
)

local candidateCount = label(
    candidateCard,
    "0 FOUND",
    UDim2.new(0, 90, 0, 20),
    UDim2.new(1, -103, 0, 8),
    10,
    C.SubText
)
candidateCount.TextXAlignment = Enum.TextXAlignment.Right

local candidateScroll = Instance.new("ScrollingFrame")
candidateScroll.Name = "CandidateList"
candidateScroll.Size = UDim2.new(1, -20, 1, -39)
candidateScroll.Position = UDim2.fromOffset(10, 31)
candidateScroll.BackgroundColor3 = C.White
candidateScroll.BackgroundTransparency = 0.32
candidateScroll.BorderSizePixel = 0
candidateScroll.ScrollBarThickness = 4
candidateScroll.ScrollBarImageColor3 = C.Blue
candidateScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
candidateScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
candidateScroll.ScrollingDirection = Enum.ScrollingDirection.Y
candidateScroll.Parent = candidateCard

corner(candidateScroll, 10)
stroke(candidateScroll, C.Blue, 1, 0.72)

local candidateLayout = Instance.new("UIListLayout")
candidateLayout.Padding = UDim.new(0, 5)
candidateLayout.SortOrder = Enum.SortOrder.LayoutOrder
candidateLayout.Parent = candidateScroll

local candidatePadding = Instance.new("UIPadding")
candidatePadding.PaddingTop = UDim.new(0, 5)
candidatePadding.PaddingBottom = UDim.new(0, 5)
candidatePadding.PaddingLeft = UDim.new(0, 5)
candidatePadding.PaddingRight = UDim.new(0, 5)
candidatePadding.Parent = candidateScroll

-- BLACKLIST PAGE
local blacklistTitle = label(blacklistPage, "BLACKLIST MANAGER", UDim2.new(1, -20, 0, 24), UDim2.fromOffset(4, 4), 14, C.BlueDark)
blacklistTitle.Font = Enum.Font.GothamBold

local blacklistDescription = label(blacklistPage, "Blocked instances are excluded from Finder results.", UDim2.new(1, -8, 0, 30), UDim2.fromOffset(4, 29), 10, C.SubText)
blacklistDescription.TextWrapped = true

local blacklistAddButton = button(blacklistPage, "BLOCK SELECTED TARGET", UDim2.new(1, 0, 0, 36), UDim2.fromOffset(0, 66), C.BlueDark)
blacklistAddButton.TextSize = 11

local blacklistCount = label(blacklistPage, "0 BLOCKED", UDim2.new(1, -8, 0, 20), UDim2.fromOffset(4, 110), 10, C.SubText)

local blacklistScroll = Instance.new("ScrollingFrame")
blacklistScroll.Name = "BlacklistItems"
blacklistScroll.Size = UDim2.new(1, 0, 1, -180)
blacklistScroll.Position = UDim2.fromOffset(0, 136)
blacklistScroll.BackgroundColor3 = C.White
blacklistScroll.BackgroundTransparency = 0.28
blacklistScroll.BorderSizePixel = 0
blacklistScroll.ScrollBarThickness = 4
blacklistScroll.ScrollBarImageColor3 = C.Blue
blacklistScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
blacklistScroll.ScrollingDirection = Enum.ScrollingDirection.Y
blacklistScroll.Parent = blacklistPage
corner(blacklistScroll, 12)
stroke(blacklistScroll, C.Blue, 1, 0.72)

local blacklistLayout = Instance.new("UIListLayout")
blacklistLayout.Padding = UDim.new(0, 5)
blacklistLayout.SortOrder = Enum.SortOrder.LayoutOrder
blacklistLayout.Parent = blacklistScroll

local blacklistPadding = Instance.new("UIPadding")
blacklistPadding.PaddingTop = UDim.new(0, 5)
blacklistPadding.PaddingBottom = UDim.new(0, 5)
blacklistPadding.PaddingLeft = UDim.new(0, 5)
blacklistPadding.PaddingRight = UDim.new(0, 5)
blacklistPadding.Parent = blacklistScroll

local blacklistClearButton = button(blacklistPage, "CLEAR ALL", UDim2.new(1, 0, 0, 34), UDim2.new(0, 0, 1, -38), C.Red)

-- REPEAT BUTTON
local repeatButton = button(
    finderPage,
    "REPEAT TP: OFF",
    UDim2.new(1, 0, 0, 38),
    UDim2.fromOffset(0, 625),
    C.BlueDark
)

-- STATUS CARD
local statusCard = card(
    finderPage,
    "StatusCard",
    UDim2.fromOffset(0, 673),
    UDim2.new(1, 0, 0, 65)
)

local statusLabel = label(
    statusCard,
    "●  READY",
    UDim2.new(1, -25, 0, 20),
    UDim2.fromOffset(13, 8),
    11,
    C.Green
)

local resultLabel = label(
    statusCard,
    "Search results: waiting...",
    UDim2.new(1, -25, 0, 20),
    UDim2.fromOffset(13, 33),
    11,
    C.SubText
)

local footer = label(
    content,
    "DRAG TO MOVE  •  CORNER TO RESIZE",
    UDim2.new(1, 0, 0, 17),
    UDim2.fromOffset(0, 745),
    9,
    C.SubText
)
footer.TextXAlignment = Enum.TextXAlignment.Center

-- RESIZE HANDLE
local resizeHandle = Instance.new("TextButton")
resizeHandle.Name = "ResizeHandle"
resizeHandle.Size = UDim2.fromOffset(24, 24)
resizeHandle.Position = UDim2.new(1, -27, 1, -27)
resizeHandle.BackgroundColor3 = C.Blue
resizeHandle.BackgroundTransparency = 0.15
resizeHandle.BorderSizePixel = 0
resizeHandle.Text = "◢"
resizeHandle.TextColor3 = C.White
resizeHandle.TextSize = 13
resizeHandle.Font = Enum.Font.GothamBold
resizeHandle.Parent = main
corner(resizeHandle, 8)

-- RESTORE GUI
local restoreGui = Instance.new("ScreenGui")
restoreGui.Name = "MobFinderRestoreGui"
restoreGui.ResetOnSpawn = false
restoreGui.IgnoreGuiInset = true
restoreGui.DisplayOrder = 1000
restoreGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
restoreGui.Parent = playerGui

local restoreButton = Instance.new("TextButton")
restoreButton.Name = "RestoreButton"
restoreButton.Size = UDim2.fromOffset(62, 62)
restoreButton.Position = UDim2.new(0, 25, 0.5, -31)
restoreButton.BackgroundColor3 = C.Blue
restoreButton.BackgroundTransparency = 0.03
restoreButton.BorderSizePixel = 0
restoreButton.Text = "BLUE\nFINDER"
restoreButton.TextColor3 = C.White
restoreButton.TextSize = 10
restoreButton.Font = Enum.Font.GothamBold
restoreButton.Visible = false
restoreButton.Active = true
restoreButton.AutoButtonColor = false
restoreButton.Parent = restoreGui

corner(restoreButton, 21)
stroke(restoreButton, C.White, 1.5, 0.2)
gradient(restoreButton, C.Blue, C.Lavender, 45)

-- MOB VALIDATION
local function getValidMob(mob)
    if not mob or not mob.Parent then
        return nil
    end

    if not mob:IsDescendantOf(Workspace) then
        return nil
    end

    local humanoid = mob:FindFirstChildOfClass("Humanoid")
    local root = mob:FindFirstChild("HumanoidRootPart")

    if not humanoid or humanoid.Health <= 0 or not root then
        return nil
    end

    return mob
end

-- BLACKLIST CHECK
local function isBlacklisted(mob)
    return mob ~= nil and blacklistedMobs[mob] == true
end

-- SEARCH
local function findMobs(name)
    local results = {}

    if name == "" then
        return results
    end

    local lowerName = string.lower(name)

    for _, object in ipairs(Workspace:GetDescendants()) do
        if object:IsA("Model")
            and string.find(
                string.lower(object.Name),
                lowerName,
                1,
                true
            ) then

            if getValidMob(object) and not isBlacklisted(object) then
                table.insert(results, object)
            end
        end
    end

    return results
end

-- FORWARD DECLARATION
local updateSearch

-- BLACKLIST LIST RENDER
local function refreshBlacklistList()
    for _, child in ipairs(blacklistScroll:GetChildren()) do
        if child:IsA("Frame") or child.Name == "BlacklistEmptyMessage" then
            child:Destroy()
        end
    end

    local entries = {}

    for mob in pairs(blacklistedMobs) do
        if mob and mob.Parent and mob:IsDescendantOf(Workspace) then
            table.insert(entries, mob)
        else
            blacklistedMobs[mob] = nil
        end
    end

    table.sort(entries, function(a, b)
        local aName = a:GetFullName()
        local bName = b:GetFullName()
        return string.lower(aName) < string.lower(bName)
    end)

    blacklistCount.Text = tostring(#entries) .. " BLOCKED"

    if #entries == 0 then
        local empty = Instance.new("TextLabel")
        empty.Name = "BlacklistEmptyMessage"
        empty.Size = UDim2.new(1, -8, 0, 38)
        empty.BackgroundTransparency = 1
        empty.Text = "The blacklist is empty."
        empty.TextColor3 = C.SubText
        empty.TextSize = 11
        empty.Font = Enum.Font.GothamMedium
        empty.ZIndex = 52
        empty.Parent = blacklistScroll
        return
    end

    for index, mob in ipairs(entries) do
        local row = Instance.new("Frame")
        row.Name = "BlockedMob_" .. tostring(index)
        row.Size = UDim2.new(1, -8, 0, 34)
        row.BackgroundColor3 = C.Background
        row.BackgroundTransparency = 0.12
        row.BorderSizePixel = 0
        row.ZIndex = 52
        row.Parent = blacklistScroll
        corner(row, 8)
        stroke(row, C.White, 1, 0.4)

        local nameLabel = Instance.new("TextLabel")
        nameLabel.Size = UDim2.new(1, -76, 1, 0)
        nameLabel.Position = UDim2.fromOffset(8, 0)
        nameLabel.BackgroundTransparency = 1
        nameLabel.Text = mob.Name
        nameLabel.TextColor3 = C.Text
        nameLabel.TextSize = 10
        nameLabel.Font = Enum.Font.GothamMedium
        nameLabel.TextXAlignment = Enum.TextXAlignment.Left
        nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
        nameLabel.ZIndex = 53
        nameLabel.Parent = row

        local removeButton = Instance.new("TextButton")
        removeButton.Size = UDim2.fromOffset(62, 24)
        removeButton.Position = UDim2.new(1, -68, 0.5, -12)
        removeButton.BackgroundColor3 = C.Lavender
        removeButton.BorderSizePixel = 0
        removeButton.Text = "REMOVE"
        removeButton.TextColor3 = C.Text
        removeButton.TextSize = 9
        removeButton.Font = Enum.Font.GothamBold
        removeButton.AutoButtonColor = false
        removeButton.ZIndex = 53
        removeButton.Parent = row
        corner(removeButton, 7)

        removeButton.MouseButton1Click:Connect(function()
            blacklistedMobs[mob] = nil
            refreshBlacklistList()
            updateSearch()

            statusLabel.Text = "●  BLACKLIST ITEM REMOVED"
            statusLabel.TextColor3 = C.Green
        end)
    end
end

blacklistTab.MouseButton1Click:Connect(function()
    setActiveTab("BLACKLIST")
    refreshBlacklistList()
end)

-- CANDIDATE LIST RENDER
local function refreshCandidateList()
    for _, child in ipairs(candidateScroll:GetChildren()) do
        if child:IsA("TextButton")
            or child.Name == "EmptyMessage" then
            child:Destroy()
        end
    end

    candidateCount.Text = tostring(#foundMobs) .. " FOUND"

    if #foundMobs == 0 then
        local empty = Instance.new("TextLabel")
        empty.Name = "EmptyMessage"
        empty.Size = UDim2.new(1, -8, 0, 32)
        empty.BackgroundTransparency = 1
        empty.Text = "No mobs found."
        empty.TextColor3 = C.SubText
        empty.TextSize = 11
        empty.Font = Enum.Font.GothamMedium
        empty.Parent = candidateScroll
        return
    end

    for index, mob in ipairs(foundMobs) do
        local isSelected = mob == selectedMob

        local item = Instance.new("TextButton")
        item.Name = "Candidate_" .. tostring(index)
        item.Size = UDim2.new(1, -8, 0, 31)
        item.BackgroundColor3 = isSelected and C.Blue or C.Background
        item.BackgroundTransparency = isSelected and 0.04 or 0.18
        item.BorderSizePixel = 0
        item.AutoButtonColor = false

        item.Text = (isSelected and "✓  " or "   ") .. mob.Name
        item.TextColor3 = isSelected and C.White or C.Text
        item.TextSize = 11
        item.Font = isSelected
            and Enum.Font.GothamBold
            or Enum.Font.GothamMedium

        item.TextXAlignment = Enum.TextXAlignment.Left
        item.Parent = candidateScroll

        corner(item, 8)
        stroke(
            item,
            isSelected and C.Lavender or C.White,
            1,
            0.35
        )

        -- CLICK TO SELECT
        item.MouseButton1Click:Connect(function()
            if not getValidMob(mob) then
                updateSearch()

                statusLabel.Text = "●  TARGET NO LONGER VALID"
                statusLabel.TextColor3 = C.Red
                return
            end

            selectedMob = mob

            refreshCandidateList()

            resultLabel.Text = "Selected: " .. mob.Name
            statusLabel.Text = "●  TARGET SELECTED"
            statusLabel.TextColor3 = C.Green
        end)
    end
end

-- UPDATE SEARCH
updateSearch = function()
    foundMobs = findMobs(searchBox.Text)

    -- Check whether the selected mob is still in the results
    local selectedStillFound = false

    if getValidMob(selectedMob) then
        for _, mob in ipairs(foundMobs) do
            if mob == selectedMob then
                selectedStillFound = true
                break
            end
        end
    end

    -- Select the first result if the current target is no longer listed
    if not selectedStillFound then
        selectedMob = foundMobs[1]
    end

    refreshCandidateList()

    if #foundMobs > 0 then
        resultLabel.Text = "Found: " .. #foundMobs
            .. "  |  Selected: " .. selectedMob.Name
    else
        selectedMob = nil
        resultLabel.Text = "No matching mobs found."
    end
end

-- SCANNING
local function stopScanning()
    scanning = false
    scanButton.Text = "START SCANNING"
    scanButton.BackgroundColor3 = C.Blue
end

local function startScanning()
    if scanning then return end

    scanning = true
    scanButton.Text = "STOP SCANNING"
    scanButton.BackgroundColor3 = C.Red

    task.spawn(function()
        while scanning do
            updateSearch()
            task.wait(SEARCH_INTERVAL)
        end
    end)
end

scanButton.MouseButton1Click:Connect(function()
    if scanning then
        stopScanning()

        statusLabel.Text = "●  SCANNING STOPPED"
        statusLabel.TextColor3 = C.SubText
    else
        startScanning()

        statusLabel.Text = "●  SCANNING"
        statusLabel.TextColor3 = C.BlueDark
    end
end)

searchBox:GetPropertyChangedSignal("Text"):Connect(function()
    updateSearch()
end)

-- ADD SELECTED MOB TO BLACKLIST
blacklistAddButton.MouseButton1Click:Connect(function()
    if not getValidMob(selectedMob) then
        updateSearch()
        statusLabel.Text = "●  SELECT A VALID MOB"
        statusLabel.TextColor3 = C.Red
        return
    end

    local blockedMob = selectedMob
    blacklistedMobs[blockedMob] = true
    selectedMob = nil

    updateSearch()
    refreshBlacklistList()

    statusLabel.Text = "●  MOB ADDED TO BLACKLIST"
    statusLabel.TextColor3 = C.Green
end)

-- CLEAR BLACKLIST
blacklistClearButton.MouseButton1Click:Connect(function()
    blacklistedMobs = setmetatable({}, {__mode = "k"})
    refreshBlacklistList()
    updateSearch()

    statusLabel.Text = "●  BLACKLIST CLEARED"
    statusLabel.TextColor3 = C.Green
end)

-- MOVEMENT
local teleportInProgress = false

local function teleportToMob(mob)
    if teleportInProgress or not getValidMob(mob) then
        return false
    end

    local character = player.Character
    if not character then return false end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local playerRoot = character:FindFirstChild("HumanoidRootPart")
    local mobRoot = mob:FindFirstChild("HumanoidRootPart")

    if not humanoid or humanoid.Health <= 0 or not playerRoot or not mobRoot then
        return false
    end

    teleportInProgress = true

    -- Temporarily disable player movement and jump input during the teleport.
    local oldWalkSpeed = humanoid.WalkSpeed
    local oldJumpPower = humanoid.JumpPower
    local oldJumpHeight = humanoid.JumpHeight
    local oldAutoRotate = humanoid.AutoRotate
    local oldAnchored = playerRoot.Anchored
    local controls

    pcall(function()
        local playerModule = require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule"))
        controls = playerModule:GetControls()
        controls:Disable()
    end)

    humanoid:Move(Vector3.zero)
    humanoid.WalkSpeed = 0
    humanoid.JumpPower = 0
    humanoid.JumpHeight = 0
    humanoid.AutoRotate = false

    -- Anchor only for the position write so physics cannot add movement mid-teleport.
    playerRoot.Anchored = true

    if POSITION_MODE == "DOWN" then
        -- Use world-space vertical height so the mob's pitch/roll cannot
        -- push the player sideways or toward the feet direction.
        local targetPosition = mobRoot.Position + Vector3.new(0, HEIGHT_OFFSET, 0)
        local currentRotation = playerRoot.CFrame - playerRoot.Position
        playerRoot.CFrame = CFrame.new(targetPosition) * currentRotation
    else
        playerRoot.CFrame = mobRoot.CFrame * CFrame.new(0, 0, TELEPORT_DISTANCE)
    end

    playerRoot.AssemblyLinearVelocity = Vector3.zero
    playerRoot.AssemblyAngularVelocity = Vector3.zero
    playerRoot.Anchored = oldAnchored

    -- Restore controls on the next simulation step, after the position is committed.
    task.spawn(function()
        RunService.Heartbeat:Wait()
        if humanoid.Parent and playerRoot.Parent then
            humanoid.WalkSpeed = oldWalkSpeed
            humanoid.JumpPower = oldJumpPower
            humanoid.JumpHeight = oldJumpHeight
            humanoid.AutoRotate = POSITION_MODE == "NORMAL" and oldAutoRotate or false
            applyBodyAngle()
        end
        if controls then
            pcall(function() controls:Enable() end)
        end
        teleportInProgress = false
    end)

    return true
end

local function walkToMob(mob)
    if not getValidMob(mob) then
        return false
    end

    local character = player.Character
    if not character then return false end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local mobRoot = mob:FindFirstChild("HumanoidRootPart")

    if not humanoid or humanoid.Health <= 0 or not mobRoot then
        return false
    end

    local destination
    if POSITION_MODE == "DOWN" then
        -- Keep DOWN-mode movement on the world's Y axis.
        destination = mobRoot.Position + Vector3.new(0, HEIGHT_OFFSET, 0)
    else
        destination = (mobRoot.CFrame * CFrame.new(0, 0, TELEPORT_DISTANCE)).Position
    end
    humanoid:MoveTo(destination)
    return true
end

local function moveToMob(mob)
    if movementMode == "WALK" then
        return walkToMob(mob)
    end

    return teleportToMob(mob)
end

local stopRepeatingTeleport

local function setMovementMode(mode)
    if mode ~= "TELEPORT" and mode ~= "WALK" then return end

    movementMode = mode

    teleportModeButton.BackgroundColor3 =
        mode == "TELEPORT" and C.BlueDark or C.White
    teleportModeButton.TextColor3 =
        mode == "TELEPORT" and C.White or C.Text

    walkModeButton.BackgroundColor3 =
        mode == "WALK" and C.BlueDark or C.White
    walkModeButton.TextColor3 =
        mode == "WALK" and C.White or C.Text

    moveButton.Text = mode == "WALK" and "WALK TO MOB" or "TELEPORT TO MOB"

    if repeatingTeleport then
        stopRepeatingTeleport()
    end

    statusLabel.Text = "●  MODE: " .. mode
    statusLabel.TextColor3 = C.BlueDark
end

teleportModeButton.MouseButton1Click:Connect(function()
    setMovementMode("TELEPORT")
end)

walkModeButton.MouseButton1Click:Connect(function()
    setMovementMode("WALK")
end)

-- ONE-TIME MOVEMENT
moveButton.MouseButton1Click:Connect(function()
    if not getValidMob(selectedMob) then
        updateSearch()
    end

    if moveToMob(selectedMob) then
        statusLabel.Text = movementMode == "WALK"
            and "●  WALKING TO TARGET"
            or "●  TELEPORTED"
        statusLabel.TextColor3 = C.Green
    else
        statusLabel.Text = "●  NO VALID TARGET"
        statusLabel.TextColor3 = C.Red
    end
end)

-- REPEATED MOVEMENT
local function setRepeatUI(enabled)
    if enabled then
        repeatButton.Text = movementMode == "WALK"
            and "REPEAT WALK: ON"
            or "REPEAT TP: ON"
        repeatButton.BackgroundColor3 = C.Red

        statusLabel.Text = movementMode == "WALK"
            and "●  AUTO WALK ACTIVE"
            or "●  AUTO TELEPORT ACTIVE"
        statusLabel.TextColor3 = C.BlueDark
    else
        repeatButton.Text = movementMode == "WALK"
            and "REPEAT WALK: OFF"
            or "REPEAT TP: OFF"
        repeatButton.BackgroundColor3 = C.BlueDark

        statusLabel.Text = "●  REPEAT MOVEMENT STOPPED"
        statusLabel.TextColor3 = C.SubText
    end
end

stopRepeatingTeleport = function()
    if not repeatingTeleport then return end

    repeatingTeleport = false
    teleportToken += 1

    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")

    if movementMode == "WALK" and humanoid and root then
        humanoid:MoveTo(root.Position)
    end

    setRepeatUI(false)
end

local function startRepeatingTeleport()
    if repeatingTeleport then return end

    repeatingTeleport = true
    teleportToken += 1

    local myToken = teleportToken

    setRepeatUI(true)

    task.spawn(function()
        while repeatingTeleport and teleportToken == myToken do
            if not getValidMob(selectedMob) then
                selectedMob = nil
                updateSearch()
            end

            if getValidMob(selectedMob) then
                local targetName = selectedMob.Name

                if moveToMob(selectedMob) then
                    statusLabel.Text = (movementMode == "WALK"
                        and "●  WALKING TO: "
                        or "●  MOVING TO: ") .. targetName
                    statusLabel.TextColor3 = C.Green
                else
                    selectedMob = nil
                    updateSearch()
                end
            else
                statusLabel.Text = "●  WAITING FOR MOB"
                statusLabel.TextColor3 = C.BlueDark
            end

            local waitInterval = movementMode == "WALK"
                and math.max(TELEPORT_INTERVAL, 0.25)
                or TELEPORT_INTERVAL
            task.wait(waitInterval)
        end
    end)
end

repeatButton.MouseButton1Click:Connect(function()
    if repeatingTeleport then
        stopRepeatingTeleport()
    else
        startRepeatingTeleport()
    end
end)

-- WINDOW DRAG
header.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then

        dragging = true
        dragStart = input.Position
        startPosition = main.Position

        dragInput =
            input.UserInputType == Enum.UserInputType.Touch
            and input or nil
    end
end)

-- RESIZE
resizeHandle.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then

        resizing = true
        resizeStart = input.Position
        startSize = main.Size

        resizeInput =
            input.UserInputType == Enum.UserInputType.Touch
            and input or nil
    end
end)

-- RESTORE DRAG START
restoreButton.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then

        restoreIsDragging = true
        restoreDidMove = false
        restoreDragStart = input.Position
        restoreOriginalPosition = restoreButton.Position

        restoreTouchInput =
            input.UserInputType == Enum.UserInputType.Touch
            and input or nil
    end
end)

-- CENTRAL INPUT MOVEMENT
UIS.InputChanged:Connect(function(input)
    local mouse =
        input.UserInputType == Enum.UserInputType.MouseMovement

    if sliderDragging
        and (mouse or (sliderInput and input == sliderInput)) then

        updateSlider(input.Position.X)
    end

    if distanceSliderDragging
        and (mouse or (distanceSliderInput and input == distanceSliderInput)) then

        updateDistanceSlider(input.Position.X)
    end

    if dragging
        and (mouse or (dragInput and input == dragInput)) then

        local delta = input.Position - dragStart

        main.Position = UDim2.new(
            startPosition.X.Scale,
            startPosition.X.Offset + delta.X,
            startPosition.Y.Scale,
            startPosition.Y.Offset + delta.Y
        )
    end

    if resizing
        and (mouse or (resizeInput and input == resizeInput)) then

        local delta = input.Position - resizeStart

        local width = math.clamp(
            startSize.X.Offset + delta.X,
            MIN_WIDTH,
            MAX_WIDTH
        )

        local height = math.clamp(
            startSize.Y.Offset + delta.Y,
            MIN_HEIGHT,
            MAX_HEIGHT
        )

        main.Size = UDim2.fromOffset(width, height)
    end

    if restoreIsDragging then
        local isMovement = mouse
            or (restoreTouchInput and input == restoreTouchInput)

        if isMovement then
            local delta = input.Position - restoreDragStart

            if math.abs(delta.X) > 5
                or math.abs(delta.Y) > 5 then

                restoreDidMove = true
            end

            restoreButton.Position = UDim2.new(
                restoreOriginalPosition.X.Scale,
                restoreOriginalPosition.X.Offset + delta.X,
                restoreOriginalPosition.Y.Scale,
                restoreOriginalPosition.Y.Offset + delta.Y
            )
        end
    end
end)

-- MINIMIZE
minimizeButton.MouseButton1Click:Connect(function()
    main.Visible = false
    restoreButton.Visible = true
end)

-- INPUT END
UIS.InputEnded:Connect(function(input)
    local mouseEnd =
        input.UserInputType == Enum.UserInputType.MouseButton1

    local touchEnd =
        input.UserInputType == Enum.UserInputType.Touch

    if mouseEnd or (touchEnd and dragInput == input) then
        dragging = false
        dragInput = nil
    end

    if mouseEnd or (touchEnd and resizeInput == input) then
        resizing = false
        resizeInput = nil
    end

    if mouseEnd or (touchEnd and sliderInput == input) then
        sliderDragging = false
        sliderInput = nil
    end

    if mouseEnd or (touchEnd and distanceSliderInput == input) then
        distanceSliderDragging = false
        distanceSliderInput = nil
    end

    if restoreIsDragging then
        local restoreEnd = mouseEnd
            or (touchEnd and restoreTouchInput == input)

        if restoreEnd then
            restoreIsDragging = false

            if not restoreDidMove then
                main.Visible = true
                restoreButton.Visible = false
            end

            restoreTouchInput = nil
        end
    end
end)

-- INITIAL
refreshPositionControls()
applyBodyAngle()
updateSearch()

intervalValue.Text = string.format(
    "%.2f sec",
    TELEPORT_INTERVAL
)

statusLabel.Text = "●  READY"
resultLabel.Text = "Search results: waiting..."

print("[BLUE MOB FINDER] Down/Normal position modes, height/distance control, Blacklist, and Dual Movement Loaded.")