import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import PhotosUI

extension View {
    @ViewBuilder func glass<S: Shape>(_ shape: S) -> some View {
        if #available(iOS 26, *) { glassEffect(.regular.interactive(), in: shape) }
        else { background(.ultraThinMaterial, in: shape) }
    }
}
struct Round: View {
    var icon: String
    var action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: icon).font(.title3).frame(width: 46, height: 46) }.foregroundStyle(.primary).glass(Circle())
    }
}

@main struct KivrenApp: App {
    @AppStorage("dark") var dark = true
    var body: some Scene { WindowGroup { Home().preferredColorScheme(dark ? .dark : .light) } }
}

struct Home: View {
    @State var store = Store()
    @State var voice = Dictation()
    @State var input = ""
    @State var panel = false
    @State var settings = false
    @AppStorage("extra") var extra = false
    @AppStorage("web") var web = false
    @State var files = false
    @State var showFiles = false
    @State var viewing: FileRef?
    @State var pickingPhoto = false
    @State var photo: PhotosPickerItem?
    @State var chooser = false
    @State var attaching = false
    @AppStorage("bigText") var bigText = false
    @AppStorage("effort") var effort = "Normal"
    @State var picking = false
    @State var addingModel = false
    @State var file: (name: String, text: String)?
    @State var after: (() -> Void)?
    @State var projects = false
    @State var library = false
    @State var notice = ""

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width
            Group {
                if panel && showFiles && wide < 600 {
                    VStack(spacing: 0) {
                        chat.frame(height: geo.size.height * 0.55)
                        Divider()
                        HStack(spacing: 0) { chatList; Divider(); filesPanel }
                    }
                } else {
                    HStack(spacing: 0) {
                        if panel { chatList.frame(width: max(wide * 0.25, min(wide * 0.65, 240))); Divider() }
                        chat
                        if showFiles { Divider(); filesPanel.frame(width: min(max(wide * 0.3, 150), 320)) }
                    }
                }
            }.animation(.snappy, value: panel).animation(.snappy, value: showFiles)
        }
        .sheet(isPresented: $projects) { ProjectsView(store: store, opened: { panel = false }) }
        .sheet(isPresented: $library, onDismiss: { store.filesChanged += 1 }) { LibraryView() }
        .fullScreenCover(isPresented: $settings) { SettingsView(store: store) }
        .sheet(isPresented: $files, onDismiss: { store.filesChanged += 1 }) { Workspace() }
        .sheet(item: $viewing) { ref in
            NavigationStack {
                FileView(url: Tools.workspace.appendingPathComponent(ref.path), preview: ref.path.hasSuffix(".html"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { viewing = nil } } }
            }
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { loadPhoto() }
        .dynamicTypeSize(bigText ? .xxLarge : .large)
        .tint(.orange)
    }

    var chatList: some View {
        Sidebar(store: store, close: { panel = false }, settings: { settings = true }, projects: { projects = true },
                library: { library = true }, code: { files = true }).frame(maxWidth: .infinity)
    }

    func loadPhoto() {
        guard let item = photo else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                file = ("Photo", await ImageReader.describe(image))
            }
            photo = nil
        }
    }

    var filesPanel: some View {
        FilesPanel(store: store, close: { showFiles = false }, open: { viewing = FileRef(path: $0) }, terminal: { files = true })
    }

    var chat: some View {
        let messages = store.chats[store.index].messages
        return VStack(spacing: 8) {
            HStack {
                Round(icon: "line.3.horizontal") { panel.toggle() }
                Button(store.modelName) { if store.model == nil { addingModel = true } else { chooser = true } }
                    .font(.headline).lineLimit(1).foregroundStyle(.primary)
                    .padding(.horizontal, 14).padding(.vertical, 10).glass(Capsule())
                Spacer()
                Round(icon: "folder") { showFiles.toggle() }
                Round(icon: "square.and.pencil") { store.newChat() }
            }.padding(.horizontal)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(messages.filter { $0.stage != "hidden" }) { m in
                            Bubble(message: m, busy: store.busy, live: store.busy && m.id == messages.last?.id, open: { viewing = FileRef(path: $0) }).id(m.id)
                        }
                        if !store.busy && !messages.isEmpty {
                            Button("Regenerate", systemImage: "arrow.clockwise") { store.regenerate() }.font(.footnote)
                        }
                    }.padding().frame(maxWidth: 760).frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                // scroll only when a message is added, never while it is being written
                .onChange(of: messages.count) {
                    if let last = messages.last(where: { $0.user }) { withAnimation { proxy.scrollTo(last.id, anchor: .top) } }
                }
            }
            if messages.isEmpty {
                VStack(alignment: .leading, spacing: 26) {
                    idea("graduationcap", "Learn something", "Teach me something interesting")
                    idea("chevron.left.forwardslash.chevron.right", "Write code", "Write a JavaScript program that ")
                    idea("pencil", "Write or edit", "Help me write ")
                }.frame(maxWidth: 700, alignment: .leading).padding(.horizontal, 30).padding(.bottom, 12)
            }
            if store.busy, let step = store.steps.last {
                Label(step, systemImage: "sparkles").font(.footnote).foregroundStyle(.secondary)
            }
            composer
        }
    }

    func idea(_ icon: String, _ title: String, _ text: String) -> some View {
        Button { input = text } label: { Label(title, systemImage: icon) }.foregroundStyle(.secondary)
    }

    var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.orange) }
            if let file { Button("\(file.name)  ✕", systemImage: "doc") { self.file = nil }.font(.caption) }
            if extra { Button("Extra thinking  ✕", systemImage: "brain") { extra = false }.font(.caption) }
            if web { Button("Web search  ✕", systemImage: "globe") { web = false }.font(.caption) }
            VStack(alignment: .leading, spacing: 10) {
                TextField("Ask Kivren", text: $input, axis: .vertical).lineLimit(1...6)
                HStack(spacing: 14) {
                    Button { attaching = true } label: { Image(systemName: "plus").font(.title3).frame(width: 30, height: 30) }
                        .popover(isPresented: $attaching, arrowEdge: .bottom) {
                            AttachMenu(attach: { file = ("Photo", $0); attaching = false },
                                       photos: { afterMenu { pickingPhoto = true } },
                                       files: { afterMenu { picking = true } },
                                       extra: $extra)
                                .onDisappear(perform: runAfter)
                        }
                    Spacer()
                    Button { chooser = true } label: {
                        HStack(spacing: 5) {
                            Text("\(store.modelName) · \(effort)").lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }.font(.footnote).padding(.horizontal, 12).padding(.vertical, 8).background(Color.gray.opacity(0.22), in: Capsule())
                    }
                    .popover(isPresented: $chooser, arrowEdge: .bottom) { modelMenu.onDisappear(perform: runAfter) }
                    Button {
                        if voice.on { voice.stop() } else { voice.start { input = $0 } }
                    } label: { Image(systemName: voice.on ? "stop.circle.fill" : "mic").font(.title3) }
                    Button(action: send) {
                        Image(systemName: store.busy ? "stop.fill" : "arrow.up").foregroundStyle(.white).frame(width: 30, height: 30).background(.orange, in: Circle())
                    }
                }
            }
            .foregroundStyle(.primary).padding(14).glass(RoundedRectangle(cornerRadius: 28))
        }
        .frame(maxWidth: 720).padding(.horizontal).padding(.bottom, 8)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.text, .sourceCode, .pdf, .json]) { result in
            if let url = try? result.get(), let text = Tools.read(url) { file = (url.lastPathComponent, text); notice = text.count > 30000 ? "Only the first 30,000 characters are read." : "" }
            else { notice = "That file could not be read." }
        }
    }

    var modelMenu: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !store.models.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(store.models) { m in
                            Button { store.choose(m); chooser = false } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(m.model).lineLimit(1)
                                        Text(m.provider.name).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if m.id == store.model?.id { Image(systemName: "checkmark") }
                                }
                            }.foregroundStyle(.primary)
                        }
                    }
                }.frame(height: min(CGFloat(store.models.count) * 50, 250))
                Divider()
            }
            Button("Add model", systemImage: "plus") { addModel() }
            Divider()
            Text("Effort").font(.caption)
            Picker("Effort", selection: $effort) { ForEach(["Low", "Normal", "High"], id: \.self) { Text($0) } }.pickerStyle(.segmented)
        }.padding().frame(width: 280).presentationCompactAdaptation(.popover)
    }

    // A menu has to be fully closed before something else can open.
    func afterMenu(_ action: @escaping () -> Void) {
        after = action
        attaching = false
    }

    func addModel() {
        after = { addingModel = true }
        chooser = false
    }

    func runAfter() {
        guard let action = after else { return }
        after = nil
        Task { try? await Task.sleep(for: .seconds(0.35)); action() }
    }

    func send() {
        if store.busy { store.stop(); return }
        if voice.on { voice.stop() }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || file != nil else { return }
        if store.model == nil { addingModel = true; return }
        store.send(text.isEmpty ? "Explain this file" : text, file: file?.name, context: file?.text)
        input = ""
        file = nil
        notice = ""
    }
}

struct Bubble: View {
    var message: Message
    var busy: Bool
    var live: Bool
    var open: (String) -> Void
    @State var output: [Int: String] = [:]
    @State var speaker = AVSpeechSynthesizer()

    var body: some View {
        if message.error == true {
            Label(message.text, systemImage: "exclamationmark.triangle").font(.footnote).textSelection(.enabled).padding(10)
                .frame(maxWidth: .infinity, alignment: .leading).background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        } else if message.tool == true {
            Text(message.text.prefix(1200)).font(.system(.caption, design: .monospaced)).textSelection(.enabled).padding(10)
                .frame(maxWidth: .infinity, alignment: .leading).background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
        } else if message.user {
            VStack(alignment: .trailing) {
                if let name = message.file { Label(name, systemImage: "doc").font(.caption) }
                LongText(text: message.text, limit: 500, markdown: false).padding(12).background(Color.gray.opacity(0.22), in: RoundedRectangle(cornerRadius: 22))
            }.frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 50)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                let thought = message.text.hasPrefix("<think>")
                let split = message.text.replacingOccurrences(of: "<think>", with: "").components(separatedBy: "</think>")
                if thought { Thinking(text: split[0], done: split.count > 1) }
                let body = thought ? split.dropFirst().joined() : message.text
                if message.stage == "draft" {
                    Label("Found a problem in the code, fixing it", systemImage: "wrench.and.screwdriver").font(.footnote).foregroundStyle(.secondary)
                } else if message.stage == "writing" && busy {
                    if !thought || split.count > 1 {
                        LiveCode(text: body)
                    }
                } else {
                    reply(body)
                }
                if message.stage == nil {
                    HStack(spacing: 18) {
                        Button { UIPasteboard.general.string = message.text } label: { Image(systemName: "doc.on.doc") }
                        Button { speaker.speak(AVSpeechUtterance(string: message.text)) } label: { Image(systemName: "speaker.wave.2") }
                        ShareLink(item: message.text) { Image(systemName: "square.and.arrow.up") }
                    }.foregroundStyle(.secondary).font(.footnote)
                }
            }
        }
    }

    // Files come first, then the explanation.
    @ViewBuilder func reply(_ body: String) -> some View {
        let parts = body.components(separatedBy: "```")
        let saved = message.files ?? []
        ForEach(saved, id: \.self) { path in FileCard(path: path) { open(path) } }
        ForEach(parts.indices, id: \.self) { i in
            if i % 2 == 1 {
                if saved.isEmpty || Output.file(in: parts[i]) == nil { code(parts[i], i) }
            } else if !parts[i].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                LongText(text: parts[i].trimmingCharacters(in: .newlines), limit: 1200, live: live)
            }
        }
    }

    func code(_ block: String, _ i: Int) -> AnyView {
        let lines = block.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let language = String((lines.first ?? "").split(separator: " ").first ?? "")
        let text = lines.count > 1 ? String(lines[1]) : ""
        if text.split(separator: "\n").count > 25 {
            return AnyView(ShareLink(item: Tools.file(text, language)) { Label("Big file: \(language), tap to save", systemImage: "doc.fill").padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 16)) })
        }
        return AnyView(VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Text(language.isEmpty ? "code" : language)
                Spacer()
                Button("Copy") { UIPasteboard.general.string = text }
                ShareLink("Save", item: Tools.file(text, language))
            }.font(.caption)
            ScrollView(.horizontal) { Text(text).font(.system(.footnote, design: .monospaced)).textSelection(.enabled) }
            if let result = output[i] { Divider(); Text(result).font(.system(.caption, design: .monospaced)) }
        }.padding(12).background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 16)))
    }
}

struct Sidebar: View {
    var store: Store
    var close: () -> Void
    var settings: () -> Void
    var projects: () -> Void
    var library: () -> Void
    var code: () -> Void
    @State var searching = false
    @State var query = ""

    func row(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 7).contentShape(Rectangle())
        }.foregroundStyle(.primary)
    }

    var shown: [Chat] {
        store.chats.filter { c in query.isEmpty || c.title.localizedCaseInsensitiveContains(query) || c.messages.contains { $0.text.localizedCaseInsensitiveContains(query) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Kivren").font(.title2.bold())
            row("New", "square.and.pencil") { store.newChat(); close() }
            row("Search", "magnifyingglass") { searching.toggle(); query = "" }
            if searching { TextField("Search chats", text: $query).padding(10).glass(Capsule()) }
            row("Projects", "folder", projects)
            row("Library", "books.vertical", library)
            row("Code", "chevron.left.forwardslash.chevron.right", code)
            Divider()
            Text("Recents").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(shown) { c in
                        Button { store.stop(); store.current = c.id; close() } label: {
                            VStack(alignment: .leading) {
                                Text(c.title).lineLimit(1)
                                if let p = store.projects.first(where: { $0.id == c.project }) { Text(p.name).font(.caption2).foregroundStyle(.secondary) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 9)
                            .background(c.id == store.current ? Color.orange.opacity(0.25) : Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        }.foregroundStyle(.primary)
                        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { store.delete(c.id) } }
                    }
                }
            }
            Round(icon: "gearshape", action: settings)
        }.padding().background(.regularMaterial)
    }
}

struct SettingsView: View {
    var store: Store
    @Environment(\.dismiss) var dismiss
    @AppStorage("instructions") var instructions = ""
    @AppStorage("memory") var memory = ""
    @AppStorage("dark") var dark = true
    @AppStorage("bigText") var bigText = false
    @AppStorage("extra") var extra = false
    @AppStorage("web") var web = false
    @AppStorage("effort") var effort = "Normal"
    @State var confirm = false
    @State var learned: [String] = []

    var body: some View {
        NavigationStack {
            Form {
                NavigationLink("Models") { ModelsView(store: store) }
                NavigationLink("Appearance") {
                    Form { Toggle("Dark mode", isOn: $dark); Toggle("Larger text", isOn: $bigText) }.navigationTitle("Appearance")
                }
                NavigationLink("Thinking") {
                    Form {
                        Picker("Effort", selection: $effort) { ForEach(["Low", "Normal", "High"], id: \.self) { Text($0) } }
                        Toggle("Extra Thinking", isOn: $extra)
                        Toggle("Web search", isOn: $web)
                    }.navigationTitle("Thinking")
                }
                NavigationLink("Personality and rules") {
                    Form { TextField("How should Kivren answer?", text: $instructions, axis: .vertical) }.navigationTitle("Personality")
                }
                NavigationLink("Memory") {
                    Form {
                        TextField("Things Kivren should remember", text: $memory, axis: .vertical)
                        Section("Studied languages, swipe to delete") {
                            ForEach(learned, id: \.self) { Text($0) }.onDelete { rows in
                                for i in rows { try? FileManager.default.removeItem(at: Learn.folder.appendingPathComponent(learned[i])) }
                                learned.remove(atOffsets: rows)
                            }
                        }
                    }.navigationTitle("Memory")
                    .onAppear { learned = (try? FileManager.default.contentsOfDirectory(atPath: Learn.folder.path)) ?? [] }
                }
                Section("Data") {
                    ShareLink("Export chats", item: store.chats.map { $0.messages.map { ($0.user ? "You: " : "Kivren: ") + $0.text }.joined(separator: "\n") }.joined(separator: "\n\n"))
                    Button("Delete all chats", role: .destructive) { confirm = true }
                }
                Section("About") { Text("Kivren v12. Models run through your own API keys, which are stored on this device. Messages are sent to the provider you choose.") }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Delete all chats?", isPresented: $confirm) { Button("Delete", role: .destructive) { store.clear() } }
        }
    }
}
