-- =====================================================================
--  MzD Hub v4.2 | System.lua
--  Silent Anti-AFK (with connection restore), Watchdog & Auto Potions.
-- =====================================================================
return function(ctx)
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
    local bind = ctx.bind
    local disableAndTrackConn = ctx.disableAndTrackConn
    local logDiag = ctx.logDiag
    local safeCall = ctx.safeCall
    local writeWatchdog = ctx.writeWatchdog
    local getServerNow = ctx.getServerNow
    local isBossActive = ctx.isBossActive
    local isLuckyOniActive = ctx.isLuckyOniActive
    local isBlastFarmingActive = ctx.isBlastFarmingActive
    local getActiveEventReason = ctx.getActiveEventReason
    local equipBestBookNow = ctx.equipBestBookNow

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
