import SwiftUI

// The panel that opens from "Add model": paste a key, pick models, add.
struct AddModelView: View {
    var store: Store
    @Environment(\.dismiss) var dismiss
    @State var key = ""
    @State var chosen: Provider?
    @State var address = ""
    @State var found: [AIModel] = []
    @State var picked: Set<AIModel> = []
    @State var query = ""
    @AppStorage("freeOnly") var freeOnly = true
    @State var loading = false
    @State var error = ""
    @State var attempt = 0

    var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
    var provider: Provider? { chosen ?? Provider.detect(trimmed) }
    var base: String {
        guard let provider else { return "" }
        if provider != .custom { return provider.base }
        var a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        while a.hasSuffix("/") { a.removeLast() }
        return a
    }
    var hasFree: Bool { found.contains { $0.free == true } }
    var visible: [AIModel] {
        found.filter { (query.isEmpty || $0.model.localizedCaseInsensitiveContains(query)) && (!freeOnly || !hasFree || $0.free == true) }
    }
    // A new value here restarts the check.
    var request: String { "\(trimmed)|\(provider?.rawValue ?? "")|\(base)|\(attempt)" }

    var body: some View {
        NavigationStack {
            Form {
                Section("API key") {
                    SecureField("Paste your API key", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    PasteButton(payloadType: String.self) { strings in
                        Task { @MainActor in key = strings.first ?? "" }
                    }
                }
                Section {
                    Picker("Provider", selection: $chosen) {
                        Text(Provider.detect(trimmed).map { "Auto: " + $0.name } ?? "Auto detect").tag(Provider?.none)
                        ForEach(Provider.allCases) { Text($0.name).tag(Provider?.some($0)) }
                    }
                    if provider == .custom {
                        TextField("https://your-server.com/v1", text: $address)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                } footer: {
                    if !trimmed.isEmpty && provider == nil { Text("This key could belong to several providers. Choose yours.") }
                }
                if loading { HStack { ProgressView(); Text("Checking the key") } }
                if !error.isEmpty {
                    Text(error).font(.footnote).foregroundStyle(.red)
                    Button("Try again") { attempt += 1 }
                }
                if !found.isEmpty {
                    Section("Choose models (\(visible.count))") {
                        if hasFree { Toggle("Free only", isOn: $freeOnly) }
                        TextField("Search models", text: $query).textInputAutocapitalization(.never).autocorrectionDisabled()
                        ForEach(visible) { m in
                            Button {
                                if picked.contains(m) { picked.remove(m) } else { picked.insert(m) }
                            } label: {
                                HStack {
                                    Text(m.model).foregroundStyle(.primary)
                                    if m.free == true { Text("Free").font(.caption2.bold()).foregroundStyle(.green) }
                                    Spacer()
                                    Image(systemName: picked.contains(m) ? "checkmark.circle.fill" : "circle")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add model")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(picked.isEmpty ? "Add" : "Add \(picked.count)") {
                        if store.register(found.filter { picked.contains($0) }, key: trimmed) { dismiss() }
                        else { error = "The key could not be saved on this device." }
                    }.disabled(picked.isEmpty)
                }
            }
            .task(id: request) { await check() }
        }
    }

    func check() async {
        found = []
        picked = []
        error = ""
        loading = false
        guard let provider, trimmed.count > 7, base.hasPrefix("https://") else { return }
        do {
            try await Task.sleep(for: .seconds(0.8))
            loading = true
            let list = try await API.models(provider, base: base, key: trimmed)
            try Task.checkCancellation()
            found = list
        } catch {
            if Task.isCancelled { return }
            self.error = error.localizedDescription
        }
        loading = false
    }
}

struct ModelsView: View {
    var store: Store
    @State var adding = false

    var body: some View {
        List {
            Section {
                ForEach(store.models) { m in
                    Button { store.choose(m) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(m.model).foregroundStyle(.primary)
                                Text(m.provider.name).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if m.id == store.selected { Image(systemName: "checkmark") }
                        }
                    }
                }.onDelete { store.remove($0) }
            } footer: {
                Text("Swipe a model to remove it. A provider's key is deleted with its last model.")
            }
            Button("Add model", systemImage: "plus") { adding = true }
        }
        .navigationTitle("Models")
        .sheet(isPresented: $adding) { AddModelView(store: store) }
    }
}
