-- =====================================================================
--  MzD Hub v3.7 | Modular Loader (Main.lua)
--  Loads each module into its own chunk (independent 200-local scope,
--  exact file:line stack traces, strict acyclic ctx dependency flow).
-- =====================================================================
local BASE_FOLDER = "mzd-hub"
local REMOTE_BASE_URL = "https://raw.githubusercontent.com/mzdtools/bbfb/refs/heads/main/mzd-hub"
local MODULES = {
    "Core.lua",
    "Training.lua",
    "Events.lua",
    "BlastBoss.lua",
    "Rewards.lua",
    "UI.lua",
}

local function loadModuleSource(fileName)
    local localPath = BASE_FOLDER .. "/" .. fileName
    if isfile and readfile and isfile(localPath) then
        return readfile(localPath)
    end
    if REMOTE_BASE_URL and game.HttpGet then
        return game:HttpGet(REMOTE_BASE_URL .. "/" .. fileName .. "?t=" .. tostring(os.time()))
    end
    error("[MzD] Could not load module: " .. fileName .. " (not found locally and REMOTE_BASE_URL is nil)")
end

local ctx = {}

for _, fileName in ipairs(MODULES) do
    local chunkName = "mzd-hub/" .. fileName
    local src = loadModuleSource(fileName)
    local factory, compileErr = loadstring(src, chunkName)
    if not factory then
        if ctx.cleanupAll then pcall(ctx.cleanupAll, false) end
        error("[MzD] Compile error in " .. chunkName .. ": " .. tostring(compileErr))
    end

    local ok, modInitOrErr = xpcall(factory, debug.traceback)
    if not ok then
        if ctx.cleanupAll then pcall(ctx.cleanupAll, false) end
        error("[MzD] Load error in " .. chunkName .. ":\n" .. tostring(modInitOrErr))
    end

    if type(modInitOrErr) ~= "function" then
        if ctx.cleanupAll then pcall(ctx.cleanupAll, false) end
        error("[MzD] Module " .. chunkName .. " must return function(ctx)")
    end

    local initOk, initErr = xpcall(function()
        modInitOrErr(ctx)
    end, debug.traceback)
    if not initOk then
        if ctx.cleanupAll then pcall(ctx.cleanupAll, false) end
        error("[MzD] Init error in " .. chunkName .. ":\n" .. tostring(initErr))
    end
end

return ctx
