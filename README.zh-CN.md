# Chromecast AI Remote for macOS

[English](README.md) | **简体中文**

一个轻量的原生 macOS 菜单栏常驻应用（**`ChromecastAIRemote.app`**），将 **Google Chromecast with Google TV 语音遥控器（G9N9N，固件 `26.6`）** 变成专为 AI 桌面应用（**Gemini**、**Antigravity**）、**Safari**、**微信** 以及 macOS 多窗口切换打造的免手键盘控制器。

采用纯 Swift + AppKit + CoreBluetooth + Accessibility（辅助功能）API 编写——**无需安装完整版 Xcode**，仅需 Xcode Command Line Tools（`swiftc`）即可直接编译打包成标准 `.app`。

---

## 🤔 与普通遥控器按键映射工具的区别

市面上大多数在 macOS 上连接 Chromecast 遥控器的方案，都是通过**通用按键映射工具**（如 Karabiner-Elements、BetterTouchTool 或简单 HID 快捷键映射）把某个按键静态映射成键盘快捷键。

**Chromecast AI Remote** 则是通过原生 Swift 代码直接驱动 macOS **辅助功能树（`AXUIElement`）**、**Safari DOM / AppleScript**、**CoreBluetooth / BTLEServer** 与 **原生毛玻璃 HUD**，能实现传统按键映射无法做到的深度交互：

| 能力维度 | 普通按键映射工具 | Chromecast AI Remote（代码直驱） |
| :--- | :--- | :--- |
| **操作无快捷键的动态 UI** | ❌ 只能发静态快捷键，无法触发 | ✅ 实时检索辅助功能树（`AXUIElement`）——例如在 **Antigravity** 中按**信号源键**可直接定位并点击**对话用量圆环**查看配额；还可直接点击 `+` 附件、模型/思考菜单，并在操作后自动将光标归位到输入框 |
| **固件 `26.6` 兼容** | ❌ 大量 1 字节短包被 macOS `BTLEServer` 静默丢弃 | ✅ 通过轻量 `com.apple.bluetooth` 日志通道直接恢复被丢弃的短包按键事件 |
| **上下文与状态机感知** | ❌ 只能按 App 绑定固定快捷键 | ✅ 内置完整状态机：**返回键**自动判断当前状态（菜单中关 HUD / AI 输出中停止生成 / Safari 后退 / 常态发 `Esc` 并回焦输入框）；**静音键**专职音频控制（朗读中停 TTS，否则切换系统静音）；**微信**自动区分「会话列表态」与「聊天输入态」 |
| **Safari 网页深度浏览** | ❌ 仅限基础 `⌘[` / `⌘]` 或方向键 | ✅ 实时注入 DOM 实现 **Vim 式全页链接选择**（`▲▼` ±1、`◀▶` ±5 随选择自动滚屏并兼容懒加载刷新）与原生 **标签页切换 HUD** |
| **原生 HUD 与 AI 朗读** | ❌ 无自定义浮层，无法清洗正文 | ✅ 内置深色毛玻璃应用切换器（支持多窗口切换）、Gemini 实时对话列表 HUD，以及自动提取并清洗最新 AI 回复（剔除折叠思考过程与裸链接）的 Edge TTS 朗读 |

---

## ✨ 核心特性

- **BLE 短包恢复（`26.6` 固件）**：通过最小化 `com.apple.bluetooth` 日志描述文件（`profiles/BluetoothLogging.mobileconfig`）稳定捕获被 macOS 丢弃的 1 字节 HID 按键包。
- **上下文感知状态机**：方向键与 OK 键根据前台应用与弹窗状态自动切换行为，覆盖 AI 应用、Safari、微信与原生弹窗。
- **原生深色毛玻璃 HUD**：内置类 `Cmd+Tab` 大图标应用切换条、底部快捷操作条、对话列表、标签页列表与状态 Toast。
- **Safari Vim 式链接导航**：在 Safari 中按 `OK` 高亮整页可点击链接（从当前屏第一个链接起步），`▲▼` 逐个切换、`◀▶` 一次跳 5 个并自动滚屏居中。
- **免手语音输入与朗读**：
  - **短按电源键**：全局语音输入开关（模拟双击左 Option）。
  - **长按电源键**：通过任意 OpenAI 兼容 Edge TTS 服务（如 `openai-edge-tts`）朗读最新 AI 回复。

---

## 📋 环境要求与前置说明

- **macOS 13.0+**（Release 预编译包适用于 Apple Silicon 芯片；自行编译支持任意 Mac）
- **Xcode Command Line Tools**（`xcode-select --install`）——仅自行编译源码时需要，**无需安装完整版 Xcode**
- 已通过蓝牙配对到 Mac 的 **Chromecast with Google TV 遥控器（G9N9N）**
- **目标应用** *(可选)*：应用切换器 HUD、Safari 专属模式、微信专属模式、系统音量与滚动开箱即用；AI 专属控制需安装 **Gemini** 和/或 **Antigravity** 桌面客户端
- **语音输入快捷键** *(可选)*：短按 **电源键** 本质是模拟 **双击左 Option**，请在 Gemini、系统听写或其他语音输入工具中启用「双击左 Option」触发语音输入

---

## 🚀 快速开始

### 1. 直接下载成品或从源码编译

**方式 A — 直接下载预编译 `.app`（Apple Silicon）**
1. 前往 [Releases](https://github.com/rancedzg/chromecast-ai-remote/releases) 下载 `ChromecastAIRemote-v1.1.0-macos.zip` 并解压。
2. 由于预编译包为本地 ad-hoc 签名（未经 Apple 公证），首次打开前需解除 macOS 隔离属性：
   ```bash
   xattr -dr com.apple.quarantine ChromecastAIRemote.app
   open ChromecastAIRemote.app
   ```

**方式 B — 从源码自行编译**
```bash
git clone https://github.com/rancedzg/chromecast-ai-remote.git
cd chromecast-ai-remote
./build.sh
open ChromecastAIRemote.app
```

> **代码签名说明**：`build.sh` 会自动检测并使用本机的 `Apple Development` 证书签名（重新编译不会丢失辅助功能权限），若无开发证书则自动回退为本地 ad-hoc 签名（`-`）。也可以通过 `CODESIGN_IDENTITY="-" ./build.sh` 手动指定。

### 2. 安装蓝牙日志描述文件（G9N9N 固件 `26.6` 必需）

macOS 的 `BTLEServer` 会丢弃 Chromecast 遥控器 `26.6` 固件发出的 1 字节 HID 短包。双击安装：

```
profiles/BluetoothLogging.mobileconfig
```

然后在 **系统设置 → 通用 → 设备管理（描述文件）** 中确认安装。该描述文件仅针对 `com.apple.bluetooth` 开启 Debug 日志，随时可一键移除。

### 3. 授予 macOS 权限

1. **辅助功能** *(必需)*：**系统设置 → 隐私与安全性 → 辅助功能** → 勾选 `Chromecast AI Remote`。
2. **自动化** *(Safari 链接选择与标签页切换)*：首次在 Safari 中使用时允许 `Chromecast AI Remote` 控制 **Safari**（或在 **隐私与安全性 → 自动化** 中开启）。
3. **蓝牙** *(可选，用于 ATVV 通道)*：在 **隐私与安全性 → 蓝牙** 中允许。
4. **本地网络** *(可选，使用局域网内自建的 Edge TTS 服务时需要)*：在 **隐私与安全性 → 本地网络** 中允许 `Chromecast AI Remote` 访问局域网。

---

## 🎮 按键与模式说明

### 全局按键（任意界面随时生效）

| 遥控器按键 | 操作方式 | 对应功能 |
| :--- | :--- | :--- |
| **YouTube** | 短按 | 唤醒 **Gemini** |
| **YouTube** | 双击 | 唤醒 **Gemini** 并 **新建对话** |
| **Netflix** | 短按 | 唤醒 **Antigravity** |
| **Netflix** | 双击 | 唤醒 **Antigravity** 并 **新建对话** |
| **电源键（`⏻`）** | 短按 | 开关 **全局语音输入**（模拟双击左 Option） |
| **电源键（`⏻`）** | 长按（约 0.75 秒） | **开始 / 停止朗读**最新 AI 回复（OpenAI 兼容 Edge TTS） |
| **主页键（`🏠`）** | 短按 | 呼出 / 关闭 **应用切换器 HUD** |
| **返回键（`←`）** | 短按 | **全局返回 / 取消 / 关菜单 / 停止 AI 生成 / 关 Gemini 设置 / Safari 网页后退** |
| **静音键（`🔇`）** | 短按 | **音频控制**：正在朗读时**停止朗读**，否则直接切换 **macOS 系统静音** |
| **信号源键（`↘`）** | 短按 | 在 AI 应用中查看 **用量/配额**；在 Safari 中呼出 **Safari 快捷菜单** |
| **侧面 音量 +/-** | 短按 / 长按连发 | 调节 macOS 系统音量 |

### 分模式方向键与 OK 键

#### 1. AI 应用（Gemini / Antigravity）
- **`▲ / ▼`**：平滑滚动对话内容（支持长按连续滚动）
- **`◀`**：呼出近期对话列表 / 对话搜索
- **`▶`**：呼出底部 **AI 快捷操作条**（切换对话、新建对话、任务/对话切换、添加文件夹、模型/思考、添加附件、停止生成）
- **`OK`**：自动聚焦输入框并发送（`Return`）
- **`返回键`**：AI 正在输出时停止生成；否则发 `Esc` 并把光标归位到输入框

#### 2. 应用切换器 HUD（按 `主页键 🏠` 进入）
- **`◀ / ▶`**：选择应用
- **`▲ / ▼`**：切换当前选中应用的多个窗口
- **`OK`**：切入选中的应用/窗口
- **`返回键` / `主页键`**：取消关闭

#### 3. Safari 专属模式
- **常规浏览态**：
  - **`▲ / ▼`**：平滑滚动网页（支持长按连滚）
  - **`◀ / ▶` / `返回键`**：网页后退（`⌘[`）/ 前进（`⌘]`）
  - **`OK`**：进入 **Vim 式链接选择模式**（采集整页可见链接，默认高亮当前屏幕内第一个链接）
  - **`信号源键`**：呼出 **Safari 快捷菜单**（切换标签页、刷新页面、阅读器视图、回到顶部、关闭标签、恢复标签）
- **链接选择态**：
  - **`▲ / ▼`**：逐个向前 / 向后切换链接（`±1`），靠近视口边缘时自动滚屏居中
  - **`◀ / ▶`**：快速向前 / 向后跳转 **5 个链接**（`±5`），随选择自动滚屏居中，并兼容瀑布流/懒加载自动刷新后续链接
  - **`OK`**：点击打开当前高亮链接
  - **`返回键`**：退出链接选择并清除高亮框

#### 4. 微信专属模式
- **会话列表态**：`▲ / ▼` 切换会话，`◀` 搜索（`⌘F`），`OK` / `▶` 进入聊天输入态
- **聊天输入态**：`▲ / ▼` 滚动聊天记录，短按 `电源键` 语音输入，`OK` 发送，`返回键` / `◀` 退回会话列表态

---

## 🔊 可选：配置 Edge TTS 朗读服务

内置的 `EdgeTTSPlayer` 支持任意 OpenAI 兼容的 TTS 接口（例如 [`openai-edge-tts`](https://github.com/travisvn/openai-edge-tts)）。通过 `defaults` 即可配置，无需重新编译：

```bash
defaults write com.local.chromecast-ai-remote edge_tts.endpoint "http://127.0.0.1:5050/v1/audio/speech"
defaults write com.local.chromecast-ai-remote edge_tts.api_key "your-api-key"
defaults write com.local.chromecast-ai-remote edge_tts.voice "zh-CN-XiaoxiaoNeural"
defaults write com.local.chromecast-ai-remote edge_tts.speed -float 1.0
```

同时也支持环境变量配置（`EDGE_TTS_ENDPOINT`、`EDGE_TTS_API_KEY`、`EDGE_TTS_VOICE`、`EDGE_TTS_SPEED`），优先级高于 `UserDefaults`。

---

## 📁 项目结构

```text
.
├── build.sh                          # 独立的 swiftc + codesign 构建脚本
├── profiles/
│   └── BluetoothLogging.mobileconfig # 最小化 com.apple.bluetooth 日志描述文件
└── Sources/
    ├── main.swift                    # 应用入口
    ├── AppDelegate.swift             # 菜单栏图标与权限状态界面
    ├── Models.swift                  # 按键、手势与状态机枚举定义
    ├── RemoteCoordinator.swift       # 中央状态机与模式路由
    ├── BTLERemoteMonitor.swift       # BTLEServer 日志流 HID 短包解析器
    ├── ATVVVoiceMonitor.swift        # CoreBluetooth ATVV 服务监听
    ├── AIAppAutomation.swift         # Gemini / Antigravity 辅助功能自动化
    ├── SafariAutomation.swift        # Safari AppleScript/JS 链接导航与标签页切换
    ├── SystemController.swift        # CGEvent 滚屏、快捷键、音量与窗口控制
    ├── EdgeTTSPlayer.swift           # OpenAI 兼容分段 Edge TTS 播放器
    └── HUDPanels.swift               # 原生深色毛玻璃浮层 HUD
```

---

## 📄 开源协议

[MIT](LICENSE)
