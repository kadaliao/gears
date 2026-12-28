# Gears Mac 客户端

一个窗口，列出[商店页](https://kadaliao.github.io/gears/)上的全部产品，能在 Mac 上跑的 app 可以直接安装、更新、卸载。需要 macOS 14 及以上，不依赖 Homebrew。

## 一个 app 是怎么装进去的

1. 列表来自网站上的 `catalog.json`，打开时、按 ⌘R 时，以及窗口开着时每隔一阵会取一次。没有网络就用上次取到的。
2. 从这个 app 的 GitHub Release 下载 DMG，大小和 SHA-256 要和目录里写的一致。
3. DMG 里的 app，bundle id 和版本号要对得上，还必须是 Kada Liao 的 Developer ID 签名、经过 Apple 公证。Team ID 写死在客户端里，改目录改不掉它。
4. app 正在运行，就请它退出，不强杀。
5. 新旧版本用一次改名互换位置，原来在运行的再打开。前面任何一步失败，旧版都原样不动。

卸载是移到废纸篓，设置和数据留着。如果 app 是 Homebrew 装的，会顺带清掉 Homebrew 的记录，不然下次 `brew upgrade` 又会把它装回来。

命令行工具仍归 Homebrew 管：客户端只显示装了哪一版，并给出命令。

客户端用同样的办法更新自己，新版本信息在目录的 `client` 里。

## 开发

```sh
brew install xcodegen
cd mac
xcodegen generate
open Gears.xcodeproj
scripts/test.sh        # GearsKit 的测试
```

跟窗口无关的逻辑都在 `Packages/GearsKit`。Debug 版可以换一份目录、换一个安装位置，试的时候不碰 `/Applications`；参数写在 `App/Options.swift`，能用脚本做的操作写在 `App/Script.swift`。

```sh
Gears.app/Contents/MacOS/Gears --applications /tmp/apps --support /tmp/gears --script "loaded; install exit; wait; say; quit"
```

## 发版

1. 改 `project.yml` 里的 `MARKETING_VERSION` 和 `CURRENT_PROJECT_VERSION`。
2. 跑 `scripts/release.sh`：测试、编译、签名、公证，得到 `build/release/Gears-<版本>.dmg`。
3. 在本仓库发一个 `v<版本>` 的 Release，把 DMG 传上去。网站和目录 6 小时内自动带上新版本，想马上生效就跑 `gh workflow run deploy.yml`。
