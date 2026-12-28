# Gears

我做的应用和工具的商店页，中英双语。每个产品的介绍只写在一个地方，版本号、下载地址、文件大小、校验值和更新说明都从 GitHub Releases 自动取。

```
apps/<id>/app.toml     一个产品的介绍、系统要求、下载文件名、截图
apps/<id>/             它的图标（icon.webp）、截图、演示视频
data/releases.json     各产品的最新版本，由 scripts/sync.py 写，不手改
site/                  模板、样式、交互、字体，页面上的固定文字在 strings.toml
scripts/sync.py        从 GitHub Releases 更新 data/releases.json
scripts/build.py       生成网站到 dist/
scripts/train.py       首页的齿轮怎么排、齿形怎么画
scripts/notes.py       整理发布说明：按语言过滤，去掉安装步骤
mac/                   Mac 客户端，见 mac/README.md
```

## 本地预览

```sh
scripts/sync.py        # 要登录过 gh
scripts/build.py       # 要有 uv
python3 -m http.server 8123 --directory dist
```

## 加一个产品

1. 建 `apps/<id>/`，照着别的 `app.toml` 写一份，放一张 384×384 的 `icon.webp`（四周留白和 macOS 图标一样）。
2. 跑 `scripts/sync.py <id>`，再跑 `scripts/build.py`。缺翻译、缺图、分组写错、Release 里找不到对应文件都会报错。

`app.toml` 里几个要留意的地方：

- `downloads` 的 `file` 是 Release 里的文件名，版本号写成 `{v}`。每个平台各找最近一个带着这个文件的版本，因为不是每次发版都带全所有平台。同一平台写在最前面、又没有 `label` 的，就是主下载按钮。
- `shots` 的文件名里写 `{lang}`，就按语言各用一张（`.en.webp` / `.zh.webp`）。
- `notes` 写装之前该知道的事。某种语言不需要说，就留空字符串。
- `requires` 里要有一条写明 `macOS N`，客户端靠它判断这台 Mac 能不能装。
- `cask` / `formula` 是 [homebrew-tap](https://github.com/kadaliao/homebrew-tap) 里的名字。

## 首页的齿轮

整组齿轮真的咬合：齿数决定大小，也决定转多快。齿数按下载量分四档（`build.py` 的 `teeth_for`），排法由 `train.py` 自动算，加减产品不用手调。构建时会检查每一对是否咬合、其余的有没有碰到。

## catalog.json

构建时一起生成，给 [Mac 客户端](mac/README.md)读：每个产品的 bundle id、版本、最低系统版本、下载地址、SHA-256，以及客户端自己的最新版本。加字段不影响旧客户端；要改掉或删掉已有字段，就把 `schema` 加一，旧客户端会提示先更新自己。

## 部署

`.github/workflows/deploy.yml`：推 `main` 就发布到 GitHub Pages，另外每 6 小时同步一次版本。

字体是 [Archivo](https://github.com/Omnibus-Type/Archivo)（OFL），只留了拉丁字母。
