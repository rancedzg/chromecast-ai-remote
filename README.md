# Chromecast AI Remote for macOS

**English** | [简体中文](README.zh-CN.md)

A lightweight, native macOS menu-bar app (**`ChromecastAIRemote.app`**) that turns a **Google Chromecast with Google TV Voice Remote (G9N9N, firmware `26.6`)** into a dedicated hands-free controller for AI desktop apps (**Gemini**, **Antigravity**), **Safari**, **WeChat**, and macOS window switching.

Built with pure Swift + AppKit + CoreBluetooth + Accessibility APIs — **no full Xcode IDE required** (compiles directly with Xcode Command Line Tools via `swiftc`).

---

## 🤔 Why Not a Standard Key Remapper?

Most Chromecast remote setups on macOS rely on **generic key-remapping tools** (e.g., Karabiner-Elements, BetterTouchTool, or simple HID-to-shortcut mappers), which can only translate a button press into a fixed keyboard shortcut.

**Chromecast AI Remote** is a native Swift application that directly drives macOS **Accessibility (`AXUIElement`)**, **Safari DOM/AppleScript**, **CoreBluetooth / BTLEServer**, and **native AppKit HUDs** in code. That unlocks workflows that static key remappers simply cannot do:

| Capability | Traditional Key Remapper | Chromecast AI Remote (Code-Driven) |
| :--- | :--- | :--- |
| **Elements without shortcuts** | ❌ Cannot trigger | ✅ Inspects the live Accessibility tree (`AXUIElement`) — e.g., pressing **Input** in **Antigravity** directly locates and clicks the **usage/quota ring** to open usage details; also clicks `+` attachments, model/thinking selectors, and refocuses input boxes automatically |
| **Firmware `26.6` support** | ❌ Most buttons silently dropped by macOS `BTLEServer` | ✅ Recovers 1-byte HID short reports directly from `com.apple.bluetooth` debug stream |
| **Context & UI-state awareness** | ❌ Fixed per-app shortcut only | ✅ Full state machine: **Back** closes HUDs/popovers, stops AI streaming if generating, navigates back in Safari, or sends `Esc` + refocuses input; **Mute** is dedicated to audio (stops TTS if speaking, otherwise toggles system mute); **WeChat** auto-switches between Conversation List and Chat Input layers |
| **Safari browsing** | ❌ Only basic `⌘[` / `⌘]` or arrow keys | ✅ Injects a live DOM overlay for **Vim-style link selection** (`▲▼` ±1, `◀▶` ±5 with auto-scroll & lazy-load refresh) and renders a live **Tab Picker HUD** |
| **Native HUDs & AI TTS** | ❌ No custom UI or content parsing | ✅ Native frosted-glass App Switcher (with multi-window cycling), live Gemini Conversation Picker, and automatic AI-reply extraction/cleaning (stripping thinking traces & URLs) for Edge TTS |

---

## ✨ Highlights

- **BLE Short-Packet Recovery (`26.6` firmware)**: Recovers 1-byte HID short reports dropped by macOS `BTLEServer` via a minimal `com.apple.bluetooth` logging profile (`profiles/BluetoothLogging.mobileconfig`).
- **Context-Aware State Machine**: Automatically adapts D-Pad and OK buttons across AI apps, Safari, WeChat, and native macOS popovers.
- **Native Dark Frosted-Glass HUDs**: Built-in `Cmd+Tab`-style App Switcher, bottom Action Bar, Conversation Picker, Tab Picker, and status toasts.
- **Safari Vim-Style Link Navigation**: Press `OK` in Safari to highlight clickable links across the page, `▲▼` to step `±1`, `◀▶` to jump `±5` with automatic viewport scrolling and lazy-load refresh.
- **Hands-Free Voice Input & Read-Aloud**:
  - Short-press **Power** to toggle global voice dictation (simulates double-tap Left Option).
  - Long-press **Power** to read aloud the latest AI reply via any OpenAI-compatible Edge TTS server (e.g. `openai-edge-tts`).

---

## 📋 Requirements

- **macOS 13.0+** (Apple Silicon for the prebuilt Release `.app`; source builds work on any supported Mac)
- **Xcode Command Line Tools** (`xcode-select --install`) — only needed if building from source; full Xcode is **not** required
- **Chromecast with Google TV Remote (G9N9N)** paired to your Mac via Bluetooth
- **Target apps** *(optional)*: Core features (App Switcher HUD, Safari Vim-style navigation, WeChat mode, volume & scrolling) work out of the box. AI-specific features require the **Gemini** and/or **Antigravity** desktop apps.
- **Voice input shortcut** *(optional)*: Short-pressing **Power** simulates **double-tap Left Option** — configure Gemini, macOS Dictation, or your preferred voice tool to listen for double-tap Left Option.

---

## 🚀 Quick Start

### 1. Download Release or Build from Source

**Option A — Download prebuilt app (Apple Silicon)**
1. Download `ChromecastAIRemote-v1.1.0-macos.zip` from [Releases](https://github.com/rancedzg/chromecast-ai-remote/releases) and unzip it.
2. Since the release build is ad-hoc signed (not notarized), remove the macOS quarantine attribute once before opening:
   ```bash
   xattr -dr com.apple.quarantine ChromecastAIRemote.app
   open ChromecastAIRemote.app
   ```

**Option B — Build from source**
```bash
git clone https://github.com/rancedzg/chromecast-ai-remote.git
cd chromecast-ai-remote
./build.sh
open ChromecastAIRemote.app
```

> **Code Signing**: `build.sh` automatically uses your local `Apple Development` certificate if available (so macOS Accessibility permissions persist across rebuilds), and falls back to ad-hoc signing (`-`). You can also override it with `CODESIGN_IDENTITY="-" ./build.sh`.

### 2. Install Bluetooth Logging Profile (for G9N9N firmware `26.6`)

macOS `BTLEServer` drops 1-byte HID reports from Chromecast Remote firmware `26.6`. Double-click:

```
profiles/BluetoothLogging.mobileconfig
```

Then install it in **System Settings → General → Device Management (Profiles)**. It only enables debug logging for `com.apple.bluetooth` and can be removed at any time.

### 3. Grant macOS Permissions

1. **Accessibility** *(required)*: **System Settings → Privacy & Security → Accessibility** → enable `Chromecast AI Remote`.
2. **Automation** *(for Safari link & tab navigation)*: allow `Chromecast AI Remote` to control **Safari** when prompted (or in **Privacy & Security → Automation**).
3. **Bluetooth** *(optional, for ATVV channel)*: allow in **Privacy & Security → Bluetooth**.
4. **Local Network** *(optional, if your Edge TTS server runs on another device on your LAN)*: allow `Chromecast AI Remote` in **Privacy & Security → Local Network**.

---

## 🎮 Controls & Keymap

### Global Keys (Active Everywhere)

| Remote Button | Gesture | Action |
| :--- | :--- | :--- |
| **YouTube** | Short press | Focus **Gemini** |
| **YouTube** | Double press | Focus **Gemini** and start a **New Chat** |
| **Netflix** | Short press | Focus **Antigravity** |
| **Netflix** | Double press | Focus **Antigravity** and start a **New Chat** |
| **Power (`⏻`)** | Short press | Toggle **Global Voice Input** (double-tap Left Option) |
| **Power (`⏻`)** | Long press (~0.75s) | **Read Aloud / Stop** latest AI reply (OpenAI-compatible Edge TTS) |
| **Home (`🏠`)** | Short press | Open / Close **App Switcher HUD** |
| **Back (`←`)** | Short press | **Global Back / Cancel / Close HUD / Stop AI Generation / Close Gemini Settings / Safari Back** |
| **Mute (`🔇`)** | Short press | **Audio Control**: **Stop TTS** if speaking, otherwise toggle **macOS System Mute** |
| **Input (`↘`)** | Short press | Open **AI Usage/Quota** (in AI apps) or **Safari Action Menu** (in Safari) |
| **Volume +/-** | Press / Hold | Adjust macOS system volume |

### Mode-Specific Controls

#### 1. AI Apps (Gemini / Antigravity)
- **`▲ / ▼`**: Smooth scroll conversation (hold to continuous scroll)
- **`◀`**: Open recent conversation list / search
- **`▶`**: Open bottom **AI Quick Action Menu** (Switch Chat, New Chat, Task/Chat toggle, Add Folder, Model/Thinking, Add Attachment, Stop Generation)
- **`OK`**: Focus input box and send (`Return`)
- **`Back`**: Stop generation if streaming, otherwise `Esc` and refocus input box

#### 2. App Switcher HUD (`Home 🏠`)
- **`◀ / ▶`**: Select app
- **`▲ / ▼`**: Cycle multiple windows of the selected app
- **`OK`**: Switch to selected app/window
- **`Back` / `Home`**: Close

#### 3. Safari Dedicated Mode
- **Normal Browsing**:
  - **`▲ / ▼`**: Smooth scroll page (hold to continuous scroll)
  - **`◀ / ▶` / `Back`**: Browser Back (`⌘[`) / Forward (`⌘]`)
  - **`OK`**: Enter **Vim-Style Link Selection Mode** (scans clickable links across the page, starting at the first link in the current viewport)
  - **`Input`**: Open **Safari Quick Menu** (Switch Tab, Reload, Reader Mode, Scroll to Top, Close Tab, Reopen Tab)
- **Link Selection Mode**:
  - **`▲ / ▼`**: Step previous / next link (`±1`), auto-scrolling when nearing viewport edges
  - **`◀ / ▶`**: Fast-jump backward / forward **5 links** (`±5`) with automatic viewport scrolling & dynamic DOM refresh
  - **`OK`**: Click highlighted link
  - **`Back`**: Exit link selection

#### 4. WeChat Dedicated Mode
- **Conversation List**: `▲ / ▼` switch chats, `◀` search (`⌘F`), `OK` / `▶` enter chat input
- **Chat Input**: `▲ / ▼` scroll messages, short-press `Power` voice input, `OK` send, `Back` / `◀` return to conversation list

---

## 🔊 Optional: Edge TTS Configuration

The built-in `EdgeTTSPlayer` talks to any OpenAI-compatible TTS endpoint (such as [`openai-edge-tts`](https://github.com/travisvn/openai-edge-tts)). Configure it via `defaults` (no rebuild needed):

```bash
defaults write com.local.chromecast-ai-remote edge_tts.endpoint "http://127.0.0.1:5050/v1/audio/speech"
defaults write com.local.chromecast-ai-remote edge_tts.api_key "your-api-key"
defaults write com.local.chromecast-ai-remote edge_tts.voice "zh-CN-XiaoxiaoNeural"
defaults write com.local.chromecast-ai-remote edge_tts.speed -float 1.0
```

Environment variables (`EDGE_TTS_ENDPOINT`, `EDGE_TTS_API_KEY`, `EDGE_TTS_VOICE`, `EDGE_TTS_SPEED`) are also supported and take precedence over `UserDefaults`.

---

## 📁 Project Structure

```text
.
├── build.sh                          # Standalone swiftc + codesign build script
├── profiles/
│   └── BluetoothLogging.mobileconfig # Minimal com.apple.bluetooth logging profile
└── Sources/
    ├── main.swift                    # App entry point
    ├── AppDelegate.swift             # Menu bar status item & permissions UI
    ├── Models.swift                  # Button, gesture, and state-machine enums
    ├── RemoteCoordinator.swift       # Central state machine & mode routing
    ├── BTLERemoteMonitor.swift       # BTLEServer log stream HID short-packet decoder
    ├── ATVVVoiceMonitor.swift        # CoreBluetooth ATVV service monitor
    ├── AIAppAutomation.swift         # Accessibility automation for Gemini & Antigravity
    ├── SafariAutomation.swift        # Safari AppleScript/JS link nav & tab picker
    ├── SystemController.swift        # CGEvent scroll, keystroke, volume & window helpers
    ├── EdgeTTSPlayer.swift           # OpenAI-compatible chunked Edge TTS player
    └── HUDPanels.swift               # Native dark frosted-glass floating HUD panels
```

---

## 📄 License

[MIT](LICENSE)
