import Foundation

/// Listens to macOS BTLEServer debug logs to recover 1-byte short HID reports
/// dropped by macOS for Chromecast Remote (G9N9N firmware 26.6).
final class BTLERemoteMonitor {
    var onButtonEvent: ((RemoteButton, ButtonGesture) -> Void)?
    var onRawByte: ((UInt8) -> Void)?
    var onStatusChange: ((String) -> Void)?

    private var process: Process?
    private var pipe: Pipe?
    private var isRunning = false
    private let parseQueue = DispatchQueue(label: "chromecast.btle.parse")

    // Gesture state (accessed on main queue)
    private var currentDownButton: RemoteButton?
    private var downTimestamp: Date?
    private var longPressTimer: Timer?
    private var repeatTimer: Timer?
    private var longPressFired = false

    // Double-press detection for YouTube / Netflix
    private var pendingSingleTapButton: RemoteButton?
    private var pendingSingleTapTimer: Timer?

    private let doubleTapEnabledButtons: Set<RemoteButton> = [.youtube, .netflix]
    private let repeatableButtons: Set<RemoteButton> = [.volumeUp, .volumeDown, .up, .down]
    private let longPressButtons: Set<RemoteButton> = [.power, .home]

    private let regex = try! NSRegularExpression(
        pattern: #"Updated input report for ID #1:\s*\{length\s*=\s*\d+,\s*bytes\s*=\s*0x([0-9a-fA-F]+)\}"#
    )

    func start() {
        guard !isRunning else { return }
        isRunning = true
        spawnLogStream()
    }

    func stop() {
        isRunning = false
        process?.terminate()
        process = nil
        pipe = nil
        DispatchQueue.main.async {
            self.cancelTimers()
        }
    }

    private func spawnLogStream() {
        guard isRunning else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        proc.arguments = [
            "stream",
            "--predicate", #"process == "BTLEServer""#,
            "--level", "debug",
            "--style", "compact"
        ]

        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        var lineBuffer = Data()
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty { return }
            self?.parseQueue.async {
                lineBuffer.append(chunk)
                while let newlineRange = lineBuffer.firstRange(of: Data([0x0A])) {
                    let lineData = lineBuffer.subdata(in: 0..<newlineRange.lowerBound)
                    lineBuffer.removeSubrange(0...newlineRange.lowerBound)
                    if let line = String(data: lineData, encoding: .utf8) {
                        self?.parseLine(line)
                    }
                }
            }
        }

        proc.terminationHandler = { [weak self] _ in
            outPipe.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async {
                self?.onStatusChange?("BTLEServer 日志流中断，正在重连...")
            }
            guard let self = self, self.isRunning else { return }
            DispatchQueue.global().asyncAfter(deadline: .now() + 2.0) {
                self.spawnLogStream()
            }
        }

        do {
            try proc.run()
            self.process = proc
            self.pipe = outPipe
            DispatchQueue.main.async {
                self.onStatusChange?("BTLEServer 监听中")
            }
        } catch {
            DispatchQueue.main.async {
                self.onStatusChange?("启动 log stream 失败: \(error.localizedDescription)")
            }
        }
    }

    private func parseLine(_ line: String) {
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let hexRange = Range(match.range(at: 1), in: line) else {
            return
        }
        let hexStr = String(line[hexRange])
        // For 1-byte or 2-byte reports, take the first non-zero byte (or 0x00 if release)
        let prefixHex = String(hexStr.prefix(2))
        guard let byte = UInt8(prefixHex, radix: 16) else { return }

        DispatchQueue.main.async {
            self.handleRawByte(byte)
        }
    }

    private func handleRawByte(_ byte: UInt8) {
        onRawByte?(byte)

        if byte == 0x00 {
            handleRelease()
            return
        }

        guard let button = RemoteButton.fromHIDByte(byte) else { return }
        handlePress(button)
    }

    private func handlePress(_ button: RemoteButton) {
        cancelPressTimers()
        currentDownButton = button
        downTimestamp = Date()
        longPressFired = false

        // If this is the second press of a double-tap, cancel the pending single-tap timeout
        // so holding the second press slightly never expires the double-tap window.
        if doubleTapEnabledButtons.contains(button), pendingSingleTapButton == button {
            pendingSingleTapTimer?.invalidate()
            pendingSingleTapTimer = nil
        }

        // Repeatable buttons (Volume +/- and D-pad Up/Down) fire immediately + repeat while held
        if repeatableButtons.contains(button) {
            onButtonEvent?(button, .shortPress)
            longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self] _ in
                guard let self = self, self.currentDownButton == button else { return }
                self.longPressFired = true
                let interval = (button == .volumeUp || button == .volumeDown) ? 0.11 : 0.12
                self.repeatTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                    guard let self = self, self.currentDownButton == button else { return }
                    self.onButtonEvent?(button, .repeatTick)
                }
            }
            return
        }

        // Long-press capable buttons (Power, Back, Home)
        if longPressButtons.contains(button) {
            longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: false) { [weak self] _ in
                guard let self = self, self.currentDownButton == button else { return }
                self.longPressFired = true
                self.onButtonEvent?(button, .longPress)
            }
        }
    }

    private func handleRelease() {
        guard let button = currentDownButton else { return }
        let wasLongPress = longPressFired
        cancelPressTimers()
        currentDownButton = nil
        downTimestamp = nil
        longPressFired = false

        if wasLongPress || repeatableButtons.contains(button) {
            return
        }

        if doubleTapEnabledButtons.contains(button) {
            if pendingSingleTapButton == button {
                pendingSingleTapTimer?.invalidate()
                pendingSingleTapTimer = nil
                pendingSingleTapButton = nil
                onButtonEvent?(button, .doublePress)
            } else {
                pendingSingleTapTimer?.invalidate()
                pendingSingleTapButton = button
                pendingSingleTapTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self] _ in
                    guard let self = self, self.pendingSingleTapButton == button else { return }
                    self.pendingSingleTapButton = nil
                    self.pendingSingleTapTimer = nil
                    self.onButtonEvent?(button, .shortPress)
                }
            }
        } else {
            onButtonEvent?(button, .shortPress)
        }
    }

    private func cancelPressTimers() {
        longPressTimer?.invalidate()
        longPressTimer = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    private func cancelTimers() {
        cancelPressTimers()
        pendingSingleTapTimer?.invalidate()
        pendingSingleTapTimer = nil
        pendingSingleTapButton = nil
    }
}
