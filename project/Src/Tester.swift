import UIKit
import WebKit

@MainActor enum Tester {
    // Returns nil when there is nothing to run. retry means the model should look at the result.
    static func problems(_ question: String, _ answer: String) -> [String] {
        let q = question.lowercased(), a = answer.lowercased()
        var found: [String] = []
        if q.contains("roblox") || q.contains("startergui") {
            if a.contains("```python") || a.contains("```js") || a.contains("def ") { found.append("Roblox needs Luau in a ```lua block.") }
            if (q.contains("gui") || q.contains("button")) && !a.contains("instance.new") { found.append("Create the ScreenGui and button with Instance.new.") }
        }
        if q.contains("game") && ["make", "build", "create"].contains(where: { q.contains($0) }) && !q.contains("roblox") && a.contains("```html") {
            if !a.contains("<canvas") && !a.contains("grid") { found.append("The game draws nothing. Add a canvas.") }
            if !a.contains("setinterval") && !a.contains("requestanimationframe") && q.contains("snake") { found.append("There is no game loop.") }
            if !a.contains("keydown") && !a.contains("touch") && !a.contains("click") { found.append("There are no controls.") }
        }
        if q.contains("index.html") && !a.contains("```html") { found.append("Send the complete index.html in an ```html index.html block.") }
        return found
    }
    static func check(_ question: String, _ answer: String, chat: UUID) async -> (report: String, retry: Bool)? {
        var lines: [String] = []
        var retry = false
        for (i, block) in answer.components(separatedBy: "```").enumerated() where i % 2 == 1 {
            guard let end = block.firstIndex(of: "\n") else { continue }
            let language = block[..<end].split(separator: " ").first.map { $0.lowercased() } ?? ""
            let code = String(block[block.index(after: end)...])
            if language == "run" {
                for line in code.split(separator: "\n").prefix(5) {
                    let out = await command(String(line))
                    lines.append("$ \(line)\n\(out)") }
                retry = true
            } else if ["js", "javascript"].contains(language), !["document", "window", "require(", "import "].contains(where: { code.contains($0) }) {
                let out = await Tools.run(code)
                lines.append("JavaScript output:\n" + out.prefix(800))
                if out.contains("Error:") { retry = true; lines.append("Send the complete corrected file again.") }
            } else if language == "html" {
                guard let (errors, summary) = await page(code, answer: answer, chat: chat) else { continue }
                lines.append(errors.isEmpty ? "HTML test: no script errors. " + summary : "HTML test failed:\n" + errors)
                if !errors.isEmpty { retry = true; lines.append("Send the complete corrected file again.") }
            }
        }
        let bad = problems(question, answer)
        if !bad.isEmpty {
            lines.append("Check failed. Fix these and send the complete code again:\n" + bad.joined(separator: "\n"))
            retry = true
        }
        return lines.isEmpty ? nil : (lines.joined(separator: "\n"), retry)
    }
    static func command(_ line: String) async -> String {
        let p = line.split(separator: " ", maxSplits: 1).map(String.init)
        let arg = p.count > 1 ? p[1] : ""
        let file = Tools.workspace.appendingPathComponent((arg as NSString).lastPathComponent)
        let text = try? String(contentsOf: file, encoding: .utf8)
        switch p.first ?? "" {
        case "ls": return ((try? FileManager.default.contentsOfDirectory(atPath: Tools.workspace.path)) ?? []).joined(separator: "\n")
        case "cat": return String((text ?? "No such file").prefix(1500))
        case "run":
            guard let text else { return "No such file" }
            return await Tools.run(text)
        case "calc": return Tools.calculate(arg)
        default: return "Unknown command. Use ls, cat, run, calc."
        }
    }
    // The page is tested next to the other files of the reply, so style.css and script.js load.
    static func page(_ html: String, answer: String, chat: UUID) async -> (String, String)? {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("check-" + UUID().uuidString)
        let earlier = Tools.workspace.appendingPathComponent(String(chat.uuidString.prefix(8)))
        if (try? files.copyItem(at: earlier, to: folder)) == nil { try? files.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer { try? files.removeItem(at: folder) }
        for (i, block) in answer.components(separatedBy: "```").enumerated() where i % 2 == 1 {
            guard let found = Output.file(in: block) else { continue }
            try? found.text.write(to: folder.appendingPathComponent(found.name), atomically: true, encoding: .utf8)
        }
        let main = folder.appendingPathComponent("__check.html")
        try? html.write(to: main, atomically: true, encoding: .utf8)
        let config = WKWebViewConfiguration()
        let spy = "window.__e=[];window.onerror=(m,s,l)=>{__e.push(m+' (line '+l+')')};console.error=(...a)=>__e.push(a.join(' '));window.alert=()=>{};"
        config.userContentController.addUserScript(WKUserScript(source: spy, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: config)
        web.loadFileURL(main, allowingReadAccessTo: folder)
        try? await Task.sleep(for: .seconds(1.5))
        _ = await Tools.script(web, "[...document.querySelectorAll('button')].slice(0,8).forEach(b=>b.click());document.body.click();['ArrowLeft','ArrowRight','ArrowUp',' '].forEach(k=>document.dispatchEvent(new KeyboardEvent('keydown',{key:k,bubbles:true})));return 'ok'", seconds: 4)
        try? await Task.sleep(for: .seconds(1))
        let errors = await Tools.script(web, "return __e.slice(0,5).join(String.fromCharCode(10))", seconds: 4)
        guard let errors else {
            // iOS pauses web pages in the background, so silence only counts while the app is open.
            return UIApplication.shared.applicationState == .active ? ("The page froze, probably an endless loop.", "") : nil
        }
        let summary = await Tools.script(web, "return 'Buttons: '+document.querySelectorAll('button').length+', canvas: '+document.querySelectorAll('canvas').length", seconds: 4) ?? ""
        return (errors, summary)
    }
}
