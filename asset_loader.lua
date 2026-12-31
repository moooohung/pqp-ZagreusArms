local M = {}
local function path(...) return rom.path.combine(...) end
local function read(root, rel)
    local file=path(root,rel)
    assert(rom.path.exists(file),"Missing local reference: "..rel)
    local data,_,err=sjson.decode_file(file)
    assert(data and not err,"Invalid SJSON: "..rel.." "..tostring(err))
    return data
end
local function index(rows)
    local out={}
    for _,e in ipairs(rows or {}) do if type(e)=="table" and type(e.Name)=="string" then out[e.Name]=e end end
    return out
end
-- Upper bound for serialized patch size, including quotes, separators and indentation.
local function size(v, depth)
    depth=depth or 0
    if depth>80 then error("SJSON nesting too deep") end
    if type(v)=="string" then return #v*2+8 end
    if type(v)~="table" then return 32 end
    local n=8
    for k,x in pairs(v) do n=n+size(k,depth+1)+size(x,depth+1)+64+depth*4 end
    return n
end
local function fileSize(file)
    local f=assert(io.open(file,"rb")); local n=f:seek("end"); f:close(); return n
end
local function patch(rel, field, entries, limit)
    local full=path(rom.paths.Content(),rel)
    assert(rom.path.exists(full),"Missing patch target: "..rel)
    assert(size(entries)<fileSize(full)*limit,"Patch exceeds safe budget: "..rel)
    sjson.hook(full,function(data)
        local list=assert(data[field],"Missing "..field)
        local present={}
        for _,e in ipairs(list) do if type(e)=="table" and e.Name then present[e.Name]=true end end
        for _,e in ipairs(entries) do
            if not present[e.Name] then list[#list+1]=e; present[e.Name]=true end
        end
        return data
    end)
end
local animationRefKeys={ChainTo=true,MoveAnimation=true,StopAnimation=true,StartAnimation=true,
    EndAnimation=true,CancelAnimation=true,NextAnimation=true,OnFinishedAnimation=true}
local function closure(idx, roots)
    M.follow={}; M.duration={}; M.loop={}; M.cues={}
    local seen, out={},{}
    local function visit(name)
        if type(name)~="string" or not name:match("^ZC_") or seen[name] or not idx[name] then return end
        seen[name]=true
        local e=idx[name]
        if name:match("^ZC_Zagreus") then
            local nextName=e.ChainTo
            if type(nextName)=="string" and nextName~=name and idx[nextName] then
                M.follow[name]=nextName
                visit(nextName)
            end
            local frames=0
            for _,slide in ipairs(e.Slides or {}) do frames=frames+(tonumber(slide.DurationFrames) or 0) end
            if frames==0 then frames=tonumber(e.NumFrames) or 60 end
            local timeline={}
            local elapsed=0
            local rate=tonumber(e.PlaySpeed) or 60
            if rate<=0 then rate=60 end
            for _,slide in ipairs(e.Slides or {}) do
                if type(slide.Sound)=="string" and slide.Sound:match("^/SFX/") then
                    timeline[#timeline+1]={at=elapsed/rate,sound=slide.Sound}
                end
                elapsed=elapsed+(tonumber(slide.DurationFrames) or 0)
            end
            M.cues[name]=timeline
            M.duration[name]=frames/rate
            M.loop[name]=e.Loop==true or (type(nextName)=="string" and nextName==name) or false
        end
        if type(e.InheritFrom)=="string" then visit(e.InheritFrom) end
        local copy={}
        for k,v in pairs(e) do copy[k]=v end
        -- The original unit's locomotion graph includes self-referencing Book
        -- animations. The puppet is driven explicitly; do not instantiate that
        -- graph as children on a different object type.
        if M.fxGraph[name] then
            copy.ChildAnimation=nil;copy.CreateAnimation=nil;copy.CreateAnimations=nil
            copy.ChildAnimations=nil;copy.StartAnimation=nil;copy.EndAnimation=nil
            copy.ChainTo=nil;copy.Random=nil
            copy.UseAttachedMarkerLocation=nil
            -- These are applied once at emission, not again by the animation.
            copy.Angle=nil;copy.AngleFromOwner=nil
            copy.OffsetX=nil;copy.OffsetY=nil;copy.OffsetZ=nil
            if type(copy.Type)=="string" and copy.Type:lower()=="book" then
                local first=tonumber(copy.StartFrame) or 1
                local last=tonumber(copy.EndFrame) or (first+(tonumber(copy.NumFrames) or 1)-1)
                assert(last>=first and last-first<2048,"Invalid effect frame range: "..name)
                local slides={}
                for frame=first,last do slides[#slides+1]={Frame=frame,DurationFrames=1} end
                copy.Type="Slide";copy.Slides=slides;copy.NumFrames=#slides
                copy.PlaySpeed=copy.PlaySpeed or 60
            elseif type(copy.Slides)=="table" then
                local slides={}
                for i,slide in ipairs(copy.Slides) do slides[i]={Frame=slide.Frame or i,DurationFrames=slide.DurationFrames or 0} end
                copy.Slides=slides
            end
        end
        if name:match("^ZC_Zagreus") then
            copy.MoveAnimation=nil
            copy.StopAnimation=nil
            copy.ChainTo=nil
            copy.StartAnimation=nil
            copy.EndAnimation=nil
            copy.NextAnimation=nil
            copy.OnFinishedAnimation=nil
            copy.CancelOnOwnerMove=false
            copy.CancelOnOwnerDeath=false
            copy.CreateAnimations=nil
            copy.CreateAnimation=nil
            copy.VisualFx=nil
            -- BookAnimation's child initialization is unsafe for these imported
            -- character books on obstacle owners. Rebuild the same frame
            -- sequence as a Slide animation, retaining frame-specific effects.
            if type(copy.Type)=="string" and copy.Type:lower()=="book" then
                local first=tonumber(copy.StartFrame) or 1
                local last=tonumber(copy.EndFrame) or tonumber(copy.NumFrames) or first
                assert(last>=first and last-first<2048,"Invalid frame range: "..name)
                local slides={}
                for frame=first,last do
                    local slide={}
                    -- No nested child animations on the character obstacle.
                    slide.Frame=frame
                    slide.DurationFrames=1
                    slides[#slides+1]=slide
                end
                copy.Type="Slide"
                copy.Slides=slides
                copy.NumFrames=last-first+1
            elseif type(copy.Slides)=="table" then
                local clean={}
                for i,slide in ipairs(copy.Slides) do
                    clean[i]={Frame=slide.Frame or i,DurationFrames=slide.DurationFrames or 0}
                end
                copy.Slides=clean
            end
        end
        out[#out+1]=copy
        for k,v in pairs(copy) do if animationRefKeys[k] then visit(v) end end
    end
    for _,name in ipairs(roots) do visit(name) end
    return out,seen
end
-- Retail Hades II audio events used when the source clip has no cue.
local soundByArm={
 Sword={"ZagreusSwordSwipe","ZagreusSwordParry"},
 Spear={"ZagreusSpearSwipe","ZagreusSpearSwipe"},
 Shield={"ZagreusShieldRush","ZagreusShieldRush"},
 Bow={"ZagreusBowFire","ZagreusBowRapidFire"},
 Fist={"ZagreusFistWhoosh","ZagreusFistBigWhoosh"},
 Gun={"ZagreusGunFire","ZagreusGunGrenadeLaunchFire"},
}

-- Native effects referenced by the source graph and present in Hades II.
local nativeFx={DoorCloseDust=true,GrenadeBounceSpark=true,GrenadierShadow=true,
  GunAmmoShell=true,GunGrenade=true,GunGrenadeWarningDecal=true,GunProjectileLight=true,
  GunWeaponImpact=true,GunWeaponProjectile=true,QuickFlashRed=true,QuickFlashYellow=true,
  RadialNovaSwordParry=true,ShieldCharge=true,SpearDashSwipe=true,SpearThrustProjectile=true,
  ZagGrenadeExplosionBase=true}
function M.isNativeFx(name) return nativeFx[name]==true end

-- Preserve active source hit effects without importing inactive effect catalogs.
-- The singular Effect is also used by some source projectiles.
function M.projectileEffects(source,fx)
    local allowed={Name=true,IgnoreName=true,Duration=true,DisableMove=true,DisableRotate=true,
      DisableAttack=true,Active=true,CanAffectInvulnerable=true,Type=true,Modifier=true,
      Amount=true,Stacks=true,MaxStacks=true,ExtendDurationOnReapply=true,
      TimeModifierFraction=true,FrontFx=true,BackFx=true,StartFx=true}
    local function copy(e)
        local out={}
        for k,v in pairs(e) do
            if allowed[k] and (type(v)=="number" or type(v)=="boolean" or type(v)=="string") then
                if (k=="FrontFx" or k=="BackFx" or k=="StartFx") and type(v)=="string"
                  and v:match("^ZC_") and not (fx and fx[v]) then
                    out[k]="null"
                else out[k]=v end
            end
        end
        return out
    end
    local result={}
    if type(source.Effects)=="table" then
        result.Effects={}
        for _,e in ipairs(source.Effects) do
            if type(e)=="table" and e.Active==true and type(e.Name)=="string" then
                result.Effects[#result.Effects+1]=copy(e)
            end
        end
    end
    if type(source.Effect)=="table" and type(source.Effect.Name)=="string" then
        result.Effect=copy(source.Effect)
    end
    return result
end
function M.install(root, arms, combat, adapter)
    local base=path(root,"build","content","Game")
    local anim={}
    for _,rel in ipairs({"Animations/ZagCoop_Zagreus.sjson","Animations/ZagCoop_Fx.sjson"}) do
        for k,v in pairs(index(read(base,rel).Animations)) do if not anim[k] then anim[k]=v end end
    end
    M.nativeWeapons=index(read(rom.paths.Content(),"Game/Weapons/PlayerWeapons.sjson").Weapons)
    M.weapons=index(read(base,"Weapons/ZagCoop_Weapons.sjson").Weapons)
    M.projectiles=index(read(base,"Projectiles/ZagCoop_Projectiles.sjson").Projectiles)
    local weaponFile=path(rom.paths.Content(),"Game/Weapons/PlayerWeapons.sjson")
    local lockBudget=0
    for _,key in ipairs(arms.ORDER) do
        for _,row in ipairs(arms.ARMS[key].rows) do
            local source=assert(M.weapons[row[2]],row[2])
            lockBudget=lockBudget+size(combat.locks(source,row[1]))
        end
    end
    assert(lockBudget<fileSize(weaponFile)*4,"Weapon lock patch exceeds safe SJSON budget")
    sjson.hook(weaponFile,function(data)
        adapter.injectLocks(data,M.nativeWeapons,arms,M.weapons,combat)
        return data
    end)
    local roots, seen={},{}
    -- Flatten the original effect graph. Child animations are spawned separately
    -- so their initialization never runs recursively on the puppet.
    M.fxGraph={}
    local function addFx(n)
        if type(n)~="string" or M.fxGraph[n] then return end
        if M.isNativeFx(n) then
            -- Native effects already have their own animation definitions.
            M.fxGraph[n]={native=true,children={}}
            return
        end
        if not n:match("^ZC_") or n:match("^ZC_Zagreus") or not anim[n] then return end
        local e=anim[n]
        local node={children={},random=e.Type=="Random",angle=tonumber(e.Angle) or 0,
          ownerAngle=e.AngleFromOwner,marker=e.UseAttachedMarkerLocation,
          offsetX=tonumber(e.OffsetX) or 0,offsetY=tonumber(e.OffsetY) or 0,offsetZ=tonumber(e.OffsetZ) or 0}
        M.fxGraph[n]=node
        local function child(v)
            local name=type(v)=="table" and v.Name or v
            if type(name)=="string" and (M.isNativeFx(name) or (name:match("^ZC_") and anim[name])) then
                node.children[#node.children+1]=name
                addFx(name)
            end
        end
        if node.random then
            for _,v in ipairs(e.Random or {}) do child(v) end
        else
            roots[#roots+1]=n
            child(e.ChildAnimation);child(e.CreateAnimation)
            for _,v in ipairs(e.CreateAnimations or {}) do child(v) end
        end
    end
    local function rootAnim(n)
        if type(n)=="string" and n:match("^ZC_Zagreus") and anim[n] and not seen[n] then seen[n]=true; roots[#roots+1]=n end
    end
    for _,key in ipairs({"ZC_ZagreusIdle","ZC_ZagreusStart","ZC_ZagreusRun","ZC_ZagreusStop","ZC_ZagreusDash","ZC_ZagreusOnHit","ZC_ZagreusInteractEquip","ZC_ZagreusRangedWeapon_Charge","ZC_ZagreusRangedWeapon_Fire"}) do rootAnim(key) end
    for _,name in ipairs({"ZC_ZagreusSwordRun","ZC_ZagreusSwordRunStop","ZC_ZagreusSpearRun",
        "ZC_ZagreusShieldRun","ZC_ZagreusShieldIdle","ZC_ZagreusBowRun",
        "ZC_ZagreusFistRun","ZC_ZagreusFistIdle","ZC_ZagreusGunRun","ZC_ZagreusGunIdle"}) do rootAnim(name) end
    for _,key in ipairs(arms.ORDER) do
        for _,row in ipairs(arms.ARMS[key].rows) do
            local w=assert(M.weapons[row[2]],"Missing source weapon "..row[2])
            rootAnim(w.ChargeStartAnimation);rootAnim(w.FireGraphic);rootAnim(w.ChargeCancelGraphic)
            addFx(w.FireFx);addFx(w.FireFx2);addFx(w.ChargeFx)
            addFx(w.ChargeStartFx);addFx(w.MinChargeStartFx);addFx(w.ChargeFinishFx)
            rootAnim(w.FireFx);rootAnim(w.FireFx2)
            local pr=M.projectiles[w.Projectile]
            if pr then
                for _,k in ipairs({"Graphic","StartFx","StartFx2","DetonateFx","EndFx","ImpactFx"}) do
                    addFx(pr[k]);rootAnim(pr[k])
                end
                addFx(pr.StartFx2)
                if type(pr.Thing)=="table" then
                    addFx(pr.Thing.Graphic);addFx(pr.Thing.AttachedAnim)
                end
                for _,k in ipairs({"DissipateFx","ReflectFx","ReticleGraphic"}) do addFx(pr[k]) end
                local function effectFx(e)
                    if type(e)=="table" then
                        for _,k in ipairs({"FrontFx","BackFx","StartFx"}) do addFx(e[k]) end
                    end
                end
                effectFx(pr.Effect)
                for _,e in ipairs(pr.Effects or {}) do if e.Active==true then effectFx(e) end end
            end
        end
    end
    addFx("ZC_SpearThrowProjectile")
    local spearReturn=M.weapons.ZC_SpearWeaponThrowReturn
    if spearReturn then rootAnim(spearReturn.FireGraphic) end
    -- The source fist has five punches although the native suit exposes
    -- fewer slots. Load the entire source chain, including its final hits.
    for _,name in ipairs({"ZC_FistWeapon4","ZC_FistWeapon5"}) do
        local w=assert(M.weapons[name],"Missing source weapon "..name)
        rootAnim(w.FireGraphic)
        addFx(w.FireFx);addFx(w.FireFx2)
    end
    -- RadialNovaSwordParry is a vanilla animation; do not register the source stub.
    local entries=closure(anim,roots)
    -- Use multiple existing vanilla files, leaving headroom for other mods.
    local targets={"Game/Animations/Melinoe_1Base_VFX.sjson","Game/Animations/Melinoe_Dagger_VFX.sjson",
      "Game/Animations/Melinoe_Staff_VFX.sjson","Game/Animations/Melinoe_Axe_VFX.sjson",
      "Game/Animations/Melinoe_Torch_VFX.sjson","Game/Animations/Melinoe_Suit_VFX.sjson",
      "Game/Animations/Melinoe_Lob_VFX.sjson","Game/Animations/Obstacle_1Base_VFX.sjson"}
    local batches, budgets={},{}
    for i,rel in ipairs(targets) do
        local full=path(rom.paths.Content(),rel)
        batches[i]={}; budgets[i]=rom.path.exists(full) and fileSize(full)*4 or 0
    end
    for _,e in ipairs(entries) do
        local cost=size(e)+128
        local chosen=nil
        for i=1,#targets do if budgets[i]>=cost and (not chosen or budgets[i]>budgets[chosen]) then chosen=i end end
        assert(chosen,"Animation exceeds available safe SJSON budgets: "..e.Name)
        batches[chosen][#batches[chosen]+1]=e;budgets[chosen]=budgets[chosen]-cost
    end
    M.animNames={}
    for i,batch in ipairs(batches) do
        if #batch>0 then
            patch(targets[i],"Animations",batch,6)
            for _,e in ipairs(batch) do M.animNames[e.Name]=true end
        end
    end
    local icons={}
    for _,key in ipairs(arms.ORDER) do
        local id=arms.id(key).."Icon"
        local stem=key:lower().."_base_icon"
        local slash=string.char(92)
        icons[#icons+1]={Name=id,InheritFrom="BoonIcon",
            FilePath=table.concat({"ZC","GUI","Screens","WeaponEnchantmentIcons",stem},slash)}
    end
    patch("Game/Animations/GUI_Boons_VFX.sjson","Animations",icons,4)
    -- A separate 2D obstacle has no GrannyModel and no collision. The hero remains the real unit.
    patch("Game/Obstacles/Gameplay.sjson","Obstacles",{
      {Name="ZCA_VisiblePuppet",InheritFrom="1_BaseGameplayDecal",DisplayInEditor=false,
       Thing={Graphic="ZC_ZagreusIdle",Invisible=false,StopsUnits=false,StopsProjectiles=false,Material="Unlit",Scale=0.7}},
      {Name="ZCA_SpearMarker",InheritFrom="1_BaseGameplayDecal",DisplayInEditor=false,
       Thing={Graphic="ZC_SpearThrowProjectile",Invisible=false,StopsUnits=false,StopsProjectiles=false}},

    },4)
    -- Compile source projectile definitions as separate engine projectiles.
    -- The native weapon is retained for Hades II boon routing, but its
    -- collision polygon, timing and projectile type must not be the carrier's.
    M.weaponSounds={}
    for _,key in ipairs(arms.ORDER) do
        for _,r in ipairs(arms.ARMS[key].rows) do
            local special=r[1]:match("Throw$") or r[1]:match("Ball$") or r[1]:match("Spin$") or
              r[1]:match("Special") or r[1]:match("Ranged$") or r[1]:match("Charged$")
            M.weaponSounds[r[2]]="/SFX/Player Sounds/"..soundByArm[key][special and 2 or 1]
        end
    end
    M.carriers={}
    local projectileEntries,seenProjectiles={},{}
    local fields={"Type","ArcStart","ArcEnd","Speed","Range","MinRange","Fuse","TotalFuse",
      "StartDelay","AttachToOwner","AttachToMarker","UseRadialImpact","DamageRadius",
      "DamageRadiusScaleX","DamageRadiusScaleY","BlastDuration","BlastSpeed","Damage",
      "CheckUnitImpact","CheckObstacleImpact","UnlimitedUnitPenetration","UnlimitedObstaclePenetration",
      "NumPenetrations","ImpactVelocity","ImpactVelocityFalloff","InvulnerableImpactOwnerVelocity",
      "ImpactLineOfSightFromOwner","DetonateLineOfSightFromOwner","DetonateLineOfSight",
      "ProjectileDefenseRadius","ProjectileDefenseAngle","DeflectProjectiles","UseArmor",
      "UseVulnerability","IgnoreDodge","IgnoreCoverageAngles","AutoAdjustForTarget",
      "MaxAdjustRate","AdjustRateAcceleration","HomingAllegiance","Acceleration",
      "SpawnRadius","SpawnCount","SpawnAtVictimLocation","DetonateAtVictimLocation",
      "MinRange","Gravity","SpinRate","NumJumps","JumpSpeedMultiplier","FinalJumpToOwner",
      "ReturnToOwnerAfterInactiveSeconds","CanBeReflected","CanBeProjectileDefenseDestroyed",
      "RequireHitCenter","ObstacleCollisionCheck","ManuallySetTarget","MaxVictimZ",
      "UseStartLocation","UnpauseResetLocation","MultiDetonate","SilentImpactOnInvulnerable",
      "AffectsEnemies","AffectsFriends","AffectsSelf","SelfImpactVelocityMultiplier",
      "SetAnimRadialOffset","StartAtMarker","ClearOnAttackEffects"}
    local function projectileId(name)
        return "ZCA_Projectile_"..name:gsub("^ZC_","")
    end
    local function addProjectile(name)
        if type(name)~="string" or not M.projectiles[name] then return nil end
        local id=projectileId(name)
        if seenProjectiles[name] then return id end
        seenProjectiles[name]=true
        local source=M.projectiles[name]
        local entry={Name=id,InheritFrom="1_BaseDamagingProjectile",Type="STRAIGHT",
          StartFx="null",DetonateFx="null",EndFx="null",ImpactFx="null",
          DamagedFxStyle="Default",AffectsEnemies=true,
          AffectsFriends=false,AffectsSelf=false}
        for k,v in pairs(M.projectileEffects(source,M.fxGraph)) do entry[k]=v end
        for _,k in ipairs(fields) do
            local v=source[k]
            if type(v)=="number" or type(v)=="boolean" or
              (type(v)=="string" and (k=="Type" or k=="AttachToMarker" or k=="ObstacleCollisionCheck" or k=="HomingAllegiance")) then
                entry[k]=v
            end
        end
        if type(source.Thing)=="table" then
            local thing={Graphic="null"}
            for _,k in ipairs({"OffsetZ","Grip","RotateGeometry","SortBoundsScale",
              "UseBoundsForSortDrawArea","Tallness","GeometryScaleY","ExtentScale","Scale"}) do
                local v=source.Thing[k]
                if type(v)=="number" or type(v)=="boolean" then thing[k]=v end
            end
            local graphic=source.Thing.Graphic
            if type(graphic)=="string" and (not graphic:match("^ZC_") or M.fxGraph[graphic]) then
                thing.Graphic=graphic
            end
            local attached=source.Thing.AttachedAnim
            if type(attached)=="string" and (not attached:match("^ZC_") or M.fxGraph[attached]) then
                thing.AttachedAnim=attached
            end
            if type(source.Thing.Points)=="table" then
                thing.Points={}
                for _,point in ipairs(source.Thing.Points) do
                    if type(point.X)=="number" and type(point.Y)=="number" then
                        thing.Points[#thing.Points+1]={X=point.X,Y=point.Y}
                    end
                end
            end
            entry.Thing=thing
        end
        for _,k in ipairs({"StartFx","DetonateFx","EndFx","ImpactFx","DissipateFx","ReflectFx","ReticleGraphic"}) do
            local v=source[k]
            if type(v)=="string" and v~="null" and (not v:match("^ZC_") or M.fxGraph[v]) then entry[k]=v end
        end
        if type(source.DetonateSound)=="string" and source.DetonateSound~="/SFX/Player Sounds/ZagreusSpearThrow" then
            entry.DetonateSound=source.DetonateSound
        end
        -- Only projectile-to-projectile spawns are portable. Obstacle spawns
        -- and weapon control callbacks require separate lifetime management.
        if source.SpawnType=="PROJECTILE" then
            for _,k in ipairs({"SpawnOnDeath","SpawnOnDetonate"}) do
                local child=addProjectile(source[k])
                if child then entry[k]=child;entry.SpawnType="PROJECTILE" end
            end
        end
        projectileEntries[#projectileEntries+1]=entry
        return id
    end
    for _,key in ipairs(arms.ORDER) do
        for _,row in ipairs(arms.ARMS[key].rows) do
            local weapon=M.weapons[row[2]]
            if weapon then M.carriers[row[2]]=addProjectile(weapon.Projectile) end
        end
    end
    M.carriers.ZC_SpearWeaponThrowReturn=addProjectile("ZC_SpearWeaponThrowReturn")
    projectileEntries[#projectileEntries+1]={Name="ZCA_SpearRecallTrigger",InheritFrom="1_BaseDamagingProjectile",
      Type="INSTANT",Damage=0,AffectsEnemies=false,AffectsFriends=false,AffectsSelf=false,
      CheckUnitImpact=false,CheckObstacleImpact=false,StartFx="null",DetonateFx="null",EndFx="null",ImpactFx="null"}
    if #projectileEntries>0 then
        patch("Game/Projectiles/PlayerProjectiles.sjson","Projectiles",projectileEntries,4)
    end
    M.ready=true
end
function M.hasAnim(n) return M.animNames and M.animNames[n] == true end
return M