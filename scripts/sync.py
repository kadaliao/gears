#!/usr/bin/env python3
"""从 GitHub Releases 取每个 app 的最新版本，写进 data/releases.json。

    scripts/sync.py            # 全部
    scripts/sync.py islander   # 只更新一个

只用标准库，通过 `gh api` 访问 GitHub。任何一个下载项找不到对应的文件就报错退出，不改数据文件。
"""

import json
import re
import subprocess
import sys
import tomllib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data" / "releases.json"
OWNER = "kadaliao"
KEEP_NOTES = 3
CLIENT = "gears"  # Mac 客户端自己，写在 mac/client.toml
# 自动更新用的差分包、校验文件之类，不算“有人下载了这个 app”
NOT_A_DOWNLOAD = re.compile(r"\.(delta|json|xml|sig|sha256|txt)$|SHA256SUMS|^x264-")


def load_apps():
    apps = {}
    for f in sorted((ROOT / "apps").glob("*/app.toml")):
        apps[f.parent.name] = tomllib.loads(f.read_text("utf-8"))
    apps[CLIENT] = tomllib.loads((ROOT / "mac" / "client.toml").read_text("utf-8"))
    return apps


def fetch(repo):
    out = subprocess.run(
        ["gh", "api", f"repos/{OWNER}/{repo}/releases?per_page=100"],
        capture_output=True, text=True, timeout=60,
    )
    if out.returncode:
        raise RuntimeError(f"{repo}: {out.stderr.strip()}")
    rs = [r for r in json.loads(out.stdout) if not r["draft"] and not r["prerelease"]]
    return sorted(rs, key=lambda r: r["published_at"], reverse=True)


def pattern(file):
    head, tail = file.split("{v}")
    return re.compile(re.escape(head) + r"(\d+(?:\.\d+)+)" + re.escape(tail) + r"\Z")


def resolve(app_id, app, releases):
    """每个下载项各找各的：最近一个带着这个文件的版本（各平台不一定同时发版）。"""
    downloads, errors = [], []
    for d in app["downloads"]:
        pat = pattern(d["file"])
        hit = next(
            ((r, a, m) for r in releases for a in r["assets"] if (m := pat.match(a["name"]))),
            None,
        )
        if not hit:
            errors.append(f"{app_id}: 没有哪个版本带着 {d['file']}")
            continue
        r, a, m = hit
        digest = a.get("digest") or ""
        if not digest.startswith("sha256:"):
            errors.append(f"{app_id}: {a['name']} 没有 sha256")
            continue
        downloads.append({
            "version": m.group(1),
            "url": a["browser_download_url"],
            "name": a["name"],
            "size": a["size"],
            "sha256": digest.removeprefix("sha256:"),
            "date": r["published_at"][:10],
        })
    total = sum(
        a["download_count"] for r in releases for a in r["assets"] if not NOT_A_DOWNLOAD.search(a["name"])
    )
    return {
        "version": releases[0]["tag_name"].removeprefix("v"),
        "date": releases[0]["published_at"][:10],
        "published_at": releases[0]["published_at"],
        "download_count": total,
        "downloads": downloads,
        "notes": [
            {
                "version": r["tag_name"].removeprefix("v"),
                "date": r["published_at"][:10],
                "url": r["html_url"],
                "body": (r["body"] or "").replace("\r\n", "\n"),
            }
            for r in releases[:KEEP_NOTES]
        ],
    }, errors


def main():
    apps = load_apps()
    only = sys.argv[1:]
    if unknown := set(only) - set(apps):
        sys.exit(f"目录里没有：{', '.join(sorted(unknown))}")
    old = json.loads(DATA.read_text("utf-8")) if DATA.exists() else {}
    picked = {k: v for k, v in apps.items() if not only or k in only}

    with ThreadPoolExecutor(8) as pool:
        releases = dict(zip(picked, pool.map(lambda a: fetch(a["repo"]), picked.values())))

    data = {k: old[k] for k in apps if k in old}
    errors = []
    for app_id, app in picked.items():
        if not releases[app_id]:
            if app_id == CLIENT:
                picked = {k: v for k, v in picked.items() if k != CLIENT}
                continue
            errors.append(f"{app_id}: 还没有正式版")
            continue
        data[app_id], errs = resolve(app_id, app, releases[app_id])
        errors += errs
    if errors:
        sys.exit("\n".join(errors))

    for app_id in picked:
        a, b = old.get(app_id, {}).get("version"), data[app_id]["version"]
        if a != b:
            print(f"{app_id}: {a or '新增'} → {b}" if a else f"{app_id}: {b}")
    DATA.parent.mkdir(exist_ok=True)
    DATA.write_text(json.dumps(dict(sorted(data.items())), ensure_ascii=False, indent=1) + "\n", "utf-8")


if __name__ == "__main__":
    main()
