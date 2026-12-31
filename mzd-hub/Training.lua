-- =====================================================================
--  MzD Hub v4.2 | Training.lua
--  Book Training (BookShopClient/BookConfig match), Bonus TrainingZone TP,
--  Auto Rebirth, Base Auto-Max & Auto Collect Base Cash (Gacha & Chase-aware).
-- =====================================================================
return function(ctx)
    local HttpService = game:GetService("HttpService")
    local Workspace = ctx.Workspace
    local LocalPlayer = ctx.LocalPlayer
    local PlayerGui = ctx.PlayerGui
    local cfg = ctx.cfg
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Rem = ctx.Rem
    local Mods = ctx.Mods
    local ownerConns = ctx.ownerConns
    local uiSyncCallbacks = ctx.uiSyncCallbacks
    local bind = ctx.bind
    local safeCall = ctx.safeCall
    local getRayParams = ctx.getRayParams
    local getOverlapParams = ctx.getOverlapParams
    local getBlastPart = ctx.getBlastPart
    local isPosInBlastZone = ctx.isPosInBlastZone
    local isPlayerInBlastZone = ctx.isPlayerInBlastZone
    local getActiveEventReason = ctx.getActiveEventReason
    local isBlastFarmingActive = ctx.isBlastFarmingActive

    local function isChaseOrLocked()
        if LocalPlayer:GetAttribute("InChase") == true or LocalPlayer:GetAttribute("InventoryLocked") == true then
            return true
        end
        local cs = Mods.ChaseState
        if cs and (cs.state == "spawning" or cs.state == "chasing" or cs.state == "ending") and not cs.reachedSafe then
            return true
        end
        return false
    end

    local floorIgnoreBuf = {}
    local function findSolidFloorY(x, startY, z, char, maxAbove)
        table.clear(floorIgnoreBuf)
        if char then
            table.insert(floorIgnoreBuf, char)
        end
        local above = maxAbove or 45
        local curY = startY + above
        local bottomY = startY - 75
        for _ = 1, 8 do
            local dist = curY - bottomY
            if dist <= 0 then
                break
            end
            local params = getRayParams(floorIgnoreBuf)
            local hit = Workspace:Raycast(Vector3.new(x, curY, z), Vector3.new(0, -dist, 0), params)
            if not hit then
                break
            end
            if hit.Instance and hit.Instance.CanCollide then
                return hit.Position.Y
            end
            table.insert(floorIgnoreBuf, hit.Instance)
            curY = hit.Position.Y - 0.05
        end
        return nil
    end

    local function isSpotClear(pos, char)
        local params = getOverlapParams(char)
        local boxSize = Vector3.new(2.6, 4.5, 2.6)
        for _, p in ipairs(Workspace:GetPartBoundsInBox(CFrame.new(pos), boxSize, params)) do
            if p:IsA("BasePart") and p.CanCollide then
                return false
            end
        end
        return true
    end

    -- 1. BOOK TRAINING (exact match met BookShopClient / BookConfig)
    local equipBestBookNow, isHoldingBook, invalidateBookSync
    do
        local catalogBooks = nil
        local failedBookTry = {}
        local lastBookBuyTick = 0
        local cachedX2Btn = nil
        local lastX2Claim = 0
        local lastEquipAttemptTick = 0
        local equipRetryCount = 0
        local lastEquipBookKey = nil
        local lastShopEquipTick = 0
        local lastShopEquipId = nil
        local lastRemoteSyncTick = 0
        local lastRemoteSyncBook = nil
        local lastRemoteSyncChar = nil
        local lastZoneExitPulseTick = 0
        local sawStaleZone = false
        local EQUIP_MIN_COOLDOWN = 4.0
        local REMOTE_SYNC_COOLDOWN = 12.0

        invalidateBookSync = function(keepRemoteIfSame)
            if not keepRemoteIfSame then
                State.lastSyncedBook = nil
                lastRemoteSyncBook = nil
                lastRemoteSyncChar = nil
                lastShopEquipId = nil
            end
            equipRetryCount = 0
            lastEquipAttemptTick = 0
            lastShopEquipTick = 0
        end

        local function getBookData(bookId)
            if not (bookId and Mods.BookConfig) then
                return nil
            end
            local ok, data = pcall(function()
                if Mods.BookConfig.Get then
                    return Mods.BookConfig:Get(bookId)
                elseif type(Mods.BookConfig) == "table" then
                    return Mods.BookConfig[bookId]
                end
                return nil
            end)
            if ok and type(data) == "table" then
                return data
            end
            return nil
        end

        local function scoreBookData(data, orderIdx)
            if type(data) ~= "table" then
                return 0, 0, 0, orderIdx or 0
            end
            local bpSec = tonumber(data.BrainPowerPerSec) or 0
            local iq = tonumber(data.IQ) or 0
            local cost = tonumber(data.Cost) or 0
            local primary = bpSec > 0 and bpSec or (iq > 0 and iq or (cost > 0 and cost or (orderIdx or 0)))
            return primary, iq, cost, orderIdx or 0
        end

        local function isBetterBook(a, b)
            if not b then
                return true
            end
            if a.score ~= b.score then return a.score > b.score end
            if a.iq ~= b.iq then return a.iq > b.iq end
            if a.cost ~= b.cost then return a.cost > b.cost end
            return a.orderIdx > b.orderIdx
        end

        local function makeEntry(bookId, data, orderIdx)
            local score, iq, cost, idx = scoreBookData(data, orderIdx)
            if score == 0 then
                score = tonumber(string.match(tostring(bookId), "%d+")) or 0
            end
            local retired = (type(data) == "table" and data.Retired == true)
            local robuxProd = type(data) == "table" and (tonumber(data.RobuxProductId) or 0) or 0
            local isRobuxOnly = (type(data) == "table" and (data.IsRobux == true or data.RobuxOnly == true))
                or (bookId == "ExclusiveGemBook")
                or (cost <= 0 and robuxProd > 0)
            local reqRb = type(data) == "table" and (tonumber(data.RequiredRebirths) or tonumber(data.Rebirths) or tonumber(data.RebirthReq) or 0) or 0
            return {
                id = tostring(bookId),
                score = score,
                iq = iq,
                cost = cost,
                orderIdx = idx,
                reqRb = reqRb,
                buyable = (not retired) and (not isRobuxOnly) and (cost >= 0),
            }
        end

        local function getCatalogBooks()
            if catalogBooks and #catalogBooks > 0 then
                return catalogBooks
            end
            if not Mods.BookConfig then
                return {}
            end
            local list = {}
            local seen = {}
            safeCall("Training.BookCatalog", function()
                local order = nil
                if Mods.BookConfig.GetShopOrder then
                    order = Mods.BookConfig:GetShopOrder()
                end
                if type(order) == "table" and #order > 0 then
                    for idx, bookId in ipairs(order) do
                        local idStr = tostring(bookId)
                        local info = getBookData(bookId)
                        if info and not seen[idStr] then
                            seen[idStr] = true
                            table.insert(list, makeEntry(idStr, info, idx))
                        end
                    end
                elseif type(Mods.BookConfig) == "table" then
                    for id, info in pairs(Mods.BookConfig) do
                        if type(info) == "table" and (info.BrainPowerPerSec ~= nil or info.Cost ~= nil) then
                            local idStr = tostring(id)
                            if not seen[idStr] then
                                seen[idStr] = true
                                table.insert(list, makeEntry(idStr, info, 0))
                            end
                        end
                    end
                end
            end)
            table.sort(list, isBetterBook)
            if #list > 0 then
                catalogBooks = list
            end
            return list
        end

        local lastOwnedJson = nil
        local cachedOwnedFromAttr = {}

        local function getOwnedBookSet()
            local owned = {}
            local equippedAttr = LocalPlayer:GetAttribute("EquippedBook")
            if type(equippedAttr) == "string" and equippedAttr ~= "" then
                owned[equippedAttr] = true
            end
            local rawOwned = LocalPlayer:GetAttribute("OwnedBooks")
            if type(rawOwned) == "string" and rawOwned ~= "" then
                if rawOwned ~= lastOwnedJson then
                    lastOwnedJson = rawOwned
                    table.clear(cachedOwnedFromAttr)
                    local ok, arr = pcall(function()
                        return HttpService:JSONDecode(rawOwned)
                    end)
                    if ok and type(arr) == "table" then
                        for _, id in ipairs(arr) do
                            if type(id) == "string" and id ~= "" then
                                cachedOwnedFromAttr[id] = true
                            end
                        end
                    end
                end
                for id in pairs(cachedOwnedFromAttr) do
                    owned[id] = true
                end
            else
                lastOwnedJson = rawOwned
                table.clear(cachedOwnedFromAttr)
            end
            local function mark(c)
                if not c then
                    return
                end
                for _, it in ipairs(c:GetChildren()) do
                    if it:IsA("Tool") and it:GetAttribute("IsBookTool") then
                        local bid = it:GetAttribute("BookId") or it.Name
                        owned[tostring(bid)] = true
                    end
                end
            end
            mark(LocalPlayer.Character)
            mark(LocalPlayer:FindFirstChild("Backpack"))
            return owned
        end

        local function findBookToolById(targetId)
            local char = LocalPlayer.Character
            local bp = LocalPlayer:FindFirstChild("Backpack")
            local function findIn(c)
                if not c then
                    return nil
                end
                for _, it in ipairs(c:GetChildren()) do
                    if it:IsA("Tool") and it:GetAttribute("IsBookTool") then
                        if tostring(it:GetAttribute("BookId") or it.Name) == targetId then
                            return it
                        end
                    end
                end
                return nil
            end
            return findIn(char) or findIn(bp)
        end

        local function findBestOwnedEntry(ownedSet)
            local best = nil
            local checked = {}
            for _, entry in ipairs(getCatalogBooks()) do
                checked[entry.id] = true
                if ownedSet[entry.id] and isBetterBook(entry, best) then
                    best = entry
                end
            end
            for idStr in pairs(ownedSet) do
                if not checked[idStr] then
                    local info = getBookData(idStr)
                    local entry = makeEntry(idStr, info, 0)
                    if isBetterBook(entry, best) then
                        best = entry
                    end
                end
            end
            return best
        end

        isHoldingBook = function()
            local char = LocalPlayer.Character
            if not char then
                return false
            end
            for _, item in ipairs(char:GetChildren()) do
                if item:IsA("Tool") and item:GetAttribute("IsBookTool") == true then
                    return true
                end
            end
            return false
        end

        equipBestBookNow = function()
            if not (State.alive and cfg.AutoBookTrain) then
                return
            end
            if isBlastFarmingActive() or State.blastInFlight or State.bossRunActive or State.pendingEventReturn or State.gachaActive or isChaseOrLocked() then
                equipRetryCount = 0
                lastEquipAttemptTick = 0
                return
            end
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            if not (char and hum and hum.Health > 0 and hrp) then
                return
            end
            if isPosInBlastZone(hrp.Position, TUNING.BlastZoneReturnMargin) then
                equipRetryCount = 0
                lastEquipAttemptTick = 0
                return
            end
            if not State.trainReturnCF and (not State.homeCF or (hrp.Position - State.homeCF.Position).Magnitude <= 90) then
                State.lastTrainCF = CFrame.new(hrp.Position)
            end

            local now = os.clock()
            local attrInZone = (LocalPlayer:GetAttribute("InBlastZone") == true)
            if attrInZone then
                sawStaleZone = true
                local bp = getBlastPart()
                if bp and firetouchinterest and (now - lastZoneExitPulseTick) >= 3.0 then
                    lastZoneExitPulseTick = now
                    safeCall("Training.ClearZoneAttr", firetouchinterest, hrp, bp, 1)
                end
                ctx.logDiag("WARN", "Training.StaleZoneAttr", "InBlastZone=true while physically outside BlastZone")
            elseif sawStaleZone then
                sawStaleZone = false
                equipRetryCount = 0
                lastEquipAttemptTick = 0
            end

            local ownedSet = getOwnedBookSet()
            local bestEntry = findBestOwnedEntry(ownedSet)
            if not bestEntry then
                State.bestBook = "Geen boek"
                return
            end
            local bookKey = bestEntry.id
            State.bestBook = bookKey

            local equippedAttr = LocalPlayer:GetAttribute("EquippedBook")
            if Rem.ShopEquipBook and equippedAttr ~= bookKey then
                if lastShopEquipId ~= bookKey or (now - lastShopEquipTick) >= EQUIP_MIN_COOLDOWN then
                    lastShopEquipId = bookKey
                    lastShopEquipTick = now
                    safeCall("Training.ShopEquipBook", function()
                        Rem.ShopEquipBook:FireServer(bookKey)
                    end)
                    return
                end
            end

            local bestTool = findBookToolById(bookKey)
            if not bestTool then
                return
            end

            if lastEquipBookKey ~= bookKey then
                lastEquipBookKey = bookKey
                equipRetryCount = 0
                lastEquipAttemptTick = 0
            end

            if bestTool.Parent ~= char then
                local waitGap = EQUIP_MIN_COOLDOWN
                if equipRetryCount > 0 then
                    waitGap = math.max(EQUIP_MIN_COOLDOWN, math.min(20, 4 * (2 ^ (equipRetryCount - 1))))
                end
                if (now - lastEquipAttemptTick) < waitGap then
                    return
                end
                lastEquipAttemptTick = now
                equipRetryCount = math.min(equipRetryCount + 1, 8)
                if hum.Sit then
                    hum.Sit = false
                end
                if hum.PlatformStand then
                    hum.PlatformStand = false
                end
                safeCall("Training.EquipTool", function()
                    hum:EquipTool(bestTool)
                end)
                return
            end

            equipRetryCount = 0
            if State.lastSyncedBook ~= bookKey then
                local sameBook = (lastRemoteSyncBook == bookKey and lastRemoteSyncChar == char)
                if sameBook and (now - lastRemoteSyncTick) < REMOTE_SYNC_COOLDOWN then
                    return
                end
                State.lastSyncedBook = bookKey
                lastRemoteSyncBook = bookKey
                lastRemoteSyncChar = char
                lastRemoteSyncTick = now
                if Rem.TrainEquipBook then
                    safeCall("Training.TrainEquipBook", function()
                        Rem.TrainEquipBook:FireServer(bookKey)
                    end)
                elseif Rem.ShopEquipBook then
                    safeCall("Training.ShopEquipBook", function()
                        Rem.ShopEquipBook:FireServer(bookKey)
                    end)
                end
            end
        end

        local function tryAutoBuyBestBook()
            if not (State.alive and cfg.AutoBookTrain and Rem.BuyBook) then
                return
            end
            if (os.clock() - lastBookBuyTick) < 2.5 then
                return
            end
            local list = getCatalogBooks()
            if #list == 0 then
                return
            end
            local ownedSet = getOwnedBookSet()
            local bestOwned = findBestOwnedEntry(ownedSet)
            local curRb = tonumber(LocalPlayer:GetAttribute("Rebirths")) or 0
            local cash = tonumber(LocalPlayer:GetAttribute("Cash")) or 0

            for _, book in ipairs(list) do
                if book.buyable and not ownedSet[book.id] and isBetterBook(book, bestOwned) and curRb >= book.reqRb then
                    if cash >= book.cost and (not failedBookTry[book.id] or (os.clock() - failedBookTry[book.id]) > 8) then
                        lastBookBuyTick = os.clock()
                        failedBookTry[book.id] = os.clock()
                        if safeCall("Training.BuyBook", function()
                            if Rem.BuyBook:IsA("RemoteFunction") then
                                return Rem.BuyBook:InvokeServer(book.id)
                            else
                                Rem.BuyBook:FireServer(book.id)
                            end
                        end) then
                            task.delay(0.5, equipBestBookNow)
                        end
                        return
                    end
                end
            end
        end

        bind(LocalPlayer:GetAttributeChangedSignal("OwnedBooks"), function()
            invalidateBookSync(false)
            if cfg.AutoBookTrain and not State.pendingEventReturn and not State.gachaActive and not isChaseOrLocked() then
                task.delay(0.25, equipBestBookNow)
            end
        end, "Training.OwnedBooksChanged")

        bind(LocalPlayer:GetAttributeChangedSignal("InventoryLocked"), function()
            if LocalPlayer:GetAttribute("InventoryLocked") ~= true then
                invalidateBookSync(false)
                if cfg.AutoBookTrain and not isBlastFarmingActive() and not State.blastInFlight and not State.bossRunActive and not State.pendingEventReturn and not State.gachaActive and not isChaseOrLocked() then
                    task.delay(0.25, equipBestBookNow)
                end
            end
        end, "Training.InvLockChanged")

        bind(LocalPlayer:GetAttributeChangedSignal("InChase"), function()
            if LocalPlayer:GetAttribute("InChase") ~= true then
                invalidateBookSync(false)
                if cfg.AutoBookTrain and not isBlastFarmingActive() and not State.blastInFlight and not State.bossRunActive and not State.pendingEventReturn and not State.gachaActive and not isChaseOrLocked() then
                    task.delay(0.25, equipBestBookNow)
                end
            end
        end, "Training.InChaseChanged")

        if Rem.BookShopResult and Rem.BookShopResult:IsA("RemoteEvent") then
            bind(Rem.BookShopResult.OnClientEvent, function(ok)
                if ok then
                    State.booksBought = State.booksBought + 1
                    invalidateBookSync(false)
                    if cfg.AutoBookTrain and not State.pendingEventReturn and not State.gachaActive and not isChaseOrLocked() then
                        task.delay(0.35, equipBestBookNow)
                    end
                end
            end, "Training.BookShopResult")
        end

        local function getX2Button()
            if cachedX2Btn and cachedX2Btn.Parent then
                return cachedX2Btn
            end
            local hud = PlayerGui:FindFirstChild("HUD")
            local mf = hud and hud:FindFirstChild("MainFrame")
            local x2f = mf and mf:FindFirstChild("X2Frame")
            cachedX2Btn = x2f and x2f:FindFirstChild("X2Button")
            return cachedX2Btn
        end

        local function claimX2Multiplier()
            if not State.alive or not Rem.ClaimX2Bonus or (os.clock() - lastX2Claim < 0.25) then
                return
            end
            lastX2Claim = os.clock()
            if safeCall("Training.ClaimX2Bonus", function()
                Rem.ClaimX2Bonus:FireServer()
            end) then
                State.x2Claims = State.x2Claims + 1
            end
            local btn = getX2Button()
            if btn then
                btn.Visible = false
            end
        end

        if Rem.ShowX2Button then
            bind(Rem.ShowX2Button.OnClientEvent, function()
                local canClaim = cfg.AutoBookTrain
                    and not isBlastFarmingActive()
                    and not State.blastInFlight
                    and not State.bossRunActive
                    and not State.pendingEventReturn
                    and not State.gachaActive
                    and not isChaseOrLocked()
                if canClaim then
                    task.wait(0.06)
                    if not State.alive or not cfg.AutoBookTrain or isBlastFarmingActive() or State.blastInFlight or State.bossRunActive or State.pendingEventReturn or State.gachaActive or isChaseOrLocked() then
                        return
                    end
                    claimX2Multiplier()
                end
            end, "Training.ShowX2Button")
        end

        bind(LocalPlayer.CharacterAdded, function()
            invalidateBookSync(false)
            if cfg.AutoBookTrain and not isBlastFarmingActive() and not State.blastInFlight and not State.bossRunActive and not State.pendingEventReturn and not State.gachaActive and not isChaseOrLocked() then
                task.delay(0.6, equipBestBookNow)
            end
        end, "Training.CharacterAdded")

        task.spawn(function()
            while State.alive do
                if cfg.AutoBookTrain and not isBlastFarmingActive() and not State.blastInFlight and not State.bossRunActive and not State.pendingEventReturn and not State.gachaActive and not isChaseOrLocked() then
                    equipBestBookNow()
                    tryAutoBuyBestBook()
                    local btn = getX2Button()
                    if btn and btn.Visible then
                        claimX2Multiplier()
                    end
                end
                task.wait(1.0)
            end
        end)
    end

    -- 2. DYNAMIC BONUS TRAININGZONE TP
    do
        local staticTrainingZones = Workspace:FindFirstChild("TrainingZones")
        local activeBonusTrainZone = nil
        local cachedTrainZoneObj = nil
        local cachedTrainSafePos = nil
        local cachedZoneTouchParts = {}

        local function isBonusTrainingZone(inst)
            if not inst or not inst.Parent then
                return false
            end
            if inst.Name == "TrainingZones" or inst == staticTrainingZones then
                return false
            end
            if staticTrainingZones and inst:IsDescendantOf(staticTrainingZones) then
                return false
            end
            local hasName = string.find(string.lower(inst.Name), "trainingzone", 1, true) ~= nil
            local isType = inst:IsA("BasePart") or inst:IsA("Model")
            return hasName and isType
        end

        local function cacheZoneTouches(zoneInst)
            table.clear(cachedZoneTouchParts)
            if not zoneInst then
                return
            end
            if zoneInst:IsA("BasePart") and zoneInst:FindFirstChildOfClass("TouchTransmitter") then
                table.insert(cachedZoneTouchParts, zoneInst)
            end
            for _, d in ipairs(zoneInst:GetDescendants()) do
                if d:IsA("TouchTransmitter") and d.Parent and d.Parent:IsA("BasePart") then
                    table.insert(cachedZoneTouchParts, d.Parent)
                end
            end
        end

        for _, ch in ipairs(Workspace:GetChildren()) do
            if isBonusTrainingZone(ch) then
                activeBonusTrainZone = ch
                break
            end
        end

        local function findSafeSpotInTrainZone(zoneInst, char)
            local center = nil
            if zoneInst:IsA("BasePart") then
                center = zoneInst.Position
            elseif zoneInst:IsA("Model") then
                if zoneInst.PrimaryPart then
                    center = zoneInst.PrimaryPart.Position
                else
                    center = zoneInst:GetBoundingBox().Position
                end
            end
            if not center then
                return nil
            end

            local offsets = { Vector3.zero }
            for _, radius in ipairs({ 4.5, 8.5 }) do
                for step = 0, 7 do
                    local ang = (math.pi * 2 / 8) * step
                    table.insert(offsets, Vector3.new(math.cos(ang) * radius, 0, math.sin(ang) * radius))
                end
            end
            for _, off in ipairs(offsets) do
                local tx = center.X + off.X
                local tz = center.Z + off.Z
                local floorY = findSolidFloorY(tx, center.Y, tz, char)
                if floorY then
                    local standPos = Vector3.new(tx, floorY + 3.5, tz)
                    if isSpotClear(standPos, char) then
                        return standPos
                    end
                end
            end
            return Vector3.new(center.X, center.Y + 12, center.Z)
        end

        bind(Workspace.ChildAdded, function(ch)
            if isBonusTrainingZone(ch) then
                activeBonusTrainZone = ch
                cachedTrainZoneObj = nil
                cachedTrainSafePos = nil
            end
        end, "Training.ZoneAdded")

        bind(Workspace.ChildRemoved, function(ch)
            if ch == activeBonusTrainZone then
                activeBonusTrainZone = nil
                cachedTrainZoneObj = nil
                cachedTrainSafePos = nil
            end
        end, "Training.ZoneRemoved")

        task.spawn(function()
            while State.alive do
                local zone = activeBonusTrainZone
                State.bonusTrainZoneActive = (zone ~= nil and zone.Parent ~= nil
                    and not isBlastFarmingActive()
                    and not State.blastInFlight
                    and not State.bossRunActive
                    and not State.pendingEventReturn
                    and not State.gachaActive
                    and not isChaseOrLocked())

                local char = LocalPlayer.Character
                local hrp = char and char:FindFirstChild("HumanoidRootPart")
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                local canTP = cfg.AutoTrainZoneTP
                    and not isBlastFarmingActive()
                    and not State.blastInFlight
                    and not State.bossRunActive
                    and not State.pendingEventReturn
                    and not State.gachaActive
                    and not isChaseOrLocked()
                    and zone
                    and zone.Parent
                    and hrp

                if canTP then
                    if isHoldingBook() then
                        if cachedTrainZoneObj ~= zone or not cachedTrainSafePos then
                            cachedTrainZoneObj = zone
                            cachedTrainSafePos = findSafeSpotInTrainZone(zone, char)
                            cacheZoneTouches(zone)
                        end
                        if cachedTrainSafePos then
                            if not State.trainReturnCF and not isPlayerInBlastZone(hrp.Position) then
                                local safeRetY = findSolidFloorY(hrp.Position.X, hrp.Position.Y, hrp.Position.Z, char)
                                if safeRetY and isSpotClear(Vector3.new(hrp.Position.X, safeRetY + 3.5, hrp.Position.Z), char) then
                                    State.trainReturnCF = CFrame.new(hrp.Position.X, safeRetY + 3.5, hrp.Position.Z)
                                else
                                    State.trainReturnCF = hrp.CFrame + Vector3.new(0, 3, 0)
                                end
                            end
                            local dx = hrp.Position.X - cachedTrainSafePos.X
                            local dz = hrp.Position.Z - cachedTrainSafePos.Z
                            if (dx * dx + dz * dz) > 36 then
                                if hum then
                                    hum.Sit = false
                                    hum.PlatformStand = false
                                end
                                local _, yaw, _ = hrp.CFrame:ToOrientation()
                                hrp.AssemblyLinearVelocity = Vector3.zero
                                hrp.CFrame = CFrame.new(cachedTrainSafePos) * CFrame.Angles(0, yaw, 0)
                                if firetouchinterest then
                                    for _, tp in ipairs(cachedZoneTouchParts) do
                                        if tp and tp.Parent then
                                            safeCall("Training.TouchZone", function()
                                                firetouchinterest(hrp, tp, 0)
                                                firetouchinterest(hrp, tp, 1)
                                            end)
                                        end
                                    end
                                end
                            end
                            State.trainZoneStatus = zone.Name
                        end
                    else
                        State.trainZoneStatus = "Wacht op boek (" .. zone.Name .. ")"
                    end
                else
                    if State.trainReturnCF and (not zone or not zone.Parent) then
                        if cfg.ReturnAfterTrainZone and not isBlastFarmingActive() and not State.blastInFlight and not State.bossRunActive and not State.pendingEventReturn and not State.gachaActive and not isChaseOrLocked() then
                            if hrp then
                                local retPos = nil
                                if not isPosInBlastZone(State.trainReturnCF.Position, TUNING.BlastZoneReturnMargin) then
                                    retPos = State.trainReturnCF.Position
                                elseif State.homeCF then
                                    retPos = State.homeCF.Position
                                end
                                if retPos then
                                    local _, yaw, _ = hrp.CFrame:ToOrientation()
                                    hrp.AssemblyLinearVelocity = Vector3.zero
                                    hrp.CFrame = CFrame.new(retPos) * CFrame.Angles(0, yaw, 0)
                                end
                                State.trainReturnCF = nil
                            end
                        else
                            State.trainReturnCF = nil
                        end
                    end
                    local evReason = getActiveEventReason()
                    if evReason then
                        State.trainZoneStatus = "Pauze (" .. evReason .. ")"
                    elseif State.pendingEventReturn then
                        State.trainZoneStatus = "Pauze (RETURNING)"
                    elseif State.gachaActive then
                        State.trainZoneStatus = "Pauze (GACHA)"
                    elseif isChaseOrLocked() then
                        State.trainZoneStatus = "Pauze (CHASE)"
                    else
                        if zone and zone.Parent then
                            State.trainZoneStatus = "Stand-by (" .. zone.Name .. ")"
                        else
                            State.trainZoneStatus = "Geen actieve zone"
                        end
                    end
                end
                task.wait(0.6)
            end
        end)
    end

    -- 3. AUTO REBIRTH
    local function canRebirthNow()
        local rebirths = tonumber(LocalPlayer:GetAttribute("Rebirths")) or 0
        local brainPower = tonumber(LocalPlayer:GetAttribute("BrainPower")) or 0
        if Mods.RebirthConfig then
            if Mods.RebirthConfig.IsMaxed then
                local okM, resM = safeCall("Rebirth.IsMaxed", Mods.RebirthConfig.IsMaxed, Mods.RebirthConfig, rebirths)
                if okM and resM == true then
                    return false, rebirths, brainPower, -1
                end
            end
            local req = 0
            if Mods.RebirthConfig.GetRequirement then
                local okR, resR = safeCall("Rebirth.GetRequirement", Mods.RebirthConfig.GetRequirement, Mods.RebirthConfig, rebirths)
                if okR and type(resR) == "number" then
                    req = resR
                end
            end
            return (req > 0 and brainPower >= req), rebirths, brainPower, req
        end
        return false, rebirths, brainPower, 0
    end

    local function triggerRebirthNow()
        local rem = Rem.DoRebirth or Rem.EconomyRebirth
        if rem then
            safeCall("Rebirth.Trigger", function()
                if rem:IsA("RemoteEvent") then
                    rem:FireServer()
                elseif rem:IsA("RemoteFunction") then
                    rem:InvokeServer()
                end
            end)
        end
        invalidateBookSync(false)
        if cfg.AutoBookTrain and not isBlastFarmingActive() and not State.blastInFlight and not State.bossRunActive and not State.pendingEventReturn and not State.gachaActive and not isChaseOrLocked() then
            task.delay(0.6, equipBestBookNow)
        end
    end

    if Rem.RebirthDone then
        bind(Rem.RebirthDone.OnClientEvent, function()
            invalidateBookSync(false)
            if cfg.AutoBookTrain and not isBlastFarmingActive() and not State.blastInFlight and not State.bossRunActive and not State.pendingEventReturn and not State.gachaActive and not isChaseOrLocked() then
                task.delay(0.6, equipBestBookNow)
            end
        end, "Rebirth.Done")
    end

    task.spawn(function()
        while State.alive do
            local canDo = cfg.AutoRebirth
                and not State.blastInFlight
                and not State.bossRunActive
                and not State.pendingEventReturn
                and not State.gachaActive
                and not isChaseOrLocked()
                and getActiveEventReason() == nil
                and canRebirthNow()
            if canDo then
                triggerRebirthNow()
                task.wait(1.5)
            else
                task.wait(1.0)
            end
        end
    end)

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
                    and not State.gachaActive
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

    ctx.equipBestBookNow = equipBestBookNow
    ctx.isHoldingBook = isHoldingBook
    ctx.invalidateBookSync = invalidateBookSync
    ctx.canRebirthNow = canRebirthNow
    ctx.collectAllBaseCashNow = collectAllBaseCashNow
end