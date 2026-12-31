-- =====================================================================
--  MzD Hub v4.2 | Rewards.lua
--  Auto Wheel Spin, Playtime/Daily/FreePipi/Offline/ComeBack Rewards,
--  Exact Lucky Oni Auto-Roll, Auto-Open BossCase, Auto Volcano Upgrades,
--  Silent Anti-AFK, Watchdog & Auto Potions (Blast/Luck per event, no stack).
-- =====================================================================
return function(ctx)
    local ReplicatedStorage = ctx.ReplicatedStorage
    local UserInputService = ctx.UserInputService
    local VirtualUser = ctx.VirtualUser
    local VirtualInputManager = ctx.VirtualInputManager
    local GuiService = ctx.GuiService
    local CoreGui = ctx.CoreGui
    local LocalPlayer = ctx.LocalPlayer
    local cfg = ctx.cfg
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Rem = ctx.Rem
    local Mods = ctx.Mods
    local bind = ctx.bind
    local disableAndTrackConn = ctx.disableAndTrackConn
    local logDiag = ctx.logDiag
    local safeCall = ctx.safeCall
    local writeWatchdog = ctx.writeWatchdog
    local getServerNow = ctx.getServerNow or os.time
    local getActiveEventReason = ctx.getActiveEventReason
    local isBlastFarmingActive = ctx.isBlastFarmingActive
    local equipBestBookNow = ctx.equipBestBookNow

    -- 8. AUTO WHEEL SPIN
    do
        local goldenAttr = (Mods.WheelConfig and Mods.WheelConfig.GoldenAttribute) or "WheelGolden"
        local spinDone = false
        local spinSucceeded = false
        local awaitingSpin = false
        local spinSawActive = false
        local spinsBeforeSpin = 0
        local lastDuration = 1.5
        local lastSyncTick = 0
        local wheelNextAt = nil

        local function isWheelDenied(v)
            return v ~= nil and v ~= false and v ~= ""
        end

        local function checkGoldenActive()
            if ReplicatedStorage:GetAttribute(goldenAttr) == true then
                return true
            end
            if Mods.WheelConfig and Mods.WheelConfig.GoldenActive then
                local ok, res = safeCall("Wheel.GoldenActive", Mods.WheelConfig.GoldenActive)
                if ok and res == true then
                    return true
                end
            end
            return false
        end

        local function applyWheelState(s)
            if type(s) ~= "table" then
                return
            end
            State.wheelSpins = tonumber(s.spins) or 0
            State.wheelFreeHeld = tonumber(s.freeHeld) or 0
            State.wheelMaxFree = tonumber(s.maxFree) or ((Mods.WheelConfig and Mods.WheelConfig.MaxFree) or 10)
            local tl = tonumber(s.timeLeft)
            State.wheelTimeLeft = tl
            if tl then
                wheelNextAt = os.clock() + math.max(0, tl)
            else
                wheelNextAt = nil
            end
            State.wheelSpinning = (s.spinning == true)
            if awaitingSpin and isWheelDenied(s.denied) then
                spinDone = true
                spinSucceeded = false
                awaitingSpin = false
                spinSawActive = false
                State.wheelStatus = "Spin geweigerd (" .. tostring(s.denied) .. ")"
                if logDiag then
                    logDiag("WARN", "Wheel", "Spin denied: " .. tostring(s.denied))
                end
            end
        end

        local function syncWheelState()
            if not Rem.GetWheelState then
                return
            end
            lastSyncTick = os.clock()
            local ok, s = safeCall("Wheel.GetState", function()
                return Rem.GetWheelState:InvokeServer()
            end)
            if ok and type(s) == "table" then
                applyWheelState(s)
            end
        end

        local function doOneFastSpin()
            if not Rem.WheelRequestSpin then
                return false
            end
            spinsBeforeSpin = tonumber(State.wheelSpins) or 0
            spinDone = false
            spinSucceeded = false
            spinSawActive = false
            awaitingSpin = true
            lastDuration = 1.5
            local fired = safeCall("Wheel.RequestSpin", function()
                Rem.WheelRequestSpin:FireServer(true)
            end)
            if not fired then
                awaitingSpin = false
                spinSawActive = false
                return false
            end
            local t0 = os.clock()
            while State.alive and not spinDone do
                local maxWait = math.max(TUNING.WheelSpinTimeoutBase, lastDuration + 2.5)
                if (os.clock() - t0) >= maxWait then
                    break
                end
                task.wait(0.1)
            end
            awaitingSpin = false
            spinSawActive = false
            if spinSucceeded then
                State.wheelTotalSpins = State.wheelTotalSpins + 1
            end
            task.wait(0.2)
            return spinSucceeded
        end

        if Rem.WheelUpdated and Rem.WheelUpdated:IsA("RemoteEvent") then
            bind(Rem.WheelUpdated.OnClientEvent, function(s)
                applyWheelState(s)
                if type(s) == "table" and awaitingSpin and not isWheelDenied(s.denied) then
                    if s.spinning == true then
                        spinSawActive = true
                    elseif s.spinning == false then
                        local curSpins = tonumber(s.spins) or math.huge
                        if spinSawActive or (curSpins < spinsBeforeSpin) then
                            spinDone = true
                            spinSucceeded = true
                            awaitingSpin = false
                            spinSawActive = false
                        end
                    end
                end
            end, "Wheel.Updated")
        end

        if Rem.WheelSpinResult and Rem.WheelSpinResult:IsA("RemoteEvent") then
            bind(Rem.WheelSpinResult.OnClientEvent, function(data)
                if type(data) == "table" then
                    lastDuration = math.clamp(tonumber(data.duration) or 1.5, 0.5, 30)
                end
                if awaitingSpin then
                    spinSawActive = true
                end
            end, "Wheel.SpinResult")
        end

        if Rem.WheelSpinGranted and Rem.WheelSpinGranted:IsA("RemoteEvent") then
            bind(Rem.WheelSpinGranted.OnClientEvent, function(data)
                if awaitingSpin and type(data) == "table" and data.reward ~= nil then
                    spinDone = true
                    spinSucceeded = true
                    awaitingSpin = false
                    spinSawActive = false
                elseif not awaitingSpin and Rem.GetWheelState then
                    task.spawn(syncWheelState)
                end
            end, "Wheel.SpinGranted")
        end

        bind(ReplicatedStorage:GetAttributeChangedSignal(goldenAttr), function()
            State.wheelGoldenActive = checkGoldenActive()
        end, "Wheel.GoldenChanged")

        State.wheelGoldenActive = checkGoldenActive()
        if Rem.GetWheelState then
            task.spawn(syncWheelState)
        end

        task.spawn(function()
            while State.alive do
                local ok, err = pcall(function()
                    local golden = checkGoldenActive()
                    State.wheelGoldenActive = golden
                    if Rem.WheelRequestSpin and Rem.GetWheelState then
                        if cfg.AutoWheel and (os.clock() - lastSyncTick) >= TUNING.WheelSyncInterval then
                            syncWheelState()
                        end
                        if wheelNextAt then
                            State.wheelTimeLeft = math.max(0, wheelNextAt - os.clock())
                        end
                        if cfg.AutoWheel then
                            local curSpins = tonumber(State.wheelSpins) or 0
                            local freeHeld = tonumber(State.wheelFreeHeld) or 0
                            local maxFree = tonumber(State.wheelMaxFree) or 10
                            local tl = tonumber(State.wheelTimeLeft)

                            if golden and curSpins > 0 and not State.wheelSpinning then
                                State.wheelStatus = "GOLDEN ACTIEF (Draaien!)"
                                while State.alive and cfg.AutoWheel and checkGoldenActive() and (tonumber(State.wheelSpins) or 0) > 0 do
                                    if not State.wheelSpinning then
                                        local okSpin = doOneFastSpin()
                                        syncWheelState()
                                        if not okSpin then
                                            task.wait(1.0)
                                        end
                                    else
                                        task.wait(0.15)
                                    end
                                end
                            elseif (not cfg.WheelSaveForGolden) and curSpins > 0 and not State.wheelSpinning then
                                State.wheelStatus = "Direct draaien"
                                doOneFastSpin()
                                syncWheelState()
                            elseif cfg.WheelSaveForGolden and (not golden) and curSpins > 0 and not State.wheelSpinning then
                                local atMaxCap = (maxFree > 0 and freeHeld >= maxFree)
                                local atWarnCap = (maxFree > 0 and freeHeld >= (maxFree - 1) and tl ~= nil and tl <= TUNING.WheelCapWarnSec)
                                local atCap = atMaxCap or atWarnCap
                                if atCap then
                                    State.wheelStatus = "Cap-protect (1 spin)"
                                    doOneFastSpin()
                                    syncWheelState()
                                else
                                    State.wheelStatus = "Sparen voor Golden"
                                end
                            else
                                if golden then
                                    State.wheelStatus = "Golden actief (0 spins)"
                                elseif cfg.WheelSaveForGolden then
                                    State.wheelStatus = "Sparen voor Golden"
                                else
                                    State.wheelStatus = "Wachten op spin"
                                end
                            end
                        else
                            State.wheelStatus = "Uit"
                        end
                    else
                        State.wheelStatus = "Geen Wheel remotes"
                    end
                end)
                if not ok and logDiag then
                    logDiag("ERR", "Wheel.Loop", err)
                end
                task.wait(1)
            end
        end)
    end

    -- 9. AUTO REWARDS, ONI ROLL, BOSSCASE & VOLCANO UPGRADES
    do
        local function fireOrInvoke(tag, rem, ...)
            if not rem then
                return false, nil
            end
            local args = { ... }
            return safeCall(tag, function()
                if rem:IsA("RemoteEvent") then
                    rem:FireServer(table.unpack(args))
                elseif rem:IsA("RemoteFunction") then
                    return rem:InvokeServer(table.unpack(args))
                end
            end)
        end

        if Rem.ShowReward and Rem.ShowReward:IsA("RemoteEvent") then
            bind(Rem.ShowReward.OnClientEvent, function()
                State.rewardsClaimed = State.rewardsClaimed + 1
            end, "Rewards.ShowReward")
        end

        local pipi = {
            claimed = true,
            inGroup = false,
            playtimeSeconds = 0,
            required = 900,
            syncedAt = os.clock(),
            tried = false,
        }

        if Rem.FreePipiState and Rem.FreePipiState:IsA("RemoteEvent") then
            bind(Rem.FreePipiState.OnClientEvent, function(p)
                if type(p) ~= "table" then
                    return
                end
                pipi.claimed = (p.claimed == true)
                pipi.inGroup = (p.inGroup == true)
                pipi.playtimeSeconds = tonumber(p.playtimeSeconds) or 0
                pipi.required = tonumber(p.required) or 900
                pipi.syncedAt = os.clock()
            end, "Rewards.FreePipiState")
        end

        local offlineClaimed = false
        local comeBackClaimed = false

        if Rem.OfflineReady and Rem.OfflineReady:IsA("RemoteEvent") then
            bind(Rem.OfflineReady.OnClientEvent, function()
                if cfg.AutoClaimRewards and not offlineClaimed and Rem.ClaimOffline then
                    offlineClaimed = true
                    task.delay(1.0, function()
                        if State.alive and fireOrInvoke("Rewards.ClaimOffline", Rem.ClaimOffline) then
                            State.rewardsClaimed = State.rewardsClaimed + 1
                            if logDiag then
                                logDiag("INFO", "Rewards.Offline", "ClaimOffline fired")
                            end
                        end
                    end)
                end
            end, "Rewards.OfflineReady")
        end

        if Rem.ComeBackReady and Rem.ComeBackReady:IsA("RemoteEvent") then
            bind(Rem.ComeBackReady.OnClientEvent, function()
                if cfg.AutoClaimRewards and not comeBackClaimed and Rem.ComeBackClaim then
                    comeBackClaimed = true
                    task.delay(1.0, function()
                        if State.alive and fireOrInvoke("Rewards.ComeBackClaim", Rem.ComeBackClaim) then
                            State.rewardsClaimed = State.rewardsClaimed + 1
                            if logDiag then
                                logDiag("INFO", "Rewards.ComeBack", "ComeBackClaim fired")
                            end
                        end
                    end)
                end
            end, "Rewards.ComeBackReady")
        end

        local lastDailyTry = 0
        local ptAttempted = {}

        task.spawn(function()
            task.wait(4)
            while State.alive do
                local ok, err = pcall(function()
                    if cfg.AutoClaimRewards then
                        local now = os.clock()
                        if Rem.ClaimDaily and (lastDailyTry == 0 or (now - lastDailyTry) >= TUNING.DailyCheckInterval) then
                            lastDailyTry = now
                            fireOrInvoke("Rewards.ClaimDaily", Rem.ClaimDaily)
                        end
                        if Rem.ClaimPlaytime then
                            local elapsed = os.time() - State.startTime
                            for idx, sec in ipairs(TUNING.PlaytimeThresholds) do
                                if elapsed >= sec and (not ptAttempted[idx] or (now - ptAttempted[idx]) > 300) then
                                    ptAttempted[idx] = now
                                    fireOrInvoke("Rewards.ClaimPlaytime", Rem.ClaimPlaytime, idx)
                                    task.wait(0.15)
                                end
                            end
                        end
                        if Rem.ClaimPipi and not pipi.claimed and pipi.inGroup and not pipi.tried then
                            local elapsedPlay = pipi.playtimeSeconds + (now - pipi.syncedAt)
                            if elapsedPlay >= pipi.required then
                                pipi.tried = true
                                if fireOrInvoke("Rewards.ClaimPipi", Rem.ClaimPipi) then
                                    State.rewardsClaimed = State.rewardsClaimed + 1
                                    if logDiag then
                                        logDiag("INFO", "Rewards.FreePipi", "ClaimPipi fired")
                                    end
                                end
                            end
                        end
                    end
                end)
                if not ok and logDiag then
                    logDiag("ERR", "Rewards.ClaimLoop", err)
                end
                task.wait(TUNING.RewardCheckInterval)
            end
        end)

        -- Exact Lucky Oni Roll
        local lastDoneTick = 0
        task.spawn(function()
            while State.alive do
                local waitSec = 0.8
                local ok, err = pcall(function()
                    if not (cfg.AutoOniRoll and Rem.OniRoll) then
                        return
                    end
                    local pendingPrize = LocalPlayer:GetAttribute("LuckyOniPrize")
                    local inCine = LocalPlayer:GetAttribute("LuckyOniCinematic") == true
                    if pendingPrize ~= nil and pendingPrize ~= "" and not inCine and Rem.OniDone then
                        if (os.clock() - lastDoneTick) >= 2.0 then
                            lastDoneTick = os.clock()
                            fireOrInvoke("Oni.DonePending", Rem.OniDone)
                            if logDiag then
                                logDiag("INFO", "Oni.Done", "Pending prize afgerond: " .. tostring(pendingPrize))
                            end
                        end
                        waitSec = 0.6
                        return
                    end

                    local rolls = tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0
                    if rolls > 0 and not inCine then
                        local okR, res = fireOrInvoke("Oni.Roll", Rem.OniRoll)
                        if okR and type(res) == "table" and type(res.reels) == "table" then
                            State.oniRollsDone = (State.oniRollsDone or 0) + 1
                            local outcome = nil
                            if type(res.outcome) == "string" and res.outcome ~= "" then
                                outcome = res.outcome
                            end

                            if outcome == "SixSeven" then
                                task.wait(0.15)
                                if State.alive and Rem.OniDone then
                                    lastDoneTick = os.clock()
                                    fireOrInvoke("Oni.DoneJackpot", Rem.OniDone)
                                end
                                if logDiag then
                                    logDiag("INFO", "Oni.Jackpot", "JACKPOT! Lucky Oni gewonnen en geclaimd!")
                                end
                            elseif outcome and logDiag then
                                logDiag("INFO", "Oni.Win", outcome .. " (amt=" .. tostring(res.amount) .. ")")
                            end
                            waitSec = 0.45
                        else
                            waitSec = 2.0
                        end
                    end
                end)
                if not ok and logDiag then
                    logDiag("ERR", "Rewards.OniRollLoop", err)
                end
                task.wait(waitSec)
            end
        end)

        -- Auto-Open BossCase
        local lastCaseTry = 0
        local function countBossCases()
            local total = 0
            local function scan(c)
                if not c then
                    return
                end
                for _, item in ipairs(c:GetChildren()) do
                    if item:IsA("Tool") and item:GetAttribute("CaseId") == "BossCase" then
                        local qty = tonumber(item:GetAttribute("Count"))
                            or tonumber(item:GetAttribute("Amount"))
                            or tonumber(item:GetAttribute("Quantity"))
                            or tonumber(item:GetAttribute("Stack"))
                            or 1
                        total = total + math.max(1, math.floor(qty))
                    end
                end
            end
            scan(LocalPlayer:FindFirstChild("Backpack"))
            scan(LocalPlayer.Character)
            return total
        end

        task.spawn(function()
            task.wait(6)
            while State.alive do
                local ok, err = pcall(function()
                    if not (cfg.AutoOpenBossCases and Rem.CaseOpen) then
                        return
                    end
                    if State.blastInFlight or State.bossRunActive or State.pendingEventReturn or State.gachaActive or (os.clock() - lastCaseTry) < 10 then
                        return
                    end
                    local cnt = countBossCases()
                    if cnt > 0 then
                        local batch = math.min(cnt, 20)
                        lastCaseTry = os.clock()
                        local okC, resC = fireOrInvoke("Cases.OpenBossCase", Rem.CaseOpen, "BossCase", batch)
                        local caseOk = okC and (not Rem.CaseOpen:IsA("RemoteFunction") or (resC ~= false and not (type(resC) == "table" and resC.ok == false)))
                        if caseOk then
                            State.bossCasesOpened = (State.bossCasesOpened or 0) + batch
                            if logDiag then
                                logDiag("INFO", "Cases.Open", "Opened " .. tostring(batch) .. "/" .. tostring(cnt) .. " BossCase(s)")
                            end
                        end
                    end
                end)
                if not ok and logDiag then
                    logDiag("ERR", "Cases.Loop", err)
                end
                task.wait(2.5)
            end
        end)

        -- Auto Volcano Shop Upgrades
        local failedVolc = {}
        task.spawn(function()
            task.wait(5)
            while State.alive do
                local ok, err = pcall(function()
                    if not (cfg.AutoVolcanoUpgrades and Rem.MeteorBuyUpgrade and Mods.VolcanoShopConfig) then
                        return
                    end
                    local vsc = Mods.VolcanoShopConfig
                    local meteors = tonumber(LocalPlayer:GetAttribute("Meteors")) or 0
                    if meteors <= 0 or type(vsc.Order) ~= "table" then
                        return
                    end
                    local now = os.clock()
                    local bestKey = nil
                    local bestCost = math.huge
                    for _, key in ipairs(vsc.Order) do
                        local info = vsc.Upgrades and vsc.Upgrades[key]
                        if info and (not failedVolc[key] or (now - failedVolc[key]) > 15) then
                            local lvl = tonumber(LocalPlayer:GetAttribute(info.DataField)) or 0
                            if not vsc:IsMax(key, lvl) then
                                local cost = vsc:GetCost(key, lvl)
                                if type(cost) == "number" and cost < bestCost then
                                    bestCost = cost
                                    bestKey = key
                                end
                            end
                        end
                    end
                    if bestKey and meteors >= bestCost then
                        failedVolc[bestKey] = now
                        local okB, res = fireOrInvoke("Volcano.BuyUpgrade", Rem.MeteorBuyUpgrade, bestKey)
                        if okB and type(res) == "table" and res.ok then
                            failedVolc[bestKey] = nil
                            State.volcanoUpgrades = (State.volcanoUpgrades or 0) + 1
                            if logDiag then
                                logDiag("INFO", "Volcano.Buy", bestKey .. " (cost=" .. tostring(bestCost) .. ")")
                            end
                        end
                    end
                end)
                if not ok and logDiag then
                    logDiag("ERR", "Volcano.Loop", err)
                end
                task.wait(TUNING.VolcanoCheckInterval or 6)
            end
        end)
    end

    -- 10. SILENT ANTI-AFK & WATCHDOG
    do
        if getconnections then
            safeCall("AntiAFK.WindowFocusReleased", function()
                for _, c in pairs(getconnections(UserInputService.WindowFocusReleased)) do
                    disableAndTrackConn(c)
                end
            end)
        end

        local function pulseAntiAfk()
            if not State.alive or not cfg.AntiAFK then
                return
            end
            local okVU = pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new())
            end)
            if not okVU then
                task.spawn(function()
                    safeCall("AntiAFK.VIMFallback", function()
                        VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Unknown, false, game)
                        task.wait(0.05)
                        if State.alive then
                            VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Unknown, false, game)
                        end
                    end)
                end)
            end
        end

        bind(LocalPlayer.Idled, pulseAntiAfk, "AntiAFK.Idled")

        bind(GuiService.ErrorMessageChanged, function(msg)
            if msg and msg ~= "" then
                State.isKicked = true
                writeWatchdog("KICK")
            end
        end, "Watchdog.ErrorMessage")

        if GuiService:GetErrorMessage() ~= "" then
            State.isKicked = true
            writeWatchdog("KICK")
        end

        task.spawn(function()
            safeCall("Watchdog.ErrorPromptHook", function()
                local pg = CoreGui:FindFirstChild("RobloxPromptGui") or CoreGui:WaitForChild("RobloxPromptGui", 10)
                local ov = pg and pg:FindFirstChild("promptOverlay")
                if ov and State.alive then
                    if ov:FindFirstChild("ErrorPrompt") then
                        State.isKicked = true
                        writeWatchdog("KICK")
                    end
                    bind(ov.ChildAdded, function(ch)
                        if ch.Name == "ErrorPrompt" then
                            State.isKicked = true
                            writeWatchdog("KICK")
                        end
                    end, "Watchdog.ErrorPrompt")
                end
            end)
        end)

        task.spawn(function()
            while State.alive do
                task.wait(TUNING.WatchdogInterval)
                local ok, err = pcall(function()
                    if State.alive and not State.isKicked then
                        writeWatchdog(os.time())
                    end
                end)
                if not ok and logDiag then
                    logDiag("ERR", "Watchdog.Tick", err)
                end
            end
        end)

        task.spawn(function()
            while State.alive do
                task.wait(TUNING.AntiAfkInterval)
                local ok, err = pcall(function()
                    if State.alive and cfg.AntiAFK then
                        pulseAntiAfk()
                    end
                end)
                if not ok and logDiag then
                    logDiag("ERR", "AntiAFK.Tick", err)
                end
            end
        end)
    end

    -- 11. AUTO POTIONS (exact match met BoostClient)
    do
        local boostState = {
            blast = 0,
            luck = 0,
            brain = 0,
            cash = 0,
            mults = {},
        }
        local boostSynced = {
            blast = false,
            luck = false,
            brain = false,
            cash = false,
        }
        local toolCooldown = setmetatable({}, { __mode = "k" })
        local watchedContainers = setmetatable({}, { __mode = "k" })
        local typeRejectUntil = { blast = 0, luck = 0, brain = 0, cash = 0 }
        local activeBoostMsgSeq = { blast = 0, luck = 0, brain = 0, cash = 0 }
        local needsEquip = { blast = false, luck = false, brain = false, cash = false }
        local lastAttemptKind = nil
        local lastAttemptAt = 0
        local lastFireTick = { blast = -999, luck = -999, brain = -999, cash = -999 }
        local cashWake = false

        local function applyBoostSync(s)
            if type(s) ~= "table" then
                return
            end
            local mults = type(s.mults) == "table" and s.mults or {}
            local now = getServerNow()
            for _, k in ipairs({ "blast", "luck", "brain", "cash" }) do
                boostSynced[k] = true
                local endsAt = tonumber(s[k])
                if endsAt and endsAt > now then
                    boostState[k] = endsAt
                    boostState.mults[k] = tonumber(mults[k]) or 2
                else
                    boostState[k] = 0
                    boostState.mults[k] = nil
                end
            end
        end

        local function isBoostActive(kind, epoch)
            if (boostState[kind] or 0) > epoch then
                return true
            end
            if boostSynced[kind] then
                return false
            end
            local pg = LocalPlayer:FindFirstChild("PlayerGui")
            local hud = pg and pg:FindFirstChild("HUD")
            local ef = hud and hud:FindFirstChild("EventsFrame")
            local ec = ef and ef:FindFirstChild("EventsContainer")
            local card = ec and ec:FindFirstChild("Boost_" .. kind)
            return (card ~= nil and card.Parent ~= nil and card.Visible == true)
        end

        if Rem.BoostSync and Rem.BoostSync:IsA("RemoteEvent") then
            bind(Rem.BoostSync.OnClientEvent, applyBoostSync, "Boosts.Sync")
        end

        if Rem.BoostMessage and Rem.BoostMessage:IsA("RemoteEvent") then
            bind(Rem.BoostMessage.OnClientEvent, function(msg, lvl)
                local lvlStr = string.lower(tostring(lvl or ""))
                if logDiag then
                    logDiag("INFO", "Boosts.Message", tostring(lvl) .. ": " .. tostring(msg))
                end
                if type(msg) ~= "string" then
                    return
                end
                local lm = string.lower(msg)
                local isReject = (lvlStr == "error")
                    or string.find(lm, "stronger", 1, true) ~= nil
                    or string.find(lm, "already", 1, true) ~= nil
                    or string.find(lm, "wait", 1, true) ~= nil
                    or string.find(lm, "cooldown", 1, true) ~= nil
                    or string.find(lm, "can't", 1, true) ~= nil
                    or string.find(lm, "cannot", 1, true) ~= nil
                if not isReject then
                    return
                end

                local targetKind = nil
                if string.find(lm, "cash", 1, true) then
                    targetKind = "cash"
                elseif string.find(lm, "brain", 1, true) then
                    targetKind = "brain"
                elseif string.find(lm, "blast", 1, true) then
                    targetKind = "blast"
                elseif string.find(lm, "luck", 1, true) then
                    targetKind = "luck"
                elseif lastAttemptKind and (os.clock() - lastAttemptAt) <= 2.5 then
                    targetKind = lastAttemptKind
                end

                if targetKind then
                    typeRejectUntil[targetKind] = os.clock() + 15
                    activeBoostMsgSeq[targetKind] = activeBoostMsgSeq[targetKind] + 1
                end
            end, "Boosts.Message")
        end

        local function getToolStack(tool)
            if not tool then
                return nil
            end
            return tonumber(tool:GetAttribute("Count"))
                or tonumber(tool:GetAttribute("Amount"))
                or tonumber(tool:GetAttribute("Quantity"))
                or tonumber(tool:GetAttribute("Stack"))
        end

        local function findPotionTool(toolName, pickMode, activeTier)
            local now = os.clock()
            local bestTool, bestTier = nil, nil
            local function scan(c)
                if not c then
                    return
                end
                for _, it in ipairs(c:GetChildren()) do
                    if it:IsA("Tool") and it.Name == toolName and it.Parent then
                        local cd = toolCooldown[it]
                        if not cd or now >= cd then
                            local tier = tonumber(it:GetAttribute("Tier")) or 2
                            if not activeTier or tier >= activeTier then
                                if not bestTool
                                    or (pickMode == "lowest" and tier < bestTier)
                                    or (pickMode == "highest" and tier > bestTier) then
                                    bestTool = it
                                    bestTier = tier
                                end
                            end
                        end
                    end
                end
            end
            scan(LocalPlayer:FindFirstChild("Backpack"))
            scan(LocalPlayer.Character)
            return bestTool, bestTier
        end

        local function activatePotion(tool, kind)
            if not (Rem.ActivateBoost and tool and tool.Parent) then
                return false
            end
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local tempEquipped = false

            if needsEquip[kind] and char and hum and tool.Parent ~= char then
                if State.blastInFlight or State.bossRunActive or State.pendingEventReturn or State.gachaActive then
                    return false
                end
                if hum.Sit then hum.Sit = false end
                if hum.PlatformStand then hum.PlatformStand = false end
                local eqOk = safeCall("Boosts.Equip." .. kind, function()
                    hum:EquipTool(tool)
                end)
                if eqOk then
                    tempEquipped = true
                    task.wait(0.15)
                end
                if not (State.alive and tool and tool.Parent) then
                    return false
                end
            end

            local now = os.clock()
            local seqBefore = activeBoostMsgSeq[kind]
            local qtyBefore = getToolStack(tool)
            toolCooldown[tool] = now + 15
            lastFireTick[kind] = now
            lastAttemptKind = kind
            lastAttemptAt = now

            local ok = safeCall("Boosts.Activate." .. kind, function()
                Rem.ActivateBoost:FireServer(tool)
            end)
            if ok then
                task.delay(0.8, function()
                    if not State.alive then
                        return
                    end
                    local qtyAfter = tool.Parent and getToolStack(tool) or nil
                    local consumed = (not tool.Parent) or (qtyBefore ~= nil and qtyAfter ~= nil and qtyAfter < qtyBefore)
                    if consumed then
                        if kind == "brain" then
                            State.brainPotionsUsed = (State.brainPotionsUsed or 0) + 1
                        elseif kind == "cash" then
                            State.cashPotionsUsed = (State.cashPotionsUsed or 0) + 1
                        elseif kind == "blast" then
                            State.blastPotionsUsed = (State.blastPotionsUsed or 0) + 1
                        elseif kind == "luck" then
                            State.luckPotionsUsed = (State.luckPotionsUsed or 0) + 1
                        end
                    elseif not tempEquipped
                        and activeBoostMsgSeq[kind] == seqBefore
                        and os.clock() >= typeRejectUntil[kind] then
                        needsEquip[kind] = true
                        toolCooldown[tool] = os.clock() + 1.5
                        if kind == "cash" then
                            cashWake = true
                        end
                        if logDiag then
                            logDiag("INFO", "Boosts.EquipFallback", kind .. " potion bleef in Backpack -> equip-fallback ingeschakeld")
                        end
                    end
                    if tempEquipped and cfg.AutoBookTrain and equipBestBookNow
                        and not isBlastFarmingActive()
                        and not State.blastInFlight
                        and not State.bossRunActive
                        and not State.pendingEventReturn
                        and not State.gachaActive then
                        task.delay(0.15, equipBestBookNow)
                    end
                end)
            end
            return ok
        end

        local function watchContainer(cont)
            if not cont or watchedContainers[cont] then
                return
            end
            watchedContainers[cont] = true
            bind(cont.ChildAdded, function(ch)
                if ch and ch:IsA("Tool") and ch.Name == "X2CashPotion" then
                    cashWake = true
                end
            end, "Boosts.ChildAdded")
        end

        watchContainer(LocalPlayer:FindFirstChild("Backpack"))
        if LocalPlayer.Character then
            watchContainer(LocalPlayer.Character)
        end
        bind(LocalPlayer.CharacterAdded, function(char)
            watchContainer(char)
            task.defer(function()
                watchContainer(LocalPlayer:FindFirstChild("Backpack"))
            end)
        end, "Boosts.CharacterAdded")

        task.spawn(function()
            while State.alive do
                local ok, err = pcall(function()
                    if not Rem.ActivateBoost then
                        return
                    end
                    local now = os.clock()
                    local epoch = getServerNow()

                    if cfg.AutoCashPotionAll and now >= typeRejectUntil.cash and (now - lastFireTick.cash) >= 1.2 then
                        local activeCashTier = (boostState.cash > epoch) and boostState.mults.cash or nil
                        local cashTool = findPotionTool("X2CashPotion", "lowest", activeCashTier)
                        if cashTool then
                            cashWake = false
                            activatePotion(cashTool, "cash")
                        end
                    end

                    local evActive = (getActiveEventReason and getActiveEventReason() ~= nil)
                    if evActive and not State.gachaActive then
                        local firedEventPot = false
                        if cfg.AutoBlastPotionInEvent
                            and now >= typeRejectUntil.blast
                            and (now - lastFireTick.blast) >= 5.0
                            and not isBoostActive("blast", epoch) then
                            local blastTool = findPotionTool("X2BlastPotion", "highest", nil)
                            if blastTool then
                                activatePotion(blastTool, "blast")
                                firedEventPot = true
                            end
                        end

                        if (not firedEventPot)
                            and cfg.AutoLuckPotionInEvent
                            and now >= typeRejectUntil.luck
                            and (now - lastFireTick.luck) >= 5.0
                            and not isBoostActive("luck", epoch) then
                            local luckTool = findPotionTool("X2LuckPotion", "highest", nil)
                            if luckTool then
                                activatePotion(luckTool, "luck")
                            end
                        end
                    end

                    if cfg.AutoBrainPotionInZone
                        and State.bonusTrainZoneActive
                        and not isBlastFarmingActive()
                        and not State.blastInFlight
                        and not State.bossRunActive
                        and not State.pendingEventReturn
                        and not State.gachaActive
                        and now >= typeRejectUntil.brain
                        and (now - lastFireTick.brain) >= 3.0 then
                        local brainActive = isBoostActive("brain", epoch)
                        local activeBrainTier = brainActive and boostState.mults.brain or nil
                        local brainTool, brainTier = findPotionTool("X2BrainPotion", "highest", activeBrainTier)
                        if brainTool and (not brainActive or (activeBrainTier and brainTier > activeBrainTier)) then
                            activatePotion(brainTool, "brain")
                        end
                    end
                end)
                if not ok and logDiag then
                    logDiag("ERR", "Boosts.Loop", err)
                end
                if cashWake then
                    cashWake = false
                    task.wait(0.25)
                else
                    task.wait(0.75)
                end
            end
        end)
    end
end