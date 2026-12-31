-- Translate a compiled source profile to the native Hades II weapon adapter.
-- Source data remains immutable; native callbacks and unrelated boon fields are
-- retained on the per-hero copy. No rendering or input is performed here.
local M={}
-- Add inactive, uniquely named source locks to native definitions. Only the
-- aspect's property changes activate them, so other aspects retain their locks.
function M.injectLocks(data,native,arms,weapons,combat)
    local entries={}
    for _,w in ipairs(data.Weapons or {}) do if w.Name then entries[w.Name]=w end end
    local function inherited(name,seen)
        if seen[name] then return nil end
        seen[name]=true
        local w=native[name]
        if not w then return nil end
        if type(w.Effects)=="table" then return w.Effects end
        local parent=w.InheritFrom
        if type(parent)=="table" then parent=parent[1] end
        if type(parent)=="string" then return inherited(parent,seen) end
    end
    for _,key in ipairs(arms.ORDER) do
        for _,row in ipairs(arms.ARMS[key].rows) do
            local slot,source=row[1],weapons[row[2]]
            local entry=entries[slot]
            if entry and source then
                local locks=combat.locks(source,slot)
                -- The retail game has three usable fist combo slots. The
                -- fifth source punch has a longer final lock; keep that lock
                -- inactive until the runtime reaches the fifth punch.
                if slot=="WeaponSuit2" then
                    local final=weapons.ZC_FistWeapon5
                    for _,e in ipairs(final and final.Effects or {}) do
                        if e.Name=="FistDisable5" and combat.isLock(e) then
                            local lock={Name="ZCA_FistFinalLock",Active=false}
                            for _,k in ipairs({"Duration","DurationFrames","DisableMove","DisableRotate",
                              "DisableAttack","RequestTriggerLock","Cancelable"}) do
                                if e[k]~=nil then lock[k]=e[k] end
                            end
                            locks[#locks+1]=lock
                        end
                    end
                end
                if #locks>0 then
                    local old=entry.Effects or inherited(slot,{}) or {}
                    local list,seen={},{}
                    for _,e in ipairs(old) do
                        list[#list+1]=e
                        if type(e)=="table" and e.Name then seen[e.Name]=true end
                    end
                    for _,e in ipairs(locks) do
                        if not seen[e.Name] then list[#list+1]=e;seen[e.Name]=true end
                    end
                    entry.Effects=list
                end
            end
        end
    end
end
function M.overlay(previous,native,plan,assets)
    local key=plan.key
    local overrides={}
    for k,v in pairs(previous or {}) do overrides[k]=v end
    -- Keep the native weapon logic and boons; remove Melinoe's voice cues
    -- from the per-hero copies only. Charge stages otherwise reapply her
    -- projectile and FireGraphic over the special after the aspect is equipped.
    local function cleanSounds(v)
        if type(v)~="table" then return v end
        local out={}
        for k,item in pairs(v) do
            if not (type(item)=="table" and type(item.Name)=="string" and
              (item.Name:find("/VO/MelinoeEmotes/",1,true) or item.Name:find("/SFX/Player Sounds/Mel",1,true))) then
                out[k]=cleanSounds(item)
            end
        end
        -- DoWeaponSounds uses pairs, so sparse sound lists are supported.
        return out
    end
    for _,profile in ipairs(plan.slots) do
        local row=profile.row
        local slot=profile.slot
        local base=overrides[slot] or native[slot]
        if base then
            local w={}
            for k,v in pairs(base) do w[k]=v end
            if base.Sounds then w.Sounds=cleanSounds(base.Sounds) end
            local source=profile.source
            if source then
                for k,v in pairs(profile.properties) do w[k]=v end
                -- Do not allow native charge stages to reapply Melinoe's projectile,
                -- graphics or voice. Preserve native control callbacks and boon logic.
                w.ChargeWeaponStages=nil
                w.ChargeCancelGraphic="null"
                w.ChargeStartAnimation="null"
                -- Native charge presentation can show a blue mana indicator
                -- even for a zero-cost weapon. Source weapons do not use it.
                w.ShowManaIndicator=false
                w.SkipManaIndicatorIfZeroManaCost=true
                w.FireGraphic="null"
                w.SwapOnFire=row[3] or "null"
                -- The native dagger adds an extra backstab on every swing;
                -- it is not part of the source sword's three-hit sequence.
                w.AddOnFire="null"
                w.CancelHitSpark=false
                do
                    local sounds={}
                    for k,v in pairs(w.Sounds or {}) do sounds[k]=v end
                    sounds.FireSounds={}
                    sounds.ChargeSounds={}
                    sounds.PreAttackSounds={}
                    local hit=({
                      Sword={body="/SFX/SwordWallHitClank",wall="/SFX/SwordWallHitClankSmall"},
                      Spear={body="/SFX/SwordWallHitClank",wall="/SFX/SwordWallHitClankSmall"},
                      Shield={body="/SFX/MetalOrganicHitSHIELD",wall="/SFX/Player Sounds/ShieldObstacleHit"},
                      Bow={body="/SFX/DaggerImpactOrganic",wall="/SFX/SwordWallHitClankSmall"},
                      Fist={body="/SFX/MetalOrganicHitSHIELD",wall="/SFX/SwordWallHitClankSmall"},
                      Gun={body="/SFX/DaggerImpactOrganic",wall="/SFX/SwordWallHitClankSmall"},
                    })[key]
                    if hit then
                        sounds.ImpactSounds={Organic=hit.body,Bone=hit.body,Robot=hit.wall,
                          Stone=hit.wall,Brick=hit.wall,Metal=hit.wall,Armored=hit.wall,
                          Invulnerable=hit.wall,StoneObstacle=hit.wall,BrickObstacle=hit.wall,
                          MetalObstacle=hit.wall,Default=hit.body}
                    end
                    w.Sounds=sounds
                end
                w.FireFx="null"
                w.FireFx2="null"
                w.FireEndGraphic="null"
                w.FireSounds={}
                w.FireSound=nil
                w.RepeatFireSound=nil
                w.ChargeFx="null";w.ChargeStartFx="null";w.MinChargeStartFx="null";w.ChargeFinishFx="null"
                w.Projectile=profile.carrier
                -- Native charge stages spend mana and change projectiles after
                -- the initial override. Keep only stages actually in the source.
                -- Drop native-only callbacks while retaining callbacks added
                -- by other modifiers to the per-hero override.
                local nativeBase=native[slot] or {}
                local function withoutNative(values,original,keep)
                    if type(values)~="table" or type(original)~="table" then return values end
                    local excluded={}
                    for _,v in ipairs(original) do if v~=keep then excluded[v]=true end end
                    local out={}
                    for _,v in ipairs(values) do if not excluded[v] then out[#out+1]=v end end
                    return #out>0 and out or nil
                end
                w.OnChargeFunctionNames=withoutNative(w.OnChargeFunctionNames,nativeBase.OnChargeFunctionNames,"DoWeaponCharge")
                w.OnFiredFunctionNames=withoutNative(w.OnFiredFunctionNames,nativeBase.OnFiredFunctionNames)
                if w.OnWeaponTriggerReleaseFunctionName==nativeBase.OnWeaponTriggerReleaseFunctionName then
                    w.OnWeaponTriggerReleaseFunctionName=nil
                end
                w.ChargeWeaponData=nil
                local stagesSource=source.ChargeWeaponStages
                if type(stagesSource)=="table" then
                    local visual={FireGraphic=true,FireEndGraphic=true,ChargeStartAnimation=true,
                      ChargeCancelGraphic=true,ExChargeAnimation=true,AnimOnComplete=true,
                      FireFx=true,FireFx2=true,ChargeFx=true,ChargeStartFx=true,
                      FireSound=true,RepeatFireSound=true}
                    local function cleanStage(v)
                        if type(v)~="table" then return v end
                        local out={}
                        for k,x in pairs(v) do
                            if visual[k] then out[k]="null"
                            elseif k=="FireSounds" or k=="Sounds" then out[k]={}
                            elseif k=="Projectile" and type(x)=="string" then out[k]=w.Projectile
                            else out[k]=cleanStage(x) end
                        end
                        return out
                    end
                    w.ChargeWeaponStages=cleanStage(stagesSource)
                    w.ChargeWeaponData=source.ChargeWeaponData
                end
            end
            if key=="Sword" and slot=="WeaponDaggerThrow" then
                w.ManaCost=0;w.FireGraphic="null";w.ChargeStartAnimation="null"
                w.FireOnRelease=false;w.AutoLock=false;w.ChargeTime=0.3
                w.ChargeWeaponStages={{Wait=0.3,ForceRelease=true,HideStageReachedFx=true,
                    WeaponProperties={Projectile=assert(assets.carriers["ZC_SwordParry"],"Missing sword parry geometry"),FireGraphic="null",NumProjectiles=1,
                      AdditionalProjectileWaveChance=0,ProjectileInterval=0,ProjectileAngleOffset=0}}}
                w.ChargeWeaponData={OnStageReachedFunctionName="DaggerChargeStage",
                    EmptyChargeFunctionName="EmptyDaggerCharge"}
                w.OnChargeFunctionNames={"DoWeaponCharge"}
                w.CustomChannelSlowEvent=nil
            end
            overrides[slot]=w
        end
    end
    return overrides
end
return M
