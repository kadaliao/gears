"""首页的齿轮组：排出一组真正咬合、互不碰撞的齿轮，并画出齿形。

长度单位是模数（m = 1）：齿数 N 的齿轮，节圆半径就是 N / 2。
同样的输入永远得到同样的排法，不会每次构建都变。
"""

import math
import random

ADDENDUM = 1.0  # 节圆到齿顶
DEDENDUM = 1.25  # 节圆到齿根
CLEARANCE = 0.7  # 不咬合的两个齿轮，齿顶之间至少留这么多


def _place(teeth, aspect, rng):
    """放一遍：从最大的开始，每个齿轮咬住一个已有的，挑离中心最近的位置。"""
    order = sorted(range(len(teeth)), key=lambda i: (-teeth[i], rng.random()))
    # 大的先放，但打乱一点，免得大齿轮总挤在正中
    for k in range(len(order) - 1):
        if rng.random() < 0.45:
            order[k], order[k + 1] = order[k + 1], order[k]
    placed = {order[0]: (0.0, 0.0, None, 0.0)}
    for i in order[1:]:
        r = teeth[i] / 2
        best = None
        for _ in range(70):
            p = rng.choice(list(placed))
            px, py, _, _ = placed[p]
            a = rng.uniform(0, math.tau)
            d = teeth[p] / 2 + r
            x, y = px + d * math.cos(a), py + d * math.sin(a)
            if any(
                math.hypot(x - qx, y - qy) < teeth[q] / 2 + r + 2 * ADDENDUM + CLEARANCE
                for q, (qx, qy, _, _) in placed.items()
                if q != p
            ):
                continue
            cost = max(abs(x) / aspect + r / aspect, abs(y) + r)
            if best is None or cost < best[0]:
                best = (cost, x, y, p, a)
        if best is None:
            return None
        placed[i] = best[1:]
    return placed


def layout(teeth, aspect, tries=500, seed=7):
    """返回 (宽, 高, [{x, y, parent, phase, dir}])，顺序和 teeth 一致。"""
    rng = random.Random(seed)
    best = None
    for _ in range(tries):
        placed = _place(teeth, aspect, rng)
        if placed is None:
            continue
        pad = ADDENDUM
        x0 = min(x - teeth[i] / 2 for i, (x, *_) in placed.items()) - pad
        x1 = max(x + teeth[i] / 2 for i, (x, *_) in placed.items()) + pad
        y0 = min(y - teeth[i] / 2 for i, (_, y, *_) in placed.items()) - pad
        y1 = max(y + teeth[i] / 2 for i, (_, y, *_) in placed.items()) + pad
        size = max((x1 - x0) / aspect, y1 - y0)
        if best is None or size < best[0]:
            best = (size, x0, y0, x1, y1, placed)
    if best is None:
        raise RuntimeError("排不出不碰撞的齿轮组，放宽 aspect 或减少齿数")
    _, x0, y0, x1, y1, placed = best

    gears = [None] * len(teeth)
    for i, (x, y, parent, angle) in placed.items():  # 父齿轮一定排在前面
        if parent is None:
            phase, direction = 0.0, 1
        else:
            # 啮合点上，一个是齿，另一个必须是槽
            p = gears[parent]
            phase = (
                angle
                + math.pi
                + teeth[parent] / teeth[i] * (angle - p["phase"])
                - math.pi / teeth[i]
            )
            direction = -p["dir"]
        gears[i] = {"x": x - x0, "y": y - y0, "parent": parent, "phase": phase, "dir": direction}
    return x1 - x0, y1 - y0, gears


def check(teeth, gears):
    """咬合的一对：中心距等于节圆半径之和、转向相反；其余的不能碰到。"""
    for i, a in enumerate(gears):
        for j in range(i):
            b = gears[j]
            d = math.hypot(a["x"] - b["x"], a["y"] - b["y"])
            meshed = a["parent"] == j or b["parent"] == i
            pitch = (teeth[i] + teeth[j]) / 2
            if meshed:
                assert abs(d - pitch) < 1e-6 and a["dir"] == -b["dir"], (i, j)
                t = math.atan2(b["y"] - a["y"], b["x"] - a["x"])
                fa = (t - a["phase"]) * teeth[i] / math.tau
                fb = (t + math.pi - b["phase"]) * teeth[j] / math.tau
                off = (fa + fb) % 1
                assert abs(off - 0.5) < 1e-6, (i, j, off)
            else:
                assert d >= pitch + 2 * ADDENDUM + CLEARANCE - 1e-6, (i, j, d)


def outline(n):
    """齿数 n 的齿轮外形，圆心在原点，第一个齿朝右。"""
    pitch = n / 2
    tip, root = pitch + ADDENDUM * 0.94, pitch - DEDENDUM
    # 半齿厚（弧长）：齿根宽、齿顶窄，节圆处略小于 π/4，留出齿侧间隙
    half = {root: 1.06, pitch: 0.70, tip: 0.34}
    out = []
    for k in range(n):
        c = math.tau * k / n
        pts = [(root, -1), (pitch, -1), (tip, -1), (tip, 1), (pitch, 1), (root, 1)]
        for m, (r, s) in enumerate(pts):
            a = c + s * half[r] / r
            cmd = "M" if not out else "L"
            if m == 0 and k:
                cmd = f"A{root:.2f} {root:.2f} 0 0 1 "
            out.append(f"{cmd}{r * math.cos(a):.2f} {r * math.sin(a):.2f}")
    return "".join(out) + f"A{root:.2f} {root:.2f} 0 0 1 {root * math.cos(-half[root] / root):.2f} {root * math.sin(-half[root] / root):.2f}Z"


if __name__ == "__main__":
    import time

    T = [28, 28, 22, 22, 22, 22, 18, 18, 18, 18, 18, 18, 14]
    for aspect in (2.7, 0.8):
        t = time.time()
        w, h, g = layout(T, aspect)
        check(T, g)
        print(f"aspect {aspect}: {w:.1f} × {h:.1f} = {w / h:.2f}, {time.time() - t:.1f}s")
