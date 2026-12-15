import Foundation
import AppKit
import Carbon.HIToolbox
import ApplicationServices

final class SystemController {
    // MARK: - System Volume & Mute (Triggers native macOS HUD)
    static func postMediaKey(_ keyType: Int32) {
        func send(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = Int((Int(keyType) << 16) | ((down ? 0xA : 0xB) << 8))
            if let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )?.cgEvent {
                ev.post(tap: .cghidEventTap)
            }
        }
        send(down: true)
        send(down: false)
    }

    static func volumeUp()   { postMediaKey(0) } // NX_KEYTYPE_SOUND_UP
    static func volumeDown() { postMediaKey(1) } // NX_KEYTYPE_SOUND_DOWN
    static func toggleMute() { postMediaKey(7) } // NX_KEYTYPE_MUTE

    // MARK: - Gemini Global Voice Input (Double-tap Left Option)
    static func triggerDoubleLeftOption() {
        DispatchQueue.global(qos: .userInteractive).async {
            let src = CGEventSource(stateID: .hidSystemState)
            let leftOption: CGKeyCode = CGKeyCode(kVK_Option) // 0x3A
            // Include NX_DEVICELALTKEYMASK (0x20) so apps specifically listening for *Left* Option recognize it
            let leftOptionFlags = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x00000020)

            func postOption(down: Bool) {
                guard let ev = CGEvent(keyboardEventSource: src, virtualKey: leftOption, keyDown: down) else { return }
                ev.type = .flagsChanged
                ev.flags = down ? leftOptionFlags : []
                ev.post(tap: .cghidEventTap)
            }

            postOption(down: true)
            usleep(45_000)
            postOption(down: false)
            usleep(90_000)
            postOption(down: true)
            usleep(45_000)
            postOption(down: false)
        }
    }

    // MARK: - Keyboard Synthesis
    static func sendKey(_ keyCode: CGKeyCode, modifiers: CGEventFlags = []) {
        let src = CGEventSource(stateID: .hidSystemState)
        if let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true) {
            down.flags = modifiers
            down.post(tap: .cghidEventTap)
        }
        usleep(12_000)
        if let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
            up.flags = modifiers
            up.post(tap: .cghidEventTap)
        }
    }

    /// Sends an arrow key with full macOS arrow flags (numericPad + secondaryFn).
    /// Uses *Right* Option (kVK_RightOption, 0x3D) so rapid presses NEVER trigger
    /// Gemini's Double-Left-Option global voice input shortcut!
    static func sendArrow(_ keyCode: CGKeyCode, option: Bool = false, command: Bool = false) {
        DispatchQueue.global(qos: .userInteractive).async {
            let src = CGEventSource(stateID: .hidSystemState)
            let rightOptMask: UInt64 = CGEventFlags.maskAlternate.rawValue | 0x00000040 // NX_DEVICERALTKEYMASK
            var rawFlags: UInt64 = CGEventFlags.maskNumericPad.rawValue | CGEventFlags.maskSecondaryFn.rawValue
            if option  { rawFlags |= rightOptMask }
            if command { rawFlags |= CGEventFlags.maskCommand.rawValue }
            let flags = CGEventFlags(rawValue: rawFlags)

            if option, let optDown = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_RightOption), keyDown: true) {
                optDown.type = .flagsChanged
                optDown.flags = CGEventFlags(rawValue: rightOptMask | (command ? CGEventFlags.maskCommand.rawValue : 0))
                optDown.post(tap: .cghidEventTap)
                usleep(12_000)
            }
            if command, let cmdDown = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Command), keyDown: true) {
                cmdDown.type = .flagsChanged
                cmdDown.flags = CGEventFlags(rawValue: (option ? rightOptMask : 0) | CGEventFlags.maskCommand.rawValue)
                cmdDown.post(tap: .cghidEventTap)
                usleep(12_000)
            }

            if let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true) {
                down.flags = flags
                down.post(tap: .cghidEventTap)
            }
            usleep(20_000)
            if let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
                up.flags = flags
                up.post(tap: .cghidEventTap)
            }

            if command, let cmdUp = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Command), keyDown: false) {
                usleep(12_000)
                cmdUp.type = .flagsChanged
                cmdUp.flags = option ? CGEventFlags(rawValue: rightOptMask) : []
                cmdUp.post(tap: .cghidEventTap)
            }
            if option, let optUp = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_RightOption), keyDown: false) {
                usleep(12_000)
                optUp.type = .flagsChanged
                optUp.flags = []
                optUp.post(tap: .cghidEventTap)
            }
        }
    }

    // MARK: - Smooth Scrolling
    static func scroll(deltaY: Int32) {
        guard let ev = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: deltaY,
            wheel2: 0,
            wheel3: 0
        ) else { return }
        ev.post(tap: .cghidEventTap)
    }

    // MARK: - Optional Hammerspoon Edge TTS Integration
    static func isHammerspoonTTSActive() -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        proc.arguments = ["-f", "hs_edge_tts_"]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
        proc.waitUntilExit()
        return proc.terminationStatus == 0
    }

    static func triggerHammerspoonTTS(webpageMode: Bool = false) {
        let key: CGKeyCode = webpageMode ? CGKeyCode(kVK_ANSI_E) : CGKeyCode(kVK_ANSI_S)
        sendKey(key, modifiers: [.maskControl, .maskAlternate, .maskCommand])
    }

    // MARK: - Sleep Display
    static func sleepDisplay() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["displaysleepnow"]
        try? proc.run()
    }

    // MARK: - App Activation & Switcher List
    static func activateApp(bundleID: String) -> Bool {
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        if let running = matches.first(where: { $0.activationPolicy == .regular && !$0.isTerminated }) ?? matches.first {
            focusApp(running, windowIndex: 0)
            return true
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
            return true
        }
        return false
    }

    static func frontmostBundleID() -> String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    /// Ensures the mouse cursor is inside the frontmost app's main/focused window so scroll wheel
    /// events always target the active app rather than whatever window the cursor was left over.
    static func ensureCursorInsideFrontmostWindow() {
        guard AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication,
              let win = primaryWindow(for: app, windowIndex: 0),
              let frame = windowFrame(win) else { return }

        if let loc = CGEvent(source: nil)?.location, frame.contains(loc) {
            return
        }
        moveCursorToWindowCenter(frame)
    }

    private static func windowFrame(_ win: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let pv = posRef, let sv = sizeRef else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &pt)
        AXValueGetValue(sv as! AXValue, .cgSize, &sz)
        guard sz.width > 100 && sz.height > 100 else { return nil }
        return CGRect(origin: pt, size: sz)
    }

    private static func primaryWindow(for app: NSRunningApplication, windowIndex: Int) -> AXUIElement? {
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winsRef: CFTypeRef?
        let wins = (AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success)
            ? (winsRef as? [AXUIElement] ?? [])
            : []

        if windowIndex > 0, windowIndex < wins.count {
            return wins[windowIndex]
        }

        // For index 0, prefer focused/main window if it has a valid visible frame, else first large window
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var ref: CFTypeRef?
            if AXUIElementCopyAttributeValue(axApp, attr as CFString, &ref) == .success,
               let w = ref {
                let win = w as! AXUIElement
                if windowFrame(win) != nil {
                    return win
                }
            }
        }
        if let firstValid = wins.first(where: { windowFrame($0) != nil }) {
            return firstValid
        }
        return wins.first
    }

    private static func moveCursorToWindowCenter(_ frame: CGRect) {
        let center = CGPoint(x: frame.minX + frame.width * 0.55, y: frame.minY + frame.height * 0.5)
        if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: center, mouseButton: .left) {
            move.post(tap: .cghidEventTap)
        }
    }

    static func runningSwitcherApps() -> [SwitcherAppItem] {
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && !app.isTerminated && app.bundleIdentifier != Bundle.main.bundleIdentifier
        }

        // Prioritize Gemini, Antigravity, WeChat, then current frontmost, then others
        let priority: [String: Int] = [
            TargetAIApp.gemini.rawValue: 0,
            TargetAIApp.antigravity.rawValue: 1,
            "com.tencent.xinWeChat": 2
        ]

        let sorted = apps.sorted { a, b in
            let aId = a.bundleIdentifier ?? ""
            let bId = b.bundleIdentifier ?? ""
            if aId == frontBundle && bId != frontBundle { return true }
            if bId == frontBundle && aId != frontBundle { return false }
            let pa = priority[aId] ?? 100
            let pb = priority[bId] ?? 100
            if pa != pb { return pa < pb }
            return (a.localizedName ?? "") < (b.localizedName ?? "")
        }

        return sorted.map { app in
            let titles = windowTitles(for: app)
            return SwitcherAppItem(
                app: app,
                name: app.localizedName ?? "App",
                icon: app.icon ?? NSImage(named: NSImage.applicationIconName)!,
                bundleID: app.bundleIdentifier ?? "",
                windowTitles: titles
            )
        }
    }

    static func windowTitles(for app: NSRunningApplication) -> [String] {
        guard AXIsProcessTrusted() else { return [] }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
              let wins = winsRef as? [AXUIElement] else {
            return []
        }
        return wins.compactMap { win in
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleRef)
            let t = (titleRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? nil : t
        }
    }

    static func focusApp(_ app: NSRunningApplication, windowIndex: Int = 0) {
        app.unhide()
        app.activate(options: [.activateAllWindows])
        guard AXIsProcessTrusted(), windowIndex >= 0 else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        if let win = primaryWindow(for: app, windowIndex: windowIndex) {
            AXUIElementPerformAction(win, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(win, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(win, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            // Move mouse cursor to the center of the focused window so scroll wheel always scrolls THIS app
            if let frame = windowFrame(win) {
                moveCursorToWindowCenter(frame)
            }
        }
    }
}
