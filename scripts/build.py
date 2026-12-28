#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = ["jinja2>=3.1", "markdown-it-py>=3"]
# ///
"""用 apps/ 里的目录和 data/releases.json 生成整个网站，输出到 dist/。

    scripts/build.py

缺图、缺翻译、写错分组都会报错退出，不会生成半个网站。
"""

import json
import math
import re
import shutil
import sys
import tomllib
from datetime import date
from pathlib import Path

from jinja2 import Environment, FileSystemLoader, StrictUndefined

sys.path.insert(0, str(Path(__file__).parent))
import notes  # noqa: E402
import train  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "dist"
SITE_URL = "https://kadaliao.github.io/gears/"
GITHUB = "https://github.com/kadaliao"
TAP = "kadaliao/tap"
TEAM_ID = "HMDAVG9B8J"  # 开发者签名，客户端安装前用它核对
LANGS = ("en", "zh")
MATERIALS = ("steel", "brass", "bottle", "steel", "red")

S = tomllib.loads((ROOT / "site" / "strings.toml").read_text("utf-8"))


def load():
    releases = json.loads((ROOT / "data" / "releases.json").read_text("utf-8"))
    apps, errors = [], []
    for f in sorted((ROOT / "apps").glob("*/app.toml")):
        a = tomllib.loads(f.read_text("utf-8"))
        a["id"], a["dir"] = f.parent.name, f.parent
        if a["id"] not in releases:
            errors.append(f"{a['id']}: 还没有版本数据，先跑 scripts/sync.py {a['id']}")
            continue
        a["release"] = releases[a["id"]]
        if len(a["release"]["downloads"]) != len(a["downloads"]):
            errors.append(f"{a['id']}: 下载项改过了，重跑 scripts/sync.py {a['id']}")
            continue
        for d, r in zip(a["downloads"], a["release"]["downloads"]):
            d |= r
            if d["arch"] not in S["arch"].get(d["platform"], {}):
                errors.append(f"{a['id']}: 不认识的平台或架构 {d['platform']} / {d['arch']}")
        if a["group"] not in S["groups"]:
            errors.append(f"{a['id']}: 不认识的分组 {a['group']}")
        if not (a.get("cask") or a.get("formula")):
            errors.append(f"{a['id']}: cask 和 formula 至少写一个")
        texts = [a["tagline"], a["description"], *a["features"], *a["requires"]]
        texts += [s["alt"] for s in a.get("shots", [])]
        errors += [f"{a['id']}: 缺 {lg} 文字：{t}" for t in texts for lg in LANGS if not t.get(lg)]
        files = ["icon.webp"]
        for s in a.get("shots", []):
            files += [s["file"].replace("{lang}", lg) for lg in LANGS] + ([s["poster"]] if "poster" in s else [])
        errors += [f"{a['id']}: 找不到 {x}" for x in dict.fromkeys(files) if not (a["dir"] / x).exists()]
        apps.append(a)
    if errors:
        sys.exit("\n".join(errors))
    return apps


def webp_size(path):
    b = path.read_bytes()[:30]
    kind = b[12:16]
    if kind == b"VP8X":
        return 1 + int.from_bytes(b[24:27], "little"), 1 + int.from_bytes(b[27:30], "little")
    if kind == b"VP8L":
        n = int.from_bytes(b[21:25], "little")
        return 1 + (n & 0x3FFF), 1 + (n >> 14 & 0x3FFF)
    return int.from_bytes(b[26:28], "little") & 0x3FFF, int.from_bytes(b[28:30], "little") & 0x3FFF


def teeth_for(downloads):
    """只分四档，下载量日常波动不会让整组齿轮重排。"""
    return next(n for limit, n in ((1000, 28), (250, 22), (40, 18), (0, 14)) if downloads >= limit)


def gear_train(items, teeth, aspect):
    """items 是 app，teeth 是对应的齿数。返回模板直接能画的数据。"""
    w, h, gears = train.layout(teeth, aspect)
    train.check(teeth, gears)
    out, used = [None] * len(items), {}
    order = sorted(range(len(items)), key=lambda i: gears[i]["parent"] is not None)
    done = set()
    while len(done) < len(items):  # 从根往外分配颜色，相邻的不同色
        for i in order:
            g = gears[i]
            if i in done or (g["parent"] is not None and g["parent"] not in done):
                continue
            parent = out[g["parent"]]["material"] if g["parent"] is not None else None
            m = min((m for m in dict.fromkeys(MATERIALS) if m != parent),
                    key=lambda m: used.get(m, 0) / MATERIALS.count(m))
            used[m] = used.get(m, 0) + 1
            r = teeth[i] / 2
            bolts = round(teeth[i] / 4)
            out[i] = {
                "app": items[i], "n": teeth[i], "r": r, "x": round(g["x"], 3), "y": round(g["y"], 3),
                "dir": g["dir"], "phase": round(math.degrees(g["phase"]) % 360, 3), "material": m,
                "recess": r - 2.65, "icon": round(2 * (r - 2.65) * 0.94, 2),
                "bolts": [
                    (round((r - 1.95) * math.cos(math.tau * (k + 0.5) / bolts), 2),
                     round((r - 1.95) * math.sin(math.tau * (k + 0.5) / bolts), 2)) for k in range(bolts)
                ],
            }
            done.add(i)
    return {"w": round(w, 2), "h": round(h + 2.2, 2), "gears": out, "shapes": {n: train.outline(n) for n in sorted(set(teeth))}}


def fmt_date(iso, lang, year=True):
    d = date.fromisoformat(iso)
    if lang == "zh":
        return (f"{d.year}年" if year else "") + f"{d.month}月{d.day}日"
    return d.strftime("%b ") + str(d.day) + (f", {d.year}" if year else "")


def fmt_size(n):
    return f"{n / 1e6:.1f} MB" if n < 1e7 else f"{n / 1e6:.0f} MB"


def brew(app):
    """第一条是主命令，第二条（如果有）只装命令行。"""
    cmds = []
    if app.get("cask"):
        cmds.append(f"brew install --cask {TAP}/{app['cask']}")
    if app.get("formula"):
        cmds.append(f"brew install {TAP}/{app['formula']}")
    return cmds


def load_client():
    """Mac 客户端的最新版本；还没发布过就是 None。"""
    release = json.loads((ROOT / "data" / "releases.json").read_text("utf-8")).get("gears")
    if not release:
        return None
    c = tomllib.loads((ROOT / "mac" / "client.toml").read_text("utf-8"))
    return c["downloads"][0] | release["downloads"][0] | {"min_macos": c["min_macos"], "bundle_id": c["bundle_id"]}


def min_macos(a):
    """从“系统要求”里读最低系统版本，客户端靠它判断能不能装。"""
    for r in a["requires"]:
        if m := re.search(r"macOS (\d+(?:\.\d+)?)", r["en"]):
            return m[1]
    sys.exit(f"{a['id']}: requires 里没写需要 macOS 几")


FILE_KEYS = ("platform", "arch", "version", "url", "size", "sha256")


def catalog(apps, client):
    """给 Mac 客户端（mac/）读的目录。加字段不用动 schema；改掉或删掉字段才加一，旧客户端会提示更新自己。"""
    return {
        "schema": 1,
        "team_id": TEAM_ID,
        **({"client": {k: client[k] for k in FILE_KEYS}} if client else {}),
        "groups": [{"id": g, "title": {k: S["groups"][g][k] for k in LANGS}} for g in S["groups"]],
        "apps": [
            {
                "id": a["id"],
                "name": {"en": a["name"], "zh": a.get("name_zh", a["name"])},
                "tagline": a["tagline"],
                "group": a["group"],
                "version": a["release"]["version"],
                "date": a["release"]["date"],
                "bundle_id": a.get("bundle_id"),
                "cask": a.get("cask"),
                "formula": a.get("formula"),
                "requires": a["requires"],
                "min_macos": min_macos(a),
                "source": f"{GITHUB}/{a['repo']}",
                "page": f"{SITE_URL}{a['id']}/",
                "icon": f"{SITE_URL}assets/{a['id']}/icon.webp",
                "downloads": [
                    {k: d[k] for k in FILE_KEYS} for d in a["downloads"]
                ],
            }
            for a in apps
        ],
    }


def main():
    apps = load()
    client = load_client()
    apps.sort(key=lambda a: (list(S["groups"]).index(a["group"]), -a["release"]["download_count"], a["id"]))

    env = Environment(loader=FileSystemLoader(ROOT / "site" / "templates"), autoescape=True,
                      undefined=StrictUndefined, trim_blocks=True, lstrip_blocks=True)
    env.globals |= {"GITHUB": GITHUB, "SITE_URL": SITE_URL, "TAP": TAP, "brew": brew, "S": S}
    env.filters |= {"date": fmt_date, "filesize": fmt_size, "platform_name": lambda p, lang: S["platforms"][p][lang]}

    if DIST.exists():
        shutil.rmtree(DIST)
    (DIST / "assets").mkdir(parents=True)
    for f in ("style.css", "gears.js", "favicon.svg", "og.png"):
        if (ROOT / "site" / f).exists():
            shutil.copy(ROOT / "site" / f, DIST / "assets" / f)
    shutil.copytree(ROOT / "site" / "fonts", DIST / "assets" / "fonts")
    for a in apps:
        shutil.copytree(a["dir"], DIST / "assets" / a["id"], ignore=shutil.ignore_patterns("*.toml"))

    teeth = [teeth_for(a["release"]["download_count"]) for a in apps]
    trains = {"wide": gear_train(apps, teeth, 2.7), "tall": gear_train(apps, teeth, 0.82)}
    groups = [(g, [a for a in apps if a["group"] == g]) for g in S["groups"]]
    latest = sorted(apps, key=lambda a: a["release"]["published_at"], reverse=True)[:8]
    small = {a["id"]: gear_train(sib := [a] + [b for b in apps if b["group"] == a["group"] and b is not a],
                                 [26] + [14] * (len(sib) - 1), 1.35) for a in apps}

    pages = 0
    for lang in LANGS:
        t = S[lang]
        base = DIST if lang == "en" else DIST / lang

        def name(a, lang=lang):
            return a.get(f"name_{lang}", a["name"])

        def shots(a, lang=lang):
            out = []
            for s in a.get("shots", []):
                f = s["file"].replace("{lang}", lang)
                w, h = webp_size(a["dir"] / s.get("poster", f))
                out.append(s | {"src": f, "w": w, "h": h, "video": f.endswith(".mp4")})
            return out

        ctx = {"lang": lang, "t": t, "name": name, "shots": shots, "count": len(apps), "client": client}

        def write(dest, template, depth, **kw):
            nonlocal pages
            up = "../" * depth
            html = env.get_template(template).render(
                **ctx, **kw, root=up or "./", home=("../" * (depth - (lang == "zh"))) or "./")
            if "built-in method" in html or "object at 0x" in html:
                sys.exit(f"{dest}: 模板里有取错的值")
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_text(html, "utf-8")
            pages += 1

        d0 = 0 if lang == "en" else 1
        write(base / "index.html", "home.html", d0, path="", trains=trains, groups=groups, latest=latest)
        for a in apps:
            rel = [n | dict(zip(("html", "lang"), notes.render(n["body"], lang, n["version"], f"{GITHUB}/{a['repo']}")))
                   for n in a["release"]["notes"]]
            write(base / a["id"] / "index.html", "app.html", d0 + 1, path=f"{a['id']}/", app=a, notes=rel, train=small[a["id"]])

    html = env.get_template("404.html").render(lang="en", t=S["en"], zh=S["zh"], root="/gears/", home="/gears/", path="", name=None)
    (DIST / "404.html").write_text(html, "utf-8")
    (DIST / "catalog.json").write_text(json.dumps(catalog(apps, client), ensure_ascii=False, indent=1) + "\n", "utf-8")
    print(f"{len(apps)} 个产品，{pages} 个页面 → {DIST}")


if __name__ == "__main__":
    main()
