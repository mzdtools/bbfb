-- =====================================================================
--  MzD Hub v3.7 | Events.lua
--  Boss, Lucky Oni & Modifier event tracking, shared wall-avoid raycasts
--  and unified ground-ball target selection.
-- =====================================================================
return function(ctx)
    local ReplicatedStorage = ctx.ReplicatedStorage
    local RunService = ctx.RunService
    local Workspace = ctx.Workspace
    local LocalPlayer = ctx.LocalPlayer
    local cfg = ctx.cfg
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Rem = ctx.Rem
    local Mods = ctx.Mods
    local modTracker = ctx.modTracker
    local bind = ctx.bind
    local onCleanup = ctx.onCleanup
    local safeCall = ctx.safeCall
    local getRayParams = ctx.getRayParams
    local isPosInBlastZone = ctx.isPosInBlastZone
    local isPlayerInBlastZone = ctx.isPlayerInBlastZone
    local getServerNow = ctx.getServerNow
    local isBossActive = ctx.isBossActive
    local isLuckyOniActive = ctx.isLuckyOniActive
    local getActiveEventReason = ctx.getActiveEventReason

    local bossGround = { runId = nil, balls = {}, active = false, preferredDir = nil, lastStepTick = 0 }
    local bossAir = { balls = {} }
    local oniAir = { fruits = {} }
    local lastRemoteMod = { name = nil, mult = 0, endsAt = 0 }

    local function countGroundBallsLeft()
        local n = 0
        for _, b in pairs(bossGround.balls) do if not b.hit then n += 1 end end
        return n
    end

    local function countAirTargetsLeft()
        local n = 0
        for _, b in pairs(bossAir.balls) do if not b.consumed then n += 1 end end
        for _, f in pairs(oniAir.fruits) do if not f.consumed then n += 1 end end
        return n
    end

    local function stopBossGround()
        table.clear(bossGround.balls)
        bossGround.runId = nil
        bossGround.active = false
        bossGround.preferredDir = nil
    end

    onCleanup(function()
        stopBossGround()
        modTracker.sourceInst = nil
        lastRemoteMod.name = nil
        lastRemoteMod.mult = 0
        lastRemoteMod.endsAt = 0
    end)

    local function engageEventMode(reason)
        if not reason then return end
        if not State.pendingEventReturn then
            State.pendingEventReturn = true
            if not State.eventReturnCF then
                if State.trainReturnCF and not isPosInBlastZone(State.trainReturnCF.Position, TUNING.BlastZoneReturnMargin) then
                    State.eventReturnCF = State.trainReturnCF
                else
                    local char = LocalPlayer.Character
                    local hrp = char and char:FindFirstChild("HumanoidRootPart")
                    if hrp and not isPlayerInBlastZone(hrp.Position) then
                        State.eventReturnCF = hrp.CFrame
                    else
                        State.eventReturnCF = State.homeCF
                    end
                end
            end
            State.trainReturnCF = nil
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hum then safeCall("Events.UnequipTools", function() hum:UnequipTools() end) end
            State.lastSyncedBook = nil
            State.needsZoneReset = true
            State.forceHardReset = false
        end
        if State.lastEventReason ~= reason then
            State.lastEventReason = reason
            if reason == "BOSS EVENT" then State.bossEventsJoined += 1
            elseif reason == "LUCKY ONI" then State.oniEventsJoined += 1
            elseif reason ~= "CANDY STORM" then State.modEventsJoined += 1 end
        end
    end

    local function isBlockingWallHit(hit)
        if not (hit and hit.Instance) then return false end
        local ln = string.lower(hit.Instance.Name)
        if string.find(ln, "bossprop", 1, true) or string.find(ln, "pickup", 1, true) then return false end
        if string.find(ln, "lava", 1, true) or string.find(ln, "wall", 1, true) then return true end
        return hit.Instance.CanCollide and hit.Normal.Y < 0.55
    end

    local function rayCheckWall(origin, flatDir, dist, char)
        local params = getRayParams(char)
        local hit = Workspace:Raycast(origin + Vector3.new(0, 1.5, 0), flatDir * dist, params)
        if isBlockingWallHit(hit) then return hit end
        local lowHit = Workspace:Raycast(origin - Vector3.new(0, 1.0, 0), flatDir * (dist * 0.8), params)
        if isBlockingWallHit(lowHit) then return lowHit end
        return nil
    end

    local function findAvoidDir(origin, desiredFlatDir, dist, char)
        if not rayCheckWall(origin, desiredFlatDir, dist, char) then return desiredFlatDir, false, false end
        local bestDir, bestScore = nil, -math.huge
        for _, deg in ipairs({ 35, -35, 60, -60, 85, -85 }) do
            local rad = math.rad(deg)
            local cs, sn = math.cos(rad), math.sin(rad)
            local cand = Vector3.new(desiredFlatDir.X * cs - desiredFlatDir.Z * sn, 0, desiredFlatDir.X * sn + desiredFlatDir.Z * cs).Unit
            if not rayCheckWall(origin, cand, dist + 2, char) then
                local sc = cand:Dot(desiredFlatDir)
                if sc > bestScore then bestScore = sc; bestDir = cand end
            end
        end
        if bestDir then return bestDir, true, false end
        return desiredFlatDir, true, true
    end

    local function pickNextGroundBall(myPos, maxRange, forwardDir)
        local now = os.clock()
        local bestBall, bestDist = nil, maxRange or math.huge
        for _, b in pairs(bossGround.balls) do
            if not b.hit and not (b.visitedAt and (now - b.visitedAt) < TUNING.BossBallVisitedCooldown) then
                local delta = b.pos - myPos
                if math.abs(delta.Y) <= TUNING.BossBallMaxHeightDiff then
                    local flat = Vector3.new(delta.X, 0, delta.Z)
                    local dist = flat.Magnitude
                    if dist <= TUNING.BossBallTouchRadius then
                        b.visitedAt = now
                    elseif dist < bestDist and (not forwardDir or flat:Dot(forwardDir) >= -TUNING.BossBallBackTolerance) then
                        bestDist = dist
                        bestBall = b
                    end
                end
            end
        end
        return bestBall, bestDist
    end

    local function stepBossGroundMagnet()
        if not bossGround.active then return end
        if not (cfg.BossBallMagnet and cfg.BossStepAssist) then return end
        -- Yield completely to runBackCollectingBossBalls (wall-avoid + slope Y-correction)
        if State.bossRunActive or State.blastInFlight then return end
        if not isBossActive() then return end

        local now = os.clock()
        if now - bossGround.lastStepTick < TUNING.BossBallStepInterval then return end

        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then return end

        local myPos = hrp.Position
        local runDir = bossGround.preferredDir
        if not runDir or runDir.Magnitude < 0.01 then
            local vel = hrp.AssemblyLinearVelocity
            local flatVel = Vector3.new(vel.X, 0, vel.Z)
            runDir = flatVel.Magnitude > 5 and flatVel.Unit or Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
            runDir = (runDir.Magnitude > 0.01) and runDir.Unit or Vector3.new(0, 0, -1)
        end

        local bestBall = pickNextGroundBall(myPos, TUNING.BossBallDetectRange, runDir)
        if bestBall then
            local delta = bestBall.pos - myPos
            local flat = Vector3.new(delta.X, 0, delta.Z)
            local dist = flat.Magnitude
            if dist > 0.5 then
                local stepLen = math.min(TUNING.BossBallMaxStep, dist)
                local stepDir = flat.Unit
                if cfg.BossAvoidWalls and rayCheckWall(myPos, stepDir, stepLen + 2, char) then return end
                bossGround.lastStepTick = now
                hrp.CFrame = CFrame.new(myPos.X + stepDir.X * stepLen, myPos.Y, myPos.Z + stepDir.Z * stepLen) * hrp.CFrame.Rotation
                if (dist - stepLen) <= TUNING.BossBallTouchRadius then bestBall.visitedAt = now end
            end
        end
    end

    bind(RunService.Heartbeat, function()
        if not bossGround.active then return end
        stepBossGroundMagnet()
    end, "Events.BossGroundMagnet")

    if Rem.ChasePropsSpawn and Rem.ChasePropsSpawn:IsA("RemoteEvent") then
        bind(Rem.ChasePropsSpawn.OnClientEvent, function(runId, propList)
            stopBossGround()
            if type(propList) ~= "table" then return end
            local collectId = Mods.BossEventConfig and Mods.BossEventConfig.Collect and Mods.BossEventConfig.Collect.Id
            bossGround.runId = runId
            local count = 0
            for idx, item in ipairs(propList) do
                if type(item) == "table" and typeof(item[2]) == "Vector3" and (not collectId or item[1] == collectId) then
                    bossGround.balls[idx] = { pos = item[2], hit = false, visitedAt = nil }
                    count += 1
                end
            end
            bossGround.active = (count > 0)
        end, "Events.ChasePropsSpawn")
    end
    if Rem.ChasePropsHit and Rem.ChasePropsHit:IsA("RemoteEvent") then
        bind(Rem.ChasePropsHit.OnClientEvent, function(runId, idx)
            if runId == bossGround.runId and bossGround.balls[idx] and not bossGround.balls[idx].hit then
                bossGround.balls[idx].hit = true
                State.bossGroundHits += 1
                State.bossBallsHit += 1
            end
        end, "Events.ChasePropsHit")
    end
    if Rem.BossFlightSpawn and Rem.BossFlightSpawn:IsA("RemoteEvent") then
        bind(Rem.BossFlightSpawn.OnClientEvent, function(posList)
            bossAir.balls = {}
            if type(posList) == "table" then
                for i, p in ipairs(posList) do
                    if typeof(p) == "Vector3" then
                        bossAir.balls[i] = { Position = p, MoveAmp = 0, MoveSpeedHz = 0, MovePhase = 0, consumed = false }
                    end
                end
            end
        end, "Events.BossFlightSpawn")
    end
    if Rem.BossFlightHit and Rem.BossFlightHit:IsA("RemoteEvent") then
        bind(Rem.BossFlightHit.OnClientEvent, function(idx)
            if bossAir.balls[idx] and not bossAir.balls[idx].consumed then
                bossAir.balls[idx].consumed = true
                State.bossAirHits += 1
                State.bossBallsHit += 1
            end
        end, "Events.BossFlightHit")
    end

    do
        local function extractFruitPositions(a, b)
            local list = (type(b) == "table" and #b > 0) and b or ((type(a) == "table") and a or nil)
            if not list then return end
            oniAir.fruits = {}
            for i, item in ipairs(list) do
                local pos = nil
                if typeof(item) == "Vector3" then pos = item
                elseif type(item) == "table" then
                    if typeof(item.Position) == "Vector3" then pos = item.Position
                    elseif typeof(item.pos) == "Vector3" then pos = item.pos
                    elseif typeof(item[2]) == "Vector3" then pos = item[2]
                    elseif typeof(item[1]) == "Vector3" then pos = item[1] end
                end
                if pos then
                    oniAir.fruits[i] = { Position = pos, MoveAmp = 0, MoveSpeedHz = 0, MovePhase = 0, consumed = false }
                end
            end
        end
        if Rem.OniFruitsSpawn and Rem.OniFruitsSpawn:IsA("RemoteEvent") then
            bind(Rem.OniFruitsSpawn.OnClientEvent, extractFruitPositions, "Events.OniFruitsSpawn")
        end
        if Rem.OniFruitHit and Rem.OniFruitHit:IsA("RemoteEvent") then
            bind(Rem.OniFruitHit.OnClientEvent, function(a, b)
                local idx = (type(b) == "number") and b or ((type(a) == "number") and a or nil)
                if idx and oniAir.fruits[idx] then
                    if not oniAir.fruits[idx].consumed then
                        oniAir.fruits[idx].consumed = true
                        State.oniFruitsHit += 1
                    end
                elseif idx == nil then
                    State.oniFruitsHit += 1
                end
            end, "Events.OniFruitHit")
        end
    end

    do
        local function clearRemoteBackup()
            lastRemoteMod.name = nil
            lastRemoteMod.mult = 0
            lastRemoteMod.endsAt = 0
        end

        local function clearModTracker()
            modTracker.name = nil
            modTracker.mult = 0
            modTracker.endsAt = 0
            modTracker.source = nil
            modTracker.sourceInst = nil
        end

        local function isEntryActive(entry, now)
            return entry.name ~= nil and (entry.endsAt == 0 or entry.endsAt > now)
        end

        local function restoreRemoteBackupIfActive(now)
            if isEntryActive(lastRemoteMod, now) then
                modTracker.name = lastRemoteMod.name
                modTracker.mult = lastRemoteMod.mult
                modTracker.endsAt = lastRemoteMod.endsAt
                modTracker.source = "remote"
                modTracker.sourceInst = nil
            end
        end

        local function matchesModName(payloadArg, targetName)
            if not targetName then return false end
            local needle = string.lower(targetName)
            if type(payloadArg) == "string" then
                return string.find(string.lower(payloadArg), needle, 1, true) ~= nil
            elseif type(payloadArg) == "table" then
                for _, k in ipairs({ "name", "Name", "event", "Event", "id", "Id", "modifier", "Modifier" }) do
                    local v = payloadArg[k]
                    if type(v) == "string" and string.find(string.lower(v), needle, 1, true) then
                        return true
                    end
                end
            end
            return false
        end

        local function resolveModInfo(str, strictEventName)
            if type(str) ~= "string" then return nil, 0 end
            local ls = string.lower(str)
            for _, tok in ipairs(TUNING.IgnoredModTokens) do
                if string.find(ls, tok, 1, true) then return nil, 0 end
            end
            if strictEventName then
                local hasHint = false
                for _, tok in ipairs(TUNING.StrictEventTokens) do
                    if string.find(ls, tok, 1, true) then hasHint = true; break end
                end
                if not hasHint then return nil, 0 end
            end
            -- Deterministische keuze: hoogste multiplier wint, bij gelijkspel langste keyword
            local bestName, bestMult, bestLen = nil, 0, 0
            for key, mult in pairs(TUNING.ModMults) do
                if string.find(ls, key, 1, true) then
                    local klen = #key
                    if mult > bestMult or (mult == bestMult and klen > bestLen) then
                        bestName = key:sub(1, 1):upper() .. key:sub(2)
                        bestMult = mult
                        bestLen = klen
                    end
                end
            end
            return bestName, bestMult
        end

        local function isPlausibleFutureTs(v, now)
            return type(v) == "number" and v >= (now - 60) and v <= (now + 86400 * 7)
        end

        local function ingestEventPayload(...)
            local args = { ... }
            local now = getServerNow()
            local foundName, foundMult, endsAt = nil, 0, 0
            local function scan(v, d)
                if d > 2 then return end
                local t = type(v)
                if t == "string" and not foundName then
                    local n, m = resolveModInfo(v, false)
                    if n then foundName = n; foundMult = m end
                elseif t == "number" and d == 0 and endsAt == 0 and isPlausibleFutureTs(v, now) then
                    endsAt = v
                elseif t == "table" then
                    for k, val in pairs(v) do
                        if type(k) == "string" then
                            local lk = string.lower(k)
                            if (string.find(lk, "end", 1, true) or string.find(lk, "expir", 1, true))
                                and isPlausibleFutureTs(val, now) then
                                endsAt = val
                            end
                        end
                        scan(val, d + 1)
                    end
                end
            end
            for _, a in ipairs(args) do scan(a, 0) end
            if foundName then
                local newEnds = (endsAt > 0) and endsAt or (now + 300)

                local backupActive = isEntryActive(lastRemoteMod, now)
                local sameBackup = backupActive and string.lower(tostring(lastRemoteMod.name)) == string.lower(foundName)
                if (not backupActive) or sameBackup or foundMult >= (tonumber(lastRemoteMod.mult) or 0) then
                    lastRemoteMod.name = foundName
                    lastRemoteMod.mult = foundMult
                    lastRemoteMod.endsAt = newEnds
                end

                local curActive = isEntryActive(modTracker, now)
                local sameMod = curActive and string.lower(tostring(modTracker.name)) == string.lower(foundName)
                if (not curActive) or sameMod or foundMult >= (tonumber(modTracker.mult) or 0) then
                    modTracker.name = foundName
                    modTracker.mult = foundMult
                    modTracker.endsAt = newEnds
                    modTracker.source = "remote"
                    modTracker.sourceInst = nil
                end
            end
        end

        if Rem.EvStarted and Rem.EvStarted:IsA("RemoteEvent") then bind(Rem.EvStarted.OnClientEvent, ingestEventPayload, "Events.EvStarted") end
        if Rem.EvSync and Rem.EvSync:IsA("RemoteEvent") then bind(Rem.EvSync.OnClientEvent, ingestEventPayload, "Events.EvSync") end
        if Rem.EvEnded and Rem.EvEnded:IsA("RemoteEvent") then
            bind(Rem.EvEnded.OnClientEvent, function(...)
                local a = { ... }
                local now = getServerNow()
                if #a == 0 then
                    clearRemoteBackup()
                    clearModTracker()
                    return
                end
                if matchesModName(a[1], lastRemoteMod.name) then
                    clearRemoteBackup()
                end
                if matchesModName(a[1], modTracker.name) then
                    clearModTracker()
                    restoreRemoteBackupIfActive(now)
                end
            end, "Events.EvEnded")
        end
        bind(Workspace.ChildAdded, function(ch)
            if ch:IsA("Model") or ch:IsA("Folder") then
                local n, m = resolveModInfo(ch.Name, true)
                if n and m >= (tonumber(cfg.ModifierMinMult) or 7) then
                    local now = getServerNow()
                    local curActive = isEntryActive(modTracker, now)
                    local curMult = tonumber(modTracker.mult) or 0
                    if (not curActive) or (modTracker.source ~= "remote" and m >= curMult) or m > curMult then
                        modTracker.name = n
                        modTracker.mult = m
                        modTracker.endsAt = now + 300
                        modTracker.source = "workspace"
                        modTracker.sourceInst = ch
                    end
                end
            end
        end, "Events.WorkspaceChildAdded")
        bind(Workspace.ChildRemoved, function(ch)
            if modTracker.source == "workspace" and modTracker.sourceInst and ch == modTracker.sourceInst then
                clearModTracker()
                restoreRemoteBackupIfActive(getServerNow())
            end
        end, "Events.WorkspaceChildRemoved")
        if Rem.EvRequestSync and Rem.EvRequestSync:IsA("RemoteEvent") then
            task.defer(function()
                safeCall("Events.RequestSync", function() Rem.EvRequestSync:FireServer() end)
            end)
        end
    end

    bind(ReplicatedStorage:GetAttributeChangedSignal("BossActive"), function()
        if isBossActive() then
            local r = getActiveEventReason()
            if r then engageEventMode(r) end
        else
            stopBossGround()
            bossAir.balls = {}
        end
    end, "Events.BossActiveChanged")

    bind(ReplicatedStorage:GetAttributeChangedSignal("LuckyOniActive"), function()
        if isLuckyOniActive() then
            local r = getActiveEventReason()
            if r then engageEventMode(r) end
        else
            oniAir.fruits = {}
        end
    end, "Events.OniActiveChanged")

    ctx.bossGround = bossGround
    ctx.bossAir = bossAir
    ctx.oniAir = oniAir
    ctx.countGroundBallsLeft = countGroundBallsLeft
    ctx.countAirTargetsLeft = countAirTargetsLeft
    ctx.stopBossGround = stopBossGround
    ctx.engageEventMode = engageEventMode
    ctx.isBlockingWallHit = isBlockingWallHit
    ctx.rayCheckWall = rayCheckWall
    ctx.findAvoidDir = findAvoidDir
    ctx.pickNextGroundBall = pickNextGroundBall
end