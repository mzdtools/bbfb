-- =====================================================================
--  MzD Hub v4.2 | Base.lua
--  Base Brainrots Auto-Max, safe homeCF fallback & Auto Collect Cash.
-- =====================================================================
return function(ctx)
    local Workspace = ctx.Workspace
    local LocalPlayer = ctx.LocalPlayer
    local cfg = ctx.cfg
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Rem = ctx.Rem
    local Mods = ctx.Mods
    local ownerConns = ctx.ownerConns
    local uiSyncCallbacks = ctx.uiSyncCallbacks
    local bind = ctx.bind
    local logDiag = ctx.logDiag
    local safeCall = ctx.safeCall
    local isPosInBlastZone = ctx.isPosInBlastZone
    local isBlastFarmingActive = ctx.isBlastFarmingActive
    local isChaseOrLocked = ctx.isChaseOrLocked
    local isGachaBusy = ctx.isGachaBusy
    local findSolidFloorY = ctx.findSolidFloorY
    local isSpotClear = ctx.isSpotClear

    -- 4. BASE BRAINROTS AUTO-MAX + AUTO COLLECT CASH
    local collectAllBaseCashNow
    do
        local ownedSlotsByKey = {}
        local dynamicCache = {}
        local brainrotNameCache = {}
        local costCache = {}
        local cachedMaxLvlRebirths = -1
        local collectingCash = false
        local lastAutoCollectTick = 0
        local activeBasesFolder = Workspace:WaitForChild("ActiveBases", 10)

        local function findFloorBelowRoof(x, centerY, z, char)
            for _, maxAbove in ipairs({ 45, 5, 2 }) do
                local y = findSolidFloorY(x, centerY, z, char, maxAbove)
                if y and y <= (centerY + 6) and y >= (centerY - 14) then
                    return y
                end
            end
            return nil
        end

        local function resolveSafeHomeCF(slotModel)
            if not (slotModel and slotModel.Parent) then
                return nil
            end
            local okP, piv = pcall(function()
                return slotModel:GetPivot()
            end)
            if not (okP and typeof(piv) == "CFrame") then
                return nil
            end
            local center = piv.Position
            local char = LocalPlayer.Character
            local offsets = {}
            for _, radius in ipairs({ 5.0, 8.0, 11.0 }) do
                for step = 0, 7 do
                    local ang = (math.pi * 2 / 8) * step
                    table.insert(offsets, Vector3.new(math.cos(ang) * radius, 0, math.sin(ang) * radius))
                end
            end
            table.insert(offsets, Vector3.zero)

            local fallbackCF = nil
            for _, off in ipairs(offsets) do
                local tx = center.X + off.X
                local tz = center.Z + off.Z
                local floorY = findFloorBelowRoof(tx, center.Y, tz, char)
                if floorY then
                    local standPos = Vector3.new(tx, floorY + 3.5, tz)
                    if not isPosInBlastZone(standPos, TUNING.BlastZoneReturnMargin) then
                        if not fallbackCF then
                            fallbackCF = CFrame.new(standPos)
                        end
                        if isSpotClear(standPos, char) then
                            return CFrame.new(standPos)
                        end
                    end
                end
            end
            return fallbackCF
        end

        local function registerSlotModel(model)
            if not (model and model:IsA("Model")) then
                return
            end
            local slotKey = model:GetAttribute("SlotKey")
            if not slotKey then
                return
            end
            if model:GetAttribute("OwnerUserId") == LocalPlayer.UserId then
                ownedSlotsByKey[slotKey] = model
                if not State.homeCF then
                    local safeHome = resolveSafeHomeCF(model)
                    if safeHome then
                        State.homeCF = safeHome
                    end
                end
            elseif ownedSlotsByKey[slotKey] == model then
                ownedSlotsByKey[slotKey] = nil
            end
        end

        local function watchSlotModel(d)
            if not (d and d:IsA("Model") and d:GetAttribute("SlotKey")) then
                return
            end
            registerSlotModel(d)
            if not ownerConns[d] then
                ownerConns[d] = d:GetAttributeChangedSignal("OwnerUserId"):Connect(function()
                    if State.alive then
                        registerSlotModel(d)
                    end
                end)
            end
        end

        if activeBasesFolder then
            for _, d in ipairs(activeBasesFolder:GetDescendants()) do
                if d:IsA("Model") and d:GetAttribute("SlotKey") then
                    watchSlotModel(d)
                end
            end
            bind(activeBasesFolder.DescendantAdded, function(d)
                if d:IsA("Model") then
                    task.defer(function()
                        if State.alive and d.Parent and d:GetAttribute("SlotKey") then
                            watchSlotModel(d)
                        end
                    end)
                end
            end, "Base.DescendantAdded")
            bind(activeBasesFolder.DescendantRemoving, function(d)
                if d:IsA("Model") then
                    if ownerConns[d] then
                        pcall(function()
                            ownerConns[d]:Disconnect()
                        end)
                        ownerConns[d] = nil
                    end
                    local slotKey = d:GetAttribute("SlotKey")
                    if slotKey and ownedSlotsByKey[slotKey] == d then
                        ownedSlotsByKey[slotKey] = nil
                    end
                end
            end, "Base.DescendantRemoving")
        end

        collectAllBaseCashNow = function()
            if not State.alive or not Rem.CollectCash or collectingCash then
                return 0
            end
            collectingCash = true
            local collected = 0
            local ok, err = pcall(function()
                for slotKey, slotModel in pairs(ownedSlotsByKey) do
                    if not State.alive then
                        break
                    end
                    local matchesOwner = slotModel
                        and slotModel.Parent
                        and slotModel:GetAttribute("OwnerUserId") == LocalPlayer.UserId
                    if matchesOwner then
                        local stored = tonumber(slotModel:GetAttribute("CashStored")) or 0
                        if stored > 0 then
                            if safeCall("Base.CollectCash", function()
                                Rem.CollectCash:FireServer(slotKey)
                            end) then
                                collected = collected + 1
                            end
                            task.wait(0.04)
                        end
                    end
                end
            end)
            collectingCash = false
            if not ok then
                ctx.logDiag("ERR", "Base.CollectAll", err)
            end
            if collected > 0 then
                State.cashCollectedCount = (State.cashCollectedCount or 0) + collected
            end
            return collected
        end

        local function getBrainrotMaxLevel()
            if not Mods.BrainrotData then
                return 1
            end
            local rebirths = tonumber(LocalPlayer:GetAttribute("Rebirths")) or 0
            if cachedMaxLvlRebirths ~= rebirths then
                cachedMaxLvlRebirths = rebirths
                local maxLvl = 1
                local ok, res = safeCall("Base.GetMaxLevel", function()
                    return Mods.BrainrotData:GetMaxLevelForRebirths(rebirths)
                end)
                if ok and type(res) == "number" then
                    maxLvl = res
                end
                if LocalPlayer:GetAttribute("GP_MoreUpgrades") == true then
                    maxLvl = maxLvl + 10
                end
                State.maxLvl = maxLvl
            end
            return State.maxLvl
        end

        local function inspectBrainrotMeta(placed, brainrotId)
            if dynamicCache[brainrotId] == nil then
                local isDyn = false
                local dispName = tostring(brainrotId)
                if Mods.BrainrotData then
                    local ok, info = safeCall("Base.GetMeta", function()
                        return Mods.BrainrotData:Get(brainrotId)
                    end)
                    if ok and type(info) == "table" then
                        if info.DisplayName or info.Name then
                            dispName = tostring(info.DisplayName or info.Name)
                        end
                        if Mods.BrainrotData.IsDynamic then
                            local okD, resD = safeCall("Base.IsDynamic", function()
                                return Mods.BrainrotData:IsDynamic(info)
                            end)
                            if okD and resD == true then
                                isDyn = true
                            end
                        end
                    end
                end
                dynamicCache[brainrotId] = isDyn
                brainrotNameCache[brainrotId] = dispName
            end
            local isDyn = dynamicCache[brainrotId] or (placed:GetAttribute("Rarity") == "Dynamic")
            return isDyn, brainrotNameCache[brainrotId] or tostring(brainrotId)
        end

        local function getBrainrotLevelCost(brainrotId, level)
            if not Mods.BrainrotData then
                return math.huge
            end
            local key = tostring(brainrotId) .. ":" .. tostring(level)
            if costCache[key] ~= nil then
                return costCache[key]
            end
            local ok, cost = safeCall("Base.GetLevelUpCost", function()
                return Mods.BrainrotData:GetLevelUpCost(brainrotId, level)
            end)
            if ok and type(cost) == "number" then
                costCache[key] = cost
                return cost
            end
            return math.huge
        end

        task.spawn(function()
            while State.alive do
                if not State.homeCF then
                    for _, slotModel in pairs(ownedSlotsByKey) do
                        local safeHome = resolveSafeHomeCF(slotModel)
                        if safeHome then
                            State.homeCF = safeHome
                            break
                        end
                    end
                end

                local canCollect = cfg.AutoCollectCash
                    and Rem.CollectCash
                    and not isBlastFarmingActive()
                    and not State.blastInFlight
                    and not State.bossRunActive
                    and not State.pendingEventReturn
                    and not isGachaBusy()
                    and not isChaseOrLocked()
                    and not State.trainReturnCF
                    and (os.clock() - lastAutoCollectTick) >= (TUNING.AutoCollectInterval or 15)

                if canCollect then
                    local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                    local nearBase = hrp
                        and State.homeCF
                        and ((hrp.Position - State.homeCF.Position).Magnitude <= (TUNING.AutoCollectMaxDist or 90))
                    if nearBase then
                        lastAutoCollectTick = os.clock()
                        collectAllBaseCashNow()
                    end
                end

                local maxLvl = getBrainrotMaxLevel()
                local totalPlaced = 0
                local totalMaxed = 0
                local cheapestItem = nil
                local cheapestCost = math.huge
                local slotList = {}

                for slotKey, slotModel in pairs(ownedSlotsByKey) do
                    local isOwner = slotModel
                        and slotModel.Parent
                        and slotModel:GetAttribute("OwnerUserId") == LocalPlayer.UserId
                    if isOwner then
                        local placed = slotModel:FindFirstChild("PlacedBrainrot")
                        local brainrotId = placed and placed:GetAttribute("BrainrotId")
                        if placed and brainrotId ~= nil then
                            local isDyn, bName = inspectBrainrotMeta(placed, brainrotId)
                            if not isDyn then
                                totalPlaced = totalPlaced + 1
                                local lvl = tonumber(placed:GetAttribute("Level")) or 1
                                local isMax = (lvl >= maxLvl)
                                if isMax then
                                    totalMaxed = totalMaxed + 1
                                elseif cfg.AutoUpgradeBrainrots and Rem.UpgradeBrainrot and Mods.BrainrotData then
                                    local cost = getBrainrotLevelCost(brainrotId, lvl)
                                    if cost < cheapestCost then
                                        cheapestCost = cost
                                        cheapestItem = slotKey
                                    end
                                end
                                table.insert(slotList, {
                                    sortNum = tonumber(string.match(tostring(slotKey), "%d+")) or 99,
                                    text = string.format("%-15s Lv.%2d/%-2d %s", string.sub(bName, 1, 15), lvl, maxLvl, isMax and "MAX" or ""),
                                })
                            end
                        end
                    end
                end

                table.sort(slotList, function(a, b)
                    return a.sortNum < b.sortNum
                end)

                local lines = {}
                for _, it in ipairs(slotList) do
                    table.insert(lines, it.text)
                end
                if #lines > 0 then
                    State.slotLinesText = table.concat(lines, "\n")
                else
                    State.slotLinesText = "Geen brainrots in base"
                end
                State.placedCount = totalPlaced
                State.maxedCount = totalMaxed

                if cfg.AutoUpgradeBrainrots and totalPlaced > 0 and totalMaxed >= totalPlaced then
                    cfg.AutoUpgradeBrainrots = false
                    if uiSyncCallbacks.AutoUpgradeBrainrots then
                        safeCall("UI.SyncUpgrade", uiSyncCallbacks.AutoUpgradeBrainrots)
                    end
                elseif cfg.AutoUpgradeBrainrots and cheapestItem and Rem.UpgradeBrainrot then
                    local curCash = tonumber(LocalPlayer:GetAttribute("Cash")) or 0
                    if curCash >= cheapestCost then
                        if safeCall("Base.UpgradeBrainrot", function()
                            Rem.UpgradeBrainrot:FireServer(cheapestItem)
                        end) then
                            State.upgrades = State.upgrades + 1
                        end
                        task.wait(0.25)
                    else
                        task.wait(1.0)
                    end
                else
                    task.wait(1.1)
                end
            end
        end)
    end

    ctx.collectAllBaseCashNow = collectAllBaseCashNow
end
