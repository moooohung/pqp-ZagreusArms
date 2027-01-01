local folder=_PLUGIN.plugins_data_mod_folder_path
local function log(text) rom.log.info("[".._PLUGIN.guid.."] "..text) end
local function own(name) return rom.path.combine(folder,name) end

-- Hell2Modding loads every .gpk in plugins_data even when this plugin cannot start, and the
-- engine crashes on one whose string database was not registered. So the package ships them
-- as .gpk.za, which it does not pick up, and each is registered here with its database,
-- before any dependency or config check. add_granny_file must not serve the databases:
-- the engine loads every name it holds as a container.
for _,key in ipairs({"Sword","Spear","Shield","Bow","Fist","Gun"}) do
    for _,part in ipairs({"Model","Motion"}) do
        local name=_PLUGIN.guid.."-"..key..part
        local gpk,sdb=own(name..".gpk.za"),own(name..".sdb")
        if rom.path.exists(gpk) and rom.path.exists(sdb) then
            rom.data.register_file_redirect("GR2/_Optimized/"..name..".sdb",sdb)
            rom.data.add_granny_file(name..".gpk",gpk)
        end
    end
end

local mods=rom.mods
mods["LuaENVY-ENVY"].auto()
rom=rom
_PLUGIN=_PLUGIN
game=rom.game
modutil=mods["SGG_Modding-ModUtil"]
config=mods["SGG_Modding-Chalk"].auto "config.lua"
public.config=config
if config.enabled==false then return end

local file=io.open(own("arms.lua"),"rb")
if not file then log("No arms: arms.lua is missing from "..folder);return end
local built=assert(load(file:read("*a"),"=arms.lua","t",{}))()
file:close()

-- An arm without its files stays out; the others still work.
local arms={}
for _,key in ipairs({"Sword","Spear","Shield","Bow","Fist","Gun"}) do
    local arm=built.arms[key]
    if arm then
        local missing
        local files={key.."Model.gpk.za",key.."Motion.gpk.za",key.."Model.sdb",key.."Motion.sdb","Common.pkg"}
        -- Only an arm with frames of its own comes with a package.
        if arm.pkg then files[#files+1]=key..".pkg" end
        for _,name in ipairs(files) do
            name=_PLUGIN.guid.."-"..name
            if not rom.path.exists(own(name)) then missing=name;break end
        end
        if missing then log(key.." is off: "..missing.." is missing")
        else
            arm.key=key
            arm.package=arm.pkg and own(_PLUGIN.guid.."-"..key) or nil
            arms[#arms+1]=arm
        end
    end
end
if #arms==0 then return end

-- The engine reads our own definition files by itself. Only the effects of the
-- shared weapon slots have to go into the vanilla file; they stay inactive there.
-- Other mods may have rewritten the file, so nothing is assumed about its layout.
rom.data.on_sjson_read_as_string(function(_,text)
    local left={}
    for slot in pairs(built.inject) do left[slot]=true end
    local head,rows=text:match("^(.-%[)(.*)$")
    rows=(rows or ""):gsub("%b{}",function(row)
        local slot=row:sub(2,-2):gsub("%b{}",""):match('%f[%w]Name%s*=%s*"([^"]+)"')
        local _,list=row:find("%f[%w]Effects%s*=%s*%[")
        if not left[slot] or not list then return end
        left[slot]=nil
        return row:sub(1,list).."\n"..built.inject[slot]..row:sub(list+1)
    end)
    for slot in pairs(left) do log("No effects for "..slot) end
    return head and head..rows
end,rom.path.combine(rom.paths.Content(),"Game/Weapons/PlayerWeapons.sjson"))
local aspects=import "aspects.lua"
modutil.once_loaded.game(function()
    aspects.register(arms,own(_PLUGIN.guid.."-Common"),modutil.mod.Mod.Register(_PLUGIN.guid),own("boons_data.lua"))
    log(#arms.." arms ready")
end)
mods.on_all_mods_loaded(function() modutil.once_loaded.game(aspects.keepChoices) end)
