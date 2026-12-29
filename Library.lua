--[[
    ImUI.lua - ImGui / LinoriaLib-style dark UI for Roblox executors (Luau)

    Style:
      * sharp corners everywhere (no UICorner)
      * every outline (windows, groupboxes, sliders, fields, watermark, keybind list)
        is a smooth white -> dark gradient
      * font: ProggyClean, 12px (see Config.FontFileName / Config.FontUrl)
      * watermark and keybind list share the same frame style
      * keybind list sits horizontally centered, above the middle of the screen
        (Config.KeybindListPosition)

    Executor functions used if present (everything else falls back):
      gethui, getgenv, writefile, isfile, isfolder, makefolder, getcustomasset, syn.protect_gui

    Usage: see Example.lua. Optional overrides via getgenv().ImUIConfig (set before loading).

    Font setup (required for real ProggyClean):
      put ProggyClean.ttf at  <workspace>/ImUI/ProggyClean.ttf
      or set Config.FontUrl to a direct .ttf URL you trust.
      Without the file the library falls back to Enum.Font.Code (still 12px).
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

local genv = (getgenv and getgenv()) or _G
if genv.ImUI and genv.ImUI.Unload then
    pcall(function() genv.ImUI:Unload() end)
end

----------------------------------------------------------------------
-- Config
----------------------------------------------------------------------
local Config = {
    FontFolder = "ImUI",
    FontFileName = "ProggyClean.ttf",
    FontUrl = nil,                       -- UNSET: direct URL to a .ttf, only used if the file is missing
    FontSize = 12,
    GuiName = "ImUI",
    ToggleKey = Enum.KeyCode.RightShift, -- show/hide windows
    BorderRotation = 45,                 -- gradient angle of outlines (degrees)
    AnimateBorder = false,               -- slowly rotate outline gradients
    WatermarkText = "ImUI",
    WatermarkFps = true,
    WatermarkPosition = UDim2.fromOffset(10, 10),
    KeybindListAnchor = Vector2.new(0.5, 0),
    KeybindListPosition = UDim2.fromScale(0.5, 0.3), -- centered, above the middle
    KeybindListOnlyActive = false,       -- true: list only keybinds that are currently on
}

-- Optional overrides: set getgenv().ImUIConfig = { FontSize = 13, ... } before loading this file.
if type(genv.ImUIConfig) == "table" then
    for k, v in pairs(genv.ImUIConfig) do
        Config[k] = v
    end
end

local Theme = {
    Background = Color3.fromRGB(12, 12, 12),
    Surface = Color3.fromRGB(18, 18, 18),
    Field = Color3.fromRGB(26, 26, 26),
    FieldHover = Color3.fromRGB(38, 38, 38),
    Text = Color3.fromRGB(225, 225, 225),
    TextDim = Color3.fromRGB(125, 125, 125),
    White = Color3.new(1, 1, 1),
    Black = Color3.new(0, 0, 0),
    GradientLight = Color3.new(1, 1, 1),
    GradientDark = Color3.fromRGB(22, 22, 22),
    FillDark = Color3.fromRGB(70, 70, 70),
}

local AS = Enum.AutomaticSize
local TXA = Enum.TextXAlignment

local Library = {
    Toggles = {},
    Options = {},
    Keybinds = {},
    Connections = {},
    Windows = {},
    Gradients = {},
    Visible = true,
    ToggleKey = Config.ToggleKey,
    AnimateBorder = Config.AnimateBorder,
    Unloaded = false,
    Config = Config,
    Theme = Theme,
}

----------------------------------------------------------------------
-- Font
----------------------------------------------------------------------
local function loadFont()
    local ok, font = pcall(function()
        assert(writefile and isfile and getcustomasset, "file api missing")
        if makefolder and isfolder and not isfolder(Config.FontFolder) then
            makefolder(Config.FontFolder)
        end
        local ttf = Config.FontFolder .. "/" .. Config.FontFileName
        if not isfile(ttf) then
            assert(Config.FontUrl, Config.FontFileName .. " not found and Config.FontUrl is unset")
            writefile(ttf, game:HttpGet(Config.FontUrl))
        end
        local json = Config.FontFolder .. "/ProggyClean.json"
        writefile(json, HttpService:JSONEncode({
            name = "ProggyClean",
            faces = {
                { name = "Regular", weight = 400, style = "normal", assetId = getcustomasset(ttf) },
            },
        }))
        return Font.new(getcustomasset(json))
    end)
    if ok and font then
        return font, true
    end
    warn("[ImUI] ProggyClean not loaded, using Enum.Font.Code: " .. tostring(font))
    return Font.fromEnum(Enum.Font.Code), false
end

local FontFace
FontFace, Library.FontIsProggy = loadFont()
Library.Font = FontFace

----------------------------------------------------------------------
-- Gradient sequences (smoothstep-eased so the falloff is smooth)
----------------------------------------------------------------------
local function smoothSequence(from, to, steps)
    local keypoints = {}
    for i = 0, steps do
        local t = i / steps
        local e = t * t * (3 - 2 * t)
        keypoints[#keypoints + 1] = ColorSequenceKeypoint.new(t, from:Lerp(to, e))
    end
    return ColorSequence.new(keypoints)
end

local BorderSequence = smoothSequence(Theme.GradientLight, Theme.GradientDark, 8)
local FillSequence = smoothSequence(Theme.White, Theme.FillDark, 8)

local HueSequence = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
    ColorSequenceKeypoint.new(1 / 6, Color3.fromRGB(255, 255, 0)),
    ColorSequenceKeypoint.new(2 / 6, Color3.fromRGB(0, 255, 0)),
    ColorSequenceKeypoint.new(3 / 6, Color3.fromRGB(0, 255, 255)),
    ColorSequenceKeypoint.new(4 / 6, Color3.fromRGB(0, 0, 255)),
    ColorSequenceKeypoint.new(5 / 6, Color3.fromRGB(255, 0, 255)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 0, 0)),
})

----------------------------------------------------------------------
-- Instance helpers
----------------------------------------------------------------------
local function new(class, props)
    local inst = Instance.new(class)
    if inst:IsA("GuiObject") then
        inst.BorderSizePixel = 0
    end
    if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
        inst.FontFace = FontFace
        inst.TextSize = Config.FontSize
    end
    if inst:IsA("TextButton") then
        inst.AutoButtonColor = false
    end
    local parent
    for k, v in pairs(props or {}) do
        if k == "Parent" then
            parent = v
        else
            inst[k] = v
        end
    end
    if parent then
        inst.Parent = parent
    end
    return inst
end

local function merge(a, b)
    for k, v in pairs(b or {}) do
        a[k] = v
    end
    return a
end

local function text(parent, str, props)
    return new("TextLabel", merge({
        Text = str,
        TextColor3 = Theme.Text,
        BackgroundTransparency = 1,
        TextXAlignment = TXA.Left,
        Size = UDim2.new(1, 0, 0, 14),
        Parent = parent,
    }, props))
end

local function tween(inst, duration, props)
    TweenService:Create(inst, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end

local function gradient(frame, sequence, rotation, track)
    local g = Instance.new("UIGradient")
    g.Color = sequence
    g.Rotation = rotation
    g.Parent = frame
    if track then
        table.insert(Library.Gradients, g)
    end
    return g
end

local function padding(parent, l, r, t, b)
    return new("UIPadding", {
        PaddingLeft = UDim.new(0, l), PaddingRight = UDim.new(0, r),
        PaddingTop = UDim.new(0, t), PaddingBottom = UDim.new(0, b),
        Parent = parent,
    })
end

-- 1px gradient outline: returns the gradient frame (outer) and the frame that holds content (inner).
local function bordered(parent, props, rotation)
    props = props or {}
    local auto = props.AutomaticSize or AS.None
    local outer = new("Frame", {
        BackgroundColor3 = Theme.White,
        Size = props.Size or UDim2.new(),
        Position = props.Position or UDim2.new(),
        AnchorPoint = props.AnchorPoint or Vector2.zero,
        AutomaticSize = auto,
        LayoutOrder = props.LayoutOrder or 0,
        ZIndex = props.ZIndex or 1,
        Parent = parent,
    })
    gradient(outer, BorderSequence, rotation or Config.BorderRotation, true)
    padding(outer, 1, 1, 1, 1)
    local ax = auto == AS.X or auto == AS.XY
    local ay = auto == AS.Y or auto == AS.XY
    local inner = new("Frame", {
        BackgroundColor3 = props.Color or Theme.Background,
        Size = UDim2.fromScale(ax and 0 or 1, ay and 0 or 1),
        AutomaticSize = auto,
        Parent = outer,
    })
    return outer, inner
end

local function divider(parent, size, position)
    local f = new("Frame", {
        Size = size,
        Position = position or UDim2.new(),
        BackgroundColor3 = Theme.White,
        Parent = parent,
    })
    gradient(f, BorderSequence, 0, false)
    return f
end

local function connect(signal, fn)
    local c = signal:Connect(fn)
    table.insert(Library.Connections, c)
    return c
end

local function fire(obj, ...)
    if obj.Callback then
        task.spawn(obj.Callback, ...)
    end
    for _, fn in ipairs(obj.Changed) do
        task.spawn(fn, ...)
    end
end

local function inside(gui, p)
    local a, s = gui.AbsolutePosition, gui.AbsoluteSize
    return p.X >= a.X and p.X <= a.X + s.X and p.Y >= a.Y and p.Y <= a.Y + s.Y
end

local function viewport()
    local cam = workspace.CurrentCamera
    return cam and cam.ViewportSize or Vector2.new(1280, 720)
end

local function popupPosition(anchor, w, h)
    local vp = viewport()
    local x = math.clamp(anchor.AbsolutePosition.X, 0, math.max(0, vp.X - w))
    local y = anchor.AbsolutePosition.Y + anchor.AbsoluteSize.Y + 2
    if y + h > vp.Y then
        y = anchor.AbsolutePosition.Y - h - 2
    end
    return UDim2.fromOffset(x, y)
end

----------------------------------------------------------------------
-- ScreenGui
----------------------------------------------------------------------
local screenGui = new("ScreenGui", {
    Name = Config.GuiName,
    ResetOnSpawn = false,
    IgnoreGuiInset = true, -- keeps AbsolutePosition in the same space as GetMouseLocation
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    DisplayOrder = 1000,
})
if syn and syn.protect_gui then
    pcall(syn.protect_gui, screenGui)
end
do
    local targets = {}
    if gethui then
        table.insert(targets, function() return gethui() end)
    end
    table.insert(targets, function() return game:GetService("CoreGui") end)
    table.insert(targets, function() return Players.LocalPlayer:WaitForChild("PlayerGui") end)
    for _, get in ipairs(targets) do
        local ok = pcall(function() screenGui.Parent = get() end)
        if ok and screenGui.Parent then
            break
        end
    end
end
Library.ScreenGui = screenGui

Library.PopupHolder = new("Frame", {
    Name = "Popups",
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    ZIndex = 100,
    Parent = screenGui,
})

----------------------------------------------------------------------
-- Dragging, popups, global input
----------------------------------------------------------------------
local function makeDraggable(handle, target)
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            local startMouse = UserInputService:GetMouseLocation()
            local startPos = target.Position
            Library.ActiveDrag = function(mouse)
                local d = mouse - startMouse
                target.Position = UDim2.new(
                    startPos.X.Scale, startPos.X.Offset + d.X,
                    startPos.Y.Scale, startPos.Y.Offset + d.Y)
            end
        end
    end)
end

function Library:ClosePopup()
    local p = self.OpenPopup
    if p then
        self.OpenPopup = nil
        if p.OnClose then
            p.OnClose()
        end
        if p.Frame then
            p.Frame:Destroy()
        end
    end
end

local MouseShort = { MouseButton1 = "MB1", MouseButton2 = "MB2", MouseButton3 = "MB3" }

local function keyName(key)
    if key == nil then
        return "None"
    end
    return MouseShort[key.Name] or key.Name
end

local function keyMatches(input, key)
    if key.EnumType == Enum.KeyCode then
        return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == key
    end
    return input.UserInputType == key
end

connect(UserInputService.InputBegan, function(input, processed)
    if Library.Listening then
        local kb = Library.Listening
        local t = input.UserInputType
        if t == Enum.UserInputType.Keyboard then
            Library.Listening = nil
            if input.KeyCode == Enum.KeyCode.Escape then
                kb:SetKey(nil)
            else
                kb:SetKey(input.KeyCode)
            end
        elseif t == Enum.UserInputType.MouseButton2 or t == Enum.UserInputType.MouseButton3 then
            Library.Listening = nil
            kb:SetKey(t)
        elseif t == Enum.UserInputType.MouseButton1 then
            Library.Listening = nil -- cancel, keep the old key
            kb:SetKey(kb.Key)
        end
        return
    end

    if input.UserInputType == Enum.UserInputType.MouseButton1 and Library.OpenPopup then
        local mouse = UserInputService:GetMouseLocation()
        local p = Library.OpenPopup
        if not inside(p.Frame, mouse) and not inside(p.Owner, mouse) then
            Library:ClosePopup()
        end
    end

    if processed then
        return
    end

    if Library.ToggleKey and input.KeyCode == Library.ToggleKey then
        Library:Toggle()
        return
    end

    for _, kb in ipairs(Library.Keybinds) do
        if kb.Key and keyMatches(input, kb.Key) then
            kb:Press()
        end
    end
end)

connect(UserInputService.InputChanged, function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement and Library.ActiveDrag then
        Library.ActiveDrag(UserInputService:GetMouseLocation())
    end
end)

connect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        Library.ActiveDrag = nil
    end
    for _, kb in ipairs(Library.Keybinds) do
        if kb.Key and keyMatches(input, kb.Key) then
            kb:Release()
        end
    end
end)

----------------------------------------------------------------------
-- Watermark
----------------------------------------------------------------------
do
    local outer, inner = bordered(screenGui, {
        AutomaticSize = AS.XY,
        Position = Config.WatermarkPosition,
    })
    outer.Active = true
    padding(inner, 6, 6, 3, 3)
    local label = text(inner, "", { Size = UDim2.new(), AutomaticSize = AS.XY })
    makeDraggable(outer, outer)
    Library.Watermark = {
        Frame = outer, Label = label, Text = Config.WatermarkText,
        ShowFps = Config.WatermarkFps, Fps = nil,
    }
end

function Library:_UpdateWatermark(fps)
    local w = self.Watermark
    if not w then return end
    w.Fps = fps or w.Fps
    local str = w.Text
    if w.ShowFps and w.Fps then
        str = string.format("%s | %d fps", str, w.Fps)
    end
    w.Label.Text = str
end

function Library:SetWatermark(str)
    self.Watermark.Text = str
    self:_UpdateWatermark()
end

function Library:SetWatermarkVisible(v)
    self.Watermark.Frame.Visible = v and true or false
end

Library:_UpdateWatermark()

----------------------------------------------------------------------
-- Keybind list (same frame style as the watermark, above the middle)
----------------------------------------------------------------------
do
    local outer, inner = bordered(screenGui, {
        AutomaticSize = AS.XY,
        Position = Config.KeybindListPosition,
        AnchorPoint = Config.KeybindListAnchor,
    })
    new("UISizeConstraint", { MinSize = Vector2.new(150, 0), Parent = inner })
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = inner })
    local header = text(inner, "keybinds", {
        Size = UDim2.new(1, 0, 0, 18), TextXAlignment = TXA.Center, LayoutOrder = 1, Active = true,
    })
    divider(inner, UDim2.new(1, 0, 0, 1)).LayoutOrder = 2
    local rows = new("Frame", {
        Size = UDim2.new(), AutomaticSize = AS.XY, BackgroundTransparency = 1,
        LayoutOrder = 3, Visible = false, Parent = inner,
    })
    padding(rows, 6, 6, 4, 4)
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = rows })
    makeDraggable(header, outer)
    Library.KeybindList = { Frame = outer, Rows = rows, OnlyActive = Config.KeybindListOnlyActive }
end

function Library:RefreshKeybindList()
    local kl = self.KeybindList
    if not kl then return end
    for _, c in ipairs(kl.Rows:GetChildren()) do
        if c:IsA("TextLabel") then
            c:Destroy()
        end
    end
    local count = 0
    for _, kb in ipairs(self.Keybinds) do
        if kb.Key ~= nil then
            local active = kb:GetState()
            if active or not kl.OnlyActive then
                count += 1
                text(kl.Rows, string.format("[%s] %s (%s)", keyName(kb.Key), kb.Name, kb.Mode:lower()), {
                    Size = UDim2.new(), AutomaticSize = AS.XY,
                    TextColor3 = active and Theme.White or Theme.TextDim,
                    LayoutOrder = count,
                })
            end
        end
    end
    kl.Rows.Visible = count > 0
end

function Library:SetKeybindListVisible(v)
    self.KeybindList.Frame.Visible = v and true or false
end

function Library:SetKeybindListOnlyActive(v)
    self.KeybindList.OnlyActive = v and true or false
    self:RefreshKeybindList()
end

----------------------------------------------------------------------
-- Keybind attachment (Toggle:AddKeybind / Label:AddKeybind)
----------------------------------------------------------------------
local MODES = { "Toggle", "Hold", "Always" }

local function attachKeybind(owner, right, name, idx, info)
    info = info or {}
    local kb = {
        Type = "Keybind", Key = info.Default, Mode = info.Mode or "Toggle", Name = name,
        Owner = owner, State = false, Callback = info.Callback, Changed = {},
    }
    local btn = new("TextButton", {
        Text = "", TextColor3 = Theme.TextDim, BackgroundTransparency = 1,
        AutomaticSize = AS.X, Size = UDim2.new(0, 0, 1, 0), LayoutOrder = 2, Parent = right,
    })

    local function refreshText()
        btn.Text = "[" .. keyName(kb.Key) .. "]"
    end

    function kb:GetState()
        if owner and owner.Type == "Toggle" then
            return owner.Value
        end
        return self.State
    end

    function kb:SetActive(v)
        v = v and true or false
        if owner and owner.Type == "Toggle" then
            owner:SetValue(v)
        elseif self.State ~= v then
            self.State = v
            fire(self, v)
            Library:RefreshKeybindList()
        end
    end

    function kb:Press()
        if self.Mode == "Toggle" then
            self:SetActive(not self:GetState())
        elseif self.Mode == "Hold" then
            self:SetActive(true)
        end
    end

    function kb:Release()
        if self.Mode == "Hold" then
            self:SetActive(false)
        end
    end

    function kb:SetKey(key)
        self.Key = key
        refreshText()
        Library:RefreshKeybindList()
    end

    function kb:SetMode(mode)
        self.Mode = mode
        self:SetActive(mode == "Always")
        Library:RefreshKeybindList()
    end

    function kb:OnChanged(fn)
        table.insert(self.Changed, fn)
    end

    btn.MouseButton1Click:Connect(function()
        Library.Listening = kb
        btn.Text = "[...]"
    end)
    btn.MouseButton2Click:Connect(function()
        local i = table.find(MODES, kb.Mode) or 1
        kb:SetMode(MODES[i % #MODES + 1])
    end)
    btn.MouseEnter:Connect(function() btn.TextColor3 = Theme.White end)
    btn.MouseLeave:Connect(function() btn.TextColor3 = Theme.TextDim end)

    refreshText()
    table.insert(Library.Keybinds, kb)
    if idx then
        Library.Options[idx] = kb
    end
    if owner then
        owner.Keybind = kb
    end
    if kb.Mode == "Always" then
        kb:SetActive(true)
    end
    Library:RefreshKeybindList()
    return kb
end

----------------------------------------------------------------------
-- Color picker attachment
----------------------------------------------------------------------
local function attachColorPicker(owner, right, idx, info)
    info = info or {}
    local cp = { Type = "ColorPicker", Changed = {}, Callback = info.Callback, Title = info.Title }
    local default = info.Default or Theme.White
    cp.H, cp.S, cp.V = default:ToHSV()
    cp.Value = default

    local swatchOuter, swatchInner = bordered(right, { Size = UDim2.fromOffset(18, 10), LayoutOrder = 1 })
    swatchInner.BackgroundColor3 = default
    local hit = new("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 2, Parent = swatchInner,
    })

    function cp:SetHSV(h, s, v, silent)
        self.H, self.S, self.V = h, s, v
        self.Value = Color3.fromHSV(h, s, v)
        swatchInner.BackgroundColor3 = self.Value
        if self._refresh then
            self._refresh()
        end
        if not silent then
            fire(self, self.Value)
        end
    end

    function cp:SetValue(color, silent)
        local h, s, v = color:ToHSV()
        self:SetHSV(h, s, v, silent)
    end

    function cp:OnChanged(fn)
        table.insert(self.Changed, fn)
    end

    hit.MouseButton1Click:Connect(function()
        if Library.OpenPopup and Library.OpenPopup.Key == cp then
            Library:ClosePopup()
            return
        end
        Library:ClosePopup()

        local w, h = 150, 118
        local pop, pin = bordered(Library.PopupHolder, {
            Size = UDim2.fromOffset(w, h), Position = popupPosition(swatchOuter, w, h),
        })
        pin.BackgroundColor3 = Theme.Surface

        local sv = new("Frame", {
            Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(120, 100),
            BackgroundColor3 = Color3.fromHSV(cp.H, 1, 1), Parent = pin,
        })
        local white = new("Frame", {
            Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.White, ZIndex = 2, Parent = sv,
        })
        new("UIGradient", { Transparency = NumberSequence.new(0, 1), Parent = white })
        local black = new("Frame", {
            Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.Black, ZIndex = 3, Parent = sv,
        })
        new("UIGradient", { Transparency = NumberSequence.new(1, 0), Rotation = 90, Parent = black })
        local svMark = new("Frame", {
            Size = UDim2.fromOffset(6, 6), AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1, ZIndex = 4, Parent = sv,
        })
        new("UIStroke", { Color = Theme.White, Thickness = 1, Parent = svMark })

        local hue = new("Frame", {
            Position = UDim2.fromOffset(132, 6), Size = UDim2.fromOffset(12, 100),
            BackgroundColor3 = Theme.White, Parent = pin,
        })
        new("UIGradient", { Color = HueSequence, Rotation = 90, Parent = hue })
        local hueMark = new("Frame", {
            Size = UDim2.new(1, 0, 0, 2), AnchorPoint = Vector2.new(0, 0.5),
            BackgroundColor3 = Theme.White, ZIndex = 4, Parent = hue,
        })
        new("UIStroke", { Color = Theme.Black, Thickness = 1, Parent = hueMark })

        local function refresh()
            sv.BackgroundColor3 = Color3.fromHSV(cp.H, 1, 1)
            svMark.Position = UDim2.fromScale(cp.S, 1 - cp.V)
            hueMark.Position = UDim2.fromScale(0, cp.H)
        end
        refresh()
        cp._refresh = refresh

        local svHit = new("TextButton", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 5, Parent = sv,
        })
        svHit.MouseButton1Down:Connect(function()
            local function update(m)
                local rel = (m - sv.AbsolutePosition) / sv.AbsoluteSize
                cp:SetHSV(cp.H, math.clamp(rel.X, 0, 1), 1 - math.clamp(rel.Y, 0, 1))
            end
            Library.ActiveDrag = update
            update(UserInputService:GetMouseLocation())
        end)
        local hueHit = new("TextButton", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 5, Parent = hue,
        })
        hueHit.MouseButton1Down:Connect(function()
            local function update(m)
                local rel = (m - hue.AbsolutePosition) / hue.AbsoluteSize
                cp:SetHSV(math.clamp(rel.Y, 0, 1), cp.S, cp.V)
            end
            Library.ActiveDrag = update
            update(UserInputService:GetMouseLocation())
        end)

        Library.OpenPopup = {
            Frame = pop, Owner = swatchOuter, Key = cp,
            OnClose = function() cp._refresh = nil end,
        }
    end)

    if idx then
        Library.Options[idx] = cp
    end
    return cp
end

----------------------------------------------------------------------
-- Groupbox elements
----------------------------------------------------------------------
local Groupbox = {}
Groupbox.__index = Groupbox

function Groupbox:_Next()
    self.Count += 1
    return self.Count
end

local function stack(self)
    local holder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = AS.Y, BackgroundTransparency = 1,
        LayoutOrder = self:_Next(), Parent = self.Container,
    })
    new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = holder })
    return holder
end

local function makeRow(self, height)
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, height), BackgroundTransparency = 1,
        LayoutOrder = self:_Next(), Parent = self.Container,
    })
    local right = new("Frame", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.new(0, 0, 1, 0), AutomaticSize = AS.X, BackgroundTransparency = 1,
        ZIndex = 3, Parent = row,
    })
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = right,
    })
    return row, right
end

local function installAttachments(obj, right, name)
    function obj:AddKeybind(idx, info)
        return attachKeybind(obj, right, name, idx, info)
    end
    function obj:AddColorPicker(idx, info)
        return attachColorPicker(obj, right, idx, info)
    end
    return obj
end

function Groupbox:AddLabel(str)
    local row, right = makeRow(self, 14)
    local lbl = text(row, str, { Size = UDim2.fromScale(1, 1), TextColor3 = Theme.Text })
    local obj = { Type = "Label", Text = str }
    function obj:SetText(t)
        self.Text = t
        lbl.Text = t
    end
    return installAttachments(obj, right, str)
end

function Groupbox:AddDivider()
    local holder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 5), BackgroundTransparency = 1,
        LayoutOrder = self:_Next(), Parent = self.Container,
    })
    divider(holder, UDim2.new(1, 0, 0, 1), UDim2.fromOffset(0, 2))
end

function Groupbox:AddToggle(idx, info)
    info = info or {}
    local t = {
        Type = "Toggle", Text = info.Text or tostring(idx), Value = false,
        Changed = {}, Callback = info.Callback,
    }
    local row, right = makeRow(self, 14)
    local _, boxInner = bordered(row, { Size = UDim2.fromOffset(10, 10), Position = UDim2.fromOffset(0, 2) })
    boxInner.BackgroundColor3 = Theme.Field
    local fill = new("Frame", {
        Size = UDim2.new(1, -2, 1, -2), Position = UDim2.fromOffset(1, 1),
        BackgroundColor3 = Theme.White, Visible = false, Parent = boxInner,
    })
    gradient(fill, FillSequence, 90, false)
    local lbl = text(row, t.Text, { Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(16, 0) })
    local hit = new("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 2, Parent = row,
    })

    function t:SetValue(v, silent)
        v = v and true or false
        if self.Value == v then return end
        self.Value = v
        fill.Visible = v
        if self.Keybind then
            Library:RefreshKeybindList()
        end
        if not silent then
            fire(self, v)
        end
    end

    function t:OnChanged(fn)
        table.insert(self.Changed, fn)
    end

    hit.MouseButton1Click:Connect(function() t:SetValue(not t.Value) end)
    hit.MouseEnter:Connect(function() lbl.TextColor3 = Theme.White end)
    hit.MouseLeave:Connect(function() lbl.TextColor3 = Theme.Text end)

    if info.Default then
        t.Value = true
        fill.Visible = true
    end
    if idx then
        Library.Toggles[idx] = t
    end
    return installAttachments(t, right, t.Text)
end

function Groupbox:AddButton(str, callback)
    local holder = stack(self)
    local _, inner = bordered(holder, { Size = UDim2.new(1, 0, 0, 18) })
    inner.BackgroundColor3 = Theme.Field
    local btn = new("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = str,
        TextColor3 = Theme.Text, Parent = inner,
    })
    local obj = { Type = "Button", Callback = callback, Changed = {} }
    function obj:SetText(t) btn.Text = t end
    btn.MouseEnter:Connect(function() tween(inner, 0.1, { BackgroundColor3 = Theme.FieldHover }) end)
    btn.MouseLeave:Connect(function() tween(inner, 0.1, { BackgroundColor3 = Theme.Field }) end)
    btn.MouseButton1Click:Connect(function()
        if obj.Callback then task.spawn(obj.Callback) end
    end)
    return obj
end

function Groupbox:AddSlider(idx, info)
    info = info or {}
    local s = {
        Type = "Slider", Text = info.Text or tostring(idx),
        Min = info.Min or 0, Max = info.Max or 100,
        Rounding = info.Rounding or 0, Suffix = info.Suffix or "",
        Changed = {}, Callback = info.Callback,
    }
    s.Value = math.clamp(info.Default or s.Min, s.Min, s.Max)

    local holder = stack(self)
    local _, inner = bordered(holder, { Size = UDim2.new(1, 0, 0, 16) })
    inner.BackgroundColor3 = Theme.Field
    local fill = new("Frame", {
        Size = UDim2.fromScale(0, 1), BackgroundColor3 = Theme.White, ZIndex = 2, Parent = inner,
    })
    gradient(fill, FillSequence, 0, false)
    local lbl = text(inner, "", {
        Size = UDim2.fromScale(1, 1), TextXAlignment = TXA.Center,
        TextStrokeColor3 = Theme.Black, TextStrokeTransparency = 0.4, ZIndex = 3,
    })
    local hit = new("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 4, Parent = inner,
    })

    local function render()
        local range = s.Max - s.Min
        local pct = range > 0 and (s.Value - s.Min) / range or 0
        fill.Size = UDim2.fromScale(pct, 1)
        lbl.Text = string.format("%s: %." .. s.Rounding .. "f%s", s.Text, s.Value, s.Suffix)
    end

    function s:SetValue(v, silent)
        v = tonumber(v) or self.Min
        local mult = 10 ^ self.Rounding
        v = math.clamp(math.floor(v * mult + 0.5) / mult, self.Min, self.Max)
        if v == self.Value and silent ~= "force" then
            render()
            return
        end
        self.Value = v
        render()
        if not silent then
            fire(self, v)
        end
    end

    function s:OnChanged(fn)
        table.insert(self.Changed, fn)
    end

    hit.MouseButton1Down:Connect(function()
        local function update(m)
            local pct = math.clamp((m.X - inner.AbsolutePosition.X) / math.max(inner.AbsoluteSize.X, 1), 0, 1)
            s:SetValue(s.Min + pct * (s.Max - s.Min))
        end
        Library.ActiveDrag = update
        update(UserInputService:GetMouseLocation())
    end)

    render()
    if idx then
        Library.Options[idx] = s
    end
    return s
end

function Groupbox:AddDropdown(idx, info)
    info = info or {}
    local d = {
        Type = "Dropdown", Values = info.Values or {}, Multi = info.Multi and true or false,
        Text = info.Text, Changed = {}, Callback = info.Callback,
    }

    local function setInitial()
        if d.Multi then
            d.Value = {}
            for _, v in ipairs(info.Default or {}) do
                d.Value[v] = true
            end
        else
            local def = info.Default
            if type(def) == "number" and d.Values[def] ~= nil then
                d.Value = d.Values[def]
            else
                d.Value = def
            end
        end
    end
    setInitial()

    local holder = stack(self)
    if info.Text then
        text(holder, info.Text, { Size = UDim2.new(1, 0, 0, 12), TextColor3 = Theme.TextDim, LayoutOrder = 1 })
    end
    local outer, inner = bordered(holder, { Size = UDim2.new(1, 0, 0, 18), LayoutOrder = 2 })
    inner.BackgroundColor3 = Theme.Field
    local valueLbl = text(inner, "", {
        Size = UDim2.new(1, -22, 1, 0), Position = UDim2.fromOffset(6, 0), TextTruncate = Enum.TextTruncate.AtEnd,
    })
    text(inner, "v", {
        Size = UDim2.new(0, 12, 1, 0), Position = UDim2.new(1, -14, 0, 0),
        TextXAlignment = TXA.Center, TextColor3 = Theme.TextDim,
    })
    local btn = new("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 2, Parent = inner,
    })

    local function display()
        if d.Multi then
            local picked = {}
            for _, v in ipairs(d.Values) do
                if d.Value[v] then picked[#picked + 1] = tostring(v) end
            end
            valueLbl.Text = #picked > 0 and table.concat(picked, ", ") or "--"
        else
            valueLbl.Text = d.Value ~= nil and tostring(d.Value) or "--"
        end
    end

    function d:SetValue(v, silent)
        if self.Multi then
            self.Value = {}
            for k, on in pairs(v or {}) do
                if on == true then self.Value[k] = true end
            end
        else
            self.Value = v
        end
        display()
        if not silent then
            fire(self, self.Value)
        end
    end

    function d:SetValues(values)
        self.Values = values or {}
        self:SetValue(self.Multi and {} or nil, true)
    end

    function d:OnChanged(fn)
        table.insert(self.Changed, fn)
    end

    btn.MouseEnter:Connect(function() tween(inner, 0.1, { BackgroundColor3 = Theme.FieldHover }) end)
    btn.MouseLeave:Connect(function() tween(inner, 0.1, { BackgroundColor3 = Theme.Field }) end)
    btn.MouseButton1Click:Connect(function()
        if Library.OpenPopup and Library.OpenPopup.Key == d then
            Library:ClosePopup()
            return
        end
        Library:ClosePopup()

        local count = #d.Values
        if count == 0 then return end
        local rows = math.min(count, 8)
        local w, h = outer.AbsoluteSize.X, rows * 16 + 2
        local pop, pin = bordered(Library.PopupHolder, {
            Size = UDim2.fromOffset(w, h), Position = popupPosition(outer, w, h),
        })
        pin.BackgroundColor3 = Theme.Field
        local list = new("ScrollingFrame", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
            CanvasSize = UDim2.fromOffset(0, count * 16), ScrollBarThickness = 2,
            ScrollBarImageColor3 = Theme.TextDim, Parent = pin,
        })
        local items = {}
        local function paint()
            for value, item in pairs(items) do
                local selected
                if d.Multi then selected = d.Value[value] else selected = d.Value == value end
                item.TextColor3 = selected and Theme.White or Theme.TextDim
            end
        end
        for i, value in ipairs(d.Values) do
            local item = new("TextButton", {
                Text = tostring(value), BackgroundTransparency = 1, TextXAlignment = TXA.Left,
                Size = UDim2.new(1, 0, 0, 16), Position = UDim2.fromOffset(0, (i - 1) * 16),
                TextColor3 = Theme.TextDim, Parent = list,
            })
            padding(item, 6, 0, 0, 0)
            items[value] = item
            item.MouseButton1Click:Connect(function()
                if d.Multi then
                    local nv = {}
                    for k in pairs(d.Value) do nv[k] = true end
                    nv[value] = not nv[value] or nil
                    d:SetValue(nv)
                    paint()
                else
                    d:SetValue(value)
                    Library:ClosePopup()
                end
            end)
        end
        paint()
        Library.OpenPopup = { Frame = pop, Owner = outer, Key = d }
    end)

    display()
    if idx then
        Library.Options[idx] = d
    end
    return d
end

function Groupbox:AddInput(idx, info)
    info = info or {}
    local o = { Type = "Input", Value = info.Default or "", Changed = {}, Callback = info.Callback }
    local holder = stack(self)
    if info.Text then
        text(holder, info.Text, { Size = UDim2.new(1, 0, 0, 12), TextColor3 = Theme.TextDim, LayoutOrder = 1 })
    end
    local _, inner = bordered(holder, { Size = UDim2.new(1, 0, 0, 18), LayoutOrder = 2 })
    inner.BackgroundColor3 = Theme.Field
    local box = new("TextBox", {
        Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(6, 0), BackgroundTransparency = 1,
        Text = o.Value, PlaceholderText = info.Placeholder or "", PlaceholderColor3 = Theme.TextDim,
        TextColor3 = Theme.Text, TextXAlignment = TXA.Left, ClearTextOnFocus = false, Parent = inner,
    })

    function o:SetValue(v, silent)
        self.Value = tostring(v)
        box.Text = self.Value
        if not silent then fire(self, self.Value) end
    end
    function o:OnChanged(fn) table.insert(self.Changed, fn) end

    box.FocusLost:Connect(function()
        local t = box.Text
        if info.Numeric and not tonumber(t) then
            box.Text = o.Value
            return
        end
        o.Value = t
        fire(o, t)
    end)

    if idx then
        Library.Options[idx] = o
    end
    return o
end

----------------------------------------------------------------------
-- Window / Tabs
----------------------------------------------------------------------
local function newColumn(parent, size, position)
    local col = new("ScrollingFrame", {
        Size = size, Position = position, BackgroundTransparency = 1,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 2, ScrollBarImageColor3 = Theme.TextDim, Parent = parent,
    })
    new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = col })
    return col
end

local function newGroupbox(column, name)
    local _, inner = bordered(column, {
        Size = UDim2.new(1, -4, 0, 0), AutomaticSize = AS.Y, LayoutOrder = #column:GetChildren(),
    })
    inner.BackgroundColor3 = Theme.Surface
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = inner })
    local title = text(inner, name, { Size = UDim2.new(1, 0, 0, 18), LayoutOrder = 1, TextColor3 = Theme.White })
    padding(title, 6, 0, 0, 0)
    divider(inner, UDim2.new(1, 0, 0, 1)).LayoutOrder = 2
    local container = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = AS.Y, BackgroundTransparency = 1,
        LayoutOrder = 3, Parent = inner,
    })
    padding(container, 6, 6, 6, 6)
    new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = container })
    return setmetatable({ Container = container, Name = name, Count = 0 }, Groupbox)
end

function Library:CreateWindow(info)
    info = info or {}
    local win = { Tabs = {}, Library = self }
    local size = info.Size or Vector2.new(520, 560)
    local vp = viewport()
    local pos = info.Position or UDim2.fromOffset(
        math.floor((vp.X - size.X) / 2), math.floor((vp.Y - size.Y) / 2))

    local outer, inner = bordered(screenGui, { Size = UDim2.fromOffset(size.X, size.Y), Position = pos })
    win.Outer = outer

    local titlebar = new("Frame", {
        Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, Active = true, Parent = inner,
    })
    text(titlebar, info.Title or "ImUI", { Size = UDim2.new(1, -8, 1, 0), Position = UDim2.fromOffset(8, 0) })
    divider(inner, UDim2.new(1, 0, 0, 1), UDim2.fromOffset(0, 20))

    local tabbar = new("Frame", {
        Position = UDim2.fromOffset(0, 21), Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1, Parent = inner,
    })
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder, Parent = tabbar,
    })
    divider(inner, UDim2.new(1, 0, 0, 1), UDim2.fromOffset(0, 41))

    local content = new("Frame", {
        Position = UDim2.fromOffset(0, 42), Size = UDim2.new(1, 0, 1, -42),
        BackgroundTransparency = 1, Parent = inner,
    })
    padding(content, 6, 6, 6, 6)

    makeDraggable(titlebar, outer)

    function win:SelectTab(tab)
        for _, t in ipairs(self.Tabs) do
            local on = t == tab
            t.Page.Visible = on
            t.Underline.Visible = on
            t.Button.TextColor3 = on and Theme.White or Theme.TextDim
        end
        Library:ClosePopup()
    end

    function win:AddTab(name)
        local tab = { Name = name, Window = self }
        tab.Button = new("TextButton", {
            Text = "  " .. name .. "  ", TextColor3 = Theme.TextDim, BackgroundTransparency = 1,
            AutomaticSize = AS.X, Size = UDim2.new(0, 0, 1, 0), LayoutOrder = #self.Tabs + 1, Parent = tabbar,
        })
        tab.Underline = divider(tab.Button, UDim2.new(1, 0, 0, 1), UDim2.new(0, 0, 1, -1))
        tab.Underline.Visible = false
        tab.Page = new("Frame", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = content,
        })
        tab.Left = newColumn(tab.Page, UDim2.new(0.5, -3, 1, 0), UDim2.fromScale(0, 0))
        tab.Right = newColumn(tab.Page, UDim2.new(0.5, -3, 1, 0), UDim2.new(0.5, 3, 0, 0))

        function tab:AddLeftGroupbox(n) return newGroupbox(self.Left, n) end
        function tab:AddRightGroupbox(n) return newGroupbox(self.Right, n) end

        tab.Button.MouseButton1Click:Connect(function() win:SelectTab(tab) end)
        table.insert(self.Tabs, tab)
        if #self.Tabs == 1 then
            self:SelectTab(tab)
        end
        return tab
    end

    table.insert(self.Windows, win)
    outer.Visible = self.Visible
    return win
end

function Library:Toggle(v)
    if v == nil then v = not self.Visible end
    self.Visible = v and true or false
    self:ClosePopup()
    for _, w in ipairs(self.Windows) do
        w.Outer.Visible = self.Visible
    end
end

function Library:Unload()
    if self.Unloaded then return end
    self.Unloaded = true
    if self.OnUnload then
        pcall(self.OnUnload)
    end
    for _, c in ipairs(self.Connections) do
        pcall(function() c:Disconnect() end)
    end
    self.Listening = nil
    self.ActiveDrag = nil
    if self.ScreenGui then
        self.ScreenGui:Destroy()
    end
    if genv.ImUI == self then
        genv.ImUI = nil
    end
end

----------------------------------------------------------------------
-- Frame loop: border animation, fps, gradient list pruning
----------------------------------------------------------------------
do
    local acc, frames = 0, 0
    connect(RunService.RenderStepped, function(dt)
        if Library.AnimateBorder then
            for _, g in ipairs(Library.Gradients) do
                if g.Parent then
                    g.Rotation = (g.Rotation + dt * 30) % 360
                end
            end
        end
        acc += dt
        frames += 1
        if acc >= 0.5 then
            local fps = math.floor(frames / acc + 0.5)
            acc, frames = 0, 0
            Library:_UpdateWatermark(fps)
            for i = #Library.Gradients, 1, -1 do
                if not Library.Gradients[i].Parent then
                    table.remove(Library.Gradients, i)
                end
            end
        end
    end)
end

genv.ImUI = Library

return Library
