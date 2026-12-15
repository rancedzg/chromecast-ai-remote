import Foundation
import AppKit
import Carbon.HIToolbox

final class SafariAutomation {

    enum JSResult {
        case ok(String)
        case permissionDenied
        case failed
    }

    @discardableResult
    private static func runAppleScript(_ source: String, args: [String] = []) -> (output: String?, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        var argv = ["-e", source]
        if !args.isEmpty {
            argv.append("--")
            argv.append(contentsOf: args)
        }
        proc.arguments = argv
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return (nil, error.localizedDescription)
        }
        let outStr = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (proc.terminationStatus == 0 ? outStr : nil, errStr)
    }

    @discardableResult
    private static func runJS(_ js: String) -> JSResult {
        let script = """
        on run argv
            set jsCode to item 1 of argv
            tell application "Safari"
                if (count of windows) > 0 then
                    return do JavaScript jsCode in current tab of front window
                end if
            end tell
            return ""
        end run
        """
        let (out, err) = runAppleScript(script, args: [js])
        if let val = out {
            return .ok(val)
        }
        if err.contains("-1743") || err.localizedCaseInsensitiveContains("not authorized") || err.contains("不允许") {
            return .permissionDenied
        }
        return .failed
    }

    static func hoverSafariCenter() {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef) == .success
                || AXUIElementCopyAttributeValue(axApp, kAXMainWindowAttribute as CFString, &winRef) == .success,
              let w = winRef else { return }
        let win = w as! AXUIElement
        var posRef: CFTypeRef?; var sizeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &posRef) == .success,
           AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &sizeRef) == .success,
           let pv = posRef, let sv = sizeRef {
            var pt = CGPoint.zero; var sz = CGSize.zero
            AXValueGetValue(pv as! AXValue, .cgPoint, &pt)
            AXValueGetValue(sv as! AXValue, .cgSize, &sz)
            if sz.width > 100 && sz.height > 100 {
                let center = CGPoint(x: pt.x + sz.width / 2, y: pt.y + sz.height / 2)
                AIAppAutomation.hoverPoint(center)
            }
        }
    }

    // MARK: - Vim-Style Visual Link Navigation
    /// Returns >0 for link count, 0 if no links found, -1 if macOS Automation permission is denied.
    static func enterLinkMode() -> Int {
        let js = """
        (function(){
            if (window.__ccLinkNav) {
                if (window.__ccLinkNav.box) window.__ccLinkNav.box.remove();
                if (window.__ccLinkNav.badge) window.__ccLinkNav.badge.remove();
            }
            const sel = 'a[href], button, [role="button"], [role="link"], input[type="submit"], summary, [onclick]';
            function collect() {
                const raw = Array.from(document.querySelectorAll(sel));
                const vw = window.innerWidth;
                const sx = window.scrollX, sy = window.scrollY;
                const visible = [];
                for (const el of raw) {
                    const r = el.getBoundingClientRect();
                    if (r.width < 12 || r.height < 10) continue;
                    if (r.right < 0 || r.left > vw) continue;
                    if (el.checkVisibility && !el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })) continue;
                    const st = getComputedStyle(el);
                    if (st.visibility === 'hidden' || st.display === 'none' || parseFloat(st.opacity) < 0.05) continue;
                    visible.push({ el, r, docTop: r.top + sy, docLeft: r.left + sx });
                }
                visible.sort((a, b) => (Math.abs(a.docTop - b.docTop) > 14) ? (a.docTop - b.docTop) : (a.docLeft - b.docLeft));
                const dedup = [];
                for (const item of visible) {
                    const dup = dedup.some(x => Math.abs(x.docLeft - item.docLeft) < 10 && Math.abs(x.docTop - item.docTop) < 10);
                    if (!dup) dedup.push(item);
                }
                return dedup;
            }
            const dedup = collect();
            if (dedup.length === 0) return '0';
            const vh = window.innerHeight;
            let startIdx = dedup.findIndex(x => x.r.bottom > 10 && x.r.top < vh - 10);
            if (startIdx < 0) startIdx = 0;

            const box = document.createElement('div');
            box.id = '__cc_link_box';
            box.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;border:3px solid #0A84FF;background:rgba(10,132,255,0.18);border-radius:7px;box-shadow:0 0 0 2px rgba(255,255,255,0.9),0 4px 18px rgba(10,132,255,0.45);transition:all 0.08s ease-out;';
            const badge = document.createElement('div');
            badge.id = '__cc_link_badge';
            badge.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;background:#0A84FF;color:#fff;font:600 12px/1 -apple-system,sans-serif;padding:4px 8px;border-radius:10px;box-shadow:0 2px 8px rgba(0,0,0,0.35);';
            document.documentElement.appendChild(box);
            document.documentElement.appendChild(badge);
            const items = dedup.map(x => x.el);
            window.__ccLinkNav = {
                items, idx: startIdx, box, badge,
                refresh(anchorEl) {
                    const nextItems = collect().map(x => x.el);
                    if (!nextItems.length) return;
                    this.items = nextItems;
                    const found = anchorEl ? this.items.indexOf(anchorEl) : -1;
                    if (found >= 0) this.idx = found;
                    else this.idx = Math.min(this.idx, this.items.length - 1);
                },
                render() {
                    let el = this.items[this.idx];
                    if (!el || !el.isConnected) {
                        this.refresh(null);
                        el = this.items[this.idx];
                        if (!el) return;
                    }
                    const vhNow = window.innerHeight;
                    let r = el.getBoundingClientRect();
                    if (r.top < 48 || r.bottom > vhNow - 48) {
                        el.scrollIntoView({ block: 'center', behavior: 'instant' });
                        r = el.getBoundingClientRect();
                    }
                    this.box.style.left = Math.max(2, r.left - 3) + 'px';
                    this.box.style.top = Math.max(2, r.top - 3) + 'px';
                    this.box.style.width = (r.width + 6) + 'px';
                    this.box.style.height = (r.height + 6) + 'px';
                    this.badge.textContent = (this.idx + 1) + ' / ' + this.items.length;
                    this.badge.style.left = Math.max(4, r.left) + 'px';
                    this.badge.style.top = Math.max(4, r.top - 24) + 'px';
                }
            };
            window.__ccLinkNav.render();
            return String(items.length);
        })()
        """
        switch runJS(js) {
        case .ok(let res):
            return Int(res.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        case .permissionDenied:
            return -1
        case .failed:
            return 0
        }
    }

    static func stepLink(delta: Int) {
        let js = """
        (function(){
            const n = window.__ccLinkNav;
            if (!n || !n.items.length) return;
            const d = \(delta);
            const curEl = n.items[n.idx];
            if (d > 0 && n.idx + d >= n.items.length && typeof n.refresh === 'function') {
                n.refresh(curEl);
            }
            const len = n.items.length;
            if (!len) return;
            if (d > 0) {
                n.idx = (n.idx < len - 1) ? Math.min(len - 1, n.idx + d) : 0;
            } else if (d < 0) {
                n.idx = (n.idx > 0) ? Math.max(0, n.idx + d) : len - 1;
            }
            n.render();
        })()
        """
        runJS(js)
    }

    static func activateCurrentLink() {
        let js = """
        (function(){
            const n = window.__ccLinkNav;
            if (!n || !n.items.length) return;
            const el = n.items[n.idx];
            if (n.box) n.box.remove();
            if (n.badge) n.badge.remove();
            window.__ccLinkNav = null;
            if (el) { el.focus(); el.click(); }
        })()
        """
        runJS(js)
    }

    static func exitLinkMode() {
        let js = """
        (function(){
            const n = window.__ccLinkNav;
            if (!n) return;
            if (n.box) n.box.remove();
            if (n.badge) n.badge.remove();
            window.__ccLinkNav = null;
        })()
        """
        runJS(js)
    }

    // MARK: - Tabs & Page Actions
    static func fetchTabs() -> (titles: [String], activeIndex: Int, permissionDenied: Bool) {
        let script = """
        tell application "Safari"
            if (count of windows) = 0 then return ""
            set w to missing value
            repeat with win in windows
                try
                    if (count of tabs of win) > 0 then
                        set w to win
                        exit repeat
                    end if
                end try
            end repeat
            if w is missing value then return ""
            set curIdx to index of current tab of w
            set out to (curIdx as string)
            repeat with t in tabs of w
                set tabName to ""
                try
                    set tabName to name of t
                end try
                if tabName is "" then set tabName to "未命名标签页"
                set out to out & linefeed & tabName
            end repeat
            return out
        end tell
        """
        let (output, err) = runAppleScript(script)
        if output == nil {
            let denied = err.contains("-1743") || err.localizedCaseInsensitiveContains("not authorized") || err.contains("不允许")
            return ([], 0, denied)
        }
        guard let raw = output, !raw.isEmpty else { return ([], 0, false) }
        let lines = raw.components(separatedBy: "\n")
        guard let first = lines.first, let curIdx1Based = Int(first) else { return ([], 0, false) }
        let titles = Array(lines.dropFirst())
        return (titles, max(0, curIdx1Based - 1), false)
    }

    static func selectTab(index: Int) {
        let idx1 = index + 1
        let script = """
        tell application "Safari"
            repeat with win in windows
                try
                    if (count of tabs of win) >= \(idx1) then
                        set current tab of win to tab \(idx1) of win
                        set index of win to 1
                        exit repeat
                    end if
                end try
            end repeat
        end tell
        """
        runAppleScript(script)
    }

    static func scrollToTop() {
        runJS("window.scrollTo({ top: 0, behavior: 'smooth' })")
    }

    static func reloadPage() {
        SystemController.sendKey(CGKeyCode(kVK_ANSI_R), modifiers: [.maskCommand])
    }

    static func toggleReader() {
        SystemController.sendKey(CGKeyCode(kVK_ANSI_R), modifiers: [.maskCommand, .maskShift])
    }

    static func goBack() {
        SystemController.sendKey(CGKeyCode(kVK_ANSI_LeftBracket), modifiers: [.maskCommand])
    }

    static func goForward() {
        SystemController.sendKey(CGKeyCode(kVK_ANSI_RightBracket), modifiers: [.maskCommand])
    }

    static func closeTab() {
        SystemController.sendKey(CGKeyCode(kVK_ANSI_W), modifiers: [.maskCommand])
    }

    static func reopenClosedTab() {
        SystemController.sendKey(CGKeyCode(kVK_ANSI_T), modifiers: [.maskCommand, .maskShift])
    }
}
