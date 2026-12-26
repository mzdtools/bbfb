-- =====================================================================
--  MzD Hub v4.0 | ModifierEvents.lua
--  Modifier event tracking (EvStarted/EvSync/EvEnded + filtered
--  Workspace ChildAdded/ChildRemoved heuristics), backup restore,
--  payload logging & periodic sync loop.
-- =====================================================================
return function(ctx)
    local Workspace = ctx.Workspace
    local cfg = ctx.cfg
    local TUNING = ctx.TUNING
    local State = ctx.State
    local Rem = ctx.Rem
    local modTracker = ctx.modTracker
    local bind = ctx.bind
    local onCleanup = ctx.onCleanup
    local logDiag = ctx.logDiag
    local safeCall = ctx.safeCall
    local getServerNow = ctx.getServerNow

    local lastRemoteMod = {
        name = nil,
        mult = 0,
        endsAt = 0,
    }
    local lastSyncReqTick = os.clock()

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

    onCleanup(function()
        clearRemoteBackup()
        modTracker.sourceInst = nil
    end)

    local function formatVal(v, depth, seen)
        local t = type(v)
        if t == "string" then
            local str = v
            if #str > 60 then
                str = string.sub(str, 1, 57) .. "..."
            end
            return string.format("%q", str)
        elseif t == "number" or t == "boolean" or t == "nil" then
            return tostring(v)
        elseif t == "table" then
            if depth >= 2 or seen[v] then
                return "{...}"
            end
            seen[v] = true
            local parts = {}
            local count = 0
            for k, val in pairs(v) do
                count = count + 1
                if count > 8 then
                    table.insert(parts, "...")
                    break
                end
                table.insert(parts, tostring(k) .. "=" .. formatVal(val, depth + 1, seen))
            end
            seen[v] = nil
            return "{" .. table.concat(parts, ", ") .. "}"
        end
        return t
    end

    local function serializeVarargs(n, ...)
        if n == 0 then
            return "(geen args)"
        end
        local out = {}
        local seen = {}
        for i = 1, math.min(n, 6) do
            table.insert(out, formatVal(select(i, ...), 0, seen))
        end
        if n > 6 then
            table.insert(out, "...")
        end
        local s = table.concat(out, ", ")
        if #s > 180 then
            return string.sub(s, 1, 177) .. "..."
        end
        return s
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
        if not targetName or depth > 3 then
            return false
        end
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
        if type(str) ~= "string" then
            return nil, 0
        end
        local ls = string.lower(str)
        for _, tok in ipairs(TUNING.IgnoredModTokens) do
            if (strictEventName or tok ~= "part") and string.find(ls, tok, 1, true) then
                return nil, 0
            end
        end

        if strictEventName then
            local hasHint = false
            for _, tok in ipairs(TUNING.StrictEventTokens) do
                if string.find(ls, tok, 1, true) then
                    hasHint = true
                    break
                end
            end
            if not hasHint then
                return nil, 0
            end
        end

        local bestName = nil
        local bestMult = 0
        local bestLen = 0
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
        if type(v) ~= "number" or v ~= v then
            return nil
        end
        if v > 1e12 then
            v = v / 1000
        end
        if v >= (now - 86400) and v <= (now + 86400 * 7) then
            return v
        end
        return nil
    end

    local function readTableTimingAndState(tbl, now, isTopLevel)
        local tblEnd = 0
        local tblInactive = false
        local tblClear = false
        local hasEnd = false
        local hasState = false

        for k, val in pairs(tbl) do
            if type(k) == "string" then
                local lk = string.lower(k)
                if type(val) == "number" and val == val then
                    local isEndTimeField = string.find(lk, "end", 1, true)
                        or string.find(lk, "expir", 1, true)
                        or string.find(lk, "until", 1, true)
                        or string.find(lk, "finish", 1, true)
                    if isEndTimeField then
                        if val == 0 then
                            tblEnd = 0
                            hasEnd = true
                            hasState = true
                        else
                            local ep = normalizeEpochTs(val, now)
                            if ep then
                                tblEnd = ep
                                hasEnd = true
                                hasState = true
                            else
                                local isEndInField = string.find(lk, "endsin", 1, true) or string.find(lk, "endin", 1, true)
                                if isEndInField and val > 0 and val <= 86400 then
                                    tblEnd = now + val
                                    hasEnd = true
                                    hasState = true
                                end
                            end
                        end
                    else
                        local isRemainingField = string.find(lk, "timeleft", 1, true)
                            or string.find(lk, "remaining", 1, true)
                            or string.find(lk, "remain", 1, true)
                            or lk == "left"
                            or lk == "ttl"
                        if isRemainingField and val >= 0 and val <= 86400 then
                            tblEnd = now + val
                            hasEnd = true
                            hasState = true
                        end
                    end
                elseif type(val) == "boolean" then
                    local isActiveField = lk == "active" or lk == "enabled" or lk == "running" or lk == "isactive"
                    local isEndedField = lk == "ended" or lk == "inactive"
                    local isModActiveField = lk == "modifier" or lk == "event" or lk == "activemodifier" or lk == "currentmodifier"

                    if isActiveField then
                        hasState = true
                        if val == false then
                            tblInactive = true
                        end
                    elseif isEndedField then
                        hasState = true
                        if val == true then
                            tblInactive = true
                        end
                    elseif isModActiveField then
                        if val == false then
                            tblClear = true
                        end
                    end
                elseif type(val) == "string" then
                    local isModField = lk == "modifier"
                        or lk == "activemodifier"
                        or lk == "currentmodifier"
                        or lk == "mod"
                        or lk == "event"
                        or lk == "activeevent"
                        or lk == "currentevent"
                    if isModField then
                        local lv = string.lower(val)
                        if lv == "" or lv == "none" or lv == "nil" or lv == "null" or lv == "off" or lv == "ended" then
                            tblClear = true
                        end
                    end
                elseif type(val) == "table" and next(val) == nil then
                    local isListField = lk == "modifiers" or lk == "activeevents" or lk == "events"
                    local isTopListField = isTopLevel and (
                        lk == "active"
                        or lk == "activemodifiers"
                        or lk == "activemods"
                        or lk == "active_events"
                        or lk == "mods"
                        or lk == "current"
                        or lk == "list"
                    )
                    if isListField or isTopListField then
                        tblClear = true
                    end
                end
            end
        end

        local finalEnd = nil
        if hasEnd then
            finalEnd = tblEnd
        end
        return finalEnd, tblInactive, tblClear, hasState
    end

    local function ingestEventPayload(isSync, ...)
        local argCount = select("#", ...)
        local now = getServerNow()
        if logDiag then
            local actionTag = isSync and "Events.EvSync" or "Events.EvStarted"
            logDiag("INFO", actionTag, serializeVarargs(argCount, ...))
        end

        local foundName = nil
        local foundMult = 0
        local foundEnd = nil
        local foundInactive = false
        local topEnd = nil
        local topInactive = false
        local explicitClear = false
        local hasAnyNonNil = false
        local allEmptyTables = true

        local function recordMatch(n, m, mEnd, mInactive)
            if not foundName or m > foundMult then
                foundName = n
                foundMult = m
                foundEnd = mEnd
                foundInactive = mInactive
            elseif string.lower(n) == string.lower(foundName) then
                if mEnd ~= nil and foundEnd == nil then
                    foundEnd = mEnd
                end
                if mInactive then
                    foundInactive = true
                end
            end
        end

        local function scan(v, d, ctxEnd, ctxInactive)
            if d > 3 then
                return
            end
            local t = type(v)
            if t ~= "nil" then
                hasAnyNonNil = true
            end

            if t == "string" then
                allEmptyTables = false
                local n, m = resolveModInfo(v, false)
                if n then
                    recordMatch(n, m, ctxEnd, ctxInactive)
                end
            elseif t == "number" then
                allEmptyTables = false
                if d <= 1 then
                    local ep = normalizeEpochTs(v, now)
                    if ep and not topEnd then
                        topEnd = ep
                    end
                end
            elseif t == "table" then
                if next(v) ~= nil then
                    allEmptyTables = false
                end
                local tblEnd, tblInactive, tblClear = readTableTimingAndState(v, now, d == 0)
                if tblClear then
                    explicitClear = true
                end
                if d == 0 then
                    if tblEnd ~= nil then
                        topEnd = tblEnd
                    end
                    if tblInactive then
                        topInactive = true
                    end
                end

                local nextEnd = ctxEnd
                if tblEnd ~= nil then
                    nextEnd = tblEnd
                end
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
                                local subEnd, subInactive, _, subHasState = readTableTimingAndState(val, now, false)
                                if subHasState then
                                    local chosenEnd = nextEnd
                                    if subEnd ~= nil then
                                        chosenEnd = subEnd
                                    end
                                    recordMatch(kn, km, chosenEnd, subInactive or nextInactive)
                                end
                            end
                        end
                        local passEnd = ctxEnd
                        if localFound then
                            passEnd = nextEnd
                        end
                        local passInactive = ctxInactive
                        if localFound then
                            passInactive = nextInactive
                        end
                        scan(val, d + 1, passEnd, passInactive)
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
            local resolvedEnd = topEnd
            if foundEnd ~= nil then
                resolvedEnd = foundEnd
            end

            local isSameBackup = lastRemoteMod.name ~= nil and string.lower(lastRemoteMod.name) == string.lower(foundName)
            local isSameMod = modTracker.name ~= nil and string.lower(modTracker.name) == string.lower(foundName)

            if foundInactive or (resolvedEnd ~= nil and resolvedEnd <= now) then
                if isSameBackup then
                    clearRemoteBackup()
                end
                if isSameMod then
                    clearModTracker()
                    restoreRemoteBackupIfActive(now)
                end
                return
            end

            local backupActive = isEntryActive(lastRemoteMod, now)
            local curActive = isEntryActive(modTracker, now)

            local backupEnds = resolvedEnd
            if not backupEnds then
                if isSync and isSameBackup and backupActive then
                    backupEnds = lastRemoteMod.endsAt
                else
                    backupEnds = now + 300
                end
            end

            local shouldUpdateBackup = not backupActive or isSameBackup or foundMult >= (tonumber(lastRemoteMod.mult) or 0)
            if shouldUpdateBackup then
                lastRemoteMod.name = foundName
                lastRemoteMod.mult = foundMult
                lastRemoteMod.endsAt = backupEnds
            end

            local newEnds = resolvedEnd
            if not newEnds then
                if isSync and isSameMod and curActive then
                    newEnds = modTracker.endsAt
                else
                    newEnds = now + 300
                end
            end

            local shouldUpdateMod = not curActive or isSameMod or foundMult >= (tonumber(modTracker.mult) or 0)
            if shouldUpdateMod then
                modTracker.name = foundName
                modTracker.mult = foundMult
                modTracker.endsAt = newEnds
                modTracker.source = "remote"
                modTracker.sourceInst = nil
            end
        elseif isSync and (not hasAnyNonNil or allEmptyTables or explicitClear or topInactive) then
            clearRemoteBackup()
            clearModTracker()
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
                    if next(v) ~= nil then
                        hasMeaningful = true
                        break
                    end
                elseif v ~= nil then
                    hasMeaningful = true
                    break
                end
            end

            if not hasMeaningful then
                clearRemoteBackup()
                clearModTracker()
                return
            end

            local matchedBackup = false
            local matchedMod = false
            for i = 1, n do
                local v = select(i, ...)
                if not matchedBackup and lastRemoteMod.name and matchesAnyArg(v, lastRemoteMod.name, 0, {}) then
                    matchedBackup = true
                end
                if not matchedMod and modTracker.name and matchesAnyArg(v, modTracker.name, 0, {}) then
                    matchedMod = true
                end
            end

            if matchedBackup then
                clearRemoteBackup()
            end
            if matchedMod then
                clearModTracker()
                restoreRemoteBackupIfActive(now)
            end
        end, "Events.EvEnded")
    end

    bind(Workspace.ChildAdded, function(ch)
        if ch:IsA("Model") or ch:IsA("Folder") then
            local n, m = resolveModInfo(ch.Name, true)
            local minMult = tonumber(cfg.ModifierMinMult) or 7
            if n and m >= minMult then
                local now = getServerNow()
                local curActive = isEntryActive(modTracker, now)
                local curMult = tonumber(modTracker.mult) or 0
                local shouldSet = not curActive or (modTracker.source ~= "remote" and m >= curMult) or (m > curMult)
                if shouldSet then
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
            safeCall("Events.RequestSync", function()
                Rem.EvRequestSync:FireServer()
            end)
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
                        safeCall("Events.PeriodicSync", function()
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