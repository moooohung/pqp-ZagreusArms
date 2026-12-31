import {load,idx,ZC} from './sjson.mjs';
import fs from 'fs';
const an=idx(load(ZC+'Animations/ZagCoop_Zagreus.sjson').Animations),w=idx(load(ZC+'Weapons/ZagCoop_Weapons.sjson').Weapons);
const G={Sword:['SwordWeapon','SwordWeapon2','SwordWeapon3','SwordWeaponDash','SwordParry'],Spear:['SpearWeapon','SpearWeapon2','SpearWeapon3','SpearWeaponDash','SpearWeaponThrow','SpearWeaponThrowReturn','SpearWeaponSpin','SpearWeaponSpin2','SpearWeaponSpin3'],Shield:['ShieldWeapon','ShieldWeaponDash','ShieldWeaponRush','ShieldThrow'],Bow:['BowWeapon','BowSplitShot','BowWeaponDash'],Fist:['FistWeapon','FistWeapon2','FistWeapon3','FistWeapon4','FistWeapon5','FistWeaponDash','FistWeaponSpecial','FistWeaponSpecialDash'],Gun:['GunWeapon','GunWeaponDash','GunGrenadeToss']};
const loco={Sword:['Idle','SwordRun','SwordRunStop'],Spear:['Idle','SpearRun','SpearRunStop'],Shield:['ShieldIdle','ShieldRun','ShieldRunStop'],Bow:['Idle','BowRun','BowRunStop'],Fist:['FistIdle','FistRun','FistRunStop'],Gun:['GunIdle','GunRun','GunRunStop']};
const out={},movies={};
for(const k in G){const seen=new Set();const visit=n=>{if(!n||!an[n]||seen.has(n))return;seen.add(n);const e=an[n];if(e.ChainTo)visit(e.ChainTo);if(e.StopAnimation)visit(e.StopAnimation)};
 for(const n of G[k]){const e=w['ZC_'+n];if(!e){console.log('no weapon',n);continue}visit(e.ChargeStartAnimation);visit(e.FireGraphic);visit(e.ChargeCancelGraphic)}
 for(const n of loco[k].concat('Dash','OnHit','Stun','Start'))visit('ZC_Zagreus'+n);
 console.log('\n#',k);for(const n of seen){const e=an[n];let d=0,used=[];(e.Slides||[]).forEach((s,i)=>{d+=s.DurationFrames||0;if(s.DurationFrames)used.push((s.Frame??i+1)+(s.DurationFrames>1?'x'+s.DurationFrames:''))});
  console.log(n.slice(11),e.VideoTexture,'ang',e.NumAngles,'fr',e.StartFrame+'-'+e.EndFrame+'/'+e.NumFrames,'oy',e.OffsetY,'spd',e.PlaySpeed??'',e.Type,e.Loop?'loop':'','->',(e.ChainTo||'').slice(11),used.length?'slides '+used.length+' dur '+d+' ['+used.slice(0,3).join(' ')+' .. '+used.slice(-2).join(' ')+']':'');
  (movies[e.VideoTexture]??={ang:e.NumAngles,oy:e.OffsetY,fr:e.NumFrames,by:new Set()}).by.add(k)}}
console.log('\nMOVIES');let tot=0;for(const [m,v] of Object.entries(movies)){tot+=v.fr;console.log(m,v.ang,v.fr,v.oy,[...v.by].join(','))}console.log('frames',tot);
fs.writeFileSync(process.env.ZAG3D_WORK+'/movies.json',JSON.stringify(Object.entries(movies).map(([m,v])=>({movie:m,angles:v.ang,offset_y:v.oy,frames:v.fr,arms:[...v.by]}))));
