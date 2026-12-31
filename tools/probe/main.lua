local mods=rom.mods
mods["LuaENVY-ENVY"].auto()
rom=rom
_PLUGIN=_PLUGIN
game=rom.game
import_as_fallback(game)
modutil=mods["SGG_Modding-ModUtil"]
local dir=rom.path.combine(rom.paths.plugins_data(),_PLUGIN.guid)
local command=rom.path.combine(dir,"cmd.lua")
local function log(t) rom.log.info("[probe] "..tostring(t)) end
public.log=log
local function profile4()
    local f=io.open(rom.path.combine(os.getenv("USERPROFILE"),"Saved Games","Hades II","activeProfile"),"rb")
    if not f then return false end
    local s=f:read("*a");f:close()
    return s:find("Profile4",1,true)~=nil
end
local env=setmetatable({log=log,rom=rom,mods=mods,store={}},{__index=function(_,k) return game[k] end})
local function poll()
    local f=io.open(command,"rb")
    if not f then return end
    local code=f:read("*a");f:close();os.remove(command)
    if not profile4() then log("refused: profile 4 is not active");return end
    local fn,err=load(code,"cmd","t",env)
    if not fn then log("syntax: "..tostring(err));return end
    local ok,result=pcall(fn)
    log((ok and "ok " or "error ")..tostring(result))
end
local tick=0
local function step()
    tick=tick+1
    if tick%15==0 then local ok,why=pcall(poll);if not ok then log(why) end end
    if env.each then local ok,why=pcall(env.each);if not ok then log("each: "..tostring(why));env.each=nil end end
end
rom.gui.add_always_draw_imgui(step)
mods.on_all_mods_loaded(function() modutil.once_loaded.game(function()
    modutil.mod.Path.Wrap("update",function(base,...)
        local r=table.pack(base(...));step();return table.unpack(r,1,r.n)
    end,modutil.mod.Mod.Register(_PLUGIN.guid))
    log("update hooked")
end) end)
log("ready")