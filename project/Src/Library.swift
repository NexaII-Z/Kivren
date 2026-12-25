import Foundation

enum Library {
    static let lessons: [String] = {
        guard let url = Bundle.main.url(forResource: "Library", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n===\n")
    }()
    static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 2 })
    }
    // The first line of each lesson holds its keywords. Only the best two that match are loaded.
    static func find(_ question: String) -> String {
        let asked = words(question)
        guard !asked.isDisjoint(with: ["lua", "luau"]) else { return "" }
        let scored = lessons.map { ($0, words(String($0.prefix { $0 != "\n" })).intersection(asked).count) }
        let best = scored.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(2)
        if best.isEmpty { return "" }
        return "\nNotes to follow if they fit:\n" + best.map { String($0.0.prefix(700)) }.joined(separator: "\n")
    }
}
