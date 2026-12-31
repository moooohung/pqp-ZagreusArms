local M={}
-- Only the explicitly designated test slot receives resources. Never apply
-- this to a run or a different profile, and never write the save directly.
function M.active()
    local home=os.getenv("USERPROFILE")
    if not home then return false end
    local dir=rom.path.combine(home,"Saved Games","Hades II")
    local f=io.open(rom.path.combine(dir,"activeProfile"),"rb")
    if not f then return false end
    local data=f:read("*a");f:close()
    return data=="SGB1"..string.char(8,0,0,0).."Profile4"
end
function M.grant()
    local gs=game.GameState
    local amount=tonumber(config.testProfileSilver) or 0
    if amount<=0 or not gs or not gs.Resources or not gs.WorldUpgrades or not M.active() then return end
    if gs.PqpZagreusArmsTestGrant then return end
    local silver=gs.Resources.OreFSilver or 0
    if silver<amount then
        -- DoPatches can run before CurrentRun exists, so AddResource is
        -- unsafe here. Update the selected test profile's persistent counters.
        local delta=math.floor(amount-silver)
        gs.Resources.OreFSilver=silver+delta
        if gs.LifetimeResourcesGained then
            gs.LifetimeResourcesGained.OreFSilver=(gs.LifetimeResourcesGained.OreFSilver or 0)+delta
        end
    end
    gs.WorldUpgrades.WorldUpgradeWeaponUpgradeSystem=true
    gs.PqpZagreusArmsTestGrant=true
    rom.log.info("[pqp-ZagreusArms] Test profile prepared")
end
function M.install(_,mod)
    if type(game.DoPatches)~="function" then return end
    modutil.mod.Path.Wrap("DoPatches",function(base,...)
        local result=table.pack(base(...))
        M.grant()
        return table.unpack(result,1,result.n)
    end,mod)
end
return M
