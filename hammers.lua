local M={}

M.HOST={Sword="WeaponDagger",Spear="WeaponStaffSwing",Shield="WeaponAxe",Bow="WeaponTorch",Fist="WeaponSuit",Gun="WeaponLob"}
local PARENT={Sword="DaggerHammerTrait",Spear="StaffHammerTrait",Shield="AxeHammerTrait",Bow="TorchHammerTrait",
    Fist="SuitHammerTrait",Gun="LobHammerTrait"}
-- Extra weapons that belong to the Special; aspects.lua links every extra to the Attack.
local SPECIAL_EXTRAS={WeaponStaffBall={"ZA_SpearWeaponThrowReturn","ZA_SpearRushWeapon","ZA_SpearRush"},
    WeaponSuitRanged={"ZA_FistWeaponSpecialDash"}}

local function add(list,value)
    for _,v in ipairs(list) do if v==value then return end end
    list[#list+1]=value
end

-- Property changes. The game expands the plural tables into one Absolute change per entry.
local function plural(kind)
    return function(weapons,values,reports)
        values.ReportValues=reports
        return {WeaponNames=weapons,ExcludeLinked=true,[kind]=values}
    end
end
local weapon,projectile=plural("WeaponProperties"),plural("ProjectileProperties")
-- A projectile that spawns another of its own must be named, or both take the change.
local function named(name,change) change.ProjectileName=name return change end
local function change(kind,how)
    return function(weapons,property,value,report)
        return {WeaponNames=weapons,ExcludeLinked=true,[kind]=property,ChangeValue=value,ChangeType=how,
            ReportValues=report and {[report]="ChangeValue"}}
    end
end
local weaponTimes,weaponPlus=change("WeaponProperty","Multiply"),change("WeaponProperty","Add")
local projectileTimes,projectilePlus=change("ProjectileProperty","Multiply"),change("ProjectileProperty","Add")
local function effect(weapons,name,property,value,how)
    return {WeaponNames=weapons,ExcludeLinked=true,EffectName=name,EffectProperty=property,ChangeValue=value,
        ChangeType=how or "Absolute"}
end
local function percent(key,as) return {Key=key,ExtractAs=as or "DamageIncrease",Format="PercentDelta"} end
local function less(key,as) return {Key=key,ExtractAs=as,Format="NegativePercentDelta"} end
local function plain(key,as) return {Key=key,ExtractAs=as or "DamageValue"} end
local function damage(weapons,key,value,more)
    local out={ValidWeapons=weapons,ExcludeLinked=true,[key]=value,ReportValues={ReportedDamage=key}}
    for k,v in pairs(more or {}) do out[k]=v end
    return out
end

local SWORD={"WeaponDagger","WeaponDagger2","WeaponDaggerMultiStab","ZA_SwordOmega"}
local SWORD_ALL={"WeaponDagger","WeaponDagger2","WeaponDaggerMultiStab","ZA_SwordOmega","WeaponDaggerDash","WeaponDaggerThrow"}
local PARRY={"WeaponDaggerThrow"}
local JABS={"WeaponStaffSwing","WeaponStaffSwing2","WeaponStaffSwing3"}
local THRUSTS={"WeaponStaffSwing","WeaponStaffSwing2","WeaponStaffSwing3","WeaponStaffDash"}
local SPIN,THROW={"WeaponStaffSwing5"},{"WeaponStaffBall"}
-- The recall is a projectile without a weapon, so these are matched by projectile.
local SPEARS={"ZA_SpearWeaponThrow","ZA_SpearOmegaThrow","ZA_SpearWeaponThrowReturn","ZA_SpearRushWeapon"}
local RUSH,SHIELD_THROW={"WeaponAxeSpin"},{"WeaponAxeSpecial"}
local BOW,VOLLEY={"WeaponTorch","ZA_BowWeaponDash"},{"WeaponTorchSpecial"}
local FISTS={"WeaponSuit","WeaponSuit2","WeaponSuitDouble","ZA_FistWeapon4","ZA_FistWeapon5"}
local FIST_HITS={"WeaponSuit","WeaponSuit2","WeaponSuitDouble","ZA_FistWeapon4","ZA_FistWeapon5","ZA_FistOmega"}
local FISTS_DASH={"WeaponSuit","WeaponSuit2","WeaponSuitDouble","ZA_FistWeapon4","ZA_FistWeapon5","WeaponSuitDash"}
local UPPERCUT,UPPERCUTS={"WeaponSuitRanged"},{"WeaponSuitRanged","ZA_FistWeaponSpecialDash"}
local GUN,GRENADE={"WeaponLob","ZA_GunWeaponDash"},{"WeaponLobSpecial"}
local GUN_HITS={"WeaponLob","ZA_GunWeaponDash","ZA_GunOmega"}
local BOMB="ZA_GunGrenadeToss"

-- Values are those of Hades I's own hammers; `excludes` is its mutual exclusion.
M.HAMMERS={
    Sword={
        {id="ZA_SwordTwoComboTrait",icon="Hammer_Daggers_32",
            excludes={"ZA_SwordHeavySecondStrikeTrait","ZA_SwordCriticalTrait"},
            PropertyChanges={
                weapon({"WeaponDagger2"},{SwapOnFire="WeaponDagger"}),
                weaponTimes({"WeaponDagger","WeaponDagger2"},"ChargeTime",0.8),
                weapon({"WeaponDagger","WeaponDagger2"},{AllowExternalForceRelease=false,ForceReleaseOnSwap=false}),
                projectile({"WeaponDagger","WeaponDagger2"},{Damage=25},{ReportedDamage="Damage"}),
                effect({"WeaponDagger"},"ZA_SwordDisableCancelableAndLockTrigger","RequestTriggerLock",true),
                effect({"WeaponDagger"},"ZA_SwordDisableCancelableAndLockTrigger","Cancelable",false),
                effect({"WeaponDagger2"},"ZA_SwordDisableCancelableAndLockTrigger2","RequestTriggerLock",true),
                effect({"WeaponDagger2"},"ZA_SwordDisableCancelableAndLockTrigger2","Cancelable",false),
            },ExtractValues={plain("ReportedDamage")}},
        {id="ZA_SwordSecondaryAreaDamageTrait",icon="Hammer_Daggers_29",
            AddOutgoingDamageModifiers=damage(PARRY,"ValidWeaponMultiplier",1.2),
            PropertyChanges={projectileTimes(PARRY,"DamageRadius",1.2,"ReportedArea")},
            ExtractValues={percent("ReportedDamage"),percent("ReportedArea","AreaIncrease")}},
        {id="ZA_SwordHeavySecondStrikeTrait",icon="Hammer_Daggers_27",
            excludes={"ZA_SwordTwoComboTrait","ZA_SwordCriticalTrait"},
            SetupFunction={Name="PermanentSwitchWeapon",Args="WeaponDagger2",RunOnce=true},ReplaceMeleeWeapon="WeaponDagger2",
            PropertyChanges={
                projectile({"WeaponDagger2"},{Damage=90},{ReportedDamage="Damage"}),
                projectilePlus({"WeaponDagger2"},"ImpactVelocity",1300),
                weapon({"WeaponDaggerDash"},{SwapOnFire="WeaponDagger2"}),
                weapon({"WeaponDagger2"},{ControlWindow=0,SwapOnFire="null",LockTrigger=true,LockTriggerForCharge=false,
                    CancelChargeOnRelease=true,Cooldown=0.32}),
                weaponTimes({"WeaponDagger2"},"ChargeTime",1.56),
                weapon(PARRY,{AddControlOnFire="null",RemoveControlOnFire="null"}),
            },ExtractValues={plain("ReportedDamage")}},
        {id="ZA_SwordSecondaryDoubleAttackTrait",icon="Hammer_Daggers_33",
            PropertyChanges={
                weapon(PARRY,{NumProjectiles=2,ProjectileInterval=0.2},{ReportedHits="NumProjectiles"}),
                projectile(PARRY,{ImpactVelocity=0}),
            },ExtractValues={plain("ReportedHits","Hits")}},
        {id="ZA_SwordHealthBufferDamageTrait",icon="Hammer_Daggers_30",
            AddOutgoingDamageModifiers=damage(SWORD_ALL,"HealthBufferDamageMultiplier",4),
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_SwordDoubleDashAttackTrait",icon="Hammer_Daggers_41",
            AddOutgoingDamageModifiers=damage({"WeaponDaggerDash"},"ValidWeaponMultiplier",1.2),
            PropertyChanges={weapon({"WeaponDaggerDash"},{NumProjectiles=2,ProjectileInterval=0.1},{ReportedHits="NumProjectiles"})},
            ExtractValues={percent("ReportedDamage"),plain("ReportedHits","Hits")}},
        {id="ZA_SwordCriticalTrait",icon="Hammer_Daggers_31",
            excludes={"ZA_SwordTwoComboTrait","ZA_SwordHeavySecondStrikeTrait"},
            AddOutgoingDamageModifiers=damage({"WeaponDaggerMultiStab"},"ValidWeaponMultiplier",3),
            AddOutgoingCritModifiers={ValidWeapons={"WeaponDaggerMultiStab"},ExcludeLinked=true,Chance=0.4,
                ReportValues={ReportedCrit="Chance"}},
            ExtractValues={percent("ReportedDamage"),{Key="ReportedCrit",ExtractAs="CritChance",Format="Percent"}}},
        {id="ZA_SwordBackstabTrait",icon="Hammer_Daggers_28",
            AddOutgoingDamageModifiers=damage(SWORD,"HitVulnerabilityMultiplier",3),
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_SwordCursedLifeStealTrait",icon="Hammer_Daggers_37",minMaxHealth=10,MaxHealthMultiplier=0.4,
            AddOutgoingLifestealModifiers={ValidWeapons=SWORD,ExcludeLinked=true,ValidMultiplier=0.05,MinLifesteal=2,
                MaxLifesteal=2,ReportValues={ReportedHeal="MinLifesteal"}},
            ExtractValues={plain("ReportedHeal","HealAmount"),less("MaxHealthMultiplier","HealthPenalty")}},
        {id="ZA_SwordGoldDamageTrait",icon="Hammer_Daggers_36",
            AddOutgoingDamageModifiers={ValidWeapons=SWORD_ALL,ExcludeLinked=true,ZA_GoldMultiplier=0.05,
                ReportValues={ReportedGold="ZA_GoldMultiplier"}},
            ExtractValues={{Key="ReportedGold",ExtractAs="GoldPercent",Format="Percent"}}},
    },
    Spear={
        {id="ZA_SpearReachAttack",icon="Hammer_Staff_34",
            AddOutgoingDamageModifiers=damage(THRUSTS,"DistanceMultiplier",1.4,{DistanceThreshold=475}),
            PropertyChanges={projectileTimes(JABS,"Range",1.4),weaponTimes(JABS,"AutoLockRange",1.4)},
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_SpearAutoAttack",icon="Hammer_Staff_27",
            excludes={"ZA_SpearSpinDamageRadius","ZA_SpearSpinChargeLevelTime"},
            PropertyChanges={
                weapon(THRUSTS,{FullyAutomatic=true,AddOnFire="null",AllowExternalForceRelease=false}),
                weaponTimes(THRUSTS,"ChargeTime",0.42),
                effect(THRUSTS,"ZA_SpearDisable","Duration",0.34,"Multiply"),
                effect(THRUSTS,"ZA_SpearDisableCancelableAndLockTrigger","Duration",0.34,"Multiply"),
                effect(THRUSTS,"ZA_SpearDisableCancelableAndLockRotation","Duration",0.34,"Multiply"),
                weapon(SPIN,{Enabled=false}),
            }},
        {id="ZA_SpearThrowExplode",icon="Hammer_Staff_30",excludes={"ZA_SpearThrowCritical","ZA_SpearThrowBounce"},
            PropertyChanges={
                projectile(THROW,{Damage=50,SpawnOnDeath="null",DamageRadius=450,DamageRadiusScaleX=0.9,DamageRadiusScaleY=0.5,
                    UseVulnerability=false,UseRadialImpact=true,DetonateFx="RadialNovaPentagramCharged",
                    DetonateSound="/SFX/Player Sounds/StaffRangedDetonateLarge"},{ReportedDamage="Damage"}),
                weapon(THROW,{SwapOnFire="null",AddControlOnFire="null",RemoveControlOnFire="null",RemoveControlOnFire2="null",
                    RemoveControlOnFire3="null",RemoveControlOnFire4="null",ReloadTime=0.4}),
            },ExtractValues={plain("ReportedDamage")}},
        {id="ZA_SpearThrowBounce",icon="Hammer_Staff_33",excludes={"ZA_SpearThrowExplode"},
            AddOutgoingDamageModifiers=damage(THROW,"JumpMultiplier",0.3),
            PropertyChanges={projectile(THROW,{NumJumps=7,JumpRange=750,JumpType="UNIT_PREFERENCE",NoJumpTargetRandomSpread=0,
                AllowRepeatedJumpHit=false},{ReportedBounces="NumJumps"})},
            ExtractValues={plain("ReportedBounces","Bounces"),{Key="ReportedDamage",ExtractAs="DamageIncrease",Format="Percent"}}},
        {id="ZA_SpearThrowPenetrate",icon="Hammer_Staff_35",
            AddOutgoingDamageModifiers={ValidProjectiles=SPEARS,HealthBufferDamageMultiplier=5,
                ReportValues={ReportedDamage="HealthBufferDamageMultiplier"}},
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_SpearThrowCritical",icon="Hammer_Staff_32",excludes={"ZA_SpearThrowExplode"},
            AddOutgoingDamageModifiers={ValidProjectiles=SPEARS,ValidWeaponMultiplier=1.5,
                ReportValues={ReportedDamage="ValidWeaponMultiplier"}},
            AddOutgoingCritModifiers={ValidProjectiles={"ZA_SpearWeaponThrowReturn","ZA_SpearRushWeapon"},Chance=0.5,
                ReportValues={ReportedCrit="Chance"}},
            ExtractValues={percent("ReportedDamage"),{Key="ReportedCrit",ExtractAs="CritChance",Format="Percent"}}},
        {id="ZA_SpearSpinDamageRadius",icon="Hammer_Staff_37",excludes={"ZA_SpearAutoAttack"},
            AddOutgoingDamageModifiers=damage(SPIN,"ValidWeaponMultiplier",2.25),
            PropertyChanges={
                named("ZA_SpearWeaponSpin",projectileTimes(SPIN,"DamageRadius",1.3,"ReportedArea")),
                named("ZA_SpearWeaponSpin2",projectileTimes(SPIN,"DamageRadius",1.3)),
                named("ZA_SpearWeaponSpin3",projectileTimes(SPIN,"DamageRadius",1.3)),
            },ExtractValues={percent("ReportedDamage"),percent("ReportedArea","AreaIncrease")}},
        -- Hades I halves the recovery; its charge is a chain of weapons, here the stages of one.
        {id="ZA_SpearSpinChargeLevelTime",icon="Hammer_Staff_36",excludes={"ZA_SpearAutoAttack"},
            WeaponSpeedMultiplier={WeaponNames=SPIN,ExcludeLinked=true,Value=0.5,ReportValues={ReportedSpeed="Value"}},
            PropertyChanges={
                weaponTimes(SPIN,"ChargeTime",0.5),
                effect(SPIN,"ZA_SpearSpinDisable","Duration",0.5,"Multiply"),
                effect(SPIN,"ZA_SpearSpinDisableCancelable","Duration",0.25,"Multiply"),
            },ExtractValues={less("ReportedSpeed","SpeedIncrease")}},
        {id="ZA_SpearDashMultiStrike",icon="Hammer_Staff_28",
            PropertyChanges={
                weapon({"WeaponStaffDash"},{NumProjectiles=3,ProjectileInterval=0.08},{ReportedHits="NumProjectiles"}),
                weaponTimes({"WeaponBlink"},"WeaponRange",0.75,"ReportedPenalty"),
            },ExtractValues={plain("ReportedHits","Hits"),less("ReportedPenalty","RangePenalty")}},
        -- The hold for more damage ends well before the one for the Omega, here and in the others like it.
        {id="ZA_SpearThrowElectiveCharge",icon="Hammer_Staff_31",
            WeaponSpeedMultiplier={WeaponNames=THROW,ExcludeLinked=true,Value=1.25},
            PropertyChanges={
                weapon(THROW,{FireOnRelease=true,FullyAutomatic=true,LockTriggerForCharge=false,MinChargeToFire=0,
                    RemoveControlOnCharge="WeaponStaffSwing5",AutoLockRange=880,ChargeRangeMultiplier=3.34,ChargeDamageMultiplier=3,
                    AllowExternalForceRelease=false,AllowExternalForceReleaseIfAnyCharged=true},
                    {ReportedDamage="ChargeDamageMultiplier"}),
                weaponPlus(THROW,"ChargeTime",0.24),
                projectileTimes(THROW,"Range",0.31),
            },ExtractValues={percent("ReportedDamage")}},
        {id="ZA_SpearAttackPhalanxTrait",icon="Hammer_Staff_38",
            PropertyChanges={
                weapon(JABS,{NumProjectiles=3,ProjectileOffsetStart="CENTER"},{ReportedHits="NumProjectiles"}),
                projectile(JABS,{ImmunityDuration=0.05}),
                weapon({"WeaponStaffSwing"},{ProjectileSpacing=135,ProjectileAngleOffset=0.1}),
                weapon({"WeaponStaffSwing2"},{ProjectileSpacing=165,ProjectileAngleOffset=0.2}),
                weapon({"WeaponStaffSwing3"},{ProjectileSpacing=195,ProjectileAngleOffset=0.4}),
            },ExtractValues={plain("ReportedHits","Hits")}},
    },
    Shield={
        {id="ZA_ShieldDashAOETrait",icon="Hammer_Axe_32",
            AddOutgoingDamageModifiers=damage({"WeaponAxeDash"},"ValidWeaponMultiplier",1.5),
            PropertyChanges={
                weapon({"WeaponAxeDash"},{NumProjectiles=3,ProjectileInterval=0,ProjectileAngleOffset=0.723599,ProjectileOffset=100}),
                projectile({"WeaponAxeDash"},{ImmunityDuration=0.1}),
                effect({"WeaponAxeDash"},"ZA_ShieldDashReflect","AngleCoverage",0),
            },ExtractValues={percent("ReportedDamage")}},
        {id="ZA_ShieldRushProjectileTrait",icon="Hammer_Axe_35",
            PropertyChanges={
                weapon(RUSH,{SelfVelocity=0,ChargeRangeMultiplier=5,ChargeDamageMultiplier=0}),
                projectile(RUSH,{AttachToOwner=false,Speed=6000,IgnoreCoverageAngles=true,Range=175,CheckObstacleImpact=true,
                    NumPenetrations=0,ObstacleCollisionCheck="PolygonContainsPoint",Damage=80},{ReportedDamage="Damage"}),
                effect(RUSH,"ZA_ShieldFireSelfInvulnerable","Active",false),
                effect(RUSH,"ZA_ShieldFireDisableAttack","Active",false),
                effect(RUSH,"ZA_ShieldFireDisableMove","Active",false),
            },ExtractValues={plain("ReportedDamage")}},
        {id="ZA_ShieldThrowFastTrait",icon="Hammer_Axe_30",
            PropertyChanges={
                named("ZA_ShieldThrow",projectilePlus(SHIELD_THROW,"NumJumps",4,"ReportedBounces")),
                named("ZA_ShieldThrow",projectileTimes(SHIELD_THROW,"Speed",1.2)),
            },ExtractValues={plain("ReportedBounces","Bounces")}},
        {id="ZA_ShieldThrowCatchExplode",icon="Hammer_Axe_39",
            PropertyChanges={
                named("ZA_ShieldThrow",projectile(SHIELD_THROW,{SpawnCount=1})),
                named("ZA_ShieldCatchBlast",projectile(SHIELD_THROW,{Damage=50},{ReportedDamage="Damage"})),
            },ExtractValues={plain("ReportedDamage")}},
        {id="ZA_ShieldChargeHealthBufferTrait",icon="Hammer_Axe_27",
            AddOutgoingDamageModifiers=damage(RUSH,"HealthBufferDamageMultiplier",5),
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_ShieldChargeSpeedTrait",icon="Hammer_Axe_37",
            PropertyChanges={weaponTimes(RUSH,"ChargeTime",0.5,"ReportedSpeed")},
            ExtractValues={less("ReportedSpeed","SpeedIncrease")}},
        {id="ZA_ShieldBashDamageTrait",icon="Hammer_Axe_28",
            PropertyChanges={
                projectile({"WeaponAxe"},{ImpactVelocity=0}),
                weapon({"WeaponAxe"},{NumProjectiles=2,ProjectileInterval=0.1},{ReportedHits="NumProjectiles"}),
            },ExtractValues={plain("ReportedHits","Hits")}},
        {id="ZA_ShieldPerfectRushTrait",icon="Hammer_Axe_36",
            AddOutgoingDamageModifiers=damage(RUSH,"PerfectChargeMultiplier",6),
            PropertyChanges={weapon(RUSH,{PerfectChargeWindowDuration=0.2,PerfectChargeVelocityMultiplier=1})},
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_ShieldThrowElectiveCharge",icon="Hammer_Axe_34",
            WeaponSpeedMultiplier={WeaponNames=SHIELD_THROW,ExcludeLinked=true,Value=1.5},
            PropertyChanges={
                weapon(SHIELD_THROW,{FireOnRelease=true,FullyAutomatic=true,ShowFreeAimLine=false,LockTriggerForCharge=false,
                    ChargeTime=0.6,MinChargeToFire=0.04,PerfectChargeWindowDuration=0,ChargeDamageMultiplier=3},
                    {ReportedDamage="ChargeDamageMultiplier"}),
                named("ZA_ShieldThrow",projectile(SHIELD_THROW,{StartDelay=0.12})),
            },ExtractValues={percent("ReportedDamage")}},
    },
    Bow={
        {id="ZA_BowDoubleShotTrait",icon="Hammer_Torch_38",excludes={"ZA_BowTripleShotTrait","ZA_BowLongRangeDamageTrait"},
            PropertyChanges={
                weapon(BOW,{NumProjectiles=2,ProjectileInterval=0,ProjectileSpacing=12,ProjectileOffsetStart="CENTER"},
                    {ReportedCount="NumProjectiles"}),
                projectileTimes(BOW,"Range",0.65,"ReportedRange"),
            },ExtractValues={plain("ReportedCount","Projectiles"),less("ReportedRange","RangePenalty")}},
        {id="ZA_BowLongRangeDamageTrait",icon="Hammer_Torch_31",excludes={"ZA_BowDoubleShotTrait","ZA_BowCloseAttackTrait"},
            AddOutgoingDamageModifiers=damage(BOW,"DistanceMultiplier",3,{DistanceThreshold=675}),
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_BowSlowChargeDamageTrait",icon="Hammer_Torch_29",excludes={"ZA_BowTapFireTrait","ZA_BowChainShotTrait"},
            AddOutgoingDamageModifiers=damage(BOW,"ValidWeaponMultiplier",4),
            WeaponSpeedMultiplier={WeaponNames={"WeaponTorch"},ExcludeLinked=true,Value=1.6},
            PropertyChanges={
                weaponTimes(BOW,"ChargeTime",2,"ReportedSlow"),
                weaponTimes(BOW,"MinChargeToFire",0.5),
                projectile(BOW,{DamageRadius=350,DamageRadiusScaleX=0.9,DamageRadiusScaleY=0.5,
                    DetonateFx="RadialNovaPentagramCharged",DetonateSound="/SFX/Player Sounds/StaffRangedDetonateLarge"}),
            },ExtractValues={percent("ReportedDamage"),percent("ReportedSlow","ChargePenalty")}},
        {id="ZA_BowTapFireTrait",icon="Hammer_Torch_27",excludes={"ZA_BowPowerShotTrait","ZA_BowSlowChargeDamageTrait"},
            PropertyChanges={
                weapon(BOW,{LockTriggerForCharge=true,FireOnRelease=false,FullyAutomatic=true,ForceReleaseOnFire=false,
                    AllowExternalForceRelease=false,ForceReleaseWeaponOnFire="null",ShowFreeAimLine=false,MinChargeToFire=1,
                    ReloadTime=0.25,PerfectChargeWindowDuration=0}),
                weaponTimes(BOW,"ChargeTime",0.333333),
                weapon({"WeaponTorch"},{ClipSize=3}),
                effect({"WeaponTorch"},"ZA_BowWeaponDisableCancelable","Cancelable",false),
            }},
        {id="ZA_BowPenetrationTrait",icon="Hammer_Torch_35",
            AddOutgoingDamageModifiers=damage(VOLLEY,"HealthBufferDamageMultiplier",5),
            PropertyChanges={projectile(VOLLEY,{UnlimitedUnitPenetration=true,IgnoreCoverageAngles=true})},
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_BowPowerShotTrait",icon="Hammer_Torch_28",excludes={"ZA_BowTapFireTrait"},
            AddOutgoingDamageModifiers=damage(BOW,"PerfectChargeMultiplier",2.5),
            PropertyChanges={weaponTimes(BOW,"PerfectChargeWindowDuration",1.6,"ReportedWindow")},
            ExtractValues={percent("ReportedDamage"),percent("ReportedWindow","WindowIncrease")}},
        {id="ZA_BowSecondaryBarrageTrait",icon="Hammer_Torch_30",excludes={"ZA_BowSecondaryFocusedFireTrait"},
            PropertyChanges={
                weaponPlus(VOLLEY,"NumProjectiles",4,"ReportedCount"),
                weaponTimes(VOLLEY,"ProjectileAngleOffset",0.9),
            },ExtractValues={plain("ReportedCount","Projectiles")}},
        {id="ZA_BowTripleShotTrait",icon="Hammer_Torch_36",excludes={"ZA_BowDoubleShotTrait"},
            PropertyChanges={weapon(BOW,{NumProjectiles=3,ProjectileInterval=0.03,ProjectileSpacing=0,ProjectileAngleOffset=0.7},
                {ReportedCount="NumProjectiles"})},
            ExtractValues={plain("ReportedCount","Projectiles")}},
        {id="ZA_BowSecondaryFocusedFireTrait",icon="Hammer_Torch_34",excludes={"ZA_BowSecondaryBarrageTrait"},
            WeaponSpeedMultiplier={WeaponNames=VOLLEY,ExcludeLinked=true,Value=1.45},
            PropertyChanges={
                weapon(VOLLEY,{FireOnRelease=true,LockTriggerForCharge=false,FullyAutomatic=true,ShowFreeAimLine=true,ChargeTime=0.6,
                    MinChargeToFire=0.05,ChargeRangeMultiplier=2,ChargeDamageMultiplier=3.5,ProjectileAngleOffset=0.12,
                    AllowExternalForceRelease=false,AllowExternalForceReleaseIfAnyCharged=true},
                    {ReportedDamage="ChargeDamageMultiplier"}),
                projectileTimes(VOLLEY,"Range",0.5),
            },ExtractValues={percent("ReportedDamage")}},
        {id="ZA_BowChainShotTrait",icon="Hammer_Torch_33",excludes={"ZA_BowSlowChargeDamageTrait"},
            AddOutgoingDamageModifiers=damage(BOW,"JumpMultiplier",0.15),
            PropertyChanges={projectile(BOW,{NumJumps=3,JumpRange=525,JumpType="UNIT_PREFERENCE",AllowRepeatedJumpHit=false,
                UnlimitedUnitPenetration=false},{ReportedBounces="NumJumps"})},
            ExtractValues={plain("ReportedBounces","Bounces"),{Key="ReportedDamage",ExtractAs="DamageIncrease",Format="Percent"}}},
        {id="ZA_BowCloseAttackTrait",icon="Hammer_Torch_32",excludes={"ZA_BowLongRangeDamageTrait"},
            AddOutgoingDamageModifiers=damage(BOW,"ProximityMultiplier",2.5,{ProximityThreshold=330}),
            ExtractValues={percent("ReportedDamage")}},
    },
    Fist={
        {id="ZA_FistReachAttackTrait",icon="Hammer_Suit_07",
            AddOutgoingDamageModifiers=damage(FIST_HITS,"ValidWeaponMultiplier",1.1),
            PropertyChanges={
                projectile(FISTS,{AttachToOwner=false,RequireHitCenter=false,Range=650,Speed=4000,Acceleration=-24000}),
                weapon(FISTS,{AutoLockRange=650}),
            },ExtractValues={percent("ReportedDamage")}},
        {id="ZA_FistDashAttackHealthBufferTrait",icon="Hammer_Suit_04",
            AddOutgoingDamageModifiers=damage({"WeaponSuitDash"},"HealthBufferDamageMultiplier",10),
            PropertyChanges={projectile({"WeaponSuitDash"},{IgnoreCoverageAngles=true})},
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_FistDoubleDashSpecialTrait",icon="Hammer_Suit_10",excludes={"ZA_FistSpecialFireballTrait"},
            AddOutgoingDamageModifiers=damage({"ZA_FistWeaponSpecialDash"},"ValidWeaponMultiplier",2),
            PropertyChanges={projectile({"ZA_FistWeaponSpecialDash"},{Fuse=0.04,DamageRadius=450,DamageRadiusScaleX=0.9,
                DamageRadiusScaleY=0.5,DetonateFx="SuitRocketExplosion",DetonateSound="/SFX/Player Sounds/MelSkullsAttackExplode"})},
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_FistChargeSpecialTrait",icon="Hammer_Suit_08",excludes={"ZA_FistSpecialFireballTrait"},
            WeaponSpeedMultiplier={WeaponNames=UPPERCUT,ExcludeLinked=true,Value=1.6},
            PropertyChanges={weapon(UPPERCUT,{FireOnRelease=true,FullyAutomatic=true,LockTriggerForCharge=false,ChargeTime=0.4,
                MinChargeToFire=0,ChargeDamageMultiplier=2,ChargeVelocityMultiplier=3,SelfVelocity=400,SelfVelocityCap=1000,
                AllowExternalForceRelease=false,AllowExternalForceReleaseIfAnyCharged=true,ShowFreeAimLine=true},
                {ReportedDamage="ChargeDamageMultiplier"})},
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_FistConsecutiveAttackTrait",icon="Hammer_Suit_05",
            PropertyChanges={
                projectile(FISTS_DASH,{ConsecutiveHitWindow=0.18,DamagePerConsecutiveHit=5},{ReportedBonus="DamagePerConsecutiveHit"}),
                {TraitName="ZA_FistHeavyAttackTrait",WeaponNames=FISTS_DASH,ExcludeLinked=true,
                    ProjectileProperty="ConsecutiveHitWindow",ChangeValue=0.35,ChangeType="Absolute"},
            },ExtractValues={plain("ReportedBonus","DamageBonus")}},
        {id="ZA_FistSpecialFireballTrait",icon="Hammer_Suit_12",
            excludes={"ZA_FistChargeSpecialTrait","ZA_FistDoubleDashSpecialTrait"},
            WeaponSpeedMultiplier={WeaponNames=UPPERCUT,ExcludeLinked=true,Value=1.8},
            AddOutgoingDamageModifiers={ValidWeapons=UPPERCUT,ExcludeLinked=true,PerfectChargeMultiplier=1.5,
                ReportValues={ReportedPerfect="PerfectChargeMultiplier"}},
            PropertyChanges={
                projectile(UPPERCUT,{AttachToOwner=false,Fuse=8,Speed=600,Range=100,Acceleration=2450,
                    ObstacleCollisionCheck="PolygonContainsPoint",UnitCollisionCheck="Polygon",Scale=0.35,UnlimitedUnitPenetration=false,
                    ProjectileDefenseRadius=100,ProjectileDefenseAngle=0,DamageRadius=180,RequireHitCenter=false,UseRadialImpact=false,
                    NumPenetrations=0,ImpactLineOfSightFromOwner=false,Damage=50,Graphic="SuitRocket",DissipateFx="null",
                    DetonateFx="SuitRocketExplosion",DetonateSound="/SFX/Player Sounds/MelSkullsAttackExplode"},
                    {ReportedDamage="Damage"}),
                weapon(UPPERCUT,{FireOnRelease=true,BarrelLength=50,AutoLock=true,AutoLockRange=1110,AutoLockArcDistance=math.rad(120),
                    FullyAutomatic=true,LockTriggerForCharge=false,BlockMoveInput=true,ChargeTime=0.5,MinChargeToFire=0,NumProjectiles=1,
                    PerfectChargeWindowDuration=0.15,PerfectChargeSpeedMultiplier=2,ChargeRangeMultiplier=9,SelfVelocity=0,
                    SelfVelocityCap=0}),
            },ExtractValues={plain("ReportedDamage"),percent("ReportedPerfect","PerfectIncrease")}},
        {id="ZA_FistHeavyAttackTrait",icon="Hammer_Suit_06",
            PropertyChanges={
                projectile(FISTS,{Damage=40},{ReportedDamage="Damage"}),
                weaponTimes({"WeaponSuit","WeaponSuit2"},"ChargeTime",1.05),
                weaponTimes({"WeaponSuitDouble"},"ChargeTime",1.6),
                weapon({"WeaponSuitDouble"},{SwapOnFire="null"}),
            },ExtractValues={plain("ReportedDamage")}},
        {id="ZA_FistAttackDefenseTrait",icon="Hammer_Suit_13",ZA_DamageTaken=0.7,
            OnWeaponFiredFunctions={ValidWeapons={"WeaponSuit","WeaponSuit2","WeaponSuitDouble","ZA_FistWeapon4","ZA_FistWeapon5",
                "ZA_FistOmega","WeaponSuitRanged","ZA_FistWeaponSpecialDash"},ExcludeLinked=true,FunctionName="ZA_FistGuard",FunctionArgs={Duration=0.3}},
            ExtractValues={less("ZA_DamageTaken","DamageReduction")}},
        {id="ZA_FistKillTrait",icon="Hammer_Suit_11",
            OnEnemyDeathFunction={Name="ZA_FistKillHeal",FunctionArgs={Weapons=UPPERCUTS,HealFraction=0.02,
                ReportValues={ReportedHeal="HealFraction"}}},
            ExtractValues={{Key="ReportedHeal",ExtractAs="HealAmount",Format="Percent"}}},
    },
    Gun={
        {id="ZA_GunMinigunTrait",icon="Hammer_Lob_17",excludes={"ZA_GunInfiniteAmmoTrait","ZA_GunShotgunTrait"},
            WeaponAmmoModification={Name="WeaponLob",AddMaxAmmo=6,ReportValues={ReportedAmmo="AddMaxAmmo"}},
            PropertyChanges={
                weaponTimes({"WeaponLob"},"Cooldown",0.6,"ReportedSpeed"),
                weapon({"WeaponLob"},{Scatter=math.rad(28),ScatterCap=math.rad(28)}),
            },ExtractValues={plain("ReportedAmmo","AmmoBonus"),less("ReportedSpeed","SpeedIncrease")}},
        {id="ZA_GunShotgunTrait",icon="Hammer_Lob_10",
            excludes={"ZA_GunInfiniteAmmoTrait","ZA_GunMinigunTrait","ZA_GunChainShotTrait","ZA_GunHomingBulletTrait"},
            WeaponAmmoModification={Name="WeaponLob",ReduceMaxAmmo=6,ReportValues={ReportedAmmo="ReduceMaxAmmo"}},
            PropertyChanges={
                projectile(GUN,{Damage=40,UnlimitedUnitPenetration=true,ExpandBlastDuringDetonation=true,CheckUnitImpact=false,
                    BlastSpeed=3400,Speed=3400,Fuse=0.05,DamageRadius=170,DamageRadiusScaleY=0.5,ImmunityDuration=0.06,
                    RequireHitCenter=false,Range=320,Graphic="null",DetonateFx="ZM_GunImpact"},{ReportedDamage="Damage"}),
                weaponTimes({"WeaponLob"},"Cooldown",1.5),
                effect(GUN,"ZA_GunDisableCancellable","Duration",1.4,"Multiply"),
                weapon({"ZA_GunWeaponDash"},{CanCancelDisables=false,CanCancelOwnDisables=false,TriggerTapIgnoresCooldown=false}),
                weapon(GUN,{AutoLockRange=310}),
            },ExtractValues={plain("ReportedDamage"),plain("ReportedAmmo","AmmoPenalty")}},
        {id="ZA_GunExplodingSecondaryTrait",icon="Hammer_Lob_09",excludes={"ZA_GunGrenadeDropTrait"},
            PropertyChanges={
                named(BOMB,projectile(GRENADE,{Type="STRAIGHT",CheckUnitImpact=true,ObstacleCollisionCheck="PolygonContainsPoint",
                    OffsetZ=60,Range=1000,DamageRadius=360,Damage=80},{ReportedDamage="Damage"})),
                named(BOMB,projectilePlus(GRENADE,"Speed",800)),
                weapon(GRENADE,{LockTriggerForCharge=true,FireOnRelease=false,FullyAutomatic=false,ShowFreeAimLine=false,AutoLock=true,
                    AutoLockArcDistance=math.rad(90),AutoLockRange=1020,MinChargeToFire=1,TargetReticleAnimation="null",
                    ChargeStartAnimation="ZA_Gun_Fire",FireGraphic="ZA_Gun_Fire"}),
            },ExtractValues={plain("ReportedDamage")}},
        {id="ZA_GunGrenadeFastTrait",icon="Hammer_Lob_02",excludes={"ZA_GunGrenadeClusterTrait","ZA_GunGrenadeDropTrait"},
            PropertyChanges={
                weapon(GRENADE,{Cooldown=0.06,TriggerTapIgnoresCooldown=true,ClipSize=3,ClipRegenInterval=1.5,FullClipRegen=true},
                    {ReportedClip="ClipSize"}),
                effect(GRENADE,"ZA_GrenadeDisableCancelable","Duration",0.5,"Multiply"),
            },ExtractValues={plain("ReportedClip","ClipSize")}},
        {id="ZA_GunArmorPenerationTrait",icon="Hammer_Lob_08",excludes={"ZA_GunHeavyBulletTrait","ZA_GunHomingBulletTrait"},
            AddOutgoingDamageModifiers=damage(GUN_HITS,"HealthBufferDamageMultiplier",1.5),
            PropertyChanges={projectile(GUN,{UnlimitedUnitPenetration=true,IgnoreCoverageAngles=true})},
            ExtractValues={percent("ReportedDamage")}},
        {id="ZA_GunInfiniteAmmoTrait",icon="Hammer_Lob_22",excludes={"ZA_GunShotgunTrait","ZA_GunMinigunTrait"},UnlimitedAmmo=true,
            PropertyChanges={
                weapon({"WeaponLob"},{TriggerTapIgnoresCooldown=false,ClipSize=3,Cooldown=0.035,Spread=0.2,ClipRegenInterval=0.5,
                    FullClipRegen=true,Scatter=0,ScatterCap=0},{ReportedClip="ClipSize"}),
                weapon({"ZA_GunWeaponDash"},{CanCancelDisables=false}),
            },ExtractValues={plain("ReportedClip","ClipSize")}},
        {id="ZA_GunGrenadeClusterTrait",icon="Hammer_Lob_11",excludes={"ZA_GunGrenadeFastTrait","ZA_GunGrenadeDropTrait"},
            PropertyChanges={
                weapon(GRENADE,{NumProjectiles=5,ProjectileSpacing=0,ProjectileAngleOffset=math.rad(12),ProjectileOffsetStart="LEFT",
                    ProjectileInterval=0.13},{ReportedCount="NumProjectiles"}),
                named(BOMB,projectile(GRENADE,{DamageRadius=350})),
                named(BOMB,projectileTimes(GRENADE,"Damage",0.7,"ReportedPenalty")),
            },ExtractValues={plain("ReportedCount","Projectiles"),less("ReportedPenalty","DamagePenalty")}},
        {id="ZA_GunGrenadeDropTrait",icon="Hammer_Lob_03",
            excludes={"ZA_GunGrenadeFastTrait","ZA_GunGrenadeClusterTrait","ZA_GunExplodingSecondaryTrait"},
            -- Hades I lets its grenade do a hundredth of its damage to the one who threw it.
            AddOutgoingDamageModifiers={ValidWeapons=GRENADE,ExcludeLinked=true,PlayerMultiplier=0.01},
            PropertyChanges={
                named(BOMB,projectile(GRENADE,{Gravity=1050,AffectsSelf=true})),
                named(BOMB,projectileTimes(GRENADE,"DamageRadius",1.45,"ReportedArea")),
                named(BOMB,projectileTimes(GRENADE,"Damage",4,"ReportedDamage")),
            },ExtractValues={percent("ReportedDamage"),percent("ReportedArea","AreaIncrease")}},
        {id="ZA_GunHeavyBulletTrait",icon="Hammer_Lob_18",excludes={"ZA_GunArmorPenerationTrait","ZA_GunChainShotTrait"},
            PropertyChanges={projectile(GUN,{DamageRadius=275,DamageRadiusScaleX=0.9,DamageRadiusScaleY=0.5,
                DetonateFx="ZM_GunGrenadeExplosion"})}},
        {id="ZA_GunChainShotTrait",icon="Hammer_Lob_20",
            excludes={"ZA_GunShotgunTrait","ZA_GunHomingBulletTrait","ZA_GunHeavyBulletTrait"},
            PropertyChanges={projectile(GUN,{NumJumps=1,JumpRange=525,JumpType="UNIT_PREFERENCE",NoJumpTargetRandomSpread=0,
                AllowRepeatedJumpHit=false,UnlimitedUnitPenetration=false},{ReportedBounces="NumJumps"})},
            ExtractValues={plain("ReportedBounces","Bounces")}},
        {id="ZA_GunHomingBulletTrait",icon="Hammer_Lob_21",
            excludes={"ZA_GunArmorPenerationTrait","ZA_GunChainShotTrait","ZA_GunShotgunTrait"},
            AddOutgoingDamageModifiers=damage(GUN_HITS,"ValidWeaponMultiplier",1.1),
            PropertyChanges={
                projectile(GUN,{MaxAdjustRate=10,AdjustRateAcceleration=25,Fuse=0.85}),
                projectileTimes(GUN,"Speed",0.3),
                projectileTimes(GUN,"Range",1.15,"ReportedRange"),
                weaponTimes(GUN,"AutoLockRange",1.15),
            },ExtractValues={percent("ReportedDamage"),percent("ReportedRange","RangeIncrease")}},
    },
}

-- An Omega that fires the same thing takes what a hammer does to it.
local OMEGA_OF={ZA_ShieldThrow="ZA_ShieldOmegaThrow",ZA_SpearWeaponSpin3="ZA_SpearOmegaSpin",ZA_GunGrenadeToss="ZA_GunOmegaGrenade"}

local function build(def,host,parent,aspect)
    local requirements={
        {Path={"CurrentRun","Hero","Weapons"},HasAll={host}},
        {Path={"GameState","LastWeaponUpgradeName",host},IsAny={aspect}},
    }
    if def.excludes then add(requirements,{Path={"CurrentRun","Hero","TraitDictionary"},HasNone=def.excludes}) end
    if def.minMaxHealth then
        add(requirements,{Path={"CurrentRun","Hero","MaxHealth"},Comparison=">=",Value=def.minMaxHealth})
    end
    local trait={InheritFrom={"WeaponTrait",parent},Icon=def.icon,GameStateRequirements=requirements,
        CodexGameStateRequirements={{PathTrue={"GameState","WeaponsUnlocked",aspect}}}}
    for key,value in pairs(def) do
        if key~="id" and key~="icon" and key~="excludes" and key~="minMaxHealth" then trait[key]=game.DeepCopyTable(value) end
    end
    for _,change in ipairs(def.PropertyChanges or {}) do
        if OMEGA_OF[change.ProjectileName] then
            local copy=game.DeepCopyTable(change)
            copy.ProjectileName=OMEGA_OF[change.ProjectileName]
            copy.ReportValues=nil
            for _,kind in ipairs({"WeaponProperties","ProjectileProperties"}) do
                if copy[kind] then copy[kind].ReportValues=nil end
            end
            trait.PropertyChanges[#trait.PropertyChanges+1]=copy
        end
    end
    return trait
end

-- A hammer of the host weapon stays away from our aspect the way the game keeps one from its own.
local function exclude(trait,host,aspect)
    trait.GameStateRequirements=trait.GameStateRequirements or {}
    for _,r in ipairs(trait.GameStateRequirements) do
        local p=r.Path
        if r.IsNone and p and #p==3 and p[1]=="GameState" and p[2]=="LastWeaponUpgradeName" and p[3]==host then
            return add(r.IsNone,aspect)
        end
    end
    add(trait.GameStateRequirements,{Path={"GameState","LastWeaponUpgradeName",host},IsNone={aspect}})
end

local function effects(mod)
    local wrap=modutil.mod.Path.Wrap
    wrap("CalculateDamageAdditions",function(base,attacker,victim,weaponData,hit)
        local total=base(attacker,victim,weaponData,hit)
        for _,m in ipairs(attacker and attacker.OutgoingDamageModifiers or {}) do
            if m.ZA_GoldMultiplier and m.ValidWeaponsLookup[hit.SourceWeapon] and not hit.EffectName then
                total=total+game.round((game.GameState.Resources.Money or 0)*m.ZA_GoldMultiplier)
            end
        end
        return total
    end,mod)
    wrap("CalculateDamageMultipliers",function(base,attacker,victim,...)
        local total=base(attacker,victim,...)
        if victim==game.CurrentRun.Hero and (game.SessionMapState.ZA_FistGuardEnd or 0)>game._worldTime then
            total=total*game.GetTotalHeroTraitValue("ZA_DamageTaken",{IsMultiplier=true})
        end
        return total
    end,mod)
    function game.ZA_FistGuard(_,args) game.SessionMapState.ZA_FistGuardEnd=game._worldTime+args.Duration end
    function game.ZA_FistKillHeal(_,args,hit)
        if not game.Contains(args.Weapons,hit.SourceWeapon) then return end
        game.Heal(game.CurrentRun.Hero,{HealFraction=args.HealFraction*game.CalculateHealingMultiplier(),SourceName="ZA_FistKillTrait"})
        game.FrameState.RequestUpdateHealthUI=true
    end
    -- The exploding spear never lands, so it never leaves her hand.
    local thrown=game.ZA_SpearThrown
    if thrown then
        function game.ZA_SpearThrown(...)
            if not game.HeroHasTrait("ZA_SpearThrowExplode") then return thrown(...) end
        end
    end
end

-- Boons put the host weapon's own swipes, glows and sounds here.
local LOOKS={WeaponProperty={FireFx=true,FireFx2=true,ChargeStartFx=true,FireSound=true},
    ProjectileProperty={Graphic=true,AttachedAnim=true,StartFx=true,DissipateFx=true}}

local function affected(change)
    local names=change.WeaponNames or {change.WeaponName}
    return change.ExcludeLinked and names or game.AddLinkedWeapons(names)
end

-- The game spreads a speed bonus over a weapon's own timings before any mod loads.
local function quicken(trait,slots)
    local more={}
    for _,source in ipairs(trait.PropertyChanges) do
        for _,name in ipairs(source.SpeedPropertyChanges and (source.WeaponNames or {source.WeaponName}) or {}) do
            local slot,scaled,charge=slots[name],nil,false
            for _,change in ipairs(slot and trait.PropertyChanges or {}) do
                if change.WeaponName==name and change.ChangeType=="Multiply" and not change.SpeedPropertyChanges then
                    scaled=scaled or change
                    charge=charge or change.WeaponProperty=="ChargeTime"
                end
            end
            slot=scaled and slot
            -- The torches have no charge for a speed bonus to shorten; the bow in their place has.
            if slot and not charge then
                local copy=game.DeepCopyTable(scaled)
                copy.WeaponProperty,copy.ProjectileProperty,copy.EffectProperty,copy.ReportValues="ChargeTime",nil,nil,nil
                copy.TraitName=slot.aspect
                more[#more+1]=copy
            end
            for _,effectName in ipairs(slot and slot.on or {}) do
                local copy=game.DeepCopyTable(scaled)
                copy.WeaponProperty,copy.ProjectileProperty,copy.ReportValues=nil,nil,nil
                copy.EffectName,copy.EffectProperty=effectName,"Duration"
                more[#more+1]=copy
            end
            for _,extra in ipairs(slot and slot.extra or {}) do
                local copy=game.DeepCopyTable(scaled)
                copy.WeaponProperty,copy.ProjectileProperty,copy.ReportValues="ChargeTime",nil,nil
                copy.WeaponName,copy.EffectName,copy.EffectProperty=extra,nil,nil
                more[#more+1]=copy
            end
        end
    end
    for _,change in ipairs(more) do trait.PropertyChanges[#trait.PropertyChanges+1]=change end
end

-- What the rest of a run takes from the host weapon.
local function fit(arms,mod)
    local isAspect,slots,links={},{},game.WeaponSets.LinkedWeaponUpgrades
    for _,arm in ipairs(arms) do
        local id="Zagreus"..arm.key.."Aspect"
        local aspect,omega=game.TraitData[id],{}
        isAspect[id]=true
        local charged={}
        for _,move in ipairs(arm.omega or {}) do if move.weapon then charged[move.weapon]=true end end
        for _,s in ipairs(arm.slots) do
            local extra={}
            for _,name in ipairs(arm.extra) do
                -- Like her own, an Omega is no faster for a faster Attack.
                if game.Contains(links[s.slot] or {},name) and not charged[name] then extra[#extra+1]=name end
            end
            slots[s.slot]={on=s.on,extra=extra,aspect=id}
            -- Any mana cost, even none, marks an Omega move, and boons then make the free one dearer.
            aspect.WeaponDataOverride[s.slot].IgnoreManaCostIncreasesIfFree=true
            omega[s.props.Projectile or s.slot]=false
        end
        for _,name in ipairs(arm.extra) do slots[name],omega[name]={on={},extra={},aspect=id},false end
        for _,stage in ipairs(arm.spin and arm.spin.stages or {}) do omega[stage.projectile]=false end
        aspect.CustomExDefinitions=omega
        if arm.key=="Fist" then
            local special=aspect.WeaponDataOverride.WeaponSuitRanged
            special.ManualCheckDamageOnFire,special.ManualCheckOnWeaponFired=false,false
        end
    end
    for id,trait in pairs(game.TraitData) do
        if trait.PropertyChanges and not isAspect[id] and not id:find("^ZA_") then
            quicken(trait,slots)
            for _,change in ipairs(trait.PropertyChanges) do
                if LOOKS.WeaponProperty[change.WeaponProperty] or LOOKS.ProjectileProperty[change.ProjectileProperty] then
                    for _,name in ipairs(affected(change)) do
                        if slots[name] then
                            change.FalseTraitNames=change.FalseTraitNames or {}
                            add(change.FalseTraitNames,slots[name].aspect)
                        end
                    end
                end
            end
        end
    end
    -- An aspect sets whole values, so it goes before every boon that scales them.
    modutil.mod.Path.Wrap("GetTraitOrderingValue",function(base,trait)
        return isAspect[trait.Name] and -2 or base(trait)
    end,mod)
end

-- Runs before the game processes its data, which gives the traits their inheritance, lookups and order.
function M.register(arms,mod)
    local pool,links=game.LootData.WeaponUpgrade.Traits,game.WeaponSets.LinkedWeaponUpgrades
    for _,arm in ipairs(arms) do
        local host,parent,aspect=M.HOST[arm.key],PARENT[arm.key],"Zagreus"..arm.key.."Aspect"
        for _,id in ipairs(pool) do
            local trait=game.TraitData[id]
            if trait and trait.InheritFrom and game.Contains(trait.InheritFrom,parent) and not id:find("^ZA_") then
                exclude(trait,host,aspect)
            end
        end
        for _,def in ipairs(M.HAMMERS[arm.key]) do
            game.TraitData[def.id]=build(def,host,parent,aspect)
            add(pool,def.id)
        end
        for special,names in pairs(SPECIAL_EXTRAS) do
            for _,name in ipairs(names) do
                if game.Contains(links[host],name) then
                    game.RemoveValueAndCollapse(links[host],name)
                    links[special]=links[special] or {}
                    add(links[special],name)
                end
            end
        end
    end
    fit(arms,mod)
    effects(mod)
end

return M
