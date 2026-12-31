-- =====================================================================
--  MzD Hub v4.2 | UI.lua (Crystal-Obsidian Polish)
--  Glass-depth layout, sliding tab indicator, live event badges,
--  viewport auto-scaling, hover/feedback tweens & full v4.2 controls.
-- =====================================================================
return function(ctx)
    local ReplicatedStorage = ctx.ReplicatedStorage
    local TweenService = ctx.TweenService
    local UserInputService = ctx.UserInputService
    local RunService = ctx.RunService
    local Workspace = ctx.Workspace
    local LocalPlayer = ctx.LocalPlayer
    local PlayerGui = ctx.PlayerGui
    local clip = ctx.clip
    local cfg = ctx.cfg
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Diagnostics = ctx.Diagnostics
    local modTracker = ctx.modTracker
    local uiSyncCallbacks = ctx.uiSyncCallbacks
    local bind = ctx.bind
    local onCleanup = ctx.onCleanup
    local cleanupAll = ctx.cleanupAll
    local safeCall = ctx.safeCall
    local formatDiagnostics = ctx.formatDiagnostics
    local applyLowGFX = ctx.applyLowGFX
    local fmtNum = ctx.fmtNum
    local fmtTime = ctx.fmtTime
    local fmtMmSs = ctx.fmtMmSs
    local getServerNow = ctx.getServerNow
    local isBossActive = ctx.isBossActive
    local isLuckyOniActive = ctx.isLuckyOniActive
    local getAttrRemaining = ctx.getAttrRemaining
    local getActiveEventReason = ctx.getActiveEventReason
    local isBlastFarmingActive = ctx.isBlastFarmingActive
    local equipBestBookNow = ctx.equipBestBookNow
    local canRebirthNow = ctx.canRebirthNow
    local collectAllBaseCashNow = ctx.collectAllBaseCashNow
    local countGroundBallsLeft = ctx.countGroundBallsLeft
    local countAirTargetsLeft = ctx.countAirTargetsLeft
    local engageEventMode = ctx.engageEventMode

    local UI = {}
    do
        local guiParent = (gethui and gethui()) or PlayerGui
        local oldGui = guiParent:FindFirstChild("MzDHub_Modern")
        if oldGui then oldGui:Destroy() end

        local C = {
            Bg = Color3.fromRGB(7, 11, 17),
            BgTop = Color3.fromRGB(11, 17, 26),
            Panel = Color3.fromRGB(12, 19, 29),
            Card = Color3.fromRGB(16, 25, 38),
            CardHov = Color3.fromRGB(22, 34, 52),
            Border = Color3.fromRGB(30, 56, 76),
            BorderHi = Color3.fromRGB(48, 108, 138),
            Highlight = Color3.fromRGB(190, 235, 255),
            Cyan = Color3.fromRGB(0, 229, 255),
            Mint = Color3.fromRGB(0, 245, 196),
            Blue = Color3.fromRGB(64, 145, 255),
            Amber = Color3.fromRGB(255, 184, 56),
            Danger = Color3.fromRGB(232, 68, 84),
            BtnTeal = Color3.fromRGB(14, 66, 88),
            BtnTealHov = Color3.fromRGB(20, 86, 112),
            Text = Color3.fromRGB(235, 247, 255),
            Muted = Color3.fromRGB(125, 152, 175),
            Off = Color3.fromRGB(36, 48, 64),
            PillOff = Color3.fromRGB(20, 30, 44),
        }

        local FAST_TI = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        local SMOOTH_TI = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        local BAR_TI = TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        local PULSE_TI = TweenInfo.new(0.38, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 0, true)

        local WIN_W, WIN_H = 520, 468

        local sg = Instance.new("ScreenGui")
        sg.Name = "MzDHub_Modern"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 15
        sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        sg.Parent = guiParent

        onCleanup(function()
            if sg and sg.Parent then pcall(function() sg:Destroy() end) end
        end)

        local function tween(obj, ti, props)
            TweenService:Create(obj, ti, props):Play()
        end

        local function addStroke(p, col, th, tr)
            local s = Instance.new("UIStroke")
            s.Color = col or C.Border
            s.Thickness = th or 1
            s.Transparency = tr or 0
            s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
            s.Parent = p
            return s
        end

        local function addCorner(p, r)
            local c = Instance.new("UICorner")
            c.CornerRadius = UDim.new(0, r)
            c.Parent = p
            return c
        end

        local function addTopGloss(parent, radius, alpha)
            local g = Instance.new("Frame", parent)
            g.Size = UDim2.new(1, -(radius * 2), 0, 1)
            g.Position = UDim2.fromOffset(radius, 0)
            g.BackgroundColor3 = C.Highlight
            g.BackgroundTransparency = alpha or 0.88
            g.BorderSizePixel = 0
            g.ZIndex = parent.ZIndex + 1
            return g
        end

        local function mkLabel(parent, txt, size, pos, font, textSize, col, xAlign, yAlign)
            local l = Instance.new("TextLabel", parent)
            l.Size = size
            l.Position = pos or UDim2.new()
            l.BackgroundTransparency = 1
            l.Font = font or Enum.Font.Gotham
            l.Text = txt or ""
            l.TextSize = textSize or 11
            l.TextColor3 = col or C.Text
            l.TextXAlignment = xAlign or Enum.TextXAlignment.Left
            if yAlign then l.TextYAlignment = yAlign end
            return l
        end

        local function mkCard(parent, height, ord, strokeCol)
            local f = Instance.new("Frame", parent)
            f.Size = UDim2.new(1, -2, 0, height)
            f.BackgroundColor3 = C.Panel
            f.BorderSizePixel = 0
            f.LayoutOrder = ord
            addCorner(f, 10)
            local st = addStroke(f, strokeCol or C.Border, 1, 0.15)
            addTopGloss(f, 10, 0.90)
            return f, st
        end

        local function attachHover(hitObj, bgObj, baseBg, hovBg, strokeObj, baseCol, hovCol)
            bind(hitObj.MouseEnter, function()
                if bgObj then tween(bgObj, FAST_TI, { BackgroundColor3 = hovBg }) end
                if strokeObj and hovCol then tween(strokeObj, FAST_TI, { Color = hovCol }) end
            end)
            bind(hitObj.MouseLeave, function()
                if bgObj then tween(bgObj, FAST_TI, { BackgroundColor3 = baseBg }) end
                if strokeObj and baseCol then tween(strokeObj, FAST_TI, { Color = baseCol }) end
            end)
        end

        local function getViewport()
            local cam = Workspace.CurrentCamera
            return cam and cam.ViewportSize or Vector2.new(1280, 720)
        end

        local function computeScale(vp)
            return math.clamp(math.min(1, (vp.X - 24) / WIN_W, (vp.Y - 24) / WIN_H), 0.62, 1)
        end

        local function clampVP(obj, scale, x, y)
            local vp = getViewport()
            local w = obj.Size.X.Offset * scale
            local h = obj.Size.Y.Offset * scale
            return math.clamp(x, 0, math.max(0, vp.X - w)), math.clamp(y, 0, math.max(0, vp.Y - h))
        end

        local function makeDraggable(handle, target, scaleRef, onClick)
            local dragging, moved, ds, sp, activeInp = false, false, nil, nil, nil
            bind(handle.InputBegan, function(inp)
                if not dragging and (inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch) then
                    dragging = true
                    moved = false
                    ds = inp.Position
                    sp = target.Position
                    activeInp = inp
                end
            end)
            bind(UserInputService.InputChanged, function(inp)
                if not dragging then return end
                if not target.Visible then dragging = false; activeInp = nil; return end
                local isMove = (inp.UserInputType == Enum.UserInputType.MouseMovement and activeInp and activeInp.UserInputType == Enum.UserInputType.MouseButton1)
                local isSameTouch = (inp.UserInputType == Enum.UserInputType.Touch and inp == activeInp)
                if isMove or isSameTouch then
                    local d = inp.Position - ds
                    if not moved and d.Magnitude > TUNING.DragThresholdPx then moved = true end
                    if moved then
                        local cx, cy = clampVP(target, scaleRef(), sp.X.Offset + d.X, sp.Y.Offset + d.Y)
                        target.Position = UDim2.fromOffset(cx, cy)
                    end
                end
            end)
            bind(UserInputService.InputEnded, function(inp)
                if not dragging then return end
                local isMouseEnd = (inp.UserInputType == Enum.UserInputType.MouseButton1 and activeInp and activeInp.UserInputType == Enum.UserInputType.MouseButton1)
                local isSameTouch = (inp.UserInputType == Enum.UserInputType.Touch and inp == activeInp)
                if isMouseEnd or isSameTouch then
                    dragging = false
                    activeInp = nil
                    if not moved and target.Visible and onClick then onClick() end
                end
            end)
        end

        local initVP = getViewport()
        local baseScale = computeScale(initVP)
        local winWrap = Instance.new("Frame")
        winWrap.Name = "MainWindowWrap"
        winWrap.Size = UDim2.fromOffset(WIN_W, WIN_H)
        winWrap.Position = UDim2.fromOffset(
            math.max(0, math.floor((initVP.X - WIN_W * baseScale) / 2)),
            math.max(0, math.floor((initVP.Y - WIN_H * baseScale) / 2))
        )
        winWrap.BackgroundTransparency = 1
        winWrap.BorderSizePixel = 0
        winWrap.Parent = sg

        local winScale = Instance.new("UIScale", winWrap)
        winScale.Scale = baseScale

        local shadowOuter = Instance.new("Frame", winWrap)
        shadowOuter.Size = UDim2.new(1, 18, 1, 18)
        shadowOuter.Position = UDim2.fromOffset(-9, -6)
        shadowOuter.BackgroundColor3 = Color3.new(0, 0, 0)
        shadowOuter.BackgroundTransparency = 0.68
        shadowOuter.BorderSizePixel = 0
        shadowOuter.ZIndex = 0
        addCorner(shadowOuter, 22)

        local glowHalo = Instance.new("Frame", winWrap)
        glowHalo.Size = UDim2.new(1, 6, 1, 6)
        glowHalo.Position = UDim2.fromOffset(-3, -3)
        glowHalo.BackgroundColor3 = C.Cyan
        glowHalo.BackgroundTransparency = 0.90
        glowHalo.BorderSizePixel = 0
        glowHalo.ZIndex = 0
        addCorner(glowHalo, 17)

        local main = Instance.new("Frame", winWrap)
        main.Name = "MainWindow"
        main.Size = UDim2.fromScale(1, 1)
        main.Active = true
        main.BackgroundColor3 = Color3.new(1, 1, 1)
        main.BorderSizePixel = 0
        main.ClipsDescendants = true
        addCorner(main, 14)

        local mainGrad = Instance.new("UIGradient", main)
        mainGrad.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, C.BgTop),
            ColorSequenceKeypoint.new(1, C.Bg),
        })
        mainGrad.Rotation = 90

        local bgSt = addStroke(main, C.Cyan, 1.4, 0.16)
        local bgGr = Instance.new("UIGradient", bgSt)
        bgGr.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, C.Cyan),
            ColorSequenceKeypoint.new(0.5, C.Blue),
            ColorSequenceKeypoint.new(1, C.Mint),
        })
        bgGr.Rotation = 35
        addTopGloss(main, 14, 0.80)

        local topbar = Instance.new("Frame", main)
        topbar.Size = UDim2.new(1, 0, 0, 46)
        topbar.BackgroundColor3 = C.Panel
        topbar.BackgroundTransparency = 0.10
        topbar.BorderSizePixel = 0

        local td = Instance.new("Frame", topbar)
        td.Size = UDim2.new(1, 0, 0, 1)
        td.Position = UDim2.new(0, 0, 1, -1)
        td.BackgroundColor3 = C.Border
        td.BackgroundTransparency = 0.2
        td.BorderSizePixel = 0

        local logoB = Instance.new("Frame", topbar)
        logoB.Size = UDim2.fromOffset(42, 26)
        logoB.Position = UDim2.fromOffset(12, 10)
        logoB.BackgroundColor3 = Color3.new(1, 1, 1)
        logoB.BorderSizePixel = 0
        addCorner(logoB, 7)

        local lg = Instance.new("UIGradient", logoB)
        lg.Color = ColorSequence.new(Color3.fromRGB(0, 198, 232), Color3.fromRGB(0, 238, 182))
        lg.Rotation = 45
        mkLabel(logoB, "MzD", UDim2.fromScale(1, 1), nil, Enum.Font.GothamBlack, 12, Color3.fromRGB(6, 16, 22), Enum.TextXAlignment.Center)

        mkLabel(topbar, "MzD Hub", UDim2.fromOffset(72, 46), UDim2.fromOffset(62, 0), Enum.Font.GothamBold, 14, C.Text)

        local vpPill = Instance.new("Frame", topbar)
        vpPill.Size = UDim2.fromOffset(38, 18)
        vpPill.Position = UDim2.fromOffset(130, 14)
        vpPill.BackgroundColor3 = C.Card
        vpPill.BorderSizePixel = 0
        addCorner(vpPill, 5)
        addStroke(vpPill, C.BorderHi, 1, 0.35)
        mkLabel(vpPill, "v4.2", UDim2.fromScale(1, 1), nil, Enum.Font.Code, 10, C.Cyan, Enum.TextXAlignment.Center)

        local diagPill = Instance.new("TextButton", topbar)
        diagPill.Size = UDim2.fromOffset(50, 22)
        diagPill.Position = UDim2.new(1, -264, 0.5, -11)
        diagPill.BackgroundColor3 = C.Card
        diagPill.AutoButtonColor = false
        diagPill.Text = ""
        diagPill.BorderSizePixel = 0
        addCorner(diagPill, 11)

        local diagStroke = addStroke(diagPill, C.Border, 1, 0.25)
        local diagDot = Instance.new("Frame", diagPill)
        diagDot.Size = UDim2.fromOffset(6, 6)
        diagDot.Position = UDim2.new(0, 8, 0.5, -3)
        diagDot.BackgroundColor3 = C.Mint
        diagDot.BorderSizePixel = 0
        addCorner(diagDot, 3)

        local diagLbl = mkLabel(diagPill, "0", UDim2.new(1, -20, 1, 0), UDim2.fromOffset(18, 0), Enum.Font.Code, 10, C.Muted, Enum.TextXAlignment.Center)

        local modePill = Instance.new("Frame", topbar)
        modePill.Size = UDim2.fromOffset(132, 22)
        modePill.Position = UDim2.new(1, -208, 0.5, -11)
        modePill.BackgroundColor3 = C.Card
        modePill.BorderSizePixel = 0
        addCorner(modePill, 11)

        local modeStroke = addStroke(modePill, C.Border, 1, 0.1)
        local modeDot = Instance.new("Frame", modePill)
        modeDot.Size = UDim2.fromOffset(7, 7)
        modeDot.Position = UDim2.new(0, 9, 0.5, -3.5)
        modeDot.BackgroundColor3 = C.Muted
        modeDot.BorderSizePixel = 0
        addCorner(modeDot, 4)

        local modeLbl = mkLabel(modePill, "IDLE", UDim2.new(1, -24, 1, 0), UDim2.fromOffset(21, 0), Enum.Font.GothamBold, 10, C.Text)
        modeLbl.TextTruncate = Enum.TextTruncate.AtEnd

        local minBtn = Instance.new("TextButton", topbar)
        minBtn.Size = UDim2.fromOffset(28, 28)
        minBtn.Position = UDim2.new(1, -68, 0.5, -14)
        minBtn.BackgroundColor3 = C.Card
        minBtn.AutoButtonColor = false
        minBtn.Font = Enum.Font.GothamBold
        minBtn.Text = "–"
        minBtn.TextColor3 = C.Text
        minBtn.TextSize = 16
        minBtn.BorderSizePixel = 0
        addCorner(minBtn, 8)
        local minStroke = addStroke(minBtn, C.Border, 1, 0.15)
        attachHover(minBtn, minBtn, C.Card, C.CardHov, minStroke, C.Border, C.Cyan)

        local closeBtn = Instance.new("TextButton", topbar)
        closeBtn.Size = UDim2.fromOffset(28, 28)
        closeBtn.Position = UDim2.new(1, -34, 0.5, -14)
        closeBtn.BackgroundColor3 = C.Danger
        closeBtn.AutoButtonColor = false
        closeBtn.Font = Enum.Font.GothamBold
        closeBtn.Text = "×"
        closeBtn.TextColor3 = Color3.new(1, 1, 1)
        closeBtn.TextSize = 17
        closeBtn.BorderSizePixel = 0
        addCorner(closeBtn, 8)
        attachHover(closeBtn, closeBtn, C.Danger, Color3.fromRGB(255, 92, 108), nil, nil, nil)
        bind(closeBtn.MouseButton1Click, function() cleanupAll(true) end)

        local miniTile = Instance.new("Frame")
        miniTile.Name = "MzD_MiniSquare"
        miniTile.Size = UDim2.fromOffset(60, 60)
        miniTile.Active = true
        miniTile.Position = UDim2.fromOffset(24, 180)
        miniTile.BackgroundColor3 = C.Panel
        miniTile.BorderSizePixel = 0
        miniTile.Visible = false
        miniTile.Parent = sg
        addCorner(miniTile, 15)

        local miniStroke = addStroke(miniTile, C.Cyan, 1.6, 0.1)
        local miniGlow = Instance.new("Frame", miniTile)
        miniGlow.Size = UDim2.new(1, 8, 1, 8)
        miniGlow.Position = UDim2.fromOffset(-4, -4)
        miniGlow.BackgroundColor3 = C.Cyan
        miniGlow.BackgroundTransparency = 0.88
        miniGlow.BorderSizePixel = 0
        miniGlow.ZIndex = 0
        addCorner(miniGlow, 18)

        local mIn = Instance.new("Frame", miniTile)
        mIn.Size = UDim2.new(1, -6, 1, -6)
        mIn.Position = UDim2.fromOffset(3, 3)
        mIn.BackgroundColor3 = C.Card
        mIn.BorderSizePixel = 0
        addCorner(mIn, 12)
        addTopGloss(mIn, 12, 0.86)

        mkLabel(mIn, "MzD", UDim2.new(1, 0, 0, 26), UDim2.fromOffset(0, 10), Enum.Font.GothamBlack, 15, C.Cyan, Enum.TextXAlignment.Center)
        mkLabel(mIn, "OPEN", UDim2.new(1, 0, 0, 14), UDim2.fromOffset(0, 33), Enum.Font.Code, 9, C.Muted, Enum.TextXAlignment.Center)

        local miniDot = Instance.new("Frame", miniTile)
        miniDot.Size = UDim2.fromOffset(10, 10)
        miniDot.Position = UDim2.new(1, -12, 0, 4)
        miniDot.BackgroundColor3 = C.Mint
        miniDot.BorderSizePixel = 0
        addCorner(miniDot, 5)
        addStroke(miniDot, C.Bg, 1.5)

        local minimized, animSeq = false, 0
        local function setMinimized(st)
            if minimized == st then return end
            minimized = st
            animSeq += 1
            local mySeq = animSeq
            if st then
                tween(winScale, FAST_TI, { Scale = baseScale * 0.92 })
                task.delay(0.14, function()
                    if mySeq == animSeq and minimized then
                        winWrap.Visible = false
                        miniTile.Visible = true
                    end
                end)
            else
                miniTile.Visible = false
                winWrap.Visible = true
                winScale.Scale = baseScale * 0.92
                tween(winScale, SMOOTH_TI, { Scale = baseScale })
            end
        end

        bind(minBtn.MouseButton1Click, function() setMinimized(true) end)
        makeDraggable(topbar, winWrap, function() return baseScale end, nil)
        makeDraggable(miniTile, miniTile, function() return 1 end, function() setMinimized(false) end)

        bind(UserInputService.InputBegan, function(inp, gp)
            if not gp and inp.KeyCode == Enum.KeyCode.RightControl then
                if minimized then setMinimized(false) else winWrap.Visible = not winWrap.Visible end
            end
        end)

        do
            local cam = Workspace.CurrentCamera
            if cam then
                bind(cam:GetPropertyChangedSignal("ViewportSize"), function()
                    local vp = cam.ViewportSize
                    baseScale = computeScale(vp)
                    if not minimized then winScale.Scale = baseScale end
                    local cx, cy = clampVP(winWrap, baseScale, winWrap.Position.X.Offset, winWrap.Position.Y.Offset)
                    winWrap.Position = UDim2.fromOffset(cx, cy)
                end)
            end
        end

        local kpiStrip = Instance.new("Frame", main)
        kpiStrip.Size = UDim2.new(1, -24, 0, 62)
        kpiStrip.Position = UDim2.fromOffset(12, 54)
        kpiStrip.BackgroundTransparency = 1

        local function mkKpi(xs, ws, lbl, acc, bar)
            local b = Instance.new("Frame", kpiStrip)
            b.Size = UDim2.new(ws, -6, 1, 0)
            b.Position = UDim2.new(xs, 3, 0, 0)
            b.BackgroundColor3 = C.Panel
            b.BorderSizePixel = 0
            addCorner(b, 10)
            local st = addStroke(b, C.Border, 1, 0.15)
            addTopGloss(b, 10, 0.90)
            attachHover(b, b, C.Panel, Color3.fromRGB(16, 25, 38), st, C.Border, C.BorderHi)
            mkLabel(b, lbl, UDim2.new(1, -14, 0, 14), UDim2.fromOffset(9, 7), Enum.Font.Code, 9, C.Muted)
            local v = mkLabel(b, "—", UDim2.new(1, -14, 0, 22), UDim2.fromOffset(9, 21), Enum.Font.GothamBold, 14, acc)
            v.TextTruncate = Enum.TextTruncate.AtEnd
            local s = mkLabel(b, "", UDim2.new(1, -14, 0, 12), UDim2.fromOffset(9, 43), Enum.Font.Gotham, 9, C.Muted)
            s.TextTruncate = Enum.TextTruncate.AtEnd
            local bf = nil
            if bar then
                local bg = Instance.new("Frame", b)
                bg.Size = UDim2.new(1, -18, 0, 5)
                bg.Position = UDim2.new(0, 9, 1, -11)
                bg.BackgroundColor3 = C.Off
                bg.BorderSizePixel = 0
                addCorner(bg, 3)
                bf = Instance.new("Frame", bg)
                bf.Size = UDim2.new(0, 0, 1, 0)
                bf.BackgroundColor3 = acc
                bf.BorderSizePixel = 0
                addCorner(bf, 3)
                s.Visible = false
            end
            return v, s, bf
        end

        local kpiRbVal, kpiRbSub = mkKpi(0.00, 0.21, "REBIRTHS", C.Amber, false)
        local kpiBpVal, _, kpiBpBar = mkKpi(0.21, 0.34, "BRAINPOWER / DOEL", C.Mint, true)
        local kpiBaseVal, _, kpiBaseBar = mkKpi(0.55, 0.22, "BASE MAX", C.Cyan, true)
        local kpiBookVal, kpiBookSub = mkKpi(0.77, 0.23, "ACTIEF BOEK", C.Text, false)

        local navWrap = Instance.new("Frame", main)
        navWrap.Size = UDim2.new(1, -24, 0, 34)
        navWrap.Position = UDim2.fromOffset(12, 124)
        navWrap.BackgroundColor3 = C.Panel
        navWrap.BorderSizePixel = 0
        addCorner(navWrap, 9)
        addStroke(navWrap, C.Border, 1, 0.15)

        local tabIndicator = Instance.new("Frame", navWrap)
        tabIndicator.Size = UDim2.new(0.25, -6, 1, -6)
        tabIndicator.Position = UDim2.new(0, 3, 0, 3)
        tabIndicator.BackgroundColor3 = C.BtnTeal
        tabIndicator.BorderSizePixel = 0
        tabIndicator.ZIndex = 1
        addCorner(tabIndicator, 7)
        addStroke(tabIndicator, C.Cyan, 1, 0.55)

        local contentArea = Instance.new("Frame", main)
        contentArea.Size = UDim2.new(1, -24, 1, -196)
        contentArea.Position = UDim2.fromOffset(12, 166)
        contentArea.BackgroundTransparency = 1

        local tabs, pages, tabMeta, activeTabName = {}, {}, {}, nil

        local function selectTab(name, instant)
            if not tabs[name] then return end
            activeTabName = name
            local meta = tabMeta[name]
            local tp = UDim2.new(meta.xs, 3, 0, 3)
            local ts = UDim2.new(meta.ws, -6, 1, -6)
            if instant then
                tabIndicator.Position = tp
                tabIndicator.Size = ts
            else
                tween(tabIndicator, SMOOTH_TI, { Position = tp, Size = ts })
            end
            for tn, tb in pairs(tabs) do
                local act = (tn == name)
                tween(tb, FAST_TI, { TextColor3 = act and C.Cyan or C.Muted })
                pages[tn].Visible = act
            end
        end

        local function createTab(name, xs, ws)
            local btn = Instance.new("TextButton", navWrap)
            btn.Size = UDim2.new(ws, -6, 1, -6)
            btn.Position = UDim2.new(xs, 3, 0, 3)
            btn.BackgroundTransparency = 1
            btn.AutoButtonColor = false
            btn.Font = Enum.Font.GothamBold
            btn.Text = name
            btn.TextColor3 = C.Muted
            btn.TextSize = 11
            btn.BorderSizePixel = 0
            btn.ZIndex = 2

            local pg = Instance.new("ScrollingFrame", contentArea)
            pg.Size = UDim2.fromScale(1, 1)
            pg.BackgroundTransparency = 1
            pg.BorderSizePixel = 0
            pg.ScrollBarThickness = 3
            pg.ScrollBarImageColor3 = C.BorderHi
            pg.ScrollBarImageTransparency = 0.25
            pg.CanvasSize = UDim2.fromOffset(0, 0)
            pg.AutomaticCanvasSize = Enum.AutomaticSize.Y
            pg.Visible = false

            local lay = Instance.new("UIListLayout", pg)
            lay.Padding = UDim.new(0, 7)
            lay.SortOrder = Enum.SortOrder.LayoutOrder

            local pad = Instance.new("UIPadding", pg)
            pad.PaddingRight = UDim.new(0, 4)
            pad.PaddingBottom = UDim.new(0, 6)

            tabs[name] = btn
            pages[name] = pg
            tabMeta[name] = { xs = xs, ws = ws }

            bind(btn.MouseEnter, function()
                if activeTabName ~= name then tween(btn, FAST_TI, { TextColor3 = C.Text }) end
            end)
            bind(btn.MouseLeave, function()
                if activeTabName ~= name then tween(btn, FAST_TI, { TextColor3 = C.Muted }) end
            end)
            bind(btn.MouseButton1Click, function() selectTab(name, false) end)
            return pg
        end

        local function mkToggle(pg, title, sub, key, ord, cb)
            local c = Instance.new("Frame", pg)
            c.Size = UDim2.new(1, -2, 0, 46)
            c.BackgroundColor3 = C.Card
            c.BorderSizePixel = 0
            c.LayoutOrder = ord
            addCorner(c, 9)
            local cStroke = addStroke(c, C.Border, 1, 0.2)
            addTopGloss(c, 9, 0.91)

            local st = Instance.new("Frame", c)
            st.Size = UDim2.new(0, 3, 0, 24)
            st.Position = UDim2.new(0, 0, 0.5, -12)
            st.BackgroundColor3 = C.Mint
            st.BorderSizePixel = 0
            addCorner(st, 2)

            mkLabel(c, title, UDim2.new(1, -76, 0, 18), UDim2.fromOffset(14, 6), Enum.Font.GothamBold, 12, C.Text)
            local sb = mkLabel(c, sub, UDim2.new(1, -76, 0, 15), UDim2.fromOffset(14, 24), Enum.Font.Gotham, 10, C.Muted)
            sb.TextTruncate = Enum.TextTruncate.AtEnd

            local sw = Instance.new("TextButton", c)
            sw.Size = UDim2.fromOffset(44, 22)
            sw.Position = UDim2.new(1, -56, 0.5, -11)
            sw.Text = ""
            sw.AutoButtonColor = false
            sw.BorderSizePixel = 0
            addCorner(sw, 11)
            local swStroke = addStroke(sw, C.Border, 1, 0.4)

            local kn = Instance.new("Frame", sw)
            kn.Size = UDim2.fromOffset(16, 16)
            kn.BackgroundColor3 = Color3.new(1, 1, 1)
            kn.BorderSizePixel = 0
            addCorner(kn, 8)

            local function sync(inst)
                local on = cfg[key]
                local bgCol = on and C.Mint or C.Off
                local stCol = on and C.Mint or C.Border
                local kPos = on and UDim2.fromOffset(25, 3) or UDim2.fromOffset(3, 3)
                local barTr = on and 0 or 1
                if inst then
                    sw.BackgroundColor3 = bgCol
                    swStroke.Color = stCol
                    kn.Position = kPos
                    st.BackgroundTransparency = barTr
                else
                    tween(sw, FAST_TI, { BackgroundColor3 = bgCol })
                    tween(swStroke, FAST_TI, { Color = stCol })
                    tween(kn, FAST_TI, { Position = kPos })
                    tween(st, FAST_TI, { BackgroundTransparency = barTr })
                end
            end

            attachHover(c, c, C.Card, C.CardHov, cStroke, C.Border, C.BorderHi)
            uiSyncCallbacks[key] = function() sync(false) end
            bind(sw.MouseButton1Click, function()
                cfg[key] = not cfg[key]
                sync(false)
                if cb then safeCall("UI.Toggle." .. key, cb, cfg[key]) end
            end)
            sync(true)
        end

        local function mkNumberInput(pg, title, sub, key, ord, minVal, maxVal)
            local lo = minVal or 0
            local hi = maxVal or 99999999
            local c = Instance.new("Frame", pg)
            c.Size = UDim2.new(1, -2, 0, 46)
            c.BackgroundColor3 = C.Card
            c.BorderSizePixel = 0
            c.LayoutOrder = ord
            addCorner(c, 9)
            local cStroke = addStroke(c, C.Border, 1, 0.2)
            addTopGloss(c, 9, 0.91)

            local st = Instance.new("Frame", c)
            st.Size = UDim2.new(0, 3, 0, 24)
            st.Position = UDim2.new(0, 0, 0.5, -12)
            st.BackgroundColor3 = C.Cyan
            st.BorderSizePixel = 0
            addCorner(st, 2)

            mkLabel(c, title, UDim2.new(1, -106, 0, 18), UDim2.fromOffset(14, 6), Enum.Font.GothamBold, 12, C.Text)
            local sb = mkLabel(c, sub, UDim2.new(1, -106, 0, 15), UDim2.fromOffset(14, 24), Enum.Font.Gotham, 10, C.Muted)
            sb.TextTruncate = Enum.TextTruncate.AtEnd

            local box = Instance.new("TextBox", c)
            box.Size = UDim2.fromOffset(76, 24)
            box.Position = UDim2.new(1, -88, 0.5, -12)
            box.BackgroundColor3 = C.Panel
            box.BorderSizePixel = 0
            box.Font = Enum.Font.Code
            box.TextSize = 11
            box.TextColor3 = C.Cyan
            box.PlaceholderText = tostring(lo)
            box.PlaceholderColor3 = C.Muted
            box.ClearTextOnFocus = false
            box.TextXAlignment = Enum.TextXAlignment.Center
            addCorner(box, 6)
            local bStroke = addStroke(box, C.BorderHi, 1, 0.25)

            local function syncBox()
                local cur = math.clamp(math.floor(tonumber(cfg[key]) or lo), lo, hi)
                cfg[key] = cur
                box.Text = tostring(cur)
            end

            attachHover(c, c, C.Card, C.CardHov, cStroke, C.Border, C.BorderHi)
            uiSyncCallbacks[key] = syncBox
            bind(box.Focused, function()
                tween(bStroke, FAST_TI, { Color = C.Cyan, Transparency = 0.05 })
            end)
            bind(box.FocusLost, function()
                local digits = string.gsub(tostring(box.Text or ""), "[^%d]", "")
                local parsed = tonumber(digits) or lo
                local val = math.clamp(math.floor(parsed), lo, hi)
                cfg[key] = val
                box.Text = tostring(val)
                tween(bStroke, FAST_TI, { Color = C.Mint, Transparency = 0.1 })
                task.delay(0.45, function()
                    if bStroke and bStroke.Parent then
                        tween(bStroke, FAST_TI, { Color = C.BorderHi, Transparency = 0.25 })
                    end
                end)
            end)
            syncBox()
        end

        local function mkBtn(pg, txt, col, ord, cb)
            local b = Instance.new("TextButton", pg)
            b.Size = UDim2.new(1, -2, 0, 32)
            b.BackgroundColor3 = col
            b.AutoButtonColor = false
            b.Font = Enum.Font.GothamBold
            b.Text = txt
            b.TextColor3 = C.Text
            b.TextSize = 12
            b.BorderSizePixel = 0
            b.LayoutOrder = ord
            addCorner(b, 9)
            local bStroke = addStroke(b, C.Cyan, 1, 0.42)
            addTopGloss(b, 9, 0.86)
            attachHover(b, b, col, C.BtnTealHov, bStroke, C.Cyan, C.Mint)
            bind(b.MouseButton1Click, function() safeCall("UI.Btn." .. txt, cb, b, bStroke) end)
            return b, bStroke
        end

        local function mkBadge(parent, txt)
            local pill = Instance.new("Frame", parent)
            pill.Size = UDim2.new(1 / 6, -5, 1, 0)
            pill.BackgroundColor3 = C.PillOff
            pill.BorderSizePixel = 0
            addCorner(pill, 6)
            local st = addStroke(pill, C.Border, 1, 0.35)

            local dot = Instance.new("Frame", pill)
            dot.Size = UDim2.fromOffset(6, 6)
            dot.Position = UDim2.new(0, 7, 0.5, -3)
            dot.BackgroundColor3 = C.Off
            dot.BorderSizePixel = 0
            addCorner(dot, 3)

            local lbl = mkLabel(pill, txt, UDim2.new(1, -18, 1, 0), UDim2.fromOffset(16, 0), Enum.Font.Code, 9, C.Muted)
            lbl.TextTruncate = Enum.TextTruncate.AtEnd
            return { pill = pill, stroke = st, dot = dot, lbl = lbl, on = nil, lastTxt = txt }
        end

        local function setBadge(b, active, col, txt)
            if txt and b.lastTxt ~= txt then
                b.lastTxt = txt
                b.lbl.Text = txt
            end
            if b.on ~= active then
                b.on = active
                b.dot.BackgroundColor3 = active and col or C.Off
                b.lbl.TextColor3 = active and col or C.Muted
                b.stroke.Color = active and col or C.Border
                b.stroke.Transparency = active and 0.25 or 0.35
                b.pill.BackgroundColor3 = active and Color3.fromRGB(22, 34, 48) or C.PillOff
            elseif active and b.lbl.TextColor3 ~= col then
                b.dot.BackgroundColor3 = col
                b.lbl.TextColor3 = col
                b.stroke.Color = col
            end
        end

        -- TAB 1: TRAIN & BASE
        local pageTrain = createTab("Train & Base", 0.00, 0.25)
        local slotsLbl
        do
            mkToggle(pageTrain, "Book Training (Equip + Buy + 2x)", "Pakt beste boek, koopt betere & claimt 2x bonus", "AutoBookTrain", 1, function(on)
                if on and not isBlastFarmingActive() and not State.blastInFlight and not State.bossRunActive and not State.gachaActive then
                    equipBestBookNow()
                end
            end)
            mkToggle(pageTrain, "Auto Rebirth", "Rebirth zodra BrainPower het doel bereikt", "AutoRebirth", 2)
            mkToggle(pageTrain, "Auto Max Base Brainrots", "Upgradet naar max en gaat zelf uit als alles MAX is", "AutoUpgradeBrainrots", 3)
            mkToggle(pageTrain, "Auto Collect Base Cash", "Int slots automatisch nabij base (buiten events)", "AutoCollectCash", 4)
            mkToggle(pageTrain, "Auto Claim Rewards (All)", "Playtime, Daily, FreePipi, Offline & ComeBack", "AutoClaimRewards", 5)
            mkToggle(pageTrain, "Auto Open Boss Cases", "Opent BossCase in batches van max 20 (buiten vlucht)", "AutoOpenBossCases", 6)
            mkToggle(pageTrain, "Auto Brain Potion (Bonus Zone)", "Activeert X2BrainPotion bij actieve multiplier TrainingZone", "AutoBrainPotionInZone", 7)
            mkToggle(pageTrain, "Auto Cash Potion (Alles opmaken)", "Maakt alle X2CashPotion op + activeert elke nieuwe direct", "AutoCashPotionAll", 8)
            mkToggle(pageTrain, "Auto Blast Potion (Per Event)", "1x X2BlastPotion bij event · stapelt niet als al actief", "AutoBlastPotionInEvent", 9)
            mkToggle(pageTrain, "Auto Luck Potion (Per Event)", "1x X2LuckPotion bij event · stapelt niet als al actief", "AutoLuckPotionInEvent", 10)

            local collectingBtn, collectBtnSeq = false, 0
            mkBtn(pageTrain, "Collect All Cash Nu", C.BtnTeal, 11, function(b, st)
                if collectingBtn then return end
                collectingBtn = true
                collectBtnSeq += 1
                local mySeq = collectBtnSeq
                b.Text = "Innen..."
                local n = collectAllBaseCashNow()
                collectingBtn = false
                if b and b.Parent then
                    b.Text = "Geïnd (" .. tostring(n) .. " slots)!"
                    tween(st, FAST_TI, { Color = C.Mint, Transparency = 0.05 })
                end
                task.delay(1.2, function()
                    if b and b.Parent and mySeq == collectBtnSeq then
                        b.Text = "Collect All Cash Nu"
                        tween(st, FAST_TI, { Color = C.Cyan, Transparency = 0.42 })
                    end
                end)
            end)

            local slotsCard = mkCard(pageTrain, 20, 12)
            slotsCard.AutomaticSize = Enum.AutomaticSize.Y
            local scP = Instance.new("UIPadding", slotsCard)
            scP.PaddingTop = UDim.new(0, 8)
            scP.PaddingBottom = UDim.new(0, 8)
            scP.PaddingLeft = UDim.new(0, 10)
            scP.PaddingRight = UDim.new(0, 10)
            Instance.new("UIListLayout", slotsCard).Padding = UDim.new(0, 4)
            mkLabel(slotsCard, "BASE BRAINROTS", UDim2.new(1, 0, 0, 14), nil, Enum.Font.Code, 10, C.Cyan)
            slotsLbl = mkLabel(slotsCard, "Base laden...", UDim2.new(1, 0, 0, 0), nil, Enum.Font.Code, 10, C.Text, Enum.TextXAlignment.Left, Enum.TextYAlignment.Top)
            slotsLbl.AutomaticSize = Enum.AutomaticSize.Y
            slotsLbl.TextWrapped = true
        end

        -- TAB 2: EVENTS
        local pageEvents = createTab("Events", 0.25, 0.25)
        local eventHdr, eventInfoLbl, eventCardStroke, wheelHdr, wheelInfoLbl, wheelCardStroke, gachaHdr, gachaInfoLbl, gachaCardStroke
        local evBadges = {}
        do
            local evCard
            evCard, eventCardStroke = mkCard(pageEvents, 98, 1)
            eventHdr = mkLabel(evCard, "EVENT PRIORITEIT  ·  Laden...", UDim2.new(1, -20, 0, 14), UDim2.fromOffset(10, 8), Enum.Font.Code, 10, C.Cyan)
            eventHdr.TextTruncate = Enum.TextTruncate.AtEnd

            local badgeRow = Instance.new("Frame", evCard)
            badgeRow.Size = UDim2.new(1, -20, 0, 22)
            badgeRow.Position = UDim2.fromOffset(10, 27)
            badgeRow.BackgroundTransparency = 1
            local bLay = Instance.new("UIListLayout", badgeRow)
            bLay.FillDirection = Enum.FillDirection.Horizontal
            bLay.Padding = UDim.new(0, 6)
            bLay.SortOrder = Enum.SortOrder.LayoutOrder
            evBadges.boss = mkBadge(badgeRow, "BOSS")
            evBadges.oni = mkBadge(badgeRow, "ONI")
            evBadges.mod = mkBadge(badgeRow, "MOD")
            evBadges.candy = mkBadge(badgeRow, "CANDY")
            evBadges.golden = mkBadge(badgeRow, "GOLD")
            evBadges.gacha = mkBadge(badgeRow, "GACHA")

            eventInfoLbl = mkLabel(evCard, "Laden...", UDim2.new(1, -20, 0, 38), UDim2.fromOffset(10, 54), Enum.Font.GothamMedium, 10.5, C.Text, Enum.TextXAlignment.Left, Enum.TextYAlignment.Top)
            eventInfoLbl.TextTruncate = Enum.TextTruncate.AtEnd

            mkToggle(pageEvents, "1. Auto Farm Boss Event", "Pauzeert Book Train -> Boss blast & ballen -> Hervat", "AutoBossEvent", 2, function(on)
                if on then
                    local r = getActiveEventReason()
                    if r then engageEventMode(r) end
                end
            end)
            mkToggle(pageEvents, "2. Auto Farm Lucky Oni Event", "Stopt Book Train -> Vangt fruit in vlucht (10 = 1 Roll)", "AutoOniEvent", 3, function(on)
                if on then
                    local r = getActiveEventReason()
                    if r then engageEventMode(r) end
                end
            end)
            mkToggle(pageEvents, "Auto Roll Lucky Oni", "Roept Roll:InvokeServer() + Done (Jackpot) direct aan", "AutoOniRoll", 4)
            mkToggle(pageEvents, "3. Auto Blast Modifier Events (" .. tostring(tonumber(cfg.ModifierMinMult) or 7) .. "x+)", "Volcanic/Lava 8x · Electric 7.5x · Hacker 7x · Taco 7x", "AutoModifierEvents", 5)
            mkToggle(pageEvents, "Auto Meteors (Golden eerst)", "Stuurt tijdens vlucht naar Golden Meteors (2x-8x)", "AutoMeteors", 6)
            mkToggle(pageEvents, "Auto Volcano Shop Upgrades", "Koopt goedkoopste Meteor upgrade zodra betaalbaar", "AutoVolcanoUpgrades", 7)
            mkToggle(pageEvents, "4. Auto Candy Storm Event", "Vangt snoep tijdens vlucht zodra CandyStorm actief is", "AutoCandyStorm", 8)
            mkToggle(pageEvents, "Terug naar base/trainingsplek na Event", "Zet je na afloop terug op je vorige plek (fallback: base)", "ReturnAfterEvent", 9)
            mkToggle(pageEvents, "Auto Wheel Spin (Fast)", "Remote (3x bij Golden Wheel, geen TP)", "AutoWheel", 10)
            mkToggle(pageEvents, "Save voor Golden Wheel", "Spaart tot WheelGolden; draait 1 bij 10/10 cap", "WheelSaveForGolden", 11)
            mkToggle(pageEvents, "Auto TP Bonus TrainingZone (X2–X5)", "Pakt PowerEvent zones (pauzeert bij top-events)", "AutoTrainZoneTP", 12)
            mkToggle(pageEvents, "Terug na Bonus TrainingZone", "Zet je terug op je vorige plek zodra zone wegvalt", "ReturnAfterTrainZone", 13)

            local wheelCard
            wheelCard, wheelCardStroke = mkCard(pageEvents, 48, 14)
            wheelHdr = mkLabel(wheelCard, "WHEEL STATUS", UDim2.new(1, -20, 0, 14), UDim2.fromOffset(10, 6), Enum.Font.Code, 10, C.Cyan)
            wheelHdr.TextTruncate = Enum.TextTruncate.AtEnd
            wheelInfoLbl = mkLabel(wheelCard, "—", UDim2.new(1, -20, 0, 18), UDim2.fromOffset(10, 22), Enum.Font.GothamMedium, 11, C.Text)
            wheelInfoLbl.TextTruncate = Enum.TextTruncate.AtEnd

            mkToggle(pageEvents, "Auto Gacha Event (Claw Machine)", "Speelt de hele eventduur · richt op de zeldzaamste bal", "AutoGachaEvent", 15)
            mkNumberInput(pageEvents, "Gacha Blast Reserve", "Stopt zodra Blasts onder dit getal komen (0 = alles opmaken)", "GachaReserveBlasts", 16, 0, 99999999)

            local gachaCard
            gachaCard, gachaCardStroke = mkCard(pageEvents, 48, 17)
            gachaHdr = mkLabel(gachaCard, "GACHA STATUS", UDim2.new(1, -20, 0, 14), UDim2.fromOffset(10, 6), Enum.Font.Code, 10, C.Cyan)
            gachaHdr.TextTruncate = Enum.TextTruncate.AtEnd
            gachaInfoLbl = mkLabel(gachaCard, "—", UDim2.new(1, -20, 0, 18), UDim2.fromOffset(10, 22), Enum.Font.GothamMedium, 11, C.Text)
            gachaInfoLbl.TextTruncate = Enum.TextTruncate.AtEnd
        end

        -- TAB 3: BLAST & BOSS
        local pageBlast = createTab("Blast & Boss", 0.50, 0.25)
        local bossInfoLbl
        do
            mkToggle(pageBlast, "Auto Blast Farm (Altijd)", "Permanent Blast farmen (ook zonder actief event)", "AutoBlast", 1)
            mkToggle(pageBlast, "Auto Sell (Als Vol)", "Verkoopt niet-favorieten bij volle inventory", "AutoSellWhenFull", 2)
            mkToggle(pageBlast, "Boss Ball Run & Luchtballen", "Loopt soepel langs alle grondballen (8.5-stud check)", "BossBallMagnet", 3)
            mkToggle(pageBlast, "Fast WalkSpeed (Geen Slow)", "Houdt 2x/hoge WalkSpeed vast zonder CFrame stutter", "BossStepAssist", 4)
            mkToggle(pageBlast, "Ontwijk BossLava & BossTarget", "OBB-ontwijking (indien Noclip uit) + JUMP! cue", "BossAvoidWalls", 5)
            mkToggle(pageBlast, "Boss Obstakel Noclip", "Negeert BossLava-muren (0 knockback), BossDeco & spelers", "BossNoclip", 6)
            mkToggle(pageBlast, "Dichtstbijzijnde Lucht-target Eerst", "Aan = dichtstbijzijnde · Uit = Oni>Boss>Meteor>Ring", "AirTargetClosestFirst", 7)
            mkToggle(pageBlast, "Skip Drop & Chase Cutscenes", "Slaat dozen/totem popups & boss-intro direct over", "SkipAllCutscenes", 8)

            local bCard = mkCard(pageBlast, 56, 9)
            mkLabel(bCard, "LIVE BOSS & ONI VLIEG STATUS", UDim2.new(1, -20, 0, 14), UDim2.fromOffset(10, 7), Enum.Font.Code, 10, C.Cyan)
            bossInfoLbl = mkLabel(bCard, "—", UDim2.new(1, -20, 0, 26), UDim2.fromOffset(10, 24), Enum.Font.GothamMedium, 11, C.Text)
            bossInfoLbl.TextTruncate = Enum.TextTruncate.AtEnd
        end

        -- TAB 4: STATS & DEBUG
        local pageSystem = createTab("Stats & Debug", 0.75, 0.25)
        local statTimeVal, statZoneVal, statInvVal, statPotVal
        local stBlasts, stBlastsSub, stRings, stBoss, stBossSub, stOni, stOniSub, stX2, stBooks, stRewards, stRewardsSub, stSkips, copyBtn, formatActiveMod
        do
            local infoStrip = mkCard(pageSystem, 48, 1)
            local function mkCell(xs, ws, ti)
                local f = Instance.new("Frame", infoStrip)
                f.Size = UDim2.new(ws, -8, 1, -12)
                f.Position = UDim2.new(xs, 6, 0, 6)
                f.BackgroundTransparency = 1
                mkLabel(f, ti, UDim2.new(1, 0, 0, 12), nil, Enum.Font.Code, 9, C.Muted)
                local v = mkLabel(f, "—", UDim2.new(1, 0, 0, 20), UDim2.fromOffset(0, 13), Enum.Font.GothamBold, 12, C.Text)
                v.TextTruncate = Enum.TextTruncate.AtEnd
                return v
            end
            statTimeVal = mkCell(0.00, 0.22, "SESSIEDUUR")
            statZoneVal = mkCell(0.22, 0.34, "TRAININGZONE")
            statInvVal = mkCell(0.56, 0.22, "INVENTORY")
            statPotVal = mkCell(0.78, 0.22, "POT (B·C·BL·L)")

            local gridHolder = Instance.new("Frame", pageSystem)
            gridHolder.Size = UDim2.new(1, -2, 0, 112)
            gridHolder.BackgroundTransparency = 1
            gridHolder.LayoutOrder = 2

            local grid = Instance.new("UIGridLayout", gridHolder)
            grid.CellSize = UDim2.new(0.25, -6, 0, 52)
            grid.CellPadding = UDim2.fromOffset(8, 8)
            grid.SortOrder = Enum.SortOrder.LayoutOrder

            local function mkTile(lbl, acc, ord)
                local t = Instance.new("Frame", gridHolder)
                t.BackgroundColor3 = C.Card
                t.BorderSizePixel = 0
                t.LayoutOrder = ord
                addCorner(t, 8)
                local st = addStroke(t, C.Border, 1, 0.2)
                addTopGloss(t, 8, 0.91)
                attachHover(t, t, C.Card, C.CardHov, st, C.Border, C.BorderHi)
                mkLabel(t, lbl, UDim2.new(1, -12, 0, 12), UDim2.fromOffset(8, 5), Enum.Font.Code, 9, C.Muted)
                local v = mkLabel(t, "0", UDim2.new(1, -12, 0, 18), UDim2.fromOffset(8, 18), Enum.Font.GothamBold, 14, acc)
                local s = mkLabel(t, "", UDim2.new(1, -12, 0, 11), UDim2.fromOffset(8, 37), Enum.Font.Gotham, 8, C.Muted)
                return v, s
            end

            stBlasts, stBlastsSub = mkTile("BLASTS", C.Cyan, 1)
            stRings = mkTile("RINGEN HIT", C.Mint, 2)
            stBoss, stBossSub = mkTile("BOSS BALLEN", C.Amber, 3)
            stOni, stOniSub = mkTile("ONI FRUIT", C.Amber, 4)
            stX2 = mkTile("2X CLAIMS", C.Mint, 5)
            stBooks = mkTile("BOEKEN GEKOCHT", C.Text, 6)
            stRewards, stRewardsSub = mkTile("REWARDS", C.Cyan, 7)
            stSkips = mkTile("CUTSCENES SKIP", C.Muted, 8)

            mkToggle(pageSystem, "Disable 3D Render (AFK)", "Spaar GPU & stroom 's nachts op MuMu", "Disable3D", 3, function(on)
                safeCall("UI.Disable3D", function() RunService:Set3dRenderingEnabled(not on) end)
            end)
            mkToggle(pageSystem, "Low-GFX (Game Native)", "Zet de ingebouwde LowGraphics aan én weer uit", "LowGFX", 4, function(on)
                applyLowGFX(on)
            end)
            mkToggle(pageSystem, "Anti-AFK (Stil)", "Voorkomt 20-minuten idle kick", "AntiAFK", 5)

            local copyBtnSeq = 0
            formatActiveMod = function(now, includeTimer)
                local modActive = modTracker.name ~= nil and (modTracker.endsAt == 0 or modTracker.endsAt > now)
                if not modActive then return "Geen" end
                local base = modTracker.name .. (modTracker.mult > 0 and (" " .. modTracker.mult .. "x") or "")
                if not includeTimer then return base end
                return base .. " (" .. (modTracker.endsAt == 0 and "ACTIEF" or fmtMmSs(modTracker.endsAt - now)) .. ")"
            end

            copyBtn = mkBtn(pageSystem, "Copy Debug Rapport", C.BtnTeal, 6, function(b, st)
                local _, rC, bp, req = canRebirthNow()
                local now = getServerNow()
                local bHp = tonumber(ReplicatedStorage:GetAttribute("BossHP")) or 0
                local bMax = tonumber(ReplicatedStorage:GetAttribute("BossMaxHP")) or 0
                local lines = {
                    "=== MzD Hub v4.2 Rapport ===",
                    string.format("User: %s | Duur: %s | Modus: %s | HomeCF: %s | LastTrainCF: %s | Ret: %s (pend=%s, lastEv=%s)",
                        LocalPlayer.Name, fmtTime(os.time() - State.startTime), State.currentMode,
                        State.homeCF and "OK" or "nil", State.lastTrainCF and "OK" or "nil",
                        tostring(State.lastReturnStatus or "—"), tostring(State.pendingEventReturn), tostring(State.lastEventReason or "—")),
                    string.format("Rebirths: %d (+%d) | BP: %s/%s", rC, math.max(0, rC - State.startRebirths), fmtNum(bp), req == -1 and "MAX" or (req > 0 and fmtNum(req) or "?")),
                    string.format("Events -> Boss:%s(%d) | Oni:%s(%d) | Candy:%s | Disco:%s | Bald:%s | Mod:%s(%d)",
                        tostring(isBossActive()), State.bossEventsJoined, tostring(isLuckyOniActive()), State.oniEventsJoined,
                        fmtMmSs(getAttrRemaining("CandyStormEnds", now)), fmtMmSs(getAttrRemaining("DiscoEnds", now)), fmtMmSs(getAttrRemaining("BaldEnds", now)),
                        formatActiveMod(now, true), State.modEventsJoined),
                    string.format("Oni -> Rolls: %d/25 | Progress: %d/10 | FruitHit: %d | Rolled: %d",
                        tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0, tonumber(LocalPlayer:GetAttribute("LuckyOniProgress")) or 0, State.oniFruitsHit, State.oniRollsDone or 0),
                    string.format("Wheel: %s | Spins:%d | Free:%d/%d | Timer:%s | Golden:%s | Sessie:%d",
                        State.wheelStatus, State.wheelSpins, State.wheelFreeHeld, State.wheelMaxFree, fmtMmSs(State.wheelTimeLeft), tostring(State.wheelGoldenActive), State.wheelTotalSpins),
                    string.format("Gacha: %s | Active:%s | Reserve:%d | Potjes:%d | Gewonnen:%d | Blasts:%d",
                        tostring(State.gachaStatus or "—"), tostring(State.gachaActive),
                        math.max(0, math.floor(tonumber(cfg.GachaReserveBlasts) or 0)),
                        State.gachaGames or 0, State.gachaWins or 0,
                        tonumber(LocalPlayer:GetAttribute("Blast")) or 0),
                    string.format("Boek: %s | Gekocht:%d | X2:%d | Rewards:%d | CashSlots:%d | Upgrades:%d | Base:%d/%d | Potions(Br:%d Ca:%d Bl:%d Lu:%d)",
                        State.bestBook, State.booksBought, State.x2Claims, State.rewardsClaimed, State.cashCollectedCount or 0, State.upgrades, State.maxedCount, State.placedCount,
                        State.brainPotionsUsed or 0, State.cashPotionsUsed or 0, State.blastPotionsUsed or 0, State.luckPotionsUsed or 0),
                    string.format("Blasts:%d | Ringen:%d | Meteors:%d (Owned:%s VolcUp:%d) | BossCases:%d | Skips:%d",
                        State.totalBlasts, State.ringsHit, State.meteorsHit or 0, tostring(LocalPlayer:GetAttribute("Meteors") or 0), State.volcanoUpgrades or 0, State.bossCasesOpened or 0, State.chaseSkips),
                    string.format("BossRuns:%d | BossBallen:%d (G:%d L:%d D:%d) HP:%s/%s",
                        State.bossRuns, State.bossBallsHit, State.bossGroundHits, State.bossAirHits, State.bossWallDodges, fmtNum(bHp), fmtNum(bMax)),
                    "--- Diagnostics ---", formatDiagnostics(20),
                    "--- Slots ---", State.slotLinesText,
                }
                copyBtnSeq += 1
                local mySeq = copyBtnSeq
                if clip then
                    safeCall("UI.CopyReport", clip, table.concat(lines, "\n"))
                    b.Text = "Rapport gekopieerd!"
                    tween(st, FAST_TI, { Color = C.Mint, Transparency = 0.05 })
                else
                    b.Text = "Geen clipboard beschikbaar"
                    tween(st, FAST_TI, { Color = C.Amber, Transparency = 0.1 })
                end
                task.delay(1.2, function()
                    if b and b.Parent and mySeq == copyBtnSeq then
                        b.Text = Diagnostics.errorCount > 0 and ("Copy Debug Rapport (" .. Diagnostics.errorCount .. " err)") or "Copy Debug Rapport"
                        tween(st, FAST_TI, { Color = C.Cyan, Transparency = 0.42 })
                    end
                end)
            end)
        end

        bind(diagPill.MouseButton1Click, function() selectTab("Stats & Debug", false) end)
        attachHover(diagPill, diagPill, C.Card, C.CardHov, diagStroke, C.Border, C.BorderHi)

        local footer = Instance.new("Frame", main)
        footer.Size = UDim2.new(1, 0, 0, 24)
        footer.Position = UDim2.new(0, 0, 1, -24)
        footer.BackgroundColor3 = C.Panel
        footer.BackgroundTransparency = 0.18
        footer.BorderSizePixel = 0

        local fd = Instance.new("Frame", footer)
        fd.Size = UDim2.new(1, 0, 0, 1)
        fd.BackgroundColor3 = C.Border
        fd.BackgroundTransparency = 0.35
        fd.BorderSizePixel = 0

        mkLabel(footer, "RightCtrl: verbergen", UDim2.new(0.5, 0, 1, 0), UDim2.fromOffset(14, 0), Enum.Font.Code, 9, C.Muted)

        local liveDot = Instance.new("Frame", footer)
        liveDot.Size = UDim2.fromOffset(6, 6)
        liveDot.Position = UDim2.new(1, -82, 0.5, -3)
        liveDot.BackgroundColor3 = C.Mint
        liveDot.BorderSizePixel = 0
        addCorner(liveDot, 3)

        local footerStatus = mkLabel(footer, "v4.2 · Live", UDim2.fromOffset(68, 24), UDim2.new(1, -72, 0, 0), Enum.Font.Code, 9, C.Muted)

        selectTab("Train & Base", true)

        UI = {
            sg = sg, winWrap = winWrap, modeDot = modeDot, modeLbl = modeLbl, modeStroke = modeStroke, miniDot = miniDot, miniStroke = miniStroke, miniGlow = miniGlow,
            glowHalo = glowHalo, bgGr = bgGr, liveDot = liveDot, footerStatus = footerStatus, diagDot = diagDot, diagLbl = diagLbl, diagStroke = diagStroke,
            kpiRbVal = kpiRbVal, kpiRbSub = kpiRbSub, kpiBpVal = kpiBpVal, kpiBpBar = kpiBpBar, kpiBaseVal = kpiBaseVal, kpiBaseBar = kpiBaseBar,
            kpiBookVal = kpiBookVal, kpiBookSub = kpiBookSub, eventHdr = eventHdr, eventInfoLbl = eventInfoLbl, eventCardStroke = eventCardStroke, evBadges = evBadges,
            wheelHdr = wheelHdr, wheelInfoLbl = wheelInfoLbl, wheelCardStroke = wheelCardStroke,
            gachaHdr = gachaHdr, gachaInfoLbl = gachaInfoLbl, gachaCardStroke = gachaCardStroke,
            slotsLbl = slotsLbl, bossInfoLbl = bossInfoLbl,
            pageTrain = pageTrain, pageEvents = pageEvents, pageBlast = pageBlast, pageSystem = pageSystem,
            statTimeVal = statTimeVal, statZoneVal = statZoneVal, statInvVal = statInvVal, statPotVal = statPotVal,
            stBlasts = stBlasts, stBlastsSub = stBlastsSub, stRings = stRings, stBoss = stBoss, stBossSub = stBossSub,
            stOni = stOni, stOniSub = stOniSub, stX2 = stX2, stBooks = stBooks,
            stRewards = stRewards, stRewardsSub = stRewardsSub, stSkips = stSkips, copyBtn = copyBtn,
            formatActiveMod = formatActiveMod, setBadge = setBadge, tween = tween, BAR_TI = BAR_TI, PULSE_TI = PULSE_TI, C = C,
        }
    end

    task.spawn(function()
        local C = UI.C
        local lastSlots, lastModeAccent = "", nil
        local lastBpRatio, lastBaseRatio, lastAllMax, lastErrCount, lastWarnCount = -1, -1, nil, -1, -1

        local function setTxt(lbl, txt) if lbl.Text ~= txt then lbl.Text = txt end end
        local function setColor(obj, prop, col) if obj[prop] ~= col then obj[prop] = col end end

        local function modeCol(m)
            if m == "BOSS EVENT" or m == "BOSS RUN" or m == "BOSS BLAST" or m == "LUCKY ONI" or m == "GACHA EVENT" or m == "CHASE -> SAFE" then return C.Amber, true
            elseif m == "CANDY STORM" or string.find(m, "X", 1, true) or m == "FAST-TP" or m == "VERKOPEN" then return C.Mint, true
            elseif m == "TRAINING" or m == "REBIRTH" then return C.Cyan, false else return C.Muted, false end
        end

        while State.alive and UI.sg and UI.sg.Parent do
            local mc, isHot = modeCol(State.currentMode)
            if UI.miniDot.BackgroundColor3 ~= mc then
                UI.miniDot.BackgroundColor3 = mc
                UI.miniStroke.Color = mc
                UI.miniGlow.BackgroundColor3 = mc
            end

            if lastModeAccent ~= mc then
                lastModeAccent = mc
                local edgeCol = (mc == C.Muted) and C.Cyan or mc
                UI.bgGr.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, edgeCol),
                    ColorSequenceKeypoint.new(0.5, (mc == C.Amber) and Color3.fromRGB(255, 118, 48) or C.Blue),
                    ColorSequenceKeypoint.new(1, (mc == C.Amber) and Color3.fromRGB(255, 224, 110) or C.Mint)
                })
                UI.glowHalo.BackgroundColor3 = edgeCol
                UI.liveDot.BackgroundColor3 = (mc == C.Muted) and C.Mint or mc
            end

            if UI.winWrap.Visible then
                setColor(UI.modeDot, "BackgroundColor3", mc)
                setTxt(UI.modeLbl, State.currentMode)
                setColor(UI.modeStroke, "Color", (State.currentMode == "IDLE") and C.Border or mc)

                if isHot then
                    UI.modeDot.BackgroundTransparency = 0
                    UI.tween(UI.modeDot, UI.PULSE_TI, { BackgroundTransparency = 0.55 })
                elseif UI.modeDot.BackgroundTransparency ~= 0 then
                    UI.modeDot.BackgroundTransparency = 0
                end

                if Diagnostics.errorCount ~= lastErrCount or Diagnostics.warnCount ~= lastWarnCount then
                    lastErrCount = Diagnostics.errorCount
                    lastWarnCount = Diagnostics.warnCount
                    if lastErrCount > 0 then
                        setTxt(UI.diagLbl, tostring(lastErrCount))
                        setColor(UI.diagLbl, "TextColor3", C.Danger)
                        setColor(UI.diagDot, "BackgroundColor3", C.Danger)
                        setColor(UI.diagStroke, "Color", C.Danger)
                    elseif lastWarnCount > 0 then
                        setTxt(UI.diagLbl, tostring(lastWarnCount))
                        setColor(UI.diagLbl, "TextColor3", C.Amber)
                        setColor(UI.diagDot, "BackgroundColor3", C.Amber)
                        setColor(UI.diagStroke, "Color", C.Amber)
                    else
                        setTxt(UI.diagLbl, "0")
                        setColor(UI.diagLbl, "TextColor3", C.Muted)
                        setColor(UI.diagDot, "BackgroundColor3", C.Mint)
                        setColor(UI.diagStroke, "Color", C.Border)
                    end
                    if UI.copyBtn.Text ~= "Rapport gekopieerd!" and UI.copyBtn.Text ~= "Geen clipboard beschikbaar" then
                        setTxt(UI.copyBtn, lastErrCount > 0 and ("Copy Debug Rapport (" .. lastErrCount .. " err)") or "Copy Debug Rapport")
                    end
                end

                local _, rCur, bp, req = canRebirthNow()
                setTxt(UI.kpiRbVal, tostring(rCur))
                setTxt(UI.kpiRbSub, string.format("+%d deze sessie", math.max(0, rCur - State.startRebirths)))
                setTxt(UI.kpiBpVal, string.format("%s / %s", fmtNum(bp), req == -1 and "MAX" or (req > 0 and fmtNum(req) or "?")))

                local bpRatio = (req == -1) and 1 or ((req > 0) and math.clamp(bp / req, 0, 1) or 0)
                if math.abs(bpRatio - lastBpRatio) > 0.002 then
                    lastBpRatio = bpRatio
                    UI.tween(UI.kpiBpBar, UI.BAR_TI, { Size = UDim2.new(bpRatio, 0, 1, 0) })
                end

                local allMax = (State.placedCount > 0 and State.maxedCount >= State.placedCount)
                setTxt(UI.kpiBaseVal, string.format("%d / %d", State.maxedCount, State.placedCount))
                if allMax ~= lastAllMax then
                    lastAllMax = allMax
                    local col = allMax and C.Mint or C.Cyan
                    UI.kpiBaseVal.TextColor3 = col
                    UI.kpiBaseBar.BackgroundColor3 = col
                end

                local baseRatio = (State.placedCount > 0) and math.clamp(State.maxedCount / State.placedCount, 0, 1) or 0
                if math.abs(baseRatio - lastBaseRatio) > 0.002 then
                    lastBaseRatio = baseRatio
                    UI.tween(UI.kpiBaseBar, UI.BAR_TI, { Size = UDim2.new(baseRatio, 0, 1, 0) })
                end

                setTxt(UI.kpiBookVal, State.bestBook)
                setTxt(UI.kpiBookSub, string.format("%d× bonus · %d gekocht", State.x2Claims, State.booksBought))

                if UI.pageTrain.Visible then
                    if lastSlots ~= State.slotLinesText then
                        lastSlots = State.slotLinesText
                        UI.slotsLbl.Text = State.slotLinesText
                    end
                elseif UI.pageEvents.Visible then
                    local now = getServerNow()
                    local evNow = getActiveEventReason(now)
                    local bAct = isBossActive()
                    local oAct = isLuckyOniActive()
                    local gAct = State.wheelGoldenActive
                    local gachaLive = (State.gachaActive == true) or (Workspace:FindFirstChild("ActiveEvent_ClawMachineEvent") ~= nil)
                    local dRem = getAttrRemaining("DiscoEnds", now)
                    local bdRem = getAttrRemaining("BaldEnds", now)
                    local cRem = getAttrRemaining("CandyStormEnds", now)
                    local modAct = modTracker.name ~= nil and (modTracker.endsAt == 0 or modTracker.endsAt > now)
                    local boostTxt = (bdRem > 0 and ("BALD 3x (" .. fmtMmSs(bdRem) .. ")")) or (dRem > 0 and ("DISCO 3x (" .. fmtMmSs(dRem) .. ")")) or "Geen"

                    UI.setBadge(UI.evBadges.boss, bAct, C.Amber, "BOSS")
                    UI.setBadge(UI.evBadges.oni, oAct, C.Amber, "ONI")
                    UI.setBadge(UI.evBadges.mod, modAct, C.Mint, modAct and string.upper(string.sub(modTracker.name, 1, 5)) or "MOD")
                    UI.setBadge(UI.evBadges.candy, cRem > 0, C.Mint, cRem > 0 and fmtMmSs(cRem) or "CANDY")
                    UI.setBadge(UI.evBadges.golden, gAct, C.Amber, "GOLD")
                    UI.setBadge(UI.evBadges.gacha, gachaLive, C.Amber, "GACHA")

                    setColor(UI.eventCardStroke, "Color", evNow and C.Amber or ((gAct or gachaLive) and C.Mint or C.Border))
                    setColor(UI.eventHdr, "TextColor3", evNow and C.Amber or C.Cyan)
                    setTxt(UI.eventHdr, evNow and ("ACTIEF: " .. evNow .. (cfg.AutoBookTrain and " (BOOK GEPAUZEERD)" or "")) or ("EVENT PRIORITEIT  ·  Stand-by (" .. (cfg.AutoBlast and "Auto Blast" or (State.gachaActive and "Gacha Event" or (cfg.AutoBookTrain and "Book Train" or "Uit"))) .. ")"))
                    setTxt(UI.eventInfoLbl, string.format(
                        "Oni: R:%d/25 P:%d/10 (Done:%d)  ·  Mod: %s\nBoosts: %s  ·  Zone: %s",
                        tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0,
                        tonumber(LocalPlayer:GetAttribute("LuckyOniProgress")) or 0,
                        State.oniRollsDone or 0,
                        UI.formatActiveMod(now, true),
                        boostTxt,
                        State.trainZoneStatus
                    ))
                    setTxt(UI.wheelHdr, string.format("WHEEL STATUS  ·  %s  (Gedraaid: %d)", State.wheelStatus, State.wheelTotalSpins))
                    setColor(UI.wheelHdr, "TextColor3", gAct and C.Amber or C.Cyan)
                    setColor(UI.wheelCardStroke, "Color", gAct and C.Amber or C.Border)
                    setTxt(UI.wheelInfoLbl, string.format(
                        "Spins: %d  ·  Free: %d/%d  ·  Volgende: %s  ·  Golden: %s",
                        State.wheelSpins,
                        State.wheelFreeHeld,
                        State.wheelMaxFree,
                        fmtMmSs(State.wheelTimeLeft),
                        gAct and "ACTIEF" or "Nee"
                    ))

                    local curBlasts = tonumber(LocalPlayer:GetAttribute("Blast")) or 0
                    local resBlasts = math.max(0, math.floor(tonumber(cfg.GachaReserveBlasts) or 0))
                    setTxt(UI.gachaHdr, "GACHA STATUS  ·  " .. tostring(State.gachaStatus or "—"))
                    setColor(UI.gachaHdr, "TextColor3", gachaLive and C.Amber or C.Cyan)
                    setColor(UI.gachaCardStroke, "Color", gachaLive and C.Amber or C.Border)
                    setTxt(UI.gachaInfoLbl, string.format(
                        "Blasts: %d  ·  Reserve: %d  ·  Potjes: %d  ·  Gewonnen: %d",
                        curBlasts,
                        resBlasts,
                        State.gachaGames or 0,
                        State.gachaWins or 0
                    ))
                elseif UI.pageBlast.Visible then
                    local bAct = isBossActive()
                    local bHp = tonumber(ReplicatedStorage:GetAttribute("BossHP")) or 0
                    local bMax = tonumber(ReplicatedStorage:GetAttribute("BossMaxHP")) or 0
                    setTxt(UI.bossInfoLbl, string.format(
                        "Boss: %s  ·  Grond: %d  ·  Lucht: %d  ·  Dodges: %d\nHP: %s  ·  Cases: %d  ·  Meteors: %d",
                        bAct and "ACTIEF" or "Nee",
                        countGroundBallsLeft(),
                        countAirTargetsLeft(),
                        State.bossWallDodges,
                        (bMax > 0) and (fmtNum(bHp) .. "/" .. fmtNum(bMax)) or "—",
                        State.bossCasesOpened or 0,
                        State.meteorsHit or 0
                    ))
                elseif UI.pageSystem.Visible then
                    local invC = tonumber(LocalPlayer:GetAttribute("InventoryCount")) or 0
                    local invM = tonumber(LocalPlayer:GetAttribute("InventoryMax")) or 0
                    setTxt(UI.statTimeVal, fmtTime(os.time() - State.startTime))
                    setTxt(UI.statZoneVal, State.trainZoneStatus)
                    if invM > 0 and invC >= invM then
                        setTxt(UI.statInvVal, string.format("%d / %d (VOL)", invC, invM))
                        setColor(UI.statInvVal, "TextColor3", C.Amber)
                    else
                        setTxt(UI.statInvVal, string.format("%d / %d", invC, invM))
                        setColor(UI.statInvVal, "TextColor3", C.Text)
                    end
                    setTxt(UI.statPotVal, string.format("%d·%d·%d·%d",
                        State.brainPotionsUsed or 0,
                        State.cashPotionsUsed or 0,
                        State.blastPotionsUsed or 0,
                        State.luckPotionsUsed or 0))
                    setTxt(UI.stBlasts, tostring(State.totalBlasts))
                    setTxt(UI.stBlastsSub, string.format("Met:%d", State.meteorsHit or 0))
                    setTxt(UI.stRings, tostring(State.ringsHit))
                    setTxt(UI.stBoss, tostring(State.bossBallsHit))
                    setTxt(UI.stBossSub, string.format("G:%d · D:%d · C:%d", State.bossGroundHits, State.bossWallDodges, State.bossCasesOpened or 0))
                    setTxt(UI.stOni, tostring(State.oniFruitsHit))
                    setTxt(UI.stOniSub, string.format("R:%d/25 · Done:%d", tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0, State.oniRollsDone or 0))
                    setTxt(UI.stX2, tostring(State.x2Claims))
                    setTxt(UI.stBooks, tostring(State.booksBought))
                    setTxt(UI.stRewards, tostring(State.rewardsClaimed))
                    setTxt(UI.stRewardsSub, string.format("Volc:%d · Cash:%d", State.volcanoUpgrades or 0, State.cashCollectedCount or 0))
                    setTxt(UI.stSkips, tostring(State.chaseSkips))
                end
            end
            task.wait(TUNING.UiRefreshInterval)
        end
    end)
end