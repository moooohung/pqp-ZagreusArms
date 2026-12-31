local M={}
local function append(t,v)
    if type(t)~="table" then return end
    for _,x in ipairs(t) do if x==v then return end end
    t[#t+1]=v
end
local geometry={ArcStart=true,ArcEnd=true,Speed=true,Range=true,Fuse=true,CheckUnitImpact=true,
    UseRadialImpact=true,StartDelay=true,AttachToOwner=true,DamageRadius=true,BlastDuration=true,BlastSpeed=true}
local function changes(plan,assets)
    local out={}
    for _,profile in ipairs(plan.slots) do
        local slot,source=profile.slot,profile.sourceName
        local w,pr=profile.source,profile.projectile
        local native=assert(game.WeaponData[slot],"Missing native weapon slot: "..slot)
        if native then
            local custom=assets.carriers and assets.carriers[source]
            local props={}
            for k,v in pairs(profile.properties) do props[k]=v end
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
            -- Disable native lock phases and enable the source's own named
            -- phases. Their counts and durations need not match the native slot.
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
            local function lock(e)
                return type(e)=="table" and e.Active~=false and e.Trigger==nil and type(e.Name)=="string"
                  and (e.DisableAttack==true or e.DisableMove==true or e.RequestTriggerLock==true)
            end
            if custom then
                for _,e in ipairs(nativeEffects(slot,{}) or {}) do
                    if lock(e) then
                        out[#out+1]={WeaponName=slot,ExcludeLinked=true,EffectName=e.Name,
                          EffectProperty="Active",ChangeValue=false,ChangeType="Absolute"}
                    end
                end
                for _,e in ipairs(profile.locks) do
                    out[#out+1]={WeaponName=slot,ExcludeLinked=true,EffectName=e.Name,
                      EffectProperty="Active",ChangeValue=true,ChangeType="Absolute"}
                end
            end
        end
    end
    return out
end
function M.register(arms,assets,plans)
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
          PropertyChanges=changes(plans.byKey[key],assets)}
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