local arms=dofile("arm_data.lua")
local probe=dofile("test_probe.lua")
local clock,charge,fire=0,nil,nil
local hero={ObjectId=1,Traits={},TraitDictionary={}}
local weapon=arms.ARMS.Sword.weapon
local original=weapon
local data,plans,aspects={},{byKey={}},{OriginalAspect={Name="OriginalAspect"}}
for _,key in ipairs(arms.ORDER) do
    local w=arms.ARMS[key].weapon
    data[w]={Name=w}
    aspects[arms.id(key)]={Name=arms.id(key)}
    plans.byKey[key]={bySlot={[w]={carrier="carrier"}},slots={{slot=w,role="attack"},
      {slot=w.."Special",role="special"}}}
end
hero.Traits={{Name="OriginalAspect"}}
local messages={}
game={CurrentHubRoom={Name="Hub_PreRun",AllowEnemyAIActive=true},
    CurrentRun={Hero=hero},WeaponData=data,TraitSetData={Aspects=aspects},
    GetTime=function() return clock end,
    GetEquippedWeapon=function() return weapon end,
    DeepCopyTable=function(t) local r={};for k,v in pairs(t) do r[k]=v end;return r end,
    EquipPlayerWeapon=function(w) weapon=w.Name end,
    UpdateHeroTraitDictionary=function()
        hero.TraitDictionary={}
        for _,t in ipairs(hero.Traits) do hero.TraitDictionary[t.Name]=t end
    end,
    HeroHasTrait=function(n) return hero.TraitDictionary[n]~=nil end,
    AddTraitToHero=function(a)
        local t=a.TraitData or {Name=a.TraitName}
        hero.Traits[#hero.Traits+1]=t
        return t
    end,
    RemoveTrait=function(_,n)
        for i,t in ipairs(hero.Traits) do if t.Name==n then table.remove(hero.Traits,i);break end end
        game.UpdateHeroTraitDictionary()
    end,
    OnWeaponCharging=function(a) charge=a[1] end,
    OnWeaponFired=function(a) fire=a[1] end,
    GetWeaponDataValue=function() return "carrier" end,
    FireWeaponFromUnit=function(a) fire({OwnerTable=hero,name=a.Weapon}) end}
game.UpdateHeroTraitDictionary()
local function visual()
    for _,key in ipairs(arms.ORDER) do
        if game.HeroHasTrait(arms.id(key)) then return {id=2,arm=key} end
    end
    return {}
end
rom={log={info=function(line)
    messages[#messages+1]=line
    if line:find("Input trial ready:",1,true) then
        charge({OwnerTable=hero,name=weapon})
        fire({OwnerTable=hero,name=weapon})
    end
end}}
local run=probe.new({active=function() return true end},{state=visual},arms,plans,{inputProbe=true})
for i=1,1000 do clock=i*0.5;run() end
local ready,ended,finished=0,0,false
for _,m in ipairs(messages) do
    if m:find("Input trial ready:",1,true) then ready=ready+1 end
    if m:find("charge=true, fire=true",1,true) then ended=ended+1 end
    if m:find("Finished;",1,true) then finished=true end
    assert(not m:find("Error:",1,true) and not m:find("Restore failed",1,true),m)
end
assert(ready==6 and ended==6 and finished,"all input trials completed")
assert(weapon==original and #hero.Traits==1 and hero.Traits[1].Name=="OriginalAspect","restored original")
print("PASS: six guarded input trials and restoration")
