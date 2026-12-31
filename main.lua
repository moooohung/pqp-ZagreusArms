local mods=rom.mods
mods["LuaENVY-ENVY"].auto()
rom=rom
_PLUGIN=_PLUGIN
game=rom.game
import_as_fallback(game)
sjson=mods["SGG_Modding-SJSON"]
modutil=mods["SGG_Modding-ModUtil"]
config=mods["SGG_Modding-Chalk"].auto "config.lua"
public.config=config
if config.enabled==false then return end

local bootstrap=import "bootstrap.lua"
local bootOk,prepared,reason=pcall(bootstrap.ensure,config,_PLUGIN)
if not bootOk then reason=prepared;prepared=nil end
if not prepared then
    rom.log.info("[pqp-ZagreusArms] Local assets unavailable: "..tostring(reason))
    return
end
local arms=import "arm_data.lua"
local assets=import "asset_loader.lua"
local aspects=import "aspect_runtime.lua"
local renderer=import "renderer.lua"
local voice=import "voice.lua"
local combat=import "combat_model.lua"
local adapter=import "native_adapter.lua"
local ok,err=pcall(assets.install,prepared,arms,combat,adapter)
if not ok then
    rom.log.info("[pqp-ZagreusArms] Asset initialization failed: "..tostring(err))
    return
end
local compiled,plans=pcall(combat.compile,arms,assets)
if not compiled then
    rom.log.info("[pqp-ZagreusArms] Combat graph invalid: "..tostring(plans))
    return
end
aspects.texts(arms)
mods.on_all_mods_loaded(function()
    modutil.once_loaded.game(function()
        if public.ready then return end
        local mod=modutil.mod.Mod.Register(_PLUGIN.guid)
        local testSlot=import "test_slot.lua"
        testSlot.install(config,mod)
        aspects.register(arms,assets,plans)
        renderer.install(arms,assets,voice,mod,plans,combat,adapter)
        local probe
        if config.combatProbe==true then
            probe=import "test_probe.lua"
            probe=probe.new(testSlot,renderer,arms,plans,config)
        end
        -- The ImGui draw callback stops when the game window is unfocused.
        -- Run after the game's simulation update instead, as ZagCoop does.
        local updateSeen=false
        local lastError=nil
        local failures=0
        local retryAt=0
        local function tick()
            local now=game.GetTime and game.GetTime({}) or os.clock()
            if now<retryAt then return end
            local good,why=pcall(function()
                renderer.tick()
                if probe then probe() end
            end)
            if not good then
                failures=failures+1
                if failures>=3 then retryAt=now+2;failures=0 end
                if why~=lastError then
                    lastError=why
                    rom.log.info("[pqp-ZagreusArms] Renderer: "..tostring(why))
                end
                pcall(renderer.clear)
            else
                lastError=nil
                failures=0
            end
        end
        if type(update)=="function" then
            modutil.mod.Path.Wrap("update",function(base,...)
                local result=table.pack(base(...))
                if not updateSeen then
                    updateSeen=true
                    rom.log.info("[pqp-ZagreusArms] Simulation update hook active")
                end
                tick()
                return table.unpack(result,1,result.n)
            end,mod)
        else
            rom.log.info("[pqp-ZagreusArms] Game update unavailable; using draw fallback")
        end
        -- Fallback only until the simulation hook has actually run.
        rom.gui.add_always_draw_imgui(function()
            if not updateSeen then tick() end
        end)
        public.ready=true
        rom.log.info("[pqp-ZagreusArms] Pure Lua aspects ready")
    end)
end)