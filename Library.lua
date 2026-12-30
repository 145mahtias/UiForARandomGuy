--[[
    ImUI.lua - ImGui / LinoriaLib-style dark UI for Roblox executors (Luau)

    Style:
      * sharp corners everywhere (no UICorner)
      * windows, groupboxes, buttons, dropdowns, inputs, watermark and keybind list
        use a smooth white -> dark gradient outline
      * toggle boxes and sliders are FLAT: solid outline, solid accent fill, no gradient
        (Config.FlatControlBorders = false brings the gradient outline back on those two)
      * one accent color drives every highlight (Config.Accent / Library:SetAccent)
      * font: ProggyClean, 12px (see Config.FontFileName / Config.FontUrl)
      * watermark and keybind list share one panel style (accent top line, soft body gradient)
      * keybind list: LinoriaLib layout, one line per bind "[E] Name (Mode)", white when
        active / grey when off, centered above the middle of the screen (Config.KeybindListPosition)
      * default theme is black and white (Config.Accent = white)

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
    Accent = Color3.fromRGB(255, 255, 255),   -- black & white theme; any Color3 works
    BorderRotation = 45,                 -- gradient angle of outlines (degrees)
    AnimateBorder = false,               -- slowly rotate outline gradients
    FlatControlBorders = true,           -- toggle boxes and sliders: solid outline, no gradient
    WatermarkText = "ImUI",
    WatermarkFps = true,
    WatermarkTime = true,
    WatermarkPosition = UDim2.fromOffset(10, 10),
    KeybindListAnchor = Vector2.new(0.5, 0),
    KeybindListPosition = UDim2.fromScale(0.5, 0.3), -- centered, above the middle
    KeybindListMinWidth = 170,
    KeybindListOnlyActive = false,       -- true: list only keybinds that are currently on
}

-- Optional overrides: set getgenv().ImUIConfig = { FontSize = 13, ... } before loading this file.
if type(genv.ImUIConfig) == "table" then
    for k, v in pairs(genv.ImUIConfig) do
        Config[k] = v
    end
end

local Theme = {
    Background = Color3.fromRGB(13, 13, 13),
    BackgroundTop = Color3.fromRGB(23, 23, 23),
    Surface = Color3.fromRGB(18, 18, 18),
    SurfaceTop = Color3.fromRGB(25, 25, 25),
    Dark = Color3.fromRGB(10, 10, 10),
    Field = Color3.fromRGB(27, 27, 27),
    FieldHover = Color3.fromRGB(40, 40, 40),
    Text = Color3.fromRGB(215, 215, 215),
    TextDim = Color3.fromRGB(130, 130, 130),
    TextFaint = Color3.fromRGB(85, 85, 85),
    White = Color3.new(1, 1, 1),
    Black = Color3.new(0, 0, 0),
    Accent = Config.Accent,
    Outline = Color3.fromRGB(58, 58, 58),       -- flat outline (toggle box, slider)
    OutlineHover = Color3.fromRGB(125, 125, 125),
    Off = Color3.fromRGB(52, 52, 52),
    GradientLight = Color3.new(1, 1, 1),
    GradientDark = Color3.fromRGB(22, 22, 22),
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

local function esc(s)
    return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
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

-- subtle vertical body gradient (dark, not an outline)
local function softFill(frame, top, bottom)
    frame.BackgroundColor3 = Theme.White
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new(top, bottom)
    g.Rotation = 90
    g.Parent = frame
    return g
end

local function padding(parent, l, r, t, b)
    return new("UIPadding", {
        PaddingLeft = UDim.new(0, l), PaddingRight = UDim.new(0, r),
        PaddingTop = UDim.new(0, t), PaddingBottom = UDim.new(0, b),
        Parent = parent,
    })
end

-- everything that follows the accent color
local AccentRefs = {}

-- sliders currently gliding toward their value; stepped once per frame by the frame loop
local Animating = {}

local function accent(inst, prop)
    prop = prop or "BackgroundColor3"
    inst[prop] = Theme.Accent
    table.insert(AccentRefs, { inst = inst, prop = prop })
    return inst
end

-- 1px outline: returns the outline frame (outer) and the frame that holds content (inner).
-- props.Flat = true -> solid outline, no gradient.
local function bordered(parent, props, rotation)
    props = props or {}
    local auto = props.AutomaticSize or AS.None
    local outer = new("Frame", {
        BackgroundColor3 = props.Flat and Theme.Outline or Theme.White,
        Size = props.Size or UDim2.new(),
        Position = props.Position or UDim2.new(),
        AnchorPoint = props.AnchorPoint or Vector2.zero,
        AutomaticSize = auto,
        LayoutOrder = props.LayoutOrder or 0,
        ZIndex = props.ZIndex or 1,
        Parent = parent,
    })
    if not props.Flat then
        gradient(outer, BorderSequence, rotation or Config.BorderRotation, true)
    end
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

-- panel used by watermark and keybind list: outline + soft body + accent top line
local function makePanel(props)
    local outer, inner = bordered(Library.ScreenGui, props)
    softFill(inner, Theme.BackgroundTop, Theme.Background)
    local line = new("Frame", { Size = UDim2.new(1, 0, 0, 2), ZIndex = 5, Parent = outer })
    accent(line)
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

-- Grows a popup open (downwards, or upwards when it had to flip above its anchor)
-- and returns a function that shrinks it closed and destroys it.
local function animatePopup(pop, w, h, finalPos, anchorY)
    local up = finalPos.Y.Offset < anchorY
    pop.ClipsDescendants = true
    if up then
        pop.AnchorPoint = Vector2.new(0, 1)
        pop.Position = UDim2.fromOffset(finalPos.X.Offset, finalPos.Y.Offset + h)
    else
        pop.Position = finalPos
    end
    pop.Size = UDim2.fromOffset(w, 0)
    TweenService:Create(pop, TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
        Size = UDim2.fromOffset(w, h),
    }):Play()
    return function()
        TweenService:Create(pop, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
            Size = UDim2.fromOffset(w, 0),
        }):Play()
        task.delay(0.13, function() pop:Destroy() end)
    end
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
        if p.Close then
            p.Close()
        elseif p.Frame then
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
-- Fixed height, width fitted to the text (no AutomaticSize, so nothing can feed back and balloon).
----------------------------------------------------------------------
do
    local outer, inner = makePanel({
        Size = UDim2.fromOffset(120, 24),
        Position = Config.WatermarkPosition,
    })
    outer.Active = true
    local label = text(inner, "", {
        Size = UDim2.new(1, -18, 1, -2), Position = UDim2.fromOffset(9, 2),
        RichText = true, TextColor3 = Theme.Text,
    })
    local function fit()
        outer.Size = UDim2.fromOffset(math.ceil(label.TextBounds.X) + 18 + 2, 24)
    end
    label:GetPropertyChangedSignal("TextBounds"):Connect(fit)
    makeDraggable(outer, outer)
    Library.Watermark = {
        Frame = outer, Label = label, Text = Config.WatermarkText,
        ShowFps = Config.WatermarkFps, ShowTime = Config.WatermarkTime, Fps = nil,
    }
end

function Library:_UpdateWatermark(fps)
    local w = self.Watermark
    if not w then return end
    w.Fps = fps or w.Fps
    local parts = {
        string.format('<font color="#%s">%s</font>', Theme.Accent:ToHex(), esc(w.Text)),
    }
    if w.ShowFps and w.Fps then
        parts[#parts + 1] = string.format("%d fps", w.Fps)
    end
    if w.ShowTime then
        parts[#parts + 1] = os.date("%H:%M:%S")
    end
    w.Label.Text = table.concat(parts, '  <font color="#555555">|</font>  ')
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
-- Keybind list (LinoriaLib layout, same panel as the watermark)
--   header "keybinds" / divider / one line per bind:  [E] Feature A (Toggle)
--   active = white text + 2px tick, inactive = grey.
-- Explicitly sized from measured text: the first version used AutomaticSize with
-- scale-sized children, which made the panel balloon to the full screen width.
----------------------------------------------------------------------
local KB_HEADER, KB_ROW, KB_VPAD, KB_HPAD, KB_TEXT_X = 22, 14, 6, 8, 10

do
    local minW = Config.KeybindListMinWidth
    local outer, inner = makePanel({
        Size = UDim2.fromOffset(minW, KB_HEADER + 1 + KB_VPAD * 2 + KB_ROW + 2),
        Position = Config.KeybindListPosition,
        AnchorPoint = Config.KeybindListAnchor,
    })
    local header = new("Frame", {
        Size = UDim2.new(1, 0, 0, KB_HEADER), BackgroundTransparency = 1, Active = true, Parent = inner,
    })
    text(header, "keybinds", {
        Size = UDim2.new(1, 0, 1, -2), Position = UDim2.fromOffset(0, 2),
        TextXAlignment = TXA.Center, TextColor3 = Theme.White,
    })
    divider(inner, UDim2.new(1, 0, 0, 1), UDim2.fromOffset(0, KB_HEADER))
    local body = new("Frame", {
        Size = UDim2.new(1, 0, 1, -(KB_HEADER + 1)), Position = UDim2.fromOffset(0, KB_HEADER + 1),
        BackgroundTransparency = 1, Parent = inner,
    })
    makeDraggable(header, outer)
    Library.KeybindList = {
        Frame = outer, Body = body, Labels = {}, Rows = 1,
        MinWidth = minW, OnlyActive = Config.KeybindListOnlyActive,
    }
end

function Library:_FitKeybindList()
    local kl = self.KeybindList
    if not kl then return end
    local widest = 0
    for _, lbl in ipairs(kl.Labels) do
        if lbl.Parent then
            widest = math.max(widest, lbl.TextBounds.X)
        end
    end
    local w = math.max(kl.MinWidth, math.ceil(widest) + KB_TEXT_X + KB_HPAD * 2 + 2)
    local h = KB_HEADER + 1 + KB_VPAD * 2 + math.max(kl.Rows, 1) * KB_ROW + 2
    kl.Frame.Size = UDim2.fromOffset(w, h)
end

function Library:RefreshKeybindList()
    local kl = self.KeybindList
    if not kl then return end
    for _, c in ipairs(kl.Body:GetChildren()) do
        c:Destroy()
    end
    kl.Labels = {}
    local count = 0

    local function addRow(str, active)
        count += 1
        local row = new("Frame", {
            Size = UDim2.new(1, 0, 0, KB_ROW), BackgroundTransparency = 1,
            Position = UDim2.fromOffset(0, KB_VPAD + (count - 1) * KB_ROW), Parent = kl.Body,
        })
        if active then
            new("Frame", {
                Size = UDim2.fromOffset(2, 8), Position = UDim2.fromOffset(KB_HPAD, 3),
                BackgroundColor3 = Theme.Accent, Parent = row,
            })
        end
        local lbl = text(row, str, {
            Size = UDim2.new(1, -(KB_HPAD * 2 + KB_TEXT_X), 1, 0),
            Position = UDim2.fromOffset(KB_HPAD + KB_TEXT_X, 0),
            TextColor3 = active and Theme.White or Theme.TextDim,
        })
        table.insert(kl.Labels, lbl)
        lbl:GetPropertyChangedSignal("TextBounds"):Connect(function() self:_FitKeybindList() end)
    end

    for _, kb in ipairs(self.Keybinds) do
        if kb.Key ~= nil then
            local active = kb:GetState()
            if active or not kl.OnlyActive then
                addRow(string.format("[%s] %s (%s)", keyName(kb.Key), kb.Name, kb.Mode), active)
            end
        end
    end
    if count == 0 then
        addRow(kl.OnlyActive and "no active keybinds" or "nothing bound", false)
    end
    kl.Rows = count
    self:_FitKeybindList()
end

function Library:SetKeybindListVisible(v)
    self.KeybindList.Frame.Visible = v and true or false
end

function Library:SetKeybindListOnlyActive(v)
    self.KeybindList.OnlyActive = v and true or false
    self:RefreshKeybindList()
end

Library:RefreshKeybindList()

function Library:SetAccent(color)
    Theme.Accent = color
    for i = #AccentRefs, 1, -1 do
        local r = AccentRefs[i]
        if r.inst.Parent then
            r.inst[r.prop] = color
        else
            table.remove(AccentRefs, i)
        end
    end
    self:_UpdateWatermark()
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
        btn.TextColor3 = Theme.TextDim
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
            owner:SetValue(v) -- the toggle's Changed hook below fires this keybind's callbacks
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
        local other = Library.Listening
        if other and other ~= kb then
            Library.Listening = nil
            other:SetKey(other.Key)
        end
        Library.Listening = kb
        btn.Text = "[...]"
        btn.TextColor3 = Theme.Accent
    end)
    btn.MouseButton2Click:Connect(function()
        local i = table.find(MODES, kb.Mode) or 1
        kb:SetMode(MODES[i % #MODES + 1])
    end)
    btn.MouseEnter:Connect(function()
        if Library.Listening ~= kb then btn.TextColor3 = Theme.White end
    end)
    btn.MouseLeave:Connect(function()
        if Library.Listening ~= kb then btn.TextColor3 = Theme.TextDim end
    end)

    refreshText()
    table.insert(Library.Keybinds, kb)
    if idx then
        Library.Options[idx] = kb
    end
    if owner then
        owner.Keybind = kb
        if owner.Type == "Toggle" then
            table.insert(owner.Changed, function(v) fire(kb, v) end)
        end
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

    local swatchOuter, swatchInner = bordered(right, { Size = UDim2.fromOffset(20, 10), LayoutOrder = 1 })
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

        local w, h = 152, 132
        local pop, pin = bordered(Library.PopupHolder, {
            Size = UDim2.fromOffset(w, h), Position = popupPosition(swatchOuter, w, h),
        })
        pin.BackgroundColor3 = Theme.Surface

        local sv = new("Frame", {
            Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(122, 100),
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
            Position = UDim2.fromOffset(134, 6), Size = UDim2.fromOffset(12, 100),
            BackgroundColor3 = Theme.White, Parent = pin,
        })
        new("UIGradient", { Color = HueSequence, Rotation = 90, Parent = hue })
        local hueMark = new("Frame", {
            Size = UDim2.new(1, 0, 0, 2), AnchorPoint = Vector2.new(0, 0.5),
            BackgroundColor3 = Theme.White, ZIndex = 4, Parent = hue,
        })
        new("UIStroke", { Color = Theme.Black, Thickness = 1, Parent = hueMark })

        local hex = text(pin, "", {
            Position = UDim2.fromOffset(6, 110), Size = UDim2.new(1, -12, 0, 16),
            TextXAlignment = TXA.Center, TextColor3 = Theme.TextDim,
        })

        local function refresh()
            sv.BackgroundColor3 = Color3.fromHSV(cp.H, 1, 1)
            svMark.Position = UDim2.fromScale(cp.S, 1 - cp.V)
            hueMark.Position = UDim2.fromScale(0, cp.H)
            hex.Text = "#" .. cp.Value:ToHex():upper()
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
        Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = right,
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

-- Flat toggle box: solid outline, solid accent fill, no gradient.
function Groupbox:AddToggle(idx, info)
    info = info or {}
    local t = {
        Type = "Toggle", Text = info.Text or tostring(idx), Value = false,
        Changed = {}, Callback = info.Callback,
    }
    local row, right = makeRow(self, 14)
    local box, boxInner = bordered(row, {
        Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(0, 1), Flat = Config.FlatControlBorders,
    })
    boxInner.BackgroundColor3 = Theme.Field
    local fill = new("Frame", {
        Size = UDim2.new(1, -2, 1, -2), Position = UDim2.fromOffset(1, 1),
        BackgroundTransparency = 1, Parent = boxInner,
    })
    accent(fill)
    local lbl = text(row, t.Text, {
        Size = UDim2.new(1, -18, 1, 0), Position = UDim2.fromOffset(18, 0), TextColor3 = Theme.TextDim,
    })
    local hit = new("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 2, Parent = row,
    })

    local hovered = false
    local function paint(animate)
        local labelColor = hovered and Theme.White or (t.Value and Theme.Text or Theme.TextDim)
        local fillT = t.Value and 0 or 1
        if animate then
            tween(lbl, 0.1, { TextColor3 = labelColor })
            tween(fill, 0.12, { BackgroundTransparency = fillT })
            if Config.FlatControlBorders then
                tween(box, 0.1, { BackgroundColor3 = hovered and Theme.OutlineHover or Theme.Outline })
            end
        else
            lbl.TextColor3 = labelColor
            fill.BackgroundTransparency = fillT
        end
    end

    function t:SetValue(v, silent)
        v = v and true or false
        if self.Value == v then return end
        self.Value = v
        paint(true)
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
    hit.MouseEnter:Connect(function() hovered = true; paint(true) end)
    hit.MouseLeave:Connect(function() hovered = false; paint(true) end)

    if info.Default then
        t.Value = true
    end
    paint(false)
    if idx then
        Library.Toggles[idx] = t
    end
    return installAttachments(t, right, t.Text)
end

function Groupbox:AddButton(str, callback)
    local outer, inner = bordered(self.Container, {
        Size = UDim2.new(1, 0, 0, 22), LayoutOrder = self:_Next(),
    })
    inner.BackgroundColor3 = Theme.Field
    local btn = new("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = str,
        TextColor3 = Theme.Text, Parent = inner,
    })
    local obj = { Type = "Button", Callback = callback, Changed = {} }
    function obj:SetText(t) btn.Text = t end
    btn.MouseEnter:Connect(function()
        tween(inner, 0.1, { BackgroundColor3 = Theme.FieldHover })
        tween(btn, 0.1, { TextColor3 = Theme.White })
    end)
    btn.MouseLeave:Connect(function()
        tween(inner, 0.1, { BackgroundColor3 = Theme.Field })
        tween(btn, 0.1, { TextColor3 = Theme.Text })
    end)
    btn.MouseButton1Down:Connect(function() inner.BackgroundColor3 = Theme.Off end)
    btn.MouseButton1Up:Connect(function() tween(inner, 0.1, { BackgroundColor3 = Theme.FieldHover }) end)
    btn.MouseButton1Click:Connect(function()
        if obj.Callback then task.spawn(obj.Callback) end
    end)
    return obj
end

-- Flat slider: name left, value right, thin bar with solid accent fill, no gradient.
function Groupbox:AddSlider(idx, info)
    info = info or {}
    local s = {
        Type = "Slider", Text = info.Text or tostring(idx),
        Min = info.Min or 0, Max = info.Max or 100,
        Rounding = info.Rounding or 0, Suffix = info.Suffix or "",
        Changed = {}, Callback = info.Callback,
    }
    s.Value = math.clamp(info.Default or s.Min, s.Min, s.Max)

    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 27), BackgroundTransparency = 1,
        LayoutOrder = self:_Next(), Parent = self.Container,
    })
    local nameLbl = text(row, s.Text, { Size = UDim2.new(1, 0, 0, 12), TextColor3 = Theme.TextDim })
    local valueLbl = text(row, "", {
        Size = UDim2.new(1, 0, 0, 12), TextXAlignment = TXA.Right, TextColor3 = Theme.Text,
    })
    local bar, barInner = bordered(row, {
        Size = UDim2.new(1, 0, 0, 11), Position = UDim2.fromOffset(0, 16), Flat = Config.FlatControlBorders,
    })
    barInner.BackgroundColor3 = Theme.Field
    local fill = new("Frame", {
        Size = UDim2.fromScale(0, 1), ZIndex = 2, Parent = barInner,
    })
    accent(fill)
    local hit = new("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 4, Parent = row,
    })

    local function pctOf(v)
        local range = s.Max - s.Min
        return range > 0 and (v - s.Min) / range or 0
    end
    s.Shown = pctOf(s.Value) -- what the fill currently displays (0..1), glides toward the value
    fill.Size = UDim2.fromScale(s.Shown, 1)

    -- exponential smoothing, frame-rate independent; returns true once settled
    function s:_Step(dt)
        local target = pctOf(self.Value)
        local diff = target - self.Shown
        if math.abs(diff) < 0.0005 then
            self.Shown = target
            fill.Size = UDim2.fromScale(target, 1)
            return true
        end
        self.Shown += diff * (1 - math.exp(-math.min(dt, 0.1) * 20))
        fill.Size = UDim2.fromScale(self.Shown, 1)
        return false
    end

    local function render()
        valueLbl.Text = string.format("%." .. s.Rounding .. "f%s", s.Value, s.Suffix)
        Animating[s] = true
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

    local hovered, dragging = false, false
    local function paintHover()
        local on = hovered or dragging
        tween(nameLbl, 0.1, { TextColor3 = on and Theme.White or Theme.TextDim })
        if Config.FlatControlBorders then
            tween(bar, 0.1, { BackgroundColor3 = on and Theme.OutlineHover or Theme.Outline })
        end
    end
    hit.MouseEnter:Connect(function() hovered = true; paintHover() end)
    hit.MouseLeave:Connect(function() hovered = false; paintHover() end)

    hit.MouseButton1Down:Connect(function()
        dragging = true
        paintHover()
        local function update(m)
            local pct = math.clamp((m.X - barInner.AbsolutePosition.X) / math.max(barInner.AbsoluteSize.X, 1), 0, 1)
            s:SetValue(s.Min + pct * (s.Max - s.Min))
        end
        Library.ActiveDrag = update
        update(UserInputService:GetMouseLocation())
    end)
    connect(UserInputService.InputEnded, function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
            paintHover()
        end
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

    local hasTitle = info.Text ~= nil
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, hasTitle and 34 or 20), BackgroundTransparency = 1,
        LayoutOrder = self:_Next(), Parent = self.Container,
    })
    if hasTitle then
        text(row, info.Text, { Size = UDim2.new(1, 0, 0, 12), TextColor3 = Theme.TextDim })
    end
    local outer, inner = bordered(row, {
        Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, hasTitle and 14 or 0),
    })
    inner.BackgroundColor3 = Theme.Field
    local valueLbl = text(inner, "", {
        Size = UDim2.new(1, -24, 1, 0), Position = UDim2.fromOffset(7, 0), TextTruncate = Enum.TextTruncate.AtEnd,
    })
    local arrow = text(inner, "v", {
        Size = UDim2.new(0, 14, 1, 0), Position = UDim2.new(1, -16, 0, 0),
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
        local w, h = outer.AbsoluteSize.X, rows * 18 + 2
        local pop, pin = bordered(Library.PopupHolder, {
            Size = UDim2.fromOffset(w, 0),
        })
        pin.BackgroundColor3 = Theme.Field
        local closePopup = animatePopup(pop, w, h, popupPosition(outer, w, h), outer.AbsolutePosition.Y)
        local list = new("ScrollingFrame", {
            Size = UDim2.new(1, 0, 0, rows * 18), BackgroundTransparency = 1,
            CanvasSize = UDim2.fromOffset(0, count * 18), ScrollBarThickness = 2,
            ScrollBarImageColor3 = Theme.TextDim, Parent = pin,
        })
        local items = {}
        local function paint()
            for value, item in pairs(items) do
                local selected
                if d.Multi then selected = d.Value[value] else selected = d.Value == value end
                item.TextColor3 = selected and Theme.Accent or Theme.TextDim
            end
        end
        for i, value in ipairs(d.Values) do
            local item = new("TextButton", {
                Text = tostring(value), BackgroundColor3 = Theme.FieldHover, BackgroundTransparency = 1,
                TextXAlignment = TXA.Left, Size = UDim2.new(1, 0, 0, 18),
                Position = UDim2.fromOffset(0, (i - 1) * 18), TextColor3 = Theme.TextDim, Parent = list,
            })
            padding(item, 8, 0, 0, 0)
            items[value] = item
            item.MouseEnter:Connect(function() item.BackgroundTransparency = 0 end)
            item.MouseLeave:Connect(function() item.BackgroundTransparency = 1 end)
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
        arrow.Text = "^"
        Library.OpenPopup = {
            Frame = pop, Owner = outer, Key = d, Close = closePopup,
            OnClose = function() arrow.Text = "v" end,
        }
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
    local hasTitle = info.Text ~= nil
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, hasTitle and 34 or 20), BackgroundTransparency = 1,
        LayoutOrder = self:_Next(), Parent = self.Container,
    })
    if hasTitle then
        text(row, info.Text, { Size = UDim2.new(1, 0, 0, 12), TextColor3 = Theme.TextDim })
    end
    local _, inner = bordered(row, {
        Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, hasTitle and 14 or 0),
    })
    inner.BackgroundColor3 = Theme.Field
    local box = new("TextBox", {
        Size = UDim2.new(1, -14, 1, 0), Position = UDim2.fromOffset(7, 0), BackgroundTransparency = 1,
        Text = o.Value, PlaceholderText = info.Placeholder or "", PlaceholderColor3 = Theme.TextFaint,
        TextColor3 = Theme.Text, TextXAlignment = TXA.Left, ClearTextOnFocus = false, Parent = inner,
    })
    local focusLine = new("Frame", {
        Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1), ZIndex = 2,
        Visible = false, Parent = inner,
    })
    accent(focusLine)

    function o:SetValue(v, silent)
        self.Value = tostring(v)
        box.Text = self.Value
        if not silent then fire(self, self.Value) end
    end
    function o:OnChanged(fn) table.insert(self.Changed, fn) end

    box.Focused:Connect(function()
        focusLine.Visible = true
        tween(inner, 0.1, { BackgroundColor3 = Theme.FieldHover })
    end)
    box.FocusLost:Connect(function()
        focusLine.Visible = false
        tween(inner, 0.1, { BackgroundColor3 = Theme.Field })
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
    new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = col })
    return col
end

local function newGroupbox(column, name)
    local _, inner = bordered(column, {
        Size = UDim2.new(1, -4, 0, 0), AutomaticSize = AS.Y, LayoutOrder = #column:GetChildren(),
    })
    softFill(inner, Theme.SurfaceTop, Theme.Surface)
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = inner })

    local title = new("Frame", {
        Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, LayoutOrder = 1, Parent = inner,
    })
    accent(new("Frame", { Size = UDim2.fromOffset(2, 8), Position = UDim2.fromOffset(7, 6), Parent = title }))
    text(title, name, {
        Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(15, 0), TextColor3 = Theme.White,
    })
    divider(inner, UDim2.new(1, 0, 0, 1)).LayoutOrder = 2

    local container = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = AS.Y, BackgroundTransparency = 1,
        LayoutOrder = 3, Parent = inner,
    })
    padding(container, 8, 8, 7, 8)
    new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = container })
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
    softFill(inner, Theme.BackgroundTop, Theme.Background)
    win.Outer = outer

    accent(new("Frame", { Size = UDim2.new(1, 0, 0, 2), ZIndex = 5, Parent = outer }))

    local titlebar = new("Frame", {
        Size = UDim2.new(1, 0, 0, 25), BackgroundTransparency = 1, Active = true, Parent = inner,
    })
    text(titlebar, info.Title or "ImUI", {
        Size = UDim2.new(1, -20, 1, -2), Position = UDim2.fromOffset(10, 2), TextColor3 = Theme.White,
    })
    if self.ToggleKey then
        text(titlebar, "[" .. keyName(self.ToggleKey) .. "] hide", {
            Size = UDim2.new(1, -20, 1, -2), Position = UDim2.fromOffset(0, 2),
            TextXAlignment = TXA.Right, TextColor3 = Theme.TextFaint,
        })
    end
    divider(inner, UDim2.new(1, 0, 0, 1), UDim2.fromOffset(0, 25))

    local tabbar = new("Frame", {
        Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 0, 22),
        BackgroundColor3 = Theme.Dark, Parent = inner,
    })
    divider(inner, UDim2.new(1, 0, 0, 1), UDim2.fromOffset(0, 48))

    local content = new("Frame", {
        Position = UDim2.fromOffset(0, 49), Size = UDim2.new(1, 0, 1, -49),
        BackgroundTransparency = 1, Parent = inner,
    })
    padding(content, 8, 8, 8, 8)

    makeDraggable(titlebar, outer)

    local function layoutTabs()
        local n = #win.Tabs
        for i, t in ipairs(win.Tabs) do
            t.Button.Position = UDim2.fromScale((i - 1) / n, 0)
            t.Button.Size = UDim2.fromScale(1 / n, 1)
        end
    end

    function win:SelectTab(tab)
        self.Selected = tab
        for _, t in ipairs(self.Tabs) do
            local on = t == tab
            t.Page.Visible = on
            t.Underline.Visible = on
            t.Button.BackgroundTransparency = on and 0 or 1
            t.Button.TextColor3 = on and Theme.White or Theme.TextDim
        end
        Library:ClosePopup()
    end

    function win:AddTab(name)
        local tab = { Name = name, Window = self }
        tab.Button = new("TextButton", {
            Text = name, TextColor3 = Theme.TextDim, BackgroundColor3 = Theme.Surface,
            BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = tabbar,
        })
        tab.Underline = accent(new("Frame", {
            Size = UDim2.new(1, 0, 0, 2), Position = UDim2.new(0, 0, 1, -2), Visible = false, Parent = tab.Button,
        }))
        tab.Page = new("Frame", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = content,
        })
        tab.Left = newColumn(tab.Page, UDim2.new(0.5, -4, 1, 0), UDim2.fromScale(0, 0))
        tab.Right = newColumn(tab.Page, UDim2.new(0.5, -4, 1, 0), UDim2.new(0.5, 4, 0, 0))

        function tab:AddLeftGroupbox(n) return newGroupbox(self.Left, n) end
        function tab:AddRightGroupbox(n) return newGroupbox(self.Right, n) end

        tab.Button.MouseButton1Click:Connect(function() win:SelectTab(tab) end)
        tab.Button.MouseEnter:Connect(function()
            if win.Selected ~= tab then tab.Button.TextColor3 = Theme.Text end
        end)
        tab.Button.MouseLeave:Connect(function()
            if win.Selected ~= tab then tab.Button.TextColor3 = Theme.TextDim end
        end)

        table.insert(self.Tabs, tab)
        layoutTabs()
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
    if self.Listening then
        local kb = self.Listening
        self.Listening = nil
        kb:SetKey(kb.Key)
    end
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
    table.clear(AccentRefs)
    if self.ScreenGui then
        self.ScreenGui:Destroy()
    end
    if genv.ImUI == self then
        genv.ImUI = nil
    end
end

----------------------------------------------------------------------
-- Frame loop: border animation, fps / clock, gradient list pruning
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
        for slider in pairs(Animating) do
            if slider:_Step(dt) then
                Animating[slider] = nil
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
 