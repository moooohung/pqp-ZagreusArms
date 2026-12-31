"""Recover H1 bone motion from a turntable sprite movie by multi-view fitting.

Every movie shows each frame from 32 or 64 yaw angles through one fixed
orthographic camera, so a pose is over-determined even at sprite resolution.
"""
import numpy as np
import torch
import torch.nn.functional as F
from scipy import ndimage as nd
from rig import DEV, ROOT, Rig, quat_mat

PITCH, SCALE = 0.5188, 3.1531
YAW0 = np.pi / 2
COLOUR_PX = 30.  # a full colour mismatch counts like this many pixels of distance


def qmul(a, b):
    ax, ay, az, aw = a.unbind(-1)
    bx, by, bz, bw = b.unbind(-1)
    return torch.stack([aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
                        aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz], -1)


def qexp(w):
    a = (w.pow(2).sum(-1, keepdim=True) + 1e-12).sqrt()
    return torch.cat([w / a * torch.sin(a / 2), torch.cos(a / 2)], -1)


def qlog(q):
    q = torch.where(q[..., 3:] < 0, -q, q)
    n = q[..., :3].norm(dim=-1, keepdim=True).clamp(min=1e-9)
    return q[..., :3] / n * 2 * torch.atan2(n, q[..., 3:])


# (name, bones driven by one shared rotation, prior stiffness)
def joints(side):
    return [
        (f"clav{side}", [f"shoulder_{side}0_shoulder_jnt"], 3),
        (f"arm{side}", [f"arm_{side}0_0_jnt"], 0.05),
        (f"armtw{side}", [f"arm_{side}0_{i}_jnt" for i in (1, 2, 3)], 6),
        (f"elbow{side}", [f"arm_{side}0_{i}_jnt" for i in (4, 5)], 0.2),
        (f"foretw{side}", [f"arm_{side}0_{i}_jnt" for i in (6, 7, 8)], 4),
        (f"hand{side}", [f"arm_{side}0_end_jnt"], 1),
        (f"leg{side}", [f"leg_{side}0_0_jnt"], 0.05),
        (f"legtw{side}", [f"leg_{side}0_{i}_jnt" for i in (1, 2, 3)], 6),
        (f"knee{side}", [f"leg_{side}0_{i}_jnt" for i in (4, 5)], 0.2),
        (f"foot{side}", [f"leg_{side}0_end_jnt"], 0.6),
        (f"toe{side}", [f"foot_{side}0_0_jnt"], 4),
    ]


JOINTS = [("hips", ["spine_C0_0_jnt"], 0.01), ("spine", [f"spine_C0_{i}_jnt" for i in (1, 2)], 0.6), ("chest", [f"spine_C0_{i}_jnt" for i in (3, 4)], 0.6),
          ("neck", ["neck_C0_0_jnt"], 1), ("head", ["neck_C0_head_jnt"], 0.8)] + joints("R") + joints("L")


class Movie:
    def __init__(self, name, angles, offset_y, frames=None):
        a = np.load(f"{ROOT}movies/{name}.npy", mmap_mode="r")
        H, W0 = a.shape[1:3]
        a = a.reshape(angles, -1, H, W0, 4)
        self.angles, self.n = angles, a.shape[1]
        seen = np.max(a[::max(1, angles // 8), ::3, :, :, 3], (0, 1)) > 100
        ys, xs = np.where(seen.any(1))[0], np.where(seen.any(0))[0]
        y0, y1, x0, x1 = max(ys[0] - 12, 0), min(ys[-1] + 12, H), max(xs[0] - 12, 0), min(xs[-1] + 12, W0)
        self.a = a[:, :, y0:y1, x0:x1]
        self.h, self.w = self.a.shape[2:4]
        self.cx, self.cy = W0 / 2 - x0, H / 2 + 0.75 * abs(offset_y) - 0.1 - y0

    def frame(self, f, views):
        x = np.stack([self.a[v, f] for v in views]).astype(np.float32)
        rgb, al = x[..., :3] / 255, x[..., 3] / 255
        solid = al > 0.5
        colour = (rgb.max(-1) > 0.16) & solid
        # Black pixels away from colour are ground shadow or hair: no evidence either way.
        near = np.stack([nd.binary_dilation(c, iterations=2) for c in colour])
        empty = ~(al > 0.15)
        out = np.stack([nd.distance_transform_edt(~s) for s in ~empty])
        t = lambda y: torch.tensor(y, device=DEV, dtype=torch.float32)
        return dict(rgb=t(rgb * al[..., None]).permute(0, 3, 1, 2), body=t((near & solid).astype("f4")), out=t(out.astype("f4")))


class Fitter:
    def __init__(self, npts=9000, weapon=None):
        self.rig = Rig("Zagreus_Mesh", skip=("Shadow", "Outline", "ForBow", "SWORD"))
        r = self.rig
        tri = r.v[r.f]
        area = torch.linalg.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]).norm(dim=-1)
        va = torch.zeros(len(r.v), device=DEV).index_add_(0, r.f.flatten(), area.repeat_interleave(3))
        g = torch.Generator(device=DEV).manual_seed(0)
        self.sel = torch.multinomial(va, npts, replacement=False, generator=g)
        idx = lambda n: r.index["Z:" + n]
        self.groups = [[idx(b) for b in bones] for _, bones, _ in JOINTS]
        self.stiff = torch.tensor([s for *_, s in JOINTS], device=DEV)
        self.hip = idx("spine_C0_0_jnt")
        self.bone_of = torch.full((len(r.names),), len(JOINTS), device=DEV)
        for j, g_ in enumerate(self.groups):
            self.bone_of[g_] = j
        if weapon is not None:
            pts, bone = weapon
            b = idx(bone)
            bind = torch.linalg.inv(r.inv[b])
            n0 = len(r.v)
            h = torch.cat([pts, torch.ones_like(pts[:, :1])], 1) @ bind
            r.v = torch.cat([r.v, h[:, :3]])
            r.bi = torch.cat([r.bi, torch.full((len(pts), 4), b, device=DEV)])
            r.bw = torch.cat([r.bw, torch.tensor([[1., 0, 0, 0]], device=DEV).expand(len(pts), -1)])
            self.sel = torch.cat([self.sel, torch.arange(n0, n0 + len(pts), device=DEV)])
        self.thin = torch.arange(0, len(self.sel), 5, device=DEV)
        # The source rig stretches legs and spine; dp carries hip xyz then log-stretch.
        self.stretch = [[idx(f"leg_{s}0_{i}_jnt") for i in (*range(1, 9), "end")] for s in "RL"]
        self.stretch.append([idx(f"spine_C0_{i}_jnt") for i in (1, 2, 3, 4)] + [idx("neck_C0_0_jnt")])
        self.stretch += [[idx(f"arm_{s}0_{i}_jnt") for i in (*range(1, 9), "end")] for s in "RL"]
        self.colour = None

    def pose(self, base, w, dp):
        """base: (q,p,s) one frame; w: (T,J,3) rotation vectors; dp: (T,3) hip offset."""
        q, p, s = base
        T = len(w)
        ww = torch.cat([w, torch.zeros(T, 1, 3, device=DEV)], 1)[:, self.bone_of]
        qq = qmul(q[None].expand(T, -1, -1), qexp(ww))
        pp = p[None].repeat(T, 1, 1)
        pp[:, self.hip] = pp[:, self.hip] + dp[:, :3]
        for k, ids in enumerate(self.stretch):
            pp[:, ids] = pp[:, ids] * torch.exp(dp[:, 3 + k] * .1)[:, None, None]
        return qq, pp, s[None].expand(T, -1, -1, -1)

    def project(self, P, yaw, m):
        """P (T,N,3) -> u, v, depth of shape (T,V,N)."""
        c, si = torch.cos(yaw)[None, :, None], torch.sin(yaw)[None, :, None]
        x = P[:, None, :, 0] * c + P[:, None, :, 2] * si
        z = -P[:, None, :, 0] * si + P[:, None, :, 2] * c
        y = P[:, None, :, 1]
        cp, sp = np.cos(PITCH), np.sin(PITCH)
        return m.cx + SCALE * x, m.cy - SCALE * (y * cp - z * sp), z * cp + y * sp

    def visible(self, u, v, d, m, thr=1.0):
        """Splat a depth buffer and keep points close to the front surface."""
        with torch.no_grad():
            B, N = u.shape
            ui, vi = u.round().long(), v.round().long()
            ok = (ui >= 1) & (ui < m.w - 1) & (vi >= 1) & (vi < m.h - 1)
            k = torch.where(ok, vi * m.w + ui, 0) + torch.arange(B, device=DEV)[:, None] * m.w * m.h
            z = torch.full((B * m.w * m.h,), -1e9, device=DEV)
            z.scatter_reduce_(0, k.flatten(), torch.where(ok, d, -1e9).flatten(), "amax")
            z = F.max_pool2d(z.view(B, 1, m.h, m.w), 3, 1, 1).view(-1)
            return ok & (d > z[k] - thr)

    def bake(self, movies):
        """Median colour per point from movies with known poses: [(movie, verts, frames, views)]."""
        num = []
        for m, P, frames, views in movies:
            yaw = torch.tensor([YAW0 + 2 * np.pi * v / m.angles for v in views], device=DEV, dtype=torch.float32)
            for f in frames:
                t = m.frame(f, views)
                u, v, d = (x[0] for x in self.project(P[f:f + 1], yaw, m))
                vis = self.visible(u, v, d, m)
                g = torch.stack([(u + .5) / m.w * 2 - 1, (v + .5) / m.h * 2 - 1], -1)[:, None]
                c = F.grid_sample(t["rgb"], g, align_corners=False)[:, :, 0].permute(0, 2, 1)
                num.append(torch.where(vis[..., None], c, float("nan")))
        self.colour = torch.nan_to_num(torch.cat(num).nanmedian(0).values, nan=0.2)

    def loss(self, P, tgt, yaw, m, sigma, chamfer=True):
        u, v, d = (x[0] for x in self.project(P[None], yaw, m))
        vis = self.visible(u, v, d, m)
        g = torch.stack([(u + .5) / m.w * 2 - 1, (v + .5) / m.h * 2 - 1], -1)[:, None]
        rgb = tgt["rgb"] if sigma == 0 else tgt["blur"][sigma]
        c = F.grid_sample(rgb, g, align_corners=False)[:, :, 0].permute(0, 2, 1)
        photo = ((c - self.colour).pow(2).sum(-1) + 1e-4).sqrt().clamp(max=0.6)
        photo = (photo * vis).sum() / vis.sum()
        out = F.grid_sample(tgt["out"][:, None], g, align_corners=False)[:, 0, 0]
        out = out.clamp(max=25).mean()
        cover = 0.
        if chamfer:
            pix = tgt["pix"]
            sub = slice(None, None, 6)
            D = torch.cdist(pix, torch.stack([u, v], -1)[:, sub])
            cover = D.min(-1).values.clamp(max=12).mean()
        return photo * 4 + out * 0.6 + cover * 0.35

    def prepare(self, m, f, views):
        t = m.frame(f, views)
        t["blur"] = {}
        for s in (2, 4):
            k = 2 * int(2.5 * s) + 1
            x = torch.arange(k, device=DEV) - k // 2
            g = torch.exp(-x.float().pow(2) / (2 * s * s)); g = g / g.sum()
            b = F.conv2d(t["rgb"], g.view(1, 1, 1, -1).expand(3, 1, 1, k), padding=(0, k // 2), groups=3)
            t["blur"][s] = F.avg_pool2d(F.conv2d(b, g.view(1, 1, -1, 1).expand(3, 1, k, 1), padding=(k // 2, 0), groups=3), 2, ceil_mode=False).half()
        t["rgb"], t["out"] = t["rgb"].half(), t["out"].half()
        pix = []
        for b in t["body"]:
            ys, xs = torch.nonzero(b, as_tuple=True)
            i = torch.randint(len(ys), (300,), device=DEV)
            pix.append(torch.cat([torch.stack([xs[i], ys[i]], -1).float(), t["rgb"][len(pix)][:, ys[i], xs[i]].T.float() * COLOUR_PX], -1))
        t["pix"] = torch.stack(pix)
        return t

    def points(self, base, w, dp):
        return self.rig.skin(self.rig.world(*self.pose(base, w, dp)), self.sel)

    def targets(self, m, frames, views):
        ts = [self.prepare(m, f, views) for f in frames]
        cat = lambda k: torch.cat([t[k] for t in ts])
        return dict(rgb=cat("rgb"), out=cat("out"), pix=cat("pix"), blur={s: torch.cat([t["blur"][s] for t in ts]) for s in (2, 4)})

    def clip_loss(self, P, tgt, yaw, m, sigma):
        """Per-frame loss for P (T,N,3) against targets stacked as T*V images."""
        T, V, N = len(P), len(yaw), P.shape[1]
        u, v, d = (x.reshape(T * V, N) for x in self.project(P, yaw, m))
        vis = self.visible(u, v, d, m)
        g = torch.stack([(u + .5) / m.w * 2 - 1, (v + .5) / m.h * 2 - 1], -1)[:, None]
        rgb = tgt["rgb"] if sigma == 0 else tgt["blur"][sigma]
        c = F.grid_sample(rgb, g, align_corners=False)[:, :, 0].permute(0, 2, 1)
        photo = ((c - self.colour).pow(2).sum(-1) + 1e-4).sqrt().clamp(max=0.6)
        photo = (photo * vis).sum(1) / vis.sum(1).clamp(min=1)
        out = F.grid_sample(tgt["out"][:, None], g, align_corners=False)[:, 0, 0].clamp(max=25).mean(1)
        feat = torch.cat([torch.stack([u, v], -1), (self.colour * COLOUR_PX).expand(T * V, -1, -1)], -1)[:, self.thin]
        cover = torch.cdist(tgt["pix"], feat).min(-1).values.clamp(max=40).mean(1)
        return (photo * 4 + out * 0.6 + cover * 0.25).view(T, V).mean(1)

    def refine(self, base, tgt, m, views, w0, dp0, schedule, smooth=0.3, lam=0.004):
        yaw = torch.tensor([YAW0 + 2 * np.pi * v / m.angles for v in views], device=DEV, dtype=torch.float32)
        tgt = dict(rgb=tgt["rgb"].float(), out=tgt["out"].float(), pix=tgt["pix"], blur={s: x.float() for s, x in tgt["blur"].items()})
        w, dp = w0.clone().requires_grad_(True), dp0.clone().requires_grad_(True)
        for sigma, steps, lr in schedule:
            opt = torch.optim.Adam([{"params": [w], "lr": lr}, {"params": [dp], "lr": lr * 8}])
            decay = 0.1 ** (1 / steps)
            for _ in range(steps):
                for g_ in opt.param_groups:
                    g_["lr"] *= decay
                L = self.clip_loss(self.points(base, w, dp), tgt, yaw, m, sigma)
                R = (self.stiff[:, None] * w.pow(2)).sum((1, 2)) * lam + dp[:, 3:].pow(2).sum(1) * .003
                S = 0.
                if len(w) > 2 and smooth:
                    S = ((w[2:] - 2 * w[1:-1] + w[:-2]).pow(2).sum() + (dp[2:] - 2 * dp[1:-1] + dp[:-2]).pow(2).sum() * .05) * smooth
                opt.zero_grad(); (L.sum() + R.sum() + S).backward(); opt.step()
        with torch.no_grad():
            L = self.clip_loss(self.points(base, w, dp), tgt, yaw, m, 0) + (self.stiff[:, None] * w.pow(2)).sum((1, 2)) * lam
        return w.detach(), dp.detach(), L

    def solve(self, base, tgt, m, views, rounds=15, log=print):
        """Track once, then let every frame borrow better poses from its neighbours."""
        T, V = len(tgt["rgb"]) // len(views), len(views)
        chunk = 34

        def batched(cw, cd, sched, smooth, start=0):
            parts = [(a, min(a + chunk, T)) for a in range(start, T, chunk)]
            if start:
                parts.insert(0, (0, start))
            got = [self.refine(base, cut(a, b), m, views, cw[a:b], cd[a:b], sched, smooth=smooth) for a, b in parts]
            return tuple(torch.cat(x) for x in zip(*got))

        cut = lambda a, b: dict(rgb=tgt["rgb"][a * V:b * V], out=tgt["out"][a * V:b * V], pix=tgt["pix"][a * V:b * V],
                                blur={s: x[a * V:b * V] for s, x in tgt["blur"].items()})
        w, dp = torch.zeros(1, len(JOINTS), 3, device=DEV), torch.zeros(1, 8, device=DEV)
        ws, ds = [], []
        for f in range(T):
            sched = [(4, 150, .05), (2, 80, .03)] if f == 0 else [(4, 15, .03), (2, 25, .03)]
            w, dp, L = self.refine(base, cut(f, f + 1), m, views, w, dp, sched, smooth=0)
            ws.append(w); ds.append(dp)
        w, dp = torch.cat(ws), torch.cat(ds)
        w, dp, L = batched(w, dp, [(2, 60, .03), (0, 60, .015)], .05)
        log("tracked mean %.3f max %.3f" % (L.mean(), L.max()))
        for k in range(rounds):
            shift = [0, 1, -1, 0, 3, -3, 0, 1, -1, 0, 2, -2, 0, 1, -1][k % 15]
            i = (torch.arange(T, device=DEV) + shift).clamp(0, T - 1)
            cw, cd = w[i].clone(), dp[i].clone()
            if shift == 0:
                limb = torch.randint(len(JOINTS), (T, 5), device=DEV)
                cw.scatter_add_(1, limb[..., None].expand(-1, -1, 3), torch.randn(T, 5, 3, device=DEV) * 0.4)
            if shift == 0 and k % 3 == 0:
                turn = torch.zeros(T, 3, device=DEV)
                turn[:, 1] = (torch.rand(T, device=DEV) - .5) * 2 * np.pi
                q0 = base[0][self.hip].expand(T, -1)
                old = qmul(q0, qexp(cw[:, 0]))
                inv0 = q0 * torch.tensor([-1., -1, -1, 1], device=DEV)
                cw[:, 0] = qlog(qmul(inv0, qmul(qexp(turn), old)))
            cw, cd, cl = batched(cw, cd, [(2, 30, .03), (0, 45, .015)], 0)
            better = cl < L
            w, dp, L = torch.where(better[:, None, None], cw, w), torch.where(better[:, None], cd, dp), torch.minimum(cl, L)
            log("round %d improved %d/%d mean %.3f max %.3f" % (k, better.sum(), T, L.mean(), L.max()))
        w, dp, L = batched(w, dp, [(0, 100, .01)], .1)
        return batched(w, dp, [(0, 60, .005)], .1, start=min(chunk // 2, T - 1))

    def fit(self, base, tgt, m, views, w0, dp0, schedule, prior=None, lam=0.02):
        yaw = torch.tensor([YAW0 + 2 * np.pi * v / m.angles for v in views], device=DEV, dtype=torch.float32)
        w, dp = w0.clone().requires_grad_(True), dp0.clone().requires_grad_(True)
        ref = prior if prior is not None else torch.zeros_like(w0)
        for sigma, steps, lr in schedule:
            opt = torch.optim.Adam([{"params": [w], "lr": lr}, {"params": [dp], "lr": lr * 8}])
            for i in range(steps):
                for g_ in opt.param_groups:
                    g_["lr"] = g_["lr"] * 0.985
                q, p, s = self.pose(base, w[None], dp[None])
                P = self.rig.skin(self.rig.world(q[0], p[0], s[0]), self.sel)
                L = self.loss(P, tgt, yaw, m, sigma)
                R = (self.stiff[:, None] * w.pow(2)).sum() * lam + ((w - ref).pow(2).sum() * lam * 0.5)
                opt.zero_grad(); (L + R).backward(); opt.step()
        return w.detach(), dp.detach(), float(L)
