import SwiftUI

final class BubbleLayout: ObservableObject {
    @Published var tailX: CGFloat = 300
    @Published var tailOnTop = false
    /// Full height of the scrolling list, measured by the view.
    @Published var listNatural: CGFloat = 0
    /// Tallest the scrolling list may be so the whole bubble stays on screen (set by AppDelegate).
    @Published var listCap: CGFloat = .greatestFiniteMagnitude
    var listShown: CGFloat { min(listNatural, listCap) }
}

private struct ListHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// A list area that grows with its content until the bubble would leave the screen, then scrolls.
struct CappedScroll<Content: View>: View {
    @ObservedObject var layout: BubbleLayout
    /// When this changes, scroll to the item with this id (used to keep chat pinned to the newest line).
    var follow: AnyHashable? = nil
    @ViewBuilder var content: Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: ListHeightKey.self, value: g.size.height)
                    })
            }
            .defaultScrollAnchor(follow == nil ? .top : .bottom)
            .frame(height: layout.listShown)
            .onPreferenceChange(ListHeightKey.self) { h in
                if abs(layout.listNatural - h) > 0.5 { layout.listNatural = h }
            }
            .onChange(of: follow) { _, id in
                guard let id else { return }
                DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .bottom) } }
            }
            .onDisappear { layout.listNatural = 0 }
        }
    }
}

struct BubbleActions {
    var dismiss: () -> Void = {}
    var openSettings: () -> Void = {}
    var openTickTick: () -> Void = {}
}

struct BubbleView: View {
    @ObservedObject var store: BriefingStore
    @ObservedObject var layout: BubbleLayout
    var actions = BubbleActions()
    var voice: VoiceController? = nil

    static let cardWidth: CGFloat = 340
    static let pad: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            if layout.tailOnTop { tail(up: true) }
            card
            if !layout.tailOnTop { tail(up: false) }
        }
        .padding(Self.pad)
        .frame(width: Self.cardWidth + Self.pad * 2)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tail(up: Bool) -> some View {
        let x = min(max(layout.tailX - Self.pad, 28), Self.cardWidth - 28)
        return BubbleTail()
            .rotationEffect(.degrees(up ? 180 : 0))
            .frame(width: 22, height: 12)
            .offset(x: x - 11, y: up ? 1.6 : -1.6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .zIndex(1)
    }

    // MARK: card

    private var card: some View {
        Group {
            if store.chatMode, let voice {
                ChatPanel(voice: voice, store: store, layout: layout, actions: actions)
            } else {
                briefing
            }
        }
        .padding(16)
        .frame(width: Self.cardWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(K.paper)
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(K.ink, lineWidth: 1.5)
        )
    }

    private var briefing: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            TabSwitch(tab: $store.tab, upcomingCount: store.openUpcoming.count)
            Text(store.tab == .today ? store.speech : store.upcomingSpeech)
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundColor(K.ink)
                .lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)

            if !store.ttConnected { connectCallout }
            KokoroOfferCallout()

            if hasList {
                CappedScroll(layout: layout) {
                    VStack(alignment: .leading, spacing: 12) {
                        if store.tab == .upcoming {
                            upcomingList
                        } else {
                            todayList
                        }
                    }
                }
            }
            if let err = store.errorText {
                Label(err, systemImage: "wifi.exclamationmark")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundColor(K.coral)
                    .fixedSize(horizontal: false, vertical: true)
            }
            footer
        }
    }


    @ViewBuilder private var todayList: some View {
        if !store.events.isEmpty {
            section("On the calendar", icon: "calendar", tint: K.teal, count: store.events.count) {
                ForEach(store.events) { EventRow(event: $0) }
            }
        }
        if !store.overdue.isEmpty {
            section("Overdue", icon: "exclamationmark.circle.fill", tint: K.coral, count: store.openOverdue.count) {
                ForEach(store.overdue) { t in
                    TaskRow(task: t, done: store.completed.contains(t.id), late: true) {
                        Task { await store.complete(t) }
                    }
                }
            }
        }
        if !store.dueToday.isEmpty {
            section("Due today", icon: "checklist", tint: K.fur, count: store.openToday.count) {
                ForEach(store.dueToday) { t in
                    TaskRow(task: t, done: store.completed.contains(t.id), late: false) {
                        Task { await store.complete(t) }
                    }
                }
            }
        }
    }

    private var hasList: Bool {
        store.tab == .upcoming
            ? !store.upcomingByDay.isEmpty
            : !(store.events.isEmpty && store.overdue.isEmpty && store.dueToday.isEmpty)
    }

    @ViewBuilder private var upcomingList: some View {
        ForEach(store.upcomingByDay, id: \.day) { g in
            section(BriefingStore.dayLabel(g.day), icon: "calendar.day.timeline.left", tint: K.ink.opacity(0.7),
                    count: g.tasks.filter { !store.completed.contains($0.id) }.count) {
                ForEach(g.tasks) { t in
                    TaskRow(task: t, done: store.completed.contains(t.id), late: false) {
                        Task { await store.complete(t) }
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundColor(K.fur)
                Text(store.greeting)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundColor(K.ink)
            }
            Spacer()
            if voice != nil {
                IconButton(symbol: "bubble.left.and.bubble.right") { store.chatMode = true }
            }
            IconButton(symbol: "arrow.clockwise", spinning: store.isLoading && store.bubbleVisible) {
                Task { await store.refresh() }
            }
            IconButton(symbol: "xmark", action: actions.dismiss)
        }
    }

    private var connectCallout: some View {
        HStack(spacing: 10) {
            Image(systemName: "link")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(K.fur)
            Text(store.backend == nil ? "Pick TickTick or Apple Reminders for your tasks."
                                      : "\(store.taskAppName) isn't connected yet.")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundColor(K.ink)
            Spacer()
            Button("Set up", action: actions.openSettings)
                .buttonStyle(InkButtonStyle(filled: true))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(K.fur.opacity(0.1)))
    }

    private var footer: some View {
        HStack {
            Button(action: actions.openTickTick) {
                Label("Open \(store.backend == .reminders ? "Reminders" : "TickTick")", systemImage: "arrow.up.right")
                    .labelStyle(TrailingIconLabel())
            }
            .buttonStyle(InkButtonStyle(filled: false))
            Spacer()
            Button("Got it, \(PetCharacter.current.name)", action: actions.dismiss)
                .buttonStyle(InkButtonStyle(filled: true))
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private func section<C: View>(_ title: String, icon: String, tint: Color, count: Int,
                                  @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .bold))
                Text(title.uppercased())
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .tracking(0.9)
                Rectangle().fill(tint.opacity(0.25)).frame(height: 1)
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundColor(tint)
            content()
        }
    }

}

// MARK: - Rows

struct EventRow: View {
    let event: KEvent
    var body: some View {
        let past = !event.isAllDay && event.end < Date()
        HStack(spacing: 9) {
            Text(event.isAllDay ? "All day" : Fmt.time(event.start))
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(K.ink.opacity(0.55))
                .frame(width: 58, alignment: .leading)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(nsColor: event.color))
                .frame(width: 3, height: 15)
            Text(event.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(K.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .opacity(past ? 0.4 : 1)
    }
}

struct TaskRow: View {
    let task: KTask
    let done: Bool
    let late: Bool
    let onToggle: () -> Void
    @State private var hover = false

    private var meta: String {
        var bits: [String] = []
        if !task.projectName.isEmpty { bits.append(task.projectName) }
        if let d = task.due {
            if late {
                let days = Calendar.current.dateComponents([.day],
                    from: Calendar.current.startOfDay(for: d),
                    to: Calendar.current.startOfDay(for: Date())).day ?? 0
                bits.append(days <= 1 ? "since yesterday" : "\(days) days late")
            } else if !task.isAllDay {
                bits.append(Fmt.time(d))
            }
        }
        return bits.joined(separator: "  ·  ")
    }

    var body: some View {
        let tint = K.priority(task.priority)
        HStack(alignment: .top, spacing: 9) {
            Button(action: onToggle) {
                ZStack {
                    Circle().fill(done ? tint : Color.white)
                    Circle().strokeBorder(tint, lineWidth: 1.6)
                    if done || hover {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundColor(done ? .white : tint)
                    }
                }
                .frame(width: 16, height: 16)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(done)
            .onHover { hover = $0 }
            .help("Mark done")
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.system(size: 13, weight: .medium))
                    .strikethrough(done, color: K.ink.opacity(0.5))
                    .foregroundColor(K.ink.opacity(done ? 0.4 : 0.95))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !meta.isEmpty {
                    Text(meta)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(late && !done ? K.coral : K.ink.opacity(0.45))
                }
            }
            Spacer(minLength: 0)
        }
        .animation(.easeOut(duration: 0.2), value: done)
    }
}

// MARK: - Bits

struct BubbleTail: View {
    var body: some View {
        ZStack {
            Path { p in
                p.move(to: .zero); p.addLine(to: CGPoint(x: 22, y: 0)); p.addLine(to: CGPoint(x: 11, y: 12)); p.closeSubpath()
            }.fill(K.paper)
            Path { p in
                p.move(to: .zero); p.addLine(to: CGPoint(x: 11, y: 12)); p.addLine(to: CGPoint(x: 22, y: 0))
            }.stroke(K.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .miter))
        }
    }
}

struct IconButton: View {
    let symbol: String
    var spinning = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            icon
                .frame(width: 24, height: 24)
                .background(Circle().fill(K.ink.opacity(hover ? 0.08 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }

    /// The spin exists only while `spinning`. (A repeatForever animation could keep running, unseen, after it was meant to stop.)
    @ViewBuilder private var icon: some View {
        let image = Image(systemName: symbol)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundColor(K.ink.opacity(hover ? 0.9 : 0.5))
        if spinning {
            TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
                let turn = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
                image.rotationEffect(.degrees(turn * 360))
            }
        } else {
            image
        }
    }
}

struct InkButtonStyle: ButtonStyle {
    var filled: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundColor(filled ? K.paper : K.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6.5)
            .background(Capsule().fill(filled ? K.ink : Color.clear))
            .overlay(Capsule().strokeBorder(K.ink, lineWidth: 1.5))
            .offset(y: configuration.isPressed ? 1 : 0)
            .contentShape(Capsule())
    }
}

struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.font(.system(size: 9, weight: .heavy))
        }
    }
}

struct TabSwitch: View {
    @Binding var tab: BriefTab
    var upcomingCount: Int
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            item(.today, "Today")
            item(.upcoming, upcomingCount > 0 ? "Upcoming  \(upcomingCount)" : "Upcoming")
        }
        .padding(3)
        .background(Capsule().fill(K.ink.opacity(0.06)))
        .overlay(Capsule().strokeBorder(K.ink.opacity(0.12), lineWidth: 1))
    }

    private func item(_ t: BriefTab, _ title: String) -> some View {
        let on = tab == t
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { tab = t }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(on ? K.paper : K.ink.opacity(0.6))
                .padding(.horizontal, 12).padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background {
                    if on { Capsule().fill(K.ink).matchedGeometryEffect(id: "pill", in: ns) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
