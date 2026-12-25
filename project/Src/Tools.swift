import Foundation
import Speech
import AVFoundation
import JavaScriptCore
import PDFKit
import WebKit

enum Tools {
    static var workspace: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Workspace")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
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
    // Runs a script and returns nil if the page never answers.
    @MainActor static func script(_ web: WKWebView, _ source: String, _ arguments: [String: Any] = [:], seconds: Double) async -> String? {
        await withCheckedContinuation { (done: CheckedContinuation<String?, Never>) in
            var finished = false
            func finish(_ value: String?) {
                if !finished { finished = true; done.resume(returning: value) }
            }
            web.callAsyncJavaScript(source, arguments: arguments, in: nil, in: .page) { result in finish((try? result.get()) as? String) }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                finish(nil)
            }
        }
    }
    @MainActor static func run(_ code: String) async -> String {
        let web = WKWebView()
        web.loadHTMLString("<html></html>", baseURL: URL(string: "https://localhost/"))
        try? await Task.sleep(for: .seconds(0.3))
        // A worker can be shut down, so an endless loop cannot freeze the app.
        let source = """
        return await new Promise(done => {
          const body = "onmessage=e=>{const out=[];const print=(...a)=>{if(out.length<200)out.push(a.join(' '))};self.print=print;console.log=print;console.error=print;try{(0,eval)(e.data)}catch(x){out.push('Error: '+x)}postMessage(out.join(String.fromCharCode(10)))}";
          const worker = new Worker(URL.createObjectURL(new Blob([body])));
          const end = text => { worker.terminate(); done(text) };
          setTimeout(() => end('Error: stopped after 3 seconds, probably an endless loop'), 3000);
          worker.onmessage = e => end(e.data);
          worker.onerror = e => end('Error: ' + e.message);
          worker.postMessage(code);
        });
        """
        let out = await script(web, source, ["code": code], seconds: 6)
        guard let out else { return "The script could not be run." }
        return out.isEmpty ? "(no output)" : out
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
