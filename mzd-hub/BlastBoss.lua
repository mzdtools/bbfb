-- =====================================================================
--  MzD Hub v3.7 | BlastBoss.lua
--  Auto Blast, RingsBar steering hook, Boss ground sweep & cutscene skip.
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
    local safeCall = ctx.safeCall
    local getRayParams = ctx.getRayParams
    local getServerNow = ctx.getServerNow
    local isBossActive = ctx.isBossActive
    local getActiveEventReason = ctx.getActiveEventReason
    local isBlastFarmingActive = ctx.isBlastFarmingActive
    local equipBestBookNow = ctx.equipBestBookNow
    local bossGround = ctx.bossGround
    local bossAir = ctx.bossAir
    local oniAir = ctx.oniAir
    local countGroundBallsLeft = ctx.countGroundBallsLeft
    local stopBossGround = ctx.stopBossGround
    local engageEventMode = ctx.engageEventMode
    local rayCheckWall = ctx.rayCheckWall
    local findAvoidDir = ctx.findAvoidDir
    local pickNextGroundBall = ctx.pickNextGroundBall

    local ringSteer = { rings = {}, spawnTime = 0, autoDir = 0, prevSide = nil, prevClock = 0, smoothLatVel = 0 }
    local cachedBlastPart = nil

    local function hasPendingIn(tbl)
        for _, item in pairs(tbl) do
            if type(item) == "table" and not item.consumed then
                return true
            end
        end
        return false
    end

    local function hasPendingAirTargets()
        return hasPendingIn(ringSteer.rings)
            or (cfg.BossBallMagnet and hasPendingIn(bossAir.balls))
            or (cfg.AutoOniEvent and hasPendingIn(oniAir.fruits))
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
            State.ringsHit += 1
            if ringSteer.rings[idx] then ringSteer.rings[idx].consumed = true end
        end, "Blast.RingHit")
    end
    if Rem.BlastLanded and Rem.BlastLanded:IsA("RemoteEvent") then
        bind(Rem.BlastLanded.OnClientEvent, function()
            ringSteer.rings = {}; bossAir.balls = {}; oniAir.fruits = {}
            ringSteer.autoDir = 0; ringSteer.prevSide = nil; ringSteer.smoothLatVel = 0
        end, "Blast.BlastLanded")
    end

    if Mods.RingsBar then
        Hooks.origGetSteerDir = Mods.RingsBar.GetSteerDir
        Hooks.origUpdateBar = Mods.RingsBar.UpdateBar

        onCleanup(function()
            if Mods.RingsBar then
                if Hooks.origGetSteerDir then Mods.RingsBar.GetSteerDir = Hooks.origGetSteerDir end
                if Hooks.origUpdateBar then Mods.RingsBar.UpdateBar = Hooks.origUpdateBar end
            end
            cachedBlastPart = nil
        end)

        Mods.RingsBar.GetSteerDir = function()
            if State.alive and isBlastFarmingActive() and hasPendingAirTargets() then
                return ringSteer.autoDir
            end
            if Hooks.origGetSteerDir then return Hooks.origGetSteerDir() end
            return 0
        end

        Mods.RingsBar.UpdateBar = function(curPos, launchForward, extra)
            if State.alive and isBlastFarmingActive() and curPos and hasPendingAirTargets() then
                local fwd = (launchForward and launchForward.Magnitude > 0.01) and launchForward.Unit or Vector3.new(0, 0, 1)
                local rightVec = fwd:Cross(Vector3.new(0, 1, 0))
                rightVec = (rightVec.Magnitude > 0.01) and rightVec.Unit or Vector3.new(-1, 0, 0)

                local bestTarget, bestFwd = nil, math.huge
                -- Priority: LuckyOni fruit (during Oni event) or closest ring/boss ball
                if cfg.AutoOniEvent then
                    for _, f in pairs(oniAir.fruits) do
                        if not f.consumed then
                            local fd = (f.Position - curPos):Dot(fwd)
                            if fd > 1 and fd < bestFwd then bestFwd = fd; bestTarget = f end
                        end
                    end
                end
                for _, r in pairs(ringSteer.rings) do
                    if not r.consumed then
                        local fd = (r.Position - curPos):Dot(fwd)
                        if fd > 1 and fd < bestFwd then bestFwd = fd; bestTarget = r end
                    end
                end
                if cfg.BossBallMagnet then
                    for _, b in pairs(bossAir.balls) do
                        if not b.consumed then
                            local fd = (b.Position - curPos):Dot(fwd)
                            if fd > 1 and fd < bestFwd then bestFwd = fd; bestTarget = b end
                        end
                    end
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
                            ringSteer.smoothLatVel += (instVel - ringSteer.smoothLatVel) * 0.45
                        end
                    end
                    ringSteer.prevSide = curSide; ringSteer.prevClock = now
                    local predErr = (targetPos - curPos):Dot(rightVec) - (ringSteer.smoothLatVel / 11)
                    if predErr > 1.0 then ringSteer.autoDir = 1
                    elseif predErr < -1.0 then ringSteer.autoDir = -1
                    else ringSteer.autoDir = 0 end
                else
                    ringSteer.autoDir = 0
                end
            else
                ringSteer.autoDir = 0
            end
            if Hooks.origUpdateBar then return Hooks.origUpdateBar(curPos, launchForward, extra) end
        end
    else
        onCleanup(function() cachedBlastPart = nil end)
    end

    local function getBlastPart()
        if cachedBlastPart and cachedBlastPart.Parent then return cachedBlastPart end
        local zones = Workspace:FindFirstChild("Zones")
        local bz = zones and zones:FindFirstChild("BlastZone")
        local exact = bz and bz:FindFirstChild("BlastPart")
        if exact and exact:IsA("BasePart") then cachedBlastPart = exact; return exact end
        for _, obj in ipairs(Workspace:GetDescendants()) do
            if obj:IsA("BasePart") and string.lower(obj.Name) == "blastpart" then cachedBlastPart = obj; return obj end
        end
        return nil
    end

    local slopeIgnoreBuf = {}
    local function getSafeSlopeCFrame(targetPos, ignoreChar, extraHeight)
        table.clear(slopeIgnoreBuf)
        if ignoreChar then table.insert(slopeIgnoreBuf, ignoreChar) end
        local bp = getBlastPart()
        if bp and not bp.CanCollide then table.insert(slopeIgnoreBuf, bp) end
        local params = getRayParams(slopeIgnoreBuf)
        local hit = Workspace:Raycast(targetPos + Vector3.new(0, 35, 0), Vector3.new(0, -90, 0), params)
        local h = extraHeight or 4.5
        if hit then return CFrame.new(hit.Position + Vector3.new(0, h, 0)) end
        return CFrame.new(targetPos + Vector3.new(0, h + 2, 0))
    end

    local function cycleOutAndBackInZone()
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local zonePart = getBlastPart()
        if not (hrp and zonePart) then return end

        local halfExtent = math.max(zonePart.Size.X, zonePart.Size.Z) * 0.5 + 6
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.CFrame = getSafeSlopeCFrame(zonePart.Position - (zonePart.CFrame.LookVector * halfExtent), char, 4.5)
        if firetouchinterest then safeCall("Blast.TouchExit", firetouchinterest, hrp, zonePart, 1) end
        task.wait(TUNING.BlastZoneCycleWait)

        local insideCF = getSafeSlopeCFrame(zonePart.Position, char, 4.5)
        if hum and hum.WalkSpeed > 0 then
            hum.Sit = false; hum.PlatformStand = false; hum:MoveTo(insideCF.Position)
            local t0, lastPos = os.clock(), hrp.Position
            while State.alive and LocalPlayer:GetAttribute("InBlastZone") ~= true and os.clock() - t0 < 1.4 do
                task.wait(0.15)
                if (hrp.Position - lastPos).Magnitude < 0.4 then hum.Jump = true; hum:MoveTo(insideCF.Position) end
                lastPos = hrp.Position
            end
        end
        if State.alive and LocalPlayer:GetAttribute("InBlastZone") ~= true then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.CFrame = getSafeSlopeCFrame(zonePart.Position, char, 5.5)
            if firetouchinterest then safeCall("Blast.TouchEnter", firetouchinterest, hrp, zonePart, 0) end
            task.wait(0.15)
        end
    end

    local function ensureInBlastZone()
        if LocalPlayer:GetAttribute("InBlastZone") == true then return true end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local zonePart = getBlastPart()
        if hrp and zonePart then
            if hum then hum.Sit = false; hum.PlatformStand = false end
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.CFrame = getSafeSlopeCFrame(zonePart.Position, char, 5.5)
            if firetouchinterest then safeCall("Blast.TouchEnsure", firetouchinterest, hrp, zonePart, 0) end
            task.wait(0.2)
        end
        return LocalPlayer:GetAttribute("InBlastZone") == true
    end

    local lastBossRunTick = 0
    local function runBackCollectingBossBalls()
        local startT = os.clock()
        local lastProgressT = startT
        local lastMoveToT = 0
        local lastTargetPos = nil
        local lastPos = nil
        local wasDodging = false

        State.bossRunActive = true
        State.bossRuns += 1
        State.currentMode = "BOSS RUN"
        while State.alive and isBlastFarmingActive() and cfg.BossBallMagnet and not State.blastInFlight do
            if not isBossActive() and countGroundBallsLeft() == 0 then break end
            if (os.clock() - startT) > TUNING.BossRunTimeout then break end

            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if not (char and hrp and hum and hum.Health > 0) then break end
            if hrp.Anchored then hrp.Anchored = false end
            if hum.Sit then hum.Sit = false end
            if hum.PlatformStand then hum.PlatformStand = false end

            local myPos = hrp.Position
            local targetBall = pickNextGroundBall(myPos, math.huge, nil)
            if not targetBall then break end

            local flatToBall = Vector3.new(targetBall.pos.X - myPos.X, 0, targetBall.pos.Z - myPos.Z)
            local dist = flatToBall.Magnitude
            if dist <= 0.5 then targetBall.visitedAt = os.clock(); task.wait(0.04); continue end

            local desiredDir = flatToBall.Unit
            local moveDir, dodged, needJump = desiredDir, false, false
            if cfg.BossAvoidWalls then
                moveDir, dodged, needJump = findAvoidDir(myPos, desiredDir, TUNING.BossWallRayDist, char)
                if dodged and not wasDodging then State.bossWallDodges += 1 end
                wasDodging = dodged
                if needJump then hum.Jump = true end
            end

            bossGround.preferredDir = moveDir
            local now = os.clock()
            local moveDest = dodged
                and Vector3.new(myPos.X + moveDir.X * 18, myPos.Y, myPos.Z + moveDir.Z * 18)
                or Vector3.new(targetBall.pos.X, myPos.Y, targetBall.pos.Z)

            if dodged or (now - lastMoveToT) >= TUNING.BossMoveToRefresh or not lastTargetPos or (moveDest - lastTargetPos).Magnitude > 4 then
                hum:MoveTo(moveDest); lastMoveToT = now; lastTargetPos = moveDest
            end

            -- Shared cooldown with stepBossGroundMagnet + slope Y-correction
            if cfg.BossStepAssist and not dodged and (now - bossGround.lastStepTick) >= TUNING.BossNudgeInterval then
                local stepLen = math.min(TUNING.BossNudgeStep, dist)
                if not (cfg.BossAvoidWalls and rayCheckWall(myPos, moveDir, stepLen + 3, char)) then
                    local nextX = myPos.X + moveDir.X * stepLen
                    local nextZ = myPos.Z + moveDir.Z * stepLen
                    local fParams = getRayParams(char)
                    local groundHit = Workspace:Raycast(Vector3.new(nextX, myPos.Y + 8, nextZ), Vector3.new(0, -24, 0), fParams)
                    if groundHit then
                        local safeY = math.clamp(groundHit.Position.Y + 3, myPos.Y - 6, myPos.Y + 6)
                        hrp.CFrame = CFrame.new(nextX, safeY, nextZ) * hrp.CFrame.Rotation
                        bossGround.lastStepTick = now
                    end
                end
            end

            if lastPos then
                if (myPos - lastPos).Magnitude >= 0.4 then lastProgressT = now
                else
                    local stuckDur = now - lastProgressT
                    if stuckDur > TUNING.BossStuckJumpSec then hum.Jump = true end
                    if stuckDur > TUNING.BossStuckAbortSec then break end
                end
            end
            lastPos = myPos
            task.wait(TUNING.BossRunTick)
        end

        bossGround.preferredDir = nil
        State.bossRunActive = false
        lastBossRunTick = os.clock()
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if hum and hrp and not isBlastFarmingActive() then hum:MoveTo(hrp.Position) end
    end

    local function isInventoryFull()
        local c = tonumber(LocalPlayer:GetAttribute("InventoryCount")) or 0
        local m = tonumber(LocalPlayer:GetAttribute("InventoryMax")) or 0
        return m > 0 and c >= m
    end

    local function checkAndSellIfFull()
        if not isInventoryFull() then return false end
        if cfg.AutoSellWhenFull and Rem.SellAll then
            State.currentMode = "VERKOPEN"
            safeCall("Blast.SellAll", function() Rem.SellAll:FireServer() end)
            task.wait(0.45)
        end
        return isInventoryFull()
    end

    -- Cutscene skip (DropPlay does not touch BlastClient during active Boss run)
    local function cleanupDropUI(isBlast)
        safeCall("Blast.SetDropOpen", function() LocalPlayer:SetAttribute("DropOpen", false) end)
        local hud = PlayerGui:FindFirstChild("HUD")
        if hud then
            local rf = hud:FindFirstChild("RandomFrame")
            if rf then rf.Visible = false end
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
        if not (inRemote and outRemote) then return end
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
                State.totalBlasts += 1
                ringSteer.rings = {}; bossAir.balls = {}; oniAir.fruits = {}; ringSteer.autoDir = 0
            end
            if not cfg.SkipAllCutscenes then
                if isBlast and capturedSeq == State.activeFlightSeq then
                    State.blastInFlight = false; State.needsZoneReset = true; State.forceHardReset = false
                end
                for _, conn in ipairs(disabledConns) do
                    if conn.Function then task.spawn(conn.Function, data, ...) end
                end
                return
            end
            task.wait(TUNING.RevealSkipDelay)
            safeCall("Blast.DropComplete", function() outRemote:FireServer() end)
            cleanupDropUI(isBlast)
            if isBlast and capturedSeq == State.activeFlightSeq then
                State.blastInFlight = false; State.needsZoneReset = true; State.forceHardReset = false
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
                    if conn.Function then task.spawn(conn.Function, ...) end
                end
                return
            end
            State.chaseSkips += 1
            task.wait(0.08)
            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hrp then hrp.Anchored = false end
            safeCall("Blast.ResetCamera", function()
                local cam = Workspace.CurrentCamera
                if cam and hum then cam.CameraType = Enum.CameraType.Custom; cam.CameraSubject = hum end
            end)
            safeCall("Blast.ChaseReady", function() Rem.ChaseReady:FireServer() end)
        end, "Blast.ChaseVisualShow")
    end

    if Rem.PlayerRestore then
        bind(Rem.PlayerRestore.OnClientEvent, function()
            State.needsZoneReset = true; State.forceHardReset = false; stopBossGround()
        end, "Blast.PlayerRestore")
    end

    -- Gate nonce acceptance to active charge-wait windows so late nonces from timed-out charges are ignored.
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
            if ok then return cap end
        end
        return -1
    end

    task.spawn(function()
        while State.alive do
            local evReason = getActiveEventReason()
            if isBlastFarmingActive() and Rem.RequestBlastCharge and Rem.FireBlast and not State.blastInFlight then
                if evReason then engageEventMode(evReason) end

                if checkAndSellIfFull() then task.wait(0.4)
                else
                    if cfg.BossBallMagnet and isBossActive() and countGroundBallsLeft() > 0
                        and (os.clock() - lastBossRunTick) >= TUNING.BossRunCooldown then
                        runBackCollectingBossBalls()
                        State.needsZoneReset = true; State.forceHardReset = false
                    end

                    if State.alive and isBlastFarmingActive() and State.needsZoneReset then
                        local useHard = State.forceHardReset
                        State.needsZoneReset = false; State.forceHardReset = false
                        if not useHard and cfg.BossBallMagnet and isBossActive() and countGroundBallsLeft() > 0
                            and (os.clock() - lastBossRunTick) >= TUNING.BossRunCooldown then
                            runBackCollectingBossBalls()
                        else
                            State.currentMode = evReason or "FAST-TP"
                            cycleOutAndBackInZone()
                        end
                    end

                    if State.alive and isBlastFarmingActive() and ensureInBlastZone() then
                        State.currentMode = evReason or (isBossActive() and "BOSS BLAST" or "FAST-TP")
                        latestNonce = nil
                        chargeWaiting = true
                        safeCall("Blast.RequestCharge", function() Rem.RequestBlastCharge:FireServer() end)
                        local deadline = os.clock() + TUNING.ChargeTimeout
                        while State.alive and latestNonce == nil and os.clock() < deadline and isBlastFarmingActive() do
                            task.wait(0.03)
                        end
                        chargeWaiting = false

                        if State.alive and latestNonce ~= nil and isBlastFarmingActive() then
                            local fireNonce = latestNonce
                            latestNonce = nil
                            State.flightSeq += 1
                            State.activeFlightSeq = State.flightSeq
                            local mySeq = State.flightSeq
                            State.blastInFlight = true
                            safeCall("Blast.FireBlast", function()
                                Rem.FireBlast:FireServer(cfg.BlastAccuracy, getCapToSend(), fireNonce)
                            end)
                            local fdl = os.clock() + TUNING.FlightTimeout
                            while State.alive and State.blastInFlight and State.activeFlightSeq == mySeq and os.clock() < fdl and isBlastFarmingActive() do
                                task.wait(0.1)
                            end
                            if State.activeFlightSeq == mySeq then State.blastInFlight = false end
                            task.wait(0.2)
                        else
                            latestNonce = nil
                            State.needsZoneReset = true; State.forceHardReset = true
                            task.wait(0.25)
                        end
                    else task.wait(0.4) end
                end
            else
                if State.pendingEventReturn and not State.blastInFlight and not State.bossRunActive then
                    State.pendingEventReturn = false; State.lastEventReason = nil
                    if cfg.ReturnAfterEvent and State.eventReturnCF and not cfg.AutoBlast then
                        local char = LocalPlayer.Character
                        local hrp = char and char:FindFirstChild("HumanoidRootPart")
                        local hum = char and char:FindFirstChildOfClass("Humanoid")
                        if hrp then
                            if hum then hum.Sit = false; hum.PlatformStand = false end
                            local _, yaw, _ = hrp.CFrame:ToOrientation()
                            hrp.AssemblyLinearVelocity = Vector3.zero
                            hrp.CFrame = CFrame.new(State.eventReturnCF.Position) * CFrame.Angles(0, yaw, 0)
                        end
                    end
                    State.eventReturnCF = nil; State.lastSyncedBook = nil
                    if cfg.AutoBookTrain then task.delay(0.3, equipBestBookNow) end
                end
                if not State.blastInFlight and not State.bossRunActive then
                    if cfg.AutoBookTrain then State.currentMode = "TRAINING"
                    elseif cfg.AutoRebirth then State.currentMode = "REBIRTH"
                    else State.currentMode = "IDLE" end
                end
                task.wait(0.35)
            end
        end
    end)
end
