import SwiftUI

// Turns code blocks in a reply into files, and keeps one folder of files per chat.
enum Output {
    static let names = ["html": "index.html", "css": "style.css", "javascript": "script.js", "js": "script.js", "python": "main.py", "py": "main.py",
                        "lua": "script.lua", "luau": "script.lua", "swift": "main.swift", "json": "data.json", "java": "Main.java", "c": "main.c",
                        "cpp": "main.cpp", "c++": "main.cpp", "rust": "main.rs", "go": "main.go", "kotlin": "Main.kt", "typescript": "script.ts", "ts": "script.ts"]

    // nil means the block is a short example that stays in the chat.
    static func file(in block: String) -> (name: String, text: String)? {
        guard let end = block.firstIndex(of: "\n") else { return nil }
        let head = block[..<end].split { $0 == " " || $0 == ":" }.map(String.init)
        let language = head.first?.lowercased() ?? ""
        if language == "run" { return nil }
        let text = String(block[block.index(after: end)...])
        if head.count > 1 {
            let name = (head[head.count - 1] as NSString).lastPathComponent
            if name.contains("."), !name.hasPrefix(".") { return (name, text) }
        }
        guard let name = names[language], text.split(separator: "\n").count > 12 else { return nil }
        return (name, text)
    }

    // Returns the saved paths, relative to the workspace.
    static func save(_ answer: String, chat: UUID) -> [String] {
        let folder = String(chat.uuidString.prefix(8))
        let directory = Tools.workspace.appendingPathComponent(folder)
        var saved: [String] = []
        var used: Set<String> = []
        for (i, block) in answer.components(separatedBy: "```").enumerated() where i % 2 == 1 {
            guard let found = file(in: block) else { continue }
            var name = found.name
            var n = 2
            while used.contains(name) {
                name = (found.name as NSString).deletingPathExtension + "-\(n)." + (found.name as NSString).pathExtension
                n += 1
            }
            used.insert(name)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                try found.text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
                saved.append(folder + "/" + name)
            } catch { continue }
        }
        return saved
    }

    static func all() -> [String] {
        let root = Tools.workspace
        guard let walker = FileManager.default.enumerator(atPath: root.path) else { return [] }
        var found: [(String, Date)] = []
        while let path = walker.nextObject() as? String {
            guard walker.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { continue }
            found.append((path, walker.fileAttributes?[.modificationDate] as? Date ?? .distantPast))
        }
        return found.sorted { $0.1 > $1.1 }.map { $0.0 }
    }
}

struct FileRef: Identifiable { var path: String; var id: String { path } }

struct FileCard: View {
    var path: String
    var open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: path.hasSuffix(".html") ? "play.rectangle.fill" : "doc.fill").font(.title2)
                VStack(alignment: .leading) {
                    Text((path as NSString).lastPathComponent).font(.headline).lineLimit(1)
                    Text(path.hasSuffix(".html") ? "Tap to run" : "Tap to open").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }.padding(12).background(Color.gray.opacity(0.18), in: RoundedRectangle(cornerRadius: 16))
        }.foregroundStyle(.primary)
    }
}

struct FilesPanel: View {
    var store: Store
    var close: () -> Void
    var open: (String) -> Void
    var terminal: () -> Void
    @State var files: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("Files").font(.headline); Spacer(); Button(action: close) { Image(systemName: "xmark") } }
            if files.isEmpty { Text("Files the AI makes appear here.").font(.caption).foregroundStyle(.secondary) }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(files, id: \.self) { path in
                        Button { open(path) } label: {
                            Label((path as NSString).lastPathComponent, systemImage: "doc").font(.footnote).lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                                .background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                        }.foregroundStyle(.primary)
                        .contextMenu {
                            ShareLink(item: Tools.workspace.appendingPathComponent(path))
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                try? FileManager.default.removeItem(at: Tools.workspace.appendingPathComponent(path))
                                files = Output.all()
                            }
                        }
                    }
                }
            }
            Button("Terminal", systemImage: "terminal", action: terminal).font(.caption)
        }
        .padding(10)
        .onAppear { files = Output.all() }
        .onChange(of: store.filesChanged) { files = Output.all() }
    }
}
