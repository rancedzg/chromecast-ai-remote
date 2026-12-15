import Foundation
import AppKit

enum RemoteButton: String, CaseIterable {
    case up = "方向上"
    case down = "方向下"
    case left = "方向左"
    case right = "方向右"
    case ok = "确认 (OK)"
    case back = "返回"
    case home = "主页"
    case voice = "语音 (黑键)"
    case mute = "静音"
    case volumeUp = "音量 +"
    case volumeDown = "音量 -"
    case youtube = "YouTube (Gemini)"
    case netflix = "Netflix (Antigravity)"
    case power = "电源"
    case input = "信号源 (菜单)"

    static func fromHIDByte(_ byte: UInt8) -> RemoteButton? {
        switch byte {
        case 0x01: return .power
        case 0x03: return .up
        case 0x04: return .down
        case 0x05: return .left
        case 0x06: return .right
        case 0x07: return .ok
        case 0x08: return .mute
        case 0x09: return .voice
        case 0x0A: return .home
        case 0x0B: return .back
        case 0x0C: return .volumeUp
        case 0x0D: return .volumeDown
        case 0x0E: return .youtube
        case 0x0F: return .netflix
        case 0x11: return .input
        default: return nil
        }
    }
}

enum ButtonGesture {
    case shortPress
    case doublePress
    case longPress
    case repeatTick
}

enum TargetAIApp: String {
    case gemini = "com.google.GeminiMacOS"
    case antigravity = "com.google.antigravity"

    var displayName: String {
        switch self {
        case .gemini: return "Gemini"
        case .antigravity: return "Antigravity"
        }
    }

    static func from(bundleID: String?) -> TargetAIApp? {
        guard let id = bundleID else { return nil }
        return TargetAIApp(rawValue: id)
    }
}

struct MenuOption {
    let id: String
    let title: String
    let subtitle: String
    let sfSymbol: String
}

struct SwitcherAppItem {
    let app: NSRunningApplication
    let name: String
    let icon: NSImage
    let bundleID: String
    var windowTitles: [String]
}

enum ControllerMode: Equatable {
    case normal
    case appSwitcher
    case aiActionMenu(TargetAIApp)
    case conversationPicker(TargetAIApp)
    /// After opening a native popover/menu inside Gemini or Antigravity (e.g. Model picker or Add Attachment),
    /// forward D-pad Up/Down/Left/Right + Enter + Escape directly to the app so the user can choose an item.
    case popoverNavigation(label: String)
    /// Navigates custom NSMenu/Popover lists (like Gemini's folder picker where a search field steals arrow keys)
    /// by hovering each discovered row and clicking on OK.
    case menuHoverNavigation(label: String)
    /// Inside WeChat chat input/reading state (Up/Down scrolls history, OK sends, Mute returns to chat list)
    case wechatChat
    /// Safari Vimium-style link highlight navigation
    case safariLinkNav
    /// Safari bottom quick action menu
    case safariActionMenu
    /// Safari tab switcher vertical list HUD
    case safariTabPicker
}
