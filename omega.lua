-- The Omega moves. arms.lua says for every arm what each costs, how long it charges and what it fires.
-- A move with a `slot` is the last charge stage of that weapon; one with a `weapon` charges by itself.
local M={}

-- A Special is thrown on release, as hers are, so that holding it can mean something.
M.HOLD={FireOnRelease=true,FullyAutomatic=true,LockTriggerForCharge=false,LockTriggerForMinCharge=true,MinChargeToFire=1,
    CancelChargeOnRelease=false,AllowExternalForceRelease=false,AllowExternalForceReleaseIfAnyCharged=false}
-- A dash out of a full charge drops it; the engine would fire it instead.
M.STAGE={AllowExternalForceRelease=false,AllowExternalForceReleaseIfAnyCharged=false}

local TWICE,GAP="DoubleExManaBoon",0.2
-- For weapons the engine must not double: what they do is doubled here instead.
local ONCE={NumProjectileWaves=true,ProjectileWaveInterval=true}

local function add(list,value)
    for _,v in ipairs(list) do if v==value then return end end
    list[#list+1]=value
end

local function hero() return game.CurrentRun.Hero.ObjectId end

local function show(name,id)
    if name then game.CreateAnimation({Name=name,DestinationId=id or hero()}) end
end

local function later(time,action)
    game.thread(function()
        game.wait(time,game.RoomThreadName)
        action()
    end)
end

local function affordable(weapon,cost)
    local need=game.GetManaCost(weapon,false,{ManaCostOverride=cost})
    return game.CurrentRun.Hero.Mana>=need or game.LastMomentManaRestoreEligible(need)
end

local function spawn(weapon,name,args)
    args.WeaponName,args.Name,args.Id,args.FireFromTarget=weapon,name,hero(),true
    return game.CreateProjectileFromUnit(args)
end

-- The engine doubles what a weapon fires itself; what follows from here is doubled here.
local function repeated(action)
    action()
    if game.HeroHasTrait(TWICE) then later(GAP,action) end
end

-- Before aspects.lua reads the arms.
function M.prepare(arms)
    for _,arm in ipairs(arms) do
        for _,move in ipairs(arm.omega or {}) do
            if move.weapon then add(arm.extra,move.weapon) end
            for _,s in ipairs(arm.slots) do
                if move.hold and s.slot==move.slot then
                    for key,value in pairs(M.HOLD) do s.props[key]=value end
                end
                if game.Contains(move.from or {},s.slot) then s.props.AddOnFire=move.weapon end
            end
        end
    end
end

-- What follows a shot of the weapon: on firing, and when the projectile of that name ends.
local fired,ended={},{}

function fired.ZA_SwordOmegaNova(move)
    repeated(function()
        later(0.05,function() spawn(move.slot,"ZA_SwordOmegaGround",{DestinationId=hero()}) end)
    end)
end

function fired.ZA_SpearOmegaSpin(move)
    local angle=game.GetAngle({Id=hero()})
    spawn(move.slot,"ZA_SpearOmegaTravel",{Angle=angle})
    if game.HeroHasTrait(TWICE) then
        later(GAP,function()
            spawn(move.slot,"ZA_SpearOmegaSpin",{DestinationId=hero()})
            spawn(move.slot,"ZA_SpearOmegaTravel",{Angle=angle})
        end)
    end
end

local function whirl(move,name,args)
    args.DamageMultiplier=game.HeroHasTrait(TWICE) and 2 or 1
    -- Until its own turns are drawn the thrust's whirl shows every hit.
    if not move.whirl then args.DataProperties={DetonateFx=move.tick} end
    spawn(move.slot,name,args)
end

local function landed() return game.GetIdsByType({Name="ZA_SpearReturnPoint"})[1] end

local function alive(id)
    local foe=id and game.ActiveEnemies[id]
    return foe and not foe.IsDead and foe or nil
end

function game.ZA_SpearOmegaHit(victim)
    local session=game.SessionMapState
    if not session.ZA_SpearOmegaTarget then session.ZA_SpearOmegaTarget=victim.ObjectId end
end

function ended.ZA_SpearOmegaThrow(move,shot)
    local session=game.SessionMapState
    local target=session.ZA_SpearOmegaTarget
    session.ZA_SpearOmegaTarget=nil
    -- The exploding spear leaves nothing behind to keep turning.
    if game.HeroHasTrait("ZA_SpearThrowExplode") then
        session.ZA_Whirling=true
        if alive(target) then return whirl(move,"ZA_SpearOmegaWhirl",{DestinationId=target}) end
        return whirl(move,"ZA_SpearOmegaWhirl",{ProjectileDestinationId=shot.ProjectileId})
    end
    later(0.02,function()
        local spear=landed()
        if not spear then return end
        if alive(target) then game.Teleport({Id=spear,DestinationId=target}) end
        session.ZA_Whirling=true
        if move.whirl then game.SetAnimation({Name=move.whirl,DestinationId=spear}) end
        whirl(move,"ZA_SpearOmegaWhirl",{DestinationId=spear})
    end)
end

function ended.ZA_SpearOmegaWhirl(move,shot)
    if game.SessionMapState.ZA_Whirling then
        whirl(move,"ZA_SpearOmegaWhirlSlow",{ProjectileDestinationId=shot.ProjectileId})
    end
end
function ended.ZA_SpearOmegaWhirlSlow() game.SessionMapState.ZA_Whirling=nil end

local function stopWhirl(move)
    if not game.SessionMapState.ZA_Whirling then return end
    game.SessionMapState.ZA_Whirling=nil
    local spear=landed()
    if spear then show(move.whirlEnd,spear) end
    game.ExpireProjectiles({Names={"ZA_SpearOmegaWhirl","ZA_SpearOmegaWhirlSlow"},BlockSpawns=true})
end

function ended.ZA_ShieldOmegaRush(move,shot)
    -- The charged shot of Hades I's hammer leaves her where she stands and bursts where it hits.
    if game.HeroHasTrait("ZA_ShieldRushProjectileTrait") then
        return spawn(move.slot,"ZA_ShieldOmegaShock",{ProjectileDestinationId=shot.ProjectileId})
    end
    if move.slam then game.SetAnimation({Name=move.slam,DestinationId=hero()}) end
    spawn(move.slot,"ZA_ShieldOmegaShock",{DestinationId=hero()})
end

function fired.ZA_ShieldOmegaThrow(move)
    show(move.flash)
    local angle=game.GetAngle({Id=hero()})
    for _,offset in ipairs(game.HeroHasTrait(TWICE) and {-30,-15,15,30} or {-15,15}) do
        spawn(move.slot,"ZA_ShieldOmegaPhantom",{Angle=angle+offset})
    end
end

function ended.ZA_BowOmegaArrow(move,shot)
    local spot=game.SpawnObstacle({Name="InvisibleTarget",LocationX=shot.LocationX,LocationY=shot.LocationY})
    spawn(move.slot,"ZA_BowOmegaReturn",{DestinationId=spot,Angle=game.GetAngleBetween({Id=spot,DestinationId=hero()}),
        DataProperties={Range=game.GetDistance({Id=spot,DestinationId=hero()})}})
    game.Destroy({Id=spot})
end

-- The attack marks whom it hits last; with nobody marked the volley takes whom she aims at.
function game.ZA_BowMark(victim) game.SessionMapState.ZA_BowMarked=victim.ObjectId end

local function unmark(move)
    local session=game.SessionMapState
    if session.ZA_BowMarkIcon then
        show(move.markEnd,session.ZA_BowTarget)
        game.Destroy({Id=session.ZA_BowMarkIcon})
        session.ZA_BowMarkIcon=nil
    end
end

local function mark(move)
    local session=game.SessionMapState
    local id=alive(session.ZA_BowMarked) and session.ZA_BowMarked
        or game.GetAutoLockId({Id=hero(),Arc=math.rad(180),Range=1200})
    unmark(move)
    session.ZA_BowTarget=alive(id) and id or nil
    if not session.ZA_BowTarget then return end
    session.ZA_BowMarkIcon=game.SpawnObstacle({Name="BlankObstacle",DestinationId=id})
    game.SetAnimation({Name=move.mark,DestinationId=session.ZA_BowMarkIcon})
    game.Attach({Id=session.ZA_BowMarkIcon,DestinationId=id})
end

function fired.ZA_BowOmegaSplitArrow(move)
    local session=game.SessionMapState
    local target,angle,count=session.ZA_BowTarget,game.GetAngle({Id=hero()}),session.ZA_BowArrows or 9
    local step=math.min(12,96/(count-1))
    game.thread(function()
        for i=1,count do
            local id=alive(target) and target or nil
            spawn(move.slot,"ZA_BowOmegaSplitArrow",{Angle=angle+(i-(count+1)/2)*step,TargetIdOverride=id,
                DataProperties={ManuallySetTarget=id~=nil}})
            game.wait(0.03,game.RoomThreadName)
        end
        game.wait(1.5-0.03*count,game.RoomThreadName)
        unmark(move)
    end)
end

function fired.ZA_FistOmegaUppercut(move)
    local me=hero()
    later(0.05,function()
        show(move.pullFx)
        for _,id in pairs(game.GetClosestIds({Id=me,DestinationName="EnemyTeam",IgnoreInvulnerable=true,
            IgnoreHomingIneligible=true,Distance=800})) do
            show(move.pulledFx,id)
            game.ApplyForce({Id=id,SelfApplied=true,Speed=game.GetRequiredForceToEnemy(id,me,-130),
                Angle=game.GetAngleBetween({Id=id,DestinationId=me})})
        end
    end)
    later(0.25,function()
        if move.props.FireGraphic~=move.strike then game.SetAnimation({Name=move.strike,DestinationId=me}) end
        show(move.strikeFx)
    end)
end

function ended.ZA_GunOmegaGrenade(move,shot)
    spawn(move.slot,"ZA_GunOmegaHover",{ProjectileDestinationId=shot.ProjectileId})
end

function ended.ZA_GunOmegaHover(move,shot)
    spawn(move.slot,"ZA_GunOmegaBlast",{ProjectileDestinationId=shot.ProjectileId})
end

local moves={}

-- The weapon events of the game: what fires names its projectile unless it fires none itself.
function game.ZA_OmegaFired(_,weapon,_,shot)
    local move=moves[weapon.Name]
    game.FrameState[weapon.Name.."ZA_Fired"]=true
    local name=move.props.Projectile
    local reached=shot.ProjectileName==name
        or not shot.ProjectileName and (game.MapState.WeaponCharge[weapon.Name] or 0)>=#weapon.ChargeWeaponStages
    if reached and fired[name] then fired[name](move)
    elseif move.mark then unmark(move) end
end

function game.ZA_OmegaDeath(shot,args)
    local move=moves[shot.WeaponName]
    if ended[shot.name] then ended[shot.name](move,shot) end
    if args and args.Next and not game.Contains(args.Apart,shot.name) then game[args.Next](shot) end
end

-- Without the magick for it a hold stays the free one, and no warning is given for a move not asked for.
function game.ZA_OmegaCharge(trigger,weapon,args)
    local move,stages=moves[weapon.Name],weapon.ChargeWeaponStages
    if not affordable(weapon,stages[#stages].ManaCost) then
        if #stages==1 then return end
        weapon=game.ShallowCopyTable(weapon)
        weapon.ChargeWeaponStages=table.pack(table.unpack(stages,1,#stages-1))
        weapon.ChargeWeaponStages.n=nil
        return game.DoWeaponCharge(trigger,weapon,args)
    end
    if move.mark then
        game.SessionMapState.ZA_BowArrows=game.GetWeaponDataValue({Id=hero(),WeaponName=weapon.Name,Property="NumProjectiles"})
    end
    -- A tap shows nothing: only a hold long enough to count as the charge does.
    if #stages==1 and (move.fx or move.mark) then
        game.thread(function()
            local name=weapon.Name.."OmegaFx"
            if game.HasWaitUntil(name) then return end
            game.NotifyOnWeaponCharge({Id=hero(),Notify=name,WeaponName=weapon.Name,ChargeFraction=0,Comparison="<=",
                Timeout=game.GetHideChargeDuration(weapon)})
            game.waitUntil(name)
            if game._eventTimeoutRecord[name] then
                show(move.fx)
                if move.mark then mark(move) end
            end
        end)
    end
    return game.DoWeaponCharge(trigger,weapon,args)
end

function game.ZA_OmegaStage(_,stage) show(stage.ZA_Effect) end
function game.ZA_OmegaEmpty(name,reached)
    local dropped=reached==0 or game.FrameState[name.."PostFireFail"]
    if dropped and moves[name].mark then unmark(moves[name]) end
end

-- Attack is handed to the ender for as long as the button stays down, and back when it fires or stops.
local function finish()
    local session=game.SessionMapState
    local done=session.ZA_Ender
    session.ZA_Ender=nil
    if done then done() end
end

local function ender(move,done)
    local session=game.SessionMapState
    local weapon=game.GetWeaponData(game.CurrentRun.Hero,move.weapon)
    if session.ZA_Ender or not game.IsControlDown({Name="Attack2"}) or not affordable(weapon) then return false end
    local mine=function() if done then done() end end
    session.ZA_Ender=mine
    game.SwapWeapon({Name=move.ender,SwapWeaponName=move.weapon,DestinationId=hero()})
    game.thread(function()
        while session.ZA_Ender==mine and game.IsControlDown({Name="Attack2"}) do game.wait(0.05,game.RoomThreadName) end
        if session.ZA_Ender==mine then game.ZA_EnderStopped({}) end
    end)
    return true
end

function game.ZA_EnderStopped(trigger)
    if trigger.PostFire or not game.SessionMapState.ZA_Ender then return end
    for _,move in pairs(moves) do
        if move.ender and game.HeroHasTrait(move.aspect) then
            game.SwapWeapon({Name=move.weapon,SwapWeaponName=move.ender,DestinationId=hero()})
        end
    end
    finish()
end

local function enders(aspect,move)
    if move.weapon=="ZA_FistOmega" then
        function game.ZA_FistClosed(_,weapon)
            -- The heavy combo ends with its third blow.
            local last=game.HeroHasTrait("ZA_FistHeavyAttackTrait") and "WeaponSuitDouble" or "ZA_FistWeapon5"
            if weapon.Name==last then later(0.02,function() ender(move) end) end
        end
        game.WeaponData.ZA_FistWeapon5.OnFiredFunctionNames={"ZA_FistClosed"}
        aspect.WeaponDataOverride.WeaponSuitDouble.OnFiredFunctionNames={"ZA_FistClosed"}
    else
        local reload=game.ZA_GunFired
        function game.ZA_GunFired(...)
            local args=table.pack(...)
            local function go() reload(table.unpack(args,1,args.n)) end
            local weapon=game.GetWeaponData(game.CurrentRun.Hero,move.weapon)
            if not game.IsControlDown({Name="Attack2"}) or not affordable(weapon) then return go() end
            -- The game takes the round after this.
            later(0.02,function()
                if game.GetCurrentAmmo(move.ender)>0 or not ender(move,go) then go() end
            end)
        end
    end
end

local function ownWeapon(aspect,move)
    local weapon=game.WeaponData[move.weapon]
    weapon.ManaCost,weapon.ShowManaIndicator,weapon.HideChargeDuration=move.cost,true,move.hide
    weapon.SkipManaIndicatorIfOutOfMana,weapon.CustomManaIndicatorOffsetY=true,-190
    weapon.ZA_Ready,weapon.MaxAmmo=move.ready,nil
    weapon.Sounds=game.DeepCopyTable(weapon.Sounds or {})
    weapon.Sounds.ChargeSounds={{Name="/SFX/Player Sounds/MelMagicalCharge",StoppedBy={"ChargeCancel","Fired"}}}
    weapon.OnFiredFunctionNames=nil
    if move.ender then
        function game.ZA_EnderFired() finish() end
        weapon.OnFiredFunctionNames,weapon.OnChargeCancelFunctionName={"ZA_EnderFired"},"ZA_EnderStopped"
        enders(aspect,move)
    end
    aspect.CustomExDefinitions[move.weapon]=true
end

local function stage(aspect,move)
    local slot,charge=aspect.WeaponDataOverride[move.slot],"ZA_OmegaSlow_"..move.slot
    local stages=slot.ChargeWeaponStages or {}
    local props=game.ShallowCopyTable(move.props)
    for key,value in pairs(M.STAGE) do props[key]=value end
    stages[#stages+1]={ManaCost=move.cost,Wait=move.wait,WeaponProperties=props,FxOnStart=#stages>0 and move.fx or nil,
        ChannelSlowEventOnStart=true,ResetIndicator=#stages>0 or nil,ExChargeAnimation=move.start,
        ExChargeAnimationDelay=move.start and 0.2 or nil,ZA_Effect=move.ready}
    slot.ChargeWeaponStages=stages
    slot.ChargeWeaponData=slot.ChargeWeaponData or {OnStageReachedFunctionName="ZA_OmegaStage",
        EmptyChargeFunctionName="ZA_OmegaEmpty"}
    slot.OnChargeFunctionNames={"ZA_OmegaCharge"}
    slot.ShowManaIndicator,slot.HideChargeDuration,slot.ManaDisplayOverride=true,move.hide,move.cost
    slot.ChannelSlowIneligible,slot.AllowManaRegenUntilChargeIndicator=false,true
    -- Some of her Specials keep her from dashing while they charge.
    slot.RushOverride=false
    slot.SkipManaIndicatorIfOutOfMana,slot.CheckPostFireFail,slot.CustomChannelSlowEvent=true,true,charge
    slot.OnFiredFunctionNames=slot.OnFiredFunctionNames or {}
    add(slot.OnFiredFunctionNames,"ZA_OmegaFired")
    slot.OnProjectileDeathFunctionArgs={Next=slot.OnProjectileDeathFunction,Apart=game.ShallowCopyTable(move.shots)}
    game.RemoveValueAndCollapse(slot.OnProjectileDeathFunctionArgs.Apart,move.props.Projectile)
    slot.OnProjectileDeathFunction="ZA_OmegaDeath"
    moves[move.slot]=move
end

-- The last of Apollo's gifts fires every Omega twice.
local function twice(trait,arms)
    local staged,own={},{}
    for _,arm in ipairs(arms) do
        for _,move in ipairs(arm.omega or {}) do add(move.weapon and own or staged,move.weapon or move.slot) end
    end
    if #own==0 or not trait then return end
    for _,change in ipairs(trait.PropertyChanges or {}) do
        -- It doubles her staff's own Omega for good; the spin in its place is free until the last stage.
        if game.Contains(change.WeaponNames or {},"WeaponStaffSwing5") then
            change.FalseTraitNames=change.FalseTraitNames or {}
            add(change.FalseTraitNames,"ZagreusSpearAspect")
        end
    end
    trait.PropertyChanges=trait.PropertyChanges or {}
    trait.PropertyChanges[#trait.PropertyChanges+1]={WeaponNames=own,ExcludeLinked=true,
        WeaponProperties={NumProjectileWaves=2,ProjectileWaveInterval=GAP}}
    for _,change in ipairs(trait.ChargeStageModifiersArray or {}) do
        -- Only the coat's own missiles give a kept stage back later.
        if change.AddProperty and change.AddProperty.DeferRevert then
            change.FalseTraitNames=change.FalseTraitNames or {}
            add(change.FalseTraitNames,"ZagreusFistAspect")
        end
    end
end

-- After the aspects exist and before the game processes its data.
function M.register(arms,mod)
    for _,arm in ipairs(arms) do
        local id="Zagreus"..arm.key.."Aspect"
        local aspect=game.TraitData[id]
        aspect.CustomExDefinitions=aspect.CustomExDefinitions or {}
        for _,move in ipairs(arm.omega or {}) do
            move.aspect=id
            if move.weapon then
                ownWeapon(aspect,move)
                moves[move.weapon]=move
            else stage(aspect,move) end
            for _,shot in ipairs(move.shots) do aspect.CustomExDefinitions[shot]=true end
            -- The volley is fired from here, so the weapon itself fires nothing to be known by.
            if move.props and move.props.NumProjectiles==0 then aspect.CustomExDefinitions[move.slot]=true end
        end
        if arm.omega and arm.key=="Bow" then
            aspect.OnEnemyDamagedAction={ValidWeapons={"WeaponTorch","ZA_BowWeaponDash"},ExcludeLinked=true,FunctionName="ZA_BowMark"}
            -- The boons light her torches' orbit with this.
            aspect.WeaponDataOverride.WeaponTorchSpecial.BlockChargeStageModifiers={FireFx=true}
        elseif arm.omega and arm.key=="Gun" then
            -- Her skulls are an Omega weapon; slowed time would answer every bullet.
            aspect.WeaponDataOverride.WeaponLob.ChannelSlowIneligible=true
        elseif arm.omega and arm.key=="Spear" then
            -- Two spears at once could not both be called back.
            aspect.OnEnemyDamagedAction={ValidProjectiles={"ZA_SpearOmegaThrow"},ExcludeLinked=true,FunctionName="ZA_SpearOmegaHit"}
            aspect.WeaponDataOverride.WeaponStaffBall.BlockChargeStageModifiers=game.ShallowCopyTable(ONCE)
            aspect.WeaponDataOverride.WeaponStaffSwing5.BlockChargeStageModifiers=game.ShallowCopyTable(ONCE)
            local move=moves.WeaponStaffBall
            for _,name in ipairs({"ZA_SpearThrown","ZA_SpearRushFired","ZA_SpearRecallFired"}) do
                local base=game[name]
                game[name]=function(...)
                    if name=="ZA_SpearThrown" then game.SessionMapState.ZA_SpearOmegaTarget=nil end
                    stopWhirl(move)
                    return base(...)
                end
            end
        end
        if arm.omega and arm.key=="Shield" then
            aspect.WeaponDataOverride.WeaponAxeSpecial.BlockChargeStageModifiers=game.ShallowCopyTable(ONCE)
        end
    end
    twice(game.TraitData[TWICE],arms)
    for _,trait in pairs(game.TraitData) do
        local charge=trait.OnWeaponChargeFunctions
        -- The card that slows time names the weapons it knows one by one.
        if charge and charge.FunctionName=="CheckWeaponCastChannelSlow" then
            for name in pairs(moves) do add(charge.ValidWeapons,name) end
        end
    end
    if game.WeaponData.WeaponBlink then
        game.WeaponData.WeaponBlink.OnFiredFunctionNames=game.WeaponData.WeaponBlink.OnFiredFunctionNames or {}
        add(game.WeaponData.WeaponBlink.OnFiredFunctionNames,"ZA_OmegaDashCancel")
        local dashCanceled,rushed,savedRelease={},{},{}
        local function restoreRelease(me,name)
            local prev=savedRelease[name]
            savedRelease[name]=nil
            game.SetWeaponProperty({WeaponName=name,DestinationId=me,Property="RequireControlRelease",Value=prev and true or false,DataValue=false})
        end
        local function ctrlOf(me,name,move)
            local ctrl=game.GetWeaponDataValue({Id=me,WeaponName=name,Property="Control"})
            if ctrl and ctrl~="" then return ctrl end
            return (move and (move.hold or name=="WeaponDaggerThrow" or name=="WeaponStaffBall" or name=="WeaponSuitRanged" or name:find("Special"))) and "Attack3" or "Attack2"
        end
        local function releaseWhenUp(me,name,move)
            local ctrl=ctrlOf(me,name,move)
            if not game.IsControlDown({Name=ctrl}) then
                restoreRelease(me,name)
                return
            end
            game.SetWeaponProperty({WeaponName=name,DestinationId=me,Property="RequireControlRelease",Value=true,DataValue=false})
            game.thread(function()
                -- Kept over a room change: leaving while held must still give the weapon its value back.
                while savedRelease[name]~=nil and game.IsControlDown({Name=ctrl}) do game.wait(0.02,"ZA_Release",true) end
                if savedRelease[name]~=nil then restoreRelease(me,name) end
            end)
        end
        -- The engine drops a charge on the dash press, before WeaponBlink fires, and charges anew while the button stays down.
        local charged={}
        for name in pairs(moves) do charged[#charged+1]=name end
        game.OnWeaponChargeCanceled{table.concat(charged," "),function(args)
            if args.PostFire then return end
            rushed[args.name]=game.IsControlDown({Name="Rush"})
            -- The bow is reported canceled, not as after firing, in the very frame it fired; that would keep its magick.
            if game.FrameState[args.name.."ZA_Fired"] then game.FrameState[args.name.."PostFireFail"]=nil end
        end}
        game.OnWeaponCharging{table.concat(charged," "),function(args) rushed[args.name]=nil end}
        -- A forced release lets a held Special charge again within the dash, and that would fire it. A short cooldown,
        -- renewed until the dash is over and the button up, holds it off; a long one cannot be ended.
        local function coolUntilReleased(me,name)
            game.thread(function()
                repeat
                    game.RunWeaponMethod({Id=me,Weapon=name,Method="forceCooldown",Parameters={0.2}})
                    game.wait(0.1,"ZA_Release",true)
                until savedRelease[name]==nil
            end)
        end
        function game.ZA_OmegaDashCancel()
            local me=hero()
            for name,move in pairs(moves) do
                if game.HeroHasTrait(move.aspect) and (rushed[name] or game.GetWeaponChargeFraction({Name=name})>0) then
                    rushed[name]=nil
                    dashCanceled[name]=true
                    if savedRelease[name]==nil then
                        savedRelease[name]=game.GetWeaponProperty({WeaponName=name,Id=me,Property="RequireControlRelease",DataValue=false}) or false
                    end
                    game.FrameState[name.."PostFireFail"]=true
                    game.RunWeaponMethod({Id=me,Weapon=name,Method="cancelCharge"})
                    game.RunWeaponMethod({Id=me,Weapon=name,Method="ForceControlRelease"})
                    game.SetWeaponProperty({WeaponName=name,DestinationId=me,Property="RequireControlRelease",Value=true,DataValue=false})
                    if move.hold then coolUntilReleased(me,name) end
                end
            end
        end
        game.OnBlinkFinished{"WeaponBlink",function()
            local me=hero()
            local canceled=dashCanceled
            if next(canceled) then
                dashCanceled={}
                -- Vanilla OnBlinkFinished clears RequireControlRelease for BlinkControlReleaseWeapons in the same event.
                later(0.01,function()
                    for name in pairs(canceled) do releaseWhenUp(me,name,moves[name]) end
                end)
            end
        end}
    end
    modutil.mod.Path.Wrap("ManaChargeCompletePresentation",function(base,weapon,...)
        base(weapon,...)
        show(weapon.ZA_Ready)
    end,mod)
end

return M
