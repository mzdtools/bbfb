-- =====================================================================
--  MzD Hub v3.8 | Rewards.lua
--  Auto Wheel Spin (Golden + 10/10 cap), Playtime/Daily Rewards,
--  Exact Lucky Oni Auto-Roll (InvokeServer + Jackpot Done),
--  Silent Anti-AFK & Watchdog.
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

    -- ==========================================
    -- 8. AUTO WHEEL SPIN (SMART GOLDEN + 10/10 CAP-PROTECT, NO TP)
    -- ==========================================
    do
        local goldenAttr = (Mods.WheelConfig and Mods.WheelConfig.GoldenAttribute) or "WheelGolden"
        local spinDone, spinSucceeded, awaitingSpin, spinSawActive = false, false, false, false
        local spinsBeforeSpin, lastDuration, lastSyncTick = 0, 1.5, 0
        local wheelNextAt = nil

        local function isWheelDenied(deniedVal)
            return deniedVal ~= nil and deniedVal ~= false and deniedVal ~= ""
        end

        local function checkGoldenActive()
            if ReplicatedStorage:GetAttribute(goldenAttr) == true then return true end
            if Mods.WheelConfig and Mods.WheelConfig.GoldenActive then
                local ok, res = safeCall("Wheel.GoldenActive", Mods.WheelConfig.GoldenActive)
                if ok and res == true then return true end
            end
            return false
        end

        local function applyWheelState(s)
            if type(s) ~= "table" then return end
            State.wheelSpins = tonumber(s.spins) or 0
            State.wheelFreeHeld = tonumber(s.freeHeld) or 0
            State.wheelMaxFree = tonumber(s.maxFree) or ((Mods.WheelConfig and Mods.WheelConfig.MaxFree) or 10)
            local tl = tonumber(s.timeLeft)
            State.wheelTimeLeft = tl
            wheelNextAt = tl and (os.clock() + math.max(0, tl)) or nil
            State.wheelSpinning = (s.spinning == true)
            if awaitingSpin and isWheelDenied(s.denied) then
                spinDone = true; spinSucceeded = false; awaitingSpin = false; spinSawActive = false
                State.wheelStatus = "Spin geweigerd (" .. tostring(s.denied) .. ")"
                if logDiag then logDiag("WARN", "Wheel", "Spin denied: " .. tostring(s.denied)) end
            end
        end

        local function syncWheelState()
            if not Rem.GetWheelState then return end
            lastSyncTick = os.clock()
            local ok, s = safeCall("Wheel.GetState", function() return Rem.GetWheelState:InvokeServer() end)
            if ok and type(s) == "table" then applyWheelState(s) end
        end

        local function doOneFastSpin()
            if not Rem.WheelRequestSpin then return false end
            spinsBeforeSpin = tonumber(State.wheelSpins) or 0
            spinDone = false; spinSucceeded = false; spinSawActive = false; awaitingSpin = true; lastDuration = 1.5
            local fired = safeCall("Wheel.RequestSpin", function() Rem.WheelRequestSpin:FireServer(true) end)
            if not fired then awaitingSpin = false; spinSawActive = false; return false end
            local t0 = os.clock()
            while State.alive and not spinDone and (os.clock() - t0) < math.max(TUNING.WheelSpinTimeoutBase, lastDuration + 2.5) do
                task.wait(0.1)
            end
            awaitingSpin = false; spinSawActive = false
            if spinSucceeded then State.wheelTotalSpins += 1 end
            task.wait(0.2)
            return spinSucceeded
        end

        if Rem.WheelUpdated and Rem.WheelUpdated:IsA("RemoteEvent") then
            bind(Rem.WheelUpdated.OnClientEvent, function(s)
                applyWheelState(s)
                if type(s) == "table" and awaitingSpin and not isWheelDenied(s.denied) then
                    if s.spinning == true then spinSawActive = true
                    elseif s.spinning == false then
                        local curSpins = tonumber(s.spins)
                        if spinSawActive or (curSpins ~= nil and curSpins < spinsBeforeSpin) then
                            spinDone = true; spinSucceeded = true; awaitingSpin = false; spinSawActive = false
                        end
                    end
                end
            end, "Wheel.Updated")
        end
        if Rem.WheelSpinResult and Rem.WheelSpinResult:IsA("RemoteEvent") then
            bind(Rem.WheelSpinResult.OnClientEvent, function(data)
                if type(data) == "table" then lastDuration = tonumber(data.duration) or 1.5 end
                if awaitingSpin then spinSawActive = true end
            end, "Wheel.SpinResult")
        end
        if Rem.WheelSpinGranted and Rem.WheelSpinGranted:IsA("RemoteEvent") then
            bind(Rem.WheelSpinGranted.OnClientEvent, function(data)
                if awaitingSpin and type(data) == "table" and data.reward ~= nil then
                    spinDone = true; spinSucceeded = true; awaitingSpin = false; spinSawActive = false
                elseif not awaitingSpin and Rem.GetWheelState then
                    task.spawn(syncWheelState)
                end
            end, "Wheel.SpinGranted")
        end
        bind(ReplicatedStorage:GetAttributeChangedSignal(goldenAttr), function()
            State.wheelGoldenActive = checkGoldenActive()
        end, "Wheel.GoldenChanged")
        State.wheelGoldenActive = checkGoldenActive()
        if Rem.GetWheelState then task.spawn(syncWheelState) end

        task.spawn(function()
            while State.alive do
                local ok, err = pcall(function()
                    local golden = checkGoldenActive(); State.wheelGoldenActive = golden
                    if Rem.WheelRequestSpin and Rem.GetWheelState then
                        if cfg.AutoWheel and (os.clock() - lastSyncTick) >= TUNING.WheelSyncInterval then
                            syncWheelState()
                        end
                        if wheelNextAt then State.wheelTimeLeft = math.max(0, wheelNextAt - os.clock()) end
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
                                        if not okSpin then task.wait(1.0) end
                                    else task.wait(0.15) end
                                end
                            elseif (not cfg.WheelSaveForGolden) and curSpins > 0 and not State.wheelSpinning then
                                State.wheelStatus = "Direct draaien"
                                doOneFastSpin(); syncWheelState()
                            elseif cfg.WheelSaveForGolden and (not golden) and curSpins > 0 and not State.wheelSpinning then
                                local atCap = (maxFree > 0 and freeHeld >= maxFree)
                                    or (maxFree > 0 and freeHeld >= (maxFree - 1) and tl ~= nil and tl <= TUNING.WheelCapWarnSec)
                                if atCap then State.wheelStatus = "Cap-protect (1 spin)"; doOneFastSpin(); syncWheelState()
                                else State.wheelStatus = "Sparen voor Golden" end
                            else
                                State.wheelStatus = golden and "Golden actief (0 spins)" or (cfg.WheelSaveForGolden and "Sparen voor Golden" or "Wachten op spin")
                            end
                        else State.wheelStatus = "Uit" end
                    else State.wheelStatus = "Geen Wheel remotes" end
                end)
                if not ok and logDiag then logDiag("ERR", "Wheel.Loop", err) end
                task.wait(1)
            end
        end)
    end

    -- ==========================================
    -- 9. AUTO CLAIM PLAYTIME / DAILY + EXACT LUCKY ONI AUTO-ROLL
    -- ==========================================
    do
        local function fireOrInvoke(tag, rem, ...)
            if not rem then return false, nil end
            local args = { ... }
            return safeCall(tag, function()
                if rem:IsA("RemoteEvent") then rem:FireServer(table.unpack(args))
                elseif rem:IsA("RemoteFunction") then return rem:InvokeServer(table.unpack(args)) end
            end)
        end
        if Rem.ShowReward and Rem.ShowReward:IsA("RemoteEvent") then
            bind(Rem.ShowReward.OnClientEvent, function() State.rewardsClaimed += 1 end, "Rewards.ShowReward")
        end

        local lastDailyTry, ptAttempted = 0, {}
        task.spawn(function()
            task.wait(4)
            while State.alive do
                local ok, err = pcall(function()
                    if cfg.AutoClaimRewards then
                        local now = os.clock()
                        if Rem.ClaimDaily and (lastDailyTry == 0 or (now - lastDailyTry) >= TUNING.DailyCheckInterval) then
                            lastDailyTry = now; fireOrInvoke("Rewards.ClaimDaily", Rem.ClaimDaily)
                        end
                        if Rem.ClaimPlaytime then
                            local elapsed = os.time() - State.startTime
                            for idx, sec in ipairs(TUNING.PlaytimeThresholds) do
                                if elapsed >= sec and (not ptAttempted[idx] or (now - ptAttempted[idx]) > 300) then
                                    ptAttempted[idx] = now; fireOrInvoke("Rewards.ClaimPlaytime", Rem.ClaimPlaytime, idx); task.wait(0.15)
                                end
                            end
                        end
                    end
                end)
                if not ok and logDiag then logDiag("ERR", "Rewards.ClaimLoop", err) end
                task.wait(TUNING.RewardCheckInterval)
            end
        end)

        -- Exacte Lucky Oni Roll (uit LuckyOniController):
        --   Rem.OniRoll:InvokeServer() -> { reels = {...}, outcome = "SixSeven"|"Apple"|"Banana"|"Grape"|"", amount = n }
        --   Bij outcome == "SixSeven" (of openstaande LuckyOniPrize): Rem.OniDone:FireServer()
        local lastDoneTick = 0
        task.spawn(function()
            while State.alive do
                local waitSec = 0.8
                local ok, err = pcall(function()
                    if not (cfg.AutoOniRoll and Rem.OniRoll) then return end

                    -- 1) Openstaande jackpot-prijs altijd netjes afronden via OniDone
                    local pendingPrize = LocalPlayer:GetAttribute("LuckyOniPrize")
                    local inCine = LocalPlayer:GetAttribute("LuckyOniCinematic") == true
                    if pendingPrize ~= nil and pendingPrize ~= "" and not inCine and Rem.OniDone then
                        if (os.clock() - lastDoneTick) >= 2.0 then
                            lastDoneTick = os.clock()
                            fireOrInvoke("Oni.DonePending", Rem.OniDone)
                            if logDiag then logDiag("INFO", "Oni.Done", "Pending prize afgerond: " .. tostring(pendingPrize)) end
                        end
                        waitSec = 0.6
                        return
                    end

                    -- 2) Direct rollen zolang LuckyOniRolls > 0 (0.45s tempo, blijft onder 1.5s game auto-roll)
                    local rolls = tonumber(LocalPlayer:GetAttribute("LuckyOniRolls")) or 0
                    if rolls > 0 and not inCine then
                        local okR, res = fireOrInvoke("Oni.Roll", Rem.OniRoll)
                        if okR and type(res) == "table" and type(res.reels) == "table" then
                            State.oniRollsDone = (State.oniRollsDone or 0) + 1
                            local outcome = (type(res.outcome) == "string" and res.outcome ~= "") and res.outcome or nil
                            if outcome == "SixSeven" then
                                task.wait(0.15)
                                if State.alive and Rem.OniDone then
                                    lastDoneTick = os.clock()
                                    fireOrInvoke("Oni.DoneJackpot", Rem.OniDone)
                                end
                                if logDiag then logDiag("INFO", "Oni.Jackpot", "JACKPOT! Lucky Oni gewonnen en geclaimd!") end
                            elseif outcome then
                                if logDiag then
                                    logDiag("INFO", "Oni.Win", outcome .. " (amt=" .. tostring(res.amount) .. ")")
                                end
                            end
                            waitSec = 0.45
                        else
                            -- Server gaf nil / busy terug -> rustig wachten
                            waitSec = 2.0
                        end
                    end
                end)
                if not ok and logDiag then logDiag("ERR", "Rewards.OniRollLoop", err) end
                task.wait(waitSec)
            end
        end)
    end

    -- ==========================================
    -- 10. SILENT ANTI-AFK & WATCHDOG
    -- ==========================================
    do
        if getconnections then
            safeCall("AntiAFK.WindowFocusReleased", function()
                for _, c in pairs(getconnections(UserInputService.WindowFocusReleased)) do disableAndTrackConn(c) end
            end)
        end

        local function pulseAntiAfk()
            if not State.alive or not cfg.AntiAFK then return end
            local okVU = pcall(function() VirtualUser:CaptureController(); VirtualUser:ClickButton2(Vector2.new()) end)
            if not okVU then
                task.spawn(function()
                    safeCall("AntiAFK.VIMFallback", function()
                        VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Unknown, false, game)
                        task.wait(0.05)
                        if State.alive then VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Unknown, false, game) end
                    end)
                end)
            end
        end

        bind(LocalPlayer.Idled, pulseAntiAfk, "AntiAFK.Idled")
        bind(GuiService.ErrorMessageChanged, function(msg)
            if msg and msg ~= "" then State.isKicked = true; writeWatchdog("KICK") end
        end, "Watchdog.ErrorMessage")
        if GuiService:GetErrorMessage() ~= "" then State.isKicked = true; writeWatchdog("KICK") end

        task.spawn(function()
            safeCall("Watchdog.ErrorPromptHook", function()
                local pg = CoreGui:FindFirstChild("RobloxPromptGui") or CoreGui:WaitForChild("RobloxPromptGui", 10)
                local ov = pg and pg:FindFirstChild("promptOverlay")
                if ov and State.alive then
                    if ov:FindFirstChild("ErrorPrompt") then State.isKicked = true; writeWatchdog("KICK") end
                    bind(ov.ChildAdded, function(ch)
                        if ch.Name == "ErrorPrompt" then State.isKicked = true; writeWatchdog("KICK") end
                    end, "Watchdog.ErrorPrompt")
                end
            end)
        end)

        task.spawn(function()
            while State.alive do
                task.wait(TUNING.WatchdogInterval)
                local ok, err = pcall(function() if State.alive and not State.isKicked then writeWatchdog(os.time()) end end)
                if not ok and logDiag then logDiag("ERR", "Watchdog.Tick", err) end
            end
        end)

        task.spawn(function()
            while State.alive do
                task.wait(TUNING.AntiAfkInterval)
                local ok, err = pcall(function() if State.alive and cfg.AntiAFK then pulseAntiAfk() end end)
                if not ok and logDiag then logDiag("ERR", "AntiAFK.Tick", err) end
            end
        end)
    end
end