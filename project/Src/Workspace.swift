import SwiftUI
import WebKit

struct Web: UIViewRepresentable {
    var url: URL
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.loadFileURL(url, allowingReadAccessTo: Tools.workspace)
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct Workspace: View {
    @State var names: [String] = []
    @State var command = ""
    @State var newName = ""
    @State var output = "Commands: ls, cat file, run file.js, rm file, calc 2+2"

    func url(_ name: String) -> URL { Tools.workspace.appendingPathComponent(name.contains("..") ? (name as NSString).lastPathComponent : name) }
    func refresh() { names = Output.all().sorted() }
    func execute() {
        let p = command.split(separator: " ", maxSplits: 1).map(String.init)
        guard let name = p.first else { return }
        let arg = p.count > 1 ? p[1] : ""
        let text = try? String(contentsOf: url(arg), encoding: .utf8)
        switch name {
        case "ls": output = names.joined(separator: "\n")
        case "cat": output = text ?? "No such file"
        case "run":
            if let text { output = "Running"; Task { output = await Tools.run(text) } } else { output = "No such file" }
        case "rm": if !arg.isEmpty && names.contains(arg) { try? FileManager.default.removeItem(at: url(arg)); output = "Removed" } else { output = "No such file" }
        case "calc": output = Tools.calculate(arg)
        default: output = "Unknown command"
        }
        command = ""
        refresh()
    }
    var body: some View {
        NavigationStack {
            List {
                Section("New file") {
                    TextField("name.html", text: $newName).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Create", systemImage: "plus") {
                        let file = url((newName as NSString).lastPathComponent)
                        if !FileManager.default.fileExists(atPath: file.path) { try? "".write(to: file, atomically: true, encoding: .utf8) }
                        newName = ""
                        refresh()
                    }.disabled(!newName.contains(".") || newName.hasPrefix("."))
                }
                Section("Files") {
                    ForEach(names, id: \.self) { name in NavigationLink(name) { FileView(url: url(name)) } }
                }
                Section("Terminal") {
                    TextField("Command", text: $command).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit(execute)
                    Text(output).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                }
            }.navigationTitle("Code").onAppear(perform: refresh)
        }
    }
}

struct FileView: View {
    var url: URL
    @State var text = ""
    @State var preview = false
    @State var loaded = false
    var body: some View {
        Group {
            if preview { Web(url: url) }
            else { TextEditor(text: $text).font(.system(.footnote, design: .monospaced)).autocorrectionDisabled() }
        }
        .navigationTitle(url.lastPathComponent)
        .toolbar {
            if url.pathExtension == "html" { Button(preview ? "Edit" : "Preview") { save(); preview.toggle() } }
            ShareLink(item: url)
        }
        .onAppear { if let t = try? String(contentsOf: url, encoding: .utf8) { text = t; loaded = true } }
        .onDisappear(perform: save)
    }
    func save() { guard loaded else { return }; try? text.write(to: url, atomically: true, encoding: .utf8) }
}

struct Thinking: View {
    var text: String
    var done: Bool
    @State var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { open.toggle() } label: {
                Label(done ? "Thought process" : "Thinking", systemImage: "sparkles")
                    .symbolEffect(.pulse, isActive: !done).padding(.horizontal, 14).padding(.vertical, 8)
            }.glass(Capsule())
            if open { Text(text).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled) }
            else if !done { Text(text.split(separator: "\n").suffix(4).joined(separator: "\n")).font(.footnote).foregroundStyle(.secondary).lineLimit(5) }
        }
    }
}
