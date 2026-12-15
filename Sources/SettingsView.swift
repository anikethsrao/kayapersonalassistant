import AppKit
import AVFoundation
import EventKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: BriefingStore
    var onPreview: () -> Void = {}

    @State private var clientID = UserDefaults.standard.string(forKey: "ttClientID") ?? ""
    @State private var clientSecret = ""
    @State private var apiKey = ""
    @State private var showOAuth = false
    @State private var showOtherWays = false
    @State private var busy = false
    @State private var note: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var calStatus = EKEventStore.authorizationStatus(for: .event)
    @State private var remStatus = EKEventStore.authorizationStatus(for: .reminder)
    @AppStorage(RemindersClient.targetListKey) private var remindersListID = ""
    @AppStorage("useCalendar") private var useCalendar = true
    @AppStorage("greetOnUnlock") private var greetOnUnlock = true
    @AppStorage("lookaheadDays") private var lookaheadDays = 7
    @AppStorage("voiceWake") private var voiceWake = true
    @AppStorage("voiceSpeak") private var voiceSpeak = true
    @AppStorage("hermesSession") private var hermesSession = "Kaya"
    @AppStorage("voiceID") private var voiceID = KokoroVoices.defaultID
    @AppStorage("weatherCity") private var weatherCity = "Toronto"
    @AppStorage(PetCharacter.storageKey) private var characterID = PetCharacter.kaya.rawValue
    @AppStorage(CharacterColors.sparkKey) private var sparkColor = CharacterColors.sparkDefault
    @AppStorage(CharacterColors.boltShellKey) private var boltShell = CharacterColors.boltShellDefault
    @AppStorage(CharacterColors.boltLightsKey) private var boltLights = CharacterColors.boltLightsDefault

    private var character: PetCharacter { PetCharacter(rawValue: characterID) ?? .kaya }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                KayaStill(mood: .happy, character: character).frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Kaya").font(.system(size: 24, weight: .heavy, design: .rounded))
                    Text("Your first-thing-in-the-morning lookout.")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            card("Tasks", icon: "checklist") { tasksCard }
            card("Calendar", icon: "calendar") { calendar }
            card("Character", icon: "pawprint") { characterCard }
            card("Voice & Hermes", icon: "waveform") { voiceCard }
            card("Weather", icon: "cloud.sun") { weatherCard }
            card("Behaviour", icon: "sparkles") { behaviour }
        }
        .padding(22)
        .frame(width: 480)
    }

    // MARK: sections

    @ViewBuilder private var tasksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Where do your tasks live?")
                .font(.system(size: 12.5, weight: .semibold))
            Picker("Tasks", selection: Binding<TaskBackend?>(
                get: { store.backend },
                set: { if let b = $0 { note = nil; store.setBackend(b) } }
            )) {
                ForEach(TaskBackend.allCases) { Text($0.settingsLabel).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch store.backend {
            case .ticktick:
                ticktick
            case .reminders:
                remindersSetup
            case nil:
                Text("Kaya uses one at a time. You can switch here later.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var remindersSetup: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch remStatus {
            case .fullAccess:
                Label("Connected. Kaya shows reminders from all your lists and can tick them off.",
                      systemImage: "checkmark.seal.fill")
                    .foregroundStyle(K.teal)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("New reminders go to", selection: Binding(
                    // A saved list that was deleted or made read-only shows (and acts) as the default.
                    get: { store.reminders.lists.contains { $0.calendarIdentifier == remindersListID && $0.allowsContentModifications }
                           ? remindersListID : "" },
                    set: { remindersListID = $0 })) {
                    Text("Default list" + (store.reminders.defaultListName.map { " (\($0))" } ?? "")).tag("")
                    ForEach(store.reminders.lists.filter(\.allowsContentModifications), id: \.calendarIdentifier) {
                        Text($0.title).tag($0.calendarIdentifier)
                    }
                }
                Text("Name a list when you ask (“add milk to my Groceries list”) and it goes there instead.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .notDetermined:
                HStack {
                    Text("Kaya needs your OK to see your reminders.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Allow access") {
                        Task {
                            _ = await store.reminders.requestAccess()
                            remStatus = EKEventStore.authorizationStatus(for: .reminder)
                            await store.refresh()
                            if store.ttConnected { store.hop() }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(K.fur)
                }
            default:
                HStack {
                    Text("Access to Reminders is off.").foregroundStyle(K.coral)
                    Spacer()
                    Button("Open Privacy Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!)
                    }
                }
            }
        }
        .font(.system(size: 12.5))
        .onAppear { remStatus = EKEventStore.authorizationStatus(for: .reminder) }
        .onReceive(store.$ttConnected) { _ in remStatus = EKEventStore.authorizationStatus(for: .reminder) }
        // Coming back from System Settings after turning access on.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            let now = EKEventStore.authorizationStatus(for: .reminder)
            if now != remStatus {
                remStatus = now
                Task { await store.refresh() }
            }
        }
    }

    @ViewBuilder private var ticktick: some View {
        if store.ttConnected {
            HStack {
                Label("Connected. Kaya can read and tick off your tasks.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(K.teal)
                Spacer()
                Button("Disconnect") { store.disconnect() }
            }
        } else if TickTickClient.hasBuiltInKeys {
            signInWithTickTick
        } else {
            manualConnect
        }
    }

    // One click: the browser opens, they sign in to their own TickTick account and approve Kaya.
    @ViewBuilder private var signInWithTickTick: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Sign in to TickTick in your browser and approve Kaya.")
                    .font(.system(size: 12.5))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Sign in with TickTick", action: signIn)
                    .buttonStyle(.borderedProminent)
                    .tint(K.fur)
                    .disabled(busy)
            }
            HStack {
                if busy && !showOtherWays {
                    ProgressView().controlSize(.small)
                    Text("Approve Kaya in your browser…").font(.caption).foregroundStyle(.secondary)
                    Button("Cancel") { store.ticktick.cancelSignIn() }
                        .buttonStyle(.link).font(.caption)
                } else if let note, !showOtherWays {
                    Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(showOtherWays ? "Hide other ways to connect" : "Other ways to connect") {
                    showOtherWays.toggle()
                    note = nil
                }
                .buttonStyle(.link).font(.caption)
            }
            if showOtherWays {
                Divider()
                manualConnect
            }
        }
    }

    // Paste an API key, or register your own TickTick developer app.
    @ViewBuilder private var manualConnect: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Paste your TickTick API key.")
                .font(.system(size: 12.5, weight: .semibold))
            Text("Find it in TickTick → Settings → Account → API Token. It's stored in your Keychain and only sent to TickTick.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                SecureField("API key", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(connectWithKey)
                Button("Connect", action: connectWithKey)
                    .buttonStyle(.borderedProminent)
                    .tint(K.fur)
                    .disabled(busy || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !showOAuth {
                HStack {
                    if busy { ProgressView().controlSize(.small) }
                    if let note {
                        Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Use a Client ID & Secret instead") { showOAuth = true }
                        .buttonStyle(.link).font(.caption)
                }
            }
        }
        if showOAuth { oauthSetup }
    }

    @ViewBuilder private var oauthSetup: some View {
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                Text("Or register Kaya as your own TickTick app:")
                    .font(.system(size: 12.5, weight: .semibold))
                VStack(alignment: .leading, spacing: 4) {
                    step(1, "Open the TickTick Developer Center and sign in.")
                    step(2, "Manage Apps → **+ App Name** → call it “Kaya”.")
                    step(3, "Edit the app, set **OAuth redirect URL** to the address below, save.")
                    step(4, "Paste its Client ID and Client Secret here, then Connect.")
                }
                HStack {
                    Text(TickTickClient.redirectURI)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(TickTickClient.redirectURI, forType: .string)
                        note = "Redirect URL copied."
                    }
                    Spacer()
                    Button("Developer site ↗") {
                        NSWorkspace.shared.open(URL(string: "https://developer.ticktick.com/manage")!)
                    }
                }
                TextField("Client ID", text: $clientID).textFieldStyle(.roundedBorder)
                SecureField("Client Secret", text: $clientSecret).textFieldStyle(.roundedBorder)
                HStack {
                    if busy {
                        ProgressView().controlSize(.small)
                        Text("Approve Kaya in your browser…").font(.caption).foregroundStyle(.secondary)
                        Button("Cancel") { store.ticktick.cancelSignIn() }
                            .buttonStyle(.link).font(.caption)
                    } else if let note {
                        Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Connect TickTick", action: connect)
                        .buttonStyle(.borderedProminent)
                        .tint(K.fur)
                        .disabled(busy || clientID.trimmingCharacters(in: .whitespaces).isEmpty || clientSecret.isEmpty)
                }
            }
    }

    @ViewBuilder private var calendar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Include today's events from Apple Calendar", isOn: $useCalendar)
            Text("Any calendar synced to this Mac (iCloud, Google, Exchange…) shows up. This is how Kaya sees your meetings.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if useCalendar {
                HStack {
                    switch calStatus {
                    case .fullAccess:
                        Label("Calendar access granted", systemImage: "checkmark.circle.fill").foregroundStyle(K.teal)
                    case .notDetermined:
                        Text("Kaya hasn't asked for access yet.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Allow access") {
                            Task {
                                _ = await store.calendar.requestAccess()
                                calStatus = EKEventStore.authorizationStatus(for: .event)
                                await store.refresh()
                            }
                        }
                    default:
                        Text("Access is off.").foregroundStyle(K.coral)
                        Spacer()
                        Button("Open Privacy Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                        }
                    }
                }
                .font(.system(size: 12.5))
            }
        }
    }

    @ViewBuilder private var voiceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let path = Hermes.executable {
                Label("Hermes found at \((path as NSString).abbreviatingWithTildeInPath)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(K.teal).font(.system(size: 12.5))
            } else {
                Label("Hermes isn't installed where Kaya can find it.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(K.coral).font(.system(size: 12.5))
            }
            Toggle("Listen for “Hey Kaya”", isOn: $voiceWake)
            Text("Speech is recognised on this Mac. Only what you say after “Hey Kaya” is sent to Hermes. Your mic indicator stays on while she listens. You can also press ⌘K from Kaya's menu.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Speak replies out loud", isOn: $voiceSpeak)
            HStack {
                Text("Voice")
                Picker("", selection: $voiceID) {
                    Section("Character voices · Kokoro") {
                        ForEach(KokoroVoices.characterVoices, id: \.id) { v in
                            Text(v.label).tag(v.id)
                        }
                    }
                    Section("On this Mac · Kokoro") {
                        ForEach(KokoroVoices.all, id: \.id) { v in
                            Text(v.label).tag("kokoro:" + v.id)
                        }
                    }
                    Section("Apple voices") {
                        Text("Automatic (\(KayaVoice.automatic?.name ?? "system"))").tag("apple")
                        ForEach(KayaVoice.choices, id: \.identifier) { v in
                            Text(KayaVoice.label(v)).tag(v.identifier)
                        }
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 230)
                .onChange(of: voiceID) { previewVoice() }
                Button {
                    previewVoice()
                } label: {
                    Label("Play", systemImage: "play.fill")
                }
                Spacer()
            }
            .font(.system(size: 12.5))
            if voiceID.hasPrefix("kokoro:") && !KokoroEngine.isInstalled {
                Text("Kokoro isn't installed yet, so Kaya will use an Apple voice. Run setup-kokoro.sh from Kaya's folder to add it.")
                    .font(.caption).foregroundStyle(K.coral).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 4) {
                Text("Want a more natural Apple voice? Download Premium or Enhanced voices in")
                Button("Spoken Content settings ↗") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?SpokenContent")!)
                }
                .buttonStyle(.link)
            }
            .font(.caption).foregroundStyle(.secondary)
            Text("Kaya's chats use whatever model Hermes is set to.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Hermes session")
                TextField("Kaya", text: $hermesSession).textFieldStyle(.roundedBorder).frame(width: 140)
                Spacer()
            }
            .font(.system(size: 12.5))
        }
    }

    @ViewBuilder private var characterCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                ForEach(PetCharacter.allCases) { ch in
                    Button { choose(ch) } label: {
                        VStack(spacing: 0) {
                            CharacterTile(character: ch, sparkColor: sparkColor, boltShell: boltShell, boltLights: boltLights)
                                .frame(width: 58, height: 58)
                            Text(ch.name).font(.system(size: 11, weight: .semibold, design: .rounded))
                        }
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(ch == character ? K.teal.opacity(0.14) : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(ch == character ? K.teal : Color.secondary.opacity(0.2), lineWidth: ch == character ? 2 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("\(ch.name) · \(ch.kind)")
                }
            }
            Text("Picking a character also switches to their voice. You can choose a different voice under Voice & Hermes.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if character == .spark {
                swatchRow("Colour", CharacterColors.sparkPresets.map { ($0.name, $0.color, $0.color) },
                          selected: { $0.1 == sparkColor }) { sparkColor = $0.1 }
            }
            if character == .bolt {
                swatchRow("Colours", CharacterColors.boltPresets.map { ($0.name, $0.shell, $0.lights) },
                          selected: { $0.1 == boltShell && $0.2 == boltLights }) { boltShell = $0.1; boltLights = $0.2 }
            }
            if character.reactsToDueTimes {
                Text("\(character.name) warms to amber as your next task gets close (from about 3 hours out) and turns red when something is overdue.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func swatchRow(_ title: String, _ items: [(String, Int, Int)], selected: @escaping ((String, Int, Int)) -> Bool,
                           pick: @escaping ((String, Int, Int)) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12.5))
            ForEach(items.indices, id: \.self) { i in
                let item = items[i]
                Button { pick(item) } label: {
                    ZStack {
                        Circle().fill(Color(hex: UInt32(item.1)))
                        if item.2 != item.1 {
                            Circle().fill(Color(hex: UInt32(item.2))).frame(width: 8, height: 8)
                        }
                    }
                    .frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(selected(item) ? K.ink : Color.secondary.opacity(0.35),
                                                   lineWidth: selected(item) ? 2.5 : 1))
                }
                .buttonStyle(.plain)
                .help(item.0)
            }
            Spacer()
        }
    }

    private func choose(_ ch: PetCharacter) {
        guard ch != character else { return }
        characterID = ch.rawValue
        voiceID = ch.defaultVoiceID      // onChange(of: voiceID) plays a sample in the new voice
    }

    @ViewBuilder private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Home city")
                TextField("Toronto", text: $weatherCity).textFieldStyle(.roundedBorder).frame(width: 180)
                    .onSubmit { Task { await store.refresh() } }
                Spacer()
            }
            .font(.system(size: 12.5))
            Text("Ask Kaya about the weather any time; the morning briefing includes it too. °C and km/h. Weather data by Open-Meteo.com.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var behaviour: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Brief me the first time I use my Mac each day", isOn: $greetOnUnlock)
            HStack {
                Text("Show upcoming tasks for the next")
                Picker("", selection: $lookaheadDays) {
                    Text("3 days").tag(3)
                    Text("7 days").tag(7)
                    Text("14 days").tag(14)
                    Text("30 days").tag(30)
                }
                .labelsHidden()
                .fixedSize()
                .onChange(of: lookaheadDays) { Task { await store.refresh() } }
            }
            Toggle("Open Kaya when I log in", isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        note = "Couldn't change the login item: \(error.localizedDescription)"
                    }
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }))
            HStack {
                Text("Drag Kaya anywhere. Click her to open or close today's briefing.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Preview briefing", action: onPreview)
            }
        }
    }

    // MARK: helpers

    private func previewVoice() {
        let sample = character == .kaya ? KayaVoice.sample
            : KayaVoice.sample.replacingOccurrences(of: "I'm Kaya", with: "I'm \(character.name)")
        Speaker.shared.speak(sample, voiceID: voiceID)
    }

    private func connectWithKey() {
        let key = apiKey
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !busy else { return }
        busy = true
        note = "Checking your key…"
        Task {
            do {
                try await store.ticktick.connect(apiKey: key)
                apiKey = ""
                note = nil
                await store.refresh()
                store.hop()
            } catch TickTickError.cancelled {
                note = nil
            } catch {
                note = error.localizedDescription
            }
            busy = false
        }
    }

    private func signIn() {
        busy = true
        note = nil
        Task {
            do {
                try await store.ticktick.signIn()
                note = nil
                await store.refresh()
                store.hop()
                NSApp.activate(ignoringOtherApps: true)
            } catch TickTickError.cancelled {
                note = nil
            } catch {
                note = error.localizedDescription
            }
            busy = false
        }
    }

    private func connect() {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(id, forKey: "ttClientID")
        busy = true
        note = nil
        Task {
            do {
                try await store.ticktick.connect(clientID: id, secret: secret)
                clientSecret = ""
                note = "Connected!"
                await store.refresh()
                store.hop()
                NSApp.activate(ignoringOtherApps: true)
            } catch TickTickError.cancelled {
                note = nil
            } catch {
                note = error.localizedDescription
            }
            busy = false
        }
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
                .frame(width: 16, height: 16)
                .background(Circle().fill(K.fur))
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func card<C: View>(_ title: String, icon: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .bold, design: .rounded))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
    }
}

/// A character drawn with colours passed in, so the picker updates as soon as a colour changes.
private struct CharacterTile: View {
    var character: PetCharacter
    var sparkColor: Int
    var boltShell: Int
    var boltLights: Int
    var body: some View {
        Canvas { ctx, size in
            var pose = KayaPose(t: 1.0, mood: .idle, character: character)
            pose.sparkColor = UInt32(sparkColor)
            pose.boltShell = UInt32(boltShell)
            pose.boltLights = UInt32(boltLights)
            KayaRenderer.draw(ctx, size: size, pose: pose)
        }
    }
}
