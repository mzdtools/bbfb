-- =====================================================================
--  MzD Hub v4.2 | Modular Loader (Main.lua)
--  Loads each module into its own chunk (independent 200-local scope,
--  exact file:line stack traces, strict acyclic ctx dependency flow).
-- =====================================================================
local USE_LOCAL = false
local BASE_FOLDER = "mzd-hub"
local REMOTE_BASE_URL = "https://raw.githubusercontent.com/mzdtools/bbfb/refs/heads/main/mzd-hub"
local MODULES = {
    "Core.lua",
    "Training.lua",
    "ModifierEvents.lua",
    "BossChase.lua",
    "BlastBoss.lua",
    "Rewards.lua",
    "Gacha.lua",
    "UI.lua",
}

local function loadModuleSource(fileName)
    local localPath = BASE_FOLDER .. "/" .. fileName
    if USE_LOCAL and isfile and readfile and isfile(localPath) then
        local src = readfile(localPath)
        if type(src) == "string" and #src > 0 then
            return src, "local"
        end
        error("Local file is empty or unreadable: " .. localPath)
    end
    if REMOTE_BASE_URL and game.HttpGet then
        local src = game:HttpGet(REMOTE_BASE_URL .. "/" .. fileName .. "?t=" .. tostring(os.time()))
        if type(src) == "string" and #src > 0 then
            return src, "remote"
        end
        error("Empty remote response for " .. fileName)
    end
    error("Could not load module: " .. fileName .. " (USE_LOCAL=" .. tostring(USE_LOCAL) .. " and REMOTE_BASE_URL is unavailable)")
end

local ctx = {}

local function failWithCleanup(msg)
    if ctx.cleanupAll then
        pcall(ctx.cleanupAll, false)
    end
    error("[MzD] " .. msg, 0)
end

for _, fileName in ipairs(MODULES) do
    local chunkName = "mzd-hub/" .. fileName
    local loadOk, src, sourceKind = pcall(loadModuleSource, fileName)
    if not loadOk then
        failWithCleanup("Fetch error in " .. chunkName .. ": " .. tostring(src))
    end

    local factory, compileErr = loadstring(src, chunkName)
    if not factory then
        failWithCleanup("Compile error in " .. chunkName .. " (" .. tostring(sourceKind) .. "): " .. tostring(compileErr))
    end

    local ok, modInitOrErr = xpcall(factory, debug.traceback)
    if not ok then
        failWithCleanup("Load error in " .. chunkName .. " (" .. tostring(sourceKind) .. "):\n" .. tostring(modInitOrErr))
    end

    if type(modInitOrErr) ~= "function" then
        failWithCleanup("Module " .. chunkName .. " must return function(ctx)")
    end

    local initOk, initErr = xpcall(modInitOrErr, debug.traceback, ctx)
    if not initOk then
        -- Core.lua zet getgenv().MzDHub_Cleanup eerder dan ctx.cleanupAll
        if not ctx.cleanupAll and fileName == "Core.lua" and getgenv and type(getgenv().MzDHub_Cleanup) == "function" then
            pcall(getgenv().MzDHub_Cleanup, false)
        end
        failWithCleanup("Init error in " .. chunkName .. " (" .. tostring(sourceKind) .. "):\n" .. tostring(initErr))
    end
end

return ctx