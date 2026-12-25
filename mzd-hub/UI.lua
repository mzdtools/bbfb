-- =====================================================================
--  MzD Hub v3.8 | UI.lua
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
        local function mkLabel(parent, txt, size, pos, font, textSize, col, xAlign, yAlign)
            local l = Instance.new("TextLabel", parent)
            l.Size = size; l.Position = pos or UDim2.new(); l.BackgroundTransparency = 1
            l.Font = font or Enum.Font.Gotham; l.Text = txt or ""; l.TextSize = textSize or 11; l.TextColor3 = col or C.Text
            l.TextXAlignment = xAlign or Enum.TextXAlignment.Left
            if yAlign then l.TextYAlignment = yAlign end
            return l
        end
        local function mkCard(parent, height, ord, strokeCol)
            local f = Instance.new("Frame", parent)
            f.Size = UDim2.new(1, -2, 0, height); f.BackgroundColor3 = C.Panel; f.BorderSizePixel = 0; f.LayoutOrder = ord
            addCorner(f, 9)
            local st = addStroke(f, strokeCol or C.Border, 1)
            return f, st
        end
        local function clampVP(obj, x, y)
            local cam = Workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
            return math.clamp(x, 0, math.max(0, vp.X - obj.AbsoluteSize.X)), math.clamp(y, 0, math.max(0, vp.Y - obj.AbsoluteSize.Y))
        end
        local function makeDraggable(handle, target, onClick)
            local dragging, moved, ds, sp, activeInp = false, false, nil, nil, nil
            bind(handle.InputBegan, function(inp)
                if not dragging and (inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch) then
                    dragging = true; moved = false; ds = inp.Position; sp = target.Position; activeInp = inp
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
                        local cx, cy = clampVP(target, sp.X.Offset + d.X, sp.Y.Offset + d.Y)
                        target.Position = UDim2.fromOffset(cx, cy)
                    end
                end
            end)
            bind(UserInputService.InputEnded, function(inp)
                if not dragging then return end
                local isMouseEnd = (inp.UserInputType == Enum.UserInputType.MouseButton1 and activeInp and activeInp.UserInputType == Enum.UserInputType.MouseButton1)
                local isSameTouch = (inp.UserInputType == Enum.UserInputType.Touch and inp == activeInp)
                if isMouseEnd or isSameTouch then
                    dragging = false; activeInp = nil
                    if not moved and target.Visible and onClick then onClick() end
                end
            end)
        end

        local vp = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
        local main = Instance.new("Frame")
        main.Name = "MainWindow"; main.Size = UDim2.fromOffset(520, 448); main.Active = true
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
        mkLabel(logoB, "MzD", UDim2.fromScale(1, 1), nil, Enum.Font.GothamBlack, 12, Color3.fromRGB(6, 16, 22), Enum.TextXAlignment.Center)

        mkLabel(topbar, "MzD Hub", UDim2.fromOffset(72, 46), UDim2.fromOffset(62, 0), Enum.Font.GothamBold, 14, C.Text)

        local vpPill = Instance.new("Frame", topbar); vpPill.Size = UDim2.fromOffset(38, 18); vpPill.Position = UDim2.fromOffset(136, 14)
        vpPill.BackgroundColor3 = C.Card; vpPill.BorderSizePixel = 0; addCorner(vpPill, 5); addStroke(vpPill, C.Border, 1)
        mkLabel(vpPill, "v3.8", UDim2.fromScale(1, 1), nil, Enum.Font.Code, 10, C.Cyan, Enum.TextXAlignment.Center)

        local modePill = Instance.new("Frame", topbar); modePill.Size = UDim2.fromOffset(130, 22); modePill.Position = UDim2.new(1, -206, 0.5, -11)
        modePill.BackgroundColor3 = C.Card; modePill.BorderSizePixel = 0; addCorner(modePill, 11)
        local modeStroke = addStroke(modePill, C.Border, 1)
        local modeDot = Instance.new("Frame", modePill); modeDot.Size = UDim2.fromOffset(7, 7); modeDot.Position = UDim2.new(0, 9, 0.5, -3.5)
        modeDot.BackgroundColor3 = C.Muted; modeDot.BorderSizePixel = 0; addCorner(modeDot, 4)
        local modeLbl = mkLabel(modePill, "IDLE", UDim2.new(1, -24, 1, 0), UDim2.fromOffset(21, 0), Enum.Font.GothamBold, 10, C.Text)
        modeLbl.TextTruncate = Enum.TextTruncate.AtEnd

        local minBtn = Instance.new("TextButton", topbar); minBtn.Size = UDim2.fromOffset(28, 28); minBtn.Position = UDim2.new(1, -68, 0.5, -14)
        minBtn.BackgroundColor3 = C.Card; minBtn.Font = Enum.Font.GothamBold; minBtn.Text = "–"; minBtn.TextColor3 = C.Text; minBtn.TextSize = 16; minBtn.BorderSizePixel = 0
        addCorner(minBtn, 8); addStroke(minBtn, C.Border, 1)
        local closeBtn = Instance.new("TextButton", topbar); closeBtn.Size = UDim2.fromOffset(28, 28); closeBtn.Position = UDim2.new(1, -34, 0.5, -14)
        closeBtn.BackgroundColor3 = C.Danger; closeBtn.Font = Enum.Font.GothamBold; closeBtn.Text = "×"; closeBtn.TextColor3 = Color3.new(1, 1, 1); closeBtn.TextSize = 17; closeBtn.BorderSizePixel = 0
        addCorner(closeBtn, 8)
        bind(closeBtn.MouseButton1Click, function() cleanupAll(true) end)

        local miniTile = Instance.new("Frame"); miniTile.Name = "MzD_MiniSquare"; miniTile.Size = UDim2.fromOffset(58, 58); miniTile.Active = true
        miniTile.Position = UDim2.fromOffset(24, 180); miniTile.BackgroundColor3 = C.Panel; miniTile.BorderSizePixel = 0; miniTile.Visible = false; miniTile.Parent = sg
        addCorner(miniTile, 14)
        local miniStroke = addStroke(miniTile, C.Cyan, 1.8, 0.1)
        local mIn = Instance.new("Frame", miniTile); mIn.Size = UDim2.new(1, -6, 1, -6); mIn.Position = UDim2.fromOffset(3, 3); mIn.BackgroundColor3 = C.Card; mIn.BorderSizePixel = 0; addCorner(mIn, 11)
        mkLabel(mIn, "MzD", UDim2.new(1, 0, 0, 26), UDim2.fromOffset(0, 10), Enum.Font.GothamBlack, 15, C.Cyan, Enum.TextXAlignment.Center)
        mkLabel(mIn, "OPEN", UDim2.new(1, 0, 0, 14), UDim2.fromOffset(0, 32), Enum.Font.Code, 9, C.Muted, Enum.TextXAlignment.Center)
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
            mkLabel(b, lbl, UDim2.new(1, -14, 0, 14), UDim2.fromOffset(9, 7), Enum.Font.Code, 9, C.Muted)
            local v = mkLabel(b, "—", UDim2.new(1, -14, 0, 22), UDim2.fromOffset(9, 21), Enum.Font.GothamBold, 14, acc); v.TextTruncate = Enum.TextTruncate.AtEnd
            local s = mkLabel(b, "", UDim2.new(1, -14, 0, 12), UDim2.fromOffset(9, 43), Enum.Font.Gotham, 9, C.Muted); s.TextTruncate = Enum.TextTruncate.AtEnd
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
            mkLabel(c, title, UDim2.new(1, -76, 0, 18), UDim2.fromOffset(14, 6), Enum.Font.GothamBold, 12, C.Text)
            local sb = mkLabel(c, sub, UDim2.new(1, -76, 0, 15), UDim2.fromOffset(14, 24), Enum.Font.Gotham, 10, C.Muted); sb.TextTruncate = Enum.TextTruncate.AtEnd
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
            bind(b.MouseButton1Click, function() safeCall("UI.Btn." .. txt, cb, b) end)
            return b
        end

        -- TAB 1: TRAIN & BASE
        local pageTrain = createTab("Train & Base", 0.00, 0.25)
        mkToggle(pageTrain, "Book Training (Equip + Buy + 2x)", "Pakt beste boek, koopt betere & claimt 2x bonus", "AutoBookTrain", 1, function(on)
            if on and not isBlastFarmingActive() and not State.blastInFlight and not State.bossRunActive then
                equipBestBookNow()
            end
        end)
        mkToggle(pageTrain, "Auto Rebirth", "Rebirth zodra BrainPower het doel bereikt", "AutoRebirth", 2)
        mkToggle(pageTrain, "Auto Max Base Brainrots", "Upgradet naar max en gaat zelf uit als alles MAX is", "AutoUpgradeBrainrots", 3)
        mkToggle(pageTrain, "Auto Claim Playtime & Daily", "Claimt spins, Divine, Secret Totem & Eternal automatisch", "AutoClaimRewards", 4)

        local collectingBtn, collectBtnSeq = false, 0
        mkBtn(pageTrain, "Collect All Cash Nu", C.BtnTeal, 5, function(b)
            if collectingBtn then return end
            collectingBtn = true
            collectBtnSeq += 1
            local mySeq = collectBtnSeq
            b.Text = "Innen..."
            local n = collectAllBaseCashNow()
            collectingBtn = false
            if b and b.Parent then
                b.Text = "Geïnd (" .. tostring(n) .. " slots)!"
            end
            task.delay(1.2, function()
                if b and b.Parent and mySeq == collectBtnSeq then
                    b.Text = "Collect All Cash Nu"
                end
            end)
        end)

        local slotsCard = mkCard(pageTrain, 20, 6)
        slotsCard.AutomaticSize = Enum.AutomaticSize.Y
        local scP = Instance.new("UIPadding", slotsCard); scP.PaddingTop = UDim.new(0, 8); scP.PaddingBottom = UDim.new(0, 8); scP.PaddingLeft = UDim.new(0, 10); scP.PaddingRight = UDim.new(0, 10)
        Instance.new("UIListLayout", slotsCard).Padding = UDim.new(0, 4)
        mkLabel(slotsCard, "BASE BRAINROTS", UDim2.new(1, 0, 0, 14), nil, Enum.Font.Code, 10, C.Cyan)
        local slotsLbl = mkLabel(slotsCard, "Base laden...", UDim2.new(1, 0, 0, 0), nil, Enum.Font.Code, 10, C.Text, Enum.TextXAlignment.Left, Enum.TextYAlignment.Top)
        slotsLbl.AutomaticSize = Enum.AutomaticSize.Y
        slotsLbl.TextWrapped = true

        -- TAB 2: EVENTS
        local pageEvents = createTab("Events", 0.25, 0.25)
        local evCard, eventCardStroke = mkCard(pageEvents, 86, 1)
        local eventHdr = mkLabel(evCard, "EVENT PRIORITEIT  ·  Laden...", UDim2.new(1, -20, 0, 14), UDim2.fromOffset(10, 7), Enum.Font.Code, 10, C.Cyan)
        eventHdr.TextTruncate = Enum.TextTruncate.AtEnd
        local eventInfoLbl = mkLabel(evCard, "Laden...", UDim2.new(1, -20, 0, 56), UDim2.fromOffset(10, 23), Enum.Font.GothamMedium, 10.5, C.Text, Enum.TextXAlignment.Left, Enum.TextYAlignment.Top)
        eventInfoLbl.TextTruncate = Enum.TextTruncate.AtEnd

        mkToggle(pageEvents, "1. Auto Farm Boss Event", "Pauzeert Book Train -> Boss blast & ballen -> Hervat", "AutoBossEvent", 2, function(on) if on then local r = getActiveEventReason(); if r then engageEventMode(r) end end end)
        mkToggle(pageEvents, "2. Auto Farm Lucky Oni Event", "Stopt Book Train -> Vangt fruit in vlucht (10 = 1 Roll)", "AutoOniEvent", 3, function(on) if on then local r = getActiveEventReason(); if r then engageEventMode(r) end end end)
        mkToggle(pageEvents, "Auto Roll Lucky Oni", "Roept Roll:InvokeServer() + Done (Jackpot) direct aan", "AutoOniRoll", 4)
        mkToggle(pageEvents, "3. Auto Blast Modifier Events (" .. tostring(tonumber(cfg.ModifierMinMult) or 7) .. "x+)", "Lava 8x · Electric 7.5x · Hacker 7x · Taco 7x", "AutoModifierEvents", 5)
        mkToggle(pageEvents, "4. Auto Candy Storm Event", "Vangt snoep tijdens vlucht zodra CandyStorm actief is", "AutoCandyStorm", 6)
        mkToggle(pageEvents, "Terug naar base/trainingsplek na Event", "Zet je na afloop terug op je vorige plek (fallback: base)", "ReturnAfterEvent", 7)
        mkToggle(pageEvents, "Auto Wheel Spin (Fast)", "Remote (3x bij Golden Wheel, geen TP)", "AutoWheel", 8)
        mkToggle(pageEvents, "Save voor Golden Wheel", "Spaart tot WheelGolden; draait 1 bij 10/10 cap", "WheelSaveForGolden", 9)
        mkToggle(pageEvents, "Auto TP Bonus TrainingZone (X2–X5)", "Pakt PowerEvent zones (pauzeert bij top-events)", "AutoTrainZoneTP", 10)
        mkToggle(pageEvents, "Terug na Bonus TrainingZone", "Zet je terug op je vorige plek zodra zone wegvalt", "ReturnAfterTrainZone", 11)

        local wheelCard, wheelCardStroke = mkCard(pageEvents, 48, 12)
        local wheelHdr = mkLabel(wheelCard, "WHEEL STATUS", UDim2.new(1, -20, 0, 14), UDim2.fromOffset(10, 6), Enum.Font.Code, 10, C.Cyan)
        wheelHdr.TextTruncate = Enum.TextTruncate.AtEnd
        local wheelInfoLbl = mkLabel(wheelCard, "—", UDim2.new(1, -20, 0, 18), UDim2.fromOffset(10, 22), Enum.Font.GothamMedium, 11, C.Text)
        wheelInfoLbl.TextTruncate = Enum.TextTruncate.AtEnd

        -- TAB 3: BLAST & BOSS
        local pageBlast = createTab("Blast & Boss", 0.50, 0.25)
        mkToggle(pageBlast, "Auto Blast Farm (Altijd)", "Permanent Blast farmen (ook zonder actief event)", "AutoBlast", 1)
        mkToggle(pageBlast, "Auto Sell (Als Vol)", "Verkoopt niet-favorieten bij volle inventory", "AutoSellWhenFull", 2)
        mkToggle(pageBlast, "Boss Ball Run & Luchtballen", "Rent langs alle grondballen (10-stud radius!)", "BossBallMagnet", 3)
        mkToggle(pageBlast, "Speed & Magnet Step Assist", "Veilige 14-stud stappen + hover & forward boost", "BossStepAssist", 4)
        mkToggle(pageBlast, "Ontwijk Boss Blokken & Jump", "Raycast ontwijkt LavaProp-muren + springt over golven", "BossAvoidWalls", 5)
        mkToggle(pageBlast, "Dichtstbijzijnde Lucht-target Eerst", "Aan = dichtstbijzijnde · Uit = strikt (Oni > Boss > Ring)", "AirTargetClosestFirst", 6)
        mkToggle(pageBlast, "Skip Drop & Chase Cutscenes", "Slaat dozen/totem popups & boss-intro direct over", "SkipAllCutscenes", 7)

        local bCard = mkCard(pageBlast, 56, 8)
        mkLabel(bCard, "LIVE BOSS & ONI VLIEG STATUS", UDim2.new(1, -20, 0, 14), UDim2.fromOffset(10, 7), Enum.Font.Code, 10, C.Cyan)
        local bossInfoLbl = mkLabel(bCard, "—", UDim2.new(1, -20, 0, 26), UDim2.fromOffset(10, 24), Enum.Font.GothamMedium, 11, C.Text)
        bossInfoLbl.TextTruncate = Enum.TextTruncate.AtEnd

        -- TAB 4: STATS & DEBUG
        local pageSystem = createTab("Stats & Debug", 0.75, 0.25)
        local infoStrip = mkCard(pageSystem, 48, 1)
        local function mkCell(xs, ws, ti)
            local f = Instance.new("Frame", infoStrip); f.Size = UDim2.new(ws, -8, 1, -12); f.Position = UDim2.new(xs, 6, 0, 6); f.BackgroundTransparency = 1
            mkLabel(f, ti, UDim2.new(1, 0, 0, 12), nil, Enum.Font.Code, 9, C.Muted)
            local v = mkLabel(f, "—", UDim2.new(1, 0, 0, 20), UDim2.fromOffset(0, 13), Enum.Font.GothamBold, 12, C.Text); v.TextTruncate = Enum.TextTruncate.AtEnd
            return v
        end
        local statTimeVal = mkCell(0.00, 0.25, "SESSIEDUUR")
        local statZoneVal = mkCell(0.25, 0.45, "TRAININGZONE")
        local statInvVal  = mkCell(0.70, 0.30, "INVENTORY")

        local gridHolder = Instance.new("Frame", pageSystem); gridHolder.Size = UDim2.new(1, -2, 0, 112); gridHolder.BackgroundTransparency = 1; gridHolder.LayoutOrder = 2
        local grid = Instance.new("UIGridLayout", gridHolder); grid.CellSize = UDim2.new(0.25, -6, 0, 52); grid.CellPadding = UDim2.fromOffset(8, 8); grid.SortOrder = Enum.SortOrder.LayoutOrder
        local function mkTile(lbl, acc, ord)
            local t = Instance.new("Frame", gridHolder); t.BackgroundColor3 = C.Card; t.BorderSizePixel = 0; t.LayoutOrder = ord; addCorner(t, 8); addStroke(t, C.Border, 1)
            mkLabel(t, lbl, UDim2.new(1, -12, 0, 12), UDim2.fromOffset(8, 5), Enum.Font.Code, 9, C.Muted)
            local v = mkLabel(t, "0", UDim2.new(1, -12, 0, 18), UDim2.fromOffset(8, 18), Enum.Font.GothamBold, 14, acc)
            local s = mkLabel(t, "", UDim2.new(1, -12, 0, 11), UDim2.fromOffset(8, 37), Enum.Font.Gotham, 8, C.Muted)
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

        local copyBtnSeq = 0
        local function formatActiveMod(now, includeTimer)
            local modActive = modTracker.name ~= nil and (modTracker.endsAt == 0 or modTracker.endsAt > now)
            if not modActive then return "Geen" end
            local base = modTracker.name .. (modTracker.mult > 0 and (" " .. modTracker.mult .. "x") or "")
            if not includeTimer then return base end
            return base .. " (" .. (modTracker.endsAt == 0 and "ACTIEF" or fmtMmSs(modTracker.endsAt - now)) .. ")"
        end

        local copyBtn = mkBtn(pageSystem, "Copy Debug Rapport", C.BtnTeal, 6, function(b)
            local _, rC, bp, req = canRebirthNow()
            local now = getServerNow()
            local bHp = tonumber(ReplicatedStorage:GetAttribute("BossHP")) or 0
            local bMax = tonumber(ReplicatedStorage:GetAttribute("BossMaxHP")) or 0
            local lines = {
                "=== MzD Hub v3.8 Rapport ===",
                string.format("User: %s | Duur: %s | Modus: %s | HomeCF: %s", LocalPlayer.Name, fmtTime(os.time() - State.startTime), State.currentMode, State.homeCF and "OK" or "nil"),
                string.format("Rebirths: %d (+%d) | BP: %s/%s", rC, math.max(0, rC - State.startRebirths), fmtNum(bp), req == -1 and "MAX" or (req > 0 and fmtNum(req) or "?")),
                string.format("Events -> Boss:%s(%d) | Oni:%s(%d) | Candy:%s | Disco:%s | Bald:%s | Mod:%s(%d)",
                    tostring(isBossActive()), State.bossEventsJoined, tostring(isLuckyOniActive()), State.oniEventsJoined,
                    fmtMmSs(getAttrRemaining("CandyStormEnds", now)), fmtMmSs(getAttrRemaining("DiscoEnds", now)), fmtMmSs(getAttrRemaining("BaldEnds", now)),
                    formatActiveMod(now, true), State.modEventsJoined),
                string.format("Oni -> Rolls: %d/25 | Progress: %d/10 | FruitHit: %d | Rolled: %d",
                    tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0, tonumber(LocalPlayer:GetAttribute("LuckyOniProgress")) or 0, State.oniFruitsHit, State.oniRollsDone or 0),
                string.format("Wheel: %s | Spins:%d | Free:%d/%d | Timer:%s | Golden:%s | Sessie:%d",
                    State.wheelStatus, State.wheelSpins, State.wheelFreeHeld, State.wheelMaxFree, fmtMmSs(State.wheelTimeLeft), tostring(State.wheelGoldenActive), State.wheelTotalSpins),
                string.format("Boek: %s | Gekocht:%d | X2:%d | Rewards:%d | Upgrades:%d | Base:%d/%d",
                    State.bestBook, State.booksBought, State.x2Claims, State.rewardsClaimed, State.upgrades, State.maxedCount, State.placedCount),
                string.format("Blasts:%d | Ringen:%d | Skips:%d | BossRuns:%d | BossBallen:%d (G:%d L:%d D:%d) HP:%s/%s",
                    State.totalBlasts, State.ringsHit, State.chaseSkips, State.bossRuns, State.bossBallsHit, State.bossGroundHits, State.bossAirHits, State.bossWallDodges, fmtNum(bHp), fmtNum(bMax)),
                "--- Diagnostics ---", formatDiagnostics(20),
                "--- Slots ---", State.slotLinesText,
            }
            copyBtnSeq += 1
            local mySeq = copyBtnSeq
            if clip then
                safeCall("UI.CopyReport", clip, table.concat(lines, "\n"))
                b.Text = "Rapport gekopieerd!"
            else
                b.Text = "Geen clipboard beschikbaar"
            end
            task.delay(1.2, function()
                if b and b.Parent and mySeq == copyBtnSeq then
                    b.Text = Diagnostics.errorCount > 0 and ("Copy Debug Rapport (" .. Diagnostics.errorCount .. " err)") or "Copy Debug Rapport"
                end
            end)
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
            stX2 = stX2, stBooks = stBooks, stRewards = stRewards, stSkips = stSkips, copyBtn = copyBtn,
            formatActiveMod = formatActiveMod, C = C,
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
                    local oRolls = tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0
                    local oProg = tonumber(LocalPlayer:GetAttribute("LuckyOniProgress")) or 0
                    local boostTxt = (bdRem > 0 and ("BALD 3x (" .. fmtMmSs(bdRem) .. ")")) or (dRem > 0 and ("DISCO 3x (" .. fmtMmSs(dRem) .. ")")) or "Geen"
                    local modTxt = UI.formatActiveMod(now, true)
                    local standbyStatus = cfg.AutoBlast and "Auto Blast actief" or (cfg.AutoBookTrain and "Book Train actief" or "Training uit")

                    setColor(UI.eventCardStroke, "Color", evNow and C.Amber or (gAct and C.Mint or C.Border))
                    setColor(UI.eventHdr, "TextColor3", evNow and C.Amber or C.Cyan)
                    setTxt(UI.eventHdr, evNow and ("ACTIEF: " .. evNow .. (cfg.AutoBookTrain and " (BOOK GEPAUZEERD)" or "")) or ("EVENT PRIORITEIT  ·  Stand-by (" .. standbyStatus .. ")"))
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
                    if Diagnostics.errorCount ~= lastErrCount and UI.copyBtn.Text ~= "Rapport gekopieerd!" and UI.copyBtn.Text ~= "Geen clipboard beschikbaar" then
                        lastErrCount = Diagnostics.errorCount
                        setTxt(UI.copyBtn, lastErrCount > 0 and ("Copy Debug Rapport (" .. lastErrCount .. " err)") or "Copy Debug Rapport")
                    end
                end
            end
            task.wait(TUNING.UiRefreshInterval)
        end
    end)
end