# Freeze 代码架构与维护手册

## 1. 项目概览

**Freeze**（Bundle ID：`com.kiu.freeze`）是一款纯原生 macOS 14+（`arm64`）菜单栏截图与贴图工具，采用 Swift + AppKit + ScreenCaptureKit 构建，零第三方依赖，编译产物约 `1.1 MB`、代码总量约 `4.5k` 行。

核心能力简述：支持全局快捷键唤起（默认 `Fn + ⌘ + A`）、窗口自动吸附、选区微调与放大镜取色、常用标注（矩形/圆/表情/箭头/画笔/马赛克/文字）、原生可缩放屏幕钉图、无损 PNG 导出及 Retina 剪贴板输出。

---

## 2. 目录与 SwiftPM Target 组织

项目采用 **Library + Thin Executable + Unit Tests** 三段式 SwiftPM 结构（[Package.swift](Package.swift)），将除进程入口外的全部业务逻辑放在 `LiteShotLib` 库中，确保核心模块可直接被 `XCTest` 实例化和测试（无需拉起完整 `.app` 进程）。

```text
/Users/kiu/Documents/截图APP/
├── Package.swift                                    # SwiftPM 清单 (swift-tools-version: 5.9, macOS 14+)
├── Resources/
│   └── Info.plist                                   # LSUIElement=true, com.kiu.freeze, 屏幕录制权限描述
├── Sources/
│   ├── LiteShot/
│   │   └── main.swift                               #   9L  入口：MainActor.assumeIsolated 启动 AppDelegate
│   └── LiteShotLib/
│       ├── App/
│       │   ├── AppDelegate.swift                    # 307L  生命周期、权限校验、截图/保存/钉图协调与 Toast
│       │   └── MenuBarController.swift              #  71L  NSStatusItem 菜单栏常驻图标与动态菜单
│       ├── Core/
│       │   ├── HotKeyManager.swift                  # 400L  全局快捷键双引擎 (CGEventTap + Carbon) 与持久化
│       │   ├── ScreenCaptureService.swift           # 164L  ScreenCaptureKit 单帧抓屏、PNG 编码与剪贴板输出
│       │   └── WindowDetector.swift                 #  99L  CGWindowList 窗口探测与 CG/AppKit 坐标转换
│       ├── Annotation/
│       │   ├── AnnotationModel.swift                # 155L  标注工具枚举、预设参数、数据模型与拖拽命中边界
│       │   └── AnnotationRenderer.swift             # 334L  CoreGraphics/CoreImage 所见即所得绘制与 Retina 导出
│       └── UI/
│           ├── CaptureOverlayWindow.swift           # 213L  无边框冻结覆层窗口、GPU 底图承载与工具栏智能定位
│           ├── SelectionCanvasView.swift            #1026L  全屏交互画布（吸附、8控点、放大镜、标注与内联文字）
│           ├── FloatingToolbarView.swift            # 730L  微信风格双层浮动工具栏（主工具栏 + 动态参数子栏）
│           ├── ToolbarIcons.swift                   # 259L  全套矢量绘制图标（含菜单栏剪刀与工具栏按钮）
│           ├── PinWindow.swift                      # 472L  原生可缩放钉图 NSWindow + PinWindowManager
│           └── PreferencesWindow.swift              # 273L  快捷键录制、开机自启 (SMAppService)、保存目录与权限面板
├── Tests/
│   └── LiteShotTests/
│       └── LiteShotTests.swift                      # 7 个核心单元测试
└── scripts/
    ├── generate_icon.swift                          # 程序化生成 10 档分辨率 AppIcon.icns（冰白圆角矩形 + 剪刀）
    ├── build_app.sh                                 # Release 编译、组装 Freeze.app、自动检测证书签名
    └── install.sh                                   # 构建并替换安装到 /Applications/Freeze.app
```

> 注：由于前期项目暂定名为 `LiteShot`，底层目录与库 Target 名沿用了 `LiteShot` / `LiteShotLib`；对外应用名、可执行文件、Bundle ID、签名证书名与输出 `.app` 均已统一为 **Freeze**（`com.kiu.freeze`）。

---

## 3. 整体架构与一次截图的完整数据流

```mermaid
flowchart TD
    HK["HotKeyManager<br/>(CGEventTap / Carbon)"] -->|onHotKeyPressed| AD["AppDelegate"]
    MB["MenuBarController<br/>(NSStatusItem)"] -->|onStartCapture| AD

    AD -->|1. CGPreflightScreenCaptureAccess| SCS["ScreenCaptureService<br/>(SCScreenshotManager)"]
    AD -->|2. captureVisibleWindows| WD["WindowDetector<br/>(CGWindowListCopyWindowInfo)"]

    SCS -->|CapturedScreen: CGImage + scale| COW["CaptureOverlayWindow<br/>(screenSaverWindow level)"]
    WD -->|DetectedWindow Z-order 列表| COW

    COW --> BLV["BackdropLayerView (GPU CALayer)<br/>静态冻结底图"]
    COW --> SCV["SelectionCanvasView (透明交互层)<br/>框选 / 控点 / 放大镜 / 标注 / 右键取消"]
    COW --> FTV["FloatingToolbarView<br/>工具栏 & 动态参数子栏"]

    SCV -->|renderCroppedImage| AR["AnnotationRenderer<br/>Retina 像素裁剪合成"]
    AR -->|✓ Confirm| PB["NSPasteboard (.png + .tiff)"]
    AR -->|Save| SP["NSSavePanel -> PNG"]
    AR -->|Pin| PWM["PinWindowManager -> PinWindow"]
```

### 时序与焦点流转关键点

1. **前置抓屏**：`AppDelegate.startCapture()` 先记录触发前的 `previousFrontmostApp`（排除自身 PID），再异步执行 `SCScreenshotManager.captureScreenUnderCursor()` 与 `WindowDetector.captureVisibleWindows()`。
2. **零闪烁上屏**（`CaptureOverlayWindow.present()`）：
   - **禁止先 `NSApp.activate` 再开窗**（否则前台窗口会先失焦闪一下才被盖住）。
   - 正确顺序：`setFrame(..., display: false)` -> `contentView?.displayIfNeeded()` 预渲染 -> `orderFrontRegardless()` 零动画原地冻结画面 -> 再执行 `NSApp.activate(ignoringOtherApps: true)` + `makeKey()` + `makeFirstResponder(canvasView)` + `NSCursor.crosshair.set()`。
3. **退出清理与焦点归还**：点击 `✕` / `✓` / `Esc` / 鼠标右键后，`CaptureOverlayWindow.dismissAndCleanup()` 立即清空 `backdropView.cgImage`、`AnnotationRenderer` 滤镜缓存及 `SelectionCanvasView.sourceImage`，关闭覆层并恢复 `previousFrontmostApp` 焦点（通过 `PinWindow.hidesOnDeactivate = false` 保证切回原应用时已钉在屏幕上的图不会隐藏）。

---

## 4. 核心子系统实现细节

### 4.1 全局快捷键双引擎（`HotKeyManager.swift`）

`HotKeyConfig` 支持持久化到 `UserDefaults`（Key：`LiteShot.HotKeyConfig`），并根据是否包含 `Fn` 键自动切换注册后端：

| 快捷键类型 | 注册机制 | 系统权限需求 | 关键细节 |
| :--- | :--- | :--- | :--- |
| 默认 `Fn + ⌘ + A`（含 `.function`） | `CGEvent.tapCreate` (`.cgSessionEventTap`, `.defaultTap`) | 需要「辅助功能」 | 命中时返回 `nil` **吞掉按键事件**，防止把 `⌘A` 传给前台应用触发全选；未授权时先挂载 `NSEvent` 监听并用 `1.5s` `Timer` 轮询 `AXIsProcessTrusted()`，用户一旦在系统设置打开开关立即无缝热升级为 `CGEventTap`（无需重启）。 |
| 常规修饰键（如 `⌥ + ⌘ + A`） | Carbon `RegisterEventHotKey` | **无需辅助功能权限** | 直接走 Carbon 事件处理器，`needsAccessibilityForCurrentHotKey` 为 `false`。 |

### 4.2 三套坐标系转换与 Retina 像素对齐

macOS 下存在三套极易混淆的坐标系，本项目严格隔离了转换边界：

1. **AppKit 屏幕/视图坐标系（左下角原点，单位 pt）**：`NSScreen.frame`、`NSWindow.frame`、`SelectionCanvasView`（`isFlipped = false`）及全部 `AnnotationItem` 存储坐标均使用此坐标系。
2. **CoreGraphics 全局屏幕坐标系（左上角原点，单位 pt）**：`CGWindowListCopyWindowInfo` 返回的 `kCGWindowBounds`。由 `WindowDetector.cgRectToViewRect` 统一转换：
   $$\text{appKitY} = \text{primaryScreenHeight} - \text{cgRect.origin.y} - \text{cgRect.height}$$
   再与目标 `screen.frame` 求交集并减去 `screen.frame.origin` 得到视图局部坐标。
3. **CGImage 位图像素裁剪坐标系（左上角原点，单位 px）**：在 `AnnotationRenderer.renderCroppedImage` 中按屏幕 `backingScaleFactor`（`scale`）转换：
   $$\text{cropX} = \text{round}(\text{selectionRect.minX} \times \text{scale}), \quad \text{cropY} = \text{round}((\text{viewBounds.height} - \text{selectionRect.maxY}) \times \text{scale})$$
   随后新建 `pxW × pxH` 的 `CGContext` 绘制裁剪底图，再执行 `ctx.scaleBy(x: scale, y: scale)` 与 `ctx.translateBy(x: -selectionRect.minX, y: -selectionRect.minY)`，直接复用同一套 `draw(annotations:)` 逻辑完成 **100% 所见即所得** 的 Retina 合成。

### 4.3 标注渲染与马赛克管线（`AnnotationModel.swift` / `AnnotationRenderer.swift`）

- **形状与画笔**：矩形/圆支持 `Shift` 锁定等宽高；实心箭头由尾端、颈部与翼部 7 点多边形一次性填充；画笔与马赛克路径采用中点二次贝塞尔曲线（`addQuadCurve`）平滑防锯齿。
- **马赛克选区缓存**：仅当首次绘制 `.mosaic` 标注时创建 `CIContext`，通过 `CIPixellate`（像素）或 `CIGaussianBlur`（模糊，先 `clampedToExtent()` 防边缘透明衰减）处理当前选区及必要滤镜边距；只保留一张当前选区/样式的缓存图，不再为整屏同时缓存两种结果。选区、源图或样式变化时先释放旧缓存，退出截图时同时释放图像、`CIContext` 与中间缓存。渲染时在 `CGContext.beginTransparencyLayer` 内用白笔刷路径配合 `.sourceIn` 混合模式抠出打码区域。
- **内联文字编辑**：`InlineTextEditorView` 内部托管无边框 `NSTextView`，处理 `Esc` 快捷键前必须检查 `!textView.hasMarkedText()`，避免中断中文输入法拼音候选状态。
- **剪贴板导出**（`ScreenCaptureService.copyToClipboard`）：同时写入 `.png` 二进制数据与按逻辑尺寸（`px / scale`）构造的 `.tiff` `NSImage`，保证粘贴到微信、备忘录、Keynote 等应用时既保持 2x 清晰度又不放大尺寸。

### 4.4 零闪烁 GPU 底图架构（`CaptureOverlayWindow.swift`）

- 静态冻结的屏幕底图（例如 4K 显示器约 `3840×2160`）由下层的 `BackdropLayerView`（`wantsUpdateLayer = true` + `CATransaction.setDisableActions(true)`）直接交给 CoreAnimation GPU 合成，上层的 `SelectionCanvasView`（`layer?.isOpaque = false`）只重绘半透明暗幕、选区边框、放大镜与矢量标注，拖动选区和涂鸦时不会反复在 CPU 上重绘 800 万像素底图。
- 窗口覆盖 `constrainFrameRect` 直接原样返回 `frameRect`，防止 AppKit 因顶部菜单栏自动下推全屏覆层。

### 4.5 原生钉图窗口（`PinWindow.swift`）

- `PinWindow` 直接继承自 `NSWindow` 并开启 `[.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]`，配合 `titleVisibility = .hidden`、`titlebarAppearsTransparent = true`、`contentAspectRatio = baseLogicalSize` 与 `isMovableByWindowBackground = true`。
- **优势**：八方向边缘/四角等比缩放、系统级光标、圆角与阴影全部由 WindowServer 原生接管，无需维护易抖动的手写边界拖拽逻辑。
- **悬停交互**：`PinImageView` 监听 `mouseEntered`/`mouseExited`，平隐去顶栏和红黄绿三键，悬停时平滑淡入浅色毛玻璃 `PinHeaderBarView` 与右侧置顶图钉按钮（切换 `.floating` / `.normal`）。

---

## 5. 构建、测试、签名与常见坑点

### 5.1 本机 SDK 环境变量坑点

当前系统环境中默认 `xcrun --show-sdk-path` 会错误指向失效的 CommandLineTools SDK 路径。**执行任何 `swift test` / `swift build` 命令前必须显式注入 Xcode MacOSX SDK：**

```bash
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
```

### 5.2 常用维护命令

```bash
cd "/Users/kiu/Documents/截图APP"

# 1. 运行全部单元测试（7 个用例）
SDKROOT="$(xcrun --sdk macosx --show-sdk-path)" swift test

# 2. 编译 Release 并组装签名 Freeze.app（输出到 build/Freeze.app）
./scripts/build_app.sh

# 3. 编译并覆盖安装到 /Applications/Freeze.app
./scripts/install.sh

# 4. 校验产物签名与完整性
plutil -lint build/Freeze.app/Contents/Info.plist
codesign --verify --deep --strict --verbose=2 build/Freeze.app
codesign -dv --verbose=2 /Applications/Freeze.app

# 5. 清理 Swift 增量编译缓存（约 294MB，不影响已安装的 Freeze.app）
rm -rf "/Users/kiu/Documents/截图APP/.build"
```

### 5.3 代码签名与 TCC 权限持久化

- `scripts/build_app.sh` 会自动查找钥匙串中名为 **`Freeze Local Dev`** 的有效代码签名证书：
  - **存在且已设为“始终信任”**：使用该证书配合 `--options runtime` 签名。macOS TCC（屏幕录制 / 辅助功能）会绑定 `(Bundle ID + 证书公钥)`，后续无论如何修改代码重新安装，**系统权限都不会失效**。
  - **不存在**：回退为 `codesign --sign - --identifier com.kiu.freeze`（ad-hoc 签名），每次重编译二进制哈希变化后需要重新开关一次系统权限。

### 5.4 代码禁忌与扩展指南

1. **Swift 子类禁止调用 `NSWindow.init(contentRect:...:screen:)`**：`NSWindow` 的带 `screen:` 参数版本是便利构造器，会在运行时回跳 `self.init(contentRect:styleMask:backing:defer:)` 触发 Swift `EXC_BREAKPOINT` 闪退。覆层与多屏定位应使用指定构造器初始化后通过 `setFrame(_:display:)` 定位。
2. **新增标注工具的 4 步清单**：
   1. 在 [AnnotationModel.swift](Sources/LiteShotLib/Annotation/AnnotationModel.swift) 的 `AnnotationTool` 与 `AnnotationItem` 中新增枚举项与数据结构；
   2. 在 [AnnotationRenderer.swift](Sources/LiteShotLib/Annotation/AnnotationRenderer.swift) 的 `draw(annotations:...)` 中实现绘制分支；
   3. 在 [ToolbarIcons.swift](Sources/LiteShotLib/UI/ToolbarIcons.swift) 绘制矢量图标，并在 [FloatingToolbarView.swift](Sources/LiteShotLib/UI/FloatingToolbarView.swift) 注册按钮与参数子栏；
   4. 在 [SelectionCanvasView.swift](Sources/LiteShotLib/UI/SelectionCanvasView.swift) 的鼠标事件与 `makeShapeItem` / `inProgressAnnotationItem` 中接入交互。
