import Foundation

// Languages a small model is likely weak in: read about them first and keep the notes on the phone.
enum Learn {
    static let weak = ["rust", "zig", "golang", "kotlin", "haskell", "elixir", "dart", "ruby", "php", "scala", "julia", "nim", "gdscript", "c++", "c#", "java", "assembly", "cobol", "fortran", "solidity"]
    static func language(in question: String) -> String? {
        let words = question.lowercased().split { !($0.isLetter || $0 == "+" || $0 == "#") }.map(String.init)
        return weak.first { words.contains($0) }
    }
    static var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Memory")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func saved(_ language: String) -> String? {
        try? String(contentsOf: folder.appendingPathComponent(language + ".txt"), encoding: .utf8)
    }
    static func study(_ language: String, step: @MainActor (String) -> Void) async -> String {
        var notes: [String] = []
        for topic in ["syntax basics example", "project setup and build", "common compiler errors"] {
            await step("Reading about \(language): \(topic)")
            let found = await Tools.search("\(language) programming \(topic)")
            if !found.isEmpty { notes.append(String(found.prefix(600))) }
        }
        let text = notes.joined(separator: "\n")
        if !text.isEmpty { try? text.write(to: folder.appendingPathComponent(language + ".txt"), atomically: true, encoding: .utf8) }
        return text
    }
}
