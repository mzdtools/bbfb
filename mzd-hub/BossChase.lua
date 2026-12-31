-- =====================================================================
--  MzD Hub v4.2 | BossChase.lua
--  Boss, Lucky Oni & Meteor tracking, SetSpeedScale hook, pure-math
--  rotated OBB check for BossLava + BossTarget, safe BossNoclip
--  (BossLava bypass + BossDeco/player collision off) & dynamic WalkSpeed.
-- =====================================================================
return function(ctx)
    local Players = ctx.Players
    local ReplicatedStorage = ctx.ReplicatedStorage
    local RunService = ctx.RunService
    local Workspace = ctx.Workspace
    local LocalPlayer = ctx.LocalPlayer
    local cfg = ctx.cfg
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Rem = ctx.Rem
    local Mods = ctx.Mods
    local bind = ctx.bind
    local onCleanup = ctx.onCleanup
    local logDiag = ctx.logDiag
    local safeCall = ctx.safeCall
    local isPosInBlastZone = ctx.isPosInBlastZone
    local isPlayerInBlastZone = ctx.isPlayerInBlastZone
    local isBossActive = ctx.isBossActive
    local isLuckyOniActive = ctx.isLuckyOniActive
    local getActiveEventReason = ctx.getActiveEventReason

    local function getTargetBossWS()
        local spdLvl = tonumber(LocalPlayer:GetAttribute("SpeedLevel")) or 0
        local nat = 40 + spdLvl * 3
        if Mods.SpeedUpgradeConfig and Mods.SpeedUpgradeConfig.GetChaseSpeed then
            local okS, resS = pcall(Mods.SpeedUpgradeConfig.GetChaseSpeed, Mods.SpeedUpgradeConfig, spdLvl)
            if okS and type(resS) == "number" then
                nat = resS
            end
        end
        local cfgWS = tonumber(TUNING.BossTargetWS) or 520
        return math.clamp(math.max(cfgWS, nat * 1.25), 200, 620)
    end

    -- Block Boss slowdowns without letting origSetSpeedScale reset WalkSpeed.
    local origSetSpeedScale = nil
    if Mods.ChaseClient and type(Mods.ChaseClient.SetSpeedScale) == "function" then
        origSetSpeedScale = Mods.ChaseClient.SetSpeedScale
        Mods.ChaseClient.SetSpeedScale = function(scale, ...)
            local shouldBlock = State.alive
                and (cfg.BossAvoidWalls or cfg.BossNoclip)
                and isBossActive()
                and type(scale) == "number"
                and scale < 1
            if shouldBlock then
                if Mods.ChaseState then
                    Mods.ChaseState.speedScale = 1
                end
                local char = LocalPlayer.Character
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                local tgtWS = getTargetBossWS()
                if hum and cfg.BossStepAssist and hum.WalkSpeed < tgtWS then
                    hum.WalkSpeed = tgtWS
                end
                return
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
    local meteorAir = { items = {} }

    local function countGroundBallsLeft()
        local n = 0
        for _, b in pairs(bossGround.balls) do
            if not b.hit then
                n = n + 1
            end
        end
        return n
    end

    local function countAirTargetsLeft()
        local n = 0
        for _, b in pairs(bossAir.balls) do
            if not b.consumed then
                n = n + 1
            end
        end
        for _, f in pairs(oniAir.fruits) do
            if not f.consumed then
                n = n + 1
            end
        end
        for _, m in pairs(meteorAir.items) do
            if not m.consumed then
                n = n + 1
            end
        end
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

    -- Safe Boss obstacle noclip: remove local BossLava walls (stops wallTouched knockback)
    -- and disable CanCollide on BossDeco/players without touching track floors or InvisibleWalls.
    local watchedFX = setmetatable({}, { __mode = "k" })
    local savedDecoCollide = {}
    local noclipActive = false

    local function restoreDecoCollide()
        noclipActive = false
        for part in pairs(savedDecoCollide) do
            if part and part.Parent then
                part.CanCollide = true
            end
        end
        table.clear(savedDecoCollide)
    end

    local function handleBossFXChild(ch)
        if not (State.alive and cfg.BossNoclip and isBossActive()) then
            return
        end
        if ch and ch.Name == "BossLava" then
            task.defer(function()
                if State.alive and cfg.BossNoclip and ch and ch.Parent then
                    ch:Destroy()
                    State.bossWallDodges = State.bossWallDodges + 1
                end
            end)
        end
    end

    local function attachBossFX(fx)
        if not fx then
            return
        end
        if not watchedFX[fx] then
            watchedFX[fx] = true
            bind(fx.ChildAdded, handleBossFXChild, "Events.BossFXChild")
        end
        if cfg.BossNoclip and isBossActive() then
            for _, ch in ipairs(fx:GetChildren()) do
                if ch.Name == "BossLava" then
                    handleBossFXChild(ch)
                end
            end
        end
    end

    attachBossFX(Workspace:FindFirstChild("BossChaseFX"))
    bind(Workspace.ChildAdded, function(ch)
        if ch and ch.Name == "BossChaseFX" then
            attachBossFX(ch)
        end
    end, "Events.BossFXAdded")

    onCleanup(function()
        restoreDecoCollide()
        stopBossGround()
        table.clear(meteorAir.items)
        table.clear(oniAir.fruits)
        table.clear(bossAir.balls)
    end)

    local function engageEventMode(reason)
        if not reason then
            return
        end
        if not State.pendingEventReturn then
            State.pendingEventReturn = true
            local retSrc = "none"
            if not State.eventReturnCF then
                if State.homeCF and not isPosInBlastZone(State.homeCF.Position, TUNING.BlastZoneReturnMargin) then
                    State.eventReturnCF = State.homeCF
                    retSrc = "homeCF"
                elseif State.trainReturnCF and not isPosInBlastZone(State.trainReturnCF.Position, TUNING.BlastZoneReturnMargin) then
                    State.eventReturnCF = State.trainReturnCF
                    retSrc = "trainReturnCF"
                elseif State.lastTrainCF and not isPosInBlastZone(State.lastTrainCF.Position, TUNING.BlastZoneReturnMargin) then
                    State.eventReturnCF = State.lastTrainCF
                    retSrc = "lastTrainCF"
                else
                    local char = LocalPlayer.Character
                    local hrp = char and char:FindFirstChild("HumanoidRootPart")
                    if hrp and not isPlayerInBlastZone(hrp.Position) then
                        State.eventReturnCF = hrp.CFrame
                        retSrc = "hrpCF"
                    end
                end
            else
                retSrc = "existingEventCF"
            end

            State.trainReturnCF = nil
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hum then
                safeCall("Events.UnequipTools", function()
                    hum:UnequipTools()
                end)
            end
            State.lastSyncedBook = nil
            State.needsZoneReset = true
            State.forceHardReset = false
            if logDiag then
                logDiag("INFO", "Events.Engage", reason .. " (retSrc=" .. retSrc .. ")")
            end
        end

        if State.lastEventReason ~= reason then
            State.lastEventReason = reason
            if reason == "BOSS EVENT" then
                State.bossEventsJoined = State.bossEventsJoined + 1
            elseif reason == "LUCKY ONI" then
                State.oniEventsJoined = State.oniEventsJoined + 1
            elseif reason ~= "CANDY STORM" then
                State.modEventsJoined = State.modEventsJoined + 1
            end
        end
    end

    local function isHazardName(ln)
        local isAllowedProp = string.find(ln, "bossprop", 1, true)
            or string.find(ln, "pickup", 1, true)
            or string.find(ln, "collect", 1, true)
            or string.find(ln, "floor", 1, true)
            or string.find(ln, "ground", 1, true)
            or string.find(ln, "road", 1, true)
            or string.find(ln, "track", 1, true)
            or string.find(ln, "ramp", 1, true)
            or string.find(ln, "zone", 1, true)
            or string.find(ln, "baseplate", 1, true)
        if isAllowedProp then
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
        if not (hit and hit.Instance) then
            return false
        end
        local ln = string.lower(hit.Instance.Name)
        if string.find(ln, "bossprop", 1, true) or string.find(ln, "pickup", 1, true) or string.find(ln, "ring", 1, true) then
            return false
        end
        return hit.Instance.CanCollide and hit.Normal.Y < 0.35
    end

    -- Exact 2D segment-vs-origin-centered-box check in local space
    local function segHitsLocalBoxXZ(fX, fZ, tX, tZ, hx, hz)
        local tmin = 0
        local tmax = 1
        local dx = tX - fX

        if math.abs(dx) < 1e-6 then
            if fX < -hx or fX > hx then
                return false
            end
        else
            local inv = 1 / dx
            local t1 = (-hx - fX) * inv
            local t2 = (hx - fX) * inv
            if t1 > t2 then
                t1, t2 = t2, t1
            end
            tmin = math.max(tmin, t1)
            tmax = math.min(tmax, t2)
            if tmin > tmax then
                return false
            end
        end

        local dz = tZ - fZ
        if math.abs(dz) < 1e-6 then
            if fZ < -hz or fZ > hz then
                return false
            end
        else
            local inv = 1 / dz
            local t1 = (-hz - fZ) * inv
            local t2 = (hz - fZ) * inv
            if t1 > t2 then
                t1, t2 = t2, t1
            end
            tmin = math.max(tmin, t1)
            tmax = math.min(tmax, t2)
            if tmin > tmax then
                return false
            end
        end
        return true
    end

    -- Pure-math XZ OBB check for BOTH BossLava walls and incoming BossTarget markers
    local function checkBossLavaBox(fromPos, toPos, pad)
        local fx = Workspace:FindFirstChild("BossChaseFX")
        if not fx then
            return nil
        end
        local chaseCfg = Mods.BossEventConfig and Mods.BossEventConfig.Chase
        local coreHW = ((chaseCfg and chaseCfg.WallWidth) or 22) * 0.5
        local coreHD = ((chaseCfg and chaseCfg.WallDepth) or 3) * 0.5
        local extraPad = pad or 3.0
        local hw = coreHW + extraPad
        local hd = coreHD + extraPad
        local hh = ((chaseCfg and chaseCfg.WallHeight) or 16) + 2
        local minY = math.min(fromPos.Y, toPos.Y)
        local maxY = math.max(fromPos.Y, toPos.Y)

        for _, m in ipairs(fx:GetChildren()) do
            local mn = m.Name
            local isWallOrTarget = (mn == "BossLava" or mn == "BossTarget") and m:IsA("PVInstance")
            if isWallOrTarget then
                local cf = nil
                if m:IsA("BasePart") then
                    cf = m.CFrame
                else
                    local baseP = m:FindFirstChildWhichIsA("BasePart")
                    if baseP then
                        cf = baseP.CFrame
                    else
                        cf = m:GetPivot()
                    end
                end
                local p = cf.Position
                if minY <= (p.Y + hh) and maxY >= (p.Y - 4) then
                    local rx = cf.RightVector.X
                    local rz = cf.RightVector.Z
                    local rLen = math.sqrt(rx * rx + rz * rz)
                    local lx = cf.LookVector.X
                    local lz = cf.LookVector.Z
                    local lLen = math.sqrt(lx * lx + lz * lz)

                    if rLen > 0.01 and lLen > 0.01 then
                        rx = rx / rLen
                        rz = rz / rLen
                        lx = lx / lLen
                        lz = lz / lLen
                    else
                        rx = 1
                        rz = 0
                        lx = 0
                        lz = -1
                    end

                    local dfx = fromPos.X - p.X
                    local dfz = fromPos.Z - p.Z
                    local dtx = toPos.X - p.X
                    local dtz = toPos.Z - p.Z

                    local fX = dfx * rx + dfz * rz
                    local fZ = dfx * lx + dfz * lz
                    local tX = dtx * rx + dtz * rz
                    local tZ = dtx * lx + dtz * lz

                    if segHitsLocalBoxXZ(fX, fZ, tX, tZ, coreHW, coreHD) then
                        local norm
                        if math.abs(fX) / coreHW > math.abs(fZ) / coreHD then
                            norm = Vector3.new(fX >= 0 and rx or -rx, 0, fX >= 0 and rz or -rz)
                        else
                            norm = Vector3.new(fZ >= 0 and lx or -lx, 0, fZ >= 0 and lz or -lz)
                        end
                        return { Instance = m, Normal = norm }
                    end

                    if segHitsLocalBoxXZ(fX, fZ, tX, tZ, hw, hd) then
                        local insidePad = math.abs(fX) <= hw and math.abs(fZ) <= hd
                        local hitNorm
                        if math.abs(fX) / hw > math.abs(fZ) / hd then
                            hitNorm = Vector3.new(fX >= 0 and rx or -rx, 0, fX >= 0 and rz or -rz)
                        else
                            hitNorm = Vector3.new(fZ >= 0 and lx or -lx, 0, fZ >= 0 and lz or -lz)
                        end
                        if not insidePad then
                            return { Instance = m, Normal = hitNorm }
                        end
                        local dFrom = math.max(math.abs(fX) / hw, math.abs(fZ) / hd)
                        local dTo = math.max(math.abs(tX) / hw, math.abs(tZ) / hd)
                        if dTo <= dFrom then
                            return { Instance = m, Normal = hitNorm }
                        end
                    end
                end
            end
        end
        return nil
    end

    local function rayCheckWall(origin, flatDir, dist, _)
        return checkBossLavaBox(origin, origin + flatDir * dist, 3.5)
    end

    local function computeTrackDir(hrpPos)
        local chaseCfg = Mods.BossEventConfig and Mods.BossEventConfig.Chase
        if chaseCfg and typeof(chaseCfg.RunForward) == "Vector3" then
            local rf = Vector3.new(chaseCfg.RunForward.X, 0, chaseCfg.RunForward.Z)
            if rf.Magnitude > 0.01 then
                bossGround.trackOrigin = hrpPos
                bossGround.trackDir = rf.Unit
                return bossGround.trackDir
            end
        end

        local sumX = 0
        local sumZ = 0
        local cnt = 0
        for _, b in pairs(bossGround.balls) do
            if not b.hit then
                local dx = b.pos.X - hrpPos.X
                local dz = b.pos.Z - hrpPos.Z
                if (dx * dx + dz * dz) > 64 then
                    sumX = sumX + dx
                    sumZ = sumZ + dz
                    cnt = cnt + 1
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

        local bestDir = nil
        local bestScore = -math.huge

        local function tryAngles(baseDir, angles)
            for _, deg in ipairs(angles) do
                local rad = math.rad(deg)
                local cs = math.cos(rad)
                local sn = math.sin(rad)
                local cand = Vector3.new(
                    baseDir.X * cs - baseDir.Z * sn,
                    0,
                    baseDir.X * sn + baseDir.Z * cs
                ).Unit

                if cand:Dot(trackDir) >= 0.15 and not rayCheckWall(origin, cand, dist + 4, char) then
                    local sideOff = math.abs((origin + cand * dist).X - centerX)
                    local sidePen = 0
                    if sideOff > halfW then
                        sidePen = (sideOff - halfW) * 0.5
                    end
                    local sc = cand:Dot(trackDir) - sidePen
                    if sc > bestScore then
                        bestScore = sc
                        bestDir = cand
                    end
                end
            end
        end

        tryAngles(desiredFlatDir, { 25, -25, 45, -45, 65, -65, 78, -78 })
        if not bestDir then
            tryAngles(trackDir, { 35, -35, 55, -55, 72, -72, 82, -82 })
        end

        if bestDir then
            return bestDir, true, false
        end
        return trackDir, true, true
    end

    local function pickNextGroundBall(myPos, maxRange, forwardDir)
        local now = os.clock()
        local fDir = forwardDir or bossGround.trackDir
        local rightVec = nil
        if fDir then
            rightVec = fDir:Cross(Vector3.new(0, 1, 0)).Unit
        end

        local bestBall = nil
        local bestScore = math.huge
        local bestDist = maxRange or math.huge
        local touchR = math.min(tonumber(TUNING.BossBallTouchRadius) or 8.5, 8.5)
        local backTol = tonumber(TUNING.BossBallBackTolerance) or 0

        for _, b in pairs(bossGround.balls) do
            local isVisited = b.visitedAt and (now - b.visitedAt) < TUNING.BossBallVisitedCooldown
            if not b.hit and not isVisited then
                local delta = b.pos - myPos
                if math.abs(delta.Y) <= 18 then
                    local flat = Vector3.new(delta.X, 0, delta.Z)
                    local dist = flat.Magnitude
                    if dist <= touchR then
                        b.visitedAt = now
                    elseif dist < (maxRange or math.huge) then
                        local fwdDist = fDir and flat:Dot(fDir) or dist
                        if not fDir or fwdDist >= -backTol then
                            local sideOff = rightVec and math.abs(flat:Dot(rightVec)) or 0
                            local score = fDir and (math.max(0, fwdDist) + sideOff * 0.75) or dist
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

    bind(RunService.Stepped, function()
        local inRun = cfg.BossNoclip
            and isBossActive()
            and (State.bossRunActive or (Mods.ChaseState and Mods.ChaseState.state == "chasing" and not Mods.ChaseState.reachedSafe))

        if inRun then
            if not noclipActive then
                noclipActive = true
                local deco = Workspace:FindFirstChild("BossDeco")
                if deco then
                    for _, d in ipairs(deco:GetDescendants()) do
                        if d:IsA("BasePart") and d.CanCollide then
                            savedDecoCollide[d] = true
                            d.CanCollide = false
                        end
                    end
                end
            end
            local fx = Workspace:FindFirstChild("BossChaseFX")
            if fx then
                attachBossFX(fx)
            end
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer and plr.Character then
                    for _, d in ipairs(plr.Character:GetChildren()) do
                        if d:IsA("BasePart") and d.CanCollide then
                            d.CanCollide = false
                        end
                    end
                end
            end
        elseif noclipActive then
            restoreDecoCollide()
        end
    end, "Events.BossNoclipStep")

    bind(RunService.Heartbeat, function()
        local inChasing = cfg.BossStepAssist
            and isBossActive()
            and Mods.ChaseState
            and Mods.ChaseState.state == "chasing"
            and not Mods.ChaseState.reachedSafe
        if inChasing then
            if Mods.ChaseState.speedScale and Mods.ChaseState.speedScale < 1 then
                Mods.ChaseState.speedScale = 1
            end
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local tgtWS = getTargetBossWS()
            if hum and hum.Health > 0 and hum.WalkSpeed < tgtWS then
                hum.WalkSpeed = tgtWS
            end
        end
    end, "Events.BossSpeedKeepAlive")

    if Rem.ChasePropsSpawn and Rem.ChasePropsSpawn:IsA("RemoteEvent") then
        bind(Rem.ChasePropsSpawn.OnClientEvent, function(runId, propList)
            stopBossGround()
            if type(propList) ~= "table" then
                return
            end
            local collectId = Mods.BossEventConfig and Mods.BossEventConfig.Collect and Mods.BossEventConfig.Collect.Id
            bossGround.runId = runId
            local count = 0
            for idx, item in ipairs(propList) do
                if type(item) == "table" and typeof(item[2]) == "Vector3" and (not collectId or item[1] == collectId) then
                    bossGround.balls[idx] = {
                        pos = item[2],
                        hit = false,
                        visitedAt = nil,
                    }
                    count = count + 1
                end
            end
            bossGround.active = (count > 0)
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrp and count > 0 then
                computeTrackDir(hrp.Position)
            end
        end, "Events.ChasePropsSpawn")
    end

    if Rem.ChasePropsHit and Rem.ChasePropsHit:IsA("RemoteEvent") then
        bind(Rem.ChasePropsHit.OnClientEvent, function(runId, idx)
            if runId == bossGround.runId and bossGround.balls[idx] and not bossGround.balls[idx].hit then
                bossGround.balls[idx].hit = true
                State.bossGroundHits = State.bossGroundHits + 1
                State.bossBallsHit = State.bossBallsHit + 1
            end
        end, "Events.ChasePropsHit")
    end

    if Rem.BossFlightSpawn and Rem.BossFlightSpawn:IsA("RemoteEvent") then
        bind(Rem.BossFlightSpawn.OnClientEvent, function(posList)
            bossAir.balls = {}
            if type(posList) == "table" then
                for i, p in ipairs(posList) do
                    if typeof(p) == "Vector3" then
                        bossAir.balls[i] = {
                            Position = p,
                            MoveAmp = 0,
                            MoveSpeedHz = 0,
                            MovePhase = 0,
                            consumed = false,
                        }
                    end
                end
            end
        end, "Events.BossFlightSpawn")
    end

    if Rem.BossFlightHit and Rem.BossFlightHit:IsA("RemoteEvent") then
        bind(Rem.BossFlightHit.OnClientEvent, function(idx)
            if bossAir.balls[idx] and not bossAir.balls[idx].consumed then
                bossAir.balls[idx].consumed = true
                State.bossAirHits = State.bossAirHits + 1
                State.bossBallsHit = State.bossBallsHit + 1
            end
        end, "Events.BossFlightHit")
    end

    if Rem.MeteorsSpawn and Rem.MeteorsSpawn:IsA("RemoteEvent") then
        bind(Rem.MeteorsSpawn.OnClientEvent, function(list)
            meteorAir.items = {}
            if type(list) == "table" then
                for i, m in ipairs(list) do
                    if type(m) == "table" and typeof(m.Position) == "Vector3" then
                        meteorAir.items[i] = {
                            Position = m.Position,
                            Golden = (m.Golden == true),
                            MoveAmp = 0,
                            MoveSpeedHz = 0,
                            MovePhase = 0,
                            consumed = false,
                        }
                    end
                end
            end
        end, "Events.MeteorsSpawn")
    end

    if Rem.MeteorHit and Rem.MeteorHit:IsA("RemoteEvent") then
        bind(Rem.MeteorHit.OnClientEvent, function(idx)
            if idx and meteorAir.items[idx] then
                if not meteorAir.items[idx].consumed then
                    meteorAir.items[idx].consumed = true
                    State.meteorsHit = State.meteorsHit + 1
                end
            else
                State.meteorsHit = State.meteorsHit + 1
            end
        end, "Events.MeteorHit")
    end

    do
        local function extractFruitPositions(a, b)
            local list = nil
            if type(a) == "table" then
                list = a
            elseif type(b) == "table" then
                list = b
            end
            if not list then
                return
            end
            oniAir.fruits = {}
            for i, item in ipairs(list) do
                local pos = nil
                if typeof(item) == "Vector3" then
                    pos = item
                elseif type(item) == "table" then
                    if typeof(item.Position) == "Vector3" then
                        pos = item.Position
                    elseif typeof(item.pos) == "Vector3" then
                        pos = item.pos
                    elseif typeof(item[2]) == "Vector3" then
                        pos = item[2]
                    elseif typeof(item[1]) == "Vector3" then
                        pos = item[1]
                    end
                end
                if pos then
                    oniAir.fruits[i] = {
                        Position = pos,
                        MoveAmp = 0,
                        MoveSpeedHz = 0,
                        MovePhase = 0,
                        consumed = false,
                    }
                end
            end
        end

        if Rem.OniFruitsSpawn and Rem.OniFruitsSpawn:IsA("RemoteEvent") then
            bind(Rem.OniFruitsSpawn.OnClientEvent, extractFruitPositions, "Events.OniFruitsSpawn")
        end

        if Rem.OniFruitHit and Rem.OniFruitHit:IsA("RemoteEvent") then
            bind(Rem.OniFruitHit.OnClientEvent, function(a, b)
                local idx = nil
                if type(a) == "number" then
                    idx = a
                elseif type(b) == "number" then
                    idx = b
                end
                if idx and oniAir.fruits[idx] then
                    if not oniAir.fruits[idx].consumed then
                        oniAir.fruits[idx].consumed = true
                        State.oniFruitsHit = State.oniFruitsHit + 1
                    end
                elseif idx == nil then
                    State.oniFruitsHit = State.oniFruitsHit + 1
                end
            end, "Events.OniFruitHit")
        end
    end

    bind(ReplicatedStorage:GetAttributeChangedSignal("BossActive"), function()
        if isBossActive() then
            attachBossFX(Workspace:FindFirstChild("BossChaseFX"))
            local r = getActiveEventReason()
            if r then
                engageEventMode(r)
            end
        else
            restoreDecoCollide()
            stopBossGround()
            bossAir.balls = {}
        end
    end, "Events.BossActiveChanged")

    bind(ReplicatedStorage:GetAttributeChangedSignal("LuckyOniActive"), function()
        if isLuckyOniActive() then
            local r = getActiveEventReason()
            if r then
                engageEventMode(r)
            end
        else
            oniAir.fruits = {}
        end
    end, "Events.OniActiveChanged")

    ctx.bossGround = bossGround
    ctx.bossAir = bossAir
    ctx.oniAir = oniAir
    ctx.meteorAir = meteorAir
    ctx.getTargetBossWS = getTargetBossWS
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