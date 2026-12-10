<div align="center">
  <img src="Sources/darkroom/Resources/AppIcon.png" width="128" height="128" alt="darkroom icon" />
  <h1>darkroom</h1>
  <p><a href="README.md">English</a> | <strong>简体中文</strong></p>
  <p>原生 macOS 胶片暗房应用，专为相机 RAW 原片提供选片、胶片调色与冲印导出体验。</p>
</div>

---

## 核心特色

### 46 款内置经典胶片
内置 Kodak、Fuji、Ilford、Agfa、Polaroid、Rollei、Lomography 七个品牌共 46 款经典胶片风格，涵盖彩色负片、反转片、一次成像与纯银盐黑白卷，支持收藏筛选与胶片浓度调节。

### 暗房调色与光学质感
面向主流相机 RAW 格式（NEF、ARW、CR2/CR3、RAF、DNG 等），提供贴近暗房流程的调色与光学控制：
- **色彩与光影**：曝光、对比度、高光与阴影细节调整、暗房 CMY 滤色头与色温/色调双模式、饱和度、RGB 影调曲线、胶片灰雾与高光暗部染色。
- **光学与颗粒**：高光光晕（红橙光晕 / 原色柔光 / 黑白银盐）、黑柔氛围、清晰度、锐度与去锐化、光学暗角，以及多档位胶片颗粒（支持在设置中自定义颗粒物理选项）。

### 模拟真实冲印
导出时可开启「模拟真实冲印」，无预览且每次不可复刻。成片会在导出时随机结合漏光、微尘、微纤维、显影不均与过片划痕，并为每张成片写入专属编号，还原暗房手工冲印的偶然性与独特性。

### 轻量化选片与导出
- **批次管理**：导入照片文件夹即建立一个工作批次，自动记忆进度与状态，处理归档后可随时移出工作台。
- **状态与安全清废**：支持精选、星级与「待冲印 / 已冲印」状态标记；清理废片前提供缩略图复核与单张捞回，确认后仅移入 macOS 系统废纸篓。
- **构图与导出**：提供经典画幅裁剪、90° 旋转与水平校准九宫格；导出支持默认目录、同名文件处理策略、画质优先的体积上限（MB），以及同时附带导出小尺寸副本（`_4k` / `_2048px` / `_1200px`）。

---

## 下载与安装

前往 [**GitHub Releases**](https://github.com/knwgo/darkroom/releases/latest) 下载最新的 `darkroom-v*-macos-arm64.zip`，解压后将 `darkroom.app` 拖入「应用程序」即可。

> 安装包采用本地自签名，首次打开如遇 macOS 安全拦截，在终端执行一次即可：
> ```bash
> xattr -cr /Applications/darkroom.app
> ```

---

## 技术栈与构建

使用 **Swift**、**SwiftUI**、**Metal** 与 **Core Image** 原生构建，无第三方运行时依赖，支持 macOS 14.0+。

```bash
git clone https://github.com/knwgo/darkroom.git
cd darkroom
./scripts/build-app.sh
open darkroom.app
```

---

## 开源协议与致谢

- **软件源码**：[MIT License](LICENSE)
- **内置胶片风格数据**：基于 **RawTherapee Film Simulation Collection (2015-09-20)** 制作，遵循 **CC BY-SA 4.0** 协议（原作者：Pat David、Pavlov Dmitry、Michael Ezra）。完整署名与商标说明见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。
