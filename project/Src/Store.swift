import SwiftUI

struct Message: Codable, Identifiable { var id = UUID(); var user: Bool; var text: String; var file: String?; var context: String?; var tool: Bool?; var error: Bool?; var stage: String?; var files: [String]? }
struct Chat: Codable, Identifiable {
    var id = UUID()
    var messages: [Message] = []
    var name: String?
    var project: UUID?
    var title: String { name ?? messages.first.map { String($0.text.prefix(34)) } ?? "New chat" }
}

@MainActor @Observable final class Store {
    var chats: [Chat]
    var current: UUID
    var busy = false
    var filesChanged = 0
    var projects: [Project] = UserDefaults.standard.data(forKey: "projects").flatMap { try? JSONDecoder().decode([Project].self, from: $0) } ?? []
    var steps: [String] = []
    var models: [AIModel] = UserDefaults.standard.data(forKey: "models").flatMap { try? JSONDecoder().decode([AIModel].self, from: $0) } ?? []
    var selected = UserDefaults.standard.string(forKey: "selected") ?? ""
    private var task: Task<Void, Never>?

    init() {
        let saved = UserDefaults.standard.data(forKey: "chats").flatMap { try? JSONDecoder().decode([Chat].self, from: $0) } ?? []
        let list = saved.isEmpty ? [Chat()] : saved
        chats = list
        current = list[0].id
    }
    var index: Int { chats.firstIndex { $0.id == current } ?? 0 }
    var model: AIModel? { models.first { $0.id == selected } ?? models.first }
    var modelName: String { model?.model ?? "Add a model" }
    func choose(_ m: AIModel) { selected = m.id; UserDefaults.standard.set(m.id, forKey: "selected") }
    func register(_ new: [AIModel], key: String) -> Bool {
        guard let first = new.first, Keys.save(key, for: first.base) else { return false }
        models.removeAll { old in new.contains { $0.id == old.id } }
        models.append(contentsOf: new)
        choose(first)
        saveModels()
        return true
    }
    func remove(_ rows: IndexSet) {
        let gone = rows.map { models[$0] }
        models.remove(atOffsets: rows)
        for m in gone where !models.contains(where: { $0.base == m.base }) { Keys.delete(m.base) }
        saveModels()
    }
    private func saveModels() { UserDefaults.standard.set(try? JSONEncoder().encode(models), forKey: "models") }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(chats), forKey: "chats") }
    func stop() { task?.cancel() }
    func newChat(project: UUID? = nil) {
        stop()
        if let empty = chats.firstIndex(where: { $0.messages.isEmpty }) { chats[empty].project = project; current = chats[empty].id }
        else { chats.insert(Chat(project: project), at: 0); current = chats[0].id }
    }
    func addProject(_ name: String) { projects.append(Project(name: name)); saveProjects() }
    func removeProjects(_ rows: IndexSet) {
        let gone = Set(rows.map { projects[$0].id })
        projects.remove(atOffsets: rows)
        for i in chats.indices where chats[i].project.map(gone.contains) == true { chats[i].project = nil }
        saveProjects()
        save()
    }
    func setInstructions(_ text: String, for id: UUID) {
        if let i = projects.firstIndex(where: { $0.id == id }) { projects[i].instructions = text; saveProjects() }
    }
    private func saveProjects() { UserDefaults.standard.set(try? JSONEncoder().encode(projects), forKey: "projects") }
    // The model reads the first real message and names the chat.
    private func nameChat(_ id: UUID, _ model: AIModel, _ message: String) {
        guard chats.first(where: { $0.id == id })?.name == nil, !Self.smallTalk(message), let key = Keys.read(model.base) else { return }
        Task {
            var text = ""
            let ask = "Write a title of at most five words for a chat that starts with the message below. Use the message's language. Reply with the title only.\n\n" + message.prefix(600)
            do {
                for try await piece in API.stream(model, key: key, system: "", turns: [Turn(role: "user", text: ask)], thinking: "none") {
                    if case .text(let t) = piece { text += t }
                }
            } catch { return }
            let answer = text.components(separatedBy: "</think>").last ?? ""
            let line = answer.split(separator: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"'*#.")) }.last { !$0.isEmpty }
            guard let line, let c = chats.firstIndex(where: { $0.id == id }) else { return }
            chats[c].name = String(line.prefix(48))
            save()
        }
    }
    func delete(_ id: UUID) {
        stop()
        chats.removeAll { $0.id == id }
        if chats.isEmpty { chats = [Chat()] }
        if current == id { current = chats[0].id }
        save()
    }
    func clear() { stop(); chats = [Chat()]; current = chats[0].id; save() }
    func regenerate() {
        guard !busy, model != nil, let last = chats[index].messages.lastIndex(where: { $0.user }) else { return }
        chats[index].messages.removeSubrange((last + 1)...)
        reply()
    }
    func send(_ text: String, file: String?, context: String?) {
        guard !busy, model != nil else { return }
        chats[index].messages.append(Message(user: true, text: text, file: file, context: context))
        if let model { nameChat(current, model, text) }
        reply()
    }
    private func reply() {
        guard let model else { return }
        busy = true
        let id = current
        Background.shared.begin { [weak self] in self?.stop() }
        task = Task {
            let d = UserDefaults.standard
            let question = chats.first { $0.id == id }?.messages.last { $0.user }?.text ?? ""
            let low = question.lowercased()
            var notes = ""
            let chat = Self.smallTalk(question)
            let asksWeb = ["search the web", "search for", "search online", "look up", "latest", "news"].contains { low.contains($0) }
            steps = []
            // Searching only when wanted keeps simple messages short.
            if !chat && (d.bool(forKey: "web") || asksWeb) {
                steps.append("Searching the web")
                let found = await Tools.search(question)
                if !found.isEmpty {
                    notes = "Web search results:\n" + found.prefix(1500)
                    steps.append("Read web results")
                } else {
                    steps.append("Search failed")
                }
                if let language = Learn.language(in: question) {
                    var learned = Learn.saved(language) ?? ""
                    if learned.isEmpty {
                        learned = await Learn.study(language) { self.steps.append($0) }
                        steps.append(learned.isEmpty ? "Could not find notes" : "Saved notes to memory")
                    } else {
                        steps.append("Loaded saved \(language) notes")
                    }
                    if !learned.isEmpty { notes += "\nStudy notes on \(language):\n" + learned.prefix(1800) }
                }
            }
            let math = Tools.calculate(question)
            if !math.isEmpty { notes += "\nCalculator (exact): " + math }
            // A second pass costs API credit, so it only runs when Extra Thinking is on.
            let extra = d.bool(forKey: "extra")
            var reviewed = false
            let building = isBuild(question, id)
            if building { add(id, Message(user: false, text: "Sure, I'll start now.", stage: "intro")) }
            let effort = d.string(forKey: "effort") ?? "Normal"
            let tries = effort == "Low" ? 1 : effort == "High" ? 5 : 3
            // How long the model may think before answering.
            let thinking = extra ? "high" : chat || effort == "Low" ? "none" : effort == "High" ? "high" : "low"
            for attempt in 0..<tries {
                steps.append(attempt == 0 ? "Thinking and writing" : "Fixing, try \(attempt + 1)")
                if Task.isCancelled { break }
                guard let made = await generate(id, model, notes: notes, thinking: thinking, building: building), !Task.isCancelled else {
                    // Stopped or failed: show the drafts instead of leaving them folded.
                    if let c = chats.firstIndex(where: { $0.id == id }) {
                        for m in chats[c].messages.indices where chats[c].messages[m].stage == "draft" { chats[c].messages[m].stage = nil }
                    }
                    break
                }
                let answerID = made.id, answer = made.text
                steps.append("Checking")
                let result = await Tester.check(question, answer, chat: id)
                if let result, result.retry, attempt < tries - 1 {
                    // This draft is replaced by the next one, so it is folded away.
                    steps.append("Problems found")
                    update(id, answerID) { $0.stage = "draft" }
                    add(id, Message(user: false, text: result.report, tool: true, stage: "hidden"))
                    continue
                }
                let saved = Output.save(answer, chat: id)
                update(id, answerID) { $0.stage = nil; $0.files = saved.isEmpty ? nil : saved }
                if !saved.isEmpty { filesChanged += 1 }
                if let result, result.retry {
                    add(id, Message(user: false, text: result.report, tool: true))
                    add(id, Message(user: false, text: "Still failing after \(tries) tries. Do not trust this code yet.", tool: true))
                } else if let result, !building {
                    add(id, Message(user: false, text: result.report, tool: true))
                }
                if result == nil && !building && extra && !reviewed && attempt < tries - 1 {
                    reviewed = true
                    add(id, Message(user: false, text: "Check the answer above step by step. If anything is wrong, give the corrected answer; if not, say it holds and why.", tool: true))
                } else { break }
            }
            steps.append("Done")
            busy = false
            save()
            let finished = chats.first { $0.id == id }
            Background.shared.end(title: finished?.title ?? "Kivren", success: !Task.isCancelled && finished?.messages.last?.error != true)
        }
    }
    static func smallTalk(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        let small: Set<String> = ["hi", "hii", "hello", "hey", "yo", "sup", "thanks", "thank", "you", "ok", "okay", "good", "morning", "evening", "night", "how", "are", "bye", "cool", "nice", "great", "salam", "مرحبا", "هلا", "السلام", "عليكم", "شكرا"]
        return !words.isEmpty && words.count <= 5 && words.allSatisfy { small.contains($0) }
    }
    private func isBuild(_ text: String, _ id: UUID) -> Bool {
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        let make: Set<String> = ["make", "create", "build", "code", "write", "generate", "develop", "design",
                                 "اصنع", "اعمل", "سوي", "سو", "انشئ", "أنشئ", "صمم", "اكتب", "برمج", "ابني"]
        let thing: Set<String> = ["game", "app", "website", "webpage", "page", "site", "calculator", "script", "program", "tool", "html", "clock", "timer", "todo",
                                  "لعبة", "لعبه", "تطبيق", "موقع", "صفحة", "صفحه", "برنامج", "حاسبة", "حاسبه"]
        if !words.isDisjoint(with: make) && !words.isDisjoint(with: thing) { return true }
        // Follow-ups in a chat that already has files.
        let change: Set<String> = ["add", "change", "fix", "make", "improve", "update", "remove", "أضف", "اضف", "غير", "صلح", "أصلح", "حسن", "احذف"]
        let hasFiles = chats.first { $0.id == id }?.messages.contains { $0.files != nil } ?? false
        return hasFiles && !words.isDisjoint(with: change)
    }
    private func update(_ id: UUID, _ message: UUID, _ change: (inout Message) -> Void) {
        if let c = chats.firstIndex(where: { $0.id == id }), let m = chats[c].messages.firstIndex(where: { $0.id == message }) { change(&chats[c].messages[m]) }
    }
    private func add(_ id: UUID, _ message: Message) {
        if let c = chats.firstIndex(where: { $0.id == id }) { chats[c].messages.append(message) }
    }
    private func generate(_ id: UUID, _ model: AIModel, notes: String, thinking: String, building: Bool) async -> (id: UUID, text: String)? {
        let d = UserDefaults.standard
        // There is no built-in system prompt. Only what you typed in Settings is sent.
        let project = chats.first { $0.id == id }?.project
        let system = [d.string(forKey: "instructions"), d.string(forKey: "memory"), projects.first { $0.id == project }?.instructions]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
        let history = chats.first { $0.id == id }?.messages ?? []
        let lastUser = history.lastIndex { $0.user }
        var turns: [Turn] = []
        var used = 0
        for (i, m) in history.enumerated().reversed() {
            if m.error == true || m.stage == "intro" { continue }
            var body = m.text
            if !m.user, m.tool != true, body.hasPrefix("<think>") {
                body = body.range(of: "</think>").map { String(body[$0.upperBound...]) } ?? ""
            }
            if m.tool == true { body = "Tool result:\n" + body }
            if let c = m.context { body += "\n\nAttached file:\n" + c.prefix(30000) }
            if i == lastUser && !notes.isEmpty { body += "\n\n" + notes }
            if i == lastUser && building {
                body += "\n\n(Give complete files in code blocks with the file name on the first line, like ```html index.html, preferring a single file. Anything interactive must work by touch on a phone screen. Then briefly explain how it works and how to use it.)"
            }
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
            if body.isEmpty { continue }
            if used > 0 && used + body.count > 60000 { break }
            used += body.count
            let role = m.user || m.tool == true ? "user" : "assistant"
            // Some providers reject two turns in a row from the same side, so join them.
            if turns.first?.role == role { turns[0].text = body + "\n\n" + turns[0].text }
            else { turns.insert(Turn(role: role, text: body), at: 0) }
        }
        while turns.first?.role == "assistant" { turns.removeFirst() }
        guard let key = Keys.read(model.base) else {
            add(id, Message(user: false, text: "No API key is saved for \(model.provider.name). Add the model again.", tool: true, error: true))
            return nil
        }
        let answer = Message(user: false, text: "…", stage: building ? "writing" : nil)
        add(id, answer)
        func set(_ text: String) {
            if let c = chats.firstIndex(where: { $0.id == id }), let m = chats[c].messages.firstIndex(where: { $0.id == answer.id }) { chats[c].messages[m].text = text }
        }
        var thought = "", text = "", note = "", failure = ""
        var shown = Date.distantPast
        func full(_ done: Bool) -> String {
            guard !thought.isEmpty else { return text }
            return "<think>" + thought + (done || !text.isEmpty ? "</think>" + text : "")
        }
        do {
            for try await piece in API.stream(model, key: key, system: system, turns: turns, thinking: thinking) {
                switch piece {
                case .thought(let t): thought += t
                case .text(let t): text += t
                case .note(let t): note = t
                }
                if Date().timeIntervalSince(shown) > 0.08 { set(full(false)); shown = Date() }
            }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
        if thought.isEmpty && text.isEmpty {
            if let c = chats.firstIndex(where: { $0.id == id }) { chats[c].messages.removeAll { $0.id == answer.id } }
        } else {
            set(full(true))
        }
        if failure.isEmpty && text.isEmpty && note.isEmpty && !Task.isCancelled { failure = "The model returned an empty reply." }
        if !note.isEmpty { add(id, Message(user: false, text: note, tool: true, error: true)) }
        if Task.isCancelled || !failure.isEmpty { update(id, answer.id) { $0.stage = nil } }
        if !failure.isEmpty { add(id, Message(user: false, text: failure, tool: true, error: true)); return nil }
        // Tags some models write inline are removed so only the answer is checked.
        let clean = text.hasPrefix("<think>") ? text.components(separatedBy: "</think>").dropFirst().joined(separator: "</think>") : text
        return (answer.id, clean)
    }
}
