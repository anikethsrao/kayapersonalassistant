import AppKit
import SwiftUI

/// Settings → Brain: which AI answers Kaya's chats, its key and model, and what Kaya remembers.
struct BrainSettings: View {
    @AppStorage(BrainKind.storageKey) private var brainID = BrainKind.hermes.rawValue
    @AppStorage("hermesSession") private var hermesSession = "Kaya"
    @AppStorage("openrouterPrivate") private var openrouterPrivate = true
    /// How Claude is reached: "login" (your Claude plan, through Claude Code) or "key" (an API key).
    @AppStorage("claudeMode") private var claudeMode = "login"
    @ObservedObject private var memory = BrainMemory.shared

    @State private var keyDraft = ""
    @State private var hasKey = false
    @State private var models: [BrainModel] = []
    @State private var search = ""
    @State private var model = ""
    @State private var busy = false
    @State private var note: String?
    @State private var noteIsError = false

    private var brain: BrainKind { BrainKind(rawValue: brainID) ?? .hermes }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Brain")
                Picker("Brain", selection: menuChoice) {
                    // Claude Code is one of the two ways to reach Claude, so it isn't listed on its own.
                    ForEach(BrainKind.allCases.filter { $0 != .claudeCode }) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: 200)
                Spacer()
            }
            Text("Weather and tasks (adding, checking and finishing them) are still handled on this Mac by Apple's model when it can, because that's fast and uses real data. Everything else, including simple questions, goes to the brain you pick here, and both share one memory.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            switch brain {
            case .hermes: hermes
            case .apple: apple
            case .claudeCode:
                claudeWay
                claudeCode
            case .claude:
                claudeWay
                cloud
            default: cloud
            }

            Divider().padding(.vertical, 2)
            memorySection
        }
        .font(.system(size: 12.5))
        .onAppear { load() }
        .onChange(of: brainID) { load() }
    }

    /// The menu shows Claude for both ways of reaching it.
    private var menuChoice: Binding<String> {
        Binding(
            get: { brain == .claudeCode ? BrainKind.claude.rawValue : brainID },
            set: { new in
                if new == BrainKind.claude.rawValue {
                    brainID = claudeMode == "key" ? BrainKind.claude.rawValue : BrainKind.claudeCode.rawValue
                } else {
                    brainID = new
                }
            })
    }

    /// Inside Claude: your Claude plan (through Claude Code) or an API key. Never switches between them by itself.
    @ViewBuilder private var claudeWay: some View {
        Picker("Connect with", selection: Binding(
            get: { brain == .claude ? "key" : "login" },
            set: { claudeMode = $0; brainID = $0 == "key" ? BrainKind.claude.rawValue : BrainKind.claudeCode.rawValue })) {
            Text("Log in with Claude").tag("login")
            Text("API key").tag("key")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        Text(brain == .claudeCode ? "Uses your Claude subscription. No API key needed."
                                  : "Pay as you go with an API key from the Claude Console.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Hermes

    @ViewBuilder private var hermes: some View {
        if let path = Hermes.executable {
            Label("Hermes found at \((path as NSString).abbreviatingWithTildeInPath)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(K.teal)
        } else {
            Label("Hermes isn't installed where Kaya can find it.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(K.coral)
        }
        Text("Hermes runs on this Mac with whatever model it's set to, and keeps its own long-term memory.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
            Text("Hermes session")
            TextField("Kaya", text: $hermesSession).textFieldStyle(.roundedBorder).frame(width: 140)
            Spacer()
        }
    }

    // MARK: Apple

    @ViewBuilder private var apple: some View {
        if AppleBrain.isAvailable {
            Label("Apple's on-device model is ready on this Mac", systemImage: "checkmark.circle.fill")
                .foregroundStyle(K.teal)
        } else {
            Label("Not available here: it needs macOS 26 with Apple Intelligence on.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(K.coral)
        }
        Text("Free and private: nothing you say leaves your Mac. It's the least smart option and has a small memory, so it sees only your last few messages plus your notes, and it's best for short chats.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Claude Code

    @ViewBuilder private var claudeCode: some View {
        ClaudeCodeSignInView()
        HStack {
            Text("Model")
            Picker("", selection: $model) {
                ForEach(ClaudeCodeBrain.models) { Text($0.label).tag($0.id) }
            }
            .labelsHidden()
            .frame(maxWidth: 240)
            .onChange(of: model) { if brain == .claudeCode, !model.isEmpty { brain.model = model } }
            Spacer()
        }
        Text("Uses your Claude subscription through Claude Code and counts toward your plan's limits. API keys are ignored, and Kaya never sees your login. If you've turned on extra usage for your plan, going past your limits can cost money.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Text("Chat only: it can't touch your files or run commands. Each message sends your words, your character, your notes below, recent chat and today's tasks and events to Anthropic.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Cloud

    @ViewBuilder private var cloud: some View {
        if hasKey {
            HStack {
                Label("\(brain.label) API key saved in your Keychain", systemImage: "key.fill")
                    .foregroundStyle(K.teal)
                Spacer()
                Button("Remove") {
                    CloudBrain.setKey(nil, for: brain)
                    hasKey = false
                    models = []
                    note = nil
                }
            }
        } else {
            HStack {
                SecureField("Paste your \(brain.label) API key", text: $keyDraft)
                    .textFieldStyle(.roundedBorder)
                Button("Save") { saveKey() }
                    .buttonStyle(.borderedProminent).tint(K.fur)
                    .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty || busy)
            }
            if let page = brain.keyPage {
                Button("Get a \(brain.label) key ↗") { NSWorkspace.shared.open(page) }
                    .buttonStyle(.link).font(.caption)
            }
        }

        if brain == .openrouter {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search \(models.count) models, e.g. claude, gemini, llama", text: $search)
                    .textFieldStyle(.roundedBorder)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
            }
            if !search.isEmpty {
                Text(shownModels.isEmpty ? "No models match “\(search)”."
                     : "\(shownModels.count) match\(shownModels.count == 1 ? "" : "es"). Pick one from the Model menu below.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        HStack {
            Text("Model")
            Picker("", selection: $model) {
                if !shownModels.contains(where: { $0.id == model }) && !model.isEmpty {
                    Text(models.first { $0.id == model }?.label ?? model).tag(model)
                }
                ForEach(shownModels) { Text($0.label).tag($0.id) }
            }
            .labelsHidden()
            .frame(maxWidth: 280)
            .onChange(of: model) { if !model.isEmpty { brain.model = model } }
            Button {
                Task { await loadModels() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh the model list")
            .disabled(busy)
            Spacer()
        }
        Text("Cheapest models are listed first, and the cheapest is picked until you choose another.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

        if brain == .openrouter {
            Toggle("Only use providers that don't store or train on my messages", isOn: $openrouterPrivate)
        }

        if busy { ProgressView().controlSize(.small) }
        if let note {
            Text(note).font(.caption)
                .foregroundStyle(noteIsError ? K.coral : K.teal)
                .fixedSize(horizontal: false, vertical: true)
        }
        Text("Each message sends your words, your character, your notes below, recent chat and today's tasks and events to \(brain.label). You pay \(brain.label) for what you use.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// The model list, narrowed by the search box (OpenRouter only). Every word must match the name or id.
    private var shownModels: [BrainModel] {
        let words = search.lowercased().split(separator: " ").map(String.init)
        guard brain == .openrouter, !words.isEmpty else { return models }
        return models.filter { m in
            let hay = (m.id + " " + m.label).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
    }

    // MARK: Memory

    @ViewBuilder private var memorySection: some View {
        HStack {
            Text("Memory").font(.system(size: 12.5, weight: .semibold))
            Spacer()
            Button("Forget everything") { memory.forgetAll() }
                .disabled(memory.data.turns.isEmpty && memory.data.notes.isEmpty && memory.data.summary.isEmpty)
        }
        Text("Kept on this Mac for Apple, Claude, Gemini and OpenRouter: the last \(BrainMemory.keepTurns) messages, a short summary of older chats, and notes about you. Hermes keeps its own memory too.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Text("\(memory.data.turns.count) recent messages · \(memory.data.notes.count) notes")
            .font(.caption).foregroundStyle(.secondary)
        if !memory.data.notes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(memory.data.notes, id: \.self) { n in
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                        Text(n).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button {
                            memory.forgetNote(n)
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Forget this")
                    }
                    .font(.system(size: 12))
                }
            }
        }
        if !memory.data.summary.isEmpty {
            DisclosureGroup("Summary of older chats") {
                Text(memory.data.summary)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    // MARK: Actions

    private func load() {
        note = nil
        keyDraft = ""
        search = ""
        if brain == .claudeCode {
            model = brain.model
            Task { await ClaudeCodeSignIn.shared.refresh() }
        }
        guard brain.needsKey else { return }
        hasKey = CloudBrain.hasKey(brain)
        model = brain.model
        models = []
        if hasKey || brain == .openrouter { Task { await loadModels() } }
    }

    private func loadModels() async {
        let b = brain
        busy = true
        defer { busy = false }
        do {
            let list = try await CloudBrain.models(b)
            guard b == brain else { return }
            models = list
            // Until the user picks one, use the cheapest model the provider actually offers.
            let chosen = UserDefaults.standard.string(forKey: b.modelDefaultsKey) ?? ""
            if chosen.isEmpty || model.isEmpty, !list.contains(where: { $0.id == model }),
               let cheapest = list.first(where: { $0.featured && !$0.isFree }) {
                model = cheapest.id
            }
        } catch {
            guard b == brain else { return }
            if hasKey { note = error.localizedDescription; noteIsError = true }
        }
    }

    private func saveKey() {
        let b = brain
        CloudBrain.setKey(keyDraft, for: b)
        keyDraft = ""
        busy = true
        note = nil
        Task {
            do {
                try await CloudBrain.checkKey(b)
                hasKey = true
                note = "Connected to \(b.label)."
                noteIsError = false
                busy = false
                await loadModels()
            } catch CloudBrain.Failure.badKey {
                CloudBrain.setKey(nil, for: b)
                note = "\(b.label) didn't accept that key."
                noteIsError = true
                busy = false
            } catch {
                // Saved anyway: it may just be the network.
                hasKey = true
                note = "Saved, but I couldn't check it: \(error.localizedDescription)"
                noteIsError = true
                busy = false
            }
        }
    }
}
