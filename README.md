<div align="center">
  <img src="Sources/darkroom/Resources/AppIcon.png" width="128" height="128" alt="darkroom icon" />
  <h1>darkroom</h1>
  <p><strong>简体中文</strong> | <a href="README_EN.md">English</a></p>
  <p>原生 macOS 胶片暗房应用，专为相机 RAW 原片提供选片、胶片调色与冲印导出体验。</p>
  <br />
  <img src="docs/screenshots/darkroom.jpg" width="840" alt="darkroom 暗房主界面" />
</div>

---

## 下载与安装

1. 下载最新的 `darkroom-v*-macos-arm64.zip`：[**国内镜像（CNB）**](https://cnb.cool/kaynw/darkroom/-/releases) ｜ [**GitHub Releases**](https://github.com/knwgo/darkroom/releases/latest)。
2. 解压后将 `darkroom.app` 拖入「应用程序（Applications）」文件夹。

> [!IMPORTANT]
> **首次打开必看**：应用暂未购买 Apple 开发者公证，双击打开时 macOS 可能会提示<strong>「已损坏，无法打开」</strong>或<strong>「无法验证开发者」</strong>。打开系统自带的<strong>「终端（Terminal）」</strong>，复制粘贴下面这行命令并按回车，即可正常打开使用：
> ```bash
> xattr -cr /Applications/darkroom.app
> ```

---

## 核心特色

### 5000K 观片台与光学观片镜
- **反转片观片台**：切换到「观片台」即点亮低眩光 5000K 背光灯箱，以带透光齿孔与片边编号的单帧 35mm 反转片形式看图，竖构图自动旋转为竖向底片；支持随时开关灯箱背光，以及一键对照暗房成片与原片。
- **光学观片镜（`2× / 4× / 8×`）**：观片台与暗房画布均支持呼出圆形光学观片镜，在不丢失整张构图全貌的前提下随光标查看合焦锐度、高光光晕与银盐颗粒。

<p align="center">
  <img src="docs/screenshots/light-table.jpg" width="820" alt="5000K 反转片观片台" />
</p>

### 49 款内置胶片风格（含 3 款 Darkroom 内置标准卷）
包含 3 款保留原始色彩、仅赋予胶片高光滚降与减色法密度的 Darkroom 中性标准卷（`Neutral 100` / `Print 200` / `Slide 50`），以及 Kodak、Fuji、Ilford、Agfa、Polaroid、Rollei、Lomography 七个品牌共 46 款经典胶片风格，涵盖彩色负片、反转片、一次成像与纯银盐黑白卷，支持收藏筛选与胶片浓度调节。

### 胶片氛围、物理颗粒与暗房光学
面向主流相机 RAW 格式（NEF、ARW、CR2/CR3、RAF、DNG 等），围绕真实的胶片光学与质感打造：
- **胶片氛围**：**黑柔氛围**柔光晕染、**胶片灰雾**柔和抬升暗部，以及**高光光晕**（红橙光晕 / 原色柔光 / 黑白银盐自动适配）。
- **多维物理胶片颗粒**：离散银盐晶粒结构配合多档位感光度预设，支持在设置中独立控制多项物理模拟——红绿蓝分层彩色颗粒、亮暗部真实颗粒分布、胶片光学微柔化（MTF）以及提亮暗部/过曝迫冲增强颗粒。
- **暗房显影与镜头质感**：曝光、对比度、高光与阴影细节恢复、暗房 CMY 滤色头与色温/色调双模式、RGB 影调曲线、高光暗部染色、清晰度、锐度与复古去锐化、光学暗角。

### 模拟真实冲印
导出时可开启「模拟真实冲印」，无预览且每次不可复刻。成片会在导出时随机结合漏光、微尘、微纤维、显影不均与过片划痕，并为每张成片写入专属编号，还原暗房手工冲印的偶然性与独特性。

<p align="center">
  <img src="docs/screenshots/analog-print.jpg" width="460" alt="模拟真实冲印成片效果" />
</p>

### 轻量化选片与导出
- **批次管理**：导入照片文件夹即建立一个工作批次，自动记忆进度与状态，处理归档后可随时移出工作台。
- **状态与安全清废**：支持精选、星级与「待冲印 / 已冲印」状态标记；清理废片前提供缩略图复核与单张捞回，确认后仅移入 macOS 系统废纸篓。
- **构图与导出**：提供经典画幅裁剪、90° 旋转与水平校准九宫格；导出支持默认目录、同名文件处理策略、画质优先的体积上限（MB），以及同时附带导出小尺寸副本（`_4k` / `_2048px` / `_1200px`）。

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
