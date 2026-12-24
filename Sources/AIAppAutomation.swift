import Foundation
import AppKit
import ApplicationServices
import Carbon.HIToolbox

final class AIAppAutomation {

    private static let cacheLock = NSLock()
    private static var elementCache: [String: AXUIElement] = [:]

    // MARK: - Cache Helpers
    private static func cachedElement(key: String) -> AXUIElement? {
        cacheLock.lock()
        let el = elementCache[key]
        cacheLock.unlock()
        guard let el = el else { return nil }
        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &roleRef) == .success {
            return el
        }
        cacheLock.lock()
        elementCache.removeValue(forKey: key)
        cacheLock.unlock()
        return nil
    }

    private static func storeCache(key: String, element: AXUIElement?) {
        cacheLock.lock()
        if let el = element {
            elementCache[key] = el
        } else {
            elementCache.removeValue(forKey: key)
        }
        cacheLock.unlock()
    }

    /// Pre-warms composer buttons in the background while the user is browsing the HUD menu,
    /// so clicking Model / Attachment is near-instant (<20ms).
    static func prewarm(for target: TargetAIApp) {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = resolveModelButton(in: target)
            _ = resolveAttachmentButton(in: target)
            _ = resolveInputBox(in: target)
            if target == .antigravity {
                _ = resolveUsageButton(in: .antigravity)
            }
        }
    }

    // MARK: - Low-level AX Helpers
    private static func axAppElement(for target: TargetAIApp) -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: target.rawValue).first else {
            return nil
        }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        if target == .antigravity {
            AXUIElementSetAttributeValue(axApp, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        return axApp
    }

    private static func mainWindow(of target: TargetAIApp) -> AXUIElement? {
        guard let axApp = axAppElement(for: target) else { return nil }
        var winRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
           let w = winRef {
            return (w as! AXUIElement)
        }
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winRef) == .success,
           let wins = winRef as? [AXUIElement], let first = wins.first {
            return first
        }
        return nil
    }

    /// Traverses the AX tree. When `reverseOrder` is true, visits children from last to first
    /// so bottom-of-window composer toolbars (Model, Attach, Input) are found in ~15ms instead of
    /// scanning hundreds of chat history nodes first.
    private static func findElement(
        in root: AXUIElement,
        maxDepth: Int = 36,
        reverseOrder: Bool = true,
        matching predicate: (_ role: String, _ title: String, _ desc: String, _ ident: String) -> Bool
    ) -> AXUIElement? {
        var stack: [(AXUIElement, Int)] = [(root, 0)]
        var visited = 0
        while !stack.isEmpty && visited < 2200 {
            let (el, depth) = stack.removeLast()
            visited += 1

            var roleRef: CFTypeRef?; var titleRef: CFTypeRef?; var descRef: CFTypeRef?; var idRef: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &roleRef)
            AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &titleRef)
            AXUIElementCopyAttributeValue(el, kAXDescriptionAttribute as CFString, &descRef)
            AXUIElementCopyAttributeValue(el, kAXIdentifierAttribute as CFString, &idRef)

            let role = roleRef as? String ?? ""
            let title = titleRef as? String ?? ""
            let desc = descRef as? String ?? ""
            let ident = idRef as? String ?? ""

            if predicate(role, title, desc, ident) {
                return el
            }

            if depth < maxDepth {
                var chRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
                   let children = chRef as? [AXUIElement] {
                    // Since we pop from the end of `stack` (DFS), pushing in normal order
                    // visits the LAST child first (reverseOrder == true)!
                    if reverseOrder {
                        for c in children { stack.append((c, depth + 1)) }
                    } else {
                        for c in children.reversed() { stack.append((c, depth + 1)) }
                    }
                }
            }
        }
        return nil
    }

    @discardableResult
    private static func pressElement(_ el: AXUIElement) -> Bool {
        if AXUIElementPerformAction(el, kAXPressAction as CFString) == .success {
            return true
        }
        if AXUIElementPerformAction(el, kAXShowMenuAction as CFString) == .success {
            return true
        }
        return false
    }

    // MARK: - Cached Element Resolvers
    private static func resolveModelButton(in target: TargetAIApp) -> AXUIElement? {
        let key = "\(target.rawValue).model"
        if let cached = cachedElement(key: key) { return cached }
        guard let win = mainWindow(of: target) else { return nil }
        let found: AXUIElement?
        switch target {
        case .gemini:
            found = findElement(in: win, maxDepth: 16, reverseOrder: false) { _, _, desc, id in
                id == "tab_stop_model_selector" || desc.contains("选择模型")
            }
        case .antigravity:
            found = findElement(in: win, maxDepth: 42, reverseOrder: true) { role, _, desc, _ in
                (role == "AXPopUpButton" || role == "AXButton") &&
                (desc.hasPrefix("Select model") || desc.hasPrefix("选择模型"))
            }
        }
        storeCache(key: key, element: found)
        return found
    }

    private static func resolveAttachmentButton(in target: TargetAIApp) -> AXUIElement? {
        let key = "\(target.rawValue).attach"
        if let cached = cachedElement(key: key) { return cached }
        guard let win = mainWindow(of: target) else { return nil }
        let found: AXUIElement?
        switch target {
        case .gemini:
            found = findElement(in: win, maxDepth: 16, reverseOrder: false) { role, _, desc, _ in
                role == "AXButton" && (desc == "附加" || desc.localizedCaseInsensitiveContains("attach"))
            }
        case .antigravity:
            found = findElement(in: win, maxDepth: 42, reverseOrder: true) { role, _, desc, _ in
                (role == "AXPopUpButton" || role == "AXButton") &&
                (desc == "Add Context" || desc == "添加上下文")
            }
        }
        storeCache(key: key, element: found)
        return found
    }

    private static func resolveInputBox(in target: TargetAIApp) -> AXUIElement? {
        let key = "\(target.rawValue).input"
        if let cached = cachedElement(key: key) { return cached }
        guard let win = mainWindow(of: target) else { return nil }
        let found = findElement(in: win, maxDepth: 42, reverseOrder: target == .antigravity) { role, _, desc, _ in
            role == "AXTextArea" && (desc.contains("Gemini") || desc == "Message input" || desc.contains("输入"))
        }
        storeCache(key: key, element: found)
        return found
    }

    static func focusInputBox(in target: TargetAIApp) {
        DispatchQueue.global(qos: .userInteractive).async {
            guard let box = resolveInputBox(in: target) else { return }
            AXUIElementSetAttributeValue(box, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            if target == .antigravity {
                clickElementCenter(box)
            } else {
                AXUIElementPerformAction(box, kAXPressAction as CFString)
            }
        }
    }

    // MARK: - WeChat Window Focus Helpers (Qt6 renders no internal AX tree)
    private static func wechatMainWindowFrame() -> CGRect? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.tencent.xinWeChat").first else {
            return nil
        }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
              let wins = winsRef as? [AXUIElement] else { return nil }

        var bestFrame: CGRect?
        for w in wins {
            guard let f = elementFrame(w), f.width > 400 && f.height > 400 else { continue }
            var tRef: CFTypeRef?
            AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &tRef)
            if (tRef as? String) == "微信" {
                return f
            }
            if bestFrame == nil || (f.width * f.height) > (bestFrame!.width * bestFrame!.height) {
                bestFrame = f
            }
        }
        return bestFrame
    }

    static func focusWeChatSidebar() {
        guard let f = wechatMainWindowFrame() else { return }
        // Left icon rail is ~60px; conversation list sits around x + 150, top conversation around y + 100
        let pt = CGPoint(x: f.minX + 150, y: f.minY + 100)
        clickPoint(pt)
    }

    static func focusWeChatInputBox() {
        guard let f = wechatMainWindowFrame() else { return }
        // Right pane chat input area sits near bottom-right of the WeChat window
        let pt = CGPoint(x: f.minX + f.width * 0.65, y: f.maxY - 75)
        clickPoint(pt)
    }

    static func focusWeChatChatHistory() {
        guard let f = wechatMainWindowFrame() else { return }
        let pt = CGPoint(x: f.minX + f.width * 0.65, y: f.minY + f.height * 0.45)
        hoverPoint(pt)
    }

    // MARK: - Actions
    static func sendMessage(in target: TargetAIApp) {
        if let box = resolveInputBox(in: target) {
            AXUIElementSetAttributeValue(box, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            usleep(25_000)
        }
        SystemController.sendKey(CGKeyCode(kVK_Return))
    }

    static func newChat(in target: TargetAIApp) {
        switch target {
        case .gemini:
            if let win = mainWindow(of: .gemini),
               let btn = findElement(in: win, maxDepth: 14, reverseOrder: false, matching: { _, _, _, id in id == "newChat_button" }) {
                if pressElement(btn) { return }
            }
            SystemController.sendKey(CGKeyCode(kVK_ANSI_O), modifiers: [.maskCommand, .maskShift])
        case .antigravity:
            if let win = mainWindow(of: .antigravity),
               let btn = findElement(in: win, maxDepth: 42, reverseOrder: false, matching: { role, title, desc, _ in
                   role == "AXButton" && (desc.localizedCaseInsensitiveContains("new conversation") ||
                                          title.localizedCaseInsensitiveContains("new conversation") ||
                                          desc.localizedCaseInsensitiveContains("new chat") ||
                                          title.localizedCaseInsensitiveContains("new chat") ||
                                          desc.contains("新对话") || title.contains("新对话") ||
                                          desc.contains("新建对话") || title.contains("新建对话"))
               }) {
                if pressElement(btn) { return }
            }
            SystemController.sendKey(CGKeyCode(kVK_ANSI_N), modifiers: [.maskCommand])
        }
    }

    static func toggleGeminiMode() {
        SystemController.sendKey(CGKeyCode(kVK_ANSI_Period), modifiers: [.maskCommand])
    }

    private static func resolveUsageButton(in target: TargetAIApp) -> AXUIElement? {
        guard target == .antigravity else { return nil }
        let key = "\(target.rawValue).usage"
        if let cached = cachedElement(key: key) { return cached }
        guard let win = mainWindow(of: .antigravity) else { return nil }
        let found = findElement(in: win, maxDepth: 42, reverseOrder: true) { role, _, desc, _ in
            (role == "AXPopUpButton" || role == "AXButton") &&
            (desc.localizedCaseInsensitiveContains("context window") ||
             desc.contains("上下文窗口") ||
             desc.contains("用量"))
        }
        storeCache(key: key, element: found)
        return found
    }

    private static func clickElementCenter(_ el: AXUIElement) {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef else {
            return
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &pt)
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &sz)
        let center = CGPoint(x: pt.x + sz.width / 2, y: pt.y + sz.height / 2)
        let savedLoc = CGEvent(source: nil)?.location

        if let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: center, mouseButton: .left),
           let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: center, mouseButton: .left) {
            down.post(tap: .cghidEventTap)
            usleep(20_000)
            up.post(tap: .cghidEventTap)
        }
        if let saved = savedLoc,
           let moveBack = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: saved, mouseButton: .left) {
            usleep(15_000)
            moveBack.post(tap: .cghidEventTap)
        }
    }

    static func openUsageView(in target: TargetAIApp) -> Bool {
        switch target {
        case .gemini:
            // Open Gemini Settings (Cmd + ,), then select "用量限额" in the focused Settings window
            SystemController.sendKey(CGKeyCode(kVK_ANSI_Comma), modifiers: [.maskCommand])
            DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.35) {
                guard let axApp = axAppElement(for: .gemini) else { return }
                var winRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
                      let focusedWin = winRef else { return }
                let win = focusedWin as! AXUIElement

                // DFS search checking title, description, AND value (SwiftUI AXStaticText stores text in kAXValueAttribute)
                var stack: [(AXUIElement, Int)] = [(win, 0)]
                var visited = 0
                while !stack.isEmpty && visited < 800 {
                    let (el, depth) = stack.removeLast()
                    visited += 1
                    var tRef: CFTypeRef?; var dRef: CFTypeRef?; var vRef: CFTypeRef?
                    AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &tRef)
                    AXUIElementCopyAttributeValue(el, kAXDescriptionAttribute as CFString, &dRef)
                    AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &vRef)
                    let t = tRef as? String ?? ""
                    let d = dRef as? String ?? ""
                    let v = vRef as? String ?? ""
                    if t.contains("用量限额") || d.contains("用量限额") || v.contains("用量限额") ||
                       t.localizedCaseInsensitiveContains("usage limit") || v.localizedCaseInsensitiveContains("usage limit") {
                        // Try selecting ancestor AXRow first, and also click its center for SwiftUI NavigationSplitView
                        var cur = el
                        for _ in 0..<4 {
                            var pRef: CFTypeRef?
                            if AXUIElementCopyAttributeValue(cur, kAXParentAttribute as CFString, &pRef) == .success, let p = pRef {
                                cur = p as! AXUIElement
                                var rRef: CFTypeRef?
                                AXUIElementCopyAttributeValue(cur, kAXRoleAttribute as CFString, &rRef)
                                if (rRef as? String) == "AXRow" {
                                    AXUIElementSetAttributeValue(cur, kAXSelectedAttribute as CFString, kCFBooleanTrue)
                                    break
                                }
                            }
                        }
                        clickElementCenter(el)
                        return
                    }
                    if depth < 12 {
                        var chRef: CFTypeRef?
                        if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
                           let children = chRef as? [AXUIElement] {
                            for c in children.reversed() { stack.append((c, depth + 1)) }
                        }
                    }
                }
            }
            return true
        case .antigravity:
            guard let btn = resolveUsageButton(in: .antigravity) else { return false }
            return pressElement(btn)
        }
    }

    static func openModelPicker(in target: TargetAIApp) -> Bool {
        guard let btn = resolveModelButton(in: target) else { return false }
        return pressElement(btn)
    }

    static func hoverPoint(_ pt: CGPoint) {
        if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: pt, mouseButton: .left) {
            move.post(tap: .cghidEventTap)
        }
    }

    static func clickPoint(_ pt: CGPoint) {
        if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: pt, mouseButton: .left) {
            move.post(tap: .cghidEventTap)
        }
        usleep(20_000)
        if let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: pt, mouseButton: .left),
           let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: pt, mouseButton: .left) {
            down.post(tap: .cghidEventTap)
            usleep(25_000)
            up.post(tap: .cghidEventTap)
        }
    }

    /// Collects the clickable row centers inside Gemini's currently open folder NSMenu/Popover,
    /// skipping the top search text field so Up/Down can hover and OK can click each folder directly.
    static func collectGeminiFolderRowCenters() -> [CGPoint] {
        guard let axApp = axAppElement(for: .gemini) else { return [] }

        // Look across all windows (NSMenu/NSPopover appears as an AXMenu or separate window)
        var roots: [AXUIElement] = []
        var winsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
           let wins = winsRef as? [AXUIElement] {
            roots.append(contentsOf: wins)
        }
        var chRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXChildrenAttribute as CFString, &chRef) == .success,
           let ch = chRef as? [AXUIElement] {
            for c in ch {
                var rRef: CFTypeRef?
                AXUIElementCopyAttributeValue(c, kAXRoleAttribute as CFString, &rRef)
                let role = rRef as? String ?? ""
                if role == "AXMenu" || role == "AXPopover" || role == "AXWindow" {
                    roots.append(c)
                }
            }
        }

        // First locate the "搜索文件夹" search field (or "添加新文件夹" button) to bound the menu's X/Y area
        var menuMinX: CGFloat?
        var menuMaxX: CGFloat?
        var searchBottomY: CGFloat?
        var candidatePoints: [(y: CGFloat, center: CGPoint)] = []

        func frameOf(_ el: AXUIElement) -> CGRect? {
            var posRef: CFTypeRef?; var sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let pv = posRef, let sv = sizeRef else { return nil }
            var pt = CGPoint.zero; var sz = CGSize.zero
            AXValueGetValue(pv as! AXValue, .cgPoint, &pt)
            AXValueGetValue(sv as! AXValue, .cgSize, &sz)
            guard sz.width > 10 && sz.height > 8 else { return nil }
            return CGRect(origin: pt, size: sz)
        }

        for root in roots {
            var stack: [(AXUIElement, Int)] = [(root, 0)]
            var visited = 0
            while !stack.isEmpty && visited < 1200 {
                let (el, depth) = stack.removeLast()
                visited += 1
                var rRef: CFTypeRef?; var tRef: CFTypeRef?; var dRef: CFTypeRef?; var vRef: CFTypeRef?; var phRef: CFTypeRef?
                AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &rRef)
                AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &tRef)
                AXUIElementCopyAttributeValue(el, kAXDescriptionAttribute as CFString, &dRef)
                AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &vRef)
                AXUIElementCopyAttributeValue(el, kAXPlaceholderValueAttribute as CFString, &phRef)
                let role = rRef as? String ?? ""
                let title = tRef as? String ?? ""
                let desc = dRef as? String ?? ""
                let val = vRef as? String ?? ""
                let ph = phRef as? String ?? ""

                if role == "AXTextField" && (ph.contains("搜索文件夹") || desc.contains("搜索文件夹") || ph.localizedCaseInsensitiveContains("search folder")) {
                    if let f = frameOf(el) {
                        menuMinX = f.minX - 40
                        menuMaxX = f.maxX + 60
                        searchBottomY = f.maxY + 4
                    }
                } else if role == "AXMenuItem" || role == "AXButton" || role == "AXStaticText" || role == "AXGroup" {
                    let text = title.isEmpty ? (desc.isEmpty ? val : desc) : title
                    if !text.isEmpty && !text.contains("搜索文件夹") && !text.contains("文件夹") || text.contains("添加新文件夹") {
                        if let f = frameOf(el), f.height >= 12 && f.height <= 56 && f.width >= 20 && f.width <= 380 {
                            candidatePoints.append((y: f.midY, center: CGPoint(x: f.midX, y: f.midY)))
                        }
                    }
                }

                if depth < 12 {
                    var cRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &cRef) == .success,
                       let children = cRef as? [AXUIElement] {
                        for c in children.reversed() { stack.append((c, depth + 1)) }
                    }
                }
            }
        }

        guard let minX = menuMinX, let maxX = menuMaxX, let minY = searchBottomY else {
            return []
        }

        // Filter candidates strictly inside the menu column and below the search bar, then deduplicate by Y (~26px per row)
        let filtered = candidatePoints
            .filter { $0.center.x >= minX && $0.center.x <= maxX && $0.y > minY && $0.y < minY + 520 }
            .sorted { $0.y < $1.y }

        var rows: [CGPoint] = []
        for item in filtered {
            if let last = rows.last, abs(item.y - last.y) < 24 {
                continue
            }
            // Center X horizontally inside the menu column so clicking always lands safely on the row
            let safeX = (minX + maxX) / 2
            rows.append(CGPoint(x: safeX, y: item.y))
        }
        return rows
    }

    private static func elementFrame(_ el: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?; var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let pv = posRef, let sv = sizeRef else { return nil }
        var pt = CGPoint.zero; var sz = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &pt)
        AXValueGetValue(sv as! AXValue, .cgSize, &sz)
        guard sz.width > 4 && sz.height > 4 else { return nil }
        return CGRect(origin: pt, size: sz)
    }

    private static func resolveGeminiFolderButton() -> AXUIElement? {
        guard let win = mainWindow(of: .gemini) else { return nil }

        // 1. Direct match by "文件夹" / "folder" (excluding any Remove/移除 buttons)
        if let btn = findElement(in: win, maxDepth: 16, reverseOrder: false, matching: { role, title, desc, ident in
            guard ["AXButton", "AXPopUpButton", "AXMenuButton"].contains(role) else { return false }
            let combined = "\(title) \(desc)"
            if combined.localizedCaseInsensitiveContains("remove") || combined.contains("移除") || combined.contains("删除") {
                return false
            }
            return title.contains("文件夹") || desc.contains("文件夹") ||
                   title.localizedCaseInsensitiveContains("folder") ||
                   desc.localizedCaseInsensitiveContains("folder") ||
                   ident.localizedCaseInsensitiveContains("folder")
        }) {
            return btn
        }

        // 2. When 1+ folder is already selected, scan toolbar buttons between "附加" (+) and "共享屏幕",
        //    strictly skipping any "Remove ..." (×) button so we never accidentally unselect an existing folder!
        guard let attachBtn = resolveAttachmentButton(in: .gemini),
              let attachFrame = elementFrame(attachBtn),
              let shareBtn = findElement(in: win, maxDepth: 16, reverseOrder: false, matching: { role, _, desc, _ in
                  role == "AXButton" && (desc == "共享屏幕" || desc.localizedCaseInsensitiveContains("share screen"))
              }),
              let shareFrame = elementFrame(shareBtn) else {
            return nil
        }

        let minX = attachFrame.maxX - 2
        let maxX = shareFrame.minX + 2
        let midY = attachFrame.midY

        var candidates: [(el: AXUIElement, frame: CGRect)] = []
        var stack: [(AXUIElement, Int)] = [(win, 0)]
        var visited = 0
        while !stack.isEmpty && visited < 600 {
            let (el, depth) = stack.removeLast()
            visited += 1
            var rRef: CFTypeRef?; var tRef: CFTypeRef?; var dRef: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &rRef)
            AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &tRef)
            AXUIElementCopyAttributeValue(el, kAXDescriptionAttribute as CFString, &dRef)
            let role = rRef as? String ?? ""
            let combined = "\(tRef as? String ?? "") \(dRef as? String ?? "")"
            if ["AXButton", "AXPopUpButton", "AXMenuButton"].contains(role),
               !combined.localizedCaseInsensitiveContains("remove"),
               !combined.contains("移除"),
               !combined.contains("删除"),
               let f = elementFrame(el),
               f.midX > minX && f.midX < maxX && abs(f.midY - midY) < 20 {
                candidates.append((el, f))
            }
            if depth < 12 {
                var cRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &cRef) == .success,
                   let children = cRef as? [AXUIElement] {
                    for c in children.reversed() { stack.append((c, depth + 1)) }
                }
            }
        }
        // Pick the widest non-Remove button (the folder dropdown chip, never a tiny × icon)
        return candidates.max(by: { $0.frame.width < $1.frame.width })?.el
    }

    /// Finds and clicks the "Copy" button of the latest (bottom-most) AI response in Gemini or Antigravity.
    static func copyLastAIResponse(in target: TargetAIApp) -> Bool {
        guard let win = mainWindow(of: target) else { return false }
        let beforeCount = NSPasteboard.general.changeCount

        var matches: [(el: AXUIElement, y: CGFloat)] = []
        var stack: [(AXUIElement, Int)] = [(win, 0)]
        var visited = 0
        let maxDepth = (target == .antigravity) ? 42 : 18

        while !stack.isEmpty && visited < 3000 {
            let (el, depth) = stack.removeLast()
            visited += 1
            var rRef: CFTypeRef?; var dRef: CFTypeRef?; var idRef: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &rRef)
            AXUIElementCopyAttributeValue(el, kAXDescriptionAttribute as CFString, &dRef)
            AXUIElementCopyAttributeValue(el, kAXIdentifierAttribute as CFString, &idRef)
            let role = rRef as? String ?? ""
            let desc = dRef as? String ?? ""
            let ident = idRef as? String ?? ""

            if role == "AXButton" {
                let isCopy: Bool
                switch target {
                case .gemini:
                    isCopy = (desc == "复制回答" || (ident == "copy-button" && desc.contains("复制")))
                case .antigravity:
                    isCopy = (desc == "Copy" || desc == "Copy response" || desc == "复制")
                }
                if isCopy {
                    let y = elementFrame(el)?.midY ?? 0
                    matches.append((el, y))
                }
            }

            if depth < maxDepth {
                var cRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &cRef) == .success,
                   let children = cRef as? [AXUIElement] {
                    for c in children { stack.append((c, depth + 1)) }
                }
            }
        }

        // Pick the bottom-most Copy button (largest Y in screen coordinates), or last discovered
        guard let targetBtn = matches.max(by: { $0.y < $1.y })?.el ?? matches.last?.el else {
            return false
        }

        if !pressElement(targetBtn) {
            clickElementCenter(targetBtn)
        }

        // Wait up to 250ms for clipboard to update
        for _ in 0..<10 {
            if NSPasteboard.general.changeCount != beforeCount {
                return true
            }
            usleep(25_000)
        }
        return NSPasteboard.general.changeCount != beforeCount
    }

    static func openGeminiFolderMenu() -> Bool {
        guard let targetBtn = resolveGeminiFolderButton() else { return false }
        if pressElement(targetBtn) { return true }
        clickElementCenter(targetBtn)
        return true
    }

    static func openAttachmentMenu(in target: TargetAIApp) -> Bool {
        guard let btn = resolveAttachmentButton(in: target) else { return false }
        return pressElement(btn)
    }

    /// Returns `true` only if an active Stop/Cancel button was found and pressed.
    static func stopGenerating(in target: TargetAIApp) -> Bool {
        guard let win = mainWindow(of: target) else { return false }
        switch target {
        case .gemini:
            if let btn = findElement(in: win, maxDepth: 16, reverseOrder: false, matching: { role, _, desc, id in
                role == "AXButton" && (desc.contains("停止") || desc.localizedCaseInsensitiveContains("stop") || id.contains("stop"))
            }) {
                return pressElement(btn)
            }
            return false
        case .antigravity:
            if let btn = findElement(in: win, maxDepth: 42, reverseOrder: true, matching: { role, _, desc, _ in
                role == "AXButton" && (desc.hasPrefix("Cancel") ||
                                       desc.localizedCaseInsensitiveContains("stop") ||
                                       desc.hasPrefix("取消") ||
                                       desc.contains("停止"))
            }) {
                return pressElement(btn)
            }
            return false
        }
    }

    static func toggleSidebar(in target: TargetAIApp) -> Bool {
        guard let win = mainWindow(of: target) else { return false }
        switch target {
        case .gemini:
            if let btn = findElement(in: win, maxDepth: 14, reverseOrder: false, matching: { _, _, _, id in id == "sidebar_toggle" }) {
                return pressElement(btn)
            }
            SystemController.sendKey(CGKeyCode(kVK_ANSI_S), modifiers: [.maskCommand, .maskControl])
            return true
        case .antigravity:
            if let btn = findElement(in: win, maxDepth: 24, reverseOrder: false, matching: { role, _, desc, _ in
                role == "AXButton" && (desc == "Search Conversations" || desc == "搜索对话")
            }) {
                return pressElement(btn)
            }
            if let btn = findElement(in: win, maxDepth: 24, reverseOrder: false, matching: { role, _, desc, _ in
                role == "AXButton" && (desc == "Toggle Sidebar" || desc == "显示/隐藏边栏" || desc == "显示/隐藏侧边栏")
            }) {
                return pressElement(btn)
            }
            return false
        }
    }

    static func fetchGeminiRecentConversations() -> [String] {
        guard let axApp = axAppElement(for: .gemini) else { return [] }
        var mbRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXMenuBarAttribute as CFString, &mbRef) == .success,
              let mb = mbRef else { return [] }

        var results: [(Int, String)] = []
        func walk(_ el: AXUIElement, depth: Int) {
            if depth > 4 { return }
            var titleRef: CFTypeRef?; var cmdRef: CFTypeRef?; var modRef: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &titleRef)
            AXUIElementCopyAttributeValue(el, kAXMenuItemCmdCharAttribute as CFString, &cmdRef)
            AXUIElementCopyAttributeValue(el, kAXMenuItemCmdModifiersAttribute as CFString, &modRef)
            let title = titleRef as? String ?? ""
            let cmd = cmdRef as? String ?? ""
            let mod = modRef as? Int ?? -1
            if mod == 0, let digit = Int(cmd), digit >= 1 && digit <= 9, !title.isEmpty {
                results.append((digit, title))
            }
            var chRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
               let ch = chRef as? [AXUIElement] {
                for c in ch { walk(c, depth: depth + 1) }
            }
        }
        walk(mb as! AXUIElement, depth: 0)
        return results.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    static func selectGeminiConversation(index: Int) {
        let keyCodes: [CGKeyCode] = [
            CGKeyCode(kVK_ANSI_1), CGKeyCode(kVK_ANSI_2), CGKeyCode(kVK_ANSI_3),
            CGKeyCode(kVK_ANSI_4), CGKeyCode(kVK_ANSI_5), CGKeyCode(kVK_ANSI_6),
            CGKeyCode(kVK_ANSI_7), CGKeyCode(kVK_ANSI_8), CGKeyCode(kVK_ANSI_9)
        ]
        guard index >= 0 && index < keyCodes.count else { return }
        SystemController.sendKey(keyCodes[index], modifiers: [.maskCommand])
    }
}
