local M={}
local hammers=import "hammers.lua"
local omega=import "omega.lua"
local boons=import "boons.lua"
-- Vanilla weapon each arm takes the place of.
local HOST={Sword="WeaponDagger",Spear="WeaponStaffSwing",Shield="WeaponAxe",
    Bow="WeaponTorch",Fist="WeaponSuit",Gun="WeaponLob"}
local BODY,WALL="/SFX/SwordWallHitClank","/SFX/SwordWallHitClankSmall"
local IMPACT={Sword={BODY,WALL},Spear={BODY,WALL},
    Shield={"/SFX/MetalOrganicHitSHIELD","/SFX/Player Sounds/ShieldObstacleHit"},
    Bow={"/SFX/DaggerImpactOrganic",WALL},Fist={"/SFX/MetalOrganicHitSHIELD",WALL},
    Gun={"/SFX/DaggerImpactOrganic",WALL}}
-- What drives a host weapon's own charge stages, ammo and channeling.
local HOST_LOGIC={"ChargeWeaponStages","ChargeWeaponData","OnChargeFunctionNames","OnFiredFunctionNames",
    "OnWeaponTriggerReleaseFunctionName","CustomChannelSlowEvent","OnEnemyDamagedFunction",
    "OnProjectileDeathFunction","OnProjectileDeathFunctionArgs","CompleteObjectivesOnStagedFire",
    "HideChargeDuration","HideChargeDurationIncludesBlinkDuration","ShowManaIndicator",
    "ScaledFireEndEffects","Using","BlockChargeStageModifiers"}

local function add(list,value)
    for _,v in ipairs(list) do if v==value then return end end
    list[#list+1]=value
end

local function changes(arm)
    local out={}
    for _,s in ipairs(arm.slots) do
        out[#out+1]={WeaponName=s.slot,ExcludeLinked=true,WeaponProperties=s.props}
        for active,names in pairs({[true]=s.on,[false]=s.off}) do
            for _,name in ipairs(names) do
                out[#out+1]={WeaponName=s.slot,ExcludeLinked=true,EffectName=name,EffectProperty="Active",
                    ChangeValue=active,ChangeType="Absolute"}
            end
        end
    end
    return out
end

-- Melinoe keeps her voice; the arm brings its own weapon sounds with its motions.
local function voices(sounds)
    local out={}
    for _,s in ipairs(sounds or {}) do
        if type(s.Name)=="string" and s.Name:find("/VO/",1,true) then out[#out+1]=s end
    end
    return out
end

local function override(arm)
    local host,out=HOST[arm.key],{}
    local body,wall=table.unpack(IMPACT[arm.key])
    for _,s in ipairs(arm.slots) do
        local native=game.WeaponData[s.slot].Sounds or {}
        out[s.slot]={ManaCost=0,Sounds={FireSounds=voices(native.FireSounds),ChargeSounds=voices(native.ChargeSounds),
            ImpactSounds={Organic=body,Bone=body,Default=body,Robot=wall,Stone=wall,Brick=wall,Metal=wall,Armored=wall,
                Invulnerable=wall,StoneObstacle=wall,BrickObstacle=wall,MetalObstacle=wall}}}
    end
    out[host].SwapAnimations=arm.swap
    out[host].UnequipAnimation="MelinoeIdleWeaponless"
    out[host].WeaponInteractAnimation="MelinoeInteract"
    local spin=arm.spin
    if spin then
        local slot,stages=out[spin.slot],{}
        for i,s in ipairs(spin.stages) do
            stages[i]={Wait=s.wait,WeaponProperties={Projectile=s.projectile},HideStageReachedFx=true,ZA_Effect=s.anim}
        end
        slot.ChargeWeaponStages=stages
        slot.OnChargeFunctionNames={"DoWeaponCharge"}
        -- Without an emptying function the game keeps the charged projectile.
        slot.ChargeWeaponData={OnChargeStartFunctionName="ZA_SpinCharge",
            OnStageReachedFunctionName="ZA_SpinStage",EmptyChargeFunctionName="ZA_SpinEmpty"}
        out.WeaponStaffBall.OnFiredFunctionNames={"ZA_SpearThrown"}
        out.WeaponStaffBall.OnProjectileDeathFunction="ZA_SpearLanded"
    end
    local reload=arm.reload
    if reload then
        local slot=out[reload.slot]
        slot.MaxAmmo=reload.rounds
        slot.OnFiredFunctionNames={"ZA_GunFired"}
        slot.FailToFireFunctionName="ZA_GunEmpty"
    end
    if arm.key=="Shield" then
        out.WeaponAxeSpecial.OnFiredFunctionNames={"ZA_ShieldThrown"}
        out.WeaponAxeSpecial.OnProjectileDeathFunction="ZA_ShieldReturned"
    end
    return out
end

local function hero() return game.CurrentRun.Hero.ObjectId end

local function show(name)
    if name then game.CreateAnimation({Name=name,DestinationId=hero()}) end
end

local function hold(arm,visible)
    for from,to in pairs(arm.swap) do
        if visible then game.SwapAnimation({Name=from,DestinationName=to})
        else game.SwapAnimation({Name=from,Reverse=true}) end
    end
end

-- What the game's weapon events run for the Hades I moves Hades II has nothing for.
local function spearEvents(arm)
    local spin=arm.spin
    local function landed() return game.GetIdsByType({Name="ZA_SpearReturnPoint"})[1] end
    local function thrown(out)
        for _,name in ipairs({"ZA_SpearRush","ZA_SpearWeaponThrowReturn"}) do
            game.SetWeaponProperty({WeaponName=name,DestinationId=hero(),Property="Enabled",Value=out})
        end
    end
    local function rush(spear)
        hold(arm,true)
        local range=math.min(game.GetDistance({Id=hero(),DestinationId=spear}),1200)
        for _,property in ipairs({"WeaponRange","BlinkMaxRange"}) do
            game.SetWeaponProperty({WeaponName="ZA_SpearRushWeapon",DestinationId=hero(),Property=property,Value=range})
        end
        game.FireWeaponFromUnit({Weapon="ZA_SpearRushWeapon",Id=hero(),DestinationId=spear,AutoEquip=true})
        game.thread(function()
            game.wait(0.21,game.RoomThreadName)
            game.Destroy({Id=spear})
        end)
    end
    local function recall(spear)
        hold(arm,true)
        game.CreateProjectileFromUnit({WeaponName="ZA_SpearWeaponThrowReturn",Name="ZA_SpearWeaponThrowReturn",Id=hero(),DestinationId=spear,
            FireFromTarget=true,Angle=game.GetAngleBetween({Id=spear,DestinationId=hero()})})
        game.Destroy({Id=spear})
        game.SwapWeapon({Name="ZA_SpearRush",SwapWeaponName="WeaponStaffBall",DestinationId=hero()})
        thrown(false)
    end
    -- A press while the spear still flies is kept until it lands.
    local function onSpear(action)
        local spear=landed()
        if spear then action(spear) else game.SessionMapState.ZA_SpearPress=action end
    end
    function game.ZA_SpearThrown()
        game.SessionMapState.ZA_SpearPress=nil
        game.Destroy({Ids=game.GetIdsByType({Name="ZA_SpearReturnPoint"})})
        thrown(true)
        hold(arm,false)
    end
    function game.ZA_SpearRushFired()
        thrown(false)
        onSpear(rush)
    end
    function game.ZA_SpearRecallFired() onSpear(recall) end
    function game.ZA_SpearLanded()
        if not game.SessionMapState.ZA_SpearPress then return end
        game.thread(function()
            game.wait(0.02,game.RoomThreadName)
            local press,spear=game.SessionMapState.ZA_SpearPress,landed()
            if press and spear then
                game.SessionMapState.ZA_SpearPress=nil
                press(spear)
            end
        end)
    end
    function game.ZA_SpinCharge(weapon)
        -- The game calls this before every stage; only the first call starts the charge.
        if (game.MapState.WeaponCharge[weapon.Name] or 0)==0 then show(boons.spinAnim(spin.charge)) end
    end
    function game.ZA_SpinStage(_,stage) show(boons.spinAnim(stage.ZA_Effect)) end
    function game.ZA_SpinEmpty() end
end

local function gunEvents(reload)
    local slot=reload.slot
    function game.ZA_GunFired()
        game.thread(function()
            game.wait(reload.delay,game.RoomThreadName)
            if game.GetCurrentAmmo(slot)>0 or game.SessionMapState.ZA_Reloading then return end
            game.SessionMapState.ZA_Reloading=true
            show(reload.start)
            game.wait(reload.time,game.RoomThreadName)
            game.SessionMapState.ZA_Reloading=nil
            game.UpdateWeaponAmmo(slot,game.GetMaxAmmo(slot)-game.GetCurrentAmmo(slot))
            show(reload.done)
        end)
    end
    function game.ZA_GunEmpty()
        if game.GetCurrentAmmo(slot)<=0 then show(reload.empty) end
    end
end

local function shieldEvents(arm)
    function game.ZA_ShieldThrown() hold(arm,false) end
    function game.ZA_ShieldReturned() hold(arm,true) end
end

-- Which function of ours each extra weapon runs when it fires.
local FIRED={ZA_SpearRush="ZA_SpearRushFired",ZA_SpearWeaponThrowReturn="ZA_SpearRecallFired"}

local function shop(id,host)
    local item=game.WeaponShopItemData
    item[id]={Name=id,WeaponName=host,HideAfterPurchased=true,IconScale=0.8,UnlockTextId="WeaponShopAspectUnlock",
        SkipAutoEquip=true,Cost={OreFSilver=1},
        GameStateRequirements={{PathTrue={"GameState","WorldUpgrades","WorldUpgradeWeaponUpgradeSystem"}}}}
    local names={id}
    for rank=2,5 do
        names[rank]=id..rank
        item[id..rank]={Name=id..rank,WeaponName=host,TraitUpgrade=id,InheritFrom={"BaseWeaponUpgrade"},IconScale=0.8,
            HideAfterPurchased=rank<5,Cost={WeaponPointsRare=rank==5 and 2 or 1},
            GameStateRequirements={{PathTrue={"GameState","WeaponsUnlocked",names[rank-1]}}}}
    end
    for _,category in ipairs(game.ScreenData.WeaponShop.ItemCategories) do
        if category.WeaponName==host then for _,name in ipairs(names) do add(category,name) end end
    end
end

local byTrait,plugin={},nil

-- MelinoeCallsForAid saves Melinoe's aspect over the axe when it brings Chronos into the
-- training room, and over the staff when it brings Nemesis; the player's choice of ours is put back.
-- Call once every mod has loaded, so that its functions exist.
function M.keepChoices()
    local other=game["JarlUlsfark-MelinoeCallsForAid"]
    if not other or not plugin then return end
    local summons={SummonNeoChronos="WeaponAxe",SummonNemesis="WeaponStaffSwing"}
    for name,host in pairs(summons) do
        if other[name] then
            modutil.mod.Path.Wrap("JarlUlsfark-MelinoeCallsForAid."..name,function(base,...)
                local saved=game.GameState.LastWeaponUpgradeName
                local before=saved[host]
                base(...)
                -- Nemesis takes seconds to arrive: an aspect of ours held by then is the newer choice.
                for id,arm in pairs(byTrait) do
                    if HOST[arm.key]==host and game.HeroHasTrait(id) then before=id end
                end
                local holdsAnother=game.CurrentRun.Hero.Weapons[host] and not game.HeroHasTrait(before)
                if byTrait[before] and not holdsAnother then saved[host]=before end
            end,plugin)
        end
    end
end

function M.register(arms,common,mod,boonsPath)
    plugin=mod
    omega.prepare(arms)
    local order=game.ScreenData.WeaponUpgradeScreen.DisplayOrder
    for _,arm in ipairs(arms) do
        local id,host="Zagreus"..arm.key.."Aspect",HOST[arm.key]
        assert(not game.TraitData[id],"Duplicate aspect "..id)
        for _,name in ipairs(arm.extra) do
            local weapon=game.DeepCopyTable(game.WeaponData[host])
            weapon.Name=name
            weapon.SwapAnimations=nil
            for _,field in ipairs(HOST_LOGIC) do weapon[field]=nil end
            if FIRED[name] then weapon.OnFiredFunctionNames={FIRED[name]} end
            game.WeaponData[name]=weapon
            add(game.WeaponSets.LinkedWeaponUpgrades[host],name)
            add(game.WeaponSets.HeroPrimarySecondaryWeapons,name)
        end
        for _,s in ipairs(arm.slots) do
            -- Attack speed must shorten our locks as it does the vanilla ones.
            local speed=game.WeaponData[s.slot].SpeedPropertyChanges
            for _,name in ipairs(speed and s.on or {}) do speed[#speed+1]={EffectName=name,EffectProperty="Duration"} end
        end
        local trait={Name=id,InheritFrom={"WeaponEnchantmentTrait"},RequiredWeapon=host,Icon="ZA_Icon_"..arm.key,
            WeaponKitGrannyModel="ZA_Weapon"..(arm.key=="Fist" and "FistR" or arm.key).."_Mesh",
            PreEquipWeapons=arm.extra[1] and arm.extra or nil,
            FlavorText=id.."_FlavorText",StatLines={"NonExDamageStatDisplay1"},
            RarityLevels={Common={Multiplier=1},Rare={Multiplier=2},Epic={Multiplier=3},
                Heroic={Multiplier=4},Legendary={Multiplier=5},Perfect={Multiplier=6}},
            AddOutgoingDamageModifiers={ValidWeapons=game.WeaponSets.HeroPrimarySecondaryWeapons,
                ValidWeaponMultiplier={BaseValue=1.05,SourceIsMultiplier=true},
                ReportValues={ReportedDamageBonus="ValidWeaponMultiplier"}},
            ExtractValues={{Key="ReportedDamageBonus",ExtractAs="DamageBonus",Format="PercentDelta"}},
            WeaponDataOverride=override(arm),PropertyChanges=changes(arm)}
        game.TraitData[id]=trait
        if game.TraitSetData and game.TraitSetData.Aspects then game.TraitSetData.Aspects[id]=trait end
        add(order[host],id)
        shop(id,host)
        byTrait[id]=arm
        if arm.spin then spearEvents(arm) end
        if arm.reload then gunEvents(arm.reload) end
        if arm.key=="Shield" then shieldEvents(arm) end
    end
    if game.TraitData.ChronosAspect then add(order.WeaponAxe,"ChronosAspect") end
    if game.TraitData.NemesisAspect then add(order.WeaponStaffSwing,"NemesisAspect") end
    hammers.register(arms,mod)
    omega.register(arms,mod)
    if boonsPath then boons.register(arms,boons.load(boonsPath),mod) end
    game.SetupRunData()

    local wrap=modutil.mod.Path.Wrap
    -- Overrides merge into the host's data, so its own logic is dropped here and ours put back whole.
    wrap("MergeWeaponDataOverride",function(base,unit,trait)
        base(unit,trait)
        for _,s in ipairs(byTrait[trait.Name] and byTrait[trait.Name].slots or {}) do
            local weapon,native=unit.WeaponDataOverride[s.slot],game.WeaponData[s.slot]
            local ours=trait.WeaponDataOverride[s.slot]
            for _,field in ipairs(HOST_LOGIC) do
                if ours[field]~=nil then weapon[field]=game.DeepCopyTable(ours[field])
                elseif native[field]~=nil then weapon[field]=nil end
            end
        end
    end,mod)
    -- Movement the arm has no motion for is the vanilla one without a weapon in hand.
    wrap("HandleWeaponAnimSwaps",function(base,...)
        base(...)
        for id,arm in pairs(byTrait) do
            if game.HeroHasTrait(id) then
                for from in pairs(game.WeaponData[HOST[arm.key]].SwapAnimations) do
                    if not arm.swap[from] then game.SwapAnimation({Name=from,Reverse=true}) end
                end
            end
        end
    end,mod)
    -- The loader finds a package of a mod only by one full path at a time.
    local function load()
        for id,arm in pairs(byTrait) do
            if game.HeroHasTrait(id) then
                game.LoadPackages({Name=common})
                if arm.package then game.LoadPackages({Name=arm.package}) end
                for _,pkg in ipairs(arm.packages or {}) do
                    game.LoadPackages({Name=pkg})
                end
            end
        end
    end
    wrap("ApplyTraitUpgrade",function(base,...)
        load()
        return base(...)
    end,mod)
    wrap("EquipWeaponUpgrade",function(base,...)
        base(...)
        load()
        -- The vanilla rounds still loaded are fewer than the gun holds.
        for id,arm in pairs(byTrait) do
            local reload=arm.reload
            if reload and game.HeroHasTrait(id) and game.CurrentRun.Hero.Weapons[reload.slot] then
                game.UpdateWeaponAmmo(reload.slot,
                    game.GetMaxAmmo(reload.slot)-game.GetCurrentAmmo(reload.slot))
            end
        end
        if game.MapState.WeaponKits then game.HandleWeaponAnimSwaps() end
    end,mod)
    for _,name in ipairs({"AssignWeaponKits","OpenWeaponShopScreen"}) do
        wrap(name,function(base,...)
            game.LoadPackages({Name=common})
            return base(...)
        end,mod)
    end
    local SCREEN_ANIM={Spear="ZA_SpearUpgradeScreen",Bow="ZA_BowUpgradeScreen",
        Fist="ZA_FistUpgradeScreen",Gun="ZA_GunUpgradeScreen"}
    -- CopyFromPrev carries scale and offsets over, so our pose is set without it, and the
    -- game's own animation is set back the same way once another aspect is chosen.
    local function applyUpgradeAnim(screen)
        local image=screen and screen.Components and screen.Components.WeaponImage
        if not image then return end
        for id,arm in pairs(byTrait) do
            local anim=SCREEN_ANIM[arm.key]
            if anim and game.HeroHasTrait(id) then
                local model=game.TraitData[id].WeaponKitGrannyModel
                game.SetAnimation({Name=anim,GrannyModel=model,DestinationId=image.Id})
                screen.ZA_Posed=true
                return
            end
        end
        if screen.ZA_Posed then
            screen.ZA_Posed=nil
            local weapon=game.GetEquippedWeapon()
            local trait=game.TraitData[game.GameState.LastWeaponUpgradeName[weapon]]
            game.SetAnimation({Name=game.WeaponData[weapon].UpgradeScreenKitAnimation,
                GrannyModel=trait.WeaponKitGrannyModel,DestinationId=image.Id})
        end
    end
    wrap("UpdateWeaponUpgradeButtons",function(base,screen,...)
        base(screen,...)
        applyUpgradeAnim(screen)
    end,mod)
    wrap("HandleWeaponUpgradeSelection",function(base,screen,button,...)
        base(screen,button,...)
        applyUpgradeAnim(screen)
    end,mod)
end
return M