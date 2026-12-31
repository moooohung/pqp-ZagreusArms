"""Fit whole movies. usage: run_fit.py ARM MOVIE [MOVIE ...]"""
import json, os, subprocess, sys, time
import numpy as np, torch
from PIL import Image
from fit import *

arm, names = sys.argv[1], sys.argv[2:]
info = {x["movie"]: x for x in json.load(open(ROOT + "movies.json"))}
T0 = time.time()
def log(s): print("%.0fs %s" % (time.time() - T0, s), flush=True)

def weapon_points(arm):
    f = f"{ROOT}weapons/{arm}.pt"
    return tuple(x.to(DEV) if torch.is_tensor(x) else x for x in torch.load(f)) if os.path.exists(f) else None

def decode(movie):
    out = f"{ROOT}movies/{movie}.npy"
    if not os.path.exists(out):
        subprocess.run([os.environ["GR2FORGE"], "movie",
                        os.path.join(os.environ["HADES2_SHIP"], "..", "Content", "Movies", "1080p", movie + ".bik"), out], check=True, stdout=subprocess.DEVNULL)
    return out

ft = Fitter(weapon=weapon_points(arm)); r = ft.rig
run = r.load_motion("Zagreus_Run_00"); base = tuple(x[0] for x in r.load_motion("Zagreus_Idle_00"))
decode("ZagreusSwordRun_Bink")
mr = Movie("ZagreusSwordRun_Bink", 64, -105)
W = r.world(*run); TP = torch.stack([r.skin(w, ft.sel) for w in W])
ft.bake([(mr, TP, range(0, 32, 3), range(0, 64, 4))])
def picture(m, P, frames, views, path):
    rows = []
    for vi in views:
        row = []
        for f in frames:
            x = np.array(m.a[vi, f]).astype("f4"); al = x[..., 3:] / 255; b = (x[..., :3] * al + 110 * (1 - al)).astype("u1")
            y = torch.tensor([YAW0 + 2 * np.pi * vi / m.angles], device=DEV, dtype=torch.float32)
            u, v, d = (z[0] for z in ft.project(P[f:f + 1], y, m)); vis = ft.visible(u, v, d, m)[0]
            o = np.full_like(b, 110)
            for a in (0, 1):
                for c in (0, 1):
                    o[(v[0][vis] + a).long().clamp(0, m.h - 1).cpu(), (u[0][vis] + c).long().clamp(0, m.w - 1).cpu()] = (ft.colour[vis] * 255).cpu().numpy().astype("u1")
            row.append(np.concatenate([b, o], 0))
        rows.append(np.concatenate(row, 1))
    Image.fromarray(np.concatenate(rows, 0)).save(path)

os.makedirs(ROOT + "fits", exist_ok=True)
for name in names:
    if os.path.exists(f"{ROOT}fits/{name}.pt"):
        continue
    decode(name)
    m = Movie(name, info[name]["angles"], info[name]["offset_y"])
    step = max(1, m.angles // 16)
    views = list(range(0, m.angles, step))
    log(f"{name} {m.n} frames {m.w}x{m.h}")
    tgt = ft.targets(m, range(m.n), views)
    w, dp, L = ft.solve(base, tgt, m, views, log=log)
    q, p, s = ft.pose(base, w, dp)
    torch.save(dict(q=q.cpu(), p=p.cpu(), w=w.cpu(), dp=dp.cpu(), loss=L.cpu()), f"{ROOT}fits/{name}.pt")
    P = ft.points(base, w, dp)
    fr = list(np.linspace(0, m.n - 1, 12).astype(int))[:12]
    picture(m, P, fr, [0, m.angles * 5 // 16], f"{ROOT}fits/{name}.png")
    worst = L.argsort(descending=True)[:6].tolist()
    log("done mean %.3f max %.3f worst frames %s" % (L.mean(), L.max(), worst))
    del tgt, m
    if name != "ZagreusSwordRun_Bink":
        try: os.remove(f"{ROOT}movies/{name}.npy")
        except OSError: pass

