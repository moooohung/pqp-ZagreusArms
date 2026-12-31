"""Find how the source sword sits in the hand, using the run whose body pose is known."""
import numpy as np
import torch
from PIL import Image
from fit import DEV, YAW0, Fitter, Movie, qexp
from rig import ROOT, Rig, quat_mat

ft = Fitter()
r = ft.rig
full = Rig("Zagreus_Mesh")
part = full.parts.index("MOD_Zagreus_SWORD_001_Sword_GRP1")
sv = full.v[full.part == part]
run = r.load_motion("Zagreus_Run_00")
W = r.world(*run)
hand = r.index["Z:meta_R0_0_jnt"]
m = Movie("ZagreusSwordRun_Bink", 64, -105)
frames, views = list(range(0, 32, 4)), list(range(0, 64, 4))
yaw = torch.tensor([YAW0 + 2 * np.pi * v / 64 for v in views], device=DEV, dtype=torch.float32)
P = torch.stack([r.skin(w) for w in W[frames]])
u, v, _ = ft.project(P, yaw, m)
pix, outs = [], []
for i, f in enumerate(frames):
    t = m.frame(f, views)
    outs.append(t["out"])
    for k in range(len(views)):
        cover = torch.zeros(m.h, m.w, device=DEV)
        cover[v[i, k].round().long().clamp(0, m.h - 1), u[i, k].round().long().clamp(0, m.w - 1)] = 1
        cover = torch.nn.functional.max_pool2d(cover[None, None], 7, 1, 3)[0, 0]
        ys, xs = torch.nonzero((t["body"][k] > 0) & (cover == 0) & (torch.arange(m.h, device=DEV)[:, None] < 130), as_tuple=True)
        j = torch.randint(max(len(ys), 1), (200,), device=DEV)
        pix.append(torch.stack([xs[j], ys[j]], -1).float() if len(ys) > 30 else torch.full((200, 2), float("nan"), device=DEV))
pix = torch.stack(pix)
outs = torch.cat(outs)
good = ~pix.isnan().any(-1).any(-1)
print("sword pixels in", int(good.sum()), "of", len(good), "views")
sf = full.f[(full.part[full.f] == part).all(1)]
tri = full.v[sf]
area = torch.linalg.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]).norm(dim=-1)
pick = torch.multinomial(area, 1500, replacement=True)
bary = torch.distributions.Dirichlet(torch.ones(3, device=DEV)).sample((1500,))
sub = (tri[pick] * bary[..., None]).sum(1)
centre = sub.mean(0)
axis = torch.linalg.svd(sv - sv.mean(0), full_matrices=False)[2][0]
along = (sv - sv.mean(0)) @ axis
axis = axis if along.max() > -along.min() else -axis
grip = sv.mean(0) - 6 * axis
best = None
torch.manual_seed(0)
B = 48
rot = torch.randn(B, 4, device=DEV); rot = rot / rot.norm(dim=-1, keepdim=True)
off = torch.zeros(B, 4, device=DEV)
rot.requires_grad_(True); off.requires_grad_(True)
opt = torch.optim.Adam([{"params": [rot], "lr": .05}, {"params": [off], "lr": .5}])
HW = W[frames][:, hand]


def place(rot, off):
    return (sub - centre) * torch.exp(off[:, 3] * .1)[:, None, None] @ quat_mat(rot) + off[:, None, :3]


def error(rot, off, gi):
    L = place(rot, off)
    X = L[:, None] @ HW[None, :, :3, :3] + HW[None, :, 3:, :3]
    b, t = X.shape[:2]
    uu, vv, _ = ft.project(X.reshape(b * t, -1, 3), yaw, m)
    q = torch.stack([uu, vv], -1).reshape(b, -1, len(sub), 2)[:, gi]
    D = torch.cdist(pix[gi][None].expand(b, -1, -1, -1), q[:, :, ::3])
    g = torch.stack([(q[..., 0] + .5) / m.w * 2 - 1, (q[..., 1] + .5) / m.h * 2 - 1], -1)
    o = torch.nn.functional.grid_sample(outs[gi][:, None], g.transpose(0, 1), align_corners=False, padding_mode="border")
    spill = o[:, 0].clamp(max=40).mean((0, 2))
    held = ((grip - centre) * torch.exp(off[:, 3] * .1)[:, None, None] @ quat_mat(rot) + off[:, None, :3])[:, 0].norm(dim=-1)
    return D.min(-1).values.clamp(max=60).mean((1, 2)) + spill * 4 + (held - 1.5).clamp(min=0) * 3


ids = torch.nonzero(good)[:, 0]
for i in range(500):
    if i == 250:
        with torch.no_grad():
            keep = error(rot, off, ids[::4]).argsort()[:8]
        rot, off = rot[keep].detach().requires_grad_(True), off[keep].detach().requires_grad_(True)
        opt = torch.optim.Adam([{"params": [rot], "lr": .02}, {"params": [off], "lr": .2}])
    gi = ids[torch.randint(len(ids), (16,), device=DEV)]
    e = error(rot, off, gi)
    opt.zero_grad(); e.sum().backward(); opt.step()
with torch.no_grad():
    e = error(rot, off, ids)
k = int(e.argmin())
print("errors px", e.sort().values.tolist())
S = torch.eye(4, device=DEV)
S[:3, :3] = quat_mat(rot[k].detach()) * float(torch.exp(off[k, 3] * .1))
print('scale', float(torch.exp(off[k, 3] * .1)))
S[3, :3] = off[k, :3].detach() - centre @ S[:3, :3]
torch.save(S.cpu(), ROOT + "sword_grip.pt")
h = torch.cat([sub, torch.ones_like(sub[:, :1])], 1)
rows = []
for f in (0, 16):
    X = (h @ S @ W[f][hand])[:, :3]
    for vi in (0, 12, 28, 44):
        y = torch.tensor([YAW0 + 2 * np.pi * vi / 64], device=DEV, dtype=torch.float32)
        a, b, _ = (z[0, 0] for z in ft.project(X[None], y, m))
        x = np.array(m.a[vi, f]).astype("f4"); al = x[..., 3:] / 255
        im = (x[..., :3] * al + 110 * (1 - al)).astype("u1"); o = im.copy()
        o[b.round().long().clamp(0, m.h - 1).cpu(), a.round().long().clamp(0, m.w - 1).cpu()] = [0, 255, 0]
        rows.append(np.concatenate([im, o], 1))
Image.fromarray(np.concatenate(rows, 1)).save(ROOT + "sword.png")
