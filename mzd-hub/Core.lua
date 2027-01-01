-- =====================================================================
--  MzD Hub v4.2 | Core.lua
--  Services, config, tuning, state, diagnostics, shared ray params,
--  BlastZone helpers, cleanup registry, remotes, modules & LowGFX.
-- =====================================================================
return function(ctx)
    if not game:IsLoaded() then
        game.Loaded:Wait()
    end

    local Players = game:GetService("Players")
    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local TweenService = game:GetService("TweenService")
    local UserInputService = game:GetService("UserInputService")
    local VirtualUser = game:GetService("VirtualUser")
    local VirtualInputManager = game:GetService("VirtualInputManager")
    local RunService = game:GetService("RunService")
    local GuiService = game:GetService("GuiService")
    local CoreGui = game:GetService("CoreGui")
    local Workspace = game:GetService("Workspace")
    local Lighting = game:GetService("Lighting")

    local LocalPlayer = Players.LocalPlayer
    while not LocalPlayer do
        task.wait()
        LocalPlayer = Players.LocalPlayer
    end
    local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

    if getgenv then
        for _, cleanupKey in ipairs({
            "MzDHub_Cleanup",
            "MzD_RingTest_Cleanup",
            "MzD_BossBall_Cleanup",
            "MzD_Upgrade_Cleanup",
            "MzD_TrainZone_Cleanup",
            "MzD_BallSpy_Cleanup",
            "MzD_Wheel_Cleanup",
            "MzD_OniSpy_Cleanup",
            "MzD_BossSpeedFix_Cleanup",
            "MzD_GachaSpy_Cleanup",
        }) do
            if type(getgenv()[cleanupKey]) == "function" then
                pcall(getgenv()[cleanupKey], false)
            end
        end
    end

    local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
    local ClientModules = ReplicatedStorage:WaitForChild("ClientModules", 15)
    local SharedFolder = ReplicatedStorage:WaitForChild("Shared", 15)
    local SharedConfig = SharedFolder and SharedFolder:WaitForChild("Config", 15)
    local HalloweenModules = ReplicatedStorage:FindFirstChild("HalloweenModules") or ReplicatedStorage:WaitForChild("HalloweenModules", 5)
    local clip = setclipboard or toclipboard

    -- ==========================================
    -- CONFIGURATION & TUNING
    -- ==========================================
    local defaultCfg = {
        AutoBookTrain = true,
        AutoRebirth = true,
        AutoUpgradeBrainrots = true,
        AutoCollectCash = true,
        AutoClaimRewards = true,
        AutoOpenBossCases = true,
        AutoBrainPotionInZone = true,
        AutoCashPotionAll = true,
        AutoBlastPotionInEvent = true,
        AutoLuckPotionInEvent = true,

        -- Events tab
        AutoBossEvent = true,
        AutoOniEvent = true,
        AutoOniRoll = true,
        AutoCandyStorm = true,
        AutoModifierEvents = true,
        AutoMeteors = true,
        AutoVolcanoUpgrades = true,
        AutoGachaEvent = true,
        GachaReserveBlasts = 0,
        ModifierMinMult = 7,
        ReturnAfterEvent = true,
        AutoTrainZoneTP = true,
        ReturnAfterTrainZone = true,
        AutoWheel = true,
        WheelSaveForGolden = true,

        -- Blast & Boss
        AutoBlast = false,
        AutoSellWhenFull = true,
        BossBallMagnet = true,
        BossStepAssist = true,
        BossAvoidWalls = true,
        BossNoclip = true,
        AirTargetClosestFirst = false,
        SkipAllCutscenes = true,

        -- System
        Disable3D = false,
        LowGFX = false,
        AntiAFK = true,
        UseWatchdog = true,
        BlastAccuracy = 1,
    }

    local TUNING = {
        -- Boss Ball Sweep, Wall-Avoid & Pacing
        BossBallDetectRange = 54,
        BossBallMaxStep = 14,
        BossBallStepInterval = 0.05,
        BossBallTouchRadius = 8.5,
        BossBallVisitedCooldown = 1.2,
        BossBallBackTolerance = 0,
        BossBallMaxHeightDiff = 18,
        BossRunTimeout = 35,
        BossRunCooldown = 1.5,
        BossRunTick = 0.03,
        BossMoveToRefresh = 0.14,
        BossNudgeStep = 0,
        BossNudgeInterval = 0.05,
        BossTargetWS = 520,
        BossHoverOffset = 0,
        BossLaneHalfWidth = 36,
        BossCorridorCenterX = -25.76,
        BossWallRayDist = 34,
        BossStuckJumpSec = 0.25,
        BossStuckAbortSec = 4.0,

        -- Auto Collect Base Cash
        AutoCollectInterval = 15,
        AutoCollectMaxDist = 90,

        -- Auto Blast & Cutscene
        RevealSkipDelay = 0.15,
        ChargeTimeout = 1.5,
        FlightTimeout = 12,
        BlastZoneCycleWait = 0.25,
        BlastZoneReturnMargin = 12,

        -- Auto Wheel Spin
        WheelSyncInterval = 30,
        WheelCapWarnSec = 15,
        WheelSpinTimeoutBase = 5,

        -- Rewards / Oni Roll / Cases / Volcano Upgrades
        RewardCheckInterval = 60,
        DailyCheckInterval = 1800,
        OniRollCheckInterval = 3,
        VolcanoCheckInterval = 6,
        PlaytimeThresholds = { 300, 900, 1800, 2700, 3600, 5100, 6600, 8400, 9900, 12300, 15000, 19800 },

        -- Event Modifier Tables
        ModMults = {
            undead = 10,
            toxic = 9,
            volcanic = 8,
            lava = 8,
            volcano = 8,
            electric = 7.5,
            hacker = 7,
            virus = 7,
            taco = 7,
            ghost = 5,
            shadow = 5,
            rainbow = 4,
            void = 3,
            candy = 2.5,
            diamond = 2,
            gold = 1.5,
            golden = 1.5,
        },
        IgnoredModTokens = {
            "boss",
            "oni",
            "wheel",
            "prop",
            "pet",
            "brainrot",
            "book",
            "drop",
            "pickup",
            "part",
            "wall",
            "effect",
            "vfx",
            "fx",
            "ball",
            "fruit",
            "training",
            "blastzone",
        },
        StrictEventTokens = { "event", "storm", "zone", "mod" },

        -- Watchdog / Anti-AFK / UI
        WatchdogInterval = 20,
        AntiAfkInterval = 110,
        UiRefreshInterval = 0.75,
        DragThresholdPx = 6,
    }

    if getgenv then
        if type(getgenv().MzD) ~= "table" then
            getgenv().MzD = {}
        end
        getgenv().MzD_Version = 22
        for k, v in pairs(defaultCfg) do
            if getgenv().MzD[k] == nil then
                getgenv().MzD[k] = v
            end
        end
    end
    local cfg = (getgenv and getgenv().MzD) or defaultCfg

    local State = {
        alive = true,
        startTime = os.time(),
        startRebirths = tonumber(LocalPlayer:GetAttribute("Rebirths")) or 0,
        bestBook = "Geen",
        lastSyncedBook = nil,
        x2Claims = 0,
        booksBought = 0,
        upgrades = 0,
        volcanoUpgrades = 0,
        cashCollectedCount = 0,
        rewardsClaimed = 0,
        bossCasesOpened = 0,
        brainPotionsUsed = 0,
        cashPotionsUsed = 0,
        blastPotionsUsed = 0,
        luckPotionsUsed = 0,
        bonusTrainZoneActive = false,
        totalBlasts = 0,
        ringsHit = 0,
        meteorsHit = 0,
        oniFruitsHit = 0,
        oniRollsDone = 0,
        chaseSkips = 0,
        bossBallsHit = 0,
        bossGroundHits = 0,
        bossAirHits = 0,
        bossRuns = 0,
        bossWallDodges = 0,
        bossEventsJoined = 0,
        oniEventsJoined = 0,
        modEventsJoined = 0,
        flightSeq = 0,
        activeFlightSeq = 0,
        blastInFlight = false,
        bossRunActive = false,
        inEventZone = false,
        needsZoneReset = false,
        forceHardReset = false,
        pendingEventReturn = false,
        lastEventReason = nil,
        homeCF = nil,
        lastTrainCF = nil,
        trainReturnCF = nil,
        eventReturnCF = nil,
        lastReturnStatus = "—",
        isKicked = false,
        currentMode = "IDLE",
        trainZoneStatus = "Geen actieve zone",
        placedCount = 0,
        maxedCount = 0,
        maxLvl = 1,
        slotLinesText = "Base laden...",

        -- Wheel Spin state
        wheelSpins = 0,
        wheelFreeHeld = 0,
        wheelMaxFree = 10,
        wheelTimeLeft = nil,
        wheelSpinning = false,
        wheelTotalSpins = 0,
        wheelGoldenActive = false,
        wheelStatus = "Laden...",

        -- Gacha / ClawMachineEvent state
        gachaActive = false,
        gachaHoldUntil = 0,
        gachaGames = 0,
        gachaWins = 0,
        gachaStatus = "Stand-by",
    }

    local conns = {}
    local restoreGameConns = {}
    local ownerConns = {}
    local cleanupHooks = {}
    local uiSyncCallbacks = {}
    local Hooks = {}

    local Diagnostics = {
        logs = {},
        maxLogs = 50,
        errorCount = 0,
        warnCount = 0,
        lastKey = nil,
        lastRepeat = 0,
    }

    local function logDiag(level, tag, msg)
        local text = tostring(msg)
        local key = level .. "|" .. tag .. "|" .. text
        if key == Diagnostics.lastKey and #Diagnostics.logs > 0 then
            Diagnostics.lastRepeat = Diagnostics.lastRepeat + 1
            Diagnostics.logs[#Diagnostics.logs] = string.format("[%s][%s] %s (x%d)", level, tag, text, Diagnostics.lastRepeat + 1)
        else
            Diagnostics.lastKey = key
            Diagnostics.lastRepeat = 0
            table.insert(Diagnostics.logs, string.format("[%s][%s] %s", level, tag, text))
            if #Diagnostics.logs > Diagnostics.maxLogs then
                table.remove(Diagnostics.logs, 1)
            end
        end

        if level == "ERR" then
            Diagnostics.errorCount = Diagnostics.errorCount + 1
            if Diagnostics.lastRepeat == 0 then
                warn("[MzD] [" .. level .. "][" .. tag .. "] " .. text)
            end
        elseif level == "WARN" then
            Diagnostics.warnCount = Diagnostics.warnCount + 1
        end
    end

    local function safeCall(tag, fn, ...)
        local ok, r1, r2 = pcall(fn, ...)
        if not ok then
            logDiag("ERR", tag, r1)
            return false, r1
        end
        return true, r1, r2
    end

    local function formatDiagnostics(maxLines)
        local n = #Diagnostics.logs
        local limit = maxLines or 15
        local startIdx = math.max(1, n - limit + 1)
        local out = {
            string.format("Errors: %d | Warnings: %d | Entries: %d", Diagnostics.errorCount, Diagnostics.warnCount, n),
        }
        for i = startIdx, n do
            table.insert(out, Diagnostics.logs[i])
        end
        return table.concat(out, "\n")
    end

    local sharedRayParams = RaycastParams.new()
    sharedRayParams.FilterType = Enum.RaycastFilterType.Exclude
    local rayFilterBuf = {}

    local sharedOverlapParams = OverlapParams.new()
    sharedOverlapParams.FilterType = Enum.RaycastFilterType.Exclude
    local overlapFilterBuf = {}

    local function fillFilter(buf, extra)
        table.clear(buf)
        if type(extra) == "table" then
            for _, inst in ipairs(extra) do
                if inst then
                    table.insert(buf, inst)
                end
            end
        elseif extra then
            table.insert(buf, extra)
        end
        return buf
    end

    local function getRayParams(extra)
        sharedRayParams.FilterDescendantsInstances = fillFilter(rayFilterBuf, extra)
        return sharedRayParams
    end

    local function getOverlapParams(extra)
        sharedOverlapParams.FilterDescendantsInstances = fillFilter(overlapFilterBuf, extra)
        return sharedOverlapParams
    end

    local function writeWatchdog(val)
        if cfg.UseWatchdog and writefile then
            pcall(writefile, "mzd_status.txt", tostring(val) .. "|" .. tostring(LocalPlayer.Name))
        end
    end
    writeWatchdog(os.time())

    local function bind(sig, fn, tag)
        if not sig then
            return nil
        end
        local c = sig:Connect(function(...)
            if not State.alive then
                return
            end
            if tag then
                safeCall(tag, fn, ...)
            else
                fn(...)
            end
        end)
        table.insert(conns, c)
        return c
    end

    local function onCleanup(fn)
        if type(fn) == "function" then
            table.insert(cleanupHooks, fn)
        end
    end

    local function disableAndTrackConn(conn, extraList)
        if not conn or not conn.Disable then
            return false
        end
        local okState, stateVal = pcall(function()
            return conn.Enabled
        end)
        if okState and stateVal == false then
            return false
        end
        if pcall(conn.Disable, conn) then
            table.insert(restoreGameConns, conn)
            if extraList then
                table.insert(extraList, conn)
            end
            return true
        end
        return false
    end

    local cachedBlastPart = nil
    local lastBlastScanTick = 0

    local function getBlastPart()
        if cachedBlastPart and cachedBlastPart.Parent then
            return cachedBlastPart
        end
        local zones = Workspace:FindFirstChild("Zones")
        local bz = zones and zones:FindFirstChild("BlastZone")
        local exact = bz and bz:FindFirstChild("BlastPart")
        if exact and exact:IsA("BasePart") then
            cachedBlastPart = exact
            return exact
        end
        local now = os.clock()
        if lastBlastScanTick > 0 and (now - lastBlastScanTick) < 5 then
            return nil
        end
        lastBlastScanTick = now
        for _, obj in ipairs(Workspace:GetDescendants()) do
            if obj:IsA("BasePart") and string.lower(obj.Name) == "blastpart" then
                cachedBlastPart = obj
                return obj
            end
        end
        return nil
    end

    local function isPosInBlastZone(pos, margin)
        if typeof(pos) ~= "Vector3" then
            return false
        end
        local bp = getBlastPart()
        if not bp then
            return false
        end
        local pad = margin or TUNING.BlastZoneReturnMargin
        local rel = bp.CFrame:PointToObjectSpace(pos)
        local half = bp.Size * 0.5
        local withinX = math.abs(rel.X) <= (half.X + pad)
        local withinZ = math.abs(rel.Z) <= (half.Z + pad)
        local withinY = math.abs(rel.Y) <= (half.Y + 30)
        return withinX and withinZ and withinY
    end

    local function isPlayerInBlastZone(posOverride)
        if LocalPlayer:GetAttribute("InBlastZone") == true then
            return true
        end
        if posOverride then
            return isPosInBlastZone(posOverride, TUNING.BlastZoneReturnMargin)
        end
        local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        return (hrp ~= nil) and isPosInBlastZone(hrp.Position, TUNING.BlastZoneReturnMargin)
    end

    onCleanup(function()
        cachedBlastPart = nil
    end)

    local Rem = {}
    do
        local Blast = Remotes and Remotes:WaitForChild("Blast", 8)
        Rem.RequestBlastCharge = Blast and Blast:WaitForChild("RequestBlastCharge", 5)
        Rem.BlastChargeStarted = Blast and Blast:WaitForChild("BlastChargeStarted", 5)
        Rem.FireBlast = Blast and Blast:WaitForChild("FireBlast", 5)
        Rem.BlastReveal = Blast and Blast:WaitForChild("BlastReveal", 5)
        Rem.RevealComplete = Blast and Blast:WaitForChild("RevealComplete", 5)
        Rem.BlastLanded = Blast and Blast:FindFirstChild("BlastLanded")

        Rem.RingsSpawn = Remotes and Remotes:FindFirstChild("RingsSpawn", true)
        Rem.RingHit = Remotes and Remotes:FindFirstChild("RingHit", true)

        local ChaseProps = Remotes and Remotes:FindFirstChild("ChaseProps")
        Rem.ChasePropsSpawn = ChaseProps and ChaseProps:FindFirstChild("Spawn")
        Rem.ChasePropsHit = ChaseProps and ChaseProps:FindFirstChild("Hit")

        local Boss = Remotes and Remotes:FindFirstChild("Boss")
        Rem.BossFlightSpawn = Boss and Boss:FindFirstChild("FlightSpawn")
        Rem.BossFlightHit = Boss and Boss:FindFirstChild("FlightHit")

        local Totem = Remotes and Remotes:FindFirstChild("Totem")
        Rem.DropPlay = Totem and Totem:FindFirstChild("DropPlay")
        Rem.DropClaimed = Totem and Totem:FindFirstChild("DropClaimed")

        local Zombie = Remotes and Remotes:FindFirstChild("Zombie")
        Rem.ChaseVisualShow = Zombie and Zombie:FindFirstChild("ChaseVisualShow")
        Rem.ChaseReady = Zombie and Zombie:FindFirstChild("ChaseReady")
        Rem.PlayerRestore = Zombie and Zombie:FindFirstChild("PlayerRestore")

        local Shops = Remotes and Remotes:FindFirstChild("Shops")
        Rem.SellAll = Shops and Shops:FindFirstChild("SellAll")
        Rem.ShopEquipBook = Shops and Shops:FindFirstChild("EquipBook")

        local Bases = Remotes and Remotes:FindFirstChild("Bases")
        Rem.CollectCash = Bases and Bases:FindFirstChild("CollectCash")
        Rem.UpgradeBrainrot = Bases and Bases:FindFirstChild("UpgradeBrainrot")

        local Training = Remotes and Remotes:FindFirstChild("Training")
        Rem.TrainEquipBook = Training and Training:FindFirstChild("EquipBook")
        Rem.ShowX2Button = Training and Training:FindFirstChild("ShowX2Button")
        Rem.ClaimX2Bonus = Training and Training:FindFirstChild("ClaimX2Bonus")
        Rem.BuyBook = (Shops and Shops:FindFirstChild("BuyBook"))
            or (Training and Training:FindFirstChild("BuyBook"))
            or (Remotes and Remotes:FindFirstChild("BuyBook", true))
        Rem.BookShopResult = (Shops and Shops:FindFirstChild("BookShopResult"))
            or (Remotes and Remotes:FindFirstChild("BookShopResult", true))

        local Boosts = Remotes and Remotes:FindFirstChild("Boosts")
        Rem.BoostSync = Boosts and Boosts:FindFirstChild("BoostSync")
        Rem.ActivateBoost = Boosts and Boosts:FindFirstChild("ActivateBoost")
        Rem.BoostMessage = Boosts and Boosts:FindFirstChild("BoostMessage")

        local GachaRem = Remotes and Remotes:FindFirstChild("Gacha")
        Rem.GachaRequest = GachaRem and GachaRem:FindFirstChild("Request")
        Rem.GachaNotify = GachaRem and GachaRem:FindFirstChild("Notify")

        local Rebirth = Remotes and Remotes:FindFirstChild("Rebirth")
        Rem.DoRebirth = Rebirth and Rebirth:FindFirstChild("DoRebirth")
        Rem.RebirthDone = Rebirth and Rebirth:FindFirstChild("RebirthDone")
        local Economy = Remotes and Remotes:FindFirstChild("Economy")
        Rem.EconomyRebirth = Economy and Economy:FindFirstChild("Rebirth")

        local Wheel = Remotes and Remotes:FindFirstChild("Wheel")
        Rem.WheelRequestSpin = Wheel and Wheel:FindFirstChild("RequestSpin")
        Rem.WheelSpinResult = Wheel and Wheel:FindFirstChild("SpinResult")
        Rem.WheelSpinGranted = Wheel and Wheel:FindFirstChild("SpinGranted")
        Rem.WheelUpdated = Wheel and Wheel:FindFirstChild("WheelUpdated")
        Rem.GetWheelState = Wheel and Wheel:FindFirstChild("GetWheelState")

        local LuckyOni = Remotes and Remotes:FindFirstChild("LuckyOni")
        Rem.OniFruitsSpawn = LuckyOni and LuckyOni:FindFirstChild("FruitsSpawn")
        Rem.OniFruitHit = LuckyOni and LuckyOni:FindFirstChild("FruitHit")
        Rem.OniRoll = LuckyOni and LuckyOni:FindFirstChild("Roll")
        Rem.OniDone = LuckyOni and LuckyOni:FindFirstChild("Done")

        local MeteorsRem = Remotes and Remotes:FindFirstChild("Meteors")
        Rem.MeteorsSpawn = MeteorsRem and MeteorsRem:FindFirstChild("MeteorsSpawn")
        Rem.MeteorHit = MeteorsRem and MeteorsRem:FindFirstChild("MeteorHit")
        Rem.MeteorBuyUpgrade = MeteorsRem and MeteorsRem:FindFirstChild("BuyUpgrade")

        local CasesRem = Remotes and Remotes:FindFirstChild("Cases")
        Rem.CaseOpen = CasesRem and CasesRem:FindFirstChild("Open")

        local FreePipi = Remotes and Remotes:FindFirstChild("FreePipi")
        Rem.FreePipiState = FreePipi and FreePipi:FindFirstChild("FreePipiState")
        Rem.ClaimPipi = FreePipi and FreePipi:FindFirstChild("ClaimPipi")

        local OfflineRem = Remotes and Remotes:FindFirstChild("Offline")
        Rem.OfflineReady = OfflineRem and OfflineRem:FindFirstChild("OfflineReady")
        Rem.ClaimOffline = OfflineRem and OfflineRem:FindFirstChild("ClaimOffline")
        Rem.ComeBackReady = OfflineRem and OfflineRem:FindFirstChild("ComeBackReady")
        Rem.ComeBackClaim = OfflineRem and OfflineRem:FindFirstChild("ComeBackClaim")

        local EventsRem = Remotes and Remotes:FindFirstChild("Events")
        Rem.EvStarted = EventsRem and EventsRem:FindFirstChild("EventStarted")
        Rem.EvEnded = EventsRem and EventsRem:FindFirstChild("EventEnded")
        Rem.EvSync = EventsRem and EventsRem:FindFirstChild("EventSync")
        Rem.EvRequestSync = EventsRem and EventsRem:FindFirstChild("RequestSync")

        local RewardsRem = Remotes and Remotes:FindFirstChild("Rewards")
        Rem.ClaimDaily = RewardsRem and RewardsRem:FindFirstChild("ClaimDaily")
        Rem.ClaimPlaytime = RewardsRem and RewardsRem:FindFirstChild("ClaimPlaytime")
        Rem.PlaytimeSync = RewardsRem and RewardsRem:FindFirstChild("PlaytimeSync")
        Rem.DailySync = RewardsRem and RewardsRem:FindFirstChild("DailySync")
        Rem.ShowReward = RewardsRem and RewardsRem:FindFirstChild("ShowReward")

        local ShopRem = Remotes and Remotes:FindFirstChild("Shop")
        Rem.ClaimFreeBrainrot = ShopRem and ShopRem:FindFirstChild("ClaimFreeBrainrot")
        Rem.FreeBrainrotState = ShopRem and ShopRem:FindFirstChild("FreeBrainrotState")
    end

    local Mods = {}
    local function tryRequire(modKey, parent, name, recursive)
        if not parent then
            return
        end
        local inst = parent:FindFirstChild(name, recursive == true)
        if not inst then
            return
        end
        local ok, loaded = pcall(require, inst)
        if ok then
            Mods[modKey] = loaded
        else
            logDiag("WARN", "Mods", "Failed to require " .. name .. ": " .. tostring(loaded))
        end
    end

    if ClientModules then
        tryRequire("BlastClient", ClientModules, "BlastClient", false)
        tryRequire("RevealClient", ClientModules, "RevealClient", false)
        tryRequire("BlastPowerEdit", ClientModules, "BlastPowerEdit", false)
        tryRequire("RingsBar", ClientModules, "RingsBarController", true)
        tryRequire("LowGraphics", ClientModules, "LowGraphics", false)
        tryRequire("ChaseClient", ClientModules, "ChaseClient", false)
        local ccInst = ClientModules:FindFirstChild("ChaseClient")
        if ccInst then
            tryRequire("ChaseState", ccInst, "State", false)
        end
    end

    if SharedConfig then
        tryRequire("BookConfig", SharedConfig, "BookConfig", false)
        tryRequire("RebirthConfig", SharedConfig, "RebirthConfig", false)
        tryRequire("BrainrotData", SharedConfig, "BrainrotData", false)
        tryRequire("BossEventConfig", SharedConfig, "BossEventConfig", false)
        tryRequire("SpeedUpgradeConfig", SharedConfig, "SpeedUpgradeConfig", false)
        tryRequire("WheelConfig", SharedConfig, "WheelConfig", false)
        tryRequire("LuckyOniConfig", SharedConfig, "LuckyOniConfig", false)
        tryRequire("ModifierConfig", SharedConfig, "ModifierConfig", false)
        tryRequire("VolcanoShopConfig", SharedConfig, "VolcanoShopConfig", false)
    end

    if HalloweenModules then
        tryRequire("GachaConfig", HalloweenModules, "GachaConfig", false)
        tryRequire("GachaSim", HalloweenModules, "GachaSim", false)
    end

    local function runStartupDiagnostics(requiredRemotes, requiredMods)
        local missingRem = {}
        local missingMod = {}
        for _, name in ipairs(requiredRemotes or {}) do
            if not Rem[name] then
                table.insert(missingRem, name)
            end
        end
        for _, name in ipairs(requiredMods or {}) do
            if not Mods[name] then
                table.insert(missingMod, name)
            end
        end
        if #missingRem > 0 then
            logDiag("WARN", "Startup", "Missing remotes: " .. table.concat(missingRem, ", "))
        end
        if #missingMod > 0 then
            logDiag("WARN", "Startup", "Missing modules: " .. table.concat(missingMod, ", "))
        end
        if #missingRem == 0 and #missingMod == 0 then
            logDiag("INFO", "Startup", "All required remotes and modules resolved")
        end
        return #missingRem == 0 and #missingMod == 0
    end

    runStartupDiagnostics(
        {
            "RequestBlastCharge",
            "BlastChargeStarted",
            "FireBlast",
            "BlastReveal",
            "RevealComplete",
            "CollectCash",
            "UpgradeBrainrot",
            "BuyBook",
            "DoRebirth",
            "ChaseVisualShow",
            "ChaseReady",
            "BoostSync",
            "ActivateBoost",
            "BoostMessage",
            "GachaRequest",
            "GachaNotify",
        },
        {
            "BlastClient",
            "RingsBar",
            "BookConfig",
            "RebirthConfig",
            "BrainrotData",
            "BossEventConfig",
            "SpeedUpgradeConfig",
            "WheelConfig",
            "GachaConfig",
            "GachaSim",
        }
    )

    local lowGfxSaved = nil
    local lowGfxModified = false

    local function applyLowGFX(enable)
        enable = (enable == true)
        if Mods.LowGraphics and Mods.LowGraphics.set then
            lowGfxModified = enable
            safeCall("LowGFX.set", Mods.LowGraphics.set, enable)
            return
        end

        if enable then
            if not lowGfxSaved then
                local savedQual = nil
                pcall(function()
                    savedQual = settings().Rendering.QualityLevel
                end)
                lowGfxSaved = {
                    GlobalShadows = Lighting.GlobalShadows,
                    FogEnd = Lighting.FogEnd,
                    QualityLevel = savedQual,
                    parts = {},
                    effects = {},
                }
            end
            lowGfxModified = true
            safeCall("LowGFX.Lighting", function()
                Lighting.GlobalShadows = false
                Lighting.FogEnd = 9e9
            end)
            safeCall("LowGFX.Quality", function()
                settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
            end)
            safeCall("LowGFX.Workspace", function()
                for _, d in ipairs(Workspace:GetDescendants()) do
                    if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam")
                        or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") then
                        if d.Enabled and lowGfxSaved.effects[d] == nil then
                            lowGfxSaved.effects[d] = true
                        end
                        d.Enabled = false
                    elseif d:IsA("BasePart") then
                        if d.CastShadow and lowGfxSaved.parts[d] == nil then
                            lowGfxSaved.parts[d] = true
                        end
                        d.CastShadow = false
                    end
                end
            end)
        elseif lowGfxSaved then
            safeCall("LowGFX.Restore", function()
                Lighting.GlobalShadows = lowGfxSaved.GlobalShadows
                Lighting.FogEnd = lowGfxSaved.FogEnd
                if lowGfxSaved.QualityLevel then
                    settings().Rendering.QualityLevel = lowGfxSaved.QualityLevel
                end
                for inst in pairs(lowGfxSaved.effects) do
                    if inst and inst.Parent then
                        inst.Enabled = true
                    end
                end
                for inst in pairs(lowGfxSaved.parts) do
                    if inst and inst.Parent then
                        inst.CastShadow = true
                    end
                end
            end)
            lowGfxSaved = nil
            lowGfxModified = false
        end
    end

    if cfg.Disable3D then
        safeCall("Disable3D", function()
            RunService:Set3dRenderingEnabled(false)
        end)
    end

    if cfg.LowGFX then
        task.defer(function()
            if State.alive and cfg.LowGFX then
                applyLowGFX(true)
            end
        end)
    end

    local cleanupRan = false
    local function cleanupAll(setPaused)
        if cleanupRan then
            return
        end
        cleanupRan = true
        State.alive = false

        for i = #cleanupHooks, 1, -1 do
            pcall(cleanupHooks[i])
        end
        table.clear(cleanupHooks)

        if setPaused then
            writeWatchdog("PAUSED")
        end
        if lowGfxModified then
            pcall(applyLowGFX, false)
        end
        pcall(function()
            RunService:Set3dRenderingEnabled(true)
        end)

        for _, c in ipairs(conns) do
            pcall(function()
                c:Disconnect()
            end)
        end
        table.clear(conns)

        for _, oc in pairs(ownerConns) do
            pcall(function()
                oc:Disconnect()
            end)
        end
        table.clear(ownerConns)

        for _, gc in ipairs(restoreGameConns) do
            pcall(function()
                if gc.Enable then
                    gc:Enable()
                end
            end)
        end
        table.clear(restoreGameConns)
    end

    if getgenv then
        getgenv().MzDHub_Cleanup = cleanupAll
    end

    local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

    local function fmtNum(n)
        if type(n) ~= "number" or n ~= n then
            return "?"
        end
        if n == 0 then
            return "0"
        end
        local sign = ""
        if n < 0 then
            sign = "-"
            n = -n
        end
        local idx = 1
        while n >= 1000 and idx < #SUFFIXES do
            n = n / 1000
            idx = idx + 1
        end
        local s
        if n >= 100 then
            s = string.format("%.0f", n)
        elseif n >= 10 then
            s = string.format("%.1f", n)
        else
            s = string.format("%.2f", n)
        end
        return sign .. s .. SUFFIXES[idx]
    end

    local function fmtTime(sec)
        sec = math.max(0, math.floor(sec or 0))
        local h = math.floor(sec / 3600)
        local m = math.floor((sec % 3600) / 60)
        local s = sec % 60
        return string.format("%02d:%02d:%02d", h, m, s)
    end

    local function fmtMmSs(sec)
        if sec == nil then
            return "MAX"
        end
        sec = math.max(0, math.floor(tonumber(sec) or 0))
        local m = math.floor(sec / 60)
        local s = sec % 60
        return string.format("%02d:%02d", m, s)
    end

    local function getServerNow()
        local ok, t = pcall(function()
            return Workspace:GetServerTimeNow()
        end)
        if ok and type(t) == "number" then
            return t
        end
        return os.time()
    end

    local modTracker = {
        name = nil,
        mult = 0,
        endsAt = 0,
        source = nil,
        sourceInst = nil,
    }

    local function isBossActive()
        return ReplicatedStorage:GetAttribute("BossActive") == true
    end

    local function isLuckyOniActive()
        return ReplicatedStorage:GetAttribute("LuckyOniActive") == true
    end

    local function getAttrRemaining(attrName, nowOverride)
        local e = tonumber(ReplicatedStorage:GetAttribute(attrName)) or 0
        if e <= 0 then
            return 0
        end
        local now = nowOverride or getServerNow()
        return math.max(0, e - now)
    end

    local function isCandyStormActive(n)
        return getAttrRemaining("CandyStormEnds", n) > 0
    end

    local function isDiscoActive(n)
        return getAttrRemaining("DiscoEnds", n) > 0
    end

    local function isBaldActive(n)
        return getAttrRemaining("BaldEnds", n) > 0
    end

    local function isHighModActive(nowOverride)
        local now = nowOverride or getServerNow()
        if modTracker.name and (tonumber(modTracker.endsAt) or 0) > now then
            local minMult = tonumber(cfg.ModifierMinMult) or 7
            return modTracker.mult >= minMult
        end
        return false
    end

    local function getActiveEventReason(nowOverride)
        local now = nowOverride or getServerNow()
        if cfg.AutoBossEvent and isBossActive() then
            return "BOSS EVENT"
        end
        if cfg.AutoOniEvent and isLuckyOniActive() then
            return "LUCKY ONI"
        end
        if cfg.AutoCandyStorm and isCandyStormActive(now) then
            return "CANDY STORM"
        end
        if cfg.AutoModifierEvents and isHighModActive(now) then
            return string.upper(tostring(modTracker.name)) .. " " .. tostring(modTracker.mult) .. "X"
        end
        return nil
    end

    local function isBlastFarmingActive()
        return cfg.AutoBlast or (getActiveEventReason() ~= nil)
    end

    ctx.Players = Players
    ctx.ReplicatedStorage = ReplicatedStorage
    ctx.TweenService = TweenService
    ctx.UserInputService = UserInputService
    ctx.VirtualUser = VirtualUser
    ctx.VirtualInputManager = VirtualInputManager
    ctx.RunService = RunService
    ctx.GuiService = GuiService
    ctx.CoreGui = CoreGui
    ctx.Workspace = Workspace
    ctx.Lighting = Lighting
    ctx.LocalPlayer = LocalPlayer
    ctx.PlayerGui = PlayerGui
    ctx.Remotes = Remotes
    ctx.ClientModules = ClientModules
    ctx.SharedFolder = SharedFolder
    ctx.SharedConfig = SharedConfig
    ctx.HalloweenModules = HalloweenModules
    ctx.clip = clip

    ctx.defaultCfg = defaultCfg
    ctx.TUNING = TUNING
    ctx.cfg = cfg
    ctx.State = State
    ctx.Rem = Rem
    ctx.Mods = Mods
    ctx.Hooks = Hooks
    ctx.modTracker = modTracker
    ctx.Diagnostics = Diagnostics
    ctx.ownerConns = ownerConns
    ctx.uiSyncCallbacks = uiSyncCallbacks

    ctx.bind = bind
    ctx.onCleanup = onCleanup
    ctx.cleanupAll = cleanupAll
    ctx.disableAndTrackConn = disableAndTrackConn
    ctx.logDiag = logDiag
    ctx.safeCall = safeCall
    ctx.runStartupDiagnostics = runStartupDiagnostics
    ctx.formatDiagnostics = formatDiagnostics
    ctx.getRayParams = getRayParams
    ctx.getOverlapParams = getOverlapParams
    ctx.getBlastPart = getBlastPart
    ctx.isPosInBlastZone = isPosInBlastZone
    ctx.isPlayerInBlastZone = isPlayerInBlastZone
    ctx.writeWatchdog = writeWatchdog
    ctx.applyLowGFX = applyLowGFX
    ctx.fmtNum = fmtNum
    ctx.fmtTime = fmtTime
    ctx.fmtMmSs = fmtMmSs
    ctx.getServerNow = getServerNow
    ctx.isBossActive = isBossActive
    ctx.isLuckyOniActive = isLuckyOniActive
    ctx.getAttrRemaining = getAttrRemaining
    ctx.isCandyStormActive = isCandyStormActive
    ctx.isDiscoActive = isDiscoActive
    ctx.isBaldActive = isBaldActive
    ctx.isHighModActive = isHighModActive
    ctx.getActiveEventReason = getActiveEventReason
    ctx.isBlastFarmingActive = isBlastFarmingActive
end