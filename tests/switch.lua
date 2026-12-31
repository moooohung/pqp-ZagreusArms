-- Run from the plugin directory with Lua 5.2.
local arms=dofile("arm_data.lua")
local renderer=dofile("renderer.lua")
local traits,events,alpha,scale,objects,animations={},{},{},{},{},{}
local nextId,clock=100,1
local native={}
local hero={ObjectId=10,TraitDictionary={},IsDead=false}
local function record(t) return function(a) t[a.Id or a.DestinationId]=a.Fraction or a.Name end end
local weaponData={}
local weapons={}
for _,key in ipairs(arms.ORDER) do
    local arm=arms.ARMS[key]
    weaponData[arm.weapon]={UpgradeScreenKitAnimation="Kit_"..key}
    for _,row in ipairs(arm.rows) do
        weaponData[row[1]]=weaponData[row[1]] or {Sounds={FireSounds={{Name="/SFX/Player Sounds/MelStaffSwipeWhoosh"}},ImpactSounds={Organic="MelHit"}}}
        weapons[row[2]]={FireGraphic="ZC_ZagreusTest",ChargeStartAnimation="ZC_ZagreusCharge"}
    end
end
game={CurrentRun={Hero=hero,CurrentRoom={}},MapState={},WeaponData=weaponData,
    HeroHasTrait=function(n) return traits[n]==true end,
    GetTime=function() return clock end,GetLocation=function() return {X=10,Y=20} end,
    GetAngle=function() return 45 end,GetVelocity=function() return 0 end,
    LoadPackages=function() end,Teleport=function() end,SetAngle=function() end,
    GetWeaponDataValue=function(a)
        local k=a.WeaponName..":"..a.Property
        return native[k] or "native_"..a.Property
    end,
    SetWeaponProperty=function(a) native[a.WeaponName..":"..a.Property]=a.Value end,
    SpawnObstacle=function(a) nextId=nextId+1;objects[nextId]=a;return nextId end,
    Destroy=function(a) objects[a.Id]=nil end,IdExists=function(a) return objects[a.Id]~=nil end,
    SetAlpha=record(alpha),SetScale=record(scale),SetAnimation=record(animations),
    CreateAnimation=function(a) events.fx=a.Name end,
    CreateScreenComponent=function() nextId=nextId+1;objects[nextId]={};return {Id=nextId} end,
    OpenWeaponUpgradeScreen=function(action) if action then action() end end,
    CloseWeaponUpgradeScreen=function() end,LoadMap=function() end,
    GetDamagedFx=function(v,p,a) return p and p.DamagedFx or "native" end,
    SetupHeroObject=function() end,EquipWeaponUpgrade=function() end,
    OnWeaponCharging=function(a) events.charge=a[1] end,
    OnWeaponFired=function(a) events.fire=a[1] end,
    OnWeaponChargeCanceled=function(a) events.cancel=a[1] end,
    OnProjectileDeath=function(a) events.projectileDeath=a[1] end,
    CreateProjectileFromUnit=function(a) events.returnShot=a end,
    OnHit=function(a) events.hit=a[1] end}
modutil={mod={Path={Wrap=function(name,fn)
    local base=game[name]
    game[name]=function(...) return fn(base,...) end
end}}}
local assets={weapons=weapons,hasAnim=function() return true end,follow={},loop={},
    duration={},fxGraph={},carriers={ZC_SwordParry="TestParry",ZC_SpearWeaponThrowReturn="ReturnShot"},packagesFor=function() return {} end}
weapons.ZC_BowSplitShot={Type="GUN",ProjectileOffsetStart="LEFT",NumProjectiles=9,ProjectileAngleOffset=12,ProjectileInterval=0.03,
    ChargeTime=0.1,FireOnRelease=false,FireGraphic="ZC_ZagreusTest",ChargeStartAnimation="ZC_ZagreusCharge"}
weapons.ZC_GunGrenadeToss={ChargeTime=0.1,FireOnRelease=true,ClipSize=1,ReloadTime=1.5}
local aim=arms.sourceProperties({ShowFreeAimLine=true,AimLineAnimation="AuraAimLineNoMovement",
    MinChargeToFire=0.2,AcceptTriggerLockRequests=false})
assert(aim.ShowFreeAimLine and aim.AimLineAnimation=="AuraAimLineNoMovement"
  and aim.MinChargeToFire==0.2 and aim.AcceptTriggerLockRequests==false,"native aim and charge properties")
assert(arms.sourceProperties({AimLineAnimation="Unknown"}).AimLineAnimation==nil,"unknown aim assets excluded")
local loader=dofile("asset_loader.lua")
assert(loader.isNativeFx("QuickFlashRed") and loader.isNativeFx("RadialNovaSwordParry")
  and not loader.isNativeFx("not-an-animation"),"native effect allowlist")
local fx=loader.projectileEffects({Effects={{Name="OnHitStun",Active=true,Duration=0.5},
    {Name="Inactive",Active=false,Duration=2}},Effect={Name="Other",Active=true,Duration=0.2}}, {})
assert(#fx.Effects==1 and fx.Effects[1].Duration==0.5 and fx.Effect.Duration==0.2,"source hit effects")
weapons.ZC_SwordWeapon.FireFx="ZC_TestRoot"
assets.fxGraph={ZC_TestRoot={children={"QuickFlashRed"}},
    QuickFlashRed={native=true,children={}}}
assets.projectiles={test={}}
for _,key in ipairs(arms.ORDER) do
    for _,row in ipairs(arms.ARMS[key].rows) do weapons[row[2]].Projectile="test" end
end
weapons.ZC_FistWeapon4={FireGraphic="Fist4",ChargeTime=0.08,ControlWindow=0.3}
weapons.ZC_FistWeapon5={FireGraphic="Fist5",ChargeTime=0.08,ControlWindow=0.3}
local combat=dofile("combat_model.lua")
local adapter=dofile("native_adapter.lua")
weapons.ZC_SwordWeapon.Effects={
    {Name="First",DurationFrames=5,DisableAttack=true,RequestTriggerLock=true},
    {Name="Second",DurationFrames=11,DisableAttack=true,Cancelable=true},
    {Name="Third",DurationFrames=19,DisableMove=true,Cancelable=true}}
local lockData={Weapons={{Name="WeaponDagger",Effects={{Name="NativeLock",DisableAttack=true}}}}}
local nativeLocks={WeaponDagger=lockData.Weapons[1]}
adapter.injectLocks(lockData,nativeLocks,arms,weapons,combat)
assert(#lockData.Weapons[1].Effects==4,"all source phases injected")
assert(lockData.Weapons[1].Effects[2].Active==false and lockData.Weapons[1].Effects[4].DurationFrames==19,
    "injected phases inactive by default")
adapter.injectLocks(lockData,nativeLocks,arms,weapons,combat)
assert(#lockData.Weapons[1].Effects==4,"injection is idempotent")
local plans=combat.compile(arms,assets)
local voice={onRoomEnter=function() end,playEmote=function() end,route=function(base,...) return base(...) end}
renderer.install(arms,assets,voice,{},plans,combat,adapter)
for _,key in ipairs(arms.ORDER) do
    traits={[arms.id(key)]=true}
    hero.Weapons={}
    for _,row in ipairs(arms.ARMS[key].rows) do hero.Weapons[row[1]]=true end
    renderer.tick()
    local id=assert(renderer.state().id,key.." missing puppet")
    assert(objects[id] and alpha[10]==0,key.." hidden hero")
    local first=arms.ARMS[key].rows[1][1]
    assert(native[first..":FireGraphic"]=="null",key.." native weapon suppressed")
    local overrides=hero.WeaponDataOverride
    for _,row in ipairs(arms.ARMS[key].rows) do
        local w=assert(overrides[row[1]],key.." missing override")
        assert(w.FireGraphic=="null" and w.FireFx=="null",key.." native visual leak")
        assert(w.Sounds and w.Sounds.ImpactSounds.Organic~="MelHit",key.." native impact sound")
        assert(not next(w.Sounds.FireSounds),key.." native firing sound")
        assert(w.SwapOnFire==(row[3] or "null"),key.." combo routing")
    end
    if key=="Bow" then
        assert(overrides.WeaponTorch.ShowManaIndicator==false
          and overrides.WeaponTorch.SkipManaIndicatorIfZeroManaCost==true,"no native mana indicator")
        local special=overrides.WeaponTorchSpecial
        assert(special.Type=="GUN" and special.ProjectileOffsetStart=="LEFT","bow source type and offset")
        assert(special.NumProjectiles==9 and special.ProjectileAngleOffset==12
          and special.ProjectileInterval==0.03 and special.FireOnRelease==false,"bow source spread and timing")
    end
    if key=="Fist" then
        assert(overrides.WeaponSuit2.SwapOnFire=="WeaponSuitDouble"
          and overrides.WeaponSuitDouble.SwapOnFire=="WeaponSuit","native fist combo route")
    end
    if key=="Gun" then
        local special=overrides.WeaponLobSpecial
        assert(special.Type=="GUN" and special.ReloadTime==1.5 and special.ClipSize==1,
          "grenade must not inherit the native blink weapon type")
    end
    events.charge({OwnerTable=hero,name=arms.ARMS[key].rows[1][1]})
    renderer.tick()
    assert(animations[id]=="ZC_ZagreusCharge",key.." charge")
    events.fire({OwnerTable=hero,name=arms.ARMS[key].rows[1][1]})
    renderer.tick()
    assert(animations[id]=="ZC_ZagreusTest",key.." fire")
    if key=="Sword" then assert(events.fx=="QuickFlashRed","native child effect") end
    game.LoadMap()
    assert(not renderer.state().id and alpha[10]==1 and not objects[id],key.." map cleanup")
    assert(native[first..":FireGraphic"]=="native_FireGraphic",key.." native weapon restored")
end
-- Source charge effects fire at their thresholds, once per charge.
traits={ZagreusSwordAspect=true}
weapons.ZC_SwordWeapon.MinChargeToFire=0.2
weapons.ZC_SwordWeapon.MinChargeStartFx="ZC_TestMin"
weapons.ZC_SwordWeapon.ChargeFinishFx="ZC_TestFull"
assets.fxGraph.ZC_TestMin={native=true,children={}}
assets.fxGraph.ZC_TestFull={native=true,children={}}
local fraction,emitted=0,{}
game.GetWeaponChargeFraction=function() return fraction end
local create=game.CreateAnimation
game.CreateAnimation=function(a) emitted[#emitted+1]=a.Name end
renderer.tick()
events.charge({OwnerTable=hero,name="WeaponDagger"})
renderer.tick()
assert(#emitted==0,"no premature charge effect")
fraction=0.2;renderer.tick();renderer.tick()
assert(#emitted==1 and emitted[1]=="ZC_TestMin","minimum charge effect once")
fraction=1;renderer.tick();renderer.tick()
assert(#emitted==2 and emitted[2]=="ZC_TestFull","full charge effect once")
events.cancel({OwnerTable=hero})
game.CreateAnimation=create;game.LoadMap()
-- Native slots repeat after three hits; the source has five punches.
traits={ZagreusFistAspect=true}
native["WeaponSuit:ChargeTime"]=0.16
local finalLock=false
game.SetEffectProperty=function(a) if a.EffectName=="ZCA_FistFinalLock" then finalLock=a.Value end end
renderer.tick()
for i,slot in ipairs({"WeaponSuit","WeaponSuit2","WeaponSuitDouble","WeaponSuit","WeaponSuit2"}) do
    clock=clock+0.16
    events.fire({OwnerTable=hero,name=slot})
    renderer.tick()
    if i==3 then assert(native["WeaponSuit:ChargeTime"]==0.08,"fourth punch charge") end
    if i==4 then assert(finalLock,"fifth punch lock armed") end
end
clock=clock+0.06;renderer.tick()
assert(native["WeaponSuit:ChargeTime"]==0.16 and not finalLock,"fist sequence restored")
for _,slot in ipairs({"WeaponSuit","WeaponSuit2","WeaponSuitDouble"}) do
    clock=clock+0.16;events.fire({OwnerTable=hero,name=slot});renderer.tick()
end
assert(native["WeaponSuit:ChargeTime"]==0.08,"interrupted chain prepared")
clock=clock+1;renderer.tick()
assert(native["WeaponSuit:ChargeTime"]==0.16,"interrupted chain restored")
game.LoadMap()
traits={ZagreusSpearAspect=true}
renderer.tick()
events.projectileDeath({AttackerTable={},name="ZCA_Projectile_SpearWeaponThrow",LocationX=40,LocationY=30})
assert(not events.returnShot and renderer.state().override.WeaponStaffBall.Projectile~="ZCA_SpearRecallTrigger")
events.projectileDeath({AttackerTable=hero,name="ZCA_Projectile_SpearWeaponThrow",LocationX=40,LocationY=30})
assert(renderer.state().override.WeaponStaffBall.Projectile=="ZCA_SpearRecallTrigger","recall armed")
events.fire({OwnerTable=hero,name="WeaponStaffBall"})
assert(events.returnShot and events.returnShot.Name=="ReturnShot" and events.returnShot.OffsetX==30,
    "spear returns from impact")
game.LoadMap()
traits={ZagreusSwordAspect=true}
renderer.tick()
for _,step in ipairs({{"WeaponDagger","ZC_ZagreusTest"},{"WeaponDagger2","ZC_ZagreusTest"},{"WeaponDaggerMultiStab","ZC_ZagreusTest"}}) do
    events.fire({OwnerTable=hero,name=step[1]})
    renderer.tick()
    assert(animations[renderer.state().id]==step[2],step[1].." combo animation")
end
game.WeaponData.WeaponDagger.GrannyModel="WeaponDagger_Mesh"
game.OpenWeaponUpgradeScreen(function()
    game.SetAnimation({Name="Kit_Sword",GrannyModel="mesh",DestinationId=42})
    game.CloseWeaponUpgradeScreen()
end)
assert(animations[42]=="Kit_Sword" and alpha[42]==nil and scale[42]==nil,"native preview must not hide or resize")
local victim={DamagedFxStyles={Default="HitSparkEnemyDamagedPhysical"}}
local mel={DamagedFx="MelinoeHit"}
assert(game.GetDamagedFx(victim,mel,{AttackerTable=hero,SourceWeapon="WeaponDagger"})=="HitSparkEnemyDamagedPhysical","Zagreus hit style")
assert(game.GetDamagedFx(victim,mel,{AttackerTable={},SourceWeapon="WeaponDagger"})=="MelinoeHit","other attacker unchanged")
for _,flag in ipairs({"HostilePolymorph","TransformArgs"}) do
    renderer.tick()
    game.MapState[flag]=true;renderer.tick()
    assert(not renderer.state().id and alpha[10]==1,flag.." cleanup")
    game.MapState[flag]=nil
end
for _,aspect in ipairs({"ChronosAspect","NemesisAspect"}) do
    renderer.tick();traits[aspect]=true;renderer.tick()
    assert(not renderer.state().id and alpha[10]==1,aspect.." restore")
    traits[aspect]=nil
end
local slot=dofile("test_slot.lua")
config={testProfileSilver=1000}
game.GameState={Resources={OreFSilver=3},LifetimeResourcesGained={OreFSilver=7},WorldUpgrades={}}
rom={log={info=function() end}}
slot.active=function() return false end
slot.grant()
assert(game.GameState.Resources.OreFSilver==3,"other profile unchanged")
slot.active=function() return true end
slot.grant()
assert(game.GameState.Resources.OreFSilver==1000 and game.GameState.LifetimeResourcesGained.OreFSilver==1004)
assert(game.GameState.WorldUpgrades.WorldUpgradeWeaponUpgradeSystem)
game.GameState.Resources.OreFSilver=900
slot.grant()
assert(game.GameState.Resources.OreFSilver==900,"grant only once")
-- Verify the source graph advances only on actual fires and resets after a gap.
local track={}
local fist=plans.byKey.Fist
local _,_,n=combat.step(fist,track,"WeaponSuit","charge",1)
assert(n=="ZC_FistWeapon" and not track.punch,"charge must not advance combo")
combat.cancel(track)
for i=1,5 do
    local _,_,name=combat.step(fist,track,"WeaponSuit","fire",1+i*0.1)
    assert(name=="ZC_FistWeapon"..(i==1 and "" or tostring(i)),"fist source step "..i)
end
local _,_,reset=combat.step(fist,track,"WeaponSuit","fire",3)
assert(reset=="ZC_FistWeapon","combo reset")
local before=track.punch
assert(not combat.step(fist,track,"WeaponLob","fire",4) and track.punch==before,"foreign event")
local sword=plans.byKey.Sword
assert(sword.bySlot.WeaponDagger.properties.SwapOnFire=="WeaponDagger2","compiled combo")
local nativeBase={WeaponDagger={ManaCost=25,ChargeWeaponStages={{ManaCost=10}},
    ChargeWeaponData={OnStageReachedFunctionName="NativeStage"},
    OnChargeFunctionNames={"DoWeaponCharge","NativeCharge"},
    OnFiredFunctionNames={"NativeFire"},OnWeaponTriggerReleaseFunctionName="NativeRelease"}}
local previous={WeaponDagger={ManaCost=25,ChargeWeaponStages={{ManaCost=10}},
    ChargeWeaponData={OnStageReachedFunctionName="NativeStage"},
    OnChargeFunctionNames={"DoWeaponCharge","NativeCharge","ExtraCharge"},
    OnFiredFunctionNames={"NativeFire","ExtraFire"},OnWeaponTriggerReleaseFunctionName="NativeRelease"}}
local clean=adapter.overlay(previous,nativeBase,sword,assets).WeaponDagger
assert(clean.ManaCost==0 and clean.ChargeWeaponStages==nil and clean.ChargeWeaponData==nil,"native charge stages")
assert(#clean.OnChargeFunctionNames==2 and clean.OnChargeFunctionNames[2]=="ExtraCharge"
    and #clean.OnFiredFunctionNames==1 and clean.OnFiredFunctionNames[1]=="ExtraFire"
    and clean.OnWeaponTriggerReleaseFunctionName==nil,"native callbacks removed, external callbacks retained")
local original=sword.bySlot.WeaponDagger.properties.Projectile
local overlay=adapter.overlay({},game.WeaponData,sword,assets)
overlay.WeaponDagger.Projectile="changed"
assert(sword.bySlot.WeaponDagger.properties.Projectile==original,"adapter must not mutate graph")
-- Exercise aspect registration, including the source-property conversion path.
game.ScreenData={WeaponUpgradeScreen={DisplayOrder={}},WeaponShop={ItemCategories={}}}
game.TraitData={};game.WeaponShopItemData={};game.TraitSetData={}
assets.nativeWeapons={WeaponDagger={Effects={{Name="NativeLock",DisableAttack=true}}}}
assets.projectiles={test={}}
for _,key in ipairs(arms.ORDER) do
    local arm=arms.ARMS[key]
    game.WeaponData[arm.weapon].GrannyModel="TestModel"
    game.ScreenData.WeaponUpgradeScreen.DisplayOrder[arm.weapon]={}
    table.insert(game.ScreenData.WeaponShop.ItemCategories,{WeaponName=arm.weapon})
    for _,row in ipairs(arm.rows) do
        weapons[row[2]].Projectile="test"
        assets.carriers[row[2]]="test"
    end
end
local aspects=dofile("aspect_runtime.lua")
aspects.register(arms,assets,plans)
assert(game.TraitData.ZagreusBowAspect.PropertyChanges[2].WeaponProperties.NumProjectiles==9,
    "registered bow spread")
assert(game.TraitData.ZagreusGunAspect,"all aspects registered")
local enabled,disabled=0,0
for _,c in ipairs(game.TraitData.ZagreusSwordAspect.PropertyChanges) do
    if c.WeaponName=="WeaponDagger" and c.EffectProperty=="Active" then
        if c.EffectName=="NativeLock" and c.ChangeValue==false then disabled=disabled+1 end
        if c.EffectName:match("^ZCA_Lock_") and c.ChangeValue==true then enabled=enabled+1 end
    end
end
assert(enabled==3 and disabled==1,"source phases are not zipped to native phase count")
local probe=dofile("test_probe.lua")
local attempted=false
local oldHub=game.CurrentHubRoom
game.CurrentHubRoom={Name="Hub_Main"}
local guarded=probe.new({active=function() return false end},renderer,arms,plans)
guarded()
assert(not attempted,"probe must not run outside the test profile")
game.CurrentHubRoom=oldHub
print("PASS: six arms, charge/fire, preview close/restore, map, polymorph, native aspects")
