-- Source combat graph: compile once, then share the same profiles between
-- native property registration and presentation. Engine handles actual hits.
local M={}
local fallback={
    WeaponDagger="ProjectileDaggerSliceLeft",WeaponDagger2="ProjectileDaggerSliceRight",
    WeaponDaggerMultiStab="ProjectileDagger",WeaponDaggerDouble="ProjectileDaggerSliceDouble",
    WeaponDaggerDash="ProjectileDaggerDash",WeaponDagger5="ProjectileDaggerBackstab",WeaponDaggerThrow="ZCA_SwordNova",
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
    WeaponLob="ProjectileLob",WeaponLobGun="ProjectileThrowChargedSmall",WeaponLobSpecial="ProjectileThrowBlink"
}
local special={WeaponDaggerThrow=true,WeaponStaffBall=true,WeaponAxeSpecial=true,
    WeaponAxeSpecialSwing=true,WeaponTorchSpecial=true,WeaponSuitRanged=true,WeaponLobSpecial=true}
local punches={WeaponSuit=true,WeaponSuit2=true,WeaponSuit3=true,WeaponSuitDouble=true}
local function copy(t)
    local out={};for k,v in pairs(t) do out[k]=v end;return out
end
local function isLock(e)
    return type(e)=="table" and e.Active~=false and e.Trigger==nil and type(e.Name)=="string"
      and (e.DisableAttack==true or e.DisableMove==true or e.RequestTriggerLock==true)
end
function M.locks(source,slot)
    local locks={}
    for _,e in ipairs(source.Effects or {}) do
        if isLock(e) then
            local def={Name="ZCA_Lock_"..slot.."_"..tostring(#locks+1),Active=false}
            for _,k in ipairs({"Duration","DurationFrames","DisableMove","DisableRotate","DisableAttack",
                "RequestTriggerLock","Cancelable"}) do
                if type(e[k])=="number" or type(e[k])=="boolean" then def[k]=e[k] end
            end
            locks[#locks+1]=def
        end
    end
    return locks
end
function M.isLock(e) return isLock(e) end
function M.compile(arms,assets)
    local result={byKey={}}
    for _,key in ipairs(arms.ORDER) do
        local arm=assert(arms.ARMS[key],"Unknown aspect "..key)
        local plan={key=key,slots={},bySlot={},punches={}}
        for _,row in ipairs(arm.rows) do
            local slot,name,nextSlot=row[1],row[2],row[3]
            assert(not plan.bySlot[slot],"Duplicate slot "..slot)
            local source=assert(assets.weapons[name],"Missing source weapon "..name)
            local projectile=assert(assets.projectiles[source.Projectile],"Missing source projectile "..name)
            local carrier=(assets.carriers and assets.carriers[name]) or fallback[slot]
            assert(type(carrier)=="string" and carrier~="null","Missing carrier "..slot)
            local properties=arms.sourceProperties(source)
            -- Hades I weapons do not spend Hades II mana by default.
            properties.ManaCost=source.ManaCost or 0
            properties.Projectile=carrier
            properties.SwapOnFire=nextSlot or "null"
            properties.AddOnFire="null";properties.FireFx="null";properties.FireGraphic="null"
            properties.ChargeStartAnimation="null";properties.ChargeCancelGraphic="null"
            if slot:match("^WeaponDagger") then properties.TreatProjectilesAsUniqueVolleys=false end
            if key=="Sword" and slot=="WeaponDaggerThrow" then
                properties.FireOnRelease=false;properties.ChargeTime=0.3;properties.Cooldown=0.5
                properties.AutoLock=false;properties.ShowFreeAimLine=false;properties.BarrelLength=80
            end
            local p={slot=slot,sourceName=name,source=source,projectile=projectile,carrier=carrier,
                properties=properties,locks=M.locks(source,slot),row=row,role=special[slot] and "special" or "attack"}
            plan.slots[#plan.slots+1]=p;plan.bySlot[slot]=p
        end
        for _,p in ipairs(plan.slots) do
            local nextSlot=p.properties.SwapOnFire
            assert(nextSlot=="null" or plan.bySlot[nextSlot],"Unknown combo target "..nextSlot)
        end
        if key=="Fist" then
            for i=1,5 do
                local name="ZC_FistWeapon"..(i==1 and "" or tostring(i))
                plan.punches[i]={name=name,source=assert(assets.weapons[name],"Missing "..name)}
            end
        end
        result.byKey[key]=plan
    end
    return result
end
-- Advance presentation only on confirmed engine fire events, not input or
-- charge attempts. A long gap starts the source fist sequence again.
function M.step(plan,state,slot,phase,now)
    if not plan or not state then return nil end
    local p=plan.bySlot[slot]
    if not p then return nil end
    local source,name=p.source,p.sourceName
    if phase=="fire" then
        state.lastPhase="fire";state.lastSlot=slot
        if plan.key=="Fist" and punches[slot] then
            local n=state.punch or 0
            if not state.punchAt or now-state.punchAt>0.8 or now<state.punchAt then n=0 end
            n=n%5+1;state.punch=n;state.punchAt=now
            source,name=plan.punches[n].source,plan.punches[n].name
        end
    elseif phase=="charge" then
        state.lastPhase="charge";state.lastSlot=slot
    end
    return p,source,name
end
function M.cancel(state)
    if state.lastPhase=="charge" then state.lastPhase=nil;state.lastSlot=nil end
end
return M
