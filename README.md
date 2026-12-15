<div align="center">
  <img src="Sources/darkroom/Resources/AppIcon.png" width="112" height="112" alt="darkroom icon" />
  <h1>darkroom</h1>
  <p><strong>简体中文</strong> ｜ <a href="README_EN.md">English</a></p>
  <p>原生 macOS 胶片暗房应用——专为相机 RAW 原片打造的选片、胶片调色与暗房冲印体验。</p>
  <p>
    <code>macOS 14.0+ (Apple Silicon)</code> · <code>Swift &amp; Metal 原生</code> · <code>49 款内置胶片</code> · <code>免费开源 MIT</code>
  </p>
  <p>
    <a href="https://cnb.cool/kaynw/darkroom/-/releases"><strong>国内高速下载（CNB）</strong></a>
    &nbsp;｜&nbsp;
    <a href="https://github.com/knwgo/darkroom/releases/latest"><strong>GitHub Releases</strong></a>
  </p>
  <br />
  <img src="docs/screenshots/darkroom.jpg" width="860" alt="darkroom 暗房主界面" />
</div>

---

## 下载与安装

1. 下载最新的 `darkroom-v*-macos-arm64.zip`：[**国内高速镜像（CNB）**](https://cnb.cool/kaynw/darkroom/-/releases) ｜ [**GitHub Releases**](https://github.com/knwgo/darkroom/releases/latest)。
2. 解压后将 `darkroom.app` 拖入「应用程序（Applications）」文件夹。

> [!IMPORTANT]
> **首次打开必看**：应用暂未购买 Apple 开发者公证，双击打开时 macOS 可能会提示<strong>「已损坏，无法打开」</strong>或<strong>「无法验证开发者」</strong>。打开系统自带的<strong>「终端（Terminal）」</strong>，复制粘贴下面这行命令并按回车，即可正常打开使用：
> ```bash
> xattr -cr /Applications/darkroom.app
> ```

---

## 产品特色

### 5000K 观片台与光学观片镜
导入相机 RAW 文件夹后，默认进入低眩光 5000K 背光观片台。每张底片以带透光齿孔、胶片品牌边码与拍摄日期的单帧 35mm 反转片呈现，竖构图自动旋转为竖向底片；支持随时开关灯箱背光、一键对照暗房成片与原片。

在观片台与暗房画布中均可呼出 **`2× / 4× / 8×` 圆形光学观片镜**，在不丢失整张构图全貌的前提下，随光标实时检视合焦锐度、高光光晕与银盐颗粒。

<p align="center">
  <img src="docs/screenshots/light-table.jpg" width="820" alt="5000K 反转片观片台与光学观片镜" />
</p>

---

### 49 款内置胶片与暗房光学
面向主流相机 RAW 格式（NEF、ARW、CR2/CR3、RAF、DNG 等），围绕真实的胶片色彩与光学质感打造：
- **49 款内置胶片风格**：包含 3 款保留原始色彩、仅赋予胶片高光滚降与减色法密度的 Darkroom 中性标准卷（`Neutral 100` / `Print 200` / `Slide 50`），以及 Kodak、Fuji、Ilford、Agfa、Polaroid、Rollei、Lomography 七个品牌共 46 款经典彩色负片、反转片、一次成像与纯银盐黑白卷，支持收藏筛选与胶片浓度调节。
- **胶片氛围**：内置**黑柔氛围**柔光晕染、**胶片灰雾**柔和抬升暗部，以及**高光光晕**（红橙光晕 / 原色柔光 / 黑白银盐自动适配）。
- **暗房显影与镜头质感**：提供暗房 CMY 滤色头与色温/色调双模式、曝光、对比度、HDR 高光与阴影恢复、RGB 影调曲线、高光暗部染色、清晰度、锐度与复古去锐化、光学暗角。

---

### 多维物理胶片颗粒
基于离散银盐晶粒结构与多档位感光度预设，还原不同感光度胶片的颗粒质感，并在偏好设置中开放四项独立的物理仿真控制——红绿蓝分层彩色颗粒、亮暗部真实颗粒分布、胶片光学微柔化（MTF），以及提亮暗部增强颗粒。

<p align="center">
  <img src="docs/screenshots/grain-settings.png" width="474" alt="胶片颗粒物理仿真设置" />
</p>

---

### 模拟真实冲印与成片样片
导出时可选择开启<strong>「模拟真实冲印」</strong>——无实时预览，且每一次冲印都不可复刻。导出瞬间会随机结合物理漏光、微尘、微纤维、显影不均与过片划痕，并为每张成片写入专属冲印编号与 EXIF 记录，还原暗房手工冲印的偶然性与独特性。

<p align="center">
  <img src="docs/screenshots/analog-print.jpg" width="460" alt="模拟真实冲印完成记录卡 Edition #0166" />
</p>

<p align="center">
  <img src="docs/screenshots/sample-print.jpg" width="820" alt="darkroom 冲印样片 Edition #0166" /><br />
  <sub>冲印样片 · Nikon Z7 II RAW · Kodak Portra 800 · Edition #0166（复合自然漏光 · 微尘 · 微纤维 · 边缘显影渐变）</sub>
</p>

---

### 轻量选片与导出
- **按次建卷，用完即走**：专为旅行、扫街、单次外拍这类实际场景设计——拖入一个照片文件夹就是一卷批次，自动记住选片和调色进度；归档后随时移出工作台，不建 Lightroom / Capture One 那样的庞大图库，保持轻量无负担。
- **顺手选片，误删兜底**：支持精选、星级以及「未标记 / 待冲印 / 已冲印」筛选；批量清理废片前会弹出缩略图复核，误标的片子可以随时捞回，确认后也只移入 macOS 废纸篓，不直接永久删除。
- **构图与社交分享导出**：内置经典画幅裁剪、90° 旋转与水平校准九宫格；导出全尺寸成片存档的同时，支持默认目录、同名策略与画质优先体积上限（MB），并可开启「同时附带导出」一份适合社交媒体高清分享的小尺寸副本（`_4k` / `_2048px` / `_1200px`），避免发图时被平台二次压糊。

---

## 技术栈与从源码构建

使用 **Swift**、**SwiftUI**、**Metal** 与 **Core Image** 原生构建，零第三方运行时依赖，支持 macOS 14.0+（Apple Silicon）。

```bash
git clone https://cnb.cool/kaynw/darkroom.git
# 或 GitHub：git clone https://github.com/knwgo/darkroom.git
cd darkroom
./scripts/build-app.sh
open darkroom.app
```

---

## 开源协议与致谢

- **软件源码**：[MIT License](LICENSE)
- **内置胶片风格数据**：基于 **RawTherapee Film Simulation Collection (2015-09-20)** 制作，遵循 **CC BY-SA 4.0** 协议（原作者：Pat David、Pavlov Dmitry、Michael Ezra）。完整署名与商标说明见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。
