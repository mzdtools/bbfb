-- =====================================================================
--  MzD Hub v3.7 | Events.lua
--  Boss, Lucky Oni & Modifier event tracking, SetSpeedScale hook,
--  BossLava box check (CanQuery=false), trackDir calculation and
--  forward-only ground-ball target selection.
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
    local logDiag = ctx.logDiag
    local safeCall = ctx.safeCall
    local getRayParams = ctx.getRayParams
    local getOverlapParams = ctx.getOverlapParams
    local isPosInBlastZone = ctx.isPosInBlastZone
    local isPlayerInBlastZone = ctx.isPlayerInBlastZone
    local getServerNow = ctx.getServerNow
    local isBossActive = ctx.isBossActive
    local isLuckyOniActive = ctx.isLuckyOniActive
    local getActiveEventReason = ctx.getActiveEventReason

    -- 1) Blokkeer alle Boss-slowdowns (0.12 muur / 0.3 slam / 0.5 wave)
    local origSetSpeedScale = nil
    if Mods.ChaseClient and type(Mods.ChaseClient.SetSpeedScale) == "function" then
        origSetSpeedScale = Mods.ChaseClient.SetSpeedScale
        Mods.ChaseClient.SetSpeedScale = function(scale, ...)
            if State.alive and cfg.BossAvoidWalls and isBossActive() and type(scale) == "number" and scale < 1 then
                return origSetSpeedScale(1, ...)
            end
            return origSetSpeedScale(scale, ...)
        end
        onCleanup(function()
            if Mods.ChaseClient and origSetSpeedScale then
                Mods.ChaseClient.SetSpeedScale = origSetSpeedScale
            end
        end)
    end

    local bossGround = {
        runId = nil,
        balls = {},
        active = false,
        preferredDir = nil,
        trackOrigin = nil,
        trackDir = nil,
        lastStepTick = 0,
    }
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
        bossGround.trackOrigin = nil
        bossGround.trackDir = nil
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
                if State.homeCF and not isPosInBlastZone(State.homeCF.Position, TUNING.BlastZoneReturnMargin) then
                    State.eventReturnCF = State.homeCF
                elseif State.trainReturnCF and not isPosInBlastZone(State.trainReturnCF.Position, TUNING.BlastZoneReturnMargin) then
                    State.eventReturnCF = State.trainReturnCF
                else
                    local char = LocalPlayer.Character
                    local hrp = char and char:FindFirstChild("HumanoidRootPart")
                    if hrp and not isPlayerInBlastZone(hrp.Position) then
                        State.eventReturnCF = hrp.CFrame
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

    local function isHazardName(ln)
        if string.find(ln, "bossprop", 1, true)
            or string.find(ln, "pickup", 1, true)
            or string.find(ln, "collect", 1, true)
            or string.find(ln, "floor", 1, true)
            or string.find(ln, "ground", 1, true)
            or string.find(ln, "road", 1, true)
            or string.find(ln, "track", 1, true)
            or string.find(ln, "ramp", 1, true)
            or string.find(ln, "zone", 1, true)
            or string.find(ln, "baseplate", 1, true) then
            return false
        end
        return string.find(ln, "lava", 1, true)
            or string.find(ln, "flame", 1, true)
            or string.find(ln, "fire", 1, true)
            or string.find(ln, "hazard", 1, true)
            or string.find(ln, "stampede", 1, true)
            or string.find(ln, "kill", 1, true)
            or string.find(ln, "wall", 1, true)
    end

    local function isBlockingWallHit(hit)
        if not (hit and hit.Instance) then return false end
        local ln = string.lower(hit.Instance.Name)
        if isHazardName(ln) then return true end
        if not hit.Instance.CanCollide then return false end
        if string.find(ln, "bossprop", 1, true) or string.find(ln, "pickup", 1, true) or string.find(ln, "ring", 1, true) then
            return false
        end
        return hit.Normal.Y < 0.35
    end

    -- 2) Exacte XZ segment-vs-box check voor BossLava in workspace.BossChaseFX (CanQuery=false!)
    local function segHitsAABBXZ(fX, fZ, tX, tZ, cX, cZ, hx, hz)
        local tmin, tmax = 0, 1
        local dx = tX - fX
        if math.abs(dx) < 1e-6 then
            if fX < (cX - hx) or fX > (cX + hx) then return false end
        else
            local inv = 1 / dx
            local t1 = ((cX - hx) - fX) * inv
            local t2 = ((cX + hx) - fX) * inv
            if t1 > t2 then t1, t2 = t2, t1 end
            tmin = math.max(tmin, t1)
            tmax = math.min(tmax, t2)
            if tmin > tmax then return false end
        end
        local dz = tZ - fZ
        if math.abs(dz) < 1e-6 then
            if fZ < (cZ - hz) or fZ > (cZ + hz) then return false end
        else
            local inv = 1 / dz
            local t1 = ((cZ - hz) - fZ) * inv
            local t2 = ((cZ + hz) - fZ) * inv
            if t1 > t2 then t1, t2 = t2, t1 end
            tmin = math.max(tmin, t1)
            tmax = math.min(tmax, t2)
            if tmin > tmax then return false end
        end
        return true
    end

    local function checkBossLavaBox(fromPos, toPos, pad)
        local fx = Workspace:FindFirstChild("BossChaseFX")
        if not fx then return nil end
        local chaseCfg = Mods.BossEventConfig and Mods.BossEventConfig.Chase
        local coreHW = ((chaseCfg and chaseCfg.WallWidth) or 22) * 0.5
        local coreHD = ((chaseCfg and chaseCfg.WallDepth) or 3) * 0.5
        local extraPad = pad or 2.5
        local hw = coreHW + extraPad
        local hd = coreHD + extraPad
        local hh = ((chaseCfg and chaseCfg.WallHeight) or 16) + 2
        local minY, maxY = math.min(fromPos.Y, toPos.Y), math.max(fromPos.Y, toPos.Y)

        for _, m in ipairs(fx:GetChildren()) do
            if m.Name == "BossLava" and m:IsA("PVInstance") then
                local p = m:GetPivot().Position
                if minY <= (p.Y + hh) and maxY >= (p.Y - 4) then
                    if segHitsAABBXZ(fromPos.X, fromPos.Z, toPos.X, toPos.Z, p.X, p.Z, coreHW, coreHD) then
                        return { Instance = m, Normal = Vector3.new(0, 0, 1) }
                    end
                    if segHitsAABBXZ(fromPos.X, fromPos.Z, toPos.X, toPos.Z, p.X, p.Z, hw, hd) then
                        local insidePad = math.abs(fromPos.X - p.X) <= hw and math.abs(fromPos.Z - p.Z) <= hd
                        if not insidePad then
                            return { Instance = m, Normal = Vector3.new(0, 0, 1) }
                        end
                        local dFrom = math.max(math.abs(fromPos.X - p.X) / hw, math.abs(fromPos.Z - p.Z) / hd)
                        local dTo = math.max(math.abs(toPos.X - p.X) / hw, math.abs(toPos.Z - p.Z) / hd)
                        if dTo <= dFrom then
                            return { Instance = m, Normal = Vector3.new(0, 0, 1) }
                        end
                    end
                end
            end
        end
        return nil
    end

    local function rayCheckWall(origin, flatDir, dist, char)
        local lavaHit = checkBossLavaBox(origin, origin + flatDir * dist, 3.0)
        if lavaHit then return lavaHit end

        local params = getRayParams(char)
        local hit = Workspace:Raycast(origin + Vector3.new(0, 1.2, 0), flatDir * dist, params)
        if isBlockingWallHit(hit) then return hit end
        local lowHit = Workspace:Raycast(origin + Vector3.new(0, 0.25, 0), flatDir * dist, params)
        if isBlockingWallHit(lowHit) then return lowHit end

        local dest = origin + flatDir * math.max(4, dist - 2)
        local oParams = getOverlapParams(char)
        local ok, parts = pcall(Workspace.GetPartBoundsInRadius, Workspace, dest, 4.0, oParams)
        if ok and parts then
            for _, p in ipairs(parts) do
                if p and isHazardName(string.lower(p.Name)) then
                    return { Instance = p, Normal = Vector3.new(0, 0, 1) }
                end
            end
        end
        return nil
    end

    local function computeTrackDir(hrpPos)
        local sumX, sumZ, cnt = 0, 0, 0
        for _, b in pairs(bossGround.balls) do
            if not b.hit then
                local dx, dz = b.pos.X - hrpPos.X, b.pos.Z - hrpPos.Z
                if (dx * dx + dz * dz) > 64 then
                    sumX += dx
                    sumZ += dz
                    cnt += 1
                end
            end
        end
        if cnt > 0 then
            local v = Vector3.new(sumX, 0, sumZ)
            if v.Magnitude > 1 then
                bossGround.trackOrigin = hrpPos
                bossGround.trackDir = v.Unit
                return bossGround.trackDir
            end
        end
        return nil
    end

    local function findAvoidDir(origin, desiredFlatDir, dist, char)
        local trackDir = bossGround.trackDir or desiredFlatDir
        local centerX = TUNING.BossCorridorCenterX or -25.76
        local halfW = TUNING.BossLaneHalfWidth or 36
        if not rayCheckWall(origin, desiredFlatDir, dist, char) then
            return desiredFlatDir, false, false
        end

        local bestDir, bestScore = nil, -math.huge
        local function tryAngles(baseDir, angles)
            for _, deg in ipairs(angles) do
                local rad = math.rad(deg)
                local cs, sn = math.cos(rad), math.sin(rad)
                local cand = Vector3.new(
                    baseDir.X * cs - baseDir.Z * sn,
                    0,
                    baseDir.X * sn + baseDir.Z * cs
                ).Unit
                if cand:Dot(trackDir) >= 0.15 and not rayCheckWall(origin, cand, dist + 2, char) then
                    local sidePen = 0
                    local candDest = origin + cand * dist
                    local sideOff = math.abs(candDest.X - centerX)
                    if sideOff > halfW then sidePen = (sideOff - halfW) * 0.5 end
                    local sc = cand:Dot(trackDir) - sidePen
                    if sc > bestScore then bestScore = sc; bestDir = cand end
                end
            end
        end

        tryAngles(desiredFlatDir, { 25, -25, 45, -45, 65, -65, 75, -75 })
        if not bestDir then
            tryAngles(trackDir, { 45, -45, 65, -65, 75, -75, 80, -80 })
        end
        if bestDir then return bestDir, true, false end
        return trackDir, true, true
    end

    local function pickNextGroundBall(myPos, maxRange, forwardDir)
        local now = os.clock()
        local fDir = forwardDir or bossGround.trackDir
        local rightVec = fDir and fDir:Cross(Vector3.new(0, 1, 0)).Unit or nil
        local bestBall, bestScore, bestDist = nil, math.huge, maxRange or math.huge
        for _, b in pairs(bossGround.balls) do
            if not b.hit and not (b.visitedAt and (now - b.visitedAt) < TUNING.BossBallVisitedCooldown) then
                local delta = b.pos - myPos
                if math.abs(delta.Y) <= TUNING.BossBallMaxHeightDiff then
                    local flat = Vector3.new(delta.X, 0, delta.Z)
                    local dist = flat.Magnitude
                    if dist <= TUNING.BossBallTouchRadius then
                        b.visitedAt = now
                    elseif dist < (maxRange or math.huge) then
                        local fwdDist = fDir and flat:Dot(fDir) or dist
                        if not fDir or fwdDist >= -TUNING.BossBallBackTolerance then
                            local sideOff = rightVec and math.abs(flat:Dot(rightVec)) or 0
                            local score = fDir and (math.max(0, fwdDist) + sideOff * 0.55) or dist
                            if score < bestScore then
                                bestScore = score
                                bestDist = dist
                                bestBall = b
                            end
                        end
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
        local runDir = bossGround.trackDir or computeTrackDir(myPos) or bossGround.preferredDir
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
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrp and count > 0 then computeTrackDir(hrp.Position) end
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
        local lastSyncReqTick = os.clock()

        local function formatVal(v, depth, seen)
            local t = type(v)
            if t == "string" then
                return string.format("%q", #v > 60 and (string.sub(v, 1, 57) .. "...") or v)
            elseif t == "number" or t == "boolean" or t == "nil" then
                return tostring(v)
            elseif t == "table" then
                if depth >= 2 or seen[v] then return "{...}" end
                seen[v] = true
                local parts, count = {}, 0
                for k, val in pairs(v) do
                    count += 1
                    if count > 8 then table.insert(parts, "..."); break end
                    table.insert(parts, tostring(k) .. "=" .. formatVal(val, depth + 1, seen))
                end
                seen[v] = nil
                return "{" .. table.concat(parts, ", ") .. "}"
            end
            return t
        end

        local function serializeVarargs(n, ...)
            if n == 0 then return "(geen args)" end
            local out, seen = {}, {}
            for i = 1, math.min(n, 6) do
                table.insert(out, formatVal(select(i, ...), 0, seen))
            end
            if n > 6 then table.insert(out, "...") end
            local s = table.concat(out, ", ")
            return (#s > 180) and (string.sub(s, 1, 177) .. "...") or s
        end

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
            return entry.name ~= nil and entry.endsAt > now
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

        local function matchesAnyArg(val, targetName, depth, seen)
            if not targetName or depth > 3 then return false end
            local needle = string.lower(targetName)
            local t = type(val)
            if t == "string" then
                return string.find(string.lower(val), needle, 1, true) ~= nil
            elseif t == "table" and not seen[val] then
                seen[val] = true
                for k, v in pairs(val) do
                    if type(k) == "string" and string.find(string.lower(k), needle, 1, true) then
                        seen[val] = nil
                        return true
                    end
                    if matchesAnyArg(v, targetName, depth + 1, seen) then
                        seen[val] = nil
                        return true
                    end
                end
                seen[val] = nil
            end
            return false
        end

        local function resolveModInfo(str, strictEventName)
            if type(str) ~= "string" then return nil, 0 end
            local ls = string.lower(str)
            for _, tok in ipairs(TUNING.IgnoredModTokens) do
                if (strictEventName or tok ~= "part") and string.find(ls, tok, 1, true) then
                    return nil, 0
                end
            end
            if strictEventName then
                local hasHint = false
                for _, tok in ipairs(TUNING.StrictEventTokens) do
                    if string.find(ls, tok, 1, true) then hasHint = true; break end
                end
                if not hasHint then return nil, 0 end
            end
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

        local function normalizeEpochTs(v, now)
            if type(v) ~= "number" or v ~= v then return nil end
            if v > 1e12 then v = v / 1000 end
            if v >= (now - 86400) and v <= (now + 86400 * 7) then
                return v
            end
            return nil
        end

        local function readTableTimingAndState(tbl, now)
            local tblEnd, tblInactive, tblClear, hasEnd, hasState = 0, false, false, false, false
            for k, val in pairs(tbl) do
                if type(k) == "string" then
                    local lk = string.lower(k)
                    if type(val) == "number" and val == val then
                        if string.find(lk, "end", 1, true)
                            or string.find(lk, "expir", 1, true)
                            or string.find(lk, "until", 1, true)
                            or string.find(lk, "finish", 1, true) then
                            local ep = normalizeEpochTs(val, now)
                            if ep then
                                tblEnd = ep; hasEnd = true; hasState = true
                            elseif (string.find(lk, "endsin", 1, true) or string.find(lk, "endin", 1, true)) and val >= 0 and val <= 86400 then
                                tblEnd = now + val; hasEnd = true; hasState = true
                            end
                        elseif string.find(lk, "timeleft", 1, true)
                            or string.find(lk, "remaining", 1, true)
                            or string.find(lk, "remain", 1, true)
                            or lk == "left" or lk == "ttl" then
                            if val >= 0 and val <= 86400 then
                                tblEnd = now + val; hasEnd = true; hasState = true
                            end
                        end
                    elseif type(val) == "boolean" then
                        if lk == "active" or lk == "enabled" or lk == "running" or lk == "isactive" then
                            hasState = true
                            if val == false then tblInactive = true end
                        elseif lk == "ended" or lk == "inactive" then
                            hasState = true
                            if val == true then tblInactive = true end
                        elseif lk == "modifier" or lk == "event" or lk == "activemodifier" or lk == "currentmodifier" then
                            if val == false then tblClear = true end
                        end
                    elseif type(val) == "string" then
                        if lk == "modifier" or lk == "activemodifier" or lk == "currentmodifier"
                            or lk == "mod" or lk == "event" or lk == "activeevent" or lk == "currentevent" then
                            local lv = string.lower(val)
                            if lv == "" or lv == "none" or lv == "nil" or lv == "null" or lv == "off" or lv == "ended" then
                                tblClear = true
                            end
                        end
                    elseif type(val) == "table" and next(val) == nil then
                        if lk == "modifiers" or lk == "activeevents" or lk == "events" then
                            tblClear = true
                        end
                    end
                end
            end
            return hasEnd and tblEnd or nil, tblInactive, tblClear, hasState
        end

        local function ingestEventPayload(isSync, ...)
            local argCount = select("#", ...)
            local now = getServerNow()
            if logDiag then
                logDiag("INFO", isSync and "Events.EvSync" or "Events.EvStarted", serializeVarargs(argCount, ...))
            end

            local foundName, foundMult, foundEnd, foundInactive = nil, 0, nil, false
            local topEnd, topInactive, explicitClear = nil, false, false
            local hasAnyNonNil, allEmptyTables = false, true

            local function recordMatch(n, m, mEnd, mInactive)
                if not foundName or m > foundMult then
                    foundName = n
                    foundMult = m
                    foundEnd = mEnd
                    foundInactive = mInactive
                elseif string.lower(n) == string.lower(foundName) then
                    if mEnd ~= nil and foundEnd == nil then foundEnd = mEnd end
                    if mInactive then foundInactive = true end
                end
            end

            local function scan(v, d, ctxEnd, ctxInactive)
                if d > 3 then return end
                local t = type(v)
                if t ~= "nil" then hasAnyNonNil = true end
                if t == "string" then
                    allEmptyTables = false
                    local n, m = resolveModInfo(v, false)
                    if n then recordMatch(n, m, ctxEnd, ctxInactive) end
                elseif t == "number" then
                    allEmptyTables = false
                    if d <= 1 then
                        local ep = normalizeEpochTs(v, now)
                        if ep and not topEnd then topEnd = ep end
                    end
                elseif t == "table" then
                    if next(v) ~= nil then allEmptyTables = false end
                    local tblEnd, tblInactive, tblClear = readTableTimingAndState(v, now)
                    if tblClear then explicitClear = true end
                    if d == 0 then
                        if tblEnd ~= nil then topEnd = tblEnd end
                        if tblInactive then topInactive = true end
                    end
                    local nextEnd = (tblEnd ~= nil) and tblEnd or ctxEnd
                    local nextInactive = tblInactive or ctxInactive
                    local localFound = false
                    for _, val in pairs(v) do
                        if type(val) == "string" then
                            local n, m = resolveModInfo(val, false)
                            if n then
                                localFound = true
                                recordMatch(n, m, nextEnd, nextInactive)
                            end
                        end
                    end
                    for k, val in pairs(v) do
                        if type(val) == "table" then
                            if type(k) == "string" then
                                local kn, km = resolveModInfo(k, false)
                                if kn then
                                    local subEnd, subInactive, _, subHasState = readTableTimingAndState(val, now)
                                    if subHasState then
                                        recordMatch(kn, km, (subEnd ~= nil) and subEnd or nextEnd, subInactive or nextInactive)
                                    end
                                end
                            end
                            scan(val, d + 1, localFound and nextEnd or ctxEnd, localFound and nextInactive or ctxInactive)
                        elseif not localFound and type(val) ~= "string" then
                            scan(val, d + 1, ctxEnd, ctxInactive)
                        end
                    end
                elseif t ~= "nil" then
                    allEmptyTables = false
                end
            end

            for i = 1, argCount do
                scan(select(i, ...), 0, nil, false)
            end

            if foundName then
                local resolvedEnd = (foundEnd ~= nil) and foundEnd or topEnd
                local isSameBackup = (lastRemoteMod.name ~= nil and string.lower(lastRemoteMod.name) == string.lower(foundName))
                local isSameMod = (modTracker.name ~= nil and string.lower(modTracker.name) == string.lower(foundName))

                if foundInactive or (resolvedEnd ~= nil and resolvedEnd <= now) then
                    if isSameBackup then clearRemoteBackup() end
                    if isSameMod then
                        clearModTracker()
                        restoreRemoteBackupIfActive(now)
                    end
                    return
                end

                local backupActive = isEntryActive(lastRemoteMod, now)
                local curActive = isEntryActive(modTracker, now)

                local backupEnds = resolvedEnd or ((isSync and isSameBackup and backupActive) and lastRemoteMod.endsAt or (now + 300))
                if (not backupActive) or isSameBackup or foundMult >= (tonumber(lastRemoteMod.mult) or 0) then
                    lastRemoteMod.name = foundName
                    lastRemoteMod.mult = foundMult
                    lastRemoteMod.endsAt = backupEnds
                end

                local newEnds = resolvedEnd or ((isSync and isSameMod and curActive) and modTracker.endsAt or (now + 300))
                if (not curActive) or isSameMod or foundMult >= (tonumber(modTracker.mult) or 0) then
                    modTracker.name = foundName
                    modTracker.mult = foundMult
                    modTracker.endsAt = newEnds
                    modTracker.source = "remote"
                    modTracker.sourceInst = nil
                end
            elseif isSync and ((not hasAnyNonNil) or allEmptyTables or explicitClear or topInactive) then
                clearRemoteBackup()
                if modTracker.source == "remote" or explicitClear then
                    clearModTracker()
                end
            end
        end

        if Rem.EvStarted and Rem.EvStarted:IsA("RemoteEvent") then
            bind(Rem.EvStarted.OnClientEvent, function(...)
                ingestEventPayload(false, ...)
            end, "Events.EvStarted")
        end
        if Rem.EvSync and Rem.EvSync:IsA("RemoteEvent") then
            bind(Rem.EvSync.OnClientEvent, function(...)
                ingestEventPayload(true, ...)
            end, "Events.EvSync")
        end
        if Rem.EvEnded and Rem.EvEnded:IsA("RemoteEvent") then
            bind(Rem.EvEnded.OnClientEvent, function(...)
                local n = select("#", ...)
                if logDiag then
                    logDiag("INFO", "Events.EvEnded", serializeVarargs(n, ...))
                end
                local now = getServerNow()
                local hasMeaningful = false
                for i = 1, n do
                    local v = select(i, ...)
                    if type(v) == "table" then
                        if next(v) ~= nil then hasMeaningful = true; break end
                    elseif v ~= nil then
                        hasMeaningful = true; break
                    end
                end
                if not hasMeaningful then
                    clearRemoteBackup()
                    clearModTracker()
                    return
                end
                local matchedBackup, matchedMod = false, false
                for i = 1, n do
                    local v = select(i, ...)
                    if not matchedBackup and lastRemoteMod.name and matchesAnyArg(v, lastRemoteMod.name, 0, {}) then
                        matchedBackup = true
                    end
                    if not matchedMod and modTracker.name and matchesAnyArg(v, modTracker.name, 0, {}) then
                        matchedMod = true
                    end
                end
                if matchedBackup then clearRemoteBackup() end
                if matchedMod then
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
                        if logDiag then
                            logDiag("INFO", "Events.WorkspaceMod", ch.Name .. " -> " .. n .. " " .. tostring(m) .. "x")
                        end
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
                lastSyncReqTick = os.clock()
                safeCall("Events.RequestSync", function() Rem.EvRequestSync:FireServer() end)
            end)
        end

        task.spawn(function()
            while State.alive do
                task.wait(10)
                local ok, err = pcall(function()
                    local now = getServerNow()
                    if lastRemoteMod.name and lastRemoteMod.endsAt <= now then
                        clearRemoteBackup()
                    end
                    if modTracker.name and modTracker.endsAt <= now then
                        if logDiag then
                            logDiag("INFO", "Events.ModExpired", tostring(modTracker.name) .. " expired")
                        end
                        clearModTracker()
                        restoreRemoteBackupIfActive(now)
                    end
                    if modTracker.name and Rem.EvRequestSync and Rem.EvRequestSync:IsA("RemoteEvent") then
                        if (os.clock() - lastSyncReqTick) >= 20 then
                            lastSyncReqTick = os.clock()
                            safeCall("Events.PeriodicSync", function() Rem.EvRequestSync:FireServer() end)
                        end
                    end
                end)
                if not ok and logDiag then
                    logDiag("ERR", "Events.SyncLoop", err)
                end
            end
        end)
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
    ctx.checkBossLavaBox = checkBossLavaBox
    ctx.rayCheckWall = rayCheckWall
    ctx.findAvoidDir = findAvoidDir
    ctx.pickNextGroundBall = pickNextGroundBall
    ctx.computeTrackDir = computeTrackDir
end