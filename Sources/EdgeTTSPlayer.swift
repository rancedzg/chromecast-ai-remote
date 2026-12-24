import Foundation

/// Native Swift client for an OpenAI-compatible Edge TTS service (e.g. openai-edge-tts).
/// Configure via UserDefaults (`defaults write com.local.chromecast-ai-remote edge_tts.endpoint ...`)
/// or environment variables (`EDGE_TTS_ENDPOINT`, `EDGE_TTS_API_KEY`, `EDGE_TTS_VOICE`, `EDGE_TTS_SPEED`).
final class EdgeTTSPlayer {
    private var endpoint: URL {
        let raw = ProcessInfo.processInfo.environment["EDGE_TTS_ENDPOINT"]
            ?? UserDefaults.standard.string(forKey: "edge_tts.endpoint")
            ?? "http://127.0.0.1:5050/v1/audio/speech"
        return URL(string: raw) ?? URL(string: "http://127.0.0.1:5050/v1/audio/speech")!
    }

    private var apiKey: String {
        ProcessInfo.processInfo.environment["EDGE_TTS_API_KEY"]
            ?? UserDefaults.standard.string(forKey: "edge_tts.api_key")
            ?? ""
    }

    private let maxChunkChars = 340

    private let lock = NSLock()
    private var _isActive = false
    private var sessionID: Int = 0
    private var chunks: [String] = []
    private var playIndex: Int = 0
    private var readyFiles: [Int: URL] = [:]
    private var currentTask: URLSessionDataTask?
    private var playProcess: Process?
    private var tempFiles: [URL] = []

    var onFinish: (() -> Void)?

    var isActive: Bool {
        lock.lock()
        let v = _isActive
        lock.unlock()
        return v
    }

    private func preferredVoice() -> String {
        if let v = ProcessInfo.processInfo.environment["EDGE_TTS_VOICE"], !v.isEmpty { return v }
        if let v = UserDefaults.standard.string(forKey: "edge_tts.voice"), !v.isEmpty { return v }
        let hs = UserDefaults(suiteName: "org.hammerspoon.Hammerspoon")
        return hs?.string(forKey: "edge_tts.voice") ?? "zh-CN-XiaoxiaoNeural"
    }

    private func preferredSpeed() -> Double {
        if let raw = ProcessInfo.processInfo.environment["EDGE_TTS_SPEED"], let s = Double(raw), s > 0 { return s }
        let std = UserDefaults.standard.double(forKey: "edge_tts.speed")
        if std > 0 { return std }
        let hs = UserDefaults(suiteName: "org.hammerspoon.Hammerspoon")
        let s = hs?.double(forKey: "edge_tts.speed") ?? 0
        return s > 0 ? s : 1.0
    }

    func stop() {
        lock.lock()
        _isActive = false
        sessionID += 1
        let task = currentTask
        currentTask = nil
        let proc = playProcess
        playProcess = nil
        let filesToClean = tempFiles
        tempFiles.removeAll()
        readyFiles.removeAll()
        chunks.removeAll()
        playIndex = 0
        lock.unlock()

        task?.cancel()
        if let p = proc, p.isRunning {
            p.terminate()
        }
        for url in filesToClean {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func speak(_ rawText: String) {
        let cleaned = EdgeTTSPlayer.cleanForSpeech(rawText)
        let split = EdgeTTSPlayer.splitIntoChunks(cleaned, maxChars: maxChunkChars)
        guard !split.isEmpty else { return }

        stop()

        lock.lock()
        _isActive = true
        sessionID += 1
        let sid = sessionID
        chunks = split
        playIndex = 0
        lock.unlock()

        fetchChunk(sessionID: sid, index: 0)
    }

    private func fetchChunk(sessionID sid: Int, index idx: Int) {
        lock.lock()
        guard _isActive && self.sessionID == sid && idx < chunks.count && readyFiles[idx] == nil else {
            lock.unlock()
            return
        }
        let text = chunks[idx]
        lock.unlock()

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = apiKey
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "model": "tts-1",
            "input": text,
            "voice": preferredVoice(),
            "speed": preferredSpeed(),
            "response_format": "mp3"
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let task = URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            self.lock.lock()
            let stillValid = self._isActive && self.sessionID == sid
            self.currentTask = nil
            self.lock.unlock()

            guard stillValid, err == nil, let data = data, !data.isEmpty else {
                if stillValid { self.stop() }
                return
            }

            let fileURL = URL(fileURLWithPath: "/tmp/chromecast_tts_\(sid)_\(idx).mp3")
            do {
                try data.write(to: fileURL)
            } catch {
                self.stop()
                return
            }

            self.lock.lock()
            guard self._isActive && self.sessionID == sid else {
                self.lock.unlock()
                try? FileManager.default.removeItem(at: fileURL)
                return
            }
            self.tempFiles.append(fileURL)
            self.readyFiles[idx] = fileURL
            let shouldPlayNow = (self.playIndex == idx && self.playProcess == nil)
            let nextFetch = (idx + 1 < self.chunks.count && self.readyFiles[idx + 1] == nil) ? (idx + 1) : nil
            self.lock.unlock()

            if shouldPlayNow {
                self.playNext(sessionID: sid)
            } else if let nf = nextFetch {
                self.fetchChunk(sessionID: sid, index: nf)
            }
        }

        lock.lock()
        guard _isActive && self.sessionID == sid else {
            lock.unlock()
            return
        }
        currentTask = task
        lock.unlock()
        task.resume()
    }

    private func playNext(sessionID sid: Int) {
        lock.lock()
        guard _isActive && self.sessionID == sid else {
            lock.unlock()
            return
        }
        if playProcess != nil {
            lock.unlock()
            return
        }
        let idx = playIndex
        if idx >= chunks.count {
            lock.unlock()
            stop()
            DispatchQueue.main.async { [weak self] in
                self?.onFinish?()
            }
            return
        }
        guard let mp3URL = readyFiles[idx] else {
            let needFetch = (currentTask == nil)
            lock.unlock()
            if needFetch { fetchChunk(sessionID: sid, index: idx) }
            return
        }
        let prefetchIdx = (idx + 1 < chunks.count && readyFiles[idx + 1] == nil && currentTask == nil) ? (idx + 1) : nil
        lock.unlock()

        if let pf = prefetchIdx {
            fetchChunk(sessionID: sid, index: pf)
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        proc.arguments = [mp3URL.path]
        proc.terminationHandler = { [weak self] _ in
            guard let self = self else { return }
            try? FileManager.default.removeItem(at: mp3URL)
            self.lock.lock()
            let stillValid = self._isActive && self.sessionID == sid
            self.playProcess = nil
            self.readyFiles.removeValue(forKey: idx)
            if stillValid {
                self.playIndex = idx + 1
            }
            self.lock.unlock()

            if stillValid {
                self.playNext(sessionID: sid)
            }
        }

        lock.lock()
        guard _isActive && self.sessionID == sid else {
            lock.unlock()
            return
        }
        playProcess = proc
        lock.unlock()

        do {
            try proc.run()
        } catch {
            stop()
        }
    }

    // MARK: - Text Cleaning (Strip Antigravity/Gemini Work Summaries & Markdown Noise)
    static func cleanForSpeech(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n")

        // Remove fenced code blocks (not useful to read aloud)
        if let codeRegex = try? NSRegularExpression(pattern: "```[\\s\\S]*?```", options: []) {
            text = codeRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
        }

        // Convert Markdown links [Label](url) -> Label (omit raw file:// or http:// URLs)
        if let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\((?:https?|file)://[^\)]+\)"#, options: []) {
            text = linkRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1")
        }

        // Strip bare URLs
        if let urlRegex = try? NSRegularExpression(pattern: #"(?:https?|file)://\S+"#, options: []) {
            text = urlRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }

        // Filter out Antigravity work/thought summary lines ("Worked for 24s", "已工作 56s", "Ran command, edited file", "Edited ...", "1 file changed +2 -2", "Review", "审查")
        let dropLinePatterns = [
            #"^\s*Worked for\s+\d+"#,
            #"^\s*Thought for\s+\d+"#,
            #"^\s*已工作\s*\d+"#,
            #"^\s*已思考\s*\d+"#,
            #"^\s*Ran\s+"#,
            #"^\s*Edited\s+"#,
            #"^\s*Created\s+"#,
            #"^\s*Read\s+"#,
            #"^\s*Analyzed\s+"#,
            #"^\s*Searched\s+"#,
            #"^\s*\d+\s+files?\s+changed\b"#,
            #"^\s*Review\s*$"#,
            #"^\s*审查\s*$"#,
            #"^\s*just now\s*$"#,
            #"^\s*刚刚\s*$"#,
            #"^\s*[+\-]\d+\s+[+\-]\d+\s*$"#
        ]
        let compiledDrops = dropLinePatterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

        let keptLines = text.components(separatedBy: "\n").filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return false }
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            for re in compiledDrops {
                if re.firstMatch(in: trimmed, range: range) != nil {
                    return false
                }
            }
            return true
        }

        var joined = keptLines.joined(separator: "\n")
        // Strip markdown symbols (**bold**, `code`, # headings, > quotes, bullet markers)
        let stripTokens = ["**", "__", "`", "### ", "## ", "# ", "> "]
        for tok in stripTokens {
            joined = joined.replacingOccurrences(of: tok, with: "")
        }
        return joined.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func splitIntoChunks(_ text: String, maxChars: Int) -> [String] {
        guard !text.isEmpty else { return [] }
        var result: [String] = []
        var current = ""

        let paragraphs = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for para in paragraphs {
            if current.count + para.count + 1 <= maxChars {
                current = current.isEmpty ? para : (current + "。" + para)
            } else {
                if !current.isEmpty {
                    result.append(current)
                    current = ""
                }
                if para.count <= maxChars {
                    current = para
                } else {
                    // Split long paragraph by sentence punctuation
                    var start = para.startIndex
                    while start < para.endIndex {
                        let end = para.index(start, offsetBy: maxChars, limitedBy: para.endIndex) ?? para.endIndex
                        result.append(String(para[start..<end]))
                        start = end
                    }
                }
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }
}
