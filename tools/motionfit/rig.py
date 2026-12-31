"""Skinned model from a gr2forge dump. Granny uses row vectors: v' = v @ inv_bind @ world."""
import json
import os
import numpy as np
import torch

DEV = "cuda"
# Work folder: dump/, sampled/, movies/, fits/ and weapons/ live here.
ROOT = os.path.join(os.environ["ZAG3D_WORK"], "")


def quat_mat(q):
    x, y, z, w = (q / q.norm(dim=-1, keepdim=True)).unbind(-1)
    # Row-vector form (transpose of the usual column-vector matrix).
    return torch.stack([
        1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w),
        2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w),
        2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)], -1).reshape(*q.shape[:-1], 3, 3)


class Rig:
    def __init__(self, name, skip=("Shadow", "Outline", "ForBow"), extra=None):
        d = json.load(open(f"{ROOT}dump/{name}.json"))
        self.bones = d["Skeletons"][0]["Bones"]
        self.names = [b["Name"] for b in self.bones]
        self.index = {n: i for i, n in enumerate(self.names)}
        self.parent = [b["ParentIndex"] for b in self.bones]
        t = lambda k: torch.tensor([b["Transform"][k] for b in self.bones], dtype=torch.float32, device=DEV)
        self.rest_q, self.rest_p, self.rest_s = t("orientation"), t("position"), t("scale_shear").reshape(-1, 3, 3)
        # Bones inherit identity members whose flags are clear.
        self.inv = torch.tensor([b["InverseWorldTransform"] for b in self.bones], dtype=torch.float32, device=DEV).reshape(-1, 4, 4)
        depth = [0] * len(self.parent)
        for i, par in enumerate(self.parent):
            depth[i] = depth[par] + 1 if par >= 0 else 0
        self.levels, prev = [], None
        for k in range(max(depth) + 1):
            ids = [i for i, x in enumerate(depth) if x == k]
            where = None if prev is None else torch.tensor([prev[self.parent[i]] for i in ids], device=DEV)
            self.levels.append((torch.tensor(ids, device=DEV), where))
            prev = {b: j for j, b in enumerate(ids)}
        V, F, BI, BW, UV, part, self.parts = [], [], [], [], [], [], []
        n = 0
        for m in d["Meshes"]:
            if any(s in m["Name"] for s in skip) or any(m["Name"] == p for p in self.parts):
                continue
            vs = m["PrimaryVertexData"]["Vertices"]
            bind = [self.index.get(b["BoneName"], -1) for b in m["BoneBindings"]]
            if -1 in bind:
                print("skip unbound", m["Name"], [b["BoneName"] for b in m["BoneBindings"]][:3])
                continue
            V += [v["Position"] for v in vs]
            UV += [v.get("TextureCoordinates0", [0, 0])[:2] for v in vs]
            if "BoneIndices" in vs[0]:
                BI += [[bind[i] for i in v["BoneIndices"]] for v in vs]
                BW += [[w / 255 for w in v["BoneWeights"]] for v in vs]
            else:
                BI += [[bind[0]] * 4 for _ in vs]
                BW += [[1, 0, 0, 0] for _ in vs]
            ix = m["PrimaryTopology"]["Indices16"] or m["PrimaryTopology"]["Indices"]
            tri = np.array(ix).reshape(-1, 3)
            F.append(tri[(tri < len(vs)).all(1)] + n)
            part += [len(self.parts)] * len(vs)
            self.parts.append(m["Name"])
            n += len(vs)
        f = lambda a, t=torch.float32: torch.tensor(np.array(a), dtype=t, device=DEV)
        self.v, self.uv, self.bw = f(V), f(UV), f(BW)
        self.bw = self.bw / self.bw.sum(1, keepdim=True)
        self.bi, self.part = f(BI, torch.long), f(part, torch.long)
        self.f = f(np.concatenate(F), torch.long)

    def load_motion(self, name):
        """Local transforms per frame, (T, bones, ...)."""
        d = json.load(open(f"{ROOT}sampled/{name}.json"))
        T = d["frames"]
        q = self.rest_q[None].repeat(T, 1, 1)
        p = self.rest_p[None].repeat(T, 1, 1)
        s = self.rest_s[None].repeat(T, 1, 1, 1)
        for tr in d["tracks"]:
            i = self.index.get(tr["name"])
            if i is not None:
                q[:, i] = torch.tensor(tr["orientation"], device=DEV)
                p[:, i] = torch.tensor(tr["position"], device=DEV)
                s[:, i] = torch.tensor(tr["scale_shear"], device=DEV).reshape(-1, 3, 3)
        return q, p, s

    def world(self, q, p, s):
        """(..., bones, 4, 4) world matrices."""
        r = s @ quat_mat(q)
        local = torch.zeros(*r.shape[:-2], 4, 4, device=DEV)
        local[..., :3, :3] = r
        local[..., 3, :3] = p
        local[..., 3, 3] = 1
        # Compose level by level: far fewer autograd nodes than bone by bone.
        done = [local[..., self.levels[0][0], :, :]]
        order = [self.levels[0][0]]
        for ids, where in self.levels[1:]:
            done.append(local[..., ids, :, :] @ done[-1][..., where, :, :])
            order.append(ids)
        return torch.cat(done, -3)[..., torch.argsort(torch.cat(order)), :, :]
    def skin(self, world, sel=None):
        m = self.inv @ world
        v, bi, bw = (self.v, self.bi, self.bw) if sel is None else (self.v[sel], self.bi[sel], self.bw[sel])
        h = torch.cat([v, torch.ones_like(v[:, :1])], 1)
        mm = m[..., bi, :, :]
        return ((h[:, None, None] @ mm)[..., 0, :3] * bw[..., None]).sum(-2)
