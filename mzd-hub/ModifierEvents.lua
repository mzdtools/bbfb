-- =====================================================================
--  MzD Hub v4.1 | ModifierEvents.lua
--  Exact mirror of ModifierEventClient (EventStarted / EventEnded /
--  EventSync + stackedEvents). Zero heuristic/VolcanoEvent false alarms.
-- =====================================================================
return function(ctx)
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Rem = ctx.Rem
    local modTracker = ctx.modTracker
    local bind = ctx.bind
    local onCleanup = ctx.onCleanup
    local logDiag = ctx.logDiag
    local safeCall = ctx.safeCall
    local getServerNow = ctx.getServerNow

    local mainEvent = nil
    local stackedEvents = {}

    local function clearModTracker()
        modTracker.name = nil
        modTracker.mult = 0
        modTracker.endsAt = 0
        modTracker.source = nil
        modTracker.sourceInst = nil
    end

    onCleanup(function()
        mainEvent = nil
        table.clear(stackedEvents)
        clearModTracker()
    end)

    local function resolveEventMod(ev)
        if type(ev) ~= "table" then
            return nil, 0
        end
        local idLower = string.lower(tostring(ev.id or ""))
        if ev.hasBoss or string.find(idLower, "boss", 1, true) or string.find(idLower, "oni", 1, true) then
            return nil, 0
        end

        local candidates = {}
        if type(ev.modifier) == "string" and ev.modifier ~= "" then
            table.insert(candidates, string.lower(ev.modifier))
        end
        if idLower ~= "" then
            table.insert(candidates, idLower)
        end
        if type(ev.displayName) == "string" and ev.displayName ~= "" then
            table.insert(candidates, string.lower(ev.displayName))
        end

        for _, cand in ipairs(candidates) do
            if TUNING.ModMults[cand] then
                return cand:sub(1, 1):upper() .. cand:sub(2), TUNING.ModMults[cand]
            end
            local bestName, bestMult, bestLen = nil, 0, 0
            for key, mult in pairs(TUNING.ModMults) do
                if string.find(cand, key, 1, true) then
                    local klen = #key
                    if mult > bestMult or (mult == bestMult and klen > bestLen) then
                        bestName = key:sub(1, 1):upper() .. key:sub(2)
                        bestMult = mult
                        bestLen = klen
                    end
                end
            end
            if bestName then
                return bestName, bestMult
            end
        end
        return nil, 0
    end

    local function makeEventEntry(ev, endsAtOverride, now)
        if type(ev) ~= "table" then
            return nil
        end
        local rawEnd = tonumber(endsAtOverride or ev.endsAt)
        if rawEnd and rawEnd <= now then
            return nil
        end
        local name, mult = resolveEventMod(ev)
        if not name then
            return nil
        end
        return {
            id = tostring(ev.id or ev.modifier or name),
            name = name,
            mult = mult,
            endsAt = rawEnd or (now + 180),
        }
    end

    local function recomputeActiveMod(nowOverride)
        local now = nowOverride or getServerNow()
        if mainEvent and mainEvent.endsAt <= now then
            mainEvent = nil
        end
        for id, entry in pairs(stackedEvents) do
            if not entry or entry.endsAt <= now then
                stackedEvents[id] = nil
            end
        end

        local best = mainEvent
        for _, entry in pairs(stackedEvents) do
            if not best
                or entry.mult > best.mult
                or (entry.mult == best.mult and entry.endsAt > best.endsAt) then
                best = entry
            end
        end

        if best then
            modTracker.name = best.name
            modTracker.mult = best.mult
            modTracker.endsAt = best.endsAt
            modTracker.source = "remote"
            modTracker.sourceInst = nil
        else
            clearModTracker()
        end
    end

    if Rem.EvStarted and Rem.EvStarted:IsA("RemoteEvent") then
        bind(Rem.EvStarted.OnClientEvent, function(payload)
            if type(payload) ~= "table" then
                return
            end
            local now = getServerNow()
            if payload.refreshed then
                local id = payload.id and tostring(payload.id)
                local newEnd = tonumber(payload.endsAt)
                if id and newEnd then
                    if stackedEvents[id] then
                        stackedEvents[id].endsAt = newEnd
                    elseif mainEvent and mainEvent.id == id then
                        mainEvent.endsAt = newEnd
                    end
                    recomputeActiveMod(now)
                end
                return
            end

            local entry = makeEventEntry(payload, payload.endsAt, now)
            if payload.stacked then
                local id = payload.id and tostring(payload.id)
                if entry then
                    stackedEvents[entry.id] = entry
                elseif id then
                    stackedEvents[id] = nil
                end
            else
                mainEvent = entry
            end
            recomputeActiveMod(now)

            if logDiag then
                logDiag("INFO", "Events.EvStarted", string.format("id=%s mod=%s stacked=%s -> %s",
                    tostring(payload.id), tostring(payload.modifier), tostring(payload.stacked), tostring(modTracker.name)))
            end
        end, "Events.EvStarted")
    end

    if Rem.EvEnded and Rem.EvEnded:IsA("RemoteEvent") then
        bind(Rem.EvEnded.OnClientEvent, function(payload)
            if type(payload) == "table" and payload.stackedEnded ~= nil then
                local id = tostring(payload.stackedEnded)
                stackedEvents[id] = nil
                stackedEvents[payload.stackedEnded] = nil
            else
                mainEvent = nil
            end
            recomputeActiveMod()

            if logDiag then
                logDiag("INFO", "Events.EvEnded", string.format("stackedEnded=%s -> active=%s",
                    tostring(type(payload) == "table" and payload.stackedEnded or nil), tostring(modTracker.name)))
            end
        end, "Events.EvEnded")
    end

    if Rem.EvSync and Rem.EvSync:IsA("RemoteEvent") then
        bind(Rem.EvSync.OnClientEvent, function(payload)
            if type(payload) ~= "table" then
                return
            end
            local now = getServerNow()
            if type(payload.stackedEvents) == "table" then
                table.clear(stackedEvents)
                for _, ev in ipairs(payload.stackedEvents) do
                    local entry = makeEventEntry(ev, ev and ev.endsAt, now)
                    if entry then
                        stackedEvents[entry.id] = entry
                    end
                end
            end

            if payload.active and type(payload.event) == "table" then
                mainEvent = makeEventEntry(payload.event, payload.endsAt or payload.event.endsAt, now)
            else
                mainEvent = nil
            end
            recomputeActiveMod(now)

            if logDiag then
                logDiag("INFO", "Events.EvSync", string.format("active=%s -> %s",
                    tostring(payload.active), tostring(modTracker.name)))
            end
        end, "Events.EvSync")
    end

    if Rem.EvRequestSync and Rem.EvRequestSync:IsA("RemoteEvent") then
        task.defer(function()
            safeCall("Events.RequestSync", function()
                Rem.EvRequestSync:FireServer()
            end)
        end)
    end

    task.spawn(function()
        local lastSync = os.clock()
        while State.alive do
            task.wait(1)
            local ok, err = pcall(function()
                recomputeActiveMod()
                if (mainEvent or next(stackedEvents)) and Rem.EvRequestSync and Rem.EvRequestSync:IsA("RemoteEvent") then
                    if (os.clock() - lastSync) >= 60 then
                        lastSync = os.clock()
                        safeCall("Events.SafetySync", function()
                            Rem.EvRequestSync:FireServer()
                        end)
                    end
                end
            end)
            if not ok and logDiag then
                logDiag("ERR", "Events.SyncLoop", err)
            end
        end
    end)
end