local M={}
local function append(t,v)
    if type(t)~="table" then return end
    for _,x in ipairs(t) do if x==v then return end end
    t[#t+1]=v
end
local geometry={ArcStart=true,ArcEnd=true,Speed=true,Range=true,Fuse=true,CheckUnitImpact=true,
    UseRadialImpact=true,StartDelay=true,AttachToOwner=true,DamageRadius=true,BlastDuration=true,BlastSpeed=true}
local function changes(arm,assets,arms)
    local out={}
    for _,r in ipairs(arm.rows) do
        local slot,source,nextSlot=r[1],r[2],r[3]
        local w=assert(assets.weapons[source],source)
        local pr=assert(assets.projectiles[w.Projectile],"Missing projectile for "..source)
        local native=game.WeaponData[slot]
        if native then
            local carriers={
                WeaponDagger="ProjectileDaggerSliceLeft",WeaponDagger2="ProjectileDaggerSliceRight",
                WeaponDaggerMultiStab="ProjectileDagger",WeaponDaggerDouble="ProjectileDaggerSliceDouble",
                WeaponDaggerDash="ProjectileDaggerDash",WeaponDagger5="ProjectileDaggerBackstab",
                WeaponDaggerThrow="ZCA_SwordNova",
                WeaponStaffSwing="ProjectileStaffSwing1",WeaponStaffSwing2="ProjectileStaffSwing2",
                WeaponStaffSwing3="ProjectileStaffSwing3",WeaponStaffSwing5="ProjectileSwing5",
                WeaponStaffDash="ProjectileStaffDash",WeaponStaffBall="ProjectileStaffBall",
                WeaponAxe="ProjectileAxe3",WeaponAxe2="ProjectileAxe2",WeaponAxe3="ProjectileAxeOverhead",
                WeaponAxe4="ProjectileAxeNergalFast",WeaponAxe5="ProjectileAxeNergalFast",
                WeaponAxeDash="ProjectileAxeDash",WeaponAxeSpin="ProjectileAxeSpin",
                WeaponAxeSpecial="ProjectileDaggerThrow",WeaponAxeSpecialSwing="ProjectileDaggerThrow",
                WeaponTorch="ProjectileTorchBall",WeaponTorchSpecial="ProjectileTorchOrbit",
                WeaponSuit="ProjectileSuit",WeaponSuit2="ProjectileSuit2",WeaponSuitDouble="ProjectileSuitDouble",
                WeaponSuit3="ProjectileSuit3",WeaponSuitDash="ProjectileSuitDash",
                WeaponSuitRanged="ProjectileAxeBlock2",WeaponSuitCharged="ProjectileSuitCharged",
                WeaponLob="ProjectileLob",WeaponLobGun="ProjectileThrowChargedSmall",
                WeaponLobSpecial="ProjectileThrowBlink"}
            local custom=assets.carriers and assets.carriers[source]
            local carrier=custom or carriers[slot]
            assert(type(carrier)=="string" and carrier~="null","Invalid projectile for "..slot)
            -- The native weapon runs on the real 3D hero. Never pass a ZC Bink
            -- to its native animation slots: the separate puppet owns those clips.
            local props={Projectile=carrier,NumProjectiles=1,ProjectileAngleOffset=0,
                ProjectileInterval=0,ProjectileIntervalStart=0,AddOnFire="null",FireFx="null",
                FireGraphic="null",ChargeStartAnimation="null",ChargeCancelGraphic="null"}
            if custom then
                for k,v in pairs(arms.sourceProperties(w)) do props[k]=v end
                -- The source weapon's spread and firing cadence matter as
                -- much as its projectile's shape (notably the bow special).
                for _,k in ipairs({"NumProjectiles","ProjectileAngleOffset","ProjectileAngleStartOffset",
                  "ProjectileInterval","ProjectileIntervalStart","ProjectileSpacing","ProjectileAngleStartOffset","FullyAutomatic",
                  "ChargeDamageMultiplier","ChargeRangeMultiplier","ChargeSpeedMultiplier","ChargeVelocityMultiplier",
                  "Cooldown","ForceReleaseOnSwap","CancelChargeOnRelease","LockTriggerForCharge"}) do
                    local v=w[k]
                    if type(v)=="number" or type(v)=="boolean" then props[k]=v end
                end
                -- Native slots have their own charge and recovery values.
                -- A frame-based source charge must also replace ChargeTime.
                if type(w.ChargeTimeFrames)=="number" and w.ChargeTime==nil then
                    props.ChargeTime=w.ChargeTimeFrames/60
                end
                for _,k in ipairs({"AutoLock","AutoLockRange","AutoLockArcDistance","BarrelLength",
                  "SelfVelocity","SelfVelocityCap","RootOwnerWhileFiring","BlockMoveInput",
                  "CancelMovement","ChargeCancelMovement","FireOnRelease","ChargeTime",
                  "ControlWindow","LockTrigger","LockTriggerForCharge","CancelChargeOnRelease",
                  "CancelChargeOnControlRemoved","UseTargetAngle"}) do
                    local v=w[k]
                    if type(v)=="number" or type(v)=="boolean" then props[k]=v end
                end
            end
            if custom and type(w.ProjectileOffsetStart)=="string" then
                props.ProjectileOffsetStart=w.ProjectileOffsetStart
            end
            if nextSlot then props.SwapOnFire=nextSlot end
            if custom and slot:match("^WeaponDagger") then
                -- Dagger's extra hit is injected by AddOnFire, not by the
                -- source sword's three-step SwapOnFire chain.
                props.AddOnFire="null"
                props.TreatProjectilesAsUniqueVolleys=false
                if slot=="WeaponDaggerMultiStab" then props.SwapOnFire="WeaponDagger" end
            end
            if slot=="WeaponDaggerThrow" then
                props.FireOnRelease=false;props.ChargeTime=0.3;props.Cooldown=0.5
                props.AutoLock=false;props.ShowFreeAimLine=false;props.BarrelLength=80
            end
            local p={}
            -- Custom projectiles already contain the source geometry.
            if not custom then
                for k in pairs(geometry) do if pr[k]~=nil then p[k]=pr[k] end end
            end
            if custom then
                -- Do not overwrite the cloned geometry or attach the native
                -- Melinoe slash when the native weapon properties are applied.
            elseif slot~="WeaponDaggerThrow" then
                -- Replace native dagger/torch impact visuals when the source
                -- specifies an imported visual, without replacing hit logic.
                for _,field in ipairs({"StartFx","DetonateFx","EndFx"}) do
                    local fx=pr[field]
                    if type(fx)=="string" and fx:match("^ZC_") and assets.hasAnim(fx) then
                        p[field]=fx
                    elseif slot:match("^WeaponDagger") then
                        -- Do not retain the dagger's native swipe on a sword.
                        p[field]="null"
                    end
                end
            else p={} end
            out[#out+1]={WeaponName=slot,ExcludeLinked=true,WeaponProperties=props,
                ProjectileProperties=p}
            -- Copy the source's active lock phases onto the native slot's
            -- named effects. The engine indexes effects by native weapon name.
            -- Do not copy source effects with Trigger callbacks or inactive
            -- hammer-only variants into the base weapon.
            local function nativeEffects(name,seen)
                if seen[name] then return nil end
                seen[name]=true
                local e=assets.nativeWeapons[name]
                if not e then return nil end
                if type(e.Effects)=="table" then return e.Effects end
                local parent=e.InheritFrom
                if type(parent)=="table" then parent=parent[1] end
                if type(parent)=="string" then return nativeEffects(parent,seen) end
            end
            if custom then
                local srcLocks,dstLocks={},{}
                local function lock(e)
                    return type(e)=="table" and e.Active~=false and e.Trigger==nil
                      and type(e.Name)=="string" and
                      (e.DisableAttack==true or e.DisableMove==true or e.RequestTriggerLock==true)
                end
                for _,e in ipairs(w.Effects or {}) do if lock(e) then srcLocks[#srcLocks+1]=e end end
                for _,e in ipairs(nativeEffects(slot,{}) or {}) do if lock(e) then dstLocks[#dstLocks+1]=e end end
                for i,e in ipairs(dstLocks) do
                    local src=srcLocks[i]
                    local values={Active=src~=nil}
                    if src then
                        values.Duration=src.Duration or (type(src.DurationFrames)=="number" and src.DurationFrames/60 or nil)
                        for _,k in ipairs({"DisableMove","DisableRotate","DisableAttack","RequestTriggerLock","Cancelable"}) do
                            values[k]=src[k]==true
                        end
                    end
                    for property,value in pairs(values) do
                        out[#out+1]={WeaponName=slot,ExcludeLinked=true,EffectName=e.Name,
                            EffectProperty=property,ChangeValue=value,ChangeType="Absolute"}
                    end
                end
            end
        end
    end
    return out
end
function M.register(arms,assets)
    local screen=game.ScreenData
    local order=screen.WeaponUpgradeScreen.DisplayOrder
    local function categoryFor(weapon)
        for _,cat in ipairs(screen.WeaponShop.ItemCategories) do if cat.WeaponName==weapon then return cat end end
        error("Missing weapon shop category: "..weapon)
    end
    for _,key in ipairs(arms.ORDER) do
        local arm=arms.ARMS[key];local id=arms.id(key)
        assert(not game.TraitData[id],"Duplicate aspect "..id)
        local trait={InheritFrom={"WeaponEnchantmentTrait"},Name=id,RequiredWeapon=arm.weapon,
          Icon=id.."Icon",
          WeaponKitGrannyModel=assert(game.WeaponData[arm.weapon].GrannyModel,"Missing native weapon mesh: "..arm.weapon),PackageNames={"ZagCoop_Base",arm.pkg},
          FlavorText=id.."_FlavorText",StatLines={id.."_StatDisplay"},
          RarityLevels={Common={Multiplier=1},Rare={Multiplier=1.05},Epic={Multiplier=1.10},
             Heroic={Multiplier=1.15},Legendary={Multiplier=1.20}},
          AddOutgoingDamageModifiers={ValidWeapons=(game.WeaponSets and game.WeaponSets.HeroPrimarySecondaryWeapons) or {arm.weapon},
            ValidWeaponMultiplier={BaseValue=1,SourceIsMultiplier=true},ReportValues={ReportedDamageBonus="ValidWeaponMultiplier"}},
          ExtractValues={{Key="ReportedDamageBonus",ExtractAs="DamageBonus",Format="PercentDelta"}},
          PropertyChanges=changes(arm,assets,arms)}
        game.TraitData[id]=trait
        if game.TraitSetData and game.TraitSetData.Aspects then game.TraitSetData.Aspects[id]=trait end
        game.WeaponShopItemData[id]={Name=id,WeaponName=arm.weapon,HideAfterPurchased=true,IconScale=0.8,UnlockTextId="WeaponShopAspectUnlock",SkipAutoEquip=true,Cost={OreFSilver=1},
          GameStateRequirements={{PathTrue={"GameState","WorldUpgrades","WorldUpgradeWeaponUpgradeSystem"}}}}
        local cat=categoryFor(arm.weapon)
        append(cat,id);append(order[arm.weapon],id)
        for rank=2,5 do
            local prev=rank==2 and id or id..(rank-1)
            local rid=id..rank
            game.WeaponShopItemData[rid]={Name=rid,WeaponName=arm.weapon,TraitUpgrade=id,
              InheritFrom={"BaseWeaponUpgrade"},IconScale=0.8,HideAfterPurchased=rank<5,
              Cost={WeaponPointsRare=rank==5 and 2 or 1},
              GameStateRequirements={{PathTrue={"GameState","WeaponsUnlocked",prev}}}}
            append(cat,rid)
        end
    end
    if game.TraitData.ChronosAspect then append(order.WeaponAxe,"ChronosAspect") end
    if game.TraitData.NemesisAspect then append(order.WeaponStaffSwing,"NemesisAspect") end
    if game.SetupRunData then game.SetupRunData() end
end
function M.texts(arms)
    for _,lang in ipairs({"en","ko"}) do
        local traits,help={},{}
        for _,key in ipairs(arms.ORDER) do
            local a=arms.ARMS[key];local id=arms.id(key)
            local name=lang=="ko" and a.ko or a.en
            local full=lang=="ko" and a.full or a.english
            local shop=name..", "..full
            local desc=lang=="ko" and ("자그레우스로 변신하여 "..shop.."을 사용합니다.")
              or ("Transform into Zagreus and wield "..shop..".")
            traits[#traits+1]={Id=id,InheritFrom="BaseBoonMultiline",DisplayName=(lang=="ko" and "자그레우스 양상: " or "Aspect of Zagreus: ")..name,Description=desc}
            traits[#traits+1]={Id=id.."_Shop",DisplayName=shop}
            traits[#traits+1]={Id=id.."_Upgrade",DisplayName=name.." {$TooltipData.AspectRarityText}"}
            traits[#traits+1]={Id=id.."_FlavorText",DisplayName=desc}
            traits[#traits+1]={Id=id.."_StatDisplay",DisplayName=lang=="ko" and "공격 / 특수 공격" or "Attack / Special",Description=shop}
            help[#help+1]={Id=id.."_Shop",DisplayName=shop}
        end
        local function hook(rel,rows)
            sjson.hook(rom.path.combine(rom.paths.Content(),"Game/Text/"..lang.."/"..rel.."."..lang..".sjson"),function(data)
                for _,row in ipairs(rows) do data.Texts[#data.Texts+1]=sjson.to_object(row,{"Id","InheritFrom","DisplayName","Description"}) end
                return data
            end)
        end
        hook("TraitText",traits);hook("HelpText",help)
    end
end
return M