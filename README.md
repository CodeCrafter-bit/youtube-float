# youtube-float

Chrome 扩展 + macOS 原生悬浮播放器。可以把正在观看的 YouTube 视频传到无边框小窗口，在普通应用和 macOS 全屏桌面空间上方继续观看。

## 功能

- Chrome 工具栏图标与 `⌘⇧Y` 快捷键打开原生全屏置顶播放器。
- 播放器里的「全屏置顶」传递当前视频链接及播放时间，并暂停网页视频。
- 原生小窗口只显示视频，鼠标移入时显示关闭、换链接按钮；拖动顶部移动，拖动边缘缩放。
- 视频里的「置顶」按钮保留 Chrome 原生画中画；Windows / Linux 的工具栏和快捷键也使用原生画中画。
- 无服务端、遥测、账号复制或远程脚本。原生播放器通过 WebKit 加载 YouTube。

## 安装

### macOS 原生播放器

支持 Apple 芯片 Mac，macOS 13 或更新版本。构建需要安装 Xcode Command Line Tools：

```sh
xcode-select --install
./macos/build.command
```

构建结果是 `macos/YouTubeFloat.app`。将其放在固定位置，双击打开一次，让 macOS 注册 `youtubefloat://` 链接。可以放到「应用程序」文件夹中。

应用使用本机临时签名，没有 Apple 开发者证书或公证。首次打开按 macOS 的来源确认提示操作。

### Chrome 扩展

1. 在 Chrome 地址栏输入 `chrome://extensions`，开启「开发者模式」。
2. 点击「加载未打包的扩展程序」，选择本仓库里的 **extension** 文件夹。
3. 在 Chrome 拼图菜单里固定「YouTube 桌面置顶」。刷新已打开的 YouTube 页面。
4. 播放视频后点击工具栏图标或视频里的「全屏置顶」，确认打开 YouTubeFloat。

扩展源码更新后，需要在扩展管理页刷新扩展，再刷新 YouTube 标签页。

## 源码结构

| 路径 | 内容 |
| --- | --- |
| `extension/` | Manifest V3 扩展、页面按钮、工具栏处理和图标 |
| `macos/source/FloatPlayer.swift` | 原生播放器、窗口交互与全屏回归测试 |
| `macos/source/Info.plist` | 应用信息与 URL 协议注册 |
| `macos/build.command` | Swift 编译及本机签名 |
| `tests/` | 扩展画中画和工具栏调用路径回归检查 |

浏览器扩展版本为 1.2.1，原生播放器版本为 1.2.0。

## 验证

JavaScript 语法检查：

```sh
node --check extension/pip.js
node --check extension/background.js
```

扩展回归测试使用独立 Chromium 配置，不修改日常 Chrome 的标签页或账号：

```sh
python3 -m venv .venv
.venv/bin/pip install -r tests/requirements.txt
.venv/bin/python -m playwright install chromium
.venv/bin/python tests/verify_extension.py
.venv/bin/python tests/verify_toolbar.py
```

默认使用 Playwright 安装的 Chromium；可以用 `PLAYWRIGHT_CHROMIUM_EXECUTABLE` 指定其他支持加载扩展的 Chromium 可执行文件。

工具栏测试直接调用真实工具栏处理函数，并为测试副本增加 YouTube 主机访问权限，模拟实际点击时授予的 `activeTab` 权限。测试拦截外部链接跳转，不会打开原生软件或确认 Chrome 的提示框。

原生窗口测试会短暂创建另一进程的真实全屏窗口，并自动关闭：

```sh
./macos/YouTubeFloat.app/Contents/MacOS/YouTubeFloat --self-test /tmp/youtube-float-window-marker.txt
./macos/YouTubeFloat.app/Contents/MacOS/YouTubeFloat --live-fullscreen-test /tmp/youtube-float-live-marker.txt
```

每次测试使用新的标记路径。第二项需要能访问 YouTube，并会静音测试视频。

## 使用边界

- 原生播放器是独立的播放会话；Chrome 的登录状态、会员权限和临时播放设置不会自动同步。主要适合公开视频。
- 视频时间传递精确到秒；YouTube 可能先播放广告。请等网页广告结束再传递。
- 已在 macOS 普通全屏窗口上方验证显示；锁屏、安全界面和特殊显示模式的软件不保证覆盖。
- Chrome 原生画中画需要保持原标签页打开；单独叠加的 YouTube CC 字幕可能不会出现在其中。
- YouTube 页面布局变化可能影响页面按钮或原生播放器样式，需要相应更新源码。
