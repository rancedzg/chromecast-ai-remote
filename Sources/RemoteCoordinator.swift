import Foundation
import AppKit
import Carbon.HIToolbox

final class RemoteCoordinator {
    let btleMonitor = BTLERemoteMonitor()
    let atvvMonitor = ATVVVoiceMonitor()
    private let ttsPlayer = EdgeTTSPlayer()

    private let toastHUD = ToastHUD()
    private let appSwitcherHUD = AppSwitcherHUD()
    private let actionMenuHUD = ActionMenuHUD()
    private let listPickerHUD = ListPickerHUD()

    var onLastKeyUpdated: ((String) -> Void)?

    private var mode: ControllerMode = .normal

    // App Switcher state
    private var switcherApps: [SwitcherAppItem] = []
    private var switcherAppIndex: Int = 0
    private var switcherWindowIndex: Int = 0

    // AI Action Menu state
    private var currentMenuOptions: [MenuOption] = []
    private var menuSelectedIndex: Int = 0

    // Conversation Picker state
    private var conversationTitles: [String] = []
    private var conversationSelectedIndex: Int = 0

    // Menu Hover Navigation state (for Gemini folder picker with search field)
    private var hoverRowCenters: [CGPoint] = []
    private var hoverSelectedIndex: Int = 0

    // Tracks whether WeChat's left conversation sidebar has been focused for arrow navigation
    private var wechatSidebarFocused: Bool = false

    // Safari Tab Picker state
    private var safariTabTitles: [String] = []
    private var safariTabSelectedIndex: Int = 0

    init() {
        btleMonitor.onRawByte = { [weak self] byte in
            if byte != 0x00 {
                let name = RemoteButton.fromHIDByte(byte)?.rawValue ?? "未知键"
                self?.onLastKeyUpdated?(String(format: "%@ (0x%02X)", name, byte))
            }
        }
        btleMonitor.onButtonEvent = { [weak self] button, gesture in
            self?.handle(button: button, gesture: gesture)
        }
    }

    func start() {
        btleMonitor.start()
    }

    func stop() {
        btleMonitor.stop()
        ttsPlayer.stop()
        resetToNormal(silent: true)
    }

    // MARK: - Core Dispatch
    private func handle(button: RemoteButton, gesture: ButtonGesture) {
        // 1. Global hardware buttons (always work regardless of mode)
        switch button {
        case .volumeUp:
            SystemController.volumeUp()
            return
        case .volumeDown:
            SystemController.volumeDown()
            return
        case .mute:
            // Dedicated audio control: stop active TTS if speaking, otherwise toggle macOS system mute
            if ttsPlayer.isActive {
                ttsPlayer.stop()
                toastHUD.show("⏹️ 已停止朗读", symbol: "stop.circle.fill")
                return
            }
            if SystemController.isHammerspoonTTSActive() {
                SystemController.triggerHammerspoonTTS(webpageMode: false)
                toastHUD.show("⏹️ 已停止网页朗读", symbol: "stop.circle.fill")
                return
            }
            SystemController.toggleMute()
            toastHUD.show("切换系统静音", symbol: "speaker.slash.fill")
            return
        case .back:
            // Universal Back / Cancel / Close HUD / Stop AI Generation / Safari Back
            if mode != .normal {
                handleBackInActiveMode()
                return
            }
            let frontBundle = SystemController.frontmostBundleID()
            if frontBundle == "com.apple.Safari" {
                SafariAutomation.goBack()
                toastHUD.show("Safari · 后退", symbol: "chevron.backward", duration: 1.0)
            } else if let ai = TargetAIApp.from(bundleID: frontBundle) {
                if AIAppAutomation.stopGenerating(in: ai) {
                    toastHUD.show("已停止 AI 生成", symbol: "stop.circle.fill")
                } else {
                    SystemController.sendKey(CGKeyCode(kVK_Escape))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        AIAppAutomation.focusInputBox(in: ai)
                    }
                    toastHUD.show("已取消 · 聚焦输入框", symbol: "xmark.circle")
                }
            } else {
                SystemController.sendKey(CGKeyCode(kVK_Escape))
                toastHUD.show("取消 (Esc)", symbol: "escape")
            }
            return
        case .youtube:
            resetToNormal(silent: true)
            _ = SystemController.activateApp(bundleID: TargetAIApp.gemini.rawValue)
            if gesture == .doublePress {
                toastHUD.show("唤醒 Gemini · 新建对话", symbol: "sparkles")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    AIAppAutomation.newChat(in: .gemini)
                }
            } else {
                toastHUD.show("已唤醒 Gemini", symbol: "sparkles")
            }
            return
        case .netflix:
            resetToNormal(silent: true)
            _ = SystemController.activateApp(bundleID: TargetAIApp.antigravity.rawValue)
            if gesture == .doublePress {
                toastHUD.show("唤醒 Antigravity · 新建对话", symbol: "bolt.fill")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    AIAppAutomation.newChat(in: .antigravity)
                }
            } else {
                toastHUD.show("已唤醒 Antigravity", symbol: "bolt.fill")
            }
            return
        case .voice:
            // Disabled (ATVV black button is unreliable; long-press Power handles Read Aloud cleanly)
            return
        case .power:
            if gesture == .longPress {
                if mode != .normal { resetToNormal(silent: true) }
                handleReadAloud()
                return
            }
            // Short-press Power: instant single-tap Gemini Global Voice Input (Double-tap Left Option)
            if mode != .normal && mode != .wechatChat { resetToNormal(silent: true) }
            if let ai = TargetAIApp.from(bundleID: SystemController.frontmostBundleID()) {
                AIAppAutomation.focusInputBox(in: ai)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                SystemController.triggerDoubleLeftOption()
            }
            toastHUD.show("Gemini 全局语音输入", symbol: "mic.fill")
            return
        case .home:
            if case .appSwitcher = mode {
                resetToNormal(silent: true)
                toastHUD.show("已关闭任务切换器", symbol: "square.grid.2x2")
            } else {
                enterAppSwitcher()
            }
            return
        case .input:
            if SystemController.frontmostBundleID() == "com.apple.Safari" {
                if case .safariActionMenu = mode {
                    resetToNormal(silent: true)
                } else {
                    openSafariActionMenu()
                }
            } else {
                openUsageViewIfPossible()
            }
            return
        default:
            break
        }

        // 2. Mode-specific D-Pad / OK / Back handling
        switch mode {
        case .normal:
            handleNormalMode(button: button, gesture: gesture)
        case .appSwitcher:
            handleAppSwitcherMode(button: button)
        case .aiActionMenu(let target):
            handleAIActionMenuMode(button: button, target: target)
        case .conversationPicker(let target):
            handleConversationPickerMode(button: button, target: target)
        case .popoverNavigation(let label):
            handlePopoverNavigationMode(button: button, label: label)
        case .menuHoverNavigation(let label):
            handleMenuHoverNavigationMode(button: button, label: label)
        case .wechatChat:
            handleWeChatChatMode(button: button, gesture: gesture)
        case .safariLinkNav:
            handleSafariLinkNavMode(button: button)
        case .safariActionMenu:
            handleSafariActionMenuMode(button: button)
        case .safariTabPicker:
            handleSafariTabPickerMode(button: button)
        }
    }

    // MARK: - Normal Mode
    private func handleNormalMode(button: RemoteButton, gesture: ButtonGesture) {
        let frontBundle = SystemController.frontmostBundleID()

        // Dedicated WeChat Conversation-List Mode
        if frontBundle == "com.tencent.xinWeChat" {
            handleWeChatListMode(button: button)
            return
        }

        // Dedicated Safari Browsing Mode
        if frontBundle == "com.apple.Safari" {
            handleSafariNormalMode(button: button, gesture: gesture)
            return
        }

        let frontAI = TargetAIApp.from(bundleID: frontBundle)

        switch button {
        case .up:
            if gesture != .repeatTick {
                SystemController.ensureCursorInsideFrontmostWindow()
            }
            SystemController.scroll(deltaY: gesture == .repeatTick ? 95 : 140)
        case .down:
            if gesture != .repeatTick {
                SystemController.ensureCursorInsideFrontmostWindow()
            }
            SystemController.scroll(deltaY: gesture == .repeatTick ? -95 : -140)
        case .left:
            if let ai = frontAI {
                openConversationPicker(for: ai)
            } else {
                SystemController.sendKey(CGKeyCode(kVK_LeftArrow))
            }
        case .right:
            if frontAI != nil {
                openAIActionMenuIfPossible()
            } else {
                SystemController.sendKey(CGKeyCode(kVK_RightArrow))
            }
        case .ok:
            if let ai = frontAI {
                AIAppAutomation.sendMessage(in: ai)
                toastHUD.show("已发送消息 (\(ai.displayName))", symbol: "paperplane.fill")
            } else {
                SystemController.sendKey(CGKeyCode(kVK_Return))
                toastHUD.show("发送 / 确认", symbol: "return")
            }
        default:
            break
        }
    }

    // MARK: - App Switcher Mode
    private func enterAppSwitcher() {
        resetToNormal(silent: true)
        switcherApps = SystemController.runningSwitcherApps()
        guard !switcherApps.isEmpty else {
            toastHUD.show("没有可切换的应用", symbol: "exclamationmark.triangle")
            return
        }
        switcherAppIndex = switcherApps.count > 1 ? 1 : 0
        switcherWindowIndex = 0
        mode = .appSwitcher
        appSwitcherHUD.update(apps: switcherApps, selectedIndex: switcherAppIndex, windowIndex: switcherWindowIndex)
    }

    private func handleAppSwitcherMode(button: RemoteButton) {
        guard !switcherApps.isEmpty else { resetToNormal(silent: true); return }
        switch button {
        case .left:
            switcherAppIndex = (switcherAppIndex - 1 + switcherApps.count) % switcherApps.count
            switcherWindowIndex = 0
            appSwitcherHUD.update(apps: switcherApps, selectedIndex: switcherAppIndex, windowIndex: switcherWindowIndex)
        case .right:
            switcherAppIndex = (switcherAppIndex + 1) % switcherApps.count
            switcherWindowIndex = 0
            appSwitcherHUD.update(apps: switcherApps, selectedIndex: switcherAppIndex, windowIndex: switcherWindowIndex)
        case .up:
            let count = max(1, switcherApps[switcherAppIndex].windowTitles.count)
            switcherWindowIndex = (switcherWindowIndex - 1 + count) % count
            appSwitcherHUD.update(apps: switcherApps, selectedIndex: switcherAppIndex, windowIndex: switcherWindowIndex)
        case .down:
            let count = max(1, switcherApps[switcherAppIndex].windowTitles.count)
            switcherWindowIndex = (switcherWindowIndex + 1) % count
            appSwitcherHUD.update(apps: switcherApps, selectedIndex: switcherAppIndex, windowIndex: switcherWindowIndex)
        case .ok:
            let target = switcherApps[switcherAppIndex]
            let winIdx = switcherWindowIndex
            resetToNormal(silent: true)
            SystemController.focusApp(target.app, windowIndex: winIdx)
            if target.bundleID == "com.tencent.xinWeChat" {
                wechatSidebarFocused = false
                DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    AIAppAutomation.focusWeChatSidebar()
                    DispatchQueue.main.async { self?.wechatSidebarFocused = true }
                }
                toastHUD.show("微信 · ▲▼ 切会话 · OK 进聊天", symbol: "message.fill", duration: 2.2)
            } else if target.bundleID == "com.apple.Safari" {
                toastHUD.show("Safari · ▲▼ 滚屏 · OK 选链接 · 信号源 菜单", symbol: "safari.fill", duration: 2.2)
            } else {
                toastHUD.show("已切换到 \(target.name)", symbol: "macwindow")
            }
        case .back:
            resetToNormal(silent: true)
        default:
            break
        }
    }

    // MARK: - Read Aloud (Long-press Power -> Built-in OpenAI-Compatible Edge TTS)
    private func handleReadAloud() {
        // 1. If our built-in EdgeTTSPlayer is active, stop it immediately & deterministically!
        if ttsPlayer.isActive {
            ttsPlayer.stop()
            toastHUD.show("⏹️ 已停止朗读", symbol: "stop.circle.fill")
            return
        }

        let frontBundle = SystemController.frontmostBundleID() ?? ""
        let browserBundles: Set<String> = [
            "com.apple.Safari",
            "com.google.Chrome",
            "com.microsoft.edgemac",
            "com.brave.Browser"
        ]

        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            guard let self = self else { return }

            // If Hammerspoon's own webpage TTS is active, stop it
            if SystemController.isHammerspoonTTSActive() {
                SystemController.triggerHammerspoonTTS(webpageMode: false)
                DispatchQueue.main.async {
                    self.toastHUD.show("⏹️ 已停止网页朗读", symbol: "stop.circle.fill")
                }
                return
            }

            if let ai = TargetAIApp.from(bundleID: frontBundle) {
                let prevClip = NSPasteboard.general.string(forType: .string)
                let copied = AIAppAutomation.copyLastAIResponse(in: ai)
                let text = copied ? (NSPasteboard.general.string(forType: .string) ?? "") : ""
                // Restore original clipboard so reading aloud never pollutes the clipboard
                if copied, let prev = prevClip {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prev, forType: .string)
                }

                if !text.isEmpty {
                    self.ttsPlayer.speak(text)
                    DispatchQueue.main.async {
                        self.toastHUD.show("🔊 正在朗读 \(ai.displayName) 最新回复", symbol: "speaker.wave.2.fill", duration: 2.0)
                    }
                } else {
                    DispatchQueue.main.async {
                        self.toastHUD.show("⚠️ 未找到可朗读的 AI 回复", symbol: "exclamationmark.triangle")
                    }
                }
            } else if browserBundles.contains(frontBundle) {
                SystemController.triggerHammerspoonTTS(webpageMode: true)
                DispatchQueue.main.async {
                    self.toastHUD.show("🌐 正在朗读当前网页正文", symbol: "speaker.wave.2.fill", duration: 2.0)
                }
            } else {
                SystemController.triggerHammerspoonTTS(webpageMode: false)
                DispatchQueue.main.async {
                    self.toastHUD.show("🔊 朗读选中 / 剪贴板", symbol: "speaker.wave.2.fill")
                }
            }
        }
    }

    // MARK: - Usage View (Input/Source Key)
    private func openUsageViewIfPossible() {
        guard let target = TargetAIApp.from(bundleID: SystemController.frontmostBundleID()) else {
            toastHUD.show("请先切换到 Gemini 或 Antigravity 再查看用量", symbol: "gauge.medium")
            return
        }
        resetToNormal(silent: true)
        if target == .gemini {
            _ = AIAppAutomation.openUsageView(in: .gemini)
            mode = .popoverNavigation(label: "Gemini 用量与配额")
            toastHUD.show("已打开 Gemini 设置（用量配额）", symbol: "gauge.medium", duration: 2.0)
        } else {
            mode = .popoverNavigation(label: "Antigravity 用量详情")
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                let ok = AIAppAutomation.openUsageView(in: .antigravity)
                DispatchQueue.main.async {
                    if ok {
                        self?.toastHUD.show("已呼出 Antigravity 用量详情 · 返回键关闭", symbol: "gauge.medium", duration: 2.0)
                    } else {
                        self?.mode = .normal
                        self?.toastHUD.show("未找到用量圆环按钮", symbol: "exclamationmark.triangle")
                    }
                }
            }
        }
    }

    // MARK: - AI Action Menu Mode (Scheme A)
    private func openAIActionMenuIfPossible() {
        guard let target = TargetAIApp.from(bundleID: SystemController.frontmostBundleID()) else {
            toastHUD.show("请先切换到 Gemini 或 Antigravity（按 YouTube / Netflix）", symbol: "info.circle")
            return
        }
        resetToNormal(silent: true)

        var opts: [MenuOption] = [
            MenuOption(id: "conversations", title: "切换对话", subtitle: "选择历史对话", sfSymbol: "bubble.left.and.bubble.right.fill"),
            MenuOption(id: "new_chat", title: "新建对话", subtitle: "开启空白对话", sfSymbol: "square.and.pencil")
        ]
        if target == .gemini {
            opts.append(MenuOption(id: "toggle_mode", title: "任务/对话", subtitle: "切换任务与对话模式", sfSymbol: "arrow.left.arrow.right.circle.fill"))
            opts.append(MenuOption(id: "folder", title: "添加文件夹", subtitle: "任务模式关联文件夹", sfSymbol: "folder.badge.plus"))
        }
        opts.append(contentsOf: [
            MenuOption(id: "model", title: "模型/思考", subtitle: "选择模型与思考程度", sfSymbol: "cpu.fill"),
            MenuOption(id: "attach", title: "添加附件", subtitle: "点击 + 添加附件", sfSymbol: "plus.circle.fill"),
            MenuOption(id: "stop", title: "停止生成", subtitle: "中断当前回复", sfSymbol: "stop.circle.fill")
        ])

        currentMenuOptions = opts
        menuSelectedIndex = 0
        mode = .aiActionMenu(target)
        AIAppAutomation.prewarm(for: target)
        actionMenuHUD.update(
            title: "\(target.displayName) 快捷控制  ·  ◀ ▶ 选择  ·  OK 执行  ·  返回键 取消",
            options: currentMenuOptions,
            selectedIndex: menuSelectedIndex
        )
    }

    private func handleAIActionMenuMode(button: RemoteButton, target: TargetAIApp) {
        switch button {
        case .left, .up:
            menuSelectedIndex = (menuSelectedIndex - 1 + currentMenuOptions.count) % currentMenuOptions.count
            actionMenuHUD.update(
                title: "\(target.displayName) 快捷控制  ·  ◀ ▶ 选择  ·  OK 执行  ·  返回键 取消",
                options: currentMenuOptions,
                selectedIndex: menuSelectedIndex
            )
        case .right, .down:
            menuSelectedIndex = (menuSelectedIndex + 1) % currentMenuOptions.count
            actionMenuHUD.update(
                title: "\(target.displayName) 快捷控制  ·  ◀ ▶ 选择  ·  OK 执行  ·  返回键 取消",
                options: currentMenuOptions,
                selectedIndex: menuSelectedIndex
            )
        case .ok:
            let selected = currentMenuOptions[menuSelectedIndex]
            executeAIAction(selected.id, in: target)
        case .back:
            resetToNormal(silent: true)
        default:
            break
        }
    }

    private func executeAIAction(_ actionID: String, in target: TargetAIApp) {
        actionMenuHUD.hide()
        switch actionID {
        case "conversations":
            openConversationPicker(for: target)
        case "new_chat":
            mode = .normal
            AIAppAutomation.newChat(in: target)
            toastHUD.show("\(target.displayName) · 已新建对话", symbol: "square.and.pencil")
        case "toggle_mode":
            mode = .normal
            AIAppAutomation.toggleGeminiMode()
            toastHUD.show("Gemini · 已切换对话/任务模式", symbol: "arrow.left.arrow.right.circle.fill")
        case "folder":
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                let ok = AIAppAutomation.openGeminiFolderMenu()
                guard ok else {
                    DispatchQueue.main.async {
                        self?.mode = .normal
                        self?.toastHUD.show("未找到文件夹按钮（请确认已切到任务模式）", symbol: "exclamationmark.triangle")
                    }
                    return
                }
                // Wait briefly for the folder menu to render, then discover all folder row coordinates
                usleep(220_000)
                let rows = AIAppAutomation.collectGeminiFolderRowCenters()
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if !rows.isEmpty {
                        self.hoverRowCenters = rows
                        self.hoverSelectedIndex = 0
                        self.mode = .menuHoverNavigation(label: "选择可执行文件夹")
                        AIAppAutomation.hoverPoint(rows[0])
                        self.toastHUD.show("▲ ▼ 选择文件夹 (\(rows.count) 项) · OK 确认 · 返回键取消", symbol: "folder.badge.plus", duration: 2.2)
                    } else {
                        self.mode = .popoverNavigation(label: "选择可执行文件夹")
                        self.toastHUD.show("已打开文件夹菜单 · 返回键取消", symbol: "folder.badge.plus", duration: 2.0)
                    }
                }
            }
        case "model":
            mode = .popoverNavigation(label: "选择模型/思考程度")
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                let ok = AIAppAutomation.openModelPicker(in: target)
                DispatchQueue.main.async {
                    if ok {
                        self?.toastHUD.show("方向键选择模型/思考程度 · OK 确认 · 返回键取消", symbol: "cpu.fill", duration: 2.0)
                    } else {
                        self?.mode = .normal
                        self?.toastHUD.show("未找到模型选择按钮（请检查辅助功能权限）", symbol: "exclamationmark.triangle")
                    }
                }
            }
        case "attach":
            mode = .popoverNavigation(label: "选择附件类型")
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                let ok = AIAppAutomation.openAttachmentMenu(in: target)
                DispatchQueue.main.async {
                    if ok {
                        self?.toastHUD.show("方向键选择附件类型 · OK 确认 · 返回键取消", symbol: "plus.circle.fill", duration: 2.0)
                    } else {
                        self?.mode = .normal
                        self?.toastHUD.show("未找到添加附件按钮（请检查辅助功能权限）", symbol: "exclamationmark.triangle")
                    }
                }
            }
        case "stop":
            mode = .normal
            _ = AIAppAutomation.stopGenerating(in: target)
            toastHUD.show("已停止生成", symbol: "stop.circle.fill")
        default:
            mode = .normal
        }
    }

    // MARK: - Conversation Picker
    private func openConversationPicker(for target: TargetAIApp) {
        resetToNormal(silent: true)
        if target == .gemini {
            let recent = AIAppAutomation.fetchGeminiRecentConversations()
            if !recent.isEmpty {
                conversationTitles = recent
                conversationSelectedIndex = 0
                mode = .conversationPicker(.gemini)
                listPickerHUD.update(
                    title: "Gemini 近期对话  ·  ▲ ▼ 选择  ·  OK 切换  ·  返回键取消",
                    items: conversationTitles,
                    selectedIndex: conversationSelectedIndex
                )
                return
            }
            // Fallback to toggling Gemini sidebar
            _ = AIAppAutomation.toggleSidebar(in: .gemini)
            mode = .popoverNavigation(label: "Gemini 边栏对话列表")
            toastHUD.show("已呼出 Gemini 边栏 · 方向键选择", symbol: "sidebar.left")
        } else {
            // Antigravity: trigger Search Conversations popover and navigate with D-pad
            if AIAppAutomation.toggleSidebar(in: .antigravity) {
                mode = .popoverNavigation(label: "Antigravity 对话列表")
                toastHUD.show("已呼出 Antigravity 对话搜索 · 上下选择 · OK 确认", symbol: "magnifyingglass", duration: 2.5)
            } else {
                toastHUD.show("未找到 Antigravity 对话列表按钮", symbol: "exclamationmark.triangle")
            }
        }
    }

    private func handleConversationPickerMode(button: RemoteButton, target: TargetAIApp) {
        guard !conversationTitles.isEmpty else { resetToNormal(silent: true); return }
        switch button {
        case .up, .left:
            conversationSelectedIndex = (conversationSelectedIndex - 1 + conversationTitles.count) % conversationTitles.count
            listPickerHUD.update(
                title: "Gemini 近期对话  ·  ▲ ▼ 选择  ·  OK 切换  ·  返回退出",
                items: conversationTitles,
                selectedIndex: conversationSelectedIndex
            )
        case .down, .right:
            conversationSelectedIndex = (conversationSelectedIndex + 1) % conversationTitles.count
            listPickerHUD.update(
                title: "Gemini 近期对话  ·  ▲ ▼ 选择  ·  OK 切换  ·  返回退出",
                items: conversationTitles,
                selectedIndex: conversationSelectedIndex
            )
        case .ok:
            let idx = conversationSelectedIndex
            let title = conversationTitles[idx]
            resetToNormal(silent: true)
            if target == .gemini {
                AIAppAutomation.selectGeminiConversation(index: idx)
                toastHUD.show("已切换到: \(title)", symbol: "bubble.left.fill")
            }
        case .back:
            resetToNormal(silent: true)
        default:
            break
        }
    }

    // MARK: - Popover Navigation Mode (Model / Thinking / Attachment / Search)
    private func handlePopoverNavigationMode(button: RemoteButton, label: String) {
        switch button {
        case .up:
            SystemController.sendKey(CGKeyCode(kVK_UpArrow))
        case .down:
            SystemController.sendKey(CGKeyCode(kVK_DownArrow))
        case .left:
            SystemController.sendKey(CGKeyCode(kVK_LeftArrow))
        case .right:
            SystemController.sendKey(CGKeyCode(kVK_RightArrow))
        case .ok:
            SystemController.sendKey(CGKeyCode(kVK_Return))
            // Return to normal mode after confirming selection & restore focus to composer input
            mode = .normal
            toastHUD.show("已确认（\(label)）", symbol: "checkmark.circle.fill")
            if let ai = TargetAIApp.from(bundleID: SystemController.frontmostBundleID()) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    AIAppAutomation.focusInputBox(in: ai)
                }
            }
        case .back:
            SystemController.sendKey(CGKeyCode(kVK_Escape))
            mode = .normal
            toastHUD.show("已退出 \(label)", symbol: "xmark.circle")
            if let ai = TargetAIApp.from(bundleID: SystemController.frontmostBundleID()) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                    AIAppAutomation.focusInputBox(in: ai)
                }
            }
        default:
            break
        }
    }

    // MARK: - Menu Hover Navigation Mode (Gemini Folder Picker)
    private func handleMenuHoverNavigationMode(button: RemoteButton, label: String) {
        guard !hoverRowCenters.isEmpty else { resetToNormal(silent: true); return }
        switch button {
        case .up, .left:
            hoverSelectedIndex = (hoverSelectedIndex - 1 + hoverRowCenters.count) % hoverRowCenters.count
            AIAppAutomation.hoverPoint(hoverRowCenters[hoverSelectedIndex])
        case .down, .right:
            hoverSelectedIndex = (hoverSelectedIndex + 1) % hoverRowCenters.count
            AIAppAutomation.hoverPoint(hoverRowCenters[hoverSelectedIndex])
        case .ok:
            let pt = hoverRowCenters[hoverSelectedIndex]
            mode = .normal
            hoverRowCenters = []
            DispatchQueue.global(qos: .userInteractive).async {
                AIAppAutomation.clickPoint(pt)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    AIAppAutomation.focusInputBox(in: .gemini)
                }
            }
            toastHUD.show("已选择文件夹", symbol: "folder.fill")
        case .back:
            SystemController.sendKey(CGKeyCode(kVK_Escape))
            mode = .normal
            hoverRowCenters = []
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                AIAppAutomation.focusInputBox(in: .gemini)
            }
            toastHUD.show("已退出 \(label)", symbol: "xmark.circle")
        default:
            break
        }
    }

    // MARK: - WeChat Dedicated Modes (List <-> Chat)
    private func handleWeChatListMode(button: RemoteButton) {
        switch button {
        case .up:
            if !wechatSidebarFocused {
                wechatSidebarFocused = true
                DispatchQueue.global(qos: .userInteractive).async {
                    AIAppAutomation.focusWeChatSidebar()
                    usleep(60_000)
                    SystemController.sendKey(CGKeyCode(kVK_UpArrow))
                }
            } else {
                SystemController.sendKey(CGKeyCode(kVK_UpArrow))
            }
        case .down:
            if !wechatSidebarFocused {
                wechatSidebarFocused = true
                DispatchQueue.global(qos: .userInteractive).async {
                    AIAppAutomation.focusWeChatSidebar()
                    usleep(60_000)
                    SystemController.sendKey(CGKeyCode(kVK_DownArrow))
                }
            } else {
                SystemController.sendKey(CGKeyCode(kVK_DownArrow))
            }
        case .right:
            // Focus sidebar again or enter chat
            mode = .wechatChat
            wechatSidebarFocused = false
            DispatchQueue.global(qos: .userInteractive).async {
                AIAppAutomation.focusWeChatInputBox()
            }
            toastHUD.show("进入聊天 · 短按电源语音 · OK 发送 · 返回键回列表", symbol: "bubble.left.and.text.bubble.right.fill", duration: 2.2)
        case .left:
            SystemController.sendKey(CGKeyCode(kVK_ANSI_F), modifiers: [.maskCommand])
            toastHUD.show("微信 · 搜索会话", symbol: "magnifyingglass", duration: 1.4)
        case .ok:
            mode = .wechatChat
            wechatSidebarFocused = false
            DispatchQueue.global(qos: .userInteractive).async {
                AIAppAutomation.focusWeChatInputBox()
            }
            toastHUD.show("进入聊天 · 短按电源语音 · OK 发送 · 返回键回列表", symbol: "bubble.left.and.text.bubble.right.fill", duration: 2.2)
        case .back:
            SystemController.sendKey(CGKeyCode(kVK_Escape))
        default:
            break
        }
    }

    private func handleWeChatChatMode(button: RemoteButton, gesture: ButtonGesture) {
        // If user switched away from WeChat externally, fall back to normal mode
        if SystemController.frontmostBundleID() != "com.tencent.xinWeChat" {
            mode = .normal
            wechatSidebarFocused = false
            handleNormalMode(button: button, gesture: gesture)
            return
        }
        switch button {
        case .up:
            AIAppAutomation.focusWeChatChatHistory()
            SystemController.scroll(deltaY: gesture == .repeatTick ? 95 : 140)
        case .down:
            AIAppAutomation.focusWeChatChatHistory()
            SystemController.scroll(deltaY: gesture == .repeatTick ? -95 : -140)
        case .ok:
            SystemController.sendKey(CGKeyCode(kVK_Return))
            toastHUD.show("微信 · 已发送", symbol: "paperplane.fill", duration: 1.2)
        case .left, .back:
            mode = .normal
            wechatSidebarFocused = true
            DispatchQueue.global(qos: .userInteractive).async {
                AIAppAutomation.focusWeChatSidebar()
            }
            toastHUD.show("返回微信会话列表 · ▲▼ 切会话 · OK 进入", symbol: "list.bullet", duration: 1.8)
        default:
            break
        }
    }

    // MARK: - Safari Dedicated Modes (Scroll / Vim Link Nav / Action Menu / Tab Picker)
    private func handleSafariNormalMode(button: RemoteButton, gesture: ButtonGesture) {
        switch button {
        case .up:
            SafariAutomation.hoverSafariCenter()
            SystemController.scroll(deltaY: gesture == .repeatTick ? 110 : 160)
        case .down:
            SafariAutomation.hoverSafariCenter()
            SystemController.scroll(deltaY: gesture == .repeatTick ? -110 : -160)
        case .left:
            SafariAutomation.goBack()
            toastHUD.show("Safari · 后退", symbol: "chevron.backward", duration: 1.0)
        case .right:
            SafariAutomation.goForward()
            toastHUD.show("Safari · 前进", symbol: "chevron.forward", duration: 1.0)
        case .ok:
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                let count = SafariAutomation.enterLinkMode()
                DispatchQueue.main.async {
                    if count > 0 {
                        self?.mode = .safariLinkNav
                        self?.toastHUD.show("链接选择 (\(count) 个) · ▲▼ 逐个 · ◀▶ 跳5个 · OK 打开 · 返回键退出", symbol: "link.circle.fill", duration: 2.2)
                    } else if count == -1 {
                        self?.toastHUD.show("请在「系统设置 → 自动化」允许控制 Safari", symbol: "lock.shield.fill", duration: 3.0)
                    } else {
                        self?.toastHUD.show("当前屏幕未检测到可点击链接", symbol: "exclamationmark.triangle")
                    }
                }
            }
        case .back:
            SystemController.sendKey(CGKeyCode(kVK_Escape))
        default:
            break
        }
    }

    private func handleSafariLinkNavMode(button: RemoteButton) {
        if SystemController.frontmostBundleID() != "com.apple.Safari" {
            mode = .normal
            return
        }
        switch button {
        case .down:
            DispatchQueue.global(qos: .userInteractive).async { SafariAutomation.stepLink(delta: 1) }
        case .up:
            DispatchQueue.global(qos: .userInteractive).async { SafariAutomation.stepLink(delta: -1) }
        case .right:
            DispatchQueue.global(qos: .userInteractive).async { SafariAutomation.stepLink(delta: 5) }
        case .left:
            DispatchQueue.global(qos: .userInteractive).async { SafariAutomation.stepLink(delta: -5) }
        case .ok:
            mode = .normal
            DispatchQueue.global(qos: .userInteractive).async { SafariAutomation.activateCurrentLink() }
            toastHUD.show("已打开链接", symbol: "arrow.up.right.square.fill", duration: 1.2)
        case .back:
            mode = .normal
            DispatchQueue.global(qos: .userInteractive).async { SafariAutomation.exitLinkMode() }
            toastHUD.show("已退出链接选择", symbol: "xmark.circle", duration: 1.2)
        default:
            break
        }
    }

    private func openSafariActionMenu() {
        resetToNormal(silent: true)
        currentMenuOptions = [
            MenuOption(id: "tabs", title: "切换标签", subtitle: "选择打开的标签页", sfSymbol: "square.on.square"),
            MenuOption(id: "reload", title: "刷新页面", subtitle: "重新加载网页", sfSymbol: "arrow.clockwise"),
            MenuOption(id: "reader", title: "阅读器", subtitle: "开关阅读器视图", sfSymbol: "doc.plaintext"),
            MenuOption(id: "top", title: "回到顶部", subtitle: "平滑滚回页首", sfSymbol: "arrow.up.to.line"),
            MenuOption(id: "close_tab", title: "关闭标签", subtitle: "关闭当前标签页", sfSymbol: "xmark.square"),
            MenuOption(id: "reopen_tab", title: "恢复标签", subtitle: "恢复刚关闭的标签", sfSymbol: "arrow.uturn.left.square")
        ]
        menuSelectedIndex = 0
        mode = .safariActionMenu
        actionMenuHUD.update(
            title: "Safari 快捷控制  ·  ◀ ▶ 选择  ·  OK 执行  ·  返回键 取消",
            options: currentMenuOptions,
            selectedIndex: menuSelectedIndex
        )
    }

    private func handleSafariActionMenuMode(button: RemoteButton) {
        switch button {
        case .left, .up:
            menuSelectedIndex = (menuSelectedIndex - 1 + currentMenuOptions.count) % currentMenuOptions.count
            actionMenuHUD.update(
                title: "Safari 快捷控制  ·  ◀ ▶ 选择  ·  OK 执行  ·  返回键 取消",
                options: currentMenuOptions,
                selectedIndex: menuSelectedIndex
            )
        case .right, .down:
            menuSelectedIndex = (menuSelectedIndex + 1) % currentMenuOptions.count
            actionMenuHUD.update(
                title: "Safari 快捷控制  ·  ◀ ▶ 选择  ·  OK 执行  ·  返回键 取消",
                options: currentMenuOptions,
                selectedIndex: menuSelectedIndex
            )
        case .ok:
            let selected = currentMenuOptions[menuSelectedIndex].id
            actionMenuHUD.hide()
            switch selected {
            case "tabs":
                openSafariTabPicker()
            case "reload":
                mode = .normal
                SafariAutomation.reloadPage()
                toastHUD.show("Safari · 正在刷新", symbol: "arrow.clockwise")
            case "reader":
                mode = .normal
                SafariAutomation.toggleReader()
                toastHUD.show("Safari · 切换阅读器视图", symbol: "doc.plaintext")
            case "top":
                mode = .normal
                DispatchQueue.global(qos: .userInteractive).async { SafariAutomation.scrollToTop() }
                toastHUD.show("Safari · 已回到顶部", symbol: "arrow.up.to.line")
            case "close_tab":
                mode = .normal
                SafariAutomation.closeTab()
                toastHUD.show("Safari · 已关闭标签页", symbol: "xmark.square")
            case "reopen_tab":
                mode = .normal
                SafariAutomation.reopenClosedTab()
                toastHUD.show("Safari · 已恢复标签页", symbol: "arrow.uturn.left.square")
            default:
                mode = .normal
            }
        case .back:
            resetToNormal(silent: true)
        default:
            break
        }
    }

    private func openSafariTabPicker() {
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            let (titles, activeIdx, permissionDenied) = SafariAutomation.fetchTabs()
            DispatchQueue.main.async {
                guard let self = self else { return }
                if permissionDenied {
                    self.mode = .normal
                    self.toastHUD.show("请在「系统设置 → 自动化」允许控制 Safari", symbol: "lock.shield.fill", duration: 3.0)
                    return
                }
                guard !titles.isEmpty else {
                    self.mode = .normal
                    self.toastHUD.show("未检测到打开的 Safari 标签页", symbol: "exclamationmark.triangle")
                    return
                }
                self.safariTabTitles = titles
                self.safariTabSelectedIndex = min(activeIdx, titles.count - 1)
                self.mode = .safariTabPicker
                self.listPickerHUD.update(
                    title: "Safari 标签页 (\(titles.count))  ·  ▲ ▼ 选择  ·  OK 切换  ·  返回键取消",
                    items: self.safariTabTitles,
                    selectedIndex: self.safariTabSelectedIndex
                )
            }
        }
    }

    private func handleSafariTabPickerMode(button: RemoteButton) {
        guard !safariTabTitles.isEmpty else { resetToNormal(silent: true); return }
        switch button {
        case .up, .left:
            safariTabSelectedIndex = (safariTabSelectedIndex - 1 + safariTabTitles.count) % safariTabTitles.count
            listPickerHUD.update(
                title: "Safari 标签页 (\(safariTabTitles.count))  ·  ▲ ▼ 选择  ·  OK 切换  ·  返回键取消",
                items: safariTabTitles,
                selectedIndex: safariTabSelectedIndex
            )
        case .down, .right:
            safariTabSelectedIndex = (safariTabSelectedIndex + 1) % safariTabTitles.count
            listPickerHUD.update(
                title: "Safari 标签页 (\(safariTabTitles.count))  ·  ▲ ▼ 选择  ·  OK 切换  ·  返回键取消",
                items: safariTabTitles,
                selectedIndex: safariTabSelectedIndex
            )
        case .ok:
            let idx = safariTabSelectedIndex
            let title = safariTabTitles[idx]
            resetToNormal(silent: true)
            DispatchQueue.global(qos: .userInteractive).async {
                SafariAutomation.selectTab(index: idx)
            }
            toastHUD.show("已切到标签: \(title)", symbol: "safari.fill")
        case .back:
            resetToNormal(silent: true)
        default:
            break
        }
    }

    private func handleBackInActiveMode() {
        if case .safariLinkNav = mode {
            mode = .normal
            DispatchQueue.global(qos: .userInteractive).async { SafariAutomation.exitLinkMode() }
            toastHUD.show("已退出链接选择", symbol: "xmark.circle")
            return
        }
        if case .wechatChat = mode {
            mode = .normal
            wechatSidebarFocused = true
            DispatchQueue.global(qos: .userInteractive).async {
                AIAppAutomation.focusWeChatSidebar()
            }
            toastHUD.show("返回微信会话列表 · ▲▼ 切会话 · OK 进入", symbol: "list.bullet", duration: 1.8)
            return
        }
        var wasPopover = false
        var wasGeminiSettings = false
        if case .popoverNavigation(let label) = mode {
            wasPopover = true
            if label == "Gemini 用量与配额" {
                wasGeminiSettings = true
                SystemController.sendKey(CGKeyCode(kVK_ANSI_W), modifiers: [.maskCommand])
            } else {
                SystemController.sendKey(CGKeyCode(kVK_Escape))
            }
        } else if case .menuHoverNavigation = mode {
            wasPopover = true
            hoverRowCenters = []
            SystemController.sendKey(CGKeyCode(kVK_Escape))
        }
        resetToNormal(silent: true)
        toastHUD.show(wasGeminiSettings ? "已关闭 Gemini 设置" : "已返回常规模式", symbol: "arrow.uturn.backward")
        if wasPopover, let ai = TargetAIApp.from(bundleID: SystemController.frontmostBundleID()) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                AIAppAutomation.focusInputBox(in: ai)
            }
        }
    }

    private func resetToNormal(silent: Bool) {
        mode = .normal
        appSwitcherHUD.hide()
        actionMenuHUD.hide()
        listPickerHUD.hide()
        if !silent {
            toastHUD.show("常规模式", symbol: "appletvremote.gen4.fill")
        }
    }
}
