import SwiftUI

struct Project: Codable, Identifiable { var id = UUID(); var name: String; var instructions = "" }

// Long messages are cut off until "Show more" is tapped.
struct LongText: View {
    var text: String
    var limit: Int
    var markdown = true
    var live = false
    @State var open = false

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let long = !live && (text.count > limit || lines.count > 14)
        let shown = long && !open ? String(lines.prefix(14).joined(separator: "\n").prefix(limit)) + "…" : text
        VStack(alignment: .leading, spacing: 8) {
            if markdown { Text(LocalizedStringKey(shown)).textSelection(.enabled) }
            else { Text(shown).textSelection(.enabled) }
            if long { Button(open ? "Show less" : "Show more") { open.toggle() }.font(.footnote.bold()) }
        }
    }
}

struct LiveCode: View {
    var text: String
    @State var open = false
    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ProgressView()
                Text("Writing (\(lines.count) lines)")
                Spacer()
                Button(open ? "Show less" : "Show all") { open.toggle() }
            }.font(.footnote)
            ScrollView(.horizontal) {
                Text(open ? text : lines.suffix(8).joined(separator: "\n")).font(.system(.caption, design: .monospaced))
            }
        }.padding(12).background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ProjectsView: View {
    var store: Store
    var opened: () -> Void
    @Environment(\.dismiss) var dismiss
    @State var name = ""

    var body: some View {
        NavigationStack {
            List {
                Section("New project") {
                    TextField("Project name", text: $name)
                    Button("Create", systemImage: "plus") {
                        store.addProject(name.trimmingCharacters(in: .whitespaces))
                        name = ""
                    }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Section("Projects, swipe to delete") {
                    ForEach(store.projects) { p in
                        NavigationLink(p.name) { ProjectView(store: store, id: p.id, open: { dismiss(); opened() }) }
                    }.onDelete { store.removeProjects($0) }
                }
            }
            .navigationTitle("Projects")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct ProjectView: View {
    var store: Store
    var id: UUID
    var open: () -> Void
    @State var instructions = ""

    var body: some View {
        List {
            Section("Instructions for chats in this project") {
                TextField("Optional", text: $instructions, axis: .vertical)
                    .onChange(of: instructions) { store.setInstructions(instructions, for: id) }
            }
            Section("Chats") {
                Button("New chat", systemImage: "square.and.pencil") { store.newChat(project: id); open() }
                ForEach(store.chats.filter { $0.project == id && !$0.messages.isEmpty }) { c in
                    Button(c.title) { store.current = c.id; open() }.foregroundStyle(.primary)
                }
            }
        }
        .navigationTitle(store.projects.first { $0.id == id }?.name ?? "Project")
        .onAppear { instructions = store.projects.first { $0.id == id }?.instructions ?? "" }
    }
}

struct LibraryView: View {
    @Environment(\.dismiss) var dismiss
    @State var files: [String] = []

    var body: some View {
        NavigationStack {
            List {
                if files.isEmpty { Text("Files the AI makes appear here.").foregroundStyle(.secondary) }
                ForEach(files, id: \.self) { path in
                    NavigationLink {
                        FileView(url: Tools.workspace.appendingPathComponent(path), preview: path.hasSuffix(".html"))
                    } label: {
                        VStack(alignment: .leading) {
                            Text((path as NSString).lastPathComponent)
                            Text((path as NSString).deletingLastPathComponent).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.onDelete { rows in
                    for i in rows { try? FileManager.default.removeItem(at: Tools.workspace.appendingPathComponent(files[i])) }
                    files.remove(atOffsets: rows)
                }
            }
            .navigationTitle("Library")
            .toolbar { Button("Done") { dismiss() } }
            .onAppear { files = Output.all() }
        }
    }
}
