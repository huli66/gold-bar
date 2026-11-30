# GoldBar

在 Mac 菜单栏或 Windows 系统托盘查看浙商积存金、黄金 9999 和伦敦金。点击图标或菜单栏价格可以查看涨跌幅、最高价、最低价和推送连接状态。

**[下载最新版 GoldBar](https://github.com/huli66/gold-bar/releases/latest)**

| 平台 | 下载文件 | 安装与启动 |
| --- | --- | --- |
| Apple 芯片 Mac，macOS 13 或更高 | `*-macos-arm64.dmg` | 双击 DMG，把 GoldBar 拖进「应用程序」，然后从「应用程序」打开。金价显示在菜单栏。 |
| Windows x64 | `*-windows-amd64.zip` | 解压到固定文件夹，双击 `GoldBar.exe`。将鼠标移到任务栏托盘里的金色圆点上即可看价。 |

Mac 版使用临时签名，尚未经过 Apple 公证。如果首次打开时系统提示无法验证开发者，请先尝试打开一次，再到「系统设置 → 隐私与安全性」找到 GoldBar，选择「仍要打开」。

### 在 Mac 登录时启动

点击菜单栏金价，再点「登录时启动」。此项默认关闭，打勾表示已启用，再点一次即可关闭。如果菜单显示「待批准」，点「登录项待批准，前往系统设置…」完成授权。

### 本地构建

安装 Go（版本见 [go.mod](goldbar/go.mod)）。在 Mac 上安装 Xcode 命令行工具，并安装磁盘映像工具（`pipx install dmgbuild==1.6.7`），然后运行：

```sh
cd goldbar
./build.sh all
```

构建好的磁盘映像和 Windows 压缩包位于 `goldbar/dist/`。单平台构建、调试和发布流程见[打包说明](goldbar/打包说明.md)。

行情来自京东金融。项目附有[接口分析](京东金融金价接口分析.md)和 [MQTT 验证脚本](verify/mqtt_proto.js)。
