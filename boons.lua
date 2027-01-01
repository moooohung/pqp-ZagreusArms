local M = {}

local data = nil
local byTrait = {}
-- Tracks what we last wrote to engine properties so selling/replacing a boon restores plain.
local applied = {}
-- Holds vanilla changes hidden only while a Zagreus aspect is equipped, so switching aspects
-- without rebuilding SessionState.PropertyChangeList never loses them.
local suppressed = {}
local suppressedFor = nil

local function hero()
    return game.CurrentRun and game.CurrentRun.Hero and game.CurrentRun.Hero.ObjectId
end

local function activeArm(has)
    for id, arm in pairs(byTrait) do
        if has(id) then
            return arm
        end
    end
end

-- HeroHasTrait still answers yes for a boon being removed: the game re-applies property changes
-- before it updates its trait dictionary. Hero.Traits is already current by then.
local function traitCheck()
    local names = {}
    local unit = game.CurrentRun and game.CurrentRun.Hero
    for _, trait in pairs(unit and unit.Traits or {}) do
        names[trait.Name] = true
    end
    return function(name) return names[name] end
end

local function matchesReplace(entry, weaponName, propertyChange)
    local replaces = entry and entry.replaces
    if not replaces then return false end
    local wProp = propertyChange.WeaponProperty
    local pProp = propertyChange.ProjectileProperty
    local pName = propertyChange.ProjectileName
    for _, rep in ipairs(replaces) do
        if rep.weapon == weaponName then
            if wProp and not rep.proj and rep.prop == wProp then
                return true
            end
            if pProp and rep.prop == pProp then
                if rep.proj == "any" and not pName then
                    return true
                elseif rep.proj == pName then
                    return true
                end
            end
        end
    end
    return false
end

local function restoreSuppressed(list)
    if list ~= suppressedFor then
        suppressed = {}
        suppressedFor = list
        return
    end
    for _, item in ipairs(suppressed) do
        local bucket = item.kind == "weapon" and list.WeaponChanges or list.ProjectileChanges
        bucket[item.weapon] = bucket[item.weapon] or {}
        bucket[item.weapon][item.prop] = bucket[item.weapon][item.prop] or {}
        table.insert(bucket[item.weapon][item.prop], item.pc)
    end
    suppressed = {}
end

local function suppressForArm(list, arm)
    if not arm then return end
    local entries = data[arm.key]
    if not entries then return end
    local function sweep(kind, bucket)
        for weaponName, byProp in pairs(bucket or {}) do
            for prop, arr in pairs(byProp) do
                for i = #arr, 1, -1 do
                    local pc = arr[i]
                    if not pc.ZA_Boon then
                        local entry = entries[pc.ParentTraitName]
                        if entry and matchesReplace(entry, weaponName, pc) then
                            table.remove(arr, i)
                            suppressed[#suppressed + 1] = { kind = kind, weapon = weaponName, prop = prop, pc = pc }
                        end
                    end
                end
            end
        end
    end
    sweep("weapon", list.WeaponChanges)
    sweep("proj", list.ProjectileChanges)
end

local function stripInjected()
    local list = game.SessionState and game.SessionState.PropertyChangeList
    if not list then return end
    for _, byProp in pairs(list.WeaponChanges or {}) do
        for _, arr in pairs(byProp) do
            for i = #arr, 1, -1 do
                if arr[i].ZA_Boon then table.remove(arr, i) end
            end
        end
    end
    for _, byProp in pairs(list.ProjectileChanges or {}) do
        for _, arr in pairs(byProp) do
            for i = #arr, 1, -1 do
                if arr[i].ZA_Boon then table.remove(arr, i) end
            end
        end
    end
end

local function keyWeapon(w, prop) return "W|" .. w .. "|" .. prop end
local function keyProj(w, proj, prop) return "P|" .. w .. "|" .. proj .. "|" .. prop end

local function set(item, value)
    local id = hero()
    if not id then return end
    if item.kind == "weapon" then
        game.SetWeaponProperty({
            WeaponName = item.weapon,
            DestinationId = id,
            Property = item.prop,
            Value = value,
        })
    else
        game.SetProjectileProperty({
            WeaponName = item.weapon,
            ProjectileName = item.proj,
            DestinationId = id,
            Property = item.prop,
            Value = value,
        })
    end
end

local function injectActive(arm, weaponNames, has)
    local list = game.SessionState and game.SessionState.PropertyChangeList
    if not list then return end
    local entries = arm and data[arm.key]
    local want = {}
    if entries then
        list.WeaponChanges = list.WeaponChanges or {}
        list.ProjectileChanges = list.ProjectileChanges or {}
        for traitName, entry in pairs(entries) do
            if has(traitName) then
                for _, w in ipairs(entry.weapons or {}) do
                    local k = keyWeapon(w.weapon, w.prop)
                    want[k] = { kind = "weapon", weapon = w.weapon, prop = w.prop, plain = w.plain, value = w.value }
                    if not weaponNames or weaponNames[w.weapon] then
                        local byProp = list.WeaponChanges[w.weapon] or {}
                        list.WeaponChanges[w.weapon] = byProp
                        local arr = byProp[w.prop] or {}
                        byProp[w.prop] = arr
                        arr[#arr + 1] = {
                            WeaponName = w.weapon,
                            WeaponProperty = w.prop,
                            ChangeValue = w.value,
                            ChangeType = "Absolute",
                            ExcludeLinked = true,
                            ParentTraitName = traitName,
                            ZA_Boon = true,
                        }
                    end
                end
                for _, p in ipairs(entry.projectiles or {}) do
                    local k = keyProj(p.weapon, p.proj, p.prop)
                    want[k] = { kind = "proj", weapon = p.weapon, proj = p.proj, prop = p.prop, plain = p.plain, value = p.value }
                    if not weaponNames or weaponNames[p.weapon] then
                        local byProp = list.ProjectileChanges[p.weapon] or {}
                        list.ProjectileChanges[p.weapon] = byProp
                        local arr = byProp[p.prop] or {}
                        byProp[p.prop] = arr
                        arr[#arr + 1] = {
                            WeaponName = p.weapon,
                            ProjectileName = p.proj,
                            ProjectileProperty = p.prop,
                            ChangeValue = p.value,
                            ChangeType = "Absolute",
                            ExcludeLinked = true,
                            ParentTraitName = traitName,
                            ZA_Boon = true,
                        }
                    end
                end
            end
        end
    end
    -- The game refreshes only the boon's own slot, which leaves out our extra weapons.
    if arm then
        for k, prev in pairs(applied) do
            if not want[k] then set(prev, prev.plain) end
        end
        for k, item in pairs(want) do
            if weaponNames and not weaponNames[item.weapon] and (not applied[k] or applied[k].value ~= item.value) then
                set(item, item.value)
            end
        end
    end
    applied = want
end

-- Returns the boon variant of a spear spin animation name when an Attack boon is active,
-- or the plain animation name otherwise.
function M.spinAnim(name)
    if not name or not data then return name end
    local arm = activeArm(game.HeroHasTrait)
    if not arm or arm.key ~= "Spear" then return name end
    local entries = data[arm.key]
    if not entries then return name end
    for traitName, entry in pairs(entries) do
        if entry.spin and entry.spin[name] and game.HeroHasTrait(traitName) then
            return entry.spin[name]
        end
    end
    return name
end

function M.load(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local chunk = assert(load(file:read("*a"), "=boons_data.lua", "t", {}))
    file:close()
    return chunk()
end

function M.register(arms, boonsData, mod)
    data = boonsData
    applied = {}
    suppressed = {}
    suppressedFor = nil
    if not data then return end
    for _, arm in ipairs(arms) do
        byTrait["Zagreus" .. arm.key .. "Aspect"] = arm
    end
    local wrap = modutil.mod.Path.Wrap
    wrap("OrderAndApplyPropertyChanges", function(base, weaponNames)
        local list = game.SessionState and game.SessionState.PropertyChangeList
        local has = traitCheck()
        local arm = activeArm(has)
        if list then
            restoreSuppressed(list)
            stripInjected()
            suppressForArm(list, arm)
        end
        injectActive(arm, weaponNames, has)
        return base(weaponNames)
    end, mod)
    wrap("RemoveTraitPropertyChange", function(base, traitName, propertyChange, weaponName)
        local list = game.SessionState and game.SessionState.PropertyChangeList
        if list and list == suppressedFor and propertyChange then
            local w = weaponName or propertyChange.WeaponName
            local kind = propertyChange.WeaponProperty and "weapon" or (propertyChange.ProjectileProperty and "proj" or nil)
            local prop = propertyChange.WeaponProperty or propertyChange.ProjectileProperty
            for i = #suppressed, 1, -1 do
                local item = suppressed[i]
                if item.pc.ParentTraitName == traitName
                    and (not w or item.weapon == w)
                    and (not kind or item.kind == kind)
                    and (not prop or item.prop == prop) then
                    table.remove(suppressed, i)
                end
            end
        end
        return base(traitName, propertyChange, weaponName)
    end, mod)
    wrap("CreateProjectileFromUnit", function(base, args)
        local arm = activeArm(game.HeroHasTrait)
        if arm and args and args.WeaponName and args.Name then
            local entries = data[arm.key]
            if entries then
                local dp, tp
                for traitName, entry in pairs(entries) do
                    if game.HeroHasTrait(traitName) then
                        for _, p in ipairs(entry.projectiles or {}) do
                            if p.weapon == args.WeaponName and p.proj == args.Name then
                                if game.ProjectileThingPropertyNames and game.ProjectileThingPropertyNames[p.prop] then
                                    tp = tp or (args.ThingProperties and game.ShallowCopyTable(args.ThingProperties) or {})
                                    if tp[p.prop] == nil then tp[p.prop] = p.value end
                                else
                                    dp = dp or (args.DataProperties and game.ShallowCopyTable(args.DataProperties) or {})
                                    if dp[p.prop] == nil then dp[p.prop] = p.value end
                                end
                            end
                        end
                    end
                end
                if dp then args.DataProperties = dp end
                if tp then args.ThingProperties = tp end
            end
        end
        return base(args)
    end, mod)
end

return M
