-- =====================================================================
--  MzD Hub v4.2 | Rewards.lua
--  Auto Wheel Spin, Playtime/Daily/FreePipi/Offline/ComeBack/FreeBrainrot,
--  Exact Lucky Oni Roll, BossCase & Volcano Upgrades.
-- =====================================================================
return function(ctx)
    local ReplicatedStorage = ctx.ReplicatedStorage
    local LocalPlayer = ctx.LocalPlayer
    local cfg = ctx.cfg
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Rem = ctx.Rem
    local Mods = ctx.Mods
    local bind = ctx.bind
    local logDiag = ctx.logDiag
    local safeCall = ctx.safeCall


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
        local ptState = {
            elapsed = 0,
            syncedAt = nil,
            claimed = {},
            cycleStart = nil,
        }
        local dailyState = {
            synced = false,
            canClaim = false,
        }
        local freeBrainrotClaimed = true
        local freeBrainrotTried = false

        if Rem.PlaytimeSync and Rem.PlaytimeSync:IsA("RemoteEvent") then
            bind(Rem.PlaytimeSync.OnClientEvent, function(p)
                if type(p) ~= "table" then
                    return
                end
                if p.cycleStart ~= nil and p.cycleStart ~= ptState.cycleStart then
                    ptState.cycleStart = p.cycleStart
                    table.clear(ptAttempted)
                end
                local newClaimed = {}
                if type(p.claimed) == "table" then
                    for k, v in pairs(p.claimed) do
                        if v then
                            newClaimed[tonumber(k) or k] = true
                        end
                    end
                end
                ptState.claimed = newClaimed
                if type(p.elapsed) == "number" and p.elapsed >= 0 then
                    ptState.elapsed = p.elapsed
                    ptState.syncedAt = os.clock()
                end
            end, "Rewards.PlaytimeSync")
        end

        if Rem.DailySync and Rem.DailySync:IsA("RemoteEvent") then
            bind(Rem.DailySync.OnClientEvent, function(p)
                if type(p) ~= "table" then
                    return
                end
                dailyState.synced = true
                dailyState.canClaim = (p.canClaim == true)
                if cfg.AutoClaimRewards and dailyState.canClaim and Rem.ClaimDaily then
                    local now = os.clock()
                    if lastDailyTry == 0 or (now - lastDailyTry) >= 10 then
                        lastDailyTry = now
                        fireOrInvoke("Rewards.ClaimDaily", Rem.ClaimDaily)
                    end
                end
            end, "Rewards.DailySync")
        end

        if Rem.FreeBrainrotState and Rem.FreeBrainrotState:IsA("RemoteEvent") then
            bind(Rem.FreeBrainrotState.OnClientEvent, function(alreadyClaimed)
                freeBrainrotClaimed = (alreadyClaimed == true)
                if not freeBrainrotClaimed and cfg.AutoClaimRewards and not freeBrainrotTried and Rem.ClaimFreeBrainrot then
                    freeBrainrotTried = true
                    task.delay(1.0, function()
                        if State.alive and not freeBrainrotClaimed and fireOrInvoke("Rewards.FreeBrainrot", Rem.ClaimFreeBrainrot) then
                            State.rewardsClaimed = State.rewardsClaimed + 1
                            if logDiag then
                                logDiag("INFO", "Rewards.FreeBrainrot", "ClaimFreeBrainrot fired")
                            end
                        end
                    end)
                end
            end, "Rewards.FreeBrainrotState")
        end

        task.spawn(function()
            task.wait(4)
            while State.alive do
                local ok, err = pcall(function()
                    if cfg.AutoClaimRewards then
                        local now = os.clock()
                        if Rem.ClaimDaily then
                            local shouldDaily = false
                            if dailyState.synced then
                                shouldDaily = dailyState.canClaim and (lastDailyTry == 0 or (now - lastDailyTry) >= 60)
                            else
                                shouldDaily = (lastDailyTry == 0 or (now - lastDailyTry) >= TUNING.DailyCheckInterval)
                            end
                            if shouldDaily then
                                lastDailyTry = now
                                fireOrInvoke("Rewards.ClaimDaily", Rem.ClaimDaily)
                            end
                        end
                        if Rem.ClaimPlaytime then
                            local elapsed = ptState.syncedAt and (ptState.elapsed + (now - ptState.syncedAt)) or (os.time() - State.startTime)
                            for idx, sec in ipairs(TUNING.PlaytimeThresholds) do
                                if not ptState.claimed[idx] and elapsed >= sec and (not ptAttempted[idx] or (now - ptAttempted[idx]) > 300) then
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
                        if Rem.ClaimFreeBrainrot and not freeBrainrotClaimed and not freeBrainrotTried then
                            freeBrainrotTried = true
                            if fireOrInvoke("Rewards.FreeBrainrot", Rem.ClaimFreeBrainrot) then
                                State.rewardsClaimed = State.rewardsClaimed + 1
                                if logDiag then
                                    logDiag("INFO", "Rewards.FreeBrainrot", "ClaimFreeBrainrot fired")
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

end
