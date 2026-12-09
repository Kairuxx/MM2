local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Input = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer
assert(player, "Run this on the client")
local playerGui = player:WaitForChild("PlayerGui")
local previous = playerGui:FindFirstChild("CoinCollector")
if previous then previous:Destroy() end

local alive, enabled = true, false
local settings = {
    mode = "walk", height = "normal", speed = 16,
    resetOnFull = false, antiAfk = false,
}
local offsets = {under = -2, normal = 0, up = 2}
local activeTween
local connections = {}
local BAG_CAPACITY = 40
local TELEPORT_COOLDOWN = 2
local roundAllowed = false
local roundMessage = "waiting for round HUD"
local roundCharacter
local visited = setmetatable({}, {__mode = "k"})
local configFile = "KAIRUXConfigs.json"
local persistent = type(readfile) == "function" and type(writefile) == "function"
local storage = {
    selected = "default", autoload = false, autosave = false, autoclose = false,
    configs = {}, logo = {0, 20, 0.5, -24},
}
if persistent then
    local ok, data = pcall(function()
        return HttpService:JSONDecode(readfile(configFile))
    end)
    if ok and type(data) == "table" and type(data.configs) == "table" then
        storage.configs = data.configs
        storage.selected = type(data.selected) == "string" and data.selected or "default"
        storage.autoload = data.autoload == true
        storage.autosave = data.autosave == true
        storage.autoclose = data.autoclose == true
        if type(data.logo) == "table" then storage.logo = data.logo end
    end
end

local function persist()
    if not persistent then return false, "readfile/writefile unavailable" end
    local ok, err = pcall(function()
        local encoded = HttpService:JSONEncode(storage)
        writefile(configFile, encoded)
        assert(readfile(configFile) == encoded, "File verification failed")
    end)
    if not ok then warn("KAIRUX save failed:", err) end
    return ok, err
end

local function create(class, properties, parent)
    local object = Instance.new(class)
    for key, value in properties do object[key] = value end
    if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then
        object.FontFace = Font.new(
            "rbxasset://fonts/families/BuilderSans.json",
            properties.Font == Enum.Font.GothamBold and Enum.FontWeight.SemiBold or Enum.FontWeight.Medium,
            Enum.FontStyle.Normal
        )
    end
    object.Parent = parent
    return object
end
local function round(object, radius)
    create("UICorner", {CornerRadius = UDim.new(0, radius or 9)}, object)
end
local theme = {
    background = Color3.fromRGB(15, 16, 24),
    surface = Color3.fromRGB(24, 25, 38),
    control = Color3.fromRGB(37, 37, 55),
    accent = Color3.fromRGB(146, 104, 255),
    pink = Color3.fromRGB(242, 110, 172),
    muted = Color3.fromRGB(148, 151, 177),
}
local function stroke(object, color, transparency)
    return create("UIStroke", {
        Color = color, Thickness = 1, Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, object)
end
local function gradient(object, first, last, rotation)
    return create("UIGradient", {
        Color = ColorSequence.new(first, last), Rotation = rotation or 0,
    }, object)
end
local function animate(object, properties)
    TweenService:Create(object, TweenInfo.new(0.18, Enum.EasingStyle.Quad,
        Enum.EasingDirection.Out), properties):Play()
end
local function label(parent, value, position, size)
    return create("TextLabel", {
        Position = position, Size = size, BackgroundTransparency = 1,
        Text = value, TextColor3 = Color3.fromRGB(230, 232, 245),
        TextSize = 13, Font = Enum.Font.Gotham,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
end
local function button(parent, value, position, size)
    local object = create("TextButton", {
        Position = position, Size = size,
        BackgroundColor3 = theme.control, BorderSizePixel = 0,
        Text = value, TextColor3 = Color3.new(1, 1, 1), TextSize = 12,
        Font = Enum.Font.GothamBold, AutoButtonColor = false,
    }, parent)
    round(object)
    local outline = stroke(object, theme.accent, 0.9)
    object.MouseEnter:Connect(function()
        animate(outline, {Transparency = 0.2})
    end)
    object.MouseLeave:Connect(function()
        animate(outline, {Transparency = 0.9})
    end)
    return object
end
local function switchControl(parent)
    local control = button(parent, "", UDim2.new(1, -54, 0.5, -11), UDim2.fromOffset(38, 22))
    round(control, 11)
    control.BackgroundColor3 = Color3.fromRGB(66, 59, 78)
    local knob = create("Frame", {
        Name = "Knob", Position = UDim2.fromOffset(3, 3), Size = UDim2.fromOffset(16, 16),
        BackgroundColor3 = Color3.fromRGB(162, 154, 172), BorderSizePixel = 0,
    }, control)
    round(knob, 8)
    return control
end
local function renderSwitch(control, on)
    control.Text = ""
    animate(control, {BackgroundColor3 = on
        and Color3.fromRGB(45, 141, 105) or Color3.fromRGB(66, 59, 78)})
    animate(control.Knob, {
        Position = UDim2.fromOffset(on and 19 or 3, 3),
        BackgroundColor3 = on and Color3.fromRGB(221, 255, 239) or Color3.fromRGB(162, 154, 172),
    })
end
local gui = create("ScreenGui", {
    Name = "CoinCollector", ResetOnSpawn = false, DisplayOrder = 10000,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)
local panel = create("CanvasGroup", {
    Size = UDim2.fromOffset(600, 460), AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    BackgroundColor3 = theme.background, BorderSizePixel = 0,
    Visible = false, ClipsDescendants = true,
    GroupColor3 = Color3.new(1, 1, 1), GroupTransparency = 0,
}, gui)
round(panel, 20)
stroke(panel, Color3.fromRGB(189, 118, 155), 0.5)
-- A UIGradient on a CanvasGroup tints its entire rendered contents, not just its background.
-- Keep the composited window untinted so labels, controls and artwork retain their colors.
local panelScale = create("UIScale", {Scale = 1}, panel)
local backgroundImage = create("ImageLabel", {
    Name = "Artwork", Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1, Image = "", ScaleType = Enum.ScaleType.Crop,
    ZIndex = 0,
}, panel)
round(backgroundImage, 20)
local readabilityShade = create("Frame", {
    Name = "ReadabilityShade", Size = UDim2.fromScale(1, 1),
    BackgroundColor3 = Color3.fromRGB(17, 9, 23),
    BackgroundTransparency = 0.6, BorderSizePixel = 0,
}, backgroundImage)
round(readabilityShade, 20)
local headerTint = create("Frame", {
    Position = UDim2.new(), Size = UDim2.new(1, 0, 0, 52),
    BackgroundColor3 = Color3.fromRGB(23, 13, 30), BackgroundTransparency = 0.6,
    BorderSizePixel = 0,
}, backgroundImage)
round(headerTint, 20)
local accentLine = create("Frame", {
    Position = UDim2.new(0, 20, 0, 0), Size = UDim2.new(1, -40, 0, 2),
    BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
}, panel)
accentLine.Visible = false
gradient(accentLine, theme.accent, theme.pink)
local header = create("Frame", {
    Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1, Active = true,
}, panel)
local brand = button(header, "K", UDim2.fromOffset(16, 13), UDim2.fromOffset(26, 26))
brand.Active = false
brand.TextSize = 21
brand.BackgroundColor3 = Color3.new(1, 1, 1)
gradient(brand, theme.accent, theme.pink, 40)
local title = label(header, "KAIRUX - Murder Mystery 2",
    UDim2.fromOffset(53, 9), UDim2.fromOffset(225, 20))
title.Font, title.TextSize = Enum.Font.GothamBold, 13
title.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
local subtitle = label(header, "PERSONAL WORKSPACE",
    UDim2.fromOffset(53, 29), UDim2.fromOffset(180, 13))
subtitle.TextSize, subtitle.TextColor3 = 9, Color3.fromRGB(197, 182, 201)
local releaseBadge = label(header, "RELEASE", UDim2.fromOffset(290, 14), UDim2.fromOffset(66, 23))
-- Follow the actual rendered title width rather than a fixed oversized label.
local function alignReleaseBadge()
    releaseBadge.Position = UDim2.fromOffset(53 + math.ceil(title.TextBounds.X) + 8, 13)
end
table.insert(connections, title:GetPropertyChangedSignal("TextBounds"):Connect(alignReleaseBadge))
alignReleaseBadge()
releaseBadge.BackgroundTransparency = 0.55
releaseBadge.BackgroundColor3 = Color3.fromRGB(119, 69, 105)
releaseBadge.TextXAlignment = Enum.TextXAlignment.Center
releaseBadge.TextSize = 10
releaseBadge.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
round(releaseBadge, 7)
stroke(releaseBadge, Color3.fromRGB(238, 179, 212), 0.75)
local minimize = button(header, "−", UDim2.new(1, -80, 0, 13), UDim2.fromOffset(26, 26))
local close = button(header, "×", UDim2.new(1, -43, 0, 13), UDim2.fromOffset(26, 26))
minimize.Size, close.Size = UDim2.fromOffset(34, 34), UDim2.fromOffset(34, 34)
minimize.Position, close.Position = UDim2.new(1, -82, 0, 9), UDim2.new(1, -43, 0, 9)
minimize.TextSize, close.TextSize = 26, 26
minimize.BackgroundTransparency, close.BackgroundTransparency = 1, 1
create("Frame", {
    Position = UDim2.new(0, 0, 0, 51), Size = UDim2.new(1, 0, 0, 1),
    BackgroundColor3 = Color3.fromRGB(213, 155, 180), BackgroundTransparency = 0.85,
    BorderSizePixel = 0,
}, panel)
local sidebar = create("Frame", {
    Position = UDim2.fromOffset(0, 52), Size = UDim2.new(0, 180, 1, -52),
    BackgroundColor3 = Color3.fromRGB(33, 18, 34), BackgroundTransparency = 0.6, BorderSizePixel = 0,
}, panel)
create("Frame", {
    Position = UDim2.new(1, -1, 0, 0), Size = UDim2.new(0, 1, 1, 0),
    BackgroundColor3 = Color3.fromRGB(213, 155, 180), BackgroundTransparency = 0.85,
    BorderSizePixel = 0,
}, sidebar)
round(sidebar, 20)
local navigationLabel = label(sidebar, "WORKSPACE",
    UDim2.fromOffset(22, 12), UDim2.fromOffset(150, 16))
navigationLabel.TextSize, navigationLabel.TextColor3 = 9, Color3.fromRGB(197, 182, 201)
local farmTab = button(sidebar, "Farm", UDim2.fromOffset(9, 36), UDim2.fromOffset(162, 38))
local configTab = button(sidebar, "Settings", UDim2.fromOffset(9, 80), UDim2.fromOffset(162, 38))
local playerTab = button(sidebar, "Player", UDim2.fromOffset(9, 124), UDim2.fromOffset(162, 38))
for _, tab in {farmTab, configTab, playerTab} do
    tab.TextXAlignment = Enum.TextXAlignment.Left
    create("UIPadding", {PaddingLeft = UDim.new(0, 42)}, tab)
    tab.BackgroundTransparency = 1
    tab:FindFirstChildOfClass("UIStroke").Enabled = false
end
local function navigationIcon(parent, kind)
    local holder = create("Frame", {
        Position = UDim2.new(0, -29, 0.5, -10),
        Size = UDim2.fromOffset(20, 20), BackgroundTransparency = 1,
    }, parent)
    if kind == "coins" then
        for index = 1, 2 do
            local coin = create("Frame", {
                Position = UDim2.fromOffset((index - 1) * 5, (index - 1) * 5),
                Size = UDim2.fromOffset(14, 14),
                BackgroundColor3 = Color3.fromRGB(63, 40, 66), BackgroundTransparency = 0.6, BorderSizePixel = 0,
            }, holder)
            round(coin, 7)
            stroke(coin, Color3.fromRGB(194, 172, 209), 0.1)
            create("Frame", {
                Position = UDim2.fromOffset(6, 4), Size = UDim2.fromOffset(2, 6),
                BackgroundColor3 = Color3.fromRGB(194, 172, 209), BorderSizePixel = 0,
            }, coin)
        end
    else
        for index = 0, 7 do
            local angle = math.rad(index * 45)
            create("Frame", {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.fromOffset(10 + math.sin(angle) * 8, 10 + math.cos(angle) * 8),
                Size = UDim2.fromOffset(4, 5), Rotation = -index * 45,
                BackgroundColor3 = Color3.fromRGB(194, 172, 209), BorderSizePixel = 0,
            }, holder)
        end
        local ring = create("Frame", {
            Position = UDim2.fromOffset(3, 3), Size = UDim2.fromOffset(14, 14),
            BackgroundColor3 = Color3.fromRGB(194, 172, 209), BorderSizePixel = 0,
        }, holder)
        round(ring, 7)
        local center = create("Frame", {
            Position = UDim2.fromOffset(7, 7), Size = UDim2.fromOffset(6, 6),
            BackgroundColor3 = theme.surface, BorderSizePixel = 0,
        }, holder)
        round(center, 3)
    end
end
navigationIcon(farmTab, "coins")
navigationIcon(configTab, "settings")
local tabIndicator = create("Frame", {
    Position = UDim2.fromOffset(13, 68), Size = UDim2.fromOffset(3, 18),
    BackgroundColor3 = theme.pink, BorderSizePixel = 0, ZIndex = 3,
}, sidebar)
round(tabIndicator, 2)
create("Frame", {
    Position = UDim2.new(0, 13, 1, -83), Size = UDim2.new(1, -26, 0, 1),
    BackgroundColor3 = Color3.fromRGB(213, 155, 180), BackgroundTransparency = 0.8, BorderSizePixel = 0,
}, sidebar)
local profile = create("ImageLabel", {
    Position = UDim2.new(0, 21, 1, -62), Size = UDim2.fromOffset(35, 35),
    BackgroundColor3 = Color3.fromRGB(55, 43, 56), BorderSizePixel = 0,
}, sidebar)
round(profile, 21)
stroke(profile, theme.accent, 0.15)
local accountBadge = label(sidebar, "LOCAL ACCOUNT",
    UDim2.new(0, 65, 1, -116), UDim2.fromOffset(108, 30))
accountBadge.Visible = false
local displayName = label(sidebar, player.DisplayName,
    UDim2.new(0, 62, 1, -73), UDim2.fromOffset(108, 36))
displayName.Font = Enum.Font.GothamBold
displayName.TextWrapped = true
displayName.TextSize = 12
local username = label(sidebar, "@" .. player.Name,
    UDim2.new(0, 62, 1, -38), UDim2.fromOffset(108, 30))
username.TextWrapped = true
username.TextSize = 11
username.TextColor3 = theme.muted
local pageHeading = label(panel, "Farm",
    UDim2.fromOffset(196, 63), UDim2.new(1, -212, 0, 24))
pageHeading.Font, pageHeading.TextSize = Enum.Font.GothamBold, 18
local status = label(panel, "idle",
    UDim2.fromOffset(207, 91), UDim2.new(1, -225, 0, 17))
status.TextSize, status.TextColor3 = 11, theme.muted
status.TextTruncate = Enum.TextTruncate.AtEnd
local statusDot = create("Frame", {
    Position = UDim2.fromOffset(196, 97), Size = UDim2.fromOffset(5, 5),
    BackgroundColor3 = theme.accent, BorderSizePixel = 0,
}, panel)
round(statusDot, 3)
local workspaceCaption = label(panel, "YOUR WORKSPACE",
    UDim2.new(1, -160, 0, 118), UDim2.fromOffset(130, 14))
workspaceCaption.TextXAlignment = Enum.TextXAlignment.Right
workspaceCaption.Visible = false
workspaceCaption.TextSize, workspaceCaption.TextColor3 = 9, Color3.fromRGB(197, 182, 201)
local footerCaption = label(panel, "KAIRUX",
    UDim2.new(0, 196, 1, -19), UDim2.fromOffset(360, 14))
footerCaption.TextSize, footerCaption.TextColor3 = 9, Color3.fromRGB(197, 182, 201)
local function page()
    local object = create("ScrollingFrame", {
        Position = UDim2.fromOffset(194, 119), Size = UDim2.new(1, -208, 1, -145),
        BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4,
        ScrollBarImageColor3 = theme.accent,
        AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Visible = false,
    }, panel)
    create("UIListLayout", {
        Padding = UDim.new(0, 7), SortOrder = Enum.SortOrder.LayoutOrder,
    }, object)
    return object
end
local farmPage, configPage, playerPage = page(), page(), page()
local configHeading = label(configPage, "CONFIGURATIONS",
    UDim2.new(), UDim2.new(1, -6, 0, 24))
configHeading.LayoutOrder = 0
configHeading.TextSize, configHeading.TextColor3 = 10, theme.muted
local function row(parent, name)
    local frame = create("Frame", {
        LayoutOrder = #parent:GetChildren(), Size = UDim2.new(1, -6, 0, 58),
        BackgroundColor3 = Color3.fromRGB(45, 28, 45), BackgroundTransparency = 0.3, BorderSizePixel = 0,
    }, parent)
    round(frame, 11)
    stroke(frame, Color3.fromRGB(221, 162, 195), 0.8)
    if name then
        local caption = label(frame, name, UDim2.fromOffset(12, 0), UDim2.new(1, -190, 1, 0))
        caption.TextSize = 12
        caption.TextWrapped = true
    end
    return frame
end
local function field(parent, name, value)
    local object = create("TextBox", {
        Position = UDim2.new(1, -176, 0.5, -17), Size = UDim2.fromOffset(160, 34),
        BackgroundColor3 = Color3.fromRGB(81, 53, 74), BackgroundTransparency = 0.3, BorderSizePixel = 0,
        ClearTextOnFocus = false, Text = value, TextColor3 = Color3.new(1, 1, 1),
        TextSize = 12, Font = Enum.Font.Gotham,
    }, row(parent, name))
    round(object)
    local outline = stroke(object, theme.accent, 0.85)
    object.Focused:Connect(function() animate(outline, {Transparency = 0}) end)
    object.FocusLost:Connect(function() animate(outline, {Transparency = 0.85}) end)
    return object
end
local function characterParts()
    local character = player.Character
    return character,
        character and character:FindFirstChildOfClass("Humanoid"),
        character and character:FindFirstChild("HumanoidRootPart")
end
local pickupPose
local function restorePickupPose()
    if not pickupPose then return end
    local saved = pickupPose
    pickupPose = nil
    if saved.root.Parent and saved.humanoid.Parent then
        local parameters = RaycastParams.new()
        parameters.FilterType = Enum.RaycastFilterType.Exclude
        parameters.FilterDescendantsInstances = {saved.root.Parent}
        parameters.RespectCanCollide = true
        local floor = workspace:Raycast(saved.root.Position + Vector3.new(0, 8, 0),
            Vector3.new(0, -16, 0), parameters)
        if floor then
            local leg = saved.root.Parent:FindFirstChild("Left Leg")
            local clearance = saved.humanoid.HipHeight + saved.root.Size.Y / 2
                + (saved.humanoid.RigType == Enum.HumanoidRigType.R6 and leg and leg.Size.Y or 0)
            local safeY = floor.Position.Y + clearance + 0.15
            if saved.root.Position.Y < safeY then
                saved.root.CFrame = CFrame.new(saved.root.Position.X, safeY, saved.root.Position.Z)
            end
        end
    end
    for part, collision in saved.collisions do
        if part.Parent then part.CanCollide = collision end
    end
    if saved.root.Parent then
        local position = saved.root.Position
        saved.root.CFrame = CFrame.new(position) * CFrame.Angles(0, saved.yaw, 0)
        saved.root.AssemblyLinearVelocity = Vector3.zero
        saved.root.AssemblyAngularVelocity = Vector3.zero
        saved.root.Anchored = saved.anchored
    end
    if saved.humanoid.Parent then
        saved.humanoid.AutoRotate = saved.autoRotate
        saved.humanoid.PlatformStand = saved.platformStand
    end
end
local function setPickupPose(character, humanoid, root)
    if settings.height == "normal" then restorePickupPose(); return end
    if pickupPose and pickupPose.root ~= root then restorePickupPose() end
    if not pickupPose then
        local _, yaw = root.CFrame:ToOrientation()
        pickupPose = {
            root = root, humanoid = humanoid, yaw = yaw,
            anchored = root.Anchored, autoRotate = humanoid.AutoRotate,
            platformStand = humanoid.PlatformStand, collisions = {},
        }
    end
    for _, part in character:GetDescendants() do
        if part:IsA("BasePart") then
            if pickupPose.collisions[part] == nil then
                pickupPose.collisions[part] = part.CanCollide
            end
            part.CanCollide = false
        end
    end
    humanoid.AutoRotate = false
    humanoid.PlatformStand = true
    root.Anchored = true
end
local function cancelMovement()
    if activeTween then activeTween:Cancel(); activeTween = nil end
    restorePickupPose()
    local _, humanoid, root = characterParts()
    if humanoid and root then humanoid:MoveTo(root.Position) end
end
local hudCandidates = {}
local lastHudScan = -math.huge
local function roundClockSeconds(object)
    local content = object.Text:gsub("<.->", ""):lower():match("^%s*(.-)%s*$")
    local minutes, seconds = content:match("^(%d+)%s*m%s*(%d+)%s*s$")
    if not minutes then
        local path = object:GetFullName():lower()
        if path:find("timer", 1, true) or path:find("round", 1, true) then
            minutes, seconds = content:match("^(%d+):(%d%d)$")
        end
    end
    if not minutes then return nil end
    minutes, seconds = tonumber(minutes), tonumber(seconds)
    local total = minutes * 60 + seconds
    if seconds >= 60 or total > 600 then return nil end
    return total
end
local function visibleInPlayerGui(object)
    if not object:IsDescendantOf(playerGui) then return false end
    local current = object
    while current and current ~= playerGui do
        if current:IsA("GuiObject") and not current.Visible then return false end
        if current:IsA("ScreenGui") and not current.Enabled then return false end
        current = current.Parent
    end
    return true
end
local function roundHudVisible()
    if os.clock() - lastHudScan >= 1 then
        lastHudScan = os.clock()
        table.clear(hudCandidates)
        for _, object in playerGui:GetDescendants() do
            if not object:IsDescendantOf(gui)
                and (object:IsA("TextLabel") or object:IsA("TextButton")) then
                local content = object.Text:gsub("<.->", ""):lower()
                local name = object.Name:lower():gsub("[%s_]", "")
                if content:find("survival xp", 1, true)
                    or name:find("survivalxp", 1, true) then
                    table.insert(hudCandidates, {object = object, kind = "survival"})
                elseif roundClockSeconds(object) ~= nil then
                    table.insert(hudCandidates, {object = object, kind = "clock"})
                end
            end
        end
    end
    local known, visible = false, false
    for _, candidate in hudCandidates do
        local object = candidate.object
        if object:IsDescendantOf(playerGui) then
            known = true
            if visibleInPlayerGui(object) then
                if candidate.kind == "survival" then
                    visible = true
                else
                    local seconds = roundClockSeconds(object)
                    if seconds and seconds > 0 then visible = true end
                end
            end
        end
    end
    return known, visible
end
-- Round HUD detection does not require a manually captured lobby position.
task.spawn(function()
    while alive do
        local character, humanoid, root = characterParts()
        local hudKnown, hudVisible = roundHudVisible()
        local wasAllowed = roundAllowed
        roundAllowed = false

        if character ~= roundCharacter then
            roundCharacter = character
        end

        if not root or not humanoid or humanoid.Health <= 0 then
            roundMessage = "dead: waiting for next round"
        elseif not hudVisible then
            roundMessage = hudKnown and "waiting for active round timer"
                or "waiting for round HUD"
        else
            roundAllowed = true
            roundMessage = "round active"
        end

        if wasAllowed and not roundAllowed then
            cancelMovement()
        end
        task.wait(0.1)
    end
end)
local toggle = switchControl(row(farmPage, "Collection"))
local function renderToggle()
    renderSwitch(toggle, enabled)
end
local function snapshot()
    return {
        mode = settings.mode, height = settings.height, speed = settings.speed,
        enabled = enabled, resetOnFull = settings.resetOnFull,
        antiAfk = settings.antiAfk,
    }
end
local function saveCurrent()
    if not storage.selected then return false, "No config selected" end
    storage.configs[storage.selected] = snapshot()
    return persist()
end
local function changed()
    if storage.autosave then
        local ok, err = saveCurrent()
        if not ok then status.Text = "save failed: " .. tostring(err) end
    end
end
local renders = {}
local openSelection
local function selection(name, key, options)
    local container = row(farmPage, name)
    local control = button(container, "", UDim2.new(1, -176, 0, 12), UDim2.fromOffset(160, 34))
    control.BackgroundColor3 = Color3.fromRGB(81, 53, 74)
    control.BackgroundTransparency = 0.3
    local function render()
        local value = settings[key]
        control.Text = value:sub(1, 1):upper() .. value:sub(2)
    end
    local arrow = label(control, "v", UDim2.new(1, -22, 0, 0), UDim2.new(0, 14, 1, 0))
    arrow.TextSize = 10
    local list = create("Frame", {
        Position = UDim2.new(1, -176, 0, 52), Size = UDim2.fromOffset(160, 114),
        BackgroundColor3 = Color3.fromRGB(43, 29, 45), BorderSizePixel = 0,
        Visible = false,
    }, container)
    round(list, 9)
    local function close()
        list.Visible = false
        container.Size = UDim2.new(1, -6, 0, 58)
        if openSelection == close then openSelection = nil end
    end
    for index, option in options do
        local item = button(list, option:sub(1, 1):upper() .. option:sub(2),
            UDim2.fromOffset(4, 4 + (index - 1) * 36), UDim2.new(1, -8, 0, 34))
        item.Activated:Connect(function()
            cancelMovement()
            settings[key] = option
            render()
            close()
            changed()
        end)
    end
    control.Activated:Connect(function()
        if list.Visible then close(); return end
        if openSelection then openSelection() end
        openSelection = close
        container.Size = UDim2.new(1, -6, 0, 174)
        list.Visible = true
    end)
    table.insert(renders, render)
    render()
end
selection("Movement", "mode", {"walk", "tween", "teleport"})
selection("Pickup position", "height", {"under", "normal", "up"})
local speedBox = field(farmPage, "Tween speed", "16")
speedBox.Position = UDim2.new(1, -54, 0.5, -15)
speedBox.Size = UDim2.fromOffset(38, 30)
local speedTrack = button(speedBox.Parent, "", UDim2.new(1, -183, 0.5, -12), UDim2.fromOffset(112, 24))
speedTrack.BackgroundTransparency = 1
speedTrack:FindFirstChildOfClass("UIStroke").Enabled = false
local track = create("Frame", {
    Position = UDim2.new(0, 0, 0.5, -2), Size = UDim2.new(1, 0, 0, 4),
    BackgroundColor3 = Color3.fromRGB(71, 56, 77), BorderSizePixel = 0,
}, speedTrack)
round(track, 3)
local fill = create("Frame", {Size = UDim2.fromScale(0, 1),
    BackgroundColor3 = theme.accent, BorderSizePixel = 0}, track)
round(fill, 3)
gradient(fill, theme.accent, theme.pink)
local speedKnob = create("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(10, 10),
    BackgroundColor3 = Color3.fromRGB(223, 202, 255), BorderSizePixel = 0,
}, track)
round(speedKnob, 5)
local function renderSpeed()
    local fraction = (settings.speed - 1) / 59
    fill.Size = UDim2.fromScale(fraction, 1)
    speedKnob.Position = UDim2.fromScale(fraction, 0.5)
    speedBox.Text = tostring(settings.speed)
end
table.insert(renders, renderSpeed)
renderSpeed()
local sliding = false
local function slideAt(x)
    settings.speed = math.floor(1 + math.clamp((x - speedTrack.AbsolutePosition.X)
        / math.max(speedTrack.AbsoluteSize.X, 1), 0, 1) * 59 + 0.5)
    renderSpeed()
    cancelMovement()
end
speedTrack.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        sliding = input
        slideAt(input.Position.X)
    end
end)
table.insert(connections, Input.InputChanged:Connect(function(input)
    if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input == sliding) then
        slideAt(input.Position.X)
    end
end))
table.insert(connections, Input.InputEnded:Connect(function(input)
    if sliding and (input == sliding or input.UserInputType == Enum.UserInputType.MouseButton1) then
        sliding = false
        changed()
    end
end))
local resetBagControl = switchControl(row(farmPage, "Reset character when full bag"))
local function renderBagSettings()
    renderSwitch(resetBagControl, settings.resetOnFull)
end
table.insert(renders, renderBagSettings)
resetBagControl.Activated:Connect(function()
    settings.resetOnFull = not settings.resetOnFull
    renderBagSettings()
    changed()
    if settings.resetOnFull then
        status.Text = "reset at 40 coins; checking bag HUD"
    end
end)
local nameBox = field(configPage, "config name", storage.selected)
local selectedButton = button(row(configPage, "selected config"), storage.selected,
    UDim2.new(1, -176, 0.5, -17), UDim2.fromOffset(160, 34))
selectedButton.BackgroundColor3 = Color3.fromRGB(81, 53, 74)
selectedButton.BackgroundTransparency = 0.3
local playerNotice = label(row(playerPage), "Invisibility requires game-server support.",
    UDim2.fromOffset(15, 0), UDim2.new(1, -30, 1, 0))
playerNotice.TextWrapped = true
local function apply(config)
    if type(config) ~= "table" then return false end
    cancelMovement()
    if table.find({"walk", "tween", "teleport"}, config.mode) then settings.mode = config.mode end
    if offsets[config.height] ~= nil then settings.height = config.height end
    local speed = tonumber(config.speed)
    if not speed or speed ~= speed then speed = 16 end
    settings.speed = math.clamp(speed, 1, 60)
    settings.resetOnFull = config.resetOnFull == true
    settings.antiAfk = config.antiAfk == true
    enabled = config.enabled == true
    speedBox.Text = tostring(settings.speed)
    for _, render in renders do render() end
    renderToggle()
    return true
end
local function names()
    local result = {}
    for name in storage.configs do
        if type(name) == "string" then table.insert(result, name) end
    end
    table.sort(result)
    return result
end
selectedButton.Activated:Connect(function()
    local list = names()
    if #list == 0 then status.Text = "save a config first"; return end
    storage.selected = list[(table.find(list, storage.selected) or 0) % #list + 1]
    selectedButton.Text = storage.selected
    nameBox.Text = storage.selected
    persist()
end)
local function configToggle(name, key)
    local control = switchControl(row(configPage, name))
    local function render()
        renderSwitch(control, storage[key])
    end
    control.Activated:Connect(function()
        storage[key] = not storage[key]
        local ok, err
        if key == "autosave" and storage.autosave then
            ok, err = saveCurrent()
        else
            ok, err = persist()
        end
        if not ok then status.Text = "save failed: " .. tostring(err) end
        render()
    end)
    render()
end
configToggle("auto load config", "autoload")
configToggle("auto save config", "autosave")
configToggle("auto close load bar", "autoclose")
local antiAfkControl = switchControl(row(configPage, "ANTI-AFK"))
local function renderAntiAfk()
    renderSwitch(antiAfkControl, settings.antiAfk)
end
table.insert(renders, renderAntiAfk)
antiAfkControl.Activated:Connect(function()
    settings.antiAfk = not settings.antiAfk
    renderAntiAfk()
    changed()
end)
renderAntiAfk()
table.insert(connections, player.Idled:Connect(function()
    if not alive or not settings.antiAfk then return end
    local ok, err = pcall(function()
        local virtualUser = game:GetService("VirtualUser")
        virtualUser:CaptureController()
        virtualUser:ClickButton2(Vector2.new(0, 0))
    end)
    if not ok and alive then
        status.Text = "anti-afk unavailable in this environment"
        warn("KAIRUX anti-afk:", err)
    end
end))
local function action(name, callback)
    local frame = row(configPage)
    local control = button(frame, name, UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1))
    control.BackgroundTransparency = 1
    control.TextXAlignment = Enum.TextXAlignment.Left
    control.TextSize = 13
    control:FindFirstChildOfClass("UIStroke").Enabled = false
    control.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.SemiBold)
    create("UIPadding", {
        PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 44),
    }, control)

    local symbols = {
        ["Save Config"] = "+",
        ["Load Selected Config"] = "↓",
        ["Delete Selected Config"] = "×",
        ["Refresh Config List"] = "↻",
    }
    local icon = label(frame, symbols[name] or "›",
        UDim2.new(1, -34, 0.5, -12), UDim2.fromOffset(24, 24))
    icon.TextColor3 = theme.pink
    icon.TextSize = 24
    icon.TextXAlignment = Enum.TextXAlignment.Center
    icon.Font = Enum.Font.Gotham
    control.MouseEnter:Connect(function()
        animate(icon, {TextColor3 = Color3.fromRGB(255, 194, 224)})
    end)
    control.MouseLeave:Connect(function()
        animate(icon, {TextColor3 = theme.pink})
    end)
    control.Activated:Connect(callback)
end
action("Save Config", function()
    local name = nameBox.Text:match("^%s*(.-)%s*$"):sub(1, 48)
    if name == "" then status.Text = "enter a config name"; return end
    storage.selected = name
    nameBox.Text = name
    selectedButton.Text = name
    local ok, err = saveCurrent()
    status.Text = ok and "config saved and verified" or "save failed: " .. tostring(err)
end)
action("Load Selected Config", function()
    status.Text = apply(storage.configs[storage.selected]) and "config loaded" or "select a saved config first"
end)
action("Delete Selected Config", function()
    if storage.selected then storage.configs[storage.selected] = nil end
    storage.selected = names()[1]
    selectedButton.Text = storage.selected or "--"
    nameBox.Text = storage.selected or ""
    local ok, err = persist()
    status.Text = ok and "config deleted" or "save failed: " .. tostring(err)
end)
action("Refresh Config List", function()
    selectedButton.Text = storage.selected or "--"
    status.Text = tostring(#names()) .. " configs; click selection to cycle"
end)
action("Print Stat Diagnostics", function()
    local terms = {"coin", "cash", "bag", "xp", "experience", "role", "level", "prestige"}
    local count = 0
    local function relevant(path)
        path = path:lower()
        for _, term in terms do
            if path:find(term, 1, true) then return true end
        end
        return false
    end
    print("KAIRUX STAT DIAGNOSTICS BEGIN")
    for name, value in player:GetAttributes() do
        if relevant(name) then print("Player attribute", name, tostring(value)) end
    end
    for _, object in player:GetDescendants() do
        if object:IsDescendantOf(gui) then continue end
        local path = object:GetFullName()
        if relevant(path) then
            if object:IsA("TextLabel") or object:IsA("TextButton") then
                local content = object.Text:gsub("<.->", ""):sub(1, 100)
                print("HUD", path, "value=" .. content,
                    "visible=" .. tostring(visibleInPlayerGui(object)))
                count += 1
            elseif object:IsA("IntValue") or object:IsA("NumberValue")
                or object:IsA("StringValue") then
                print("VALUE", path, tostring(object.Value):sub(1, 100))
                count += 1
            end
        end
        if count >= 60 then
            print("Output capped at 60 matches")
            break
        end
    end
    print("KAIRUX STAT DIAGNOSTICS END")
    status.Text = "stat paths printed: open F9 console"
end)
speedBox.FocusLost:Connect(function()
    local speed = tonumber(speedBox.Text)
    if not speed or speed ~= speed then speed = 16 end
    settings.speed = math.clamp(speed, 1, 60)
    renderSpeed()
    cancelMovement()
    changed()
end)
toggle.Activated:Connect(function()
    enabled = not enabled
    cancelMovement()
    renderToggle()
    status.Text = enabled and "searching for coins" or "idle"
    changed()
end)
local function showPage(name)
    if openSelection then openSelection() end
    farmPage.Visible, configPage.Visible = name == "Farm", name == "Settings"
    playerPage.Visible = name == "Player"
    pageHeading.Text = name
    animate(farmTab, {BackgroundColor3 = Color3.fromRGB(119, 72, 121),
        BackgroundTransparency = name == "Farm" and 0.5 or 1})
    animate(configTab, {BackgroundColor3 = Color3.fromRGB(119, 72, 121),
        BackgroundTransparency = name == "Settings" and 0.5 or 1})
    animate(playerTab, {BackgroundColor3 = Color3.fromRGB(119, 72, 121),
        BackgroundTransparency = name == "Player" and 0.5 or 1})
    animate(tabIndicator, {Position = UDim2.fromOffset(9,
        name == "Farm" and 46 or name == "Settings" and 90 or 134)})
end
farmTab.Activated:Connect(function() showPage("Farm") end)
configTab.Activated:Connect(function() showPage("Settings") end)
playerTab.Activated:Connect(function() showPage("Player") end)
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local position = storage.logo
if not (finite(position[1]) and finite(position[2]) and finite(position[3]) and finite(position[4])) then
    position = {0, 20, 0.5, -24}
end
local reopen = button(gui, "K", UDim2.new(unpack(position)), UDim2.fromOffset(48, 48))
reopen.Name, reopen.ZIndex, reopen.TextSize = "ReopenLogo", 100, 24
reopen.BackgroundColor3 = Color3.new(1, 1, 1)
gradient(reopen, theme.accent, theme.pink, 40)
round(reopen, 24)
local starting = true
local menuTween, menuRevision = nil, 0
local function syncMenu() reopen.Visible = not starting and not panel.Visible end
local function setMenuVisible(visible)
    menuRevision += 1
    local revision = menuRevision
    if menuTween then menuTween:Cancel() end
    if visible then
        if not panel.Visible then
            panel.Size = UDim2.fromOffset(570, 437)
            panel.GroupTransparency = 1
        end
        panel.Visible = true
    end
    menuTween = TweenService:Create(panel,
        TweenInfo.new(visible and 0.28 or 0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
        {Size = visible and UDim2.fromOffset(600, 460) or UDim2.fromOffset(570, 437),
            GroupTransparency = visible and 0 or 1})
    menuTween.Completed:Once(function(state)
        if revision ~= menuRevision or state ~= Enum.PlaybackState.Completed then return end
        if not visible then
            panel.Visible = false
        else
            panel.GroupTransparency = 0
            panel.GroupColor3 = Color3.new(1, 1, 1)
        end
        syncMenu()
    end)
    menuTween:Play()
end
close.Activated:Connect(function() setMenuVisible(false) end)
minimize.Activated:Connect(function() setMenuVisible(false) end)
table.insert(connections, panel:GetPropertyChangedSignal("Visible"):Connect(syncMenu))

local function clampLogo()
    local camera = workspace.CurrentCamera
    if not camera then return end
    local viewport = camera.ViewportSize
    local x = reopen.Position.X.Scale * viewport.X + reopen.Position.X.Offset
    local y = reopen.Position.Y.Scale * viewport.Y + reopen.Position.Y.Offset
    reopen.Position = UDim2.fromOffset(
        math.clamp(x, 0, math.max(0, viewport.X - 48)),
        math.clamp(y, 0, math.max(0, viewport.Y - 100))
    )
end
local function saveLogo()
    local p = reopen.Position
    storage.logo = {p.X.Scale, p.X.Offset, p.Y.Scale, p.Y.Offset}
    local ok, err = persist()
    if not ok then status.Text = "logo save failed: " .. tostring(err) end
end
local function draggable(handle, target, isLogo)
    local held, start, origin, moved
    table.insert(connections, handle.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
        held, start, origin, moved = input, input.Position, target.Position, false
    end))
    table.insert(connections, Input.InputChanged:Connect(function(input)
        if not held or (input.UserInputType ~= Enum.UserInputType.MouseMovement and input ~= held) then return end
        local delta = input.Position - start
        if delta.Magnitude > 6 then moved = true end
        if moved then
            target.Position = UDim2.new(origin.X.Scale, origin.X.Offset + delta.X, origin.Y.Scale, origin.Y.Offset + delta.Y)
        end
    end))
    table.insert(connections, Input.InputEnded:Connect(function(input)
        if input ~= held then return end
        held = nil
        if isLogo then
            if moved then
                clampLogo()
                saveLogo()
            else
                setMenuVisible(true)
            end
        end
    end))
end
draggable(header, panel, false)
draggable(reopen, reopen, true)
clampLogo()
syncMenu()

local blackEnabled = false
local blackStartedAt = 0
local blackControl = switchControl(row(farmPage, "Black Screen"))
local blackScreen = create("Frame", {
    Name = "BlackScreen", Position = UDim2.fromOffset(0, -60),
    Size = UDim2.new(1, 0, 1, 120), BackgroundColor3 = Color3.new(0, 0, 0),
    BorderSizePixel = 0, ZIndex = 200, Visible = false, Active = true,
}, gui)
local dashboard = create("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(440, 560), BackgroundColor3 = Color3.fromRGB(10, 10, 13),
    BorderSizePixel = 0, ZIndex = 201,
}, blackScreen)
round(dashboard, 20)
stroke(dashboard, Color3.fromRGB(155, 34, 70), 0.25)
local dashboardScale = create("UIScale", {Scale = 1}, dashboard)
local dashboardAccent = create("Frame", {
    Position = UDim2.fromOffset(20, 0), Size = UDim2.new(1, -40, 0, 2),
    BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
}, dashboard)
gradient(dashboardAccent, Color3.fromRGB(255, 48, 105), theme.accent)
local dashboardLogo = button(dashboard, "K",
    UDim2.fromOffset(24, 26), UDim2.fromOffset(42, 42))
dashboardLogo.BackgroundColor3 = Color3.fromRGB(30, 13, 22)
dashboardLogo.TextColor3 = Color3.fromRGB(255, 57, 111)
dashboardLogo.TextSize = 26
local function imageOnLogo(target, asset)
    target.Text = ""
    target.BackgroundColor3 = Color3.fromRGB(8, 8, 11)
    local tint = target:FindFirstChildOfClass("UIGradient")
    if tint then tint:Destroy() end
    local image = create("ImageLabel", {
        Name = "MM2Logo", Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1, Image = asset,
        ScaleType = Enum.ScaleType.Fit, ZIndex = target.ZIndex + 1,
    }, target)
    round(image, 9)
end
task.spawn(function()
    local registerAsset = getcustomasset or getsynasset
    if type(registerAsset) ~= "function" or type(writefile) ~= "function" then
        warn("KAIRUX artwork needs getcustomasset and writefile; keeping fallback styling.")
        return
    end
    local function validImage(bytes)
        return type(bytes) == "string" and (
            bytes:sub(1, 8) == "\137PNG\r\n\26\n"
            or bytes:sub(1, 2) == "\255\216"
        )
    end
    local function loadImage(url, filename)
        local cached = false
        if type(readfile) == "function" then
            local ok, bytes = pcall(readfile, filename)
            cached = ok and validImage(bytes)
        end
        if not cached then
            local bytes = game:HttpGet(url)
            assert(validImage(bytes), "Image download returned invalid image data")
            writefile(filename, bytes)
        end
        return registerAsset(filename)
    end
    local ok, asset = pcall(loadImage,
        "https://cdn.discordapp.com/attachments/1566304657599635471/1580079969076518962/Screenshot_20261206_024132_TikTok.jpg?ex=6b1a2ba5&is=6b18da25&hm=8274bf1c8e844475e7e102a20c762014d841ada3fb0ef76edcecdc4a1f7ac3ba",
        "KAIRUX-background.jpg")
    if not alive then return end
    if ok then
        backgroundImage.Image = asset
    else
        warn("KAIRUX background could not load:", asset)
    end
    local logoOk, logoAsset = pcall(loadImage,
        "https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcSDurr-6cxmV3jS9wAcVEmzAL3vJXPRUM5C70ydNAxCCA&s=10",
        "KAIRUX-logo-v2.jpg")
    if not alive then return end
    if logoOk then
        for _, target in {brand, reopen, dashboardLogo} do
            imageOnLogo(target, logoAsset)
        end
    else
        warn("KAIRUX logo could not load:", logoAsset)
    end
end)
local dashboardTitle = label(dashboard, "KAIRUX",
    UDim2.fromOffset(78, 26), UDim2.fromOffset(270, 26))
dashboardTitle.TextSize = 20
dashboardTitle.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
local dashboardSubtitle = label(dashboard, "AFK FARMING MODE",
    UDim2.fromOffset(78, 52), UDim2.fromOffset(260, 17))
dashboardSubtitle.TextSize = 10
dashboardSubtitle.TextColor3 = Color3.fromRGB(255, 57, 111)
local dashboardTimer = label(dashboard, "00:00",
    UDim2.new(1, -104, 0, 49), UDim2.fromOffset(80, 20))
dashboardTimer.TextXAlignment = Enum.TextXAlignment.Right
dashboardTimer.TextSize = 11
dashboardTimer.TextColor3 = theme.muted
local stateBox = create("Frame", {
    Position = UDim2.fromOffset(24, 84), Size = UDim2.fromOffset(392, 46),
    BackgroundColor3 = Color3.fromRGB(18, 18, 23), BorderSizePixel = 0,
}, dashboard)
round(stateBox, 12)
local stateDot = create("Frame", {
    Position = UDim2.fromOffset(14, 19), Size = UDim2.fromOffset(8, 8),
    BackgroundColor3 = theme.muted, BorderSizePixel = 0,
}, stateBox)
round(stateDot, 4)
local dashboardState = label(stateBox, "disabled",
    UDim2.fromOffset(32, 0), UDim2.new(1, -44, 1, 0))
dashboardState.TextSize = 12
dashboardState.TextTruncate = Enum.TextTruncate.AtEnd
local function statCard(name, x, y, width)
    local frame = create("Frame", {
        Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(width, 62),
        BackgroundColor3 = Color3.fromRGB(16, 16, 20), BorderSizePixel = 0,
    }, dashboard)
    round(frame, 12)
    local heading = label(frame, name, UDim2.fromOffset(12, 9),
        UDim2.new(1, -24, 0, 15))
    heading.TextSize, heading.TextColor3 = 9, theme.muted
    local value = label(frame, "0", UDim2.fromOffset(12, 29),
        UDim2.new(1, -24, 0, 23))
    value.TextSize = 15
    value.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
    value.TextTruncate = Enum.TextTruncate.AtEnd
    return value
end
local statLabels = {
    role = statCard("ROLE", 24, 140, 191),
    bag = statCard("COIN BAG", 225, 140, 191),
    level = statCard("LEVEL", 24, 212, 191),
    prestige = statCard("PRESTIGE", 225, 212, 191),
    xp = statCard("EARNED XP", 24, 284, 191),
    collected = statCard("COLLECTED COINS", 225, 284, 191),
    owned = statCard("OWNED COINS", 24, 356, 392),
}
local dashboardNote = label(dashboard, "unlinked numeric stats display 0",
    UDim2.fromOffset(24, 429), UDim2.fromOffset(392, 18))
dashboardNote.TextSize, dashboardNote.TextColor3 = 10, theme.muted
create("Frame", {
    Position = UDim2.fromOffset(24, 464), Size = UDim2.fromOffset(392, 3),
    BackgroundColor3 = Color3.fromRGB(32, 32, 39), BorderSizePixel = 0,
}, dashboard)
local exitBlack = button(dashboard, "Exit Black Screen",
    UDim2.fromOffset(24, 486), UDim2.fromOffset(191, 44))
exitBlack.BackgroundColor3 = Color3.fromRGB(119, 26, 51)
local hideBlack = button(dashboard, "Hide Black Screen",
    UDim2.fromOffset(225, 486), UDim2.fromOffset(191, 44))
hideBlack.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
local restoreBlack = button(gui, "Return to Black Screen",
    UDim2.new(0.5, -140, 0, 24), UDim2.fromOffset(280, 54))
restoreBlack.Name, restoreBlack.ZIndex, restoreBlack.Visible = "RestoreBlackScreen", 500, false
restoreBlack.BackgroundColor3 = Color3.fromRGB(29, 23, 40)
restoreBlack.TextSize = 14
create("UIPadding", {
    PaddingLeft = UDim.new(0, 38), PaddingRight = UDim.new(0, 8),
}, restoreBlack)
local returnBadge = label(restoreBlack, "K",
    UDim2.new(0, -26, 0.5, -16), UDim2.fromOffset(32, 32))
returnBadge.ZIndex = 501
returnBadge.TextSize = 23
returnBadge.TextColor3 = theme.pink
returnBadge.TextXAlignment = Enum.TextXAlignment.Center
returnBadge.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)

local function setBlackEnabled(value)
    if value and not blackEnabled then blackStartedAt = os.clock() end
    blackEnabled = value
    renderSwitch(blackControl, value)
    blackScreen.Visible = value
    restoreBlack.Visible = false
    if value then setMenuVisible(false) end
end
blackControl.Activated:Connect(function() setBlackEnabled(not blackEnabled) end)
exitBlack.Activated:Connect(function()
    setBlackEnabled(false)
    setMenuVisible(true)
end)
hideBlack.Activated:Connect(function()
    blackScreen.Visible = false
    restoreBlack.Visible = true
end)
restoreBlack.Activated:Connect(function()
    if blackEnabled then
        blackScreen.Visible = true
        restoreBlack.Visible = false
    end
end)
local statNames = {
    role = {"Role", "RoundRole"},
    bag = {"CoinBag", "BagCoins", "CurrentCoins"},
    level = {"Level"},
    prestige = {"Prestige"},
    xp = {"EarnedXP", "RoundXP"},
    collected = {"CollectedCoins", "CoinsCollected"},
    owned = {"Coins", "OwnedCoins"},
}
local function visibleBagCount()
    local best
    for _, object in playerGui:GetDescendants() do
        if object:IsA("TextLabel") or object:IsA("TextButton") then
            local current, visible, bagContext = object, true, false
            while current and current ~= playerGui do
                if current == gui then visible = false; break end
                if current:IsA("GuiObject") and not current.Visible then visible = false; break end
                if current:IsA("ScreenGui") and not current.Enabled then visible = false; break end
                local name = current.Name:lower()
                if name:find("coin") or name:find("bag") then bagContext = true end
                current = current.Parent
            end
            if visible and bagContext then
                local value = object.Text:gsub("<[^>]->", "")
                local count = tonumber(value:match("^%s*(%d+)%s*$"))
                    or tonumber(value:match("^%s*(%d+)%s*/%s*40%s*$"))
                if count and count <= BAG_CAPACITY then best = math.max(best or 0, count) end
                if value:lower():match("^%s*full!?%s*$") then return BAG_CAPACITY end
            end
        end
    end
    return best
end
local function readStat(aliases)
    if aliases == statNames.bag then
        local count = visibleBagCount()
        if count then return tostring(count) end
    end
    local stats = player:FindFirstChild("leaderstats")
    local character = player.Character
    for _, name in aliases do
        local value = player:GetAttribute(name)
        if value ~= nil then return tostring(value) end
        if character then
            value = character:GetAttribute(name)
            if value ~= nil then return tostring(value) end
        end
        local object = stats and stats:FindFirstChild(name)
        if not object then object = player:FindFirstChild(name) end
        if object and (object:IsA("StringValue") or object:IsA("IntValue")
            or object:IsA("NumberValue")) then
            return tostring(object.Value)
        end
    end
    return aliases == statNames.role and "Unknown" or "0"
end
task.spawn(function()
    local resetCharacter
    local trackedCharacter, armed = nil, false
    while alive do
        local character, humanoid = characterParts()
        local _, hudActive = roundHudVisible()
        if character ~= trackedCharacter or not roundAllowed or not hudActive then
            trackedCharacter, armed = character, false
        end
        if enabled and settings.resetOnFull and roundAllowed and hudActive then
            -- Only the visible in-round bag can trigger death, never a stale saved stat.
            local bagCount = visibleBagCount()
            if bagCount and bagCount < BAG_CAPACITY then armed = true end
            if character and humanoid and humanoid.Health > 0 and bagCount
                and armed and bagCount >= BAG_CAPACITY and resetCharacter ~= character then
                armed = false
                resetCharacter = character
                roundAllowed = false
                cancelMovement()
                status.Text = "bag full: resetting character"
                humanoid.Health = 0
            end
        end
        task.wait(0.5)
    end
end)
task.spawn(function()
    while alive do
        if blackEnabled then
            local elapsed = math.floor(os.clock() - blackStartedAt)
            dashboardTimer.Text = string.format("%02d:%02d", math.floor(elapsed / 60), elapsed % 60)
            dashboardState.Text = not enabled and "disabled"
                or (roundAllowed and "collecting" or roundMessage)
            stateDot.BackgroundColor3 = enabled and roundAllowed
                and Color3.fromRGB(56, 211, 145) or theme.muted
            for key, aliases in statNames do
                statLabels[key].Text = readStat(aliases)
            end
            local camera = workspace.CurrentCamera
            if camera then
                local size = camera.ViewportSize
                dashboardScale.Scale = math.clamp(math.min(
                    (size.X - 24) / 440, (size.Y - 64) / 560), 0.35, 1)
            end
        end
        task.wait(0.5)
    end
end)
local viewportConnection
local function fitViewport()
    local camera = workspace.CurrentCamera
    if not camera then return end
    local size = camera.ViewportSize
    panelScale.Scale = math.clamp(math.min((size.X - 24) / 600, (size.Y - 64) / 460), 0.25, 1)
    clampLogo()
end
local function bindViewport()
    if viewportConnection then viewportConnection:Disconnect() end
    local camera = workspace.CurrentCamera
    if camera then
        viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(fitViewport)
    end
    fitViewport()
end
table.insert(connections, workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindViewport))
bindViewport()

local deathConnection
local function bindCharacter(character)
    cancelMovement()
    if deathConnection then deathConnection:Disconnect() end
    local humanoid = character:WaitForChild("Humanoid", 10)
    if not alive or player.Character ~= character or not humanoid then return end
    deathConnection = humanoid.Died:Connect(function()
        cancelMovement()
        status.Text = "dead: waiting for character"
    end)
end
table.insert(connections, player.CharacterAdded:Connect(bindCharacter))
if player.Character then task.spawn(bindCharacter, player.Character) end
gui.Destroying:Connect(function()
    alive, enabled = false, false
    cancelMovement()
    if deathConnection then deathConnection:Disconnect() end
    if viewportConnection then viewportConnection:Disconnect() end
    for _, connection in connections do connection:Disconnect() end
end)
task.spawn(function()
    local ok, image = pcall(function()
        return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150)
    end)
    if ok and alive then profile.Image = image end
end)
if storage.autoload then apply(storage.configs[storage.selected]) end
renderToggle()
showPage("Farm")
task.spawn(function()
    local intro = create("CanvasGroup", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(280, 110), BackgroundColor3 = Color3.fromRGB(28, 15, 29),
        BorderSizePixel = 0, GroupTransparency = 1, ZIndex = 200,
    }, gui)
    round(intro, 16)
    stroke(intro, theme.pink, 0.5)
    local introTitle = label(intro, "KAIRUX", UDim2.fromOffset(20, 16), UDim2.fromOffset(240, 26))
    introTitle.TextSize = 22
    introTitle.TextXAlignment = Enum.TextXAlignment.Center
    local introStatus = label(intro, "Loading workspace…",
        UDim2.fromOffset(20, 47), UDim2.fromOffset(240, 20))
    introStatus.TextXAlignment = Enum.TextXAlignment.Center
    introStatus.TextSize = 11
    local progress = create("Frame", {
        Position = UDim2.fromOffset(22, 85), Size = UDim2.fromOffset(236, 3),
        BackgroundColor3 = Color3.fromRGB(67, 43, 66), BorderSizePixel = 0,
    }, intro)
    round(progress, 3)
    local bar = create("Frame", {
        Size = UDim2.fromScale(0, 1), BackgroundColor3 = theme.accent, BorderSizePixel = 0,
    }, progress)
    round(bar, 3)
    gradient(bar, theme.accent, theme.pink)
    local fadeIn = TweenService:Create(intro, TweenInfo.new(0.22), {GroupTransparency = 0})
    fadeIn:Play()
    fadeIn.Completed:Wait()
    if not alive then intro:Destroy(); return end
    local sweep = TweenService:Create(bar, TweenInfo.new(0.55, Enum.EasingStyle.Quad),
        {Size = UDim2.fromScale(1, 1)})
    sweep:Play()
    sweep.Completed:Wait()
    if not alive then intro:Destroy(); return end
    introStatus.Text = "Workspace ready"
    local fadeOut = TweenService:Create(intro, TweenInfo.new(0.2), {GroupTransparency = 1})
    fadeOut:Play()
    fadeOut.Completed:Wait()
    intro:Destroy()
    if not alive then return end
    starting = false
    if not storage.autoclose and not blackEnabled then setMenuVisible(true) end
    syncMenu()
end)

local function scan()
    local result = {}
    for _, object in workspace:GetDescendants() do
        if object:IsA("BasePart") then
            local name = object.Name:lower()
            local parent = object.Parent
            local parentName = parent and parent.Name:lower() or ""
            if object.CanTouch and object.Transparency < 1
                and (name == "coin" or name == "maincoin" or parentName == "coin")
                and not object:FindFirstAncestorOfClass("Accessory")
                and not (object:FindFirstAncestorOfClass("Model")
                    and object:FindFirstAncestorOfClass("Model"):FindFirstChildOfClass("Humanoid")) then
                table.insert(result, object)
            end
        end
    end
    return result
end
local function pickupDestination(coin, character, humanoid, root)
    if settings.height == "under" then
        local parameters = RaycastParams.new()
        parameters.FilterType = Enum.RaycastFilterType.Exclude
        parameters.FilterDescendantsInstances = {character, coin}
        parameters.RespectCanCollide = true
        local floor = workspace:Raycast(coin.Position + Vector3.new(0, 2, 0),
            Vector3.new(0, -12, 0), parameters)
        local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso") or root
        -- With the horizontal pose, local depth is vertical. Leave only a small
        -- overlap at the floor surface instead of sinking the whole rig far below it.
        if floor then
            return Vector3.new(coin.Position.X,
                floor.Position.Y - torso.Size.Z / 2 + 0.15, coin.Position.Z)
        end
        -- No floor found: retain the coin-relative contact position.
        return coin.Position - Vector3.new(0, math.max(0.25,
            root.Size.Z / 2 + coin.Size.Y / 2 - 0.35), 0)
    elseif settings.height == "up" then
        local leg = character:FindFirstChild("Left Leg")
        local feet = humanoid.HipHeight + root.Size.Y / 2
            + (humanoid.RigType == Enum.HumanoidRigType.R6 and leg and leg.Size.Y or 0)
        return coin.Position + Vector3.new(0, feet + coin.Size.Y / 2 - 0.35, 0)
    end
    local parameters = RaycastParams.new()
    parameters.FilterType = Enum.RaycastFilterType.Exclude
    parameters.FilterDescendantsInstances = {character, coin}
    parameters.RespectCanCollide = true
    local floor = workspace:Raycast(coin.Position + Vector3.new(0, 2, 0),
        Vector3.new(0, -12, 0), parameters)
    local y = coin.Position.Y
    if floor then
        local leg = character:FindFirstChild("Left Leg")
        local clearance = humanoid.HipHeight + root.Size.Y / 2
            + (humanoid.RigType == Enum.HumanoidRigType.R6 and leg and leg.Size.Y or 0)
        y = floor.Position.Y + clearance + 0.15
    else
        -- Do not force the root down into geometry when no floor was found.
        y = math.max(y, root.Position.Y)
    end
    return Vector3.new(coin.Position.X, y + offsets[settings.height], coin.Position.Z)
end
local function allowPickupContact(coin, character, humanoid, root)
    local pose = pickupPose
    if not pose or pose.root ~= root then return end
    local touchSettings = {}
    for _, part in character:GetDescendants() do
        if part:IsA("BasePart") then
            touchSettings[part] = part.CanTouch
            part.CanTouch = true
        end
    end
    -- Anchored CFrame movement alone is not a reliable physical touch.
    root.Anchored = false
    local deadline = os.clock() + 0.35
    while alive and enabled and roundAllowed and pickupPose == pose
        and humanoid.Health > 0 and coin:IsDescendantOf(workspace)
        and coin.CanTouch and coin.Transparency < 1 and os.clock() < deadline do
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        game:GetService("RunService").Heartbeat:Wait()
    end
    for part, value in touchSettings do
        if part.Parent then part.CanTouch = value end
    end
    if pickupPose == pose and root.Parent then
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.Anchored = true
    end
end
task.spawn(function()
    local candidates, lastScan = {}, -math.huge
    local nextTeleportAt = 0
    while alive do
        task.wait(0.2)
        if not alive or not enabled then continue end
        if not roundAllowed then
            status.Text = roundMessage
            continue
        end
        local character, humanoid, root = characterParts()
        if not root or not humanoid or humanoid.Health <= 0 then
            status.Text = "waiting for living character"
            cancelMovement()
            continue
        end
        if settings.mode == "teleport" and os.clock() < nextTeleportAt then
            status.Text = "teleport cooldown"
            continue
        end
        if os.clock() - lastScan >= 2 then
            lastScan, candidates = os.clock(), scan()
        end
        local nearest, best = nil, math.huge
        for _, coin in candidates do
            if coin:IsDescendantOf(workspace) and not coin:IsDescendantOf(character) and os.clock() >= (visited[coin] or 0) then
                local distance = (coin.Position - root.Position).Magnitude
                if distance < best then nearest, best = coin, distance end
            end
        end
        if not nearest then
            cancelMovement()
            status.Text = "waiting for spawned coins"
            continue
        end
        setPickupPose(character, humanoid, root)
        local destination = pickupDestination(nearest, character, humanoid, root)
        local _, yaw = root.CFrame:ToOrientation()
        if pickupPose then yaw = pickupPose.yaw end
        local rotation = CFrame.Angles(0, yaw, 0)
        if settings.height == "under" then
            rotation = rotation * CFrame.Angles(math.rad(90), 0, 0)
        end
        local targetFrame = CFrame.new(destination) * rotation
        if farmPage.Visible then status.Text = settings.mode .. " | " .. settings.height end
        if settings.mode == "walk" and settings.height == "normal" then
            humanoid:MoveTo(destination)
            if (root.Position - destination).Magnitude < 3 then visited[nearest] = os.clock() + 2 end
        elseif settings.mode == "teleport" then
            nextTeleportAt = os.clock() + TELEPORT_COOLDOWN
            root.CFrame = targetFrame
            root.AssemblyLinearVelocity = Vector3.zero
            allowPickupContact(nearest, character, humanoid, root)
            visited[nearest] = os.clock() + 2
        else
            local duration = math.max((destination - root.Position).Magnitude / settings.speed, 0.15)
            local tween = TweenService:Create(root, TweenInfo.new(duration, Enum.EasingStyle.Linear),
                {CFrame = targetFrame})
            activeTween = tween
            local startPosition = nearest.Position
            tween:Play()
            while alive and enabled and roundAllowed and activeTween == tween
                and tween.PlaybackState == Enum.PlaybackState.Playing do
                if not nearest:IsDescendantOf(workspace) or not nearest.CanTouch
                    or nearest.Transparency >= 1 or humanoid.Health <= 0
                    or (nearest.Position - startPosition).Magnitude > 4 then
                    tween:Cancel()
                    break
                end
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
                task.wait()
            end
            local result = tween.PlaybackState
            if result == Enum.PlaybackState.Playing then tween:Cancel() end
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            if activeTween == tween then activeTween = nil end
            if result == Enum.PlaybackState.Completed then
                allowPickupContact(nearest, character, humanoid, root)
                visited[nearest] = os.clock() + 2
            end
        end
    end
end)
