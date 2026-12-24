-- =====================================================================
--  MzD Hub v3.7 | UI.lua
--  Crystal-Obsidian v3.7 GUI (4 tabs) + dirty-checked live refresh loop.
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
            Bg = Color3.fromRGB(7, 11, 17), Panel = Color3.fromRGB(12, 19, 29), Card = Color3.fromRGB(16, 25, 38),
            CardHov = Color3.fromRGB(22, 34, 52), Border = Color3.fromRGB(30, 58, 78), Cyan = Color3.fromRGB(0, 229, 255),
            Mint = Color3.fromRGB(0, 245, 196), Blue = Color3.fromRGB(64, 145, 255), Amber = Color3.fromRGB(255, 184, 56),
            Danger = Color3.fromRGB(232, 68, 84), BtnTeal = Color3.fromRGB(13, 62, 82), Text = Color3.fromRGB(235, 247, 255),
            Muted = Color3.fromRGB(125, 152, 175), Off = Color3.fromRGB(38, 50, 66),
        }

        local sg = Instance.new("ScreenGui")
        sg.Name = "MzDHub_Modern"; sg.ResetOnSpawn = false; sg.IgnoreGuiInset = true
        sg.DisplayOrder = 15; sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling; sg.Parent = guiParent

        onCleanup(function()
            if sg and sg.Parent then pcall(function() sg:Destroy() end) end
        end)

        local function addStroke(p, col, th, tr)
            local s = Instance.new("UIStroke"); s.Color = col or C.Border; s.Thickness = th or 1
            s.Transparency = tr or 0; s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; s.Parent = p; return s
        end
        local function addCorner(p, r)
            local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = p; return c
        end
        local function clampVP(obj, x, y)
            local cam = Workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
            return math.clamp(x, 0, math.max(0, vp.X - obj.AbsoluteSize.X)), math.clamp(y, 0, math.max(0, vp.Y - obj.AbsoluteSize.Y))
        end
        local function makeDraggable(handle, target, onClick)
            local dragging, moved, ds, sp = false, false, nil, nil
            bind(handle.InputBegan, function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                    dragging = true; moved = false; ds = inp.Position; sp = target.Position
                end
            end)
            bind(UserInputService.InputChanged, function(inp)
                if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
                    local d = inp.Position - ds
                    if not moved and d.Magnitude > TUNING.DragThresholdPx then moved = true end
                    if moved then
                        local cx, cy = clampVP(target, sp.X.Offset + d.X, sp.Y.Offset + d.Y)
                        target.Position = UDim2.fromOffset(cx, cy)
                    end
                end
            end)
            bind(UserInputService.InputEnded, function(inp)
                if dragging and (inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch) then
                    dragging = false
                    if not moved and onClick then onClick() end
                end
            end)
        end

        local vp = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
        local main = Instance.new("Frame")
        main.Name = "MainWindow"; main.Size = UDim2.fromOffset(520, 448)
        main.Position = UDim2.fromOffset(math.max(0, math.floor((vp.X - 520) / 2)), math.max(0, math.floor((vp.Y - 448) / 2)))
        main.BackgroundColor3 = C.Bg; main.BorderSizePixel = 0; main.ClipsDescendants = true; main.Parent = sg
        addCorner(main, 14)
        local bgSt = addStroke(main, C.Cyan, 1.5, 0.15)
        local bgGr = Instance.new("UIGradient", bgSt)
        bgGr.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, C.Cyan), ColorSequenceKeypoint.new(0.5, C.Blue), ColorSequenceKeypoint.new(1, C.Mint) })
        bgGr.Rotation = 35

        local topbar = Instance.new("Frame", main)
        topbar.Size = UDim2.new(1, 0, 0, 46); topbar.BackgroundColor3 = C.Panel; topbar.BackgroundTransparency = 0.08; topbar.BorderSizePixel = 0
        local td = Instance.new("Frame", topbar); td.Size = UDim2.new(1, 0, 0, 1); td.Position = UDim2.new(0, 0, 1, -1); td.BackgroundColor3 = C.Border; td.BorderSizePixel = 0

        local logoB = Instance.new("Frame", topbar); logoB.Size = UDim2.fromOffset(42, 26); logoB.Position = UDim2.fromOffset(12, 10)
        logoB.BackgroundColor3 = Color3.new(1, 1, 1); logoB.BorderSizePixel = 0; addCorner(logoB, 7)
        local lg = Instance.new("UIGradient", logoB); lg.Color = ColorSequence.new(Color3.fromRGB(0, 195, 225), Color3.fromRGB(0, 230, 175)); lg.Rotation = 45
        local lt = Instance.new("TextLabel", logoB); lt.Size = UDim2.fromScale(1, 1); lt.BackgroundTransparency = 1
        lt.Font = Enum.Font.GothamBlack; lt.Text = "MzD"; lt.TextColor3 = Color3.fromRGB(6, 16, 22); lt.TextSize = 12

        local titleL = Instance.new("TextLabel", topbar); titleL.Size = UDim2.fromOffset(72, 46); titleL.Position = UDim2.fromOffset(62, 0)
        titleL.BackgroundTransparency = 1; titleL.Font = Enum.Font.GothamBold; titleL.Text = "MzD Hub"; titleL.TextColor3 = C.Text; titleL.TextSize = 14; titleL.TextXAlignment = Enum.TextXAlignment.Left

        local vpPill = Instance.new("Frame", topbar); vpPill.Size = UDim2.fromOffset(38, 18); vpPill.Position = UDim2.fromOffset(130, 14)
        vpPill.BackgroundColor3 = C.Card; vpPill.BorderSizePixel = 0; addCorner(vpPill, 5); addStroke(vpPill, C.Border, 1)
        local vt = Instance.new("TextLabel", vpPill); vt.Size = UDim2.fromScale(1, 1); vt.BackgroundTransparency = 1
        vt.Font = Enum.Font.Code; vt.Text = "v3.7"; vt.TextColor3 = C.Cyan; vt.TextSize = 10

        local modePill = Instance.new("Frame", topbar); modePill.Size = UDim2.fromOffset(130, 22); modePill.Position = UDim2.new(1, -206, 0.5, -11)
        modePill.BackgroundColor3 = C.Card; modePill.BorderSizePixel = 0; addCorner(modePill, 11)
        local modeStroke = addStroke(modePill, C.Border, 1)
        local modeDot = Instance.new("Frame", modePill); modeDot.Size = UDim2.fromOffset(7, 7); modeDot.Position = UDim2.new(0, 9, 0.5, -3.5)
        modeDot.BackgroundColor3 = C.Muted; modeDot.BorderSizePixel = 0; addCorner(modeDot, 4)
        local modeLbl = Instance.new("TextLabel", modePill); modeLbl.Size = UDim2.new(1, -24, 1, 0); modeLbl.Position = UDim2.fromOffset(21, 0)
        modeLbl.BackgroundTransparency = 1; modeLbl.Font = Enum.Font.GothamBold; modeLbl.Text = "IDLE"; modeLbl.TextColor3 = C.Text; modeLbl.TextSize = 10
        modeLbl.TextXAlignment = Enum.TextXAlignment.Left; modeLbl.TextTruncate = Enum.TextTruncate.AtEnd

        local minBtn = Instance.new("TextButton", topbar); minBtn.Size = UDim2.fromOffset(28, 28); minBtn.Position = UDim2.new(1, -68, 0.5, -14)
        minBtn.BackgroundColor3 = C.Card; minBtn.Font = Enum.Font.GothamBold; minBtn.Text = "–"; minBtn.TextColor3 = C.Text; minBtn.TextSize = 16; minBtn.BorderSizePixel = 0
        addCorner(minBtn, 8); addStroke(minBtn, C.Border, 1)
        local closeBtn = Instance.new("TextButton", topbar); closeBtn.Size = UDim2.fromOffset(28, 28); closeBtn.Position = UDim2.new(1, -34, 0.5, -14)
        closeBtn.BackgroundColor3 = C.Danger; closeBtn.Font = Enum.Font.GothamBold; closeBtn.Text = "×"; closeBtn.TextColor3 = Color3.new(1, 1, 1); closeBtn.TextSize = 17; closeBtn.BorderSizePixel = 0
        addCorner(closeBtn, 8)
        bind(closeBtn.MouseButton1Click, function() cleanupAll(true) end)

        local miniTile = Instance.new("Frame"); miniTile.Name = "MzD_MiniSquare"; miniTile.Size = UDim2.fromOffset(58, 58)
        miniTile.Position = UDim2.fromOffset(24, 180); miniTile.BackgroundColor3 = C.Panel; miniTile.BorderSizePixel = 0; miniTile.Visible = false; miniTile.Parent = sg
        addCorner(miniTile, 14)
        local miniStroke = addStroke(miniTile, C.Cyan, 1.8, 0.1)
        local mIn = Instance.new("Frame", miniTile); mIn.Size = UDim2.new(1, -6, 1, -6); mIn.Position = UDim2.fromOffset(3, 3); mIn.BackgroundColor3 = C.Card; mIn.BorderSizePixel = 0; addCorner(mIn, 11)
        local mLg = Instance.new("TextLabel", mIn); mLg.Size = UDim2.new(1, 0, 0, 26); mLg.Position = UDim2.fromOffset(0, 10); mLg.BackgroundTransparency = 1
        mLg.Font = Enum.Font.GothamBlack; mLg.Text = "MzD"; mLg.TextColor3 = C.Cyan; mLg.TextSize = 15
        local mSb = Instance.new("TextLabel", mIn); mSb.Size = UDim2.new(1, 0, 0, 14); mSb.Position = UDim2.fromOffset(0, 32); mSb.BackgroundTransparency = 1
        mSb.Font = Enum.Font.Code; mSb.Text = "OPEN"; mSb.TextColor3 = C.Muted; mSb.TextSize = 9
        local miniDot = Instance.new("Frame", miniTile); miniDot.Size = UDim2.fromOffset(10, 10); miniDot.Position = UDim2.new(1, -12, 0, 4)
        miniDot.BackgroundColor3 = C.Mint; miniDot.BorderSizePixel = 0; addCorner(miniDot, 5); addStroke(miniDot, C.Bg, 1.5)

        local minimized = false
        local function setMinimized(st) minimized = st; main.Visible = not st; miniTile.Visible = st end
        bind(minBtn.MouseButton1Click, function() setMinimized(true) end)
        makeDraggable(topbar, main, nil)
        makeDraggable(miniTile, miniTile, function() setMinimized(false) end)
        bind(UserInputService.InputBegan, function(inp, gp)
            if not gp and inp.KeyCode == Enum.KeyCode.RightControl then
                if minimized then setMinimized(false) else main.Visible = not main.Visible end
            end
        end)

        local kpiStrip = Instance.new("Frame", main); kpiStrip.Size = UDim2.new(1, -24, 0, 62); kpiStrip.Position = UDim2.fromOffset(12, 54); kpiStrip.BackgroundTransparency = 1
        local function mkKpi(xs, ws, lbl, acc, bar)
            local b = Instance.new("Frame", kpiStrip); b.Size = UDim2.new(ws, -6, 1, 0); b.Position = UDim2.new(xs, 3, 0, 0)
            b.BackgroundColor3 = C.Panel; b.BorderSizePixel = 0; addCorner(b, 10); addStroke(b, C.Border, 1)
            local t = Instance.new("TextLabel", b); t.Size = UDim2.new(1, -14, 0, 14); t.Position = UDim2.fromOffset(9, 7); t.BackgroundTransparency = 1
            t.Font = Enum.Font.Code; t.TextSize = 9; t.TextColor3 = C.Muted; t.TextXAlignment = Enum.TextXAlignment.Left; t.Text = lbl
            local v = Instance.new("TextLabel", b); v.Size = UDim2.new(1, -14, 0, 22); v.Position = UDim2.fromOffset(9, 21); v.BackgroundTransparency = 1
            v.Font = Enum.Font.GothamBold; v.TextSize = 14; v.TextColor3 = acc; v.TextXAlignment = Enum.TextXAlignment.Left; v.TextTruncate = Enum.TextTruncate.AtEnd; v.Text = "—"
            local s = Instance.new("TextLabel", b); s.Size = UDim2.new(1, -14, 0, 12); s.Position = UDim2.fromOffset(9, 43); s.BackgroundTransparency = 1
            s.Font = Enum.Font.Gotham; s.TextSize = 9; s.TextColor3 = C.Muted; s.TextXAlignment = Enum.TextXAlignment.Left; s.TextTruncate = Enum.TextTruncate.AtEnd; s.Text = ""
            local bf = nil
            if bar then
                local bg = Instance.new("Frame", b); bg.Size = UDim2.new(1, -18, 0, 4); bg.Position = UDim2.new(0, 9, 1, -10); bg.BackgroundColor3 = C.Off; bg.BorderSizePixel = 0; addCorner(bg, 2)
                bf = Instance.new("Frame", bg); bf.Size = UDim2.new(0, 0, 1, 0); bf.BackgroundColor3 = acc; bf.BorderSizePixel = 0; addCorner(bf, 2); s.Visible = false
            end
            return v, s, bf
        end
        local kpiRbVal, kpiRbSub = mkKpi(0.00, 0.21, "REBIRTHS", C.Amber, false)
        local kpiBpVal, _, kpiBpBar = mkKpi(0.21, 0.34, "BRAINPOWER / DOEL", C.Mint, true)
        local kpiBaseVal, _, kpiBaseBar = mkKpi(0.55, 0.22, "BASE MAX", C.Cyan, true)
        local kpiBookVal, kpiBookSub = mkKpi(0.77, 0.23, "ACTIEF BOEK", C.Text, false)

        local navWrap = Instance.new("Frame", main); navWrap.Size = UDim2.new(1, -24, 0, 34); navWrap.Position = UDim2.fromOffset(12, 124)
        navWrap.BackgroundColor3 = C.Panel; navWrap.BorderSizePixel = 0; addCorner(navWrap, 9); addStroke(navWrap, C.Border, 1)
        local contentArea = Instance.new("Frame", main); contentArea.Size = UDim2.new(1, -24, 1, -174); contentArea.Position = UDim2.fromOffset(12, 164); contentArea.BackgroundTransparency = 1

        local tabs, pages = {}, {}
        local function createTab(name, xs, ws)
            local btn = Instance.new("TextButton", navWrap); btn.Size = UDim2.new(ws, -6, 1, -6); btn.Position = UDim2.new(xs, 3, 0, 3)
            btn.BackgroundColor3 = C.Panel; btn.BackgroundTransparency = 1; btn.Font = Enum.Font.GothamBold; btn.Text = name; btn.TextColor3 = C.Muted; btn.TextSize = 11; btn.BorderSizePixel = 0; addCorner(btn, 7)
            local pg = Instance.new("ScrollingFrame", contentArea); pg.Size = UDim2.fromScale(1, 1); pg.BackgroundTransparency = 1; pg.BorderSizePixel = 0
            pg.ScrollBarThickness = 3; pg.ScrollBarImageColor3 = C.Border; pg.CanvasSize = UDim2.fromOffset(0, 0); pg.AutomaticCanvasSize = Enum.AutomaticSize.Y; pg.Visible = false
            local lay = Instance.new("UIListLayout", pg); lay.Padding = UDim.new(0, 7); lay.SortOrder = Enum.SortOrder.LayoutOrder
            local pad = Instance.new("UIPadding", pg); pad.PaddingRight = UDim.new(0, 4); pad.PaddingBottom = UDim.new(0, 6)
            tabs[name] = btn; pages[name] = pg
            bind(btn.MouseButton1Click, function()
                for tn, tb in pairs(tabs) do
                    local act = (tn == name)
                    tb.BackgroundTransparency = act and 0 or 1; tb.BackgroundColor3 = C.BtnTeal; tb.TextColor3 = act and C.Cyan or C.Muted; pages[tn].Visible = act
                end
            end)
            return pg
        end

        local function mkToggle(pg, title, sub, key, ord, cb)
            local c = Instance.new("Frame", pg); c.Size = UDim2.new(1, -2, 0, 46); c.BackgroundColor3 = C.Card; c.BorderSizePixel = 0; c.LayoutOrder = ord
            addCorner(c, 9); addStroke(c, C.Border, 1)
            local st = Instance.new("Frame", c); st.Size = UDim2.new(0, 3, 0, 24); st.Position = UDim2.new(0, 0, 0.5, -12); st.BackgroundColor3 = C.Mint; st.BorderSizePixel = 0; addCorner(st, 2)
            local lb = Instance.new("TextLabel", c); lb.Size = UDim2.new(1, -76, 0, 18); lb.Position = UDim2.fromOffset(14, 6); lb.BackgroundTransparency = 1
            lb.Font = Enum.Font.GothamBold; lb.Text = title; lb.TextColor3 = C.Text; lb.TextSize = 12; lb.TextXAlignment = Enum.TextXAlignment.Left
            local sb = Instance.new("TextLabel", c); sb.Size = UDim2.new(1, -76, 0, 15); sb.Position = UDim2.fromOffset(14, 24); sb.BackgroundTransparency = 1
            sb.Font = Enum.Font.Gotham; sb.Text = sub; sb.TextColor3 = C.Muted; sb.TextSize = 10; sb.TextXAlignment = Enum.TextXAlignment.Left; sb.TextTruncate = Enum.TextTruncate.AtEnd
            local sw = Instance.new("TextButton", c); sw.Size = UDim2.fromOffset(44, 22); sw.Position = UDim2.new(1, -56, 0.5, -11); sw.Text = ""; sw.AutoButtonColor = false; sw.BorderSizePixel = 0; addCorner(sw, 11)
            local kn = Instance.new("Frame", sw); kn.Size = UDim2.fromOffset(16, 16); kn.BackgroundColor3 = Color3.new(1, 1, 1); kn.BorderSizePixel = 0; addCorner(kn, 8)
            local function sync(inst)
                local on = cfg[key]
                if inst then
                    sw.BackgroundColor3 = on and C.Mint or C.Off
                    kn.Position = on and UDim2.fromOffset(25, 3) or UDim2.fromOffset(3, 3)
                    st.BackgroundTransparency = on and 0 or 1
                else
                    TweenService:Create(sw, TweenInfo.new(0.15), { BackgroundColor3 = on and C.Mint or C.Off }):Play()
                    TweenService:Create(kn, TweenInfo.new(0.15), { Position = on and UDim2.fromOffset(25, 3) or UDim2.fromOffset(3, 3) }):Play()
                    TweenService:Create(st, TweenInfo.new(0.15), { BackgroundTransparency = on and 0 or 1 }):Play()
                end
            end
            uiSyncCallbacks[key] = function() sync(false) end
            bind(sw.MouseButton1Click, function()
                cfg[key] = not cfg[key]
                sync(false)
                if cb then safeCall("UI.Toggle." .. key, cb, cfg[key]) end
            end)
            sync(true)
        end

        local function mkBtn(pg, txt, col, ord, cb)
            local b = Instance.new("TextButton", pg); b.Size = UDim2.new(1, -2, 0, 31); b.BackgroundColor3 = col
            b.Font = Enum.Font.GothamBold; b.Text = txt; b.TextColor3 = C.Text; b.TextSize = 12; b.BorderSizePixel = 0; b.LayoutOrder = ord
            addCorner(b, 8); addStroke(b, C.Cyan, 1, 0.45)
            bind(b.MouseButton1Click, function() cb(b) end)
            return b
        end

        -- TAB 1: TRAIN & BASE
        local pageTrain = createTab("Train & Base", 0.00, 0.25)
        mkToggle(pageTrain, "Book Training (Equip + Buy + 2x)", "Pakt beste boek, koopt betere & claimt 2x bonus", "AutoBookTrain", 1, function(on) if on and not isBlastFarmingActive() then equipBestBookNow() end end)
        mkToggle(pageTrain, "Auto Rebirth", "Rebirth zodra BrainPower het doel bereikt", "AutoRebirth", 2)
        mkToggle(pageTrain, "Auto Max Base Brainrots", "Upgradet naar max en gaat zelf uit als alles MAX is", "AutoUpgradeBrainrots", 3)
        mkToggle(pageTrain, "Auto Claim Playtime & Daily", "Claimt spins, Divine, Secret Totem & Eternal automatisch", "AutoClaimRewards", 4)
        mkBtn(pageTrain, "Collect All Cash Nu", C.BtnTeal, 5, function(b)
            local n = collectAllBaseCashNow()
            b.Text = "Geïnd (" .. tostring(n) .. " slots)!"
            task.delay(1.2, function() if b and b.Parent then b.Text = "Collect All Cash Nu" end end)
        end)

        local slotsCard = Instance.new("Frame", pageTrain); slotsCard.Size = UDim2.new(1, -2, 0, 20); slotsCard.AutomaticSize = Enum.AutomaticSize.Y
        slotsCard.BackgroundColor3 = C.Panel; slotsCard.BorderSizePixel = 0; slotsCard.LayoutOrder = 6; addCorner(slotsCard, 9); addStroke(slotsCard, C.Border, 1)
        local scP = Instance.new("UIPadding", slotsCard); scP.PaddingTop = UDim.new(0, 8); scP.PaddingBottom = UDim.new(0, 8); scP.PaddingLeft = UDim.new(0, 10); scP.PaddingRight = UDim.new(0, 10)
        Instance.new("UIListLayout", slotsCard).Padding = UDim.new(0, 4)
        local sHdr = Instance.new("TextLabel", slotsCard); sHdr.Size = UDim2.new(1, 0, 0, 14); sHdr.BackgroundTransparency = 1; sHdr.Font = Enum.Font.Code; sHdr.Text = "BASE BRAINROTS"; sHdr.TextColor3 = C.Cyan; sHdr.TextSize = 10; sHdr.TextXAlignment = Enum.TextXAlignment.Left
        local slotsLbl = Instance.new("TextLabel", slotsCard); slotsLbl.Size = UDim2.new(1, 0, 0, 0); slotsLbl.AutomaticSize = Enum.AutomaticSize.Y; slotsLbl.BackgroundTransparency = 1
        slotsLbl.Font = Enum.Font.Code; slotsLbl.TextColor3 = C.Text; slotsLbl.TextSize = 10; slotsLbl.TextXAlignment = Enum.TextXAlignment.Left; slotsLbl.TextYAlignment = Enum.TextYAlignment.Top; slotsLbl.Text = "Base laden..."

        -- TAB 2: EVENTS
        local pageEvents = createTab("Events", 0.25, 0.25)
        local evCard = Instance.new("Frame", pageEvents); evCard.Size = UDim2.new(1, -2, 0, 86); evCard.BackgroundColor3 = C.Panel; evCard.BorderSizePixel = 0; evCard.LayoutOrder = 1
        addCorner(evCard, 9); local eventCardStroke = addStroke(evCard, C.Border, 1)
        local eventHdr = Instance.new("TextLabel", evCard); eventHdr.Size = UDim2.new(1, -20, 0, 14); eventHdr.Position = UDim2.fromOffset(10, 7); eventHdr.BackgroundTransparency = 1
        eventHdr.Font = Enum.Font.Code; eventHdr.Text = "EVENT PRIORITEIT  ·  Laden..."; eventHdr.TextColor3 = C.Cyan; eventHdr.TextSize = 10; eventHdr.TextXAlignment = Enum.TextXAlignment.Left
        local eventInfoLbl = Instance.new("TextLabel", evCard); eventInfoLbl.Size = UDim2.new(1, -20, 0, 56); eventInfoLbl.Position = UDim2.fromOffset(10, 23); eventInfoLbl.BackgroundTransparency = 1
        eventInfoLbl.Font = Enum.Font.GothamMedium; eventInfoLbl.TextColor3 = C.Text; eventInfoLbl.TextSize = 10.5; eventInfoLbl.TextXAlignment = Enum.TextXAlignment.Left; eventInfoLbl.TextYAlignment = Enum.TextYAlignment.Top
        eventInfoLbl.Text = "Laden..."

        mkToggle(pageEvents, "1. Auto Farm Boss Event", "Pauzeert Book Train -> Boss blast & ballen -> Hervat", "AutoBossEvent", 2, function(on) if on then local r = getActiveEventReason(); if r then engageEventMode(r) end end end)
        mkToggle(pageEvents, "2. Auto Farm Lucky Oni Event", "Stopt Book Train -> Vangt fruit in vlucht (10 = 1 Roll)", "AutoOniEvent", 3, function(on) if on then local r = getActiveEventReason(); if r then engageEventMode(r) end end end)
        mkToggle(pageEvents, "Auto Roll Lucky Oni (Optioneel)", "Roept Oni.Roll aan zodra Rolls > 0 (args ongecheckt)", "AutoOniRoll", 4)
        mkToggle(pageEvents, "3. Auto Blast Modifier Events (7x+)", "Lava 8x · Electric 7.5x · Hacker 7x · Taco 7x", "AutoModifierEvents", 5)
        mkToggle(pageEvents, "4. Auto Candy Storm Event", "Vangt snoep tijdens vlucht zodra CandyStorm actief is", "AutoCandyStorm", 6)
        mkToggle(pageEvents, "Terug naar trainingsplek na Event", "Zet je na afloop terug op je vorige trainingsplek", "ReturnAfterEvent", 7)
        mkToggle(pageEvents, "Auto Wheel Spin (Fast)", "Remote (3x bij Golden Wheel, geen TP)", "AutoWheel", 8)
        mkToggle(pageEvents, "Save voor Golden Wheel", "Spaart tot WheelGolden; draait 1 bij 10/10 cap", "WheelSaveForGolden", 9)
        mkToggle(pageEvents, "Auto TP Bonus TrainingZone (X2–X5)", "Pakt PowerEvent zones (pauzeert bij top-events)", "AutoTrainZoneTP", 10)

        local wheelCard = Instance.new("Frame", pageEvents); wheelCard.Size = UDim2.new(1, -2, 0, 48); wheelCard.BackgroundColor3 = C.Panel; wheelCard.BorderSizePixel = 0; wheelCard.LayoutOrder = 11
        addCorner(wheelCard, 9); local wheelCardStroke = addStroke(wheelCard, C.Border, 1)
        local wheelHdr = Instance.new("TextLabel", wheelCard); wheelHdr.Size = UDim2.new(1, -20, 0, 14); wheelHdr.Position = UDim2.fromOffset(10, 6); wheelHdr.BackgroundTransparency = 1
        wheelHdr.Font = Enum.Font.Code; wheelHdr.Text = "WHEEL STATUS"; wheelHdr.TextColor3 = C.Cyan; wheelHdr.TextSize = 10; wheelHdr.TextXAlignment = Enum.TextXAlignment.Left
        local wheelInfoLbl = Instance.new("TextLabel", wheelCard); wheelInfoLbl.Size = UDim2.new(1, -20, 0, 18); wheelInfoLbl.Position = UDim2.fromOffset(10, 22); wheelInfoLbl.BackgroundTransparency = 1
        wheelInfoLbl.Font = Enum.Font.GothamMedium; wheelInfoLbl.TextColor3 = C.Text; wheelInfoLbl.TextSize = 11; wheelInfoLbl.TextXAlignment = Enum.TextXAlignment.Left; wheelInfoLbl.Text = "—"

        -- TAB 3: BLAST & BOSS
        local pageBlast = createTab("Blast & Boss", 0.50, 0.25)
        mkToggle(pageBlast, "Auto Blast Farm (Altijd)", "Permanent Blast farmen (ook zonder actief event)", "AutoBlast", 1)
        mkToggle(pageBlast, "Auto Sell (Als Vol)", "Verkoopt niet-favorieten bij volle inventory", "AutoSellWhenFull", 2)
        mkToggle(pageBlast, "Boss Ball Run & Luchtballen", "Rent langs alle grondballen (10-stud radius!)", "BossBallMagnet", 3)
        mkToggle(pageBlast, "Speed & Magnet Step Assist", "Veilige 22-stud stappen + forward boost vóór wave", "BossStepAssist", 4)
        mkToggle(pageBlast, "Ontwijk Boss Blokken & Jump", "Raycast ontwijkt LavaProp-muren + springt over golven", "BossAvoidWalls", 5)
        mkToggle(pageBlast, "Skip Drop & Chase Cutscenes", "Slaat dozen/totem popups & boss-intro direct over", "SkipAllCutscenes", 6)

        local bCard = Instance.new("Frame", pageBlast); bCard.Size = UDim2.new(1, -2, 0, 56); bCard.BackgroundColor3 = C.Panel; bCard.BorderSizePixel = 0; bCard.LayoutOrder = 7
        addCorner(bCard, 9); addStroke(bCard, C.Border, 1)
        local bHdr = Instance.new("TextLabel", bCard); bHdr.Size = UDim2.new(1, -20, 0, 14); bHdr.Position = UDim2.fromOffset(10, 7); bHdr.BackgroundTransparency = 1
        bHdr.Font = Enum.Font.Code; bHdr.Text = "LIVE BOSS & ONI VLIEG STATUS"; bHdr.TextColor3 = C.Cyan; bHdr.TextSize = 10; bHdr.TextXAlignment = Enum.TextXAlignment.Left
        local bossInfoLbl = Instance.new("TextLabel", bCard); bossInfoLbl.Size = UDim2.new(1, -20, 0, 26); bossInfoLbl.Position = UDim2.fromOffset(10, 24); bossInfoLbl.BackgroundTransparency = 1
        bossInfoLbl.Font = Enum.Font.GothamMedium; bossInfoLbl.TextColor3 = C.Text; bossInfoLbl.TextSize = 11; bossInfoLbl.TextXAlignment = Enum.TextXAlignment.Left; bossInfoLbl.Text = "—"

        -- TAB 4: STATS & DEBUG
        local pageSystem = createTab("Stats & Debug", 0.75, 0.25)
        local infoStrip = Instance.new("Frame", pageSystem); infoStrip.Size = UDim2.new(1, -2, 0, 48); infoStrip.BackgroundColor3 = C.Panel; infoStrip.BorderSizePixel = 0; infoStrip.LayoutOrder = 1
        addCorner(infoStrip, 9); addStroke(infoStrip, C.Border, 1)
        local function mkCell(xs, ws, ti)
            local f = Instance.new("Frame", infoStrip); f.Size = UDim2.new(ws, -8, 1, -12); f.Position = UDim2.new(xs, 6, 0, 6); f.BackgroundTransparency = 1
            local h = Instance.new("TextLabel", f); h.Size = UDim2.new(1, 0, 0, 12); h.BackgroundTransparency = 1; h.Font = Enum.Font.Code; h.Text = ti; h.TextColor3 = C.Muted; h.TextSize = 9; h.TextXAlignment = Enum.TextXAlignment.Left
            local v = Instance.new("TextLabel", f); v.Size = UDim2.new(1, 0, 0, 20); v.Position = UDim2.fromOffset(0, 13); v.BackgroundTransparency = 1; v.Font = Enum.Font.GothamBold; v.Text = "—"; v.TextColor3 = C.Text; v.TextSize = 12; v.TextXAlignment = Enum.TextXAlignment.Left; v.TextTruncate = Enum.TextTruncate.AtEnd
            return v
        end
        local statTimeVal = mkCell(0.00, 0.25, "SESSIEDUUR")
        local statZoneVal = mkCell(0.25, 0.45, "TRAININGZONE")
        local statInvVal  = mkCell(0.70, 0.30, "INVENTORY")

        local gridHolder = Instance.new("Frame", pageSystem); gridHolder.Size = UDim2.new(1, -2, 0, 112); gridHolder.BackgroundTransparency = 1; gridHolder.LayoutOrder = 2
        local grid = Instance.new("UIGridLayout", gridHolder); grid.CellSize = UDim2.new(0.25, -6, 0, 52); grid.CellPadding = UDim2.fromOffset(8, 8); grid.SortOrder = Enum.SortOrder.LayoutOrder
        local function mkTile(lbl, acc, ord)
            local t = Instance.new("Frame", gridHolder); t.BackgroundColor3 = C.Card; t.BorderSizePixel = 0; t.LayoutOrder = ord; addCorner(t, 8); addStroke(t, C.Border, 1)
            local h = Instance.new("TextLabel", t); h.Size = UDim2.new(1, -12, 0, 12); h.Position = UDim2.fromOffset(8, 5); h.BackgroundTransparency = 1; h.Font = Enum.Font.Code; h.Text = lbl; h.TextColor3 = C.Muted; h.TextSize = 9; h.TextXAlignment = Enum.TextXAlignment.Left
            local v = Instance.new("TextLabel", t); v.Size = UDim2.new(1, -12, 0, 18); v.Position = UDim2.fromOffset(8, 18); v.BackgroundTransparency = 1; v.Font = Enum.Font.GothamBold; v.Text = "0"; v.TextColor3 = acc; v.TextSize = 14; v.TextXAlignment = Enum.TextXAlignment.Left
            local s = Instance.new("TextLabel", t); s.Size = UDim2.new(1, -12, 0, 11); s.Position = UDim2.fromOffset(8, 37); s.BackgroundTransparency = 1; s.Font = Enum.Font.Gotham; s.Text = ""; s.TextColor3 = C.Muted; s.TextSize = 8; s.TextXAlignment = Enum.TextXAlignment.Left
            return v, s
        end
        local stBlasts = mkTile("BLASTS", C.Cyan, 1)
        local stRings = mkTile("RINGEN HIT", C.Mint, 2)
        local stBoss, stBossSub = mkTile("BOSS BALLEN", C.Amber, 3)
        local stOni, stOniSub = mkTile("ONI FRUIT", C.Amber, 4)
        local stX2 = mkTile("2X CLAIMS", C.Mint, 5)
        local stBooks = mkTile("BOEKEN GEKOCHT", C.Text, 6)
        local stRewards = mkTile("REWARDS", C.Cyan, 7)
        local stSkips = mkTile("CUTSCENES SKIP", C.Muted, 8)

        mkToggle(pageSystem, "Disable 3D Render (AFK)", "Spaar GPU & stroom 's nachts op MuMu", "Disable3D", 3, function(on) safeCall("UI.Disable3D", function() RunService:Set3dRenderingEnabled(not on) end) end)
        mkToggle(pageSystem, "Low-GFX (Game Native)", "Zet de ingebouwde LowGraphics aan én weer uit", "LowGFX", 4, function(on) applyLowGFX(on) end)
        mkToggle(pageSystem, "Anti-AFK (Stil)", "Voorkomt 20-minuten idle kick", "AntiAFK", 5)

        local copyBtn = mkBtn(pageSystem, "Copy Debug Rapport", C.BtnTeal, 6, function(b)
            local _, rC, bp, req = canRebirthNow()
            local now = getServerNow()
            local bHp = tonumber(ReplicatedStorage:GetAttribute("BossHP")) or 0
            local bMax = tonumber(ReplicatedStorage:GetAttribute("BossMaxHP")) or 0
            local lines = {
                "=== MzD Hub v3.7 Rapport ===",
                string.format("User: %s | Duur: %s | Modus: %s", LocalPlayer.Name, fmtTime(os.time() - State.startTime), State.currentMode),
                string.format("Rebirths: %d (+%d) | BP: %s/%s", rC, math.max(0, rC - State.startRebirths), fmtNum(bp), req == -1 and "MAX" or fmtNum(req)),
                string.format("Events -> Boss:%s(%d) | Oni:%s(%d) | Candy:%s | Disco:%s | Bald:%s | Mod:%s",
                    tostring(isBossActive()), State.bossEventsJoined, tostring(isLuckyOniActive()), State.oniEventsJoined,
                    fmtMmSs(getAttrRemaining("CandyStormEnds", now)), fmtMmSs(getAttrRemaining("DiscoEnds", now)), fmtMmSs(getAttrRemaining("BaldEnds", now)),
                    tostring(modTracker.name or "Geen") .. (modTracker.mult > 0 and (" " .. modTracker.mult .. "x") or "")),
                string.format("Oni -> Rolls: %d/25 | Progress: %d/10 | FruitHit: %d",
                    tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0, tonumber(LocalPlayer:GetAttribute("LuckyOniProgress")) or 0, State.oniFruitsHit),
                string.format("Wheel: %s | Spins:%d | Free:%d/%d | Timer:%s | Golden:%s | Sessie:%d",
                    State.wheelStatus, State.wheelSpins, State.wheelFreeHeld, State.wheelMaxFree, fmtMmSs(State.wheelTimeLeft), tostring(State.wheelGoldenActive), State.wheelTotalSpins),
                string.format("Boek: %s | Gekocht:%d | X2:%d | Rewards:%d | Upgrades:%d | Base:%d/%d",
                    State.bestBook, State.booksBought, State.x2Claims, State.rewardsClaimed, State.upgrades, State.maxedCount, State.placedCount),
                string.format("Blasts:%d | Ringen:%d | Skips:%d | BossRuns:%d | BossBallen:%d (G:%d L:%d D:%d) HP:%s/%s",
                    State.totalBlasts, State.ringsHit, State.chaseSkips, State.bossRuns, State.bossBallsHit, State.bossGroundHits, State.bossAirHits, State.bossWallDodges, fmtNum(bHp), fmtNum(bMax)),
                "--- Diagnostics ---", formatDiagnostics(20),
                "--- Slots ---", State.slotLinesText,
            }
            if clip then
                safeCall("UI.CopyReport", clip, table.concat(lines, "\n"))
                b.Text = "Rapport gekopieerd!"
                task.delay(1.2, function()
                    if b and b.Parent then
                        b.Text = Diagnostics.errorCount > 0 and ("Copy Debug Rapport (" .. Diagnostics.errorCount .. " err)") or "Copy Debug Rapport"
                    end
                end)
            end
        end)

        tabs["Train & Base"].BackgroundTransparency = 0
        tabs["Train & Base"].BackgroundColor3 = C.BtnTeal
        tabs["Train & Base"].TextColor3 = C.Cyan
        pages["Train & Base"].Visible = true

        UI = {
            sg = sg, main = main, modeDot = modeDot, modeLbl = modeLbl, modeStroke = modeStroke, miniDot = miniDot, miniStroke = miniStroke,
            kpiRbVal = kpiRbVal, kpiRbSub = kpiRbSub, kpiBpVal = kpiBpVal, kpiBpBar = kpiBpBar, kpiBaseVal = kpiBaseVal, kpiBaseBar = kpiBaseBar,
            kpiBookVal = kpiBookVal, kpiBookSub = kpiBookSub, eventHdr = eventHdr, eventInfoLbl = eventInfoLbl, eventCardStroke = eventCardStroke,
            wheelHdr = wheelHdr, wheelInfoLbl = wheelInfoLbl, wheelCardStroke = wheelCardStroke, slotsLbl = slotsLbl, bossInfoLbl = bossInfoLbl,
            pageTrain = pageTrain, pageEvents = pageEvents, pageBlast = pageBlast, pageSystem = pageSystem,
            statTimeVal = statTimeVal, statZoneVal = statZoneVal, statInvVal = statInvVal,
            stBlasts = stBlasts, stRings = stRings, stBoss = stBoss, stBossSub = stBossSub, stOni = stOni, stOniSub = stOniSub,
            stX2 = stX2, stBooks = stBooks, stRewards = stRewards, stSkips = stSkips, copyBtn = copyBtn, C = C,
        }
    end

    -- ==========================================
    -- 12. LIVE UI REFRESH LOOP (DIRTY-CHECKED)
    -- ==========================================
    task.spawn(function()
        local C = UI.C
        local lastSlots = ""
        local lastBpRatio, lastBaseRatio, lastAllMax, lastErrCount = -1, -1, nil, -1
        local function setTxt(lbl, txt) if lbl.Text ~= txt then lbl.Text = txt end end
        local function setColor(obj, prop, col) if obj[prop] ~= col then obj[prop] = col end end
        local function modeCol(m)
            if m == "BOSS EVENT" or m == "BOSS RUN" or m == "BOSS BLAST" or m == "LUCKY ONI" then return C.Amber
            elseif m == "CANDY STORM" or string.find(m, "X", 1, true) or m == "FAST-TP" or m == "VERKOPEN" then return C.Mint
            elseif m == "TRAINING" or m == "REBIRTH" then return C.Cyan else return C.Muted end
        end

        while State.alive and UI.sg and UI.sg.Parent do
            local mc = modeCol(State.currentMode)
            if UI.miniDot.BackgroundColor3 ~= mc then
                UI.miniDot.BackgroundColor3 = mc
                UI.miniStroke.Color = mc
            end

            if UI.main.Visible then
                setColor(UI.modeDot, "BackgroundColor3", mc)
                setTxt(UI.modeLbl, State.currentMode)
                setColor(UI.modeStroke, "Color", (State.currentMode == "IDLE") and C.Border or mc)

                local _, rCur, bp, req = canRebirthNow()
                setTxt(UI.kpiRbVal, tostring(rCur))
                setTxt(UI.kpiRbSub, string.format("+%d deze sessie", math.max(0, rCur - State.startRebirths)))
                setTxt(UI.kpiBpVal, string.format("%s / %s", fmtNum(bp), req == -1 and "MAX" or (req > 0 and fmtNum(req) or "?")))
                local bpRatio = (req == -1) and 1 or ((req > 0) and math.clamp(bp / req, 0, 1) or 0)
                if bpRatio ~= lastBpRatio then
                    lastBpRatio = bpRatio
                    UI.kpiBpBar.Size = UDim2.new(bpRatio, 0, 1, 0)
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
                if baseRatio ~= lastBaseRatio then
                    lastBaseRatio = baseRatio
                    UI.kpiBaseBar.Size = UDim2.new(baseRatio, 0, 1, 0)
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
                    local bAct, oAct, gAct = isBossActive(), isLuckyOniActive(), State.wheelGoldenActive
                    local dRem = getAttrRemaining("DiscoEnds", now)
                    local bdRem = getAttrRemaining("BaldEnds", now)
                    local cRem = getAttrRemaining("CandyStormEnds", now)
                    local modRem = (modTracker.endsAt > now) and (modTracker.endsAt - now) or 0
                    local oRolls = tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0
                    local oProg = tonumber(LocalPlayer:GetAttribute("LuckyOniProgress")) or 0
                    local boostTxt = (bdRem > 0 and ("BALD 3x (" .. fmtMmSs(bdRem) .. ")")) or (dRem > 0 and ("DISCO 3x (" .. fmtMmSs(dRem) .. ")")) or "Geen"
                    local modTxt = (modTracker.name and modRem > 0) and (modTracker.name .. " " .. modTracker.mult .. "x (" .. fmtMmSs(modRem) .. ")") or "Geen"

                    setColor(UI.eventCardStroke, "Color", evNow and C.Amber or (gAct and C.Mint or C.Border))
                    setColor(UI.eventHdr, "TextColor3", evNow and C.Amber or C.Cyan)
                    setTxt(UI.eventHdr, evNow and ("ACTIEF: " .. evNow .. " (BOOK GEPAUZEERD)") or "EVENT PRIORITEIT  ·  Stand-by (Book Train actief)")
                    setTxt(UI.eventInfoLbl, string.format(
                        "1. Boss: %s  ·  2. Oni: %s (R:%d/25 P:%d/10)\n3. Mod: %s  ·  Candy: %s\nBoosts: %s  ·  Zone: %s",
                        bAct and "ACTIEF" or "Nee", oAct and "ACTIEF" or "Nee", oRolls, oProg,
                        modTxt, cRem > 0 and fmtMmSs(cRem) or "Nee", boostTxt, State.trainZoneStatus
                    ))
                    setTxt(UI.wheelHdr, string.format("WHEEL STATUS  ·  %s  (Gedraaid: %d)", State.wheelStatus, State.wheelTotalSpins))
                    setColor(UI.wheelHdr, "TextColor3", gAct and C.Amber or C.Cyan)
                    setColor(UI.wheelCardStroke, "Color", gAct and C.Amber or C.Border)
                    setTxt(UI.wheelInfoLbl, string.format("Spins: %d  ·  Free: %d/%d  ·  Volgende: %s  ·  Golden: %s",
                        State.wheelSpins, State.wheelFreeHeld, State.wheelMaxFree, fmtMmSs(State.wheelTimeLeft), gAct and "ACTIEF" or "Nee"))
                elseif UI.pageBlast.Visible then
                    local bAct = isBossActive()
                    local bHp = tonumber(ReplicatedStorage:GetAttribute("BossHP")) or 0
                    local bMax = tonumber(ReplicatedStorage:GetAttribute("BossMaxHP")) or 0
                    setTxt(UI.bossInfoLbl, string.format(
                        "Boss: %s  ·  Grond: %d  ·  Lucht/Oni: %d  ·  Dodges: %d\nHP: %s  ·  Oni Rolls: %d/25",
                        bAct and "ACTIEF" or "Nee", countGroundBallsLeft(), countAirTargetsLeft(), State.bossWallDodges,
                        (bMax > 0) and (fmtNum(bHp) .. "/" .. fmtNum(bMax)) or "—", tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0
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
                    setTxt(UI.stBlasts, tostring(State.totalBlasts)); setTxt(UI.stRings, tostring(State.ringsHit))
                    setTxt(UI.stBoss, tostring(State.bossBallsHit)); setTxt(UI.stBossSub, string.format("G:%d · D:%d", State.bossGroundHits, State.bossWallDodges))
                    setTxt(UI.stOni, tostring(State.oniFruitsHit)); setTxt(UI.stOniSub, string.format("Rolls: %d/25", tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0))
                    setTxt(UI.stX2, tostring(State.x2Claims)); setTxt(UI.stBooks, tostring(State.booksBought))
                    setTxt(UI.stRewards, tostring(State.rewardsClaimed)); setTxt(UI.stSkips, tostring(State.chaseSkips))
                    if Diagnostics.errorCount ~= lastErrCount and UI.copyBtn.Text ~= "Rapport gekopieerd!" then
                        lastErrCount = Diagnostics.errorCount
                        setTxt(UI.copyBtn, lastErrCount > 0 and ("Copy Debug Rapport (" .. lastErrCount .. " err)") or "Copy Debug Rapport")
                    end
                end
            end
            task.wait(TUNING.UiRefreshInterval)
        end
    end)
end
