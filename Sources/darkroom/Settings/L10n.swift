import Foundation

enum L10n {
    enum Key {
        case contactSheet, darkroom, openFolder, openRAW, printExport, settings
        case before, after, reset, filmstrip
        case zoomFit, zoomIn, zoomOut, zoomReset
        case emptyTitle, emptySubtitle, emptyDropActiveTitle, openFolderBtn, openSingleRAWBtn
        case filterAll, filterPicked, filterUnflagged, filterRejected
        case minRatingAll, searchFilename, gridView, loupeView
        case pickAction, rejectAction, unflagAction, openInDarkroom, editedBadge, printedBadge
        case noMatchingFrames, cullingShortcutsHint
        case quickCullBtn, exitQuickCullBtn, autoAdvanceLabel, compareBtn, exitCompareBtn, addToCompareBtn, undoCullBtn
        case focusCullingHint, compareModeHint, cullingDoneTitle, cullingDoneSubtitle, openPickedInDarkroom, backToLightTable
        case stageEmulsion, stageDevelop, stageTone, stageEasel
        case filmStock, naturalRAW, naturalRAWDesc, importLUT, developerStrength, inputSpace
        case darkroomBuiltInBadge, stockTagNeutral, stockTagPrint, stockTagSlide
        case haldCategoryAll, haldCategoryColor, haldCategoryBW, favoritesFilter
        case halation, halationAmount, halationThreshold, halationRadius, halationModeClassic, halationModeBloom, filmAtmosphere, histogram
        case silverGrain, grainAmount, grainSize, grainRoughness, grainChroma
        case exposure, contrast, highlights, shadows, temperature, tint, saturation, doubleClickResetHint
        case opticsSection, clarity, sharpness, blackMist, vignette, filmFade, colorBalanceSection
        case colorBalanceModeCMY, colorBalanceModeTempTint, filterC, filterM, filterY
        case toneCurves, curveHint, splitToning, shadowTint, highlightTint, hue, balance
        case rotateCCW, rotateCW, straighten, filmFormat, cropFrame, doneCrop, doneCropHint
        case customAspectSection, addCustomAspect, addAction, aspectWidthPlaceholder, aspectHeightPlaceholder
        case customAspectInvalid, customAspectOutOfRange, customAspectDuplicate, deleteCustomAspectHelp
        case printOrderTitle, resolution, outputDimensions, colorSpace, jpegQuality
        case preserveEXIF, stripGPS, cancel, exportAction, exportingProgress, done
        case oneOfOneToggle, oneOfOneSubtitle, bathDeveloping, bathStop, bathFixing, bathReady, showInFinder, editionStamp, abortPrint
        case enableDevelopingTrayAnimationLabel
        case processBadgeBW, processBadgeC41, processBadgeECN2, processBadgeE6, processBadgeInstant
        case bwPhase1, bwPhase2, bwPhase3, bwPhase4
        case c41Phase1, c41Phase2, c41Phase3, c41Phase4
        case ecn2Phase1, ecn2Phase2, ecn2Phase3, ecn2Phase4
        case e6Phase1, e6Phase2, e6Phase3, e6Phase4
        case instantPhase1, instantPhase2, instantPhase3, instantPhase4
        case grainPhysicsSection, physicsNPS, physicsCrowded, physicsMTF, physicsPush
        case settingsTitle, languageLabel, appearanceSection
        case feedbackSection, enableSoundEffectsLabel, enableHapticsLabel
        case showFilmstripLabel, exportDefaultsSection, defaultColorSpaceLabel, defaultQualityLabel
        case resOriginal, res4K, resWebHD, resCompact, resCustom, customLongEdgeLabel, defaultResolutionLabel, defaultOneOfOneLabel
        case exportFolderLabel, defaultExportFolderLabel, askEveryTime, chooseFolderBtn
        case conflictPolicyLabel, conflictAppendSuffix, conflictOverwrite
        case limitFileSizeLabel, maxFileSizeMBLabel
        case companionExportToggle, companionResolutionLabel, companionLimitSizeLabel
        case catalogSection, clearCatalogCache, cacheClearedMsg
        case grainNone, grainFine100, grainClassic400, grainCoarse800, grainMono400
        case aspectOriginal, aspectFree, aspect3x2, aspect4x3, aspect1x1, aspect4x5, aspect16x9
        case menuWorkspace, menuDarkroom, toggleLoupeZoom, opticalLoupe, opticalLoupeHint
        case lightTableBacklight, lightTableBacklightHint, lightTableShowDeveloped, lightTableShowOriginal
        case activeRollsTitle, addRoll, rescanRoll, renameRoll, finishRoll, rollOffline, rollOfflineHint, renameRollPrompt
        case cleanRejectedBtn, rejectReviewTitle, rejectReviewNotice, rescuePhoto, moveToTrashAction, confirmTrashTitle, confirmTrashBtn, allRejectedRescued, toggleSidebar
        case notice, ok, decodingRAW, noRAWsFoundInDrop
    }

    static func text(_ key: Key, lang: AppLanguage) -> String {
        let pair = translations[key] ?? ("", "")
        return lang == .zhHans ? pair.0 : pair.1
    }

    private static let translations: [Key: (String, String)] = [
        .contactSheet: ("观片台", "Light Table"),
        .darkroom: ("暗房冲洗", "Darkroom"),
        .openFolder: ("打开文件夹...", "Open Folder..."),
        .openRAW: ("打开 RAW...", "Open RAW..."),
        .printExport: ("冲印导出", "Print & Export"),
        .settings: ("设置", "Settings"),
        .before: ("原片", "Original"),
        .after: ("成片", "Developed"),
        .reset: ("重置", "Reset"),
        .filmstrip: ("底片条", "Filmstrip"),
        .menuWorkspace: ("工作区", "Workspace"),
        .menuDarkroom: ("暗房", "Darkroom"),
        .toggleLoupeZoom: ("开关光学观片镜", "Toggle Optical Loupe"),
        .opticalLoupe: ("观片镜", "Optical Loupe"),
        .opticalLoupeHint: ("按 Z 开关观片镜 · 滚轮切换倍率", "Press Z to toggle Loupe · Scroll to change magnification"),
        .lightTableBacklight: ("灯箱", "Light Table"),
        .lightTableBacklightHint: ("开关 5000K 灯箱背光", "Toggle 5000K Light Table Backlight"),
        .lightTableShowDeveloped: ("成片", "Developed"),
        .lightTableShowOriginal: ("原片", "Original"),
        .activeRollsTitle: ("进行中批次", "Active Rolls"),
        .addRoll: ("导入新批次", "Add Roll"),
        .rescanRoll: ("重新扫描文件夹", "Rescan Folder"),
        .renameRoll: ("重命名批次...", "Rename Roll..."),
        .finishRoll: ("结案并移出工作台", "Finish & Remove from Bench"),
        .rollOffline: ("原文件夹已移走", "Folder Moved / Offline"),
        .rollOfflineHint: ("该批次的原始文件夹已不在原路径（可能已归档或拔出外置硬盘）。", "This folder is no longer at its original path (it may have been archived or disconnected)."),
        .renameRollPrompt: ("仅修改暗房内的批次名称，不会改动磁盘文件夹名。", "Only changes the label in darkroom; your folder on disk is untouched."),
        .cleanRejectedBtn: ("清理废片", "Clean Rejected"),
        .rejectReviewTitle: ("废片清理复核", "Review Rejected RAWs"),
        .rejectReviewNotice: ("以下 RAW 原片将移入 macOS 系统废纸篓，不会永久抹除，仍可在访达废纸篓中找回。", "These RAW originals will be moved to the macOS Trash (not permanently erased) and can still be restored from Finder."),
        .rescuePhoto: ("捞回", "Keep"),
        .moveToTrashAction: ("移入系统废纸篓", "Move to Trash"),
        .confirmTrashTitle: ("确认将废片移入废纸篓？", "Move Rejected RAWs to Trash?"),
        .confirmTrashBtn: ("确认移入废纸篓", "Move to Trash"),
        .allRejectedRescued: ("没有待清理的废片了", "No rejected photos remaining"),
        .toggleSidebar: ("显示/隐藏批次侧边栏", "Toggle Rolls Sidebar"),
        .zoomFit: ("适应", "Fit"),
        .zoomIn: ("放大", "Zoom In"),
        .zoomOut: ("缩小", "Zoom Out"),
        .zoomReset: ("重置缩放", "Reset Zoom"),

        .emptyTitle: ("放入一卷底片，开始暗房冲洗", "Load a Roll. Enter the Darkroom."),
        .emptySubtitle: (
            "拖入相机 RAW 文件夹或单张原片即可开始。",
            "Drop a folder of camera RAWs or a single frame to begin."
        ),
        .emptyDropActiveTitle: ("松开即刻上卷", "Release to Load Roll"),
        .openFolderBtn: ("导入底片文件夹", "Open RAW Folder"),
        .openSingleRAWBtn: ("打开单张原片", "Open Single RAW"),

        .filterAll: ("全部", "All"),
        .filterPicked: ("精选", "Picked"),
        .filterUnflagged: ("未标记", "Unflagged"),
        .filterRejected: ("废片", "Rejected"),
        .minRatingAll: ("全部星级", "All Stars"),
        .searchFilename: ("搜索文件名...", "Search filename..."),
        .gridView: ("网格", "Grid"),
        .loupeView: ("灯箱", "Slide"),
        .pickAction: ("精选 (P)", "Pick (P)"),
        .rejectAction: ("废片 (X)", "Reject (X)"),
        .unflagAction: ("取消标记 (U)", "Unflag (U)"),
        .openInDarkroom: ("进入暗房", "Open in Darkroom"),
        .editedBadge: ("待冲印", "Ready to Print"),
        .printedBadge: ("已冲印", "Printed"),
        .noMatchingFrames: ("当前筛选条件下没有照片", "No photos match the current filter"),
        .cullingShortcutsHint: (
            "快捷键：←/→ 切换  •  P 精选  •  X 废片  •  U 清除  •  1-5 星级  •  C 并排对比  •  F 快速选片",
            "Shortcuts: ←/→ Navigate  •  P Pick  •  X Reject  •  U Unflag  •  1-5 Stars  •  C Compare  •  F Quick Cull"
        ),
        .quickCullBtn: ("快速选片", "Quick Cull"),
        .exitQuickCullBtn: ("退出选片", "Exit Cull"),
        .autoAdvanceLabel: ("自动过片", "Auto-Advance"),
        .compareBtn: ("并排对比", "Compare"),
        .exitCompareBtn: ("退出对比", "Done Compare"),
        .addToCompareBtn: ("加入下一张", "Add Next"),
        .undoCullBtn: ("撤销", "Undo"),
        .focusCullingHint: (
            "P / ↑ 精选并过片  •  X / ↓ 废片并过片  •  → 跳过  •  C 连拍并排对比  •  Z 观片镜  •  Esc 退出",
            "P / ↑ Pick & Next  •  X / ↓ Reject & Next  •  → Skip  •  C Compare Burst  •  Z Loupe  •  Esc Exit"
        ),
        .compareModeHint: (
            "1-4 选中底片  •  X 淘汰废片  •  P 收入精选  •  Z 同步观片镜  •  + 加入下一张  •  C / Esc 返回",
            "1-4 Select  •  X Eliminate  •  P Pick  •  Z Synced Loupe  •  + Add Next  •  C / Esc Exit"
        ),
        .cullingDoneTitle: ("本轮过片完成", "Culling Pass Complete"),
        .cullingDoneSubtitle: ("你可以直接复核清理废片，或进入暗房冲洗精选底片。", "Review and trash rejects, or jump straight into the darkroom with your picks."),
        .openPickedInDarkroom: ("冲洗精选底片", "Develop Picks"),
        .backToLightTable: ("返回观片台", "Back to Light Table"),

        .stageEmulsion: ("胶片", "Film"),
        .stageDevelop: ("显影", "Develop"),
        .stageTone: ("影调", "Tone"),
        .stageEasel: ("构图", "Crop"),

        .filmStock: ("胶片风格", "Film Stock"),
        .naturalRAW: ("原片直出", "Original RAW"),
        .darkroomBuiltInBadge: ("内置标准", "BUILT-IN"),
        .stockTagNeutral: ("中性", "NEUTRAL"),
        .stockTagPrint: ("相纸", "PRINT"),
        .stockTagSlide: ("反转", "SLIDE"),
        .naturalRAWDesc: ("不套用胶片滤镜", "No film look"),
        .importLUT: ("导入 .cube / .3dl / HaldCLUT", "Import .cube / .3dl / HaldCLUT"),
        .developerStrength: ("胶片浓度", "Film Strength"),
        .inputSpace: ("输入色彩空间", "Input Space"),
        .haldCategoryAll: ("全部", "All"),
        .haldCategoryColor: ("彩色", "Color"),
        .haldCategoryBW: ("黑白", "B&W"),
        .favoritesFilter: ("收藏", "Favorites"),
        .halation: ("高光光晕", "Halation"),
        .halationAmount: ("高光光晕", "Halation"),
        .halationThreshold: ("触发亮度", "Threshold"),
        .halationRadius: ("光晕范围", "Spread"),
        .halationModeClassic: ("红橙光晕", "Red Glow"),
        .halationModeBloom: ("原色柔光", "Soft Bloom"),
        .filmAtmosphere: ("胶片氛围", "Film Atmosphere"),
        .histogram: ("直方图", "Histogram"),
        .silverGrain: ("胶片颗粒", "Film Grain"),
        .grainAmount: ("颗粒强度", "Amount"),
        .grainSize: ("颗粒大小", "Size"),
        .grainRoughness: ("粗糙感", "Roughness"),
        .grainChroma: ("彩色颗粒", "Color Grain"),
        .grainNone: ("关闭", "Off"),
        .grainFine100: ("细腻 ISO 100", "Fine ISO 100"),
        .grainClassic400: ("经典 ISO 400", "Classic ISO 400"),
        .grainCoarse800: ("粗犷 ISO 800", "Coarse ISO 800"),
        .grainMono400: ("黑白颗粒 400", "B&W Grain 400"),

        .exposure: ("曝光", "Exposure"),
        .contrast: ("对比度", "Contrast"),
        .highlights: ("高光", "Highlights"),
        .shadows: ("阴影", "Shadows"),
        .temperature: ("色温", "Temperature"),
        .tint: ("色调", "Tint"),
        .saturation: ("饱和度", "Saturation"),
        .opticsSection: ("镜头与质感", "Optics & Texture"),
        .clarity: ("清晰度", "Clarity"),
        .sharpness: ("锐度 / 去锐化", "Sharpness"),
        .blackMist: ("黑柔氛围", "Black Mist"),
        .vignette: ("光学暗角", "Lens Vignette"),
        .filmFade: ("胶片灰雾", "Film Fade"),
        .colorBalanceSection: ("色彩平衡", "Color Balance"),
        .doubleClickResetHint: ("双击参数名可恢复默认", "Double-click label to reset"),
        .colorBalanceModeCMY: ("暗房滤色 (CMY)", "Darkroom CMY"),
        .colorBalanceModeTempTint: ("色温 / 色调", "Temp / Tint"),
        .filterC: ("红 ↔ 青 (C)", "Red ↔ Cyan (C)"),
        .filterM: ("绿 ↔ 品红 (M)", "Green ↔ Magenta (M)"),
        .filterY: ("蓝 ↔ 黄 (Y)", "Blue ↔ Yellow (Y)"),

        .toneCurves: ("影调曲线", "Tone Curve"),
        .curveHint: ("点击/拖拽调整曲线 • 双击控制点删除", "Click/drag to shape • Double-click point to remove"),
        .splitToning: ("高光暗部染色", "Split Toning"),
        .shadowTint: ("暗部染色", "Shadows"),
        .highlightTint: ("高光染色", "Highlights"),
        .hue: ("色相", "Hue"),
        .balance: ("过渡平衡", "Balance"),

        .rotateCCW: ("左转 90°", "Rotate Left"),
        .rotateCW: ("右转 90°", "Rotate Right"),
        .straighten: ("旋转微调", "Straighten"),
        .filmFormat: ("画幅比例", "Aspect Ratio"),
        .cropFrame: ("裁剪画面", "Crop"),
        .doneCrop: ("完成裁剪", "Done"),
        .doneCropHint: ("按回车完成裁剪 · Esc 取消", "Press Return to apply crop · Esc to cancel"),
        .customAspectSection: ("自定义比例", "Custom"),
        .addCustomAspect: ("添加自定义比例", "Add Custom Ratio"),
        .addAction: ("添加", "Add"),
        .aspectWidthPlaceholder: ("宽", "W"),
        .aspectHeightPlaceholder: ("高", "H"),
        .customAspectInvalid: ("请输入有效的正数宽高", "Enter valid positive numbers"),
        .customAspectOutOfRange: ("比例需在 1:10 至 10:1 之间", "Ratio must be between 1:10 and 10:1"),
        .customAspectDuplicate: ("该画幅比例已存在", "This aspect ratio already exists"),
        .deleteCustomAspectHelp: ("删除此自定义比例", "Remove custom ratio"),
        .aspectOriginal: ("原图比例", "Original"),
        .aspectFree: ("自由裁剪", "Free"),
        .aspect3x2: ("3:2 · 经典胶片", "3:2 · 35mm"),
        .aspect4x3: ("4:3 · 中画幅", "4:3 · 645"),
        .aspect1x1: ("1:1 · 方形", "1:1 · Square"),
        .aspect4x5: ("4:5 · 人像", "4:5 · Portrait"),
        .aspect16x9: ("16:9 · 宽画幅", "16:9 · Wide"),

        .printOrderTitle: ("冲印导出", "Print & Export"),
        .resolution: ("导出尺寸", "Resolution"),
        .outputDimensions: ("预计分辨率", "Output Size"),
        .colorSpace: ("色彩空间", "Color Space"),
        .jpegQuality: ("图片画质", "JPEG Quality"),
        .preserveEXIF: ("保留拍摄参数 (EXIF)", "Keep Camera Info (EXIF)"),
        .stripGPS: ("清除拍摄地点 (GPS)", "Remove Location (GPS)"),
        .cancel: ("取消", "Cancel"),
        .exportAction: ("导出照片...", "Export JPEG..."),
        .exportingProgress: ("正在冲印导出...", "Developing & exporting..."),
        .done: ("完成", "Done"),
        .oneOfOneToggle: ("模拟真实冲印", "Analog Lab Print"),
        .oneOfOneSubtitle: (
            "模拟暗房手工冲洗的随机漏光、微尘、划痕与显影不均，无预览、每张独一无二",
            "Simulates analog lab light leaks, dust, scratches & uneven bath — no preview, one of a kind"
        ),
        .bathDeveloping: ("正在显影...", "Developing..."),
        .bathStop: ("正在停显...", "Stop Bath..."),
        .bathFixing: ("正在定影...", "Fixing..."),
        .bathReady: ("冲印完成", "Print Ready"),
        .showInFinder: ("在访达中显示", "Show in Finder"),
        .editionStamp: ("编号", "EDITION"),
        .abortPrint: ("中止冲印", "Abort Print"),
        .enableDevelopingTrayAnimationLabel: ("暗房显影盘浮现动效", "Developing Tray Reveal Animation"),
        .processBadgeBW: ("B&W · 银盐放相", "B&W · SILVER GELATIN"),
        .processBadgeC41: ("C-41 · 彩色暗房", "C-41 · RA-4 COLOR"),
        .processBadgeECN2: ("ECN-2 · 电影暗房", "ECN-2 · CINEMA LAB"),
        .processBadgeE6: ("E-6 · 反转冲印", "E-6 · REVERSAL"),
        .processBadgeInstant: ("INSTANT · 乳剂显影", "INSTANT · DIFFUSION"),
        .bwPhase1: ("浸入银盐显影液...", "Immersing in Silver Developer..."),
        .bwPhase2: ("红安全灯 · 暗部潜影正在析出...", "Safelight · Latent Silver Emerging..."),
        .bwPhase3: ("酸性停显与海波定影中...", "Stop Bath & Hypo Fixing..."),
        .bwPhase4: ("水洗完成 · 5000K 审片灯亮起", "Washed · 5000K Viewing Light On"),
        .c41Phase1: ("浸入 C-41 彩色显影液...", "Immersing in Color Developer..."),
        .c41Phase2: ("三层乳剂发色 · 染料偶合中...", "Coupler Dye Development..."),
        .c41Phase3: ("漂白除银与定影（Bleach-Fix）...", "Bleach-Fix Clearing Silver..."),
        .c41Phase4: ("水洗稳定 · 5000K 审片灯亮起", "Stabilized · 5000K Viewing Light"),
        .ecn2Phase1: ("ECN-2 碱性预浴 · 溶解防光晕碳层（Remjet）...", "ECN-2 Pre-Bath · Dissolving Remjet Backing..."),
        .ecn2Phase2: ("CD-3 电影显影 · 三层染料偶合中...", "CD-3 Cinema Developer · Coupler Dyes..."),
        .ecn2Phase3: ("停显与漂白定影（Bleach-Fix）...", "Stop Bath & Bleach-Fix Clearing..."),
        .ecn2Phase4: ("水洗稳定 · 5000K 电影审片灯亮起", "Stabilized · 5000K Cinema Light On"),
        .e6Phase1: ("E-6 首次显影（黑白负像）...", "E-6 First Developer (B&W)..."),
        .e6Phase2: ("化学反转曝光（Reversal）...", "Chemical Reversal Exposure..."),
        .e6Phase3: ("E-6 彩色显影与漂白定影...", "Color Developer & Bleach-Fix..."),
        .e6Phase4: ("5000K 观片灯箱背光点亮", "5000K Light Table Backlit"),
        .instantPhase1: ("滚轴碾压药包 · 乳剂涂布...", "Spreading Developer Paste..."),
        .instantPhase2: ("乳浊层自显影 · 潜影浮现...", "Emulsion Diffusion Developing..."),
        .instantPhase3: ("乳浊雾消散 · 色彩稳定中...", "Opacifier Clearing · Colors Settling..."),
        .instantPhase4: ("显影完成 · 编号落印", "Print Developed · Stamping Edition"),
        .grainPhysicsSection: ("胶片颗粒物理仿真", "Film Grain Physics"),
        .physicsNPS: ("红绿蓝分层彩色颗粒", "Multi-Layer Color Grain"),
        .physicsCrowded: ("亮暗部真实颗粒分布", "Natural Tone Grain Curve"),
        .physicsMTF: ("胶片光学微柔化 (MTF)", "Optical Micro-Softening (MTF)"),
        .physicsPush: ("提亮暗部增强颗粒", "Shadow & Push Grain Boost"),

        .settingsTitle: ("偏好设置", "Settings"),
        .languageLabel: ("界面语言", "Language"),
        .appearanceSection: ("界面显示", "Interface"),
        .feedbackSection: ("暗房反馈", "Darkroom Feedback"),
        .enableSoundEffectsLabel: ("机械与暗房微音效", "Subtle Mechanical Sounds"),
        .enableHapticsLabel: ("触控板触觉反馈", "Trackpad Haptic Feedback"),
        .showFilmstripLabel: ("底部显示胶片预览条", "Show Bottom Filmstrip"),
        .exportDefaultsSection: ("默认冲印导出", "Default Export"),
        .defaultColorSpaceLabel: ("默认色彩空间", "Default Color Space"),
        .defaultQualityLabel: ("默认图片画质", "Default JPEG Quality"),
        .resOriginal: ("原始尺寸", "Original Size"),
        .res4K: ("4K 高清 (3840px)", "4K (3840px)"),
        .resWebHD: ("网络高清 (2048px)", "Web HD (2048px)"),
        .resCompact: ("轻量分享 (1200px)", "Compact (1200px)"),
        .resCustom: ("自定义尺寸", "Custom Size"),
        .customLongEdgeLabel: ("长边像素 (px)", "Long Edge (px)"),
        .defaultResolutionLabel: ("默认导出尺寸", "Default Resolution"),
        .defaultOneOfOneLabel: ("默认开启模拟真实冲印", "Default Analog Lab Print"),
        .exportFolderLabel: ("导出文件夹", "Export Folder"),
        .defaultExportFolderLabel: ("默认导出文件夹", "Default Export Folder"),
        .askEveryTime: ("每次导出时选择", "Ask Every Time"),
        .chooseFolderBtn: ("选择...", "Choose..."),
        .conflictPolicyLabel: ("同名文件处理", "If File Exists"),
        .conflictAppendSuffix: ("自动加后缀保留", "Keep Both (Add Suffix)"),
        .conflictOverwrite: ("替换原文件", "Replace Existing"),
        .limitFileSizeLabel: ("限制图片体积", "Limit File Size"),
        .maxFileSizeMBLabel: ("最大体积 (MB)", "Max Size (MB)"),
        .companionExportToggle: ("同时附带导出", "Also Export Second Copy"),
        .companionResolutionLabel: ("附带导出尺寸", "Second Copy Size"),
        .companionLimitSizeLabel: ("限制附带文件体积", "Limit Second Copy Size"),
        .catalogSection: ("缓存管理", "Cache"),
        .clearCatalogCache: ("清空本地选片与修图缓存", "Clear Local Cache"),
        .cacheClearedMsg: ("缓存已清空", "Cache cleared."),

        .notice: ("提示", "Notice"),
        .ok: ("好", "OK"),
        .decodingRAW: ("正在读取 RAW 原片...", "Loading RAW photo..."),
        .noRAWsFoundInDrop: (
            "未发现支持的 RAW 照片（支持 NEF / ARW / CR2 / CR3 / RAF / DNG 等）。",
            "No supported RAW photos found (NEF / ARW / CR2 / CR3 / RAF / DNG)."
        )
    ]
}
