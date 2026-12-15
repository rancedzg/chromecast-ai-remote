import Foundation
import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let coordinator = RemoteCoordinator()

    private let btleStatusItem = NSMenuItem(title: "按键通道: 启动中...", action: nil, keyEquivalent: "")
    private let lastKeyItem    = NSMenuItem(title: "最近按键: 无", action: nil, keyEquivalent: "")
    private let axStatusItem   = NSMenuItem(title: "辅助功能权限: 检查中...", action: #selector(requestAccessibility), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBar()
        bindStatusCallbacks()
        updateAccessibilityStatus()
        coordinator.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.stop()
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "appletvremote.gen4.fill", accessibilityDescription: "Chromecast AI Remote")
            btn.image?.isTemplate = true
        }

        let menu = NSMenu()
        let titleItem = NSMenuItem(title: "Chromecast AI 控制器", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(.separator())

        btleStatusItem.isEnabled = false
        lastKeyItem.isEnabled = false
        menu.addItem(btleStatusItem)
        menu.addItem(lastKeyItem)
        menu.addItem(.separator())

        axStatusItem.target = self
        menu.addItem(axStatusItem)

        let testVoice = NSMenuItem(title: "测试 Gemini 语音输入（双击左 Option）", action: #selector(testVoiceInput), keyEquivalent: "")
        testVoice.target = self
        menu.addItem(testVoice)

        let refreshAX = NSMenuItem(title: "刷新权限状态", action: #selector(updateAccessibilityStatus), keyEquivalent: "")
        refreshAX.target = self
        menu.addItem(refreshAX)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 Chromecast AI 控制器", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func bindStatusCallbacks() {
        coordinator.btleMonitor.onStatusChange = { [weak self] status in
            self?.btleStatusItem.title = "按键通道: \(status)"
        }
        coordinator.onLastKeyUpdated = { [weak self] desc in
            self?.lastKeyItem.title = "最近按键: \(desc)"
        }
    }

    @objc private func updateAccessibilityStatus() {
        let trusted = AXIsProcessTrusted()
        axStatusItem.title = trusted
            ? "辅助功能权限: ✅ 已授权"
            : "辅助功能权限: ⚠️ 未授权（点击去授权）"
    }

    @objc private func requestAccessibility() {
        let opts: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.updateAccessibilityStatus()
        }
    }

    @objc private func testVoiceInput() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            SystemController.triggerDoubleLeftOption()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
