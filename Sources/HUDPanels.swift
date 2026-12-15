import Foundation
import AppKit

// MARK: - Base Non-Activating Frosted Glass HUD Panel
class GlassHUDPanel: NSPanel {
    let visualEffectView: NSVisualEffectView

    init(frame: NSRect, cornerRadius: CGFloat = 18) {
        self.visualEffectView = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.ignoresMouseEvents = true
        self.appearance = NSAppearance(named: .darkAqua)

        visualEffectView.appearance = NSAppearance(named: .darkAqua)
        visualEffectView.material = .hudWindow
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = cornerRadius
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.layer?.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 0.82).cgColor
        visualEffectView.layer?.borderWidth = 1.2
        visualEffectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        visualEffectView.autoresizingMask = [.width, .height]

        self.contentView = visualEffectView
    }
}

// MARK: - 1. Toast OSD
final class ToastHUD {
    private let panel: GlassHUDPanel
    private let iconView: NSImageView
    private let label: NSTextField
    private var hideTimer: Timer?

    init() {
        panel = GlassHUDPanel(frame: NSRect(x: 0, y: 0, width: 320, height: 48), cornerRadius: 24)
        iconView = NSImageView()
        iconView.contentTintColor = .white
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)

        label = NSTextField(labelWithString: "")
        label.font = NSFont.systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail

        let stack = NSStackView(views: [iconView, label])
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        panel.visualEffectView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: panel.visualEffectView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: panel.visualEffectView.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: panel.visualEffectView.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: panel.visualEffectView.trailingAnchor, constant: -18)
        ])
    }

    func show(_ text: String, symbol: String = "appletvremote.gen4.fill", duration: TimeInterval = 1.6) {
        hideTimer?.invalidate()
        label.stringValue = text
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)

        let textWidth = (text as NSString).size(withAttributes: [.font: label.font!]).width
        let width = max(180, min(520, textWidth + 72))
        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = screenFrame.midX - width / 2
        let y = screenFrame.minY + 46

        panel.setFrame(NSRect(x: x, y: y, width: width, height: 46), display: true)
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        hideTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                self?.panel.animator().alphaValue = 0.0
            }, completionHandler: {
                self?.panel.orderOut(nil)
            })
        }
    }
}

// MARK: - 2. App Switcher HUD (Native macOS Cmd+Tab Large Icon Style)
final class AppSwitcherHUD {
    private let panel: GlassHUDPanel
    private let stackView: NSStackView

    init() {
        panel = GlassHUDPanel(frame: NSRect(x: 0, y: 0, width: 760, height: 156), cornerRadius: 28)

        stackView = NSStackView()
        stackView.orientation = .horizontal
        stackView.spacing = 14
        stackView.alignment = .centerY
        stackView.translatesAutoresizingMaskIntoConstraints = false

        panel.visualEffectView.addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.centerXAnchor.constraint(equalTo: panel.visualEffectView.centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: panel.visualEffectView.centerYAnchor)
        ])
    }

    func update(apps: [SwitcherAppItem], selectedIndex: Int, windowIndex: Int) {
        let visibleLimit = 8
        let start = max(0, min(selectedIndex - visibleLimit / 2, max(0, apps.count - visibleLimit)))
        let end = min(apps.count, start + visibleLimit)
        let slice = Array(apps[start..<end])

        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        for (offset, item) in slice.enumerated() {
            let actualIdx = start + offset
            let isSelected = (actualIdx == selectedIndex)

            let box = NSView()
            box.wantsLayer = true
            box.layer?.cornerRadius = 22
            box.layer?.backgroundColor = isSelected
                ? NSColor.white.withAlphaComponent(0.22).cgColor
                : NSColor.clear.cgColor
            box.layer?.borderWidth = isSelected ? 2.0 : 0
            box.layer?.borderColor = NSColor.white.withAlphaComponent(0.65).cgColor
            box.translatesAutoresizingMaskIntoConstraints = false

            let img = NSImageView(image: item.icon)
            img.imageScaling = .scaleProportionallyUpOrDown
            img.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(img)

            NSLayoutConstraint.activate([
                box.widthAnchor.constraint(equalToConstant: 120),
                box.heightAnchor.constraint(equalToConstant: 120),
                img.centerXAnchor.constraint(equalTo: box.centerXAnchor),
                img.centerYAnchor.constraint(equalTo: box.centerYAnchor),
                img.widthAnchor.constraint(equalToConstant: 96),
                img.heightAnchor.constraint(equalToConstant: 96)
            ])

            // Subtle dot indicator at bottom of selected icon if app has multiple windows
            if isSelected && item.windowTitles.count > 1 {
                let dots = NSStackView()
                dots.orientation = .horizontal
                dots.spacing = 4
                dots.translatesAutoresizingMaskIntoConstraints = false
                let dotCount = min(item.windowTitles.count, 5)
                for i in 0..<dotCount {
                    let dot = NSView()
                    dot.wantsLayer = true
                    dot.layer?.cornerRadius = 3
                    dot.layer?.backgroundColor = (i == windowIndex % dotCount)
                        ? NSColor.white.cgColor
                        : NSColor.white.withAlphaComponent(0.35).cgColor
                    dot.translatesAutoresizingMaskIntoConstraints = false
                    NSLayoutConstraint.activate([
                        dot.widthAnchor.constraint(equalToConstant: 6),
                        dot.heightAnchor.constraint(equalToConstant: 6)
                    ])
                    dots.addArrangedSubview(dot)
                }
                box.addSubview(dots)
                NSLayoutConstraint.activate([
                    dots.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -5),
                    dots.centerXAnchor.constraint(equalTo: box.centerXAnchor)
                ])
            }

            stackView.addArrangedSubview(box)
        }

        let width = max(200, CGFloat(slice.count) * 134 + 44)
        let screen = NSScreen.main ?? NSScreen.screens.first
        let sf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrame(NSRect(x: sf.midX - width / 2, y: sf.midY - 78, width: width, height: 156), display: true)
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}

// MARK: - 3. Bottom AI Action Menu HUD (Scheme A)
final class ActionMenuHUD {
    private let panel: GlassHUDPanel
    private let headerLabel: NSTextField
    private let stackView: NSStackView

    init() {
        panel = GlassHUDPanel(frame: NSRect(x: 0, y: 0, width: 700, height: 126), cornerRadius: 20)

        headerLabel = NSTextField(labelWithString: "")
        headerLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        headerLabel.textColor = NSColor.white.withAlphaComponent(0.92)
        headerLabel.alignment = .center
        headerLabel.translatesAutoresizingMaskIntoConstraints = false

        stackView = NSStackView()
        stackView.orientation = .horizontal
        stackView.spacing = 10
        stackView.alignment = .centerY
        stackView.translatesAutoresizingMaskIntoConstraints = false

        panel.visualEffectView.addSubview(headerLabel)
        panel.visualEffectView.addSubview(stackView)

        NSLayoutConstraint.activate([
            headerLabel.topAnchor.constraint(equalTo: panel.visualEffectView.topAnchor, constant: 10),
            headerLabel.centerXAnchor.constraint(equalTo: panel.visualEffectView.centerXAnchor),
            stackView.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 10),
            stackView.centerXAnchor.constraint(equalTo: panel.visualEffectView.centerXAnchor)
        ])
    }

    func update(title: String, options: [MenuOption], selectedIndex: Int) {
        headerLabel.stringValue = title
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        for (idx, opt) in options.enumerated() {
            let isSelected = (idx == selectedIndex)
            let card = NSView()
            card.wantsLayer = true
            card.layer?.cornerRadius = 12
            card.layer?.backgroundColor = isSelected
                ? NSColor.systemBlue.withAlphaComponent(0.85).cgColor
                : NSColor.white.withAlphaComponent(0.12).cgColor
            card.layer?.borderWidth = isSelected ? 1.8 : 0.8
            card.layer?.borderColor = isSelected
                ? NSColor.white.withAlphaComponent(0.9).cgColor
                : NSColor.white.withAlphaComponent(0.22).cgColor
            card.translatesAutoresizingMaskIntoConstraints = false

            let icon = NSImageView()
            icon.image = NSImage(systemSymbolName: opt.sfSymbol, accessibilityDescription: nil)
            icon.contentTintColor = .white
            icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            icon.translatesAutoresizingMaskIntoConstraints = false

            let titleLbl = NSTextField(labelWithString: opt.title)
            titleLbl.font = NSFont.systemFont(ofSize: 12, weight: isSelected ? .semibold : .medium)
            titleLbl.textColor = .white
            titleLbl.alignment = .center
            titleLbl.translatesAutoresizingMaskIntoConstraints = false

            card.addSubview(icon)
            card.addSubview(titleLbl)

            NSLayoutConstraint.activate([
                card.widthAnchor.constraint(equalToConstant: 102),
                card.heightAnchor.constraint(equalToConstant: 74),
                icon.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
                icon.centerXAnchor.constraint(equalTo: card.centerXAnchor),
                titleLbl.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
                titleLbl.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 4),
                titleLbl.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -4)
            ])
            stackView.addArrangedSubview(card)
        }

        let width = max(420, CGFloat(options.count) * 112 + 36)
        let screen = NSScreen.main ?? NSScreen.screens.first
        let sf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrame(NSRect(x: sf.midX - width / 2, y: sf.minY + 60, width: width, height: 124), display: true)
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}

// MARK: - 4. Vertical List Picker HUD (For Gemini Conversations)
final class ListPickerHUD {
    private let panel: GlassHUDPanel
    private let titleLabel: NSTextField
    private let stackView: NSStackView

    init() {
        panel = GlassHUDPanel(frame: NSRect(x: 0, y: 0, width: 420, height: 340), cornerRadius: 18)

        titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = NSColor.white.withAlphaComponent(0.75)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        stackView = NSStackView()
        stackView.orientation = .vertical
        stackView.spacing = 6
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        panel.visualEffectView.addSubview(titleLabel)
        panel.visualEffectView.addSubview(stackView)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: panel.visualEffectView.topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: panel.visualEffectView.leadingAnchor, constant: 18),
            stackView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            stackView.leadingAnchor.constraint(equalTo: panel.visualEffectView.leadingAnchor, constant: 14),
            stackView.trailingAnchor.constraint(equalTo: panel.visualEffectView.trailingAnchor, constant: -14)
        ])
    }

    func update(title: String, items: [String], selectedIndex: Int) {
        titleLabel.stringValue = title
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let visibleItems = Array(items.prefix(10))
        for (idx, text) in visibleItems.enumerated() {
            let isSelected = (idx == selectedIndex)
            let row = NSView()
            row.wantsLayer = true
            row.layer?.cornerRadius = 9
            row.layer?.backgroundColor = isSelected
                ? NSColor.systemBlue.withAlphaComponent(0.82).cgColor
                : NSColor.white.withAlphaComponent(0.10).cgColor
            row.translatesAutoresizingMaskIntoConstraints = false

            let lbl = NSTextField(labelWithString: "\(idx + 1). \(text)")
            lbl.font = NSFont.systemFont(ofSize: 13, weight: isSelected ? .semibold : .regular)
            lbl.textColor = .white
            lbl.lineBreakMode = .byTruncatingTail
            lbl.translatesAutoresizingMaskIntoConstraints = false

            row.addSubview(lbl)
            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 32),
                row.widthAnchor.constraint(equalToConstant: 392),
                lbl.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                lbl.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
                lbl.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12)
            ])
            stackView.addArrangedSubview(row)
        }

        let height = CGFloat(visibleItems.count) * 38 + 60
        let screen = NSScreen.main ?? NSScreen.screens.first
        let sf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrame(NSRect(x: sf.midX - 210, y: sf.midY - height / 2, width: 420, height: height), display: true)
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}
