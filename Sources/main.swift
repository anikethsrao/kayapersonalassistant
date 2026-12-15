import AppKit
import SwiftUI

// Dev helpers:
//   Kaya --render-icons <dir>   writes an .iconset
//   Kaya --render-preview <dir> writes PNG previews of every mood and a sample briefing
@MainActor
enum Render {
    static func png<V: View>(_ view: V, size: CGSize, scale: CGFloat, to url: URL) {
        let r = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        r.scale = scale
        guard let cg = r.cgImage,
              let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write("render failed: \(url.lastPathComponent)\n".data(using: .utf8)!)
            return
        }
        try? data.write(to: url)
    }

    static var icon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 230, style: .continuous).fill(K.paper)
            RoundedRectangle(cornerRadius: 230, style: .continuous).strokeBorder(K.ink, lineWidth: 36)
            KayaStill(mood: .happy, t: 0.3, character: .kaya).padding(110).offset(y: 20)
        }
        .padding(90)
    }

    static func icons(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for mult in [1, 2] {
                let px = base * mult
                let name = mult == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                png(icon, size: CGSize(width: 1024, height: 1024), scale: CGFloat(px) / 1024,
                    to: dir.appendingPathComponent(name))
            }
        }
    }

    static func preview(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sheet = VStack(spacing: 0) {
            ForEach([Color(hex: 0xEDE7DF), Color(hex: 0x23262F)], id: \.self) { bg in
                HStack(spacing: 10) {
                    ForEach(PetMood.allCases, id: \.self) { m in
                        VStack(spacing: 2) {
                            Canvas { ctx, size in
                                KayaRenderer.draw(ctx, size: size, pose: KayaPose(t: 1.0, mood: m, badge: m == .alert ? 3 : 0))
                            }.frame(width: 150, height: 150)
                            Text(m.rawValue).font(.caption).foregroundColor(.gray)
                        }
                    }
                }
                .padding(16)
                .background(bg)
            }
        }
        png(sheet, size: CGSize(width: 860, height: 380), scale: 2, to: dir.appendingPathComponent("moods.png"))

        // Every character in every mood, then Spark and Bolt as a task gets closer.
        let cast = VStack(alignment: .leading, spacing: 4) {
            ForEach(PetCharacter.allCases) { ch in
                HStack(spacing: 6) {
                    Text(ch.name).font(.system(size: 13, weight: .bold, design: .rounded)).frame(width: 64, alignment: .leading)
                    ForEach(PetMood.allCases, id: \.self) { m in
                        Canvas { ctx, size in
                            KayaRenderer.draw(ctx, size: size, pose: KayaPose(t: 1.0, mood: m, badge: m == .alert ? 2 : 0,
                                                                            character: ch))
                        }.frame(width: 110, height: 110)
                    }
                }
            }
            ForEach([PetCharacter.spark, .bolt]) { ch in
                HStack(spacing: 6) {
                    Text("\(ch.name) due").font(.system(size: 13, weight: .bold, design: .rounded)).frame(width: 64, alignment: .leading)
                    ForEach([0.0, 0.3, 0.75, 1.0, -1], id: \.self) { h in
                        Canvas { ctx, size in
                            KayaRenderer.draw(ctx, size: size, pose: KayaPose(t: 1.0, mood: h < 0 ? .alert : .idle,
                                                                            character: ch, heat: max(0, h), overdue: h < 0))
                        }.frame(width: 110, height: 110)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(hex: 0xEDE7DF))
        png(cast, size: CGSize(width: 680, height: 1300), scale: 2, to: dir.appendingPathComponent("characters.png"))

        let store = BriefingStore()
        store.loadMock()
        store.completed = ["t3"]
        store.bubbleVisible = true
        let layout = BubbleLayout()
        layout.tailX = 300
        let bubble = VStack(alignment: .trailing, spacing: -18) {
            BubbleView(store: store, layout: layout)
            KayaStill(mood: .alert).frame(width: 128, height: 128).padding(.trailing, 0)
        }
        .padding(30)
        .background(LinearGradient(colors: [Color(hex: 0x5B6C8F), Color(hex: 0x2A3350)], startPoint: .top, endPoint: .bottom))
        png(bubble, size: CGSize(width: 430, height: 820), scale: 2, to: dir.appendingPathComponent("bubble.png"))
        store.tab = .upcoming
        store.completed = ["u4"]
        png(bubble, size: CGSize(width: 430, height: 900), scale: 2, to: dir.appendingPathComponent("bubble-upcoming.png"))

        store.chatMode = true
        store.tab = .today
        let voice = VoiceController()
        voice.loadPreview(phase: .hearing, live: "and remind me to call the dentist")
        let chat = VStack(alignment: .trailing, spacing: -18) {
            BubbleView(store: store, layout: layout, voice: voice)
            KayaStill(mood: .alert).frame(width: 128, height: 128)
        }
        .padding(30)
        .background(LinearGradient(colors: [Color(hex: 0x5B6C8F), Color(hex: 0x2A3350)], startPoint: .top, endPoint: .bottom))
        png(chat, size: CGSize(width: 430, height: 620), scale: 2, to: dir.appendingPathComponent("chat.png"))
        store.chatMode = false

        let unconnected = BriefingStore()
        unconnected.ttConnected = false
        unconnected.isMock = true
        unconnected.lastUpdated = Date()
        png(BubbleView(store: unconnected, layout: layout).background(Color(hex: 0x2A3350)),
            size: CGSize(width: 368, height: 260), scale: 2, to: dir.appendingPathComponent("bubble-setup.png"))

        png(SettingsView(store: unconnected).background(Color.white), size: CGSize(width: 480, height: 1250),
            scale: 2, to: dir.appendingPathComponent("settings.png"))
        png(icon, size: CGSize(width: 1024, height: 1024), scale: 0.5, to: dir.appendingPathComponent("icon.png"))
    }
}

let args = CommandLine.arguments
// Kaya --say "text"   speaks one line in her chosen voice, then quits (voice check).
if let i = args.firstIndex(of: "--say"), i + 1 < args.count {
    MainActor.assumeIsolated {
        let start = Date()
        Speaker.shared.speak(args[i + 1]) {
            print(String(format: "spoke in %.2fs", Date().timeIntervalSince(start)))
            exit(0)
        }
    }
    RunLoop.main.run(until: Date().addingTimeInterval(60))
    exit(1)
}
if let i = args.firstIndex(of: "--render-icons"), i + 1 < args.count {
    MainActor.assumeIsolated { Render.icons(URL(fileURLWithPath: args[i + 1])) }
    exit(0)
}
if let i = args.firstIndex(of: "--render-preview"), i + 1 < args.count {
    UserDefaults.standard.register(defaults: ["lookaheadDays": 7])
    MainActor.assumeIsolated { Render.preview(URL(fileURLWithPath: args[i + 1])) }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
