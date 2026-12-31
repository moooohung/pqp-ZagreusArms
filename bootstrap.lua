local M={}
local function join(...) return rom.path.combine(...) end
local function exists(p) return type(p)=="string" and p~="" and rom.path.exists(p) end
local function size(p)
    local f=io.open(p,"rb")
    if not f then return nil end
    local n=f:seek("end");f:close();return n
end
local function validHades(p)
    return exists(p) and exists(join(p,"Content","Movies","ZagreusIdle_Bink.bik"))
end
local function resolveHades(c)
    if validHades(c.hadesGameFolder) then return c.hadesGameFolder end
    local journey=rom.mods["NikkelM-Zagreus_Journey"]
    local jc=journey and journey.config
    local other=jc and ((jc.debugging and jc.debugging.hadesGameFolder) or jc.hadesGameFolder)
    if validHades(other) then return other end
    local steam={}
    local function add(p) if p and p~="" then steam[#steam+1]=p end end
    local pf=os.getenv("ProgramFiles(x86)")
    local pf2=os.getenv("ProgramFiles")
    if pf then add(join(pf,"Steam")) end
    if pf2 then add(join(pf2,"Steam")) end
    for i=1,#steam do
        local f=io.open(join(steam[i],"steamapps","libraryfolders.vdf"),"rb")
        if f then
            local data=f:read("*a");f:close()
            for p in data:gmatch('"path"%s*"([^"]+)"') do
                local candidate=join((p:gsub("\\\\","\\")),"steamapps","common","Hades")
                if validHades(candidate) then return candidate end
            end
        end
        local candidate=join(steam[i],"steamapps","common","Hades")
        if validHades(candidate) then return candidate end
    end
    for _,drive in ipairs({"C:","D:","E:","F:","G:","H:"}) do
        for _,tail in ipairs({"SteamLibrary","Steam","Games\\Steam","Program Files (x86)\\Steam"}) do
            local candidate=join(drive.."\\",tail,"steamapps","common","Hades")
            if validHades(candidate) then return candidate end
        end
    end
end
local function converted(p)
    return exists(p) and exists(join(p,"build","content","Game","Animations","ZagCoop_Zagreus.sjson"))
      and exists(join(p,"build","content","Game","Weapons","ZagCoop_Weapons.sjson"))
end
function M.ensure(c,plugin)
    local root=c.assetRoot
    if not converted(root) then
        for _,p in ipairs({join(rom.paths.plugins_data(),plugin.guid,"ZagCoop")}) do
            if converted(p) then root=p;break end
        end
    end
    if not converted(root) then return nil,"converted local ZagCoop reference not found" end
    local content=rom.paths.Content()
    local plan={}
    for _,res in ipairs({"1080p","720p"}) do
        for _,pkg in ipairs({"Base","Gui","Sword","Spear","Shield","Bow","Fist","Gun","Boons"}) do
            for _,ext in ipairs({".pkg",".pkg_manifest"}) do
                local rel=join("Packages",res,"ZagCoop_"..pkg..ext)
                local src=join(root,"build","content",rel)
                local dst=join(content,rel)
                local n=size(src)
                if not n or n==0 then return nil,"missing converted package: "..pkg end
                local old=size(dst)
                if old and old~=n then return nil,"conflicting installed package: "..pkg end
                if not old then plan[#plan+1]={src=src,dst=dst} end
            end
        end
    end
    local hades=resolveHades(c)
    local entries,_,err=sjson.decode_file(join(root,"build","links.json"))
    if not entries or err then return nil,"invalid local movie index" end
    for _,pair in ipairs(entries) do
        local rel=type(pair)=="table" and pair[2]
        if type(rel)=="string" then
            local res,name=rel:match("^Movies/(%d+p)/(Zagreus[%w_%.]+)$")
            if res and name and (name:match("%.bik$") or name:match("%.bik_atlas$")) then
                local dst=join(content,"Movies",res,name)
                if not exists(dst) then
                    if not hades then return nil,"Hades 1 installation not found" end
                    local src=join(hades,"Content","Movies",res=="720p" and "720p" or "",name)
                    if not exists(src) then return nil,"missing local movie: "..name end
                    plan[#plan+1]={src=src,dst=dst}
                end
            end
        end
    end
    for _,f in ipairs(plan) do
        local parent=rom.path.get_parent(f.dst)
        if parent and not exists(parent) then rom.path.create_directory(parent) end
        -- A partial file must never be mistaken for an installed asset.
        local temp=f.dst..".pqp-tmp"
        if exists(temp) then os.remove(temp) end
        local ok,err=rom.path.copy_file(f.src,temp)
        if not ok or size(f.src)~=size(temp) then
            os.remove(temp)
            return nil,"local asset copy failed: "..tostring(err or "incomplete")
        end
        if exists(f.dst) then os.remove(temp);return nil,"asset destination changed" end
        local moved,why=os.rename(temp,f.dst)
        if not moved then os.remove(temp);return nil,"local asset installation failed: "..tostring(why) end
    end
    if #plan>0 then rom.log.info("[pqp-ZagreusArms] Installed "..#plan.." local assets") end
    return root
end
M.resolveHades=resolveHades
return M
