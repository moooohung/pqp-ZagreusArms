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
local loader=dofile("asset_loader.lua")
assert(loader.isNativeFx("QuickFlashRed") and loader.isNativeFx("RadialNovaSwordParry")
  and not loader.isNativeFx("not-an-animation"),"native effect allowlist")
local fx=loader.projectileEffects({Effects={{Name="OnHitStun",Active=true,Duration=0.5},
    {Name="Inactive",Active=false,Duration=2}},Effect={Name="Other",Active=true,Duration=0.2}}, {})
assert(#fx.Effects==1 and fx.Effects[1].Duration==0.5 and fx.Effect.Duration==0.2,"source hit effects")
weapons.ZC_SwordWeapon.FireFx="ZC_TestRoot"
assets.fxGraph={ZC_TestRoot={children={"QuickFlashRed"}},
    QuickFlashRed={native=true,children={}}}
local voice={onRoomEnter=function() end,playEmote=function() end,route=function(base,...) return base(...) end}
renderer.install(arms,assets,voice,{})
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
        local special=overrides.WeaponTorchSpecial
        assert(special.Type=="GUN" and special.ProjectileOffsetStart=="LEFT","bow source type and offset")
        assert(special.NumProjectiles==9 and special.ProjectileAngleOffset==12
          and special.ProjectileInterval==0.03 and special.FireOnRelease==false,"bow source spread and timing")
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
-- Exercise aspect registration, including the source-property conversion path.
game.ScreenData={WeaponUpgradeScreen={DisplayOrder={}},WeaponShop={ItemCategories={}}}
game.TraitData={};game.WeaponShopItemData={};game.TraitSetData={}
assets.nativeWeapons={};assets.projectiles={test={}}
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
aspects.register(arms,assets)
assert(game.TraitData.ZagreusBowAspect.PropertyChanges[2].WeaponProperties.NumProjectiles==9,
    "registered bow spread")
assert(game.TraitData.ZagreusGunAspect,"all aspects registered")
print("PASS: six arms, charge/fire, preview close/restore, map, polymorph, native aspects")
