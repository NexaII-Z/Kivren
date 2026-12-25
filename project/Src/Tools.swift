import Foundation
import Speech
import AVFoundation
import JavaScriptCore
import PDFKit

enum Tools {
    static var workspace: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Workspace")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func saveFiles(_ text: String) {
        for (i, block) in text.components(separatedBy: "```").enumerated() where i % 2 == 1 {
            guard let end = block.firstIndex(of: "\n") else { continue }
            let head = block[..<end].split(separator: " ")
            guard head.count == 2 else { continue }
            let name = (String(head[1]) as NSString).lastPathComponent
            guard name.contains("."), !name.hasPrefix(".") else { continue }
            try? String(block[block.index(after: end)...]).write(to: workspace.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
    }
    static func calculate(_ text: String) -> String {
        let regex = try! NSRegularExpression(pattern: "[0-9(][0-9 ().+*/^-]*[0-9)]")
        let js = JSContext()!
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match -> String? in
            let e = String(text[Range(match.range, in: text)!])
            guard e.contains(where: { "+-*/^".contains($0) }), let v = js.evaluateScript(e.replacingOccurrences(of: "^", with: "**")), v.isNumber else { return nil }
            return "\(e) = \(v.toString() ?? "")"
        }.joined(separator: "; ")
    }
    static func search(_ query: String) async -> String {
        var web = URLComponents(string: "https://html.duckduckgo.com/html/")!
        web.queryItems = [URLQueryItem(name: "q", value: String(query.prefix(200)))]
        if let (data, _) = try? await URLSession.shared.data(from: web.url!) {
            let html = String(decoding: data, as: UTF8.self)
            let found = html.components(separatedBy: "class=\"result__snippet\"").dropFirst().prefix(4).compactMap { part -> String? in
                guard let a = part.firstIndex(of: ">"), let b = part.range(of: "</a>"), a < b.lowerBound else { return nil }
                return String(part[part.index(after: a)..<b.lowerBound]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            }
            if !found.isEmpty { return found.joined(separator: "\n") }
        }
        var parts = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        parts.queryItems = ["action": "query", "format": "json", "generator": "search", "gsrlimit": "3", "prop": "extracts", "exintro": "1", "explaintext": "1", "gsrsearch": String(query.prefix(200))].map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let (data, _) = try? await URLSession.shared.data(from: parts.url!),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pages = (json["query"] as? [String: Any])?["pages"] as? [String: [String: Any]] else { return "" }
        return pages.values.map { "\($0["title"] as? String ?? ""): \(($0["extract"] as? String ?? "").prefix(600))" }.joined(separator: "\n")
    }
    static func read(_ url: URL) -> String? {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        if url.pathExtension.lowercased() == "pdf" { return PDFDocument(url: url)?.string }
        return try? String(contentsOf: url, encoding: .utf8)
    }
    static func run(_ code: String) -> String {
        let js = JSContext()!
        var lines: [String] = []
        let log: @convention(block) (JSValue) -> Void = { lines.append($0.toString()) }
        js.setObject(log, forKeyedSubscript: "print" as NSString)
        js.evaluateScript("var console = { log: print, error: print }")
        js.exceptionHandler = { _, error in lines.append("Error: \(error?.toString() ?? "")") }
        js.evaluateScript(code)
        return lines.isEmpty ? "(no output)" : lines.joined(separator: "\n")
    }
    static func file(_ code: String, _ language: String) -> URL {
        let ext = ["python": "py", "javascript": "js", "swift": "swift", "html": "html", "css": "css", "lua": "lua", "json": "json"][language.lowercased()] ?? "txt"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kivren-code.\(ext)")
        try? code.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

@Observable final class Dictation {
    var on = false
    private let audio = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var job: SFSpeechRecognitionTask?

    func stop() {
        audio.stop()
        audio.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        job?.cancel()
        on = false
    }
    func start(_ update: @escaping (String) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            AVAudioApplication.requestRecordPermission { allowed in
                DispatchQueue.main.async {
                    guard status == .authorized, allowed, let speech = SFSpeechRecognizer(), speech.isAvailable else { return }
                    try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, options: .defaultToSpeaker)
                    try? AVAudioSession.sharedInstance().setActive(true)
                    let request = SFSpeechAudioBufferRecognitionRequest()
                    let input = self.audio.inputNode
                    let format = input.outputFormat(forBus: 0)
                    guard format.sampleRate > 0 else { return }
                    input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
                    do { try self.audio.start() } catch { input.removeTap(onBus: 0); return }
                    self.request = request
                    self.on = true
                    self.job = speech.recognitionTask(with: request) { result, _ in
                        if let result, self.on { update(result.bestTranscription.formattedString) }
                    }
                }
            }
        }
    }
}
