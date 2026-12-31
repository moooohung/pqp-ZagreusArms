local M={}
local s={id=nil,hero=nil,heroId=nil,arm=nil,slot=nil,anim=nil,untilTime=0,phase=nil,angle=nil,x=nil,y=nil}
local data,assets,voice
local internalAlpha=false
local pending=nil
local fistStep,fistTime=0,0
local spearState=nil
local fxQueue={}
local activeFx={}
local loaded={}
local function h() return game.CurrentRun and game.CurrentRun.Hero end
local function time() return game.GetTime and game.GetTime({}) or os.clock() end
local function call(f,...)
    if type(f)~="function" then return false,nil end
    return pcall(f,...)
end
local function current()
    local hero=h()
    if not hero or not hero.ObjectId or hero.PolymorphType or not hero.TraitDictionary then return nil end
    local hub=game.CurrentHubRoom
    if hero.IsDead and not (hub and hub.Name=="Hub_PreRun") then return nil end
    local ms=game.MapState
    if ms and (ms.HostilePolymorph or ms.TransformArgs) then return nil end
    if game.HeroHasTrait("ChronosAspect") or game.HeroHasTrait("NemesisAspect") then return nil end
    for _,key in ipairs(data.ORDER) do if game.HeroHasTrait(data.id(key)) then return key,hero end end
end
local function anim(name,phase,duration)
    if not s.id or not assets.hasAnim(name) then return end
    if s.anim~=name or phase=="fire" then
        if rom and rom.log and config.debugLog then rom.log.info("[pqp-ZagreusArms] animation "..name.." "..phase) end
        local ok=call(game.SetAnimation,{Name=name,DestinationId=s.id})
        if not ok then return end
        s.anim=name
    end
    s.phase=phase
    s.started=time()
    s.cueIndex=1
    s.untilTime=time()+(duration or assets.duration[name] or 0.4)
    s.nextAnim=phase=="fire" or phase=="recover"
    if s.nextAnim then s.nextAnim=assets.follow[name] end
end
function M.clear()
    pending=nil;fxQueue={}
    fistStep=0;fistTime=0
    if spearState and spearState.marker then call(game.Destroy,{Id=spearState.marker}) end
    spearState=nil
    if s.id then
        for name in pairs(activeFx) do call(game.StopAnimation,{Name=name,DestinationId=s.id}) end
    end
    activeFx={}
    local old=s
    s={id=nil,hero=nil,heroId=nil,arm=nil,slot=nil,anim=nil,untilTime=0,phase=nil}
    if old.nativeRestore and old.heroId and h()==old.hero and old.hero.ObjectId==old.heroId
      and type(game.SetWeaponProperty)=="function" then
        for _,v in ipairs(old.nativeRestore) do
            call(game.SetWeaponProperty,{DestinationId=old.heroId,WeaponName=v.weapon,Property=v.property,Value=v.value})
        end
    end
    if old.hero and old.override and old.hero.WeaponDataOverride==old.override then
        old.hero.WeaponDataOverride=old.previousOverride
    end
    if old.id then call(game.Destroy,{Id=old.id}) end
    local hero=h()
    if old.hero and hero==old.hero and hero.ObjectId==old.heroId then
        call(game.SetAlpha,{Id=old.heroId,Fraction=1,Duration=0})
        hero.SilenceMelinoe=old.oldSilence
        hero.DamagedSound=old.oldDamagedSound
    end
end
local function locomotion(key,moving)
    local a=data.ARMS[key]
    if moving then
        return ({Sword="ZC_ZagreusSwordRun",Spear="ZC_ZagreusSpearRun",Shield="ZC_ZagreusShieldRun",
          Bow="ZC_ZagreusBowRun",Fist="ZC_ZagreusFistRun",Gun="ZC_ZagreusGunRun"})[key]
    end
    return ({Sword="ZC_ZagreusIdle",Spear="ZC_ZagreusIdle",Shield="ZC_ZagreusShieldIdle",
      Bow="ZC_ZagreusIdle",Fist="ZC_ZagreusFistIdle",Gun="ZC_ZagreusGunIdle"})[key]
end
local function playIdle(key,moving)
    local name=locomotion(key,moving)
    if not assets.hasAnim(name) then name=moving and "ZC_ZagreusRun" or "ZC_ZagreusIdle" end
    if s.anim~=name then anim(name,"move",0) end
end
local function spawn(key,hero)
    M.clear()
    local arm=data.ARMS[key]
    -- The imported FX graph shares atlas pages across weapon packages
    -- (notably PointedProjectile and SwordParryCrack). Load the complete
    -- local closure before any animation can reference those pages.
    for _,pkg in ipairs({"ZagCoop_Base","ZagCoop_Sword","ZagCoop_Spear",
        "ZagCoop_Shield","ZagCoop_Bow","ZagCoop_Fist","ZagCoop_Gun","ZagCoop_Boons"}) do
        if not loaded[pkg] then
            local ok=call(game.LoadPackages,{Name=pkg})
            if not ok then
                if rom and rom.log then rom.log.info("[pqp-ZagreusArms] Package load failed: "..pkg) end
                return
            end
            loaded[pkg]=true
        end
    end
    local ok,loc=call(game.GetLocation,{Id=hero.ObjectId})
    if not ok or type(loc)~="table" then return end
    local good,id=call(game.SpawnObstacle,{Name="ZCA_VisiblePuppet",Group="Standing",DestinationId=hero.ObjectId})
    if not good or type(id)~="number" then return end
    call(game.SetAlpha,{Id=hero.ObjectId,Fraction=0,Duration=0})
    s.id=id;s.hero=hero;s.heroId=hero.ObjectId;s.arm=key;s.oldSilence=hero.SilenceMelinoe
    s.room=game.CurrentRun and game.CurrentRun.CurrentRoom
    s.alpha=1;s.lastWall=(os and os.time and os.time() or 0)
    local previous=hero.WeaponDataOverride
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
    for _,row in ipairs(arm.rows) do
        local slot=row[1]
        local base=overrides[slot] or (game.WeaponData and game.WeaponData[slot])
        if base then
            local w={}
            for k,v in pairs(base) do w[k]=v end
            if base.Sounds then w.Sounds=cleanSounds(base.Sounds) end
            local source=assets.weapons[row[2]]
            if source then
                for k,v in pairs(data.sourceProperties(source)) do w[k]=v end
                -- Do not allow native charge stages to reapply Melinoe's projectile,
                -- graphics or voice. Preserve native control callbacks and boon logic.
                w.ChargeWeaponStages=nil
                w.ChargeCancelGraphic="null"
                w.ChargeStartAnimation="null"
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
                w.ChargeFx="null";w.ChargeStartFx="null"
                if assets.carriers and assets.carriers[row[2]] then
                    w.Projectile=assets.carriers[row[2]]
                end
                for _,k in ipairs({"ChargeTime","FireOnRelease","MinChargeToFire","LockTriggerForCharge","CancelChargeOnRelease","ChargeCancelMovement"}) do
                    if source[k]~=nil then w[k]=source[k] end
                end
                if source.ChargeTime==nil and type(source.ChargeTimeFrames)=="number" then
                    w.ChargeTime=source.ChargeTimeFrames/60
                end
                -- Source stages are translated only when present. Their weapon
                -- properties may reference imported animations or projectiles.
                -- Keep the native charge state machine for weapons whose Hades I
                -- definition has no stages. Its stage swaps can reintroduce
                -- Melinoe graphics several frames after the initial override.
                local stagesSource=source.ChargeWeaponStages or base.ChargeWeaponStages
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
                    -- Native stage callbacks are required by the native slots.
                    if source.ChargeWeaponStages==nil then
                        w.ChargeWeaponData=base.ChargeWeaponData
                    end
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
    s.previousOverride=previous;s.override=overrides
    hero.WeaponDataOverride=overrides
    -- Native weapon instances are separate from the Lua presentation table.
    -- Only touch weapons actually equipped on this hero. Linked weapons can
    -- become equipped later, so reconcile them on the simulation tick.
    s.nativeRestore={};s.nativeApplied={};s.armRows=arm.rows
    hero.SilenceMelinoe=true
    s.oldDamagedSound=hero.DamagedSound
    hero.DamagedSound=nil
    if voice then voice.onRoomEnter() end
    anim(locomotion(key,false),"move",0)
end
local nativeFields={"Type","ProjectileOffsetStart","Projectile","SwapOnFire","AddOnFire","FireGraphic",
    "FireFx","FireFx2","ChargeStartAnimation","ChargeCancelGraphic"}
local function syncNative()
    if not s.id or not s.hero or not s.override or
      type(game.SetWeaponProperty)~="function" or type(game.GetWeaponDataValue)~="function" then return end
    local equipped=s.hero.Weapons or {}
    local map=game.MapState and game.MapState.EquippedWeapons or {}
    for _,row in ipairs(s.armRows or {}) do
        local slot=row[1]
        if (equipped[slot] or map[slot]) and not s.nativeApplied[slot] then
            local w=s.override[slot]
            if w then
                for _,property in ipairs(nativeFields) do
                    local value=w[property]
                    if type(value)=="string" then
                        local ok,old=call(game.GetWeaponDataValue,{Id=s.heroId,WeaponName=slot,Property=property})
                        if ok and old~=nil and old~=value then
                            local applied=call(game.SetWeaponProperty,{DestinationId=s.heroId,
                              WeaponName=slot,Property=property,Value=value})
                            if applied then
                                s.nativeRestore[#s.nativeRestore+1]={weapon=slot,property=property,value=old}
                            end
                        end
                    end
                end
                s.nativeApplied[slot]=true
            end
        elseif not equipped[slot] and not map[slot] then
            -- If the engine unequips and later recreates the weapon, apply
            -- again to the new native instance.
            s.nativeApplied[slot]=nil
        end
    end
end
function M.tick()
    local key,hero=current()
    if not key then if s.id then M.clear() end; return end
    local room=game.CurrentRun and game.CurrentRun.CurrentRoom
    if not s.id or s.hero~=hero or s.heroId~=hero.ObjectId or s.arm~=key or s.room~=room then
        spawn(key,hero)
    end
    if not s.id then return end
    syncNative()
    local wall=(os and os.time and os.time() or 0)
    local resumed=s.lastWall and wall-s.lastWall>=2
    s.lastWall=wall
    -- A room reload or engine cleanup may have removed the independent puppet.
    -- Check periodically rather than calling a native existence query every frame.
    local t=time()
    if not s.nextCheck or t>=s.nextCheck or resumed then
        s.nextCheck=t+0.5
        -- The engine can restore the native unit's alpha after focus changes.
        internalAlpha=true
        call(game.SetAlpha,{Id=hero.ObjectId,Fraction=0,Duration=0})
        internalAlpha=false
        -- This is a scenery obstacle, not a living unit. IdExists checks
        -- its lifetime without requiring a health component.
        if type(game.IdExists)=="function" then
            local valid,alive=call(game.IdExists,{Id=s.id})
            if valid and not alive then
                s.id=nil
                spawn(key,hero)
                if not s.id then return end
            end
        end
    end
    if resumed then
        -- Reassert both sides after a window/renderer pause. The hero remains
        -- the real controllable unit; the independent puppet is only visual.
        internalAlpha=true
        call(game.SetAlpha,{Id=hero.ObjectId,Fraction=0,Duration=0})
        internalAlpha=false
        call(game.SetAlpha,{Id=s.id,Fraction=s.alpha or 1,Duration=0})
        if s.anim then call(game.SetAnimation,{Name=s.anim,DestinationId=s.id}) end
        s.angle=nil;s.x=nil;s.y=nil
    end
    local ok,loc=call(game.GetLocation,{Id=hero.ObjectId})
    if not ok or type(loc)~="table" or not loc.X or not loc.Y then return end
    -- Do not attach to the hidden hero: alpha inheritance can hide the puppet as well.
    call(game.Teleport,{Id=s.id,OffsetX=loc.X,OffsetY=loc.Y})
    local aok,angle=call(game.GetAngle,{Id=hero.ObjectId})
    if aok and type(angle)=="number" and s.angle~=angle then
        call(game.SetAngle,{Id=s.id,Angle=angle,Duration=0});s.angle=angle
    end
    local vok,v=call(game.GetVelocity,{Id=hero.ObjectId})
    local moving=vok and type(v)=="number" and math.abs(v)>60
    -- GetVelocity may briefly report zero after a focus or room transition.
    -- Compare the actual hero position as well, not the puppet's position.
    local dx,dy=loc.X-(s.x or loc.X),loc.Y-(s.y or loc.Y)
    moving=moving or dx*dx+dy*dy>1
    s.x=loc.X;s.y=loc.Y
    -- Spawn effects outside the native weapon callback, after the puppet has moved.
    local function emit(name,angle,seen)
        local node=assets.fxGraph[name]
        if not node or seen[name] then return end
        seen[name]=true
        if node.random then
            if #node.children>0 then emit(node.children[math.random(#node.children)],angle,seen) end
        else
            if node.native or assets.hasAnim(name) then
                -- Retain each source effect's own angular offset (some
                -- sword and rail swipes are authored at 90/180 degrees).
                local rotation=angle+(node.angle or 0)
                local args={Name=name,DestinationId=s.id,Angle=rotation,
                  OffsetX=node.offsetX or 0,OffsetY=node.offsetY or 0,OffsetZ=node.offsetZ or 0}
                if node.marker and type(game.CalcOffset)=="function" then
                    local ok,offset=call(game.CalcOffset,math.rad(angle),60)
                    if ok and type(offset)=="table" then
                        args.OffsetX=args.OffsetX+(offset.X or 0)
                        args.OffsetY=args.OffsetY+(offset.Y or 0)
                    end
                end
                call(game.CreateAnimation,args)
            end
            for _,child in ipairs(node.children) do emit(child,angle,seen) end
        end
        seen[name]=nil
    end
    if #fxQueue>0 then
        local queue=fxQueue;fxQueue={}
        for _,fx in ipairs(queue) do
            if fx.id==s.id then emit(fx.name,fx.angle or s.angle or 0,{}) end
        end
    end
    -- Native weapon callbacks can run inside Animation::Init. Never call
    -- SetAnimation reentrantly from those callbacks; apply on the next UI tick.
    if pending then
        local event=pending
        pending=nil
        if event.id==s.id then
            if not assets.hasAnim(event.name) then
                -- Missing optional clips fall back to locomotion. Never call a
                -- logger method that is not provided by the runtime.
                s.untilTime=0
            else
                anim(event.name,event.phase,event.duration)
            end
        end
    end
    local cues=assets.cues and assets.cues[s.anim]
    if cues and s.started and s.phase~="move" then
        local elapsed=time()-s.started
        local i=s.cueIndex or 1
        while cues[i] and cues[i].at<=elapsed do
            local sound=cues[i].sound
            if sound~="/SFX/Player Sounds/ZagreusSwordLunge" and sound~="/SFX/SwordDropClank" then
                call(game.PlaySound,{Name=sound,Id=s.heroId})
            end
            i=i+1
        end
        s.cueIndex=i
    end
    if time()>=s.untilTime then
        local follow=s.nextAnim
        if follow and assets.hasAnim(follow) and not assets.loop[follow] then
            anim(follow,"recover",assets.duration[follow] or 0.35)
        else
            s.nextAnim=nil
            playIdle(key,moving)
        end
    end
end
local function rowFor(name)
    if not s.arm then return nil end
    for _,r in ipairs(data.ARMS[s.arm].rows) do if r[1]==name then return r end end
end
local function event(args,phase)
    local hero=h()
    if type(args)~="table" or not hero or args.OwnerTable~=hero or not s.id then return end
    local key=current()
    if key~=s.arm then return end
    local r=rowFor(args.name)
    local w=r and assets.weapons[r[2]]
    -- The native suit has fewer combo slots than the source five-punch
    -- sequence. Advance the source presentation on actual fires, not inputs.
    if phase=="fire" and s.arm=="Fist" and
      (args.name=="WeaponSuit" or args.name=="WeaponSuit2" or args.name=="WeaponSuit3" or args.name=="WeaponSuitDouble") then
        local t=time()
        if t-fistTime>0.8 then fistStep=0 end
        fistStep=fistStep%5+1;fistTime=t
        w=assets.weapons["ZC_FistWeapon"..(fistStep==1 and "" or tostring(fistStep))] or w
    end
    if phase=="fire" and s.arm=="Spear" and args.name=="WeaponStaffBall" then
        if spearState and spearState.x and spearState.y then
            local state=spearState
            spearState=nil
            if state.marker then call(game.Destroy,{Id=state.marker}) end
            local ok,loc=call(game.GetLocation,{Id=s.heroId})
            local shot=assets.carriers and assets.carriers.ZC_SpearWeaponThrowReturn
            if ok and loc and shot then
                local dx,dy=loc.X-state.x,loc.Y-state.y
                call(game.CreateProjectileFromUnit,{Name=shot,Id=s.heroId,OffsetX=-dx,OffsetY=-dy,
                  Angle=math.deg(math.atan(-dy,dx))})
            end
            w=assets.weapons.ZC_SpearWeaponThrowReturn or w
            if s.override and s.override.WeaponStaffBall then
                s.override.WeaponStaffBall.Projectile=assets.carriers.ZC_SpearWeaponThrow
                call(game.SetWeaponProperty,{WeaponName="WeaponStaffBall",DestinationId=s.heroId,
                    Property="Projectile",Value=assets.carriers.ZC_SpearWeaponThrow})
            end
        elseif not spearState then
            spearState={}
        end
    end
    if not w then
        if args.name=="WeaponBlink" or args.name=="WeaponSprint" then
            if phase=="fire" then
                pending={id=s.id,name="ZC_ZagreusDash",phase="fire",duration=0.24}
                if args.name=="WeaponBlink" and voice then voice.playEmote("dodge",s.heroId,s.arm) end
            end
        end
        return
    end
    local function queueFx(name)
        if type(name)=="string" and assets.fxGraph[name] then
            local ok,angle=call(game.GetAngle,{Id=s.heroId})
            fxQueue[#fxQueue+1]={id=s.id,name=name,angle=ok and type(angle)=="number" and angle or s.angle}
        end
    end
    if phase=="fire" then
        queueFx(w.FireFx);queueFx(w.FireFx2)
        local projectile=assets.projectiles and assets.projectiles[w.Projectile]
        if projectile then queueFx(projectile.StartFx2) end
    else queueFx(w.ChargeStartFx);queueFx(w.ChargeFx) end
    local name=phase=="charge" and w.ChargeStartAnimation or w.FireGraphic
    if name and name~="null" then
        local duration
        if phase=="charge" then duration=3
        else duration=assets.duration[name] or 0.4 end
        pending={id=s.id,name=name,phase=phase,duration=duration}
    end
    if phase=="fire" and type(game.PlaySound)=="function" then
        local fx=assets.weaponSounds and assets.weaponSounds[r[2]]
        local cues=assets.cues and assets.cues[w.FireGraphic]
        if fx and not (cues and #cues>0) then call(game.PlaySound,{Name=fx,Id=s.heroId}) end
    end
    if phase=="fire" and voice then
        local special=args.name=="WeaponDaggerThrow" or args.name=="WeaponStaffBall" or args.name=="WeaponAxeSpecial" or args.name=="WeaponTorchSpecial" or args.name=="WeaponSuitRanged" or args.name=="WeaponLobSpecial"
        voice.playEmote(special and "special" or "attack",s.heroId,s.arm)
    end
end
function M.install(arms,assetModule,voiceModule,mod)
    data,assets,voice=arms,assetModule,voiceModule
    local wrap=modutil.mod.Path.Wrap
    local soundScope=nil
    if type(game.PlaySound)=="function" then
        local fallback={
            ["/SFX/Player Sounds/ZagreusGunFire"]="/SFX/Player Sounds/BowFire",
            ["/SFX/Player Sounds/ZagreusGunGrenadeReloading"]="/SFX/Player Sounds/ZagreusWeaponChargeup",
            ["/SFX/Player Sounds/ZagreusGunGrenadeGasReleaseFly"]="/SFX/Player Sounds/ZagreusDash",
            ["/SFX/Player Sounds/ZagreusFistBigWhoosh"]="/SFX/Player Sounds/ZagreusFistWhoosh",
            ["/SFX/Player Sounds/ZagreusSpearThrow"]="/SFX/Player Sounds/ZagreusSpearSwipe",
            ["/SFX/Player Sounds/GunHomingProjectileLoop"]=false,
        }
        wrap("PlaySound",function(base,args,...)
            if s.id and type(args)=="table" and fallback[args.Name]~=nil then
                local replacement=fallback[args.Name]
                if not replacement then return 0 end
                local safe={}
                for k,v in pairs(args) do safe[k]=v end
                safe.Name=replacement
                return base(safe,...)
            end
            return voice.route(base,args,s.id and s.heroId or nil,soundScope,...)
        end,mod)
    end
    -- These presentation functions also call PlaySound without an Id.
    for _,name in ipairs({"PlayerDodgePresentation","PlayerMissPresentation"}) do
        if type(game[name])=="function" then
            wrap(name,function(base,...)
                local previous=soundScope;soundScope="dodge"
                local result=table.pack(pcall(base,...))
                soundScope=previous
                if not result[1] then error(result[2]) end
                return table.unpack(result,2,result.n)
            end,mod)
        end
    end
    -- Preserve fades and cutscenes without exposing the hidden 3D body.
    if type(game.SetAlpha)=="function" then
        wrap("SetAlpha",function(base,args,...)
            if not internalAlpha and type(args)=="table" and s.id and args.Id==s.heroId then
                if type(args.Fraction)=="number" then s.alpha=args.Fraction end
                local other={}
                for k,v in pairs(args) do other[k]=v end
                other.Id=s.id
                base(other)
                local hidden={}
                for k,v in pairs(args) do hidden[k]=v end
                hidden.Fraction=0
                return base(hidden,...)
            end
            return base(args,...)
        end,mod)
    end
    local function ourAttack(args)
        if not s.id or type(args)~="table" then return false end
        local projectile=args.SourceProjectile
        if type(projectile)=="string" and projectile:match("^ZCA_Projectile_") then return true end
        local attacker=args.AttackerTable or args.Attacker
        if attacker~=s.hero and args.AttackerId~=s.heroId then return false end
        local name=args.SourceWeapon
        return type(name)=="string" and rowFor(name)~=nil
    end
    if type(game.GetDamagedFx)=="function" then
        wrap("GetDamagedFx",function(base,victim,projectile,args,...)
            if ourAttack(args) then
                local row=rowFor(args.SourceWeapon)
                local id=row and assets.carriers and assets.carriers[row[2]]
                local custom=id and game.ProjectileData and game.ProjectileData[id]
                if victim and victim.DamagedFxStyles then
                    local style=(args.IsRapid or args.IsRapidHit) and victim.DamagedFxStyles.Rapid
                    if style or victim.DamagedFxStyles.Default then
                        return style or victim.DamagedFxStyles.Default
                    end
                end
                return base(victim,custom,args,...)
            end
            return base(victim,projectile,args,...)
        end,mod)
    end
    if type(game.OnWeaponCharging)=="function" then game.OnWeaponCharging({function(args) event(args,"charge") end}) end
    if type(game.OnWeaponFired)=="function" then game.OnWeaponFired({function(args) event(args,"fire") end}) end
    if type(game.OnWeaponChargeCanceled)=="function" then game.OnWeaponChargeCanceled({function(args)
        if args and args.OwnerTable==h() then
            -- The engine also reports charge cancellation after a successful fire.
            -- Never erase a queued fire or its recovery in that case.
            if pending and pending.phase=="charge" then pending=nil end
            if s.phase=="charge" and not (pending and pending.phase=="fire") then s.untilTime=0 end
        end
    end}) end
    if type(game.OnProjectileDeath)=="function" then
        game.OnProjectileDeath({function(args)
            if not s.id or s.arm~="Spear" or type(args)~="table" then return end
            if args.AttackerTable~=s.hero or args.name~="ZCA_Projectile_SpearWeaponThrow" then return end
            if not args.LocationX or not args.LocationY or not s.heroId then return end
            if not spearState then spearState={} end
            if spearState.marker then call(game.Destroy,{Id=spearState.marker}) end
            spearState.x=args.LocationX;spearState.y=args.LocationY
            local ok,id=call(game.SpawnObstacle,{Name="ZCA_SpearMarker",Group="Standing",
              LocationX=spearState.x,LocationY=spearState.y})
            if ok and type(id)=="number" then spearState.marker=id end
            if s.override and s.override.WeaponStaffBall then
                s.override.WeaponStaffBall.Projectile="ZCA_SpearRecallTrigger"
                call(game.SetWeaponProperty,{WeaponName="WeaponStaffBall",DestinationId=s.heroId,
                    Property="Projectile",Value="ZCA_SpearRecallTrigger"})
            end
        end})
    end
    if type(game.OnHit)=="function" then game.OnHit({function(args)
        if args and args.Victim==h() and s.id then
            pending={id=s.id,name="ZC_ZagreusOnHit",phase="hit",duration=0.25}
            if voice then voice.playEmote("hurt",s.heroId,s.arm) end
        end
    end}) end
    local guiLoaded=false
    local function loadGui()
        if not guiLoaded then
            local ok=call(game.LoadPackages,{Name=assets.guiPackage or "ZagCoop_Gui"})
            if ok then guiLoaded=true end
        end
    end
    -- Use the game's normal weapon preview. Its screen components own
    -- GrannyModel initialization and lifetime; never resize, hide, destroy,
    -- or reinitialize them from the puppet renderer.
    if type(game.OpenWeaponUpgradeScreen)=="function" then
        wrap("OpenWeaponUpgradeScreen",function(base,...)
            loadGui()
            return base(...)
        end,mod)
    end
    if type(game.OpenWeaponShopScreen)=="function" then
        wrap("OpenWeaponShopScreen",function(base,...)
            loadGui()
            return base(...)
        end,mod)
    end
    if type(game.LoadMap)=="function" then
        wrap("LoadMap",function(base,...) M.clear();loaded={};guiLoaded=false; return base(...) end,mod)
    end
    for _,name in ipairs({"SetupHeroObject","EquipWeaponUpgrade","EquipPlayerWeapon","SelectWeaponUpgrade","UnequipWeaponUpgrade","HecatePolymorphApply","ChronosPolymorphApply","SpellTransform","HecatePolymorphClear","ChronosPolymorphClear","EndSpellTransform","RestoreMelRun"}) do
        if type(game[name])=="function" then
            wrap(name,function(base,...)
                M.clear()
                local result=table.pack(base(...))
                M.tick()
                return table.unpack(result,1,result.n)
            end,mod)
        end
    end
end
function M.state() return s end
return M