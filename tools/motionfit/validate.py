import time,numpy as np,torch
from fit import *
T0=time.time(); torch.manual_seed(1)
ft=Fitter(); r=ft.rig; run=r.load_motion("Zagreus_Run_00"); idle=r.load_motion("Zagreus_Idle_00"); m=Movie("ZagreusSwordRun_Bink",64,-105)
W=r.world(*run); TP=torch.stack([r.skin(w,ft.sel) for w in W]); ft.bake([(m,TP,range(0,16,3),range(0,64,4))])
base=tuple(x[0] for x in idle); views=list(range(0,64,4)); names=[j[0] for j in JOINTS]
lab=["hips","head","armR","elbowR","handR","armL","elbowL","handL","legR","kneeR","footR","legL","kneeL","footL"]; track=[ft.groups[names.index(n)][0] for n in lab]
tgt=ft.targets(m,range(32),views); print("targets %.0fs"%(time.time()-T0),flush=True)
def score(w,dp):
    J=r.world(*ft.pose(base,w,dp)); return (J[:,track,3,:3]-W[:,track,3,:3]).norm(dim=-1)
def log(s): print("%.0fs %s"%(time.time()-T0,s),flush=True)
w,dp,L=ft.solve(base,tgt,m,views,log=log); e=score(w,dp).cpu().numpy()
yaw=torch.tensor([YAW0+2*np.pi*v/64 for v in views],device=DEV,dtype=torch.float32)
print("truth loss %.3f fit %.3f"%(ft.clip_loss(TP,tgt,yaw,m,0).mean(),ft.clip_loss(ft.points(base,w,dp),tgt,yaw,m,0).mean()))
print("mean %.3f units %.1f cm p95 %.2f max %.2f"%(e.mean(),e.mean()/42*180,np.percentile(e,95),e.max()),dict(zip(lab,e.mean(0).round(2).tolist())))
torch.save((w,dp),ROOT+"run_fit2.pt")
