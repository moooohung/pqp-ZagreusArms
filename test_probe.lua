-- Opt-in in-game diagnostics. Never runs outside the designated test profile
-- and the two Crossroads rooms. Direct fire checks do not test input charging.
local M={}
function M.new(slot,renderer,arms,plans,options)
    options=options or {}
    local state={phase="waiting",index=1,events={},results={}}
    local function log(text) rom.log.info("[pqp-ZagreusArms probe] "..text) end
    local function now() return game.GetTime({}) end
    local function allowed()
        local run=game.CurrentRun
        local hub=game.CurrentHubRoom
        if not slot.active() then return false,"profile" end
        if not run or not run.Hero then return false,"run" end
        if not hub or (hub.Name~="Hub_Main" and hub.Name~="Hub_PreRun") then return false,"hub" end
        if run.Hero.PolymorphType or (run.Hero.IsDead and not (hub.Name=="Hub_PreRun" and hub.AllowEnemyAIActive))
          then return false,"hero" end
        return true
    end
    local function waiting(reason)
        if state.waitReason~=reason then
            state.waitReason=reason
            log("Waiting: "..reason)
        end
    end
    local function restore()
        if not allowed() or game.CurrentRun~=state.run or game.CurrentRun.Hero~=state.hero then
            log("Stopped: test profile or room changed; no restoration attempted")
            state.phase="done";return
        end
        local hero=state.hero
        for _,name in ipairs(state.added) do game.RemoveTrait(hero,name) end
        game.EquipPlayerWeapon(game.WeaponData[state.originalWeapon],{SkipPresentation=true,LoadPackages=true})
        for _,t in ipairs(state.originalTraits) do
            game.AddTraitToHero({TraitData=t,PreProcessedForDisplay=true,SkipNewTraitHighlight=true,SkipUIUpdate=true})
        end
        game.UpdateHeroTraitDictionary()
        state.phase="done"
        log("Finished; direct fire results: "..table.concat(state.results,", "))
    end
    if type(game.OnWeaponCharging)=="function" then game.OnWeaponCharging({function(args)
        if state.phase=="input" and args and args.OwnerTable==state.hero and not state.inputCharge then
            state.inputCharge=true;log("Input charge: "..tostring(args.name))
        end
    end}) end
    game.OnWeaponFired({function(args)
        if state.phase=="input" and args and type(args.name)=="string" and args.OwnerTable==state.hero then
            state.inputFired[args.name]=(state.inputFired[args.name] or 0)+1
            state.inputEventCount=state.inputEventCount+1
            if state.inputEventCount<=8 then
                local t=now()
                local gap=state.lastInputFire and string.format("%.4f",t-state.lastInputFire) or "first"
                state.lastInputFire=t
                log("Input fire: "..tostring(args.name)..", gap="..gap)
            end
        end
        if state.phase=="firing" and args and type(args.name)=="string" and args.OwnerTable==state.hero then
            state.events[args.name]=(state.events[args.name] or 0)+1
        end
    end})
    local function beginInput(key)
        local arm=arms.ARMS[key]
        local id=arms.id(key)
        game.EquipPlayerWeapon(game.WeaponData[arm.weapon],{SkipPresentation=true,LoadPackages=true})
        local trait=game.AddTraitToHero({TraitName=id,Rarity="Common",SkipNewTraitHighlight=true,
          SkipUIUpdate=true,SkipQuestStatusCheck=true})
        assert(trait or game.HeroHasTrait(id),"Could not equip input trial")
        state.added[#state.added+1]=id
        game.UpdateHeroTraitDictionary()
        state.inputCharge=false;state.inputFired={};state.inputEventCount=0;state.lastInputFire=nil
        state.phase="input";state.at=now()+15
        log("Input trial ready: "..key)
        local values={}
        for _,property in ipairs({"ChargeTime","MinChargeToFire","FireOnRelease","LockTrigger",
          "LockTriggerForCharge","Cooldown","ClipSize","SwapOnFire"}) do
            local ok,value=pcall(game.GetWeaponDataValue,{Id=state.hero.ObjectId,WeaponName=arm.weapon,Property=property})
            values[#values+1]=property.."="..(ok and tostring(value) or "unavailable")
        end
        log("Native input properties: "..key.." "..table.concat(values,", "))
    end
    local function tick()
        if state.phase=="done" then return end
        -- The main hub blocks combat. Use the game's normal exit transition
        -- to the training hub, and only from the explicitly selected test slot.
        local hub=game.CurrentHubRoom
        if state.phase=="waiting" and slot.active() and game.CurrentRun and game.CurrentRun.Hero
          and hub and hub.Name=="Hub_Main" then
            if not state.transition then
                local obstacles=game.MapState and game.MapState.ActiveObstacles or {}
                for _,o in pairs(obstacles) do
                    if o.Name=="PreRunExit" and o.ObjectId and not o.BlockedByNarrative
                      and type(game.DeathAreaSwitchRoom)=="function" and type(game.thread)=="function" then
                        state.transition=true
                        log("Entering training hub")
                        game.thread(game.DeathAreaSwitchRoom,o,{Name="Hub_PreRun",HeroStartPoint=40009,HeroEndPoint=40012})
                        return
                    end
                end
                waiting("training exit")
            end
            return
        end
        local permitted,reason=allowed()
        if not permitted then
            if state.phase=="waiting" and game.CurrentRun and game.CurrentRun.Hero then waiting(reason) end
            if state.phase~="waiting" then
                log("Stopped: test profile or room changed");state.phase="done"
            end
            return
        end
        if state.phase=="waiting" then
            local run=game.CurrentRun
            local hero=run.Hero
            local weapon=game.GetEquippedWeapon()
            if not weapon or not game.WeaponData[weapon] then waiting("weapon");return end
            if not game.TraitSetData or not game.TraitSetData.Aspects then waiting("aspects");return end
            local valid=false
            for _,key in ipairs(arms.ORDER) do if arms.ARMS[key].weapon==weapon then valid=true end end
            if not valid then waiting("unsupported weapon "..tostring(weapon));return end
            state.run=run;state.hero=hero;state.originalWeapon=weapon
            state.originalTraits={};state.added={}
            for _,t in ipairs(hero.Traits or {}) do
                if game.TraitSetData.Aspects[t.Name] then
                    state.originalTraits[#state.originalTraits+1]=game.DeepCopyTable(t)
                end
            end
            for _,t in ipairs(state.originalTraits) do game.RemoveTrait(hero,t.Name) end
            state.phase="equip";state.at=now();log("Started in test profile")
        end
        if game.CurrentRun~=state.run or game.CurrentRun.Hero~=state.hero then
            state.phase="done";log("Stopped: run changed");return
        end
        if now()<state.at then return end
        if state.phase=="input" then
            local key=state.inputOrder[state.inputIndex]
            log("Input trial ended: "..key..", charge="..tostring(state.inputCharge==true)
              ..", fire="..tostring(next(state.inputFired)~=nil))
            game.RemoveTrait(state.hero,arms.id(key))
            state.inputIndex=state.inputIndex+1
            local nextKey=state.inputOrder[state.inputIndex]
            if nextKey then beginInput(nextKey) else restore() end
            return
        end
        local key=arms.ORDER[state.index]
        if not key then
            if options.inputProbe==true and not state.inputStarted then
                state.inputStarted=true;state.inputIndex=1
                state.inputOrder=arms.ARMS[options.inputKey] and {options.inputKey} or arms.ORDER
                beginInput(state.inputOrder[1])
            else restore() end
            return
        end
        local arm=arms.ARMS[key]
        if state.phase=="equip" then
            local id=arms.id(key)
            game.EquipPlayerWeapon(game.WeaponData[arm.weapon],{SkipPresentation=true,LoadPackages=true})
            local trait=game.AddTraitToHero({TraitName=id,Rarity="Common",SkipNewTraitHighlight=true,
                SkipUIUpdate=true,SkipQuestStatusCheck=true})
            assert(trait or game.HeroHasTrait(id),"Could not equip "..key)
            state.added[#state.added+1]=id
            -- SkipUIUpdate also skips the engine's trait dictionary refresh.
            -- The renderer queries that dictionary, not the raw trait list.
            game.UpdateHeroTraitDictionary()
            state.events={};state.phase="check";state.at=now()+1.5
        elseif state.phase=="check" then
            local visual=renderer.state()
            local p=plans.byKey[key].bySlot[arm.weapon]
            local actual=game.GetWeaponDataValue({Id=state.hero.ObjectId,WeaponName=arm.weapon,Property="Projectile"})
            local ok=visual.id~=nil and visual.arm==key and actual==p.carrier
            log(key.." equipped="..tostring(visual.arm==key).." projectile="..tostring(actual==p.carrier))
            state.results[#state.results+1]=key..":"..(ok and "equipped" or "mismatch")
            state.phase="firing";state.events={}
            game.FireWeaponFromUnit({Weapon=arm.weapon,Id=state.hero.ObjectId,Angle=0,AutoEquip=true})
            state.at=now()+1.2;state.stage="main"
        elseif state.phase=="firing" then
            if state.stage=="main" then
                log(key.." main callbacks="..tostring(state.events[arm.weapon] or 0))
                local special
                for _,p in ipairs(plans.byKey[key].slots) do if p.role=="special" then special=p.slot;break end end
                if special then
                    state.events={};state.stage="special";state.special=special
                    game.FireWeaponFromUnit({Weapon=special,Id=state.hero.ObjectId,Angle=0,AutoEquip=true})
                    state.at=now()+1.2
                else state.phase="next";state.at=now() end
            else
                log(key.." special callbacks="..tostring(state.events[state.special] or 0))
                state.phase="next";state.at=now()
            end
        elseif state.phase=="next" then
            local id=arms.id(key)
            game.RemoveTrait(state.hero,id)
            state.index=state.index+1;state.phase="equip";state.at=now()+0.5
        end
    end
    log("Armed for profile 4")
    local nextPoll=0
    return function()
        local t=now()
        if t<nextPoll then return end
        nextPoll=t+0.25
        local ok,why=pcall(tick)
        if not ok then
            log("Error: "..tostring(why))
            if state.phase~="waiting" and state.phase~="done" then
                local restored,err=pcall(restore)
                if not restored then log("Restore failed: "..tostring(err)) end
            end
            state.phase="done"
        end
    end
end
return M
