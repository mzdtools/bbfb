-- =====================================================================
--  MzD Hub v4.2 | Gacha.lua
--  ClawMachineEvent ("Gacha Event") automation using live GachaConfig
--  & GachaSim (rarest ball priority, fast brake-tick planner,
--  instant Totem claim, safe far-retry & editable Blast reserve).
-- =====================================================================
return function(ctx)
    local Workspace = ctx.Workspace
    local ReplicatedStorage = ctx.ReplicatedStorage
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
    local getRayParams = ctx.getRayParams
    local isPosInBlastZone = ctx.isPosInBlastZone
    local getServerNow = ctx.getServerNow or os.time
    local getActiveEventReason = ctx.getActiveEventReason
    local isBlastFarmingActive = ctx.isBlastFarmingActive
    local equipBestBookNow = ctx.equipBestBookNow

    local RARE_ORDER = {
        ExclusiveBrainrot = 1000,
        Dynamic = 900,
        RandomAstral = 800,
        GrapplerTotem = 700,
    }

    local inSession = false
    local notifyEnded = false
    local currentPile = {}
    local currentGeo = nil
    local currentPrice = 2
    local savedReturnCF = nil
    local closedMachine = nil
    local lastTriedGapIdx = 1
    local lastStartTick = 0
    local STAND_GAPS = { 3.0, 1.6, 0.5 }
    local standIgnoreBuf = {}

    local function getGachaModules()
        if not (Mods.GachaConfig and Mods.GachaSim) then
            local hm = ctx.HalloweenModules or ReplicatedStorage:FindFirstChild("HalloweenModules")
            if hm then
                if not Mods.GachaConfig then
                    local inst = hm:FindFirstChild("GachaConfig")
                    if inst then
                        local ok, mod = pcall(require, inst)
                        if ok then Mods.GachaConfig = mod end
                    end
                end
                if not Mods.GachaSim then
                    local inst = hm:FindFirstChild("GachaSim")
                    if inst then
                        local ok, mod = pcall(require, inst)
                        if ok then Mods.GachaSim = mod end
                    end
                end
            end
        end
        return Mods.GachaConfig, Mods.GachaSim
    end

    local function getLiveMachine(gc)
        if not (gc and gc.EventId and gc.Machine) then
            return nil
        end
        local folder = Workspace:FindFirstChild("ActiveEvent_" .. tostring(gc.EventId))
        if not folder then
            return nil
        end
        local machine = folder:FindFirstChild(gc.Machine)
        if not (machine and machine.Parent) then
            return nil
        end
        if machine:GetAttribute("GachaSinkStart") ~= nil then
            return nil
        end
        local riseStart = tonumber(machine:GetAttribute("GachaRiseStart"))
        if riseStart then
            local riseTime = (gc.Event and tonumber(gc.Event.RiseTime)) or 2.5
            if getServerNow() < (riseStart + riseTime + 0.5) then
                return nil
            end
        end
        return machine
    end

    local function findStandCF(machine, char, extraGap)
        local tp = machine:FindFirstChild("TouchPart")
        if not (tp and tp:IsA("BasePart")) then
            return nil
        end
        local pivPos = machine:GetPivot().Position
        local out = Vector3.new(tp.Position.X - pivPos.X, 0, tp.Position.Z - pivPos.Z)
        if out.Magnitude < 0.05 then
            local lv = tp.CFrame.LookVector
            out = Vector3.new(lv.X, 0, lv.Z)
        end
        if out.Magnitude < 0.05 then
            out = Vector3.new(0, 0, 1)
        end
        local dir = out.Unit
        local radius = math.min(tp.Size.Y, tp.Size.Z) * 0.5
        local dist = radius + (extraGap or 3.0)
        local tx = tp.Position.X + dir.X * dist
        local tz = tp.Position.Z + dir.Z * dist

        table.clear(standIgnoreBuf)
        if char then
            table.insert(standIgnoreBuf, char)
        end
        if not tp.CanCollide then
            table.insert(standIgnoreBuf, tp)
        end
        local params = getRayParams(standIgnoreBuf)
        local hit = Workspace:Raycast(Vector3.new(tx, tp.Position.Y + 20, tz), Vector3.new(0, -45, 0), params)
        local ty = hit and (hit.Position.Y + 3.2) or (tp.Position.Y + 3.2)
        local standPos = Vector3.new(tx, ty, tz)
        local lookAt = Vector3.new(tp.Position.X, ty, tp.Position.Z)
        return CFrame.lookAt(standPos, lookAt)
    end

    local function cloneSim(s)
        local out = {}
        for k, v in pairs(s) do
            out[k] = v
        end
        return out
    end

    local function probeAxes(simMod, geo, c, Round)
        local quant = tonumber(Round.Quant) or 1
        local accel = Round.ClawAccel
        local function run(qx, qz)
            local s = simMod.Start(geo)
            for _ = 1, 10 do
                simMod.Step(s, geo, c, qx, qz, accel)
            end
            return s
        end
        local s0 = run(0, 0)
        local sx = run(quant, 0)
        local sz = run(0, quant)
        local axX, axZ = sx.px - s0.px, sx.pz - s0.pz
        local azX, azZ = sz.px - s0.px, sz.pz - s0.pz
        local aLen = math.sqrt(axX * axX + axZ * axZ)
        local bLen = math.sqrt(azX * azX + azZ * azZ)
        if aLen > 1e-4 then
            axX, axZ = axX / aLen, axZ / aLen
        else
            axX, axZ = 1, 0
        end
        if bLen > 1e-4 then
            azX, azZ = azX / bLen, azZ / bLen
        else
            azX, azZ = 0, 1
        end
        return axX, axZ, azX, azZ
    end

    local function predictStopPos(simMod, curSim, geo, c, Round, brakeTicks)
        local s = cloneSim(curSim)
        local brake = Round.DropBrake
        for _ = 1, brakeTicks do
            simMod.Step(s, geo, c, 0, 0, brake)
        end
        return (s.px + (s.sx or 0)), (s.pz + (s.sz or 0))
    end

    local function scoreBall(gc, ball, startX, startZ)
        local id = tostring(ball.id or "")
        local rare = RARE_ORDER[id] or 0
        local level = 0
        if gc and gc.Balls and gc.Tiers then
            local def = gc.Balls[id]
            local tierDef = def and def.tier and gc.Tiers[def.tier]
            level = (tierDef and tonumber(tierDef.level)) or 0
        end
        local dx = ball.x - startX
        local dz = ball.z - startZ
        local dist = math.sqrt(dx * dx + dz * dz)
        return rare, level, dist
    end

    local function pickBestTarget(gc, pile, geo, startX, startZ)
        if type(pile) ~= "table" then
            return nil
        end
        local best = nil
        local bestRare, bestLevel, bestDist = -1, -1, math.huge
        for _, b in ipairs(pile) do
            if type(b) == "table" and type(b.x) == "number" and type(b.z) == "number" then
                local inHole = geo
                    and type(geo.holeMinX) == "number"
                    and b.x > geo.holeMinX and b.x < geo.holeMaxX
                    and b.z > geo.holeMinZ and b.z < geo.holeMaxZ
                if not inHole then
                    local rare, level, dist = scoreBall(gc, b, startX, startZ)
                    local better = (rare > bestRare)
                        or (rare == bestRare and level > bestLevel)
                        or (rare == bestRare and level == bestLevel and dist < bestDist)
                    if better then
                        best = b
                        bestRare = rare
                        bestLevel = level
                        bestDist = dist
                    end
                end
            end
        end
        return best
    end

    local function copyLog(src)
        local out = {}
        for i = 1, #src do
            local e = src[i]
            out[i] = { e[1], e[2], e[3] }
        end
        return out
    end

    local function buildDropLog(simMod, geo, Round, target)
        local c = simMod.Constants(Round)
        local sim = simMod.Start(geo)
        local maxTicks, brakeTicks = simMod.Ticks(Round)
        maxTicks = math.max(1, tonumber(maxTicks) or 600)
        brakeTicks = math.max(0, tonumber(brakeTicks) or 0)
        local quant = tonumber(Round.Quant) or 1
        local accel = Round.ClawAccel
        local axX, axZ, azX, azZ = probeAxes(simMod, geo, c, Round)
        local tx, tz = target.x, target.z

        local log = {}
        local bestLog = {}
        local bestTick = 0
        local initPX, initPZ = predictStopPos(simMod, sim, geo, c, Round, brakeTicks)
        local bestErr = math.sqrt((tx - initPX) ^ 2 + (tz - initPZ) ^ 2)

        for tick = 1, maxTicks do
            local curX = sim.px + (sim.sx or 0)
            local curZ = sim.pz + (sim.sz or 0)
            local curDist = math.sqrt((tx - curX) ^ 2 + (tz - curZ) ^ 2)
            local doPredict = (curDist <= 3.0 or tick % 4 == 1)
            local px, pz = curX, curZ
            if doPredict then
                px, pz = predictStopPos(simMod, sim, geo, c, Round, brakeTicks)
            end
            local ex = tx - px
            local ez = tz - pz
            local err = math.sqrt(ex * ex + ez * ez)

            if doPredict and err < bestErr then
                bestErr = err
                bestTick = tick - 1
                bestLog = copyLog(log)
                if err <= 0.12 then
                    break
                end
            end

            local u = ex * axX + ez * axZ
            local v = ex * azX + ez * azZ
            local mag = math.sqrt(u * u + v * v)
            local qx, qz = 0, 0
            if mag > 1e-4 then
                local gain = math.clamp(err / 1.5, 0.12, 1.0)
                local rx = (u / mag) * gain
                local rz = (v / mag) * gain
                local rMag = math.sqrt(rx * rx + rz * rz)
                if rMag > 1 then
                    rx = rx / rMag
                    rz = rz / rMag
                end
                qx = math.clamp(math.round(rx * quant), -quant, quant)
                qz = math.clamp(math.round(rz * quant), -quant, quant)
            end

            local last = log[#log]
            if last and last[1] == qx and last[2] == qz then
                last[3] = last[3] + 1
            else
                log[#log + 1] = { qx, qz, 1 }
            end

            simMod.Step(sim, geo, c, qx, qz, accel)
            if tick == maxTicks then
                local endPX, endPZ = predictStopPos(simMod, sim, geo, c, Round, brakeTicks)
                local endErr = math.sqrt((tx - endPX) ^ 2 + (tz - endPZ) ^ 2)
                if endErr < bestErr then
                    bestErr = endErr
                    bestTick = tick
                    bestLog = copyLog(log)
                end
            end
        end

        return bestLog, bestTick, bestErr
    end

    local function invokeGacha(tag, ...)
        if not Rem.GachaRequest then
            return false, nil
        end
        local args = { ... }
        return safeCall(tag, function()
            return Rem.GachaRequest:InvokeServer(table.unpack(args))
        end)
    end

    local function leaveSession(returnAfter, statusMsg, holdSec)
        local wasIn = inSession
        inSession = false
        State.gachaActive = false
        State.gachaHoldUntil = (not returnAfter and holdSec and holdSec > 0) and (os.clock() + holdSec) or 0
        currentPile = {}
        currentGeo = nil
        notifyEnded = false
        if wasIn and Rem.GachaRequest then
            safeCall("Gacha.Leave", function()
                Rem.GachaRequest:InvokeServer("Leave")
            end)
        end
        if returnAfter and savedReturnCF then
            local retCF = savedReturnCF
            savedReturnCF = nil
            if getActiveEventReason() == nil and not isBlastFarmingActive() then
                local char = LocalPlayer.Character
                local hrp = char and char:FindFirstChild("HumanoidRootPart")
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                if hrp and not isPosInBlastZone(retCF.Position, TUNING.BlastZoneReturnMargin) then
                    if hum then
                        hum.Sit = false
                        hum.PlatformStand = false
                    end
                    local _, yaw, _ = hrp.CFrame:ToOrientation()
                    hrp.AssemblyLinearVelocity = Vector3.zero
                    hrp.CFrame = CFrame.new(retCF.Position) * CFrame.Angles(0, yaw, 0)
                end
                if cfg.AutoBookTrain and equipBestBookNow then
                    task.delay(0.3, equipBestBookNow)
                end
            end
        elseif not returnAfter then
            savedReturnCF = nil
        end
        if statusMsg then
            State.gachaStatus = statusMsg
        end
    end

    if Rem.GachaNotify and Rem.GachaNotify:IsA("RemoteEvent") then
        bind(Rem.GachaNotify.OnClientEvent, function(kind, payload)
            if kind == "End" then
                notifyEnded = true
                if inSession then
                    inSession = false
                    State.gachaActive = false
                end
            elseif kind == "Pile" and type(payload) == "table" and inSession then
                currentPile = payload
            end
        end, "Gacha.Notify")
    end

    bind(LocalPlayer.CharacterRemoving, function()
        if inSession then
            inSession = false
            State.gachaActive = false
            currentPile = {}
            currentGeo = nil
        end
    end, "Gacha.CharRemoving")

    onCleanup(function()
        if inSession and Rem.GachaRequest then
            pcall(function()
                Rem.GachaRequest:InvokeServer("Leave")
            end)
        end
        inSession = false
        State.gachaActive = false
    end)

    task.spawn(function()
        while State.alive do
            local waitSec = 1.0
            local ok, err = pcall(function()
                if not (cfg.AutoGachaEvent and Rem.GachaRequest) then
                    if inSession then
                        leaveSession(true, "Uit")
                    else
                        State.gachaStatus = cfg.AutoGachaEvent and "Geen Gacha remote" or "Uit"
                    end
                    waitSec = 1.5
                    return
                end

                local gc, simMod = getGachaModules()
                if not (gc and simMod and gc.Round) then
                    State.gachaStatus = "Wacht op GachaConfig"
                    waitSec = 2.0
                    return
                end

                local machine = getLiveMachine(gc)
                if not machine then
                    closedMachine = nil
                    lastTriedGapIdx = 1
                    if inSession then
                        leaveSession(true, "Event afgelopen")
                    else
                        State.gachaActive = false
                        State.gachaStatus = "Geen actief event"
                    end
                    waitSec = 1.5
                    return
                end

                if machine == closedMachine then
                    if inSession then
                        leaveSession(true, "Machine gesloten")
                    else
                        State.gachaStatus = "Machine gesloten"
                    end
                    waitSec = 2.0
                    return
                end

                local evReason = getActiveEventReason()
                if evReason ~= nil or State.blastInFlight or State.bossRunActive or State.pendingEventReturn then
                    if inSession then
                        leaveSession(false, "Pauze (" .. tostring(evReason or "BUSY") .. ")")
                    else
                        State.gachaActive = false
                        State.gachaStatus = "Pauze (" .. tostring(evReason or "BUSY") .. ")"
                    end
                    waitSec = 1.0
                    return
                end

                local localAttr = gc.LocalAttribute
                if localAttr and LocalPlayer:GetAttribute(localAttr) == true and not inSession then
                    State.gachaStatus = "Wacht (Gacha UI open)"
                    waitSec = 1.0
                    return
                end

                local reserve = math.max(0, math.floor(tonumber(cfg.GachaReserveBlasts) or 0))
                local blasts = tonumber(LocalPlayer:GetAttribute("Blast")) or 0
                local needed = reserve + (inSession and currentPrice or 2)
                if blasts < needed then
                    if inSession then
                        leaveSession(true, "Reserve bereikt (" .. tostring(blasts) .. "/" .. tostring(needed) .. ")")
                    else
                        State.gachaActive = false
                        State.gachaStatus = "Wacht op Blasts (" .. tostring(blasts) .. "/" .. tostring(needed) .. ")"
                    end
                    waitSec = 2.0
                    return
                end

                local char = LocalPlayer.Character
                local hrp = char and char:FindFirstChild("HumanoidRootPart")
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                if not (char and hrp and hum and hum.Health > 0) then
                    if inSession then
                        inSession = false
                        State.gachaActive = false
                        currentPile = {}
                        currentGeo = nil
                    end
                    waitSec = 0.5
                    return
                end

                if not inSession then
                    local gap = STAND_GAPS[math.min(lastTriedGapIdx, #STAND_GAPS)]
                    local standCF = findStandCF(machine, char, gap)
                    if not standCF then
                        State.gachaStatus = "Geen TouchPart"
                        waitSec = 1.5
                        return
                    end
                    if not savedReturnCF then
                        if State.homeCF and not isPosInBlastZone(State.homeCF.Position, TUNING.BlastZoneReturnMargin) then
                            savedReturnCF = State.homeCF
                        elseif not isPosInBlastZone(hrp.Position, TUNING.BlastZoneReturnMargin) then
                            savedReturnCF = CFrame.new(hrp.Position)
                        end
                    end

                    State.gachaActive = true
                    State.currentMode = "GACHA EVENT"
                    if (hrp.Position - standCF.Position).Magnitude > 0.5 then
                        hum.Sit = false
                        hum.PlatformStand = false
                        hrp.AssemblyLinearVelocity = Vector3.zero
                        hrp.CFrame = standCF
                        task.wait(0.2)
                    end

                    State.gachaStatus = "Joinen..."
                    local okJ, jRes = invokeGacha("Gacha.Join", "Join")
                    if okJ and type(jRes) == "table" and jRes.ok and simMod.ValidGeometry(jRes.geo) then
                        inSession = true
                        notifyEnded = false
                        currentGeo = jRes.geo
                        currentPile = type(jRes.pile) == "table" and jRes.pile or {}
                        currentPrice = tonumber(jRes.price) or 2
                        lastTriedGapIdx = 1
                        State.gachaStatus = "Verbonden"
                        if logDiag then
                            logDiag("INFO", "Gacha.Join", "Joined machine (price=" .. tostring(currentPrice) .. ", balls=" .. tostring(#currentPile) .. ")")
                        end
                        waitSec = 0.15
                    else
                        local jErr = (okJ and type(jRes) == "table" and tostring(jRes.err or "")) or "error"
                        if jErr == "far" and lastTriedGapIdx < #STAND_GAPS then
                            lastTriedGapIdx = lastTriedGapIdx + 1
                            State.gachaStatus = "Dichterbij stappen..."
                            waitSec = 0.35
                        elseif jErr == "closed" then
                            closedMachine = machine
                            State.gachaActive = false
                            State.gachaStatus = "Machine gesloten"
                            waitSec = 2.0
                        else
                            State.gachaActive = false
                            State.gachaStatus = "Join mislukt (" .. jErr .. ")"
                            waitSec = 2.0
                        end
                    end
                    return
                end

                if notifyEnded or not currentGeo then
                    leaveSession(true, "Event afgelopen")
                    waitSec = 1.0
                    return
                end

                State.gachaActive = true
                State.currentMode = "GACHA EVENT"

                local simStart = simMod.Start(currentGeo)
                local target = pickBestTarget(gc, currentPile, currentGeo, simStart.px, simStart.pz)
                if not target then
                    State.gachaStatus = "Geen ballen (Peek...)"
                    local okP, pRes = invokeGacha("Gacha.Peek", "Peek")
                    if okP and type(pRes) == "table" and pRes.ok and type(pRes.pile) == "table" then
                        currentPile = pRes.pile
                    end
                    waitSec = 1.0
                    return
                end

                local playCooldown = (gc.Plays and tonumber(gc.Plays.Cooldown)) or 3
                local sinceStart = os.clock() - lastStartTick
                if lastStartTick > 0 and sinceStart < playCooldown then
                    local remain = math.max(0.15, (playCooldown - sinceStart) + 0.1)
                    State.gachaStatus = string.format("Cooldown (%.1fs)", remain)
                    waitSec = math.min(remain, 1.0)
                    return
                end

                local dropLog, usedTicks, estErr = buildDropLog(simMod, currentGeo, gc.Round, target)
                local okS, sRes = invokeGacha("Gacha.Start", "Start")
                if not (okS and type(sRes) == "table" and sRes.ok) then
                    local sErr = (okS and type(sRes) == "table" and tostring(sRes.err or "")) or "error"
                    if sErr == "wait" then
                        State.gachaStatus = "Wachten op cooldown..."
                        waitSec = 0.5
                    elseif sErr == "closed" then
                        closedMachine = machine
                        leaveSession(true, "Event afgelopen")
                    elseif sErr == "closing" then
                        leaveSession(true, "Machine sluit")
                        waitSec = 5.0
                    elseif sErr == "gems" then
                        leaveSession(true, "Te weinig Blasts")
                        waitSec = 4.0
                    else
                        State.gachaStatus = "Start fout (" .. sErr .. ")"
                        waitSec = 2.0
                    end
                    return
                end
                lastStartTick = os.clock()

                local tickSec = tonumber(gc.Round.Tick) or (1 / 60)
                local aimWait = math.max(0.25, usedTicks * tickSec)
                State.gachaStatus = string.format("Richt op %s (err %.2f)", tostring(target.id), estErr)
                local t0 = os.clock()
                while State.alive and not notifyEnded and (os.clock() - t0) < aimWait do
                    task.wait(0.1)
                end
                if not State.alive then
                    return
                end

                State.gachaStatus = "Drop (" .. tostring(target.id) .. ")"
                local okD, dRes = invokeGacha("Gacha.Drop", "Drop", dropLog)
                if okD and type(dRes) == "table" and dRes.ok then
                    State.gachaGames = (State.gachaGames or 0) + 1
                    local wonAny = false
                    local wonTotem = false
                    local wonInfo = ""
                    if type(dRes.balls) == "table" then
                        for _, b in ipairs(dRes.balls) do
                            if type(b) == "table" and b.won then
                                wonAny = true
                                if b.prize and b.prize.kind == "Totems" then
                                    wonTotem = true
                                end
                                wonInfo = tostring(b.prize and b.prize.name or b.prize and b.prize.kind or "prijs")
                            end
                        end
                    end
                    if wonAny then
                        State.gachaWins = (State.gachaWins or 0) + 1
                        State.gachaStatus = "Gewonnen: " .. wonInfo
                    else
                        State.gachaStatus = "Gemist / geglipt"
                    end
                    if type(dRes.nextPile) == "table" then
                        currentPile = dRes.nextPile
                    end
                    if wonTotem then
                        leaveSession(false, "Totem openen (" .. wonInfo .. ")", 3.5)
                        waitSec = 0.8
                    else
                        local since = os.clock() - lastStartTick
                        waitSec = math.max(0.4, (playCooldown - since) + 0.1)
                    end
                else
                    local dErr = (okD and type(dRes) == "table" and tostring(dRes.err or dRes.ok)) or tostring(dRes)
                    if logDiag then
                        logDiag("WARN", "Gacha.Drop", "Drop failed (err=" .. dErr .. ") -> re-joining")
                    end
                    leaveSession(false, "Drop fout, retry...", 3.5)
                    waitSec = 1.5
                end
            end)
            if not ok then
                if logDiag then
                    logDiag("ERR", "Gacha.Loop", err)
                end
                waitSec = 1.5
            end
            task.wait(waitSec)
        end
    end)
end