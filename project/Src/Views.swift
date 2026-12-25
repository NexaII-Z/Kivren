import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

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
    @State var files = false
    @State var activity = false
    @State var chooser = false
    @State var attaching = false
    @AppStorage("bigText") var bigText = false
    @AppStorage("effort") var effort = "Normal"
    @State var picking = false
    @State var addingModel = false
    @State var file: (name: String, text: String)?
    @State var notice = ""

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width
            Group {
                if panel && activity && wide < 600 {
                    VStack(spacing: 0) {
                        chat.frame(height: geo.size.height * 0.55)
                        Divider()
                        HStack(spacing: 0) { chatList; Divider(); activityView }
                    }
                } else {
                    HStack(spacing: 0) {
                        if panel { chatList.frame(width: wide * 0.25); Divider() }
                        chat
                        if activity { Divider(); activityView.frame(width: wide * 0.25) }
                    }
                }
            }.animation(.snappy, value: panel).animation(.snappy, value: activity)
        }
        .fullScreenCover(isPresented: $settings) { SettingsView(store: store) }
        .sheet(isPresented: $files) { Workspace() }
        .sheet(isPresented: $addingModel) { AddModelView(store: store) }
        .dynamicTypeSize(bigText ? .xxLarge : .large)
        .tint(.orange)
    }

    var chatList: some View {
        Sidebar(store: store, close: { panel = false }, settings: { settings = true }).frame(maxWidth: .infinity)
    }

    var activityView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("Activity").font(.caption.bold()); Spacer(); Button { activity = false } label: { Image(systemName: "xmark") } }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.steps.indices, id: \.self) { Text("• " + store.steps[$0]).font(.caption) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Files", systemImage: "folder") { files = true }.font(.caption)
        }.padding(8)
    }

    var chat: some View {
        let messages = store.chats[store.index].messages
        return VStack(spacing: 8) {
            HStack {
                Round(icon: "line.3.horizontal") { panel.toggle() }
                Button(store.modelName) { if store.model == nil { addingModel = true } else { chooser = true } }
                    .font(.headline).lineLimit(1).foregroundStyle(.primary)
                Spacer()
                Round(icon: "sidebar.right") { activity.toggle() }
                Round(icon: "square.and.pencil") { store.newChat() }
            }.padding(.horizontal)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(messages) { Bubble(message: $0).id($0.id) }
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
                Button { activity = true } label: { Label(step, systemImage: "sparkles").font(.footnote) }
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
            VStack(alignment: .leading, spacing: 10) {
                TextField("Ask Kivren", text: $input, axis: .vertical).lineLimit(1...6)
                HStack(spacing: 14) {
                    Button { attaching = true } label: { Image(systemName: "plus").font(.title3) }
                        .sheet(isPresented: $attaching) {
                            AttachSheet(attach: { file = ("Photo", $0); attaching = false },
                                        files: { attaching = false; Task { try? await Task.sleep(for: .seconds(0.6)); picking = true } },
                                        extra: $extra)
                        }
                    Spacer()
                    Button("\(store.modelName) · \(effort)") { chooser = true }.font(.footnote).lineLimit(1)
                        .popover(isPresented: $chooser) { modelMenu }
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

    // The popover has to close before the panel can open.
    func addModel() {
        chooser = false
        Task { try? await Task.sleep(for: .seconds(0.6)); addingModel = true }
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
                Text(message.text).textSelection(.enabled).padding(12).background(Color.gray.opacity(0.22), in: RoundedRectangle(cornerRadius: 22))
            }.frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 50)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                let thought = message.text.hasPrefix("<think>")
                let split = message.text.replacingOccurrences(of: "<think>", with: "").components(separatedBy: "</think>")
                if thought { Thinking(text: split[0], done: split.count > 1) }
                let body = thought ? split.dropFirst().joined() : message.text
                let parts = body.components(separatedBy: "```")
                ForEach(parts.indices, id: \.self) { i in
                    if i % 2 == 1 { code(parts[i], i) }
                    else if !parts[i].isEmpty { Text(LocalizedStringKey(parts[i].trimmingCharacters(in: .newlines))).textSelection(.enabled) }
                }
                HStack(spacing: 18) {
                    Button { UIPasteboard.general.string = message.text } label: { Image(systemName: "doc.on.doc") }
                    Button { speaker.speak(AVSpeechUtterance(string: message.text)) } label: { Image(systemName: "speaker.wave.2") }
                    ShareLink(item: message.text) { Image(systemName: "square.and.arrow.up") }
                }.foregroundStyle(.secondary).font(.footnote)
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
    @State var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Kivren").font(.title2.bold())
            TextField("Search chats", text: $query).padding(12).glass(Capsule())
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(store.chats.filter { c in query.isEmpty || c.messages.contains { $0.text.localizedCaseInsensitiveContains(query) } }) { c in
                        Button { store.stop(); store.current = c.id; close() } label: {
                            Text(c.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12)
                                .background(c.id == store.current ? Color.orange.opacity(0.25) : Color.gray.opacity(0.12), in: Capsule())
                        }.foregroundStyle(.primary)
                        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { store.delete(c.id) } }
                    }
                }
            }
            HStack {
                Button { store.newChat(); close() } label: { Label("Chat", systemImage: "square.and.pencil").bold().padding(14) }
                    .foregroundStyle(.white).background(.orange, in: Capsule())
                Spacer()
                Round(icon: "gearshape", action: settings)
            }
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
                Section("About") { Text("Kivren v11. Models run through your own API keys, which are stored in the Keychain on this device. Messages are sent to the provider you choose.") }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Delete all chats?", isPresented: $confirm) { Button("Delete", role: .destructive) { store.clear() } }
        }
    }
}
