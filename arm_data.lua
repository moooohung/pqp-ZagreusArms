local M = {}
-- Native weapon slots stay intact for Hades II boon/hammer eligibility.
-- Each row: native slot, source weapon, next native combo slot, native projectile
-- used as the geometry carrier when a custom radial projectile is not needed.
M.ORDER = {"Sword","Spear","Shield","Bow","Fist","Gun"}
M.ARMS = {
 Sword={weapon="WeaponDagger",pkg="ZagCoop_Sword",en="Stygius",ko="스티기우스",full="명계의 검",english="Blade of the Underworld",
  rows={
   {"WeaponDagger","ZC_SwordWeapon","WeaponDagger2"},
   {"WeaponDagger2","ZC_SwordWeapon2","WeaponDaggerMultiStab"},
   {"WeaponDaggerMultiStab","ZC_SwordWeapon3","WeaponDagger"},
   {"WeaponDaggerDouble","ZC_SwordWeapon3","WeaponDagger"},
   {"WeaponDaggerDash","ZC_SwordWeaponDash","WeaponDagger"},
   {"WeaponDagger5","ZC_SwordWeapon3","WeaponDagger"},
   {"WeaponDaggerThrow","ZC_SwordParry",nil,"ProjectileAxeBlock2"},
  }},
 Spear={weapon="WeaponStaffSwing",pkg="ZagCoop_Spear",en="Varatha",ko="바라타",full="영원의 창",english="Eternal Spear",
  rows={
   {"WeaponStaffSwing","ZC_SpearWeapon","WeaponStaffSwing2"},
   {"WeaponStaffSwing2","ZC_SpearWeapon2","WeaponStaffSwing3"},
   {"WeaponStaffSwing3","ZC_SpearWeapon3","null"},
   {"WeaponStaffSwing5","ZC_SpearWeapon3","null"},
   {"WeaponStaffDash","ZC_SpearWeaponDash","WeaponStaffSwing"},
   {"WeaponStaffBall","ZC_SpearWeaponThrow",nil},
  }},
 Shield={weapon="WeaponAxe",pkg="ZagCoop_Shield",en="Aegis",ko="아이기스",full="혼돈의 방패",english="Shield of Chaos",
  rows={
   {"WeaponAxe","ZC_ShieldWeapon","WeaponAxe"},
   {"WeaponAxe2","ZC_ShieldWeapon","WeaponAxe3"},
   {"WeaponAxe3","ZC_ShieldWeapon","WeaponAxe"},
   {"WeaponAxe4","ZC_ShieldWeapon","WeaponAxe5"},
   {"WeaponAxe5","ZC_ShieldWeapon","WeaponAxe"},
   {"WeaponAxeDash","ZC_ShieldWeaponDash","WeaponAxe"},
   {"WeaponAxeSpin","ZC_ShieldWeaponRush",nil,"ProjectileAxeSpin"},
   {"WeaponAxeSpecial","ZC_ShieldThrow",nil,"ProjectileDaggerThrow"},
   {"WeaponAxeSpecialSwing","ZC_ShieldThrow",nil,"ProjectileDaggerThrow"},
  }},
 Bow={weapon="WeaponTorch",pkg="ZagCoop_Bow",en="Coronacht",ko="코로나흐트",full="심장을 꿰뚫는 활",english="Heart-Seeking Bow",
  rows={
   {"WeaponTorch","ZC_BowWeapon","null"},
   {"WeaponTorchSpecial","ZC_BowSplitShot",nil},
  }},
 Fist={weapon="WeaponSuit",pkg="ZagCoop_Fist",en="Malphon",ko="말폰",full="쌍둥이 주먹",english="Twin Fists",
  rows={
   {"WeaponSuit","ZC_FistWeapon","WeaponSuit2"},
   {"WeaponSuit2","ZC_FistWeapon2","WeaponSuit3"},
   {"WeaponSuitDouble","ZC_FistWeapon2","WeaponSuit3"},
   {"WeaponSuit3","ZC_FistWeapon3","WeaponSuit"},
   {"WeaponSuitDash","ZC_FistWeaponDash","WeaponSuit"},
   {"WeaponSuitRanged","ZC_FistWeaponSpecial",nil,"ProjectileAxeBlock2"},
   {"WeaponSuitCharged","ZC_FistWeapon3",nil},
  }},
 Gun={weapon="WeaponLob",pkg="ZagCoop_Gun",en="Exagryph",ko="엑사그리프",full="강철의 총",english="Adamant Rail",
  rows={
   {"WeaponLob","ZC_GunWeapon","null"},
   {"WeaponLobGun","ZC_GunWeapon","null"},
   {"WeaponLobSpecial","ZC_GunGrenadeToss",nil},
  }},
}
function M.id(key) return "Zagreus"..key.."Aspect" end

-- Source weapon values shared by the native property changes and the per-hero
-- Lua view. Do not copy source animation names into native animation slots.
function M.sourceProperties(source)
    local p={Type=source.Type or "GUN",NumProjectiles=1,ProjectileAngleOffset=0,ProjectileAngleStartOffset=0,
      ProjectileInterval=0,ProjectileIntervalStart=0}
    local fields={"NumProjectiles","ProjectileAngleOffset","ProjectileAngleStartOffset",
      "ProjectileInterval","ProjectileIntervalStart","ProjectileSpacing","FullyAutomatic",
      "ChargeTime","FireOnRelease","MinChargeToFire","MinChargeTime","Cooldown",
      "ClipSize","ReloadTime","ForceReleaseOnFire","ForceReleaseOnSwap","ClearFireRequestOnSwap",
      "LockTriggerForMinCharge","LockTriggerTransferFromOnSwap","SetCompleteAngleOnFire",
      "SetCompleteAngleOnCharge","SetTargetAngleOnRequest","ManualAiming","WeaponRange",
      "ChargeDamageMultiplier","ChargeRangeMultiplier","ChargeSpeedMultiplier","ChargeVelocityMultiplier",
      "LockTriggerForCharge","CancelChargeOnRelease","ChargeCancelMovement","ControlWindow",
      "ForceReleaseOnSwap","AutoLock","AutoLockRange","AutoLockArcDistance","BarrelLength",
      "SelfVelocity","SelfVelocityCap","RootOwnerWhileFiring","BlockMoveInput","CancelMovement",
      "LockTrigger","CancelChargeOnControlRemoved","UseTargetAngle","ShowFreeAimLine",
      "AcceptTriggerLockRequests","CanCancelDisables"}
    for _,k in ipairs(fields) do
        local v=source[k]
        if type(v)=="number" or type(v)=="boolean" then p[k]=v end
    end
    if type(source.ProjectileOffsetStart)=="string" then p.ProjectileOffsetStart=source.ProjectileOffsetStart end
    -- Only use aim-line animations present in the native game.
    local aim={AuraAimLine=true,AuraAimLineNoMovement=true,AuraAimLineShield=true}
    if aim[source.AimLineAnimation] then p.AimLineAnimation=source.AimLineAnimation end
    if source.ChargeTime==nil and type(source.ChargeTimeFrames)=="number" then
        p.ChargeTime=source.ChargeTimeFrames/60
    end
    return p
end
return M