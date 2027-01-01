-- =====================================================================
--  MzD Hub v4.2 | BlastBoss.lua
--  Auto Blast, RingsBar steering (Oni > Boss > Golden Meteors > Meteors >
--  Rings), smart Boss walk-back (no spawning abort, fixed Finish-rush,
--  finishActiveChase before base return, Stampede auto-jump & BossNoclip).
-- =====================================================================
return function(ctx)
    local Workspace = ctx.Workspace
    local LocalPlayer = ctx.LocalPlayer
    local PlayerGui = ctx.PlayerGui
    local cfg = ctx.cfg
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Rem = ctx.Rem
    local Mods = ctx.Mods
    local Hooks = ctx.Hooks
    local bind = ctx.bind
    local onCleanup = ctx.onCleanup
    local disableAndTrackConn = ctx.disableAndTrackConn
    local logDiag = ctx.logDiag
    local safeCall = ctx.safeCall
    local getRayParams = ctx.getRayParams
    local getBlastPart = ctx.getBlastPart
    local isPosInBlastZone = ctx.isPosInBlastZone
    local getServerNow = ctx.getServerNow
    local isBossActive = ctx.isBossActive
    local getActiveEventReason = ctx.getActiveEventReason
    local isBlastFarmingActive = ctx.isBlastFarmingActive
    local equipBestBookNow = ctx.equipBestBookNow
    local invalidateBookSync = ctx.invalidateBookSync
    local bossGround = ctx.bossGround
    local bossAir = ctx.bossAir
    local oniAir = ctx.oniAir
    local meteorAir = ctx.meteorAir
    local getTargetBossWS = ctx.getTargetBossWS
    local countGroundBallsLeft = ctx.countGroundBallsLeft
    local stopBossGround = ctx.stopBossGround
    local engageEventMode = ctx.engageEventMode
    local findAvoidDir = ctx.findAvoidDir
    local pickNextGroundBall = ctx.pickNextGroundBall
    local computeTrackDir = ctx.computeTrackDir

    local ringSteer = {
        rings = {},
        spawnTime = 0,
        autoDir = 0,
        prevSide = nil,
        prevClock = 0,
        smoothLatVel = 0,
    }

    local function isInAnyChase()
        if LocalPlayer:GetAttribute("InChase") == true then
            return true
        end
        local cs = Mods.ChaseState
        if cs and (cs.state == "spawning" or cs.state == "chasing" or cs.state == "ending") and not cs.reachedSafe then
            return true
        end
        return false
    end

    local function getClosestDangerDist(myPos)
        local best = math.huge
        local cs = Mods.ChaseState
        if cs then
            if cs.killTouchPart and cs.killTouchPart.Parent then
                local dx = myPos.X - cs.killTouchPart.Position.X
                local dz = myPos.Z - cs.killTouchPart.Position.Z
                best = math.min(best, math.sqrt(dx * dx + dz * dz))
            end
            if type(cs.zombieEntries) == "table" then
                for _, z in ipairs(cs.zombieEntries) do
                    if z.model and z.model.Parent then
                        local okP, piv = pcall(function()
                            return z.model:GetPivot()
                        end)
                        if okP and piv then
                            local dx = myPos.X - piv.Position.X
                            local dz = myPos.Z - piv.Position.Z
                            best = math.min(best, math.sqrt(dx * dx + dz * dz))
                        end
                    end
                end
            end
        end
        return best
    end

    local function isStampedeRingActive()
        local fx = Workspace:FindFirstChild("BossChaseFX")
        local r = fx and fx:FindFirstChild("BossStampedeRing")
        if r then
            local rk = r:FindFirstChild("Rock")
            if rk and rk:IsA("BasePart") and rk.Position.Y > -200 then
                return true
            end
        end
        return false
    end

    local function hasPendingIn(tbl)
        for _, item in pairs(tbl) do
            if type(item) == "table" and not item.consumed then
                return true
            end
        end
        return false
    end

    local function hasPendingAirTargets()
        local hasRings = hasPendingIn(ringSteer.rings)
        local hasBoss = cfg.BossBallMagnet and hasPendingIn(bossAir.balls)
        local hasOni = cfg.AutoOniEvent and hasPendingIn(oniAir.fruits)
        local hasMeteors = cfg.AutoMeteors and meteorAir and hasPendingIn(meteorAir.items)
        return hasRings or hasBoss or hasOni or hasMeteors
    end

    local function pickClosestAhead(tbl, curPos, fwd, bestFwdLimit)
        local bestTarget = nil
        local bestFwd = bestFwdLimit or math.huge
        for _, item in pairs(tbl) do
            if type(item) == "table" and not item.consumed and item.Position then
                local fd = (item.Position - curPos):Dot(fwd)
                if fd > 1 and fd < bestFwd then
                    bestFwd = fd
                    bestTarget = item
                end
            end
        end
        return bestTarget, bestFwd
    end

    local function pickBestMeteor(curPos, fwd, bestFwdLimit)
        if not meteorAir then
            return nil, bestFwdLimit or math.huge
        end
        local bestGold = nil
        local bestGoldFwd = bestFwdLimit or math.huge
        local bestNorm = nil
        local bestNormFwd = bestFwdLimit or math.huge

        for _, m in pairs(meteorAir.items) do
            if type(m) == "table" and not m.consumed and m.Position then
                local fd = (m.Position - curPos):Dot(fwd)
                if fd > 1 then
                    if m.Golden and fd < bestGoldFwd then
                        bestGold = m
                        bestGoldFwd = fd
                    elseif fd < bestNormFwd then
                        bestNorm = m
                        bestNormFwd = fd
                    end
                end
            end
        end

        if bestGold then
            return bestGold, bestGoldFwd
        end
        return bestNorm, bestNormFwd
    end

    if Rem.RingsSpawn and Rem.RingsSpawn:IsA("RemoteEvent") then
        bind(Rem.RingsSpawn.OnClientEvent, function(list, _, serverT)
            ringSteer.rings = {}
            ringSteer.spawnTime = serverT or getServerNow()
            ringSteer.autoDir = 0
            ringSteer.prevSide = nil
            ringSteer.smoothLatVel = 0
            if type(list) == "table" then
                for i, item in pairs(list) do
                    if type(item) == "table" and item.Position then
                        ringSteer.rings[i] = {
                            Position = item.Position,
                            MoveAmp = tonumber(item.MoveAmp) or 0,
                            MoveSpeedHz = tonumber(item.MoveSpeedHz) or 0,
                            MovePhase = tonumber(item.MovePhase) or 0,
                            consumed = false,
                        }
                    end
                end
            end
        end, "Blast.RingsSpawn")
    end

    if Rem.RingHit and Rem.RingHit:IsA("RemoteEvent") then
        bind(Rem.RingHit.OnClientEvent, function(idx)
            State.ringsHit = State.ringsHit + 1
            if ringSteer.rings[idx] then
                ringSteer.rings[idx].consumed = true
            end
        end, "Blast.RingHit")
    end

    if Rem.BlastLanded and Rem.BlastLanded:IsA("RemoteEvent") then
        bind(Rem.BlastLanded.OnClientEvent, function()
            ringSteer.rings = {}
            bossAir.balls = {}
            oniAir.fruits = {}
            if meteorAir then
                meteorAir.items = {}
            end
            ringSteer.autoDir = 0
            ringSteer.prevSide = nil
            ringSteer.smoothLatVel = 0
        end, "Blast.BlastLanded")
    end

    if Mods.RingsBar then
        Hooks.origGetSteerDir = Mods.RingsBar.GetSteerDir
        Hooks.origUpdateBar = Mods.RingsBar.UpdateBar
        onCleanup(function()
            if Mods.RingsBar then
                if Hooks.origGetSteerDir then
                    Mods.RingsBar.GetSteerDir = Hooks.origGetSteerDir
                end
                if Hooks.origUpdateBar then
                    Mods.RingsBar.UpdateBar = Hooks.origUpdateBar
                end
            end
        end)

        Mods.RingsBar.GetSteerDir = function()
            if State.alive and isBlastFarmingActive() and hasPendingAirTargets() then
                return ringSteer.autoDir
            end
            if Hooks.origGetSteerDir then
                return Hooks.origGetSteerDir()
            end
            return 0
        end

        Mods.RingsBar.UpdateBar = function(curPos, launchForward, extra)
            if State.alive and isBlastFarmingActive() and curPos and hasPendingAirTargets() then
                local fwd = Vector3.new(0, 0, 1)
                if launchForward and launchForward.Magnitude > 0.01 then
                    fwd = launchForward.Unit
                end
                local rightVec = fwd:Cross(Vector3.new(0, 1, 0))
                if rightVec.Magnitude > 0.01 then
                    rightVec = rightVec.Unit
                else
                    rightVec = Vector3.new(-1, 0, 0)
                end

                local bestTarget = nil
                if cfg.AirTargetClosestFirst then
                    local bestFwd = math.huge
                    if cfg.AutoOniEvent then
                        bestTarget, bestFwd = pickClosestAhead(oniAir.fruits, curPos, fwd, bestFwd)
                    end
                    if cfg.BossBallMagnet then
                        local cand, candFwd = pickClosestAhead(bossAir.balls, curPos, fwd, bestFwd)
                        if cand then
                            bestTarget = cand
                            bestFwd = candFwd
                        end
                    end
                    if cfg.AutoMeteors and meteorAir then
                        local mCand, mFwd = pickClosestAhead(meteorAir.items, curPos, fwd, bestFwd)
                        if mCand then
                            bestTarget = mCand
                            bestFwd = mFwd
                        end
                    end
                    local rCand = pickClosestAhead(ringSteer.rings, curPos, fwd, bestFwd)
                    if rCand then
                        bestTarget = rCand
                    end
                else
                    bestTarget = (cfg.AutoOniEvent and pickClosestAhead(oniAir.fruits, curPos, fwd))
                        or (cfg.BossBallMagnet and pickClosestAhead(bossAir.balls, curPos, fwd))
                        or (cfg.AutoMeteors and pickBestMeteor(curPos, fwd))
                        or pickClosestAhead(ringSteer.rings, curPos, fwd)
                end

                if bestTarget then
                    local targetPos = bestTarget.Position
                    if bestTarget.MoveAmp > 0 and bestTarget.MoveSpeedHz > 0 then
                        local srvNow = getServerNow() + 0.06
                        local ph = (srvNow - ringSteer.spawnTime) * (6.283185307179586 * bestTarget.MoveSpeedHz) + bestTarget.MovePhase
                        targetPos = targetPos + rightVec * (bestTarget.MoveAmp * math.sin(ph))
                    end
                    local now = os.clock()
                    local curSide = curPos:Dot(rightVec)
                    if ringSteer.prevSide ~= nil then
                        local dt = now - ringSteer.prevClock
                        if dt > 0.002 and dt < 0.25 then
                            local instVel = math.clamp((curSide - ringSteer.prevSide) / dt, -30, 30)
                            ringSteer.smoothLatVel = ringSteer.smoothLatVel + (instVel - ringSteer.smoothLatVel) * 0.45
                        end
                    end
                    ringSteer.prevSide = curSide
                    ringSteer.prevClock = now

                    local predErr = (targetPos - curPos):Dot(rightVec) - (ringSteer.smoothLatVel / 11)
                    if predErr > 1.0 then
                        ringSteer.autoDir = 1
                    elseif predErr < -1.0 then
                        ringSteer.autoDir = -1
                    else
                        ringSteer.autoDir = 0
                    end
                else
                    ringSteer.autoDir = 0
                end
            else
                ringSteer.autoDir = 0
            end

            if Hooks.origUpdateBar then
                return Hooks.origUpdateBar(curPos, launchForward, extra)
            end
        end
    end

    local slopeIgnoreBuf = {}
    local function getSafeSlopeCFrame(targetPos, ignoreChar, extraHeight)
        table.clear(slopeIgnoreBuf)
        if ignoreChar then
            table.insert(slopeIgnoreBuf, ignoreChar)
        end
        local bp = getBlastPart()
        if bp and not bp.CanCollide then
            table.insert(slopeIgnoreBuf, bp)
        end
        local params = getRayParams(slopeIgnoreBuf)
        local hit = Workspace:Raycast(targetPos + Vector3.new(0, 35, 0), Vector3.new(0, -90, 0), params)
        local h = extraHeight or 4.5
        if hit then
            return CFrame.new(hit.Position + Vector3.new(0, h, 0))
        end
        return CFrame.new(targetPos + Vector3.new(0, h + 2, 0))
    end

    local function getSafeAreaPos()
        local zones = Workspace:FindFirstChild("Zones")
        local bz = zones and zones:FindFirstChild("BlastZone")
        local sa = bz and bz:FindFirstChild("SafeArea")
        if sa and sa:IsA("BasePart") then
            return sa.Position
        end
        local bp = getBlastPart()
        if bp then
            return bp.Position
        end
        return nil
    end

    local function enterBlastZone(char, hrp, hum, zonePart, extraHeight, touchTag, waitSec)
        if not cfg.AutoBlast and getActiveEventReason() ~= nil then
            State.inEventZone = true
        end
        if hum then
            hum.Sit = false
            hum.PlatformStand = false
        end
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.CFrame = getSafeSlopeCFrame(zonePart.Position, char, extraHeight or 5.5)
        if firetouchinterest then
            safeCall(touchTag or "Blast.TouchEnter", firetouchinterest, hrp, zonePart, 0)
        end
        if waitSec and waitSec > 0 then
            task.wait(waitSec)
        end
    end

    local function cycleOutAndBackInZone()
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local zonePart = getBlastPart()
        if not (hrp and zonePart) then
            return
        end
        if isInAnyChase() then
            return
        end
        if not cfg.AutoBlast and getActiveEventReason() ~= nil then
            State.inEventZone = true
        end

        local halfExtent = math.max(zonePart.Size.X, zonePart.Size.Z) * 0.5 + 6
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.CFrame = getSafeSlopeCFrame(zonePart.Position - (zonePart.CFrame.LookVector * halfExtent), char, 4.5)
        if firetouchinterest then
            safeCall("Blast.TouchExit", firetouchinterest, hrp, zonePart, 1)
        end
        task.wait(TUNING.BlastZoneCycleWait)

        local insideCF = getSafeSlopeCFrame(zonePart.Position, char, 4.5)
        if hum and hum.WalkSpeed > 0 then
            hum.Sit = false
            hum.PlatformStand = false
            hum:MoveTo(insideCF.Position)
            local t0 = os.clock()
            local lastPos = hrp.Position
            while State.alive and LocalPlayer:GetAttribute("InBlastZone") ~= true and not isInAnyChase() and os.clock() - t0 < 1.4 do
                task.wait(0.15)
                if (hrp.Position - lastPos).Magnitude < 0.4 then
                    hum.Jump = true
                    hum:MoveTo(insideCF.Position)
                end
                lastPos = hrp.Position
            end
        end

        if State.alive and not isInAnyChase() and LocalPlayer:GetAttribute("InBlastZone") ~= true then
            enterBlastZone(char, hrp, hum, zonePart, 5.5, "Blast.TouchEnter", 0.15)
        end
    end

    local function ensureInBlastZone()
        if isInAnyChase() then
            return false
        end
        if LocalPlayer:GetAttribute("InBlastZone") == true then
            return true
        end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local zonePart = getBlastPart()
        if hrp and zonePart then
            enterBlastZone(char, hrp, hum, zonePart, 5.5, "Blast.TouchEnsure", 0.2)
        end
        return LocalPlayer:GetAttribute("InBlastZone") == true
    end

    local lastBossRunTick = 0

    local function finishActiveChase()
        local startT = os.clock()
        local lastMoveToT = 0
        local lastJumpTick = 0
        local lastPos = nil
        local lastProgressT = startT

        State.bossRunActive = true
        State.currentMode = "CHASE -> SAFE"

        local ok, err = pcall(function()
            while State.alive and isInAnyChase() do
                local cs = Mods.ChaseState
                local stateName = cs and cs.state
                if cs and cs.reachedSafe then
                    break
                end
                if (os.clock() - startT) > 35 then
                    break
                end

                local char = LocalPlayer.Character
                local hrp = char and char:FindFirstChild("HumanoidRootPart")
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                if not (char and hrp and hum and hum.Health > 0) then
                    break
                end

                if stateName == "spawning" or (hrp.Anchored and stateName ~= "chasing") then
                    startT = os.clock()
                    lastProgressT = startT
                    lastPos = nil
                    task.wait(0.05)
                    continue
                end

                if hrp.Anchored and stateName == "chasing" then
                    hrp.Anchored = false
                end
                if hum.Sit then hum.Sit = false end
                if hum.PlatformStand then hum.PlatformStand = false end
                if hum.WalkSpeed < 120 then
                    hum.WalkSpeed = 120
                end

                local goalPos = getSafeAreaPos()
                if not goalPos then
                    break
                end

                local myPos = hrp.Position
                local now = os.clock()
                local flashGui = PlayerGui:FindFirstChild("BossChaseFlash")
                local cue = flashGui and flashGui:FindFirstChild("BossCue")
                local cueJump = cue and cue.Text == "JUMP!" and cue.TextTransparency < 0.8
                if (cueJump or isStampedeRingActive()) and (now - lastJumpTick) > 0.4 then
                    lastJumpTick = now
                    hum.Jump = true
                end

                local dest = Vector3.new(goalPos.X, myPos.Y, goalPos.Z)
                if (now - lastMoveToT) >= 0.14 then
                    hum:MoveTo(dest)
                    lastMoveToT = now
                end

                if lastPos then
                    if (myPos - lastPos).Magnitude >= 0.4 then
                        lastProgressT = now
                    elseif (now - lastProgressT) > 0.35 and (now - lastJumpTick) > 0.4 then
                        lastJumpTick = now
                        hum.Jump = true
                    end
                end
                lastPos = myPos
                task.wait(0.04)
            end
        end)

        if not ok and logDiag then
            logDiag("ERR", "Boss.FinishChase", err)
        end
        State.bossRunActive = false
    end

    local function runBackCollectingBossBalls()
        local startT = os.clock()
        local lastProgressT = startT
        local lastMoveToT = 0
        local lastTargetPos = nil
        local lastPos = nil
        local wasDodging = false
        local savedWS = nil
        local lastJumpTick = 0
        local lookAheadDist = math.max(tonumber(TUNING.BossWallRayDist) or 34, 34)
        local runTick = tonumber(TUNING.BossRunTick) or 0.03
        local runTimeout = tonumber(TUNING.BossRunTimeout) or 35
        local stuckAbort = tonumber(TUNING.BossStuckAbortSec) or 4.0

        State.bossRunActive = true
        State.bossRuns = State.bossRuns + 1
        State.currentMode = "BOSS RUN"

        local ok, err = pcall(function()
            while State.alive and (isBlastFarmingActive() or isInAnyChase()) and cfg.BossBallMagnet and not State.blastInFlight do
                local cs = Mods.ChaseState
                local stateName = cs and cs.state
                local spawning = (stateName == "spawning")
                local chasing = (stateName == "chasing") and not (cs and cs.reachedSafe)
                if cs and cs.reachedSafe then
                    break
                end
                if not isBossActive() and countGroundBallsLeft() == 0 and not chasing and not spawning then
                    break
                end

                local char = LocalPlayer.Character
                local hrp = char and char:FindFirstChild("HumanoidRootPart")
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                if not (char and hrp and hum and hum.Health > 0) then
                    break
                end

                -- Wait cleanly through spawn cinematic without aborting or un-anchoring
                if spawning or (hrp.Anchored and not chasing) then
                    startT = os.clock()
                    lastProgressT = startT
                    lastPos = nil
                    task.wait(0.05)
                    continue
                end

                if (os.clock() - startT) > runTimeout then
                    break
                end

                if hrp.Anchored and chasing then
                    hrp.Anchored = false
                end
                if hum.Sit then
                    hum.Sit = false
                end
                if hum.PlatformStand then
                    hum.PlatformStand = false
                end

                if cfg.BossStepAssist then
                    local targetWS = getTargetBossWS and getTargetBossWS() or math.min(tonumber(TUNING.BossTargetWS) or 520, 620)
                    if savedWS == nil and hum.WalkSpeed >= 40 then
                        savedWS = hum.WalkSpeed
                    end
                    if hum.WalkSpeed < targetWS then
                        hum.WalkSpeed = targetWS
                    end
                end

                local now = os.clock()
                local flashGui = PlayerGui:FindFirstChild("BossChaseFlash")
                local cue = flashGui and flashGui:FindFirstChild("BossCue")
                local cueJump = cue and cue.Text == "JUMP!" and cue.TextTransparency < 0.8
                if (cueJump or isStampedeRingActive()) and (now - lastJumpTick) > 0.4 then
                    lastJumpTick = now
                    hum.Jump = true
                end

                local myPos = hrp.Position
                local trackDir = bossGround.trackDir or (computeTrackDir and computeTrackDir(myPos))
                if not trackDir then
                    local lv = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
                    if lv.Magnitude > 0.01 then
                        trackDir = lv.Unit
                    else
                        trackDir = Vector3.new(0, 0, -1)
                    end
                end

                -- After 8s of chasing (or after 2s grace if danger is within 30 studs), sprint straight to SafeArea
                local elapsedRun = now - startT
                local dangerDist = getClosestDangerDist(myPos)
                local rushFinish = chasing and (elapsedRun >= 8.0 or (elapsedRun >= 2.0 and dangerDist < 30))
                local targetBall = (not rushFinish) and pickNextGroundBall(myPos, math.huge, trackDir) or nil
                local goalPos = nil
                if targetBall then
                    goalPos = targetBall.pos
                elseif chasing then
                    goalPos = getSafeAreaPos()
                    if not goalPos then
                        break
                    end
                else
                    break
                end

                local flatToGoal = Vector3.new(goalPos.X - myPos.X, 0, goalPos.Z - myPos.Z)
                local dist = flatToGoal.Magnitude
                local arriveDist = targetBall and 4.0 or 1.0
                if dist <= arriveDist then
                    if targetBall then
                        targetBall.visitedAt = now
                        task.wait(0.02)
                        continue
                    else
                        break
                    end
                end

                local clampedForward = false
                local desiredDir = flatToGoal.Unit
                if desiredDir:Dot(trackDir) < 0.1 then
                    desiredDir = trackDir
                    clampedForward = true
                end

                local moveDir = desiredDir
                local dodged = false
                local needJump = false
                if cfg.BossAvoidWalls and not cfg.BossNoclip then
                    moveDir, dodged, needJump = findAvoidDir(myPos, desiredDir, lookAheadDist, char)
                    if dodged and not wasDodging then
                        State.bossWallDodges = State.bossWallDodges + 1
                    end
                    wasDodging = dodged
                    if needJump and (now - lastJumpTick) > 0.35 then
                        lastJumpTick = now
                        hum.Jump = true
                    end
                else
                    wasDodging = false
                end

                bossGround.preferredDir = moveDir
                local moveDest
                if dodged or clampedForward then
                    moveDest = Vector3.new(myPos.X + moveDir.X * 60, myPos.Y, myPos.Z + moveDir.Z * 60)
                else
                    moveDest = Vector3.new(goalPos.X, myPos.Y, goalPos.Z)
                end

                local shouldRefreshMoveTo = dodged
                    or clampedForward
                    or (now - lastMoveToT) >= 0.14
                    or not lastTargetPos
                    or (moveDest - lastTargetPos).Magnitude > 4
                if shouldRefreshMoveTo then
                    hum:MoveTo(moveDest)
                    lastMoveToT = now
                    lastTargetPos = moveDest
                end

                if lastPos then
                    if (myPos - lastPos).Magnitude >= 0.4 then
                        lastProgressT = now
                    else
                        local stuckDur = now - lastProgressT
                        if stuckDur > 0.25 and (now - lastJumpTick) > 0.35 then
                            lastJumpTick = now
                            hum.Jump = true
                        end
                        if stuckDur > stuckAbort then
                            break
                        end
                    end
                end
                lastPos = myPos
                task.wait(runTick)
            end
        end)

        if not ok and logDiag then
            logDiag("ERR", "Boss.RunLoop", err)
        end

        bossGround.preferredDir = nil
        State.bossRunActive = false
        lastBossRunTick = os.clock()
        safeCall("Boss.StopMove", function()
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            local stillChasing = isInAnyChase()
            if hum and savedWS and savedWS >= 40 and not stillChasing then
                hum.WalkSpeed = savedWS
            end
            if hum and hrp and not stillChasing and not isBlastFarmingActive() then
                hum:MoveTo(hrp.Position)
            end
        end)
    end

    local function isInventoryFull()
        local c = tonumber(LocalPlayer:GetAttribute("InventoryCount")) or 0
        local m = tonumber(LocalPlayer:GetAttribute("InventoryMax")) or 0
        return m > 0 and c >= m
    end

    local function checkAndSellIfFull()
        if not isInventoryFull() then
            return false
        end
        if cfg.AutoSellWhenFull and Rem.SellAll then
            State.currentMode = "VERKOPEN"
            safeCall("Blast.SellAll", function()
                Rem.SellAll:FireServer()
            end)
            task.wait(0.45)
        end
        return isInventoryFull()
    end

    local function cleanupDropUI(isBlast)
        safeCall("Blast.SetDropOpen", function()
            LocalPlayer:SetAttribute("DropOpen", false)
        end)
        local hud = PlayerGui:FindFirstChild("HUD")
        if hud then
            local rf = hud:FindFirstChild("RandomFrame")
            if rf then
                rf.Visible = false
            end
        end
        if isBlast or (not State.bossRunActive and not State.blastInFlight) then
            if Mods.BlastClient and Mods.BlastClient.RestoreFromReveal then
                safeCall("Blast.RestoreReveal", Mods.BlastClient.RestoreFromReveal, true)
            elseif Mods.RevealClient and Mods.RevealClient.RestoreFromReveal then
                safeCall("Blast.RestoreReveal", Mods.RevealClient.RestoreFromReveal, true)
            end
        end
    end

    local function hookDropRemote(inRemote, outRemote, isBlast)
        if not (inRemote and outRemote) then
            return
        end
        local disabledConns = {}
        if getconnections then
            safeCall("Blast.HookDropConns", function()
                for _, conn in ipairs(getconnections(inRemote.OnClientEvent)) do
                    local fn = conn.Function
                    local src = fn and debug.info(fn, "s") or ""
                    if string.find(src, "DropController") then
                        disableAndTrackConn(conn, disabledConns)
                    end
                end
            end)
        end

        bind(inRemote.OnClientEvent, function(data, ...)
            local capturedSeq = State.activeFlightSeq
            if isBlast then
                State.totalBlasts = State.totalBlasts + 1
                ringSteer.rings = {}
                bossAir.balls = {}
                oniAir.fruits = {}
                if meteorAir then
                    meteorAir.items = {}
                end
                ringSteer.autoDir = 0
            end

            if not cfg.SkipAllCutscenes then
                for _, conn in ipairs(disabledConns) do
                    if conn.Function then
                        task.spawn(conn.Function, data, ...)
                    end
                end
                if isBlast then
                    task.wait(0.2)
                    local t0 = os.clock()
                    while State.alive and LocalPlayer:GetAttribute("DropOpen") == true and capturedSeq == State.activeFlightSeq and (os.clock() - t0) < 10 do
                        task.wait(0.15)
                    end
                    if capturedSeq == State.activeFlightSeq then
                        State.blastInFlight = false
                        State.needsZoneReset = isBlastFarmingActive()
                        State.forceHardReset = false
                    end
                end
                if not isBlastFarmingActive() and State.inEventZone and cfg.ReturnAfterEvent and not cfg.AutoBlast then
                    State.pendingEventReturn = true
                end
                return
            end

            task.wait(TUNING.RevealSkipDelay)
            if not State.alive then
                return
            end
            safeCall("Blast.DropComplete", function()
                outRemote:FireServer()
            end)
            cleanupDropUI(isBlast)

            if isBlast and capturedSeq == State.activeFlightSeq then
                State.blastInFlight = false
                State.needsZoneReset = isBlastFarmingActive()
                State.forceHardReset = false
            end
            if not isBlastFarmingActive() and State.inEventZone and cfg.ReturnAfterEvent and not cfg.AutoBlast then
                State.pendingEventReturn = true
            end
        end, isBlast and "Blast.Reveal" or "Blast.DropPlay")
    end

    hookDropRemote(Rem.BlastReveal, Rem.RevealComplete, true)
    hookDropRemote(Rem.DropPlay, Rem.DropClaimed, false)

    if Rem.ChaseVisualShow and Rem.ChaseReady then
        local disabledChaseConns = {}
        if getconnections then
            safeCall("Blast.HookChaseConns", function()
                for _, conn in ipairs(getconnections(Rem.ChaseVisualShow.OnClientEvent)) do
                    disableAndTrackConn(conn, disabledChaseConns)
                end
            end)
        end

        bind(Rem.ChaseVisualShow.OnClientEvent, function(...)
            if not cfg.SkipAllCutscenes then
                for _, conn in ipairs(disabledChaseConns) do
                    if conn.Function then
                        task.spawn(conn.Function, ...)
                    end
                end
                return
            end

            State.chaseSkips = State.chaseSkips + 1
            task.wait(0.08)
            if not State.alive then
                return
            end

            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hrp then
                hrp.Anchored = false
            end
            safeCall("Blast.ResetCamera", function()
                local cam = Workspace.CurrentCamera
                if cam and hum then
                    cam.CameraType = Enum.CameraType.Custom
                    cam.CameraSubject = hum
                end
            end)
            safeCall("Blast.ChaseReady", function()
                Rem.ChaseReady:FireServer()
            end)
            if not isBlastFarmingActive() and State.inEventZone and cfg.ReturnAfterEvent and not cfg.AutoBlast then
                State.pendingEventReturn = true
            end
        end, "Blast.ChaseVisualShow")
    end

    if Rem.PlayerRestore then
        bind(Rem.PlayerRestore.OnClientEvent, function()
            stopBossGround()
            if isBlastFarmingActive() then
                State.needsZoneReset = true
                State.forceHardReset = false
            else
                State.needsZoneReset = false
                State.forceHardReset = false
                State.pendingEventReturn = true
                if logDiag then
                    logDiag("INFO", "Blast.PlayerRestore", "Event ended -> re-queued return to base")
                end
            end
        end, "Blast.PlayerRestore")
    end

    local latestNonce = nil
    local chargeWaiting = false
    if Rem.BlastChargeStarted then
        bind(Rem.BlastChargeStarted.OnClientEvent, function(nonce)
            if chargeWaiting then
                latestNonce = nonce
                chargeWaiting = false
            end
        end, "Blast.ChargeStarted")
    end

    local function getCapToSend()
        if Mods.BlastPowerEdit and Mods.BlastPowerEdit.GetCapToSend then
            local ok, cap = safeCall("Blast.GetCapToSend", Mods.BlastPowerEdit.GetCapToSend)
            if ok then
                return cap
            end
        end
        return -1
    end

    task.spawn(function()
        local pendingReturnSince = nil
        local returnStableSince = nil
        local lastReturnChar = nil
        local lastExitPulseTick = 0
        local loggedNoReturnCF = false
        local loggedRetryWarn = false
        local postReturnWatchUntil = nil
        local postReturnCF = nil
        local postReturnChar = nil
        local chargeFailCount = 0

        local function clearReturnWatch()
            postReturnWatchUntil = nil
            postReturnCF = nil
            postReturnChar = nil
        end

        while State.alive do
            local iterSeq = nil
            local ok, err = pcall(function()
                local evReason = getActiveEventReason()
                if isBlastFarmingActive() and Rem.RequestBlastCharge and Rem.FireBlast and not State.blastInFlight then
                    pendingReturnSince = nil
                    returnStableSince = nil
                    lastReturnChar = nil
                    loggedNoReturnCF = false
                    loggedRetryWarn = false
                    clearReturnWatch()

                    if evReason then
                        if not cfg.AutoBlast then
                            State.inEventZone = true
                        end
                        engageEventMode(evReason)
                    end

                    -- Never interrupt/teleport/charge during an active spawn or chase!
                    if isInAnyChase() then
                        chargeFailCount = 0
                        if cfg.BossBallMagnet and isBossActive() then
                            runBackCollectingBossBalls()
                        else
                            finishActiveChase()
                        end
                        return
                    end

                    if checkAndSellIfFull() then
                        task.wait(0.4)
                    else
                        if cfg.BossBallMagnet and isBossActive() and countGroundBallsLeft() > 0 and (os.clock() - lastBossRunTick) >= TUNING.BossRunCooldown then
                            runBackCollectingBossBalls()
                            if not isInAnyChase() then
                                State.needsZoneReset = true
                                State.forceHardReset = false
                            end
                        end

                        if State.alive and isBlastFarmingActive() and not isInAnyChase() and State.needsZoneReset then
                            local useHard = State.forceHardReset
                            State.needsZoneReset = false
                            State.forceHardReset = false
                            if not useHard and cfg.BossBallMagnet and isBossActive() and countGroundBallsLeft() > 0 and (os.clock() - lastBossRunTick) >= TUNING.BossRunCooldown then
                                runBackCollectingBossBalls()
                            else
                                State.currentMode = evReason or "FAST-TP"
                                cycleOutAndBackInZone()
                            end
                        end

                        if State.alive and isBlastFarmingActive() and not isInAnyChase() and LocalPlayer:GetAttribute("DropBusy") ~= true and ensureInBlastZone() then
                            if evReason then
                                State.currentMode = evReason
                            elseif isBossActive() then
                                State.currentMode = "BOSS BLAST"
                            else
                                State.currentMode = "FAST-TP"
                            end

                            latestNonce = nil
                            chargeWaiting = true
                            safeCall("Blast.RequestCharge", function()
                                Rem.RequestBlastCharge:FireServer()
                            end)

                            local deadline = os.clock() + TUNING.ChargeTimeout
                            while State.alive and latestNonce == nil and os.clock() < deadline and isBlastFarmingActive() and not isInAnyChase() do
                                task.wait(0.03)
                            end
                            chargeWaiting = false

                            if isInAnyChase() then
                                latestNonce = nil
                                chargeFailCount = 0
                                return
                            end

                            if State.alive and latestNonce ~= nil and isBlastFarmingActive() then
                                chargeFailCount = 0
                                local fireNonce = latestNonce
                                latestNonce = nil
                                State.flightSeq = State.flightSeq + 1
                                State.activeFlightSeq = State.flightSeq
                                local mySeq = State.flightSeq
                                iterSeq = mySeq
                                State.blastInFlight = true

                                safeCall("Blast.FireBlast", function()
                                    Rem.FireBlast:FireServer(cfg.BlastAccuracy, getCapToSend(), fireNonce)
                                end)

                                local fdl = os.clock() + TUNING.FlightTimeout
                                while State.alive and State.blastInFlight and State.activeFlightSeq == mySeq and os.clock() < fdl do
                                    task.wait(0.1)
                                end
                                if State.activeFlightSeq == mySeq then
                                    State.blastInFlight = false
                                end
                                task.wait(0.2)
                            else
                                latestNonce = nil
                                chargeFailCount = chargeFailCount + 1
                                State.needsZoneReset = true
                                State.forceHardReset = true
                                if chargeFailCount >= 3 then
                                    if logDiag then
                                        logDiag("WARN", "Blast.Charge", "3x geen nonce ontvangen -> backoff 5s")
                                    end
                                    chargeFailCount = 0
                                    task.wait(5.0)
                                else
                                    task.wait(1.0)
                                end
                            end
                        else
                            task.wait(0.25)
                        end
                    end
                else
                    chargeFailCount = 0
                    -- Wait until any active Zombie/Boss chase finishes cleanly before returning to base!
                    if isInAnyChase() and not State.blastInFlight then
                        if cfg.BossBallMagnet and isBossActive() then
                            runBackCollectingBossBalls()
                        else
                            finishActiveChase()
                        end
                        if not isInAnyChase() and not cfg.AutoBlast and cfg.ReturnAfterEvent and State.inEventZone then
                            State.pendingEventReturn = true
                        end
                        task.wait(0.15)
                        return
                    end

                    if cfg.AutoBlast or not cfg.ReturnAfterEvent then
                        if State.pendingEventReturn then
                            if cfg.AutoBlast then
                                State.lastReturnStatus = "SKIP (AutoBlast)"
                            else
                                State.lastReturnStatus = "SKIP (uit)"
                            end
                            State.pendingEventReturn = false
                            State.lastEventReason = nil
                            State.eventReturnCF = nil
                            if invalidateBookSync then
                                invalidateBookSync(false)
                            else
                                State.lastSyncedBook = nil
                            end
                            if cfg.AutoBookTrain then
                                task.delay(0.3, equipBestBookNow)
                            end
                        end
                        pendingReturnSince = nil
                        returnStableSince = nil
                        lastReturnChar = nil
                        loggedNoReturnCF = false
                        loggedRetryWarn = false
                        State.inEventZone = false
                        clearReturnWatch()
                    elseif not State.blastInFlight and not State.bossRunActive then
                        if State.inEventZone and not State.pendingEventReturn and not postReturnWatchUntil then
                            State.pendingEventReturn = true
                            if logDiag then
                                logDiag("INFO", "Blast.Return", "Event zone active without return pending -> re-queued")
                            end
                        end

                        if not State.pendingEventReturn and postReturnWatchUntil then
                            local char = LocalPlayer.Character
                            local hrp = char and char:FindFirstChild("HumanoidRootPart")
                            local hum = char and char:FindFirstChildOfClass("Humanoid")
                            if hrp and hum and hum.Health > 0 then
                                local inZonePhys = isPosInBlastZone(hrp.Position, TUNING.BlastZoneReturnMargin)
                                local respawned = (postReturnChar ~= nil and char ~= postReturnChar)
                                if inZonePhys or respawned then
                                    local why = inZonePhys and "inZonePhys" or "respawn"
                                    State.pendingEventReturn = true
                                    State.eventReturnCF = postReturnCF or State.homeCF or State.lastTrainCF
                                    postReturnWatchUntil = nil
                                    if logDiag then
                                        logDiag("INFO", "Blast.PostReturnGuard", "Late move (" .. why .. ") -> re-queued return to base")
                                    end
                                elseif os.clock() > postReturnWatchUntil then
                                    clearReturnWatch()
                                    State.inEventZone = false
                                end
                            end
                        end

                        if State.pendingEventReturn then
                            State.currentMode = "RETURNING"
                            local returnCF = nil
                            local retSource = "none"

                            if State.homeCF and not isPosInBlastZone(State.homeCF.Position, TUNING.BlastZoneReturnMargin) then
                                returnCF = State.homeCF
                                retSource = "homeCF"
                            elseif State.eventReturnCF and not isPosInBlastZone(State.eventReturnCF.Position, TUNING.BlastZoneReturnMargin) then
                                returnCF = State.eventReturnCF
                                retSource = "eventReturnCF"
                            elseif State.lastTrainCF and not isPosInBlastZone(State.lastTrainCF.Position, TUNING.BlastZoneReturnMargin) then
                                returnCF = State.lastTrainCF
                                retSource = "lastTrainCF"
                            end

                            if not returnCF then
                                pendingReturnSince = pendingReturnSince or os.clock()
                                State.lastReturnStatus = "WACHT OP RETURN CF"
                                if not loggedNoReturnCF then
                                    loggedNoReturnCF = true
                                    if logDiag then
                                        logDiag("WARN", "Blast.Return", "No valid returnCF yet (home/event/lastTrain nil or in BlastZone)")
                                    end
                                end
                                if (os.clock() - pendingReturnSince) < 10 then
                                    task.wait(0.5)
                                    return
                                end

                                State.lastReturnStatus = "GEEN RETURN CF"
                                local char = LocalPlayer.Character
                                local hrp = char and char:FindFirstChild("HumanoidRootPart")
                                local bp = getBlastPart()
                                if hrp and bp and isPosInBlastZone(hrp.Position, TUNING.BlastZoneReturnMargin) then
                                    local halfExtent = math.max(bp.Size.X, bp.Size.Z) * 0.5 + TUNING.BlastZoneReturnMargin + 6
                                    hrp.AssemblyLinearVelocity = Vector3.zero
                                    hrp.CFrame = getSafeSlopeCFrame(bp.Position - (bp.CFrame.LookVector * halfExtent), char, 4.5)
                                end

                                pendingReturnSince = nil
                                returnStableSince = nil
                                lastReturnChar = nil
                                loggedNoReturnCF = false
                                loggedRetryWarn = false
                                State.pendingEventReturn = false
                                State.lastEventReason = nil
                                State.eventReturnCF = nil
                                State.inEventZone = false
                                clearReturnWatch()
                                if invalidateBookSync then
                                    invalidateBookSync(false)
                                else
                                    State.lastSyncedBook = nil
                                end
                                if cfg.AutoBookTrain then
                                    task.delay(0.3, equipBestBookNow)
                                end
                            else
                                loggedNoReturnCF = false
                                pendingReturnSince = pendingReturnSince or os.clock()
                                local char = LocalPlayer.Character
                                local hrp = char and char:FindFirstChild("HumanoidRootPart")
                                local hum = char and char:FindFirstChildOfClass("Humanoid")

                                if not (char and hrp and hum and hum.Health > 0) then
                                    returnStableSince = nil
                                    lastReturnChar = nil
                                    State.lastReturnStatus = "WACHT OP RESPAWN"
                                    task.wait(0.35)
                                    return
                                end

                                if lastReturnChar ~= char then
                                    lastReturnChar = char
                                    pendingReturnSince = os.clock()
                                    returnStableSince = nil
                                    loggedRetryWarn = false
                                end

                                local dist = (hrp.Position - returnCF.Position).Magnitude
                                local inZonePhys = isPosInBlastZone(hrp.Position, TUNING.BlastZoneReturnMargin)
                                local attrInZone = (LocalPlayer:GetAttribute("InBlastZone") == true)
                                local elapsed = os.clock() - pendingReturnSince
                                local acceptedNear = false

                                if dist > 12 or inZonePhys then
                                    returnStableSince = nil
                                    if (not inZonePhys) and elapsed >= 8 then
                                        acceptedNear = true
                                        State.lastReturnStatus = "OK_NEAR (" .. retSource .. ")"
                                        if logDiag then
                                            logDiag("WARN", "Blast.Return", "Accepted nearby return to " .. retSource .. " (dist=" .. math.floor(dist) .. ", attrInZone=" .. tostring(attrInZone) .. ")")
                                        end
                                    else
                                        hrp.Anchored = false
                                        hum.Sit = false
                                        hum.PlatformStand = false
                                        local _, yaw, _ = hrp.CFrame:ToOrientation()
                                        hrp.AssemblyLinearVelocity = Vector3.zero
                                        hrp.CFrame = CFrame.new(returnCF.Position) * CFrame.Angles(0, yaw, 0)
                                        local bp = getBlastPart()
                                        if bp and firetouchinterest and attrInZone and (os.clock() - lastExitPulseTick) >= 0.4 then
                                            lastExitPulseTick = os.clock()
                                            safeCall("Blast.TouchExitReturn", firetouchinterest, hrp, bp, 1)
                                        end
                                        if elapsed < 8 then
                                            State.lastReturnStatus = "RETRY (" .. retSource .. ")"
                                            task.wait(0.4)
                                            return
                                        end
                                        State.lastReturnStatus = "FORCE RETRY (" .. retSource .. ")"
                                        if not loggedRetryWarn then
                                            loggedRetryWarn = true
                                            if logDiag then
                                                logDiag("WARN", "Blast.Return", "Still in BlastZone returning to " .. retSource .. " (dist=" .. math.floor(dist) .. ", inZone=" .. tostring(attrInZone) .. ")")
                                            end
                                        end
                                        task.wait(0.8)
                                        return
                                    end
                                else
                                    hrp.Anchored = false
                                    hum.Sit = false
                                    hum.PlatformStand = false
                                    if attrInZone then
                                        local bp = getBlastPart()
                                        if bp and firetouchinterest and (os.clock() - lastExitPulseTick) >= 0.4 then
                                            lastExitPulseTick = os.clock()
                                            safeCall("Blast.TouchExitSettle", firetouchinterest, hrp, bp, 1)
                                        end
                                    end
                                    returnStableSince = returnStableSince or os.clock()
                                    local settleWait = 1.0
                                    if attrInZone then
                                        settleWait = 3.5
                                    end
                                    if (os.clock() - returnStableSince) < settleWait then
                                        if attrInZone then
                                            State.lastReturnStatus = "EXIT ZONE (" .. retSource .. ")"
                                        else
                                            State.lastReturnStatus = "SETTLE (" .. retSource .. ")"
                                        end
                                        task.wait(0.25)
                                        return
                                    end
                                    if attrInZone then
                                        State.lastReturnStatus = "OK* (" .. retSource .. ")"
                                    else
                                        State.lastReturnStatus = "OK (" .. retSource .. ")"
                                    end
                                    if logDiag then
                                        logDiag("INFO", "Blast.Return", "Returned to " .. retSource .. " (lastEv=" .. tostring(State.lastEventReason) .. ", attrInZone=" .. tostring(attrInZone) .. ")")
                                    end
                                end

                                postReturnWatchUntil = os.clock() + 15
                                if acceptedNear then
                                    postReturnCF = nil
                                else
                                    postReturnCF = returnCF
                                end
                                postReturnChar = char
                                pendingReturnSince = nil
                                returnStableSince = nil
                                lastReturnChar = nil
                                loggedNoReturnCF = false
                                loggedRetryWarn = false
                                State.pendingEventReturn = false
                                State.lastEventReason = nil
                                State.eventReturnCF = nil
                                if invalidateBookSync then
                                    invalidateBookSync(false)
                                else
                                    State.lastSyncedBook = nil
                                end
                                if cfg.AutoBookTrain then
                                    task.delay(0.3, equipBestBookNow)
                                end
                            end
                        end
                    end

                    if not State.blastInFlight and not State.bossRunActive then
                        if State.pendingEventReturn and cfg.ReturnAfterEvent and not cfg.AutoBlast then
                            State.currentMode = "RETURNING"
                        elseif State.gachaActive then
                            State.currentMode = "GACHA EVENT"
                        elseif cfg.AutoBookTrain then
                            State.currentMode = "TRAINING"
                        elseif cfg.AutoRebirth then
                            State.currentMode = "REBIRTH"
                        else
                            State.currentMode = "IDLE"
                        end
                    end
                    task.wait(0.35)
                end
            end)

            if not ok then
                chargeWaiting = false
                bossGround.preferredDir = nil
                State.bossRunActive = false
                if iterSeq and State.activeFlightSeq == iterSeq then
                    State.blastInFlight = false
                end
                if logDiag then
                    logDiag("ERR", "Blast.MainLoop", err)
                end
                task.wait(0.5)
            end
        end
    end)
end