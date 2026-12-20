import AudioToolbox
import Perception
import SwiftUI
import TetherCore
import UIKit

// MARK: - Recents

/// Precomputed row data so scrolling 1,000+ calls does no formatting or lookup inside row bodies.
private struct PreparedRecent: Equatable, Identifiable {
    let group: RecentGroup
    let displayName: String
    let photo: String?
    let subtitle: String?
    let simName: String?
    let timeText: String
    var id: Int64 { group.id }
    var count: Int { group.count }
    var isMissed: Bool { group.isMissed }
    var isOutgoing: Bool { group.isOutgoing }
}

struct RecentsView: View {
    @Environment(\.appModel) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var missedOnly = false
    @State private var search = ""
    @State private var blocking: String?
    @State private var clearing = false
    @State private var path: [RecentGroup] = []
    @State private var rows: [PreparedRecent] = []
    @State private var loaded = false
    @State private var missedBounce = 0
    @State private var lastMissedCount = 0
    @Namespace private var avatarNamespace

    /// Calls back on the SIM the call used (as Phone does); an entry without one goes by Link › SIM for calls.
    private func callBack(_ e: CallEntry) {
        if let sub = e.sub { model.dial(e.num, sub: sub) } else { model.call(e.num) }
    }

    private func message(_ num: String) {
        Router.shared.tab = .messages
        if let t = model.thread(for: num) { Router.shared.openThread = t } else { Router.shared.compose(to: num) }
    }

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        let displayed = loaded ? rows : computeRows()
        NavigationStack(path: $path) {
            List(displayed) { row in
                HStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Avatar(name: row.displayName, photo: row.photo, size: 40)
                            .zoomSource(id: row.id, in: avatarNamespace)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(row.displayName)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(row.isMissed ? .red : .primary)
                                    .lineLimit(1)
                                if row.count > 1 {
                                    Text("(\(row.count))")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(row.isMissed ? .red : .primary)
                                }
                            }
                            HStack(spacing: 5) {
                                if row.isOutgoing {
                                    Image(systemName: "phone.arrow.up.right.fill")
                                        .font(.caption2)
                                }
                                if let sim = row.simName {
                                    Text(sim)
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color(.tertiarySystemFill), in: Capsule())
                                }
                                if let subtitle = row.subtitle {
                                    Text(subtitle).lineLimit(1)
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { callBack(row.group.latest) }

                    Text(row.timeText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()

                    Button {
                        path.append(row.group)
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.title3)
                            .foregroundStyle(Color.accentColor)
                            .bounceSymbol(value: row.isMissed ? missedBounce : 0)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Info"))
                    .accessibilityIdentifier("recent.info.\(row.id)")
                }
                .accessibilityIdentifier("recent.\(row.id)")
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    // Like Phone: a swipe deletes the whole group at once (from the Android phone and every device).
                    Button(role: .destructive) {
                        withAnimation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion)) {
                            model.deleteRecents(row.group.ids)
                        }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    Button { message(row.group.num) } label: { Label("Message", systemImage: "message") }.tint(.teal)
                }
                .contextMenu {
                    Button { callBack(row.group.latest) } label: { Label("Call", systemImage: "phone") }
                    Button { message(row.group.num) } label: { Label("Message", systemImage: "message") }
                    Button { UIPasteboard.general.string = row.group.num } label: { Label("Copy", systemImage: "doc.on.doc") }
                    if model.isBlocked(row.group.num) {
                        Button { model.setBlocked(row.group.num, false) } label: { Label("Unblock this Caller", systemImage: "hand.raised.slash") }
                    } else {
                        Button(role: .destructive) { blocking = row.group.num } label: { Label("Block this Caller", systemImage: "hand.raised") }
                    }
                    Button(role: .destructive) {
                        withAnimation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion)) {
                            model.deleteRecents(row.group.ids)
                        }
                    } label: {
                        Label("Delete from Recents", systemImage: "trash")
                    }
                }
            }
            .listStyle(.plain)
            .accessibilityIdentifier("recents.list")
            .animation(Motion.adaptive(Motion.smooth, reduceMotion: reduceMotion), value: displayed.map(\.id))
            .scrollDismissesKeyboard(.immediately)
            .refreshable { model.requestSync() }
            .onAppear {
                model.markRecentsSeen()
                lastMissedCount = model.missedCount
                rows = computeRows()
                loaded = true
            }
            // Seen only while the user can see it: a call missed in the background keeps its badge.
            .onChangeCompat(of: model.data.recents.first?.id) { _ in
                if Router.shared.tab == .recents && model.appActive { model.markRecentsSeen() }
            }
            .onChangeCompat(of: model.appActive) { on in
                if on && Router.shared.tab == .recents { model.markRecentsSeen() }
            }
            .onChangeCompat(of: model.missedCount) { count in
                if count > lastMissedCount { missedBounce &+= 1 }
                lastMissedCount = count
            }
            .onChangeCompat(of: model.recentsRevision) { _ in rebuildRows(animated: true) }
            .onChangeCompat(of: model.contactsRevision) { _ in rebuildRows(animated: false) }
            .onChangeCompat(of: model.sims.count) { _ in rebuildRows(animated: false) }
            .onChangeCompat(of: missedOnly) { _ in rebuildRows(animated: true) }
            .onChangeCompat(of: search) { _ in rebuildRows(animated: false) }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search name or number"))
            .overlay {
                if !search.isEmpty && displayed.isEmpty { EmptyStateView(searchText: search) }
            }
            .overlay {
                if model.data.recents.isEmpty { EmptyStateView("No recent calls", systemImage: "clock") }
            }
            .navigationTitle("Recents")
            .navigationDestination(for: RecentGroup.self) { group in
                RecentDetailView(group: group)
                    .zoomDestination(id: group.id, in: avatarNamespace)
            }
            .confirmationDialog(blocking.map { model.displayName($0) } ?? "",
                                isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible) {
                if let n = blocking { Button("Block Contact", role: .destructive) { model.setBlocked(n, true) } }
            } message: {
                Text("You will not receive phone calls or messages from people on the block list.")
            }
            .confirmationDialog("Clear All Recents", isPresented: $clearing, titleVisibility: .hidden) {
                Button("Clear All Recents", role: .destructive) { model.clearRecents() }
            } message: {
                Text("The call history will be deleted from your Android phone and all your devices.")
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Clear") { clearing = true }
                        .disabled(model.data.recents.isEmpty || !model.linkState.isConnected)
                        .accessibilityIdentifier("recents.clear")
                }
                ToolbarItem(placement: .principal) {
                    Picker("", selection: $missedOnly) {
                        Text("All").tag(false)
                        Text("Missed").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 160)
                    .accessibilityIdentifier("recents.filter")
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    PhoneStatusCompact(showSimNames: false)
                    LinkGearButton()
                }
            }
            .floatingCapsules(tab: .recents)
        }
    }

    private func rebuildRows(animated: Bool) {
        let updated = computeRows()
        if animated {
            withAnimation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion)) { rows = updated }
        } else {
            rows = updated
        }
    }

    private func computeRows() -> [PreparedRecent] {
        var source = model.data.recents
        if !search.isEmpty {
            source = source.filter { e in
                SearchText.matches(search, names: [e.name ?? "", model.name(for: e.num) ?? ""], numbers: [e.num])
            }
        }
        let groups = RecentGroups.group(source, missedOnly: missedOnly, limit: 500)
        return groups.map { g in
            let display = g.name ?? model.displayName(g.num)
            let rawLabel = model.phoneLabel(for: g.num)
            let subtitle: String? = rawLabel.map { Self.localizedLabel($0) }
            return PreparedRecent(
                group: g,
                displayName: display,
                photo: model.photo(for: g.num),
                subtitle: subtitle,
                simName: model.simName(g.sub),
                timeText: shortTime(g.date)
            )
        }
    }

    private static func localizedLabel(_ raw: String) -> String {
        switch raw.lowercased() {
        case "mobile": String(localized: "Mobile")
        case "home": String(localized: "Home")
        case "work": String(localized: "Work")
        case "main": String(localized: "Main")
        case "other": String(localized: "Other")
        default: raw
        }
    }
}

/// Detail screen opened from a Recents row's (i) button: avatar, quick call/message, every call in the group, add to contacts, block.
struct RecentDetailView: View {
    @Environment(\.appModel) private var model
    @Environment(\.dismiss) private var dismiss
    let group: RecentGroup

    @State private var addingContact = false
    @State private var confirmBlock = false

    private var contact: Contact? { model.contact(for: group.num) }
    private var displayName: String { contact?.name ?? group.name ?? model.displayName(group.num) }
    private var photo: String? { contact?.photo ?? model.photo(for: group.num) }
    private var hasNumber: Bool { !group.num.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        let blocked = model.isBlocked(group.num)
        List {
            Section {
                VStack(spacing: 12) {
                    Avatar(name: displayName, photo: photo, size: 92)
                    VStack(spacing: 4) {
                        Text(displayName)
                            .font(.title2.weight(.semibold))
                            .multilineTextAlignment(.center)
                        if contact != nil && hasNumber {
                            Text(model.formatted(group.num))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .environment(\.layoutDirection, .leftToRight)
                        }
                    }
                    HStack(spacing: 12) {
                        actionButton(title: "Message", systemImage: "message.fill") {
                            openMessage(group.num)
                        }
                        .disabled(!hasNumber)
                        actionButton(title: "Call", systemImage: "phone.fill") {
                            callBack()
                        }
                        .disabled(!hasNumber || !model.linkState.isConnected)
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section("Call History") {
                ForEach(group.entries) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: directionIcon(e.type))
                            .font(.subheadline)
                            .foregroundStyle(RecentGroups.isMissed(e.type) ? .red : .secondary)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(directionText(e.type))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(RecentGroups.isMissed(e.type) ? .red : .primary)
                            HStack(spacing: 6) {
                                Text(Date(millis: e.date).formatted(date: .abbreviated, time: .shortened))
                                if let sim = model.simName(e.sub) {
                                    Text("· \(sim)")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if e.dur > 0 {
                            Text(Duration.seconds(e.dur).formatted(.time(pattern: .minuteSecond)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if hasNumber {
                Section {
                    if let existing = contact {
                        NavigationLink {
                            ContactDetailView(contact: existing)
                        } label: {
                            Label("View Contact", systemImage: "person.crop.circle")
                        }
                    } else {
                        Button {
                            addingContact = true
                        } label: {
                            Label("Add to Contacts", systemImage: "person.badge.plus")
                        }
                        .disabled(!model.linkState.isConnected)
                    }

                    Button(role: blocked ? nil : .destructive) {
                        if blocked { model.setBlocked(group.num, false) } else { confirmBlock = true }
                    } label: {
                        Text(blocked ? "Unblock this Caller" : "Block this Caller")
                            .foregroundStyle(blocked ? Color.accentColor : .red)
                    }
                    .disabled(!model.linkState.isConnected)
                }
            }

            Section {
                Button(role: .destructive) {
                    model.deleteRecents(group.ids)
                    dismiss()
                } label: {
                    Text("Delete from Recents")
                }
                .disabled(!model.linkState.isConnected)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("recent.detail")
        .confirmationDialog(displayName, isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block Contact", role: .destructive) { model.setBlocked(group.num, true) }
        } message: {
            Text("You will not receive phone calls or messages from people on the block list.")
        }
        .sheet(isPresented: $addingContact) {
            AddContactView(initialPhone: group.num)
                .environment(\.appModel, AppModel.shared)
                .appTheme()
        }
    }

    private func actionButton(title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: systemImage).font(.title3)
                Text(title).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
    }

    private func callBack() {
        if let sub = group.sub { model.dial(group.num, sub: sub) } else { model.call(group.num) }
    }

    private func openMessage(_ number: String) {
        Router.shared.tab = .messages
        if let t = model.thread(for: number) { Router.shared.openThread = t } else { Router.shared.compose(to: number) }
    }

    private func directionIcon(_ type: Int) -> String {
        switch type {
        case 1: "phone.arrow.down.left"
        case 2: "phone.arrow.up.right"
        case 3, 5: "phone.down"
        case 6: "nosign"
        default: "phone"
        }
    }

    private func directionText(_ type: Int) -> LocalizedStringKey {
        switch type {
        case 1: "Incoming"
        case 2: "Outgoing"
        case 3: "Missed"
        case 5: "Declined"
        case 6: "Blocked"
        default: "Call"
        }
    }
}

// MARK: - Keypad

/// DTMF system sounds via AudioServicesPlaySystemSound (respects the hardware silent switch, never touches AVAudioSession).
private enum KeypadTone {
    static func play(_ key: String, inCall: Bool) {
        guard !inCall else { return }
        let id: SystemSoundID
        switch key {
        case "0": id = 1200
        case "1": id = 1201
        case "2": id = 1202
        case "3": id = 1203
        case "4": id = 1204
        case "5": id = 1205
        case "6": id = 1206
        case "7": id = 1207
        case "8": id = 1208
        case "9": id = 1209
        case "*": id = 1210
        case "#": id = 1211
        default: return
        }
        AudioServicesPlaySystemSound(id)
    }
}

/// Interactive keypad key that lights up immediately on touch DOWN, plays tone + light haptic, and fades out over 0.25 s.
private struct KeypadKeyStyle: ButtonStyle {
    let diameter: CGFloat
    let onTouchDown: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        KeypadKeyBody(configuration: configuration, diameter: diameter, onTouchDown: onTouchDown)
    }

    private struct KeypadKeyBody: View {
        let configuration: Configuration
        let diameter: CGFloat
        let onTouchDown: () -> Void
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var lit = false

        var body: some View {
            configuration.label
                .frame(width: diameter, height: diameter)
                .glassCircle()
                .overlay {
                    Circle()
                        .fill(Color.primary.opacity(lit ? 0.22 : 0))
                        .allowsHitTesting(false)
                }
                .onChangeCompat(of: configuration.isPressed) { pressed in
                    if pressed {
                        onTouchDown()
                        lit = true
                    } else if reduceMotion {
                        lit = false
                    } else {
                        withAnimation(.easeOut(duration: 0.25)) { lit = false }
                    }
                }
        }
    }
}

struct KeypadView: View {
    @Environment(\.appModel) private var model
    @Environment(\.router) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var number = ""
    @State private var longPressedZero = false
    @State private var sub: Int?
    @State private var matches: [T9Match] = []
    @State private var matchTask: Task<Void, Never>?
    @State private var addingNumber = false
    @State private var haptic = UIImpactFeedbackGenerator(style: .light)

    private struct KeyDef: Identifiable {
        let digit: String
        let latin: String
        let persian: String
        var id: String { digit }
    }

    private let rows: [[KeyDef]] = [
        [KeyDef(digit: "1", latin: "", persian: ""), KeyDef(digit: "2", latin: "ABC", persian: "ابپتث"), KeyDef(digit: "3", latin: "DEF", persian: "جچحخ")],
        [KeyDef(digit: "4", latin: "GHI", persian: "دذرزژ"), KeyDef(digit: "5", latin: "JKL", persian: "سشصض"), KeyDef(digit: "6", latin: "MNO", persian: "طظعغ")],
        [KeyDef(digit: "7", latin: "PQRS", persian: "فقکگ"), KeyDef(digit: "8", latin: "TUV", persian: "لمن"), KeyDef(digit: "9", latin: "WXYZ", persian: "وهی")],
        [KeyDef(digit: "*", latin: "", persian: ""), KeyDef(digit: "0", latin: "+", persian: ""), KeyDef(digit: "#", latin: "", persian: "")],
    ]

    private var showPersianLetters: Bool {
        Locale.preferredLanguages.first?.hasPrefix("fa") == true
    }

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        let exactName = number.isEmpty ? nil : model.name(for: number)
        let inCall = !model.activeCalls.isEmpty || model.callScreen != nil
        let redial = model.redialNumber
        let canPressCall = model.linkState.isConnected && (!number.isEmpty || redial != nil)

        NavigationStack {
            GeometryReader { geo in
                let widthDiameter = min(88, max(78, floor(geo.size.width * 0.205)))
                let maxVertDiameter = floor((geo.size.height - 132) / 5.7)
                let diameter = max(66, min(widthDiameter, maxVertDiameter > 0 ? maxVertDiameter : widthDiameter))
                let hGap = min(28, max(16, floor((geo.size.width - diameter * 3) / 4.2)))
                let vGap = max(12, floor((geo.size.height - 132 - diameter * 5) / 4.6))
                let gap = min(hGap, vGap)

                VStack(spacing: 0) {
                    Spacer(minLength: 4)

                    // Number + exact contact name or "Add Number"
                    VStack(spacing: 4) {
                        Text(number.isEmpty ? " " : model.formatted(number))
                            .font(.system(size: 36, weight: .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.45)
                            .contentTransition(.numericText())
                            .animation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion), value: number)
                            .environment(\.layoutDirection, .leftToRight)
                            .padding(.horizontal, 24)
                            .accessibilityIdentifier("keypad.number")
                            .contextMenu {
                                if !number.isEmpty {
                                    Button { UIPasteboard.general.string = number } label: {
                                        Label("Copy", systemImage: "doc.on.doc")
                                    }
                                }
                                Button {
                                    if let s = UIPasteboard.general.string { number = DialLink.dialable(s) ?? PhoneNumber.digits(s) }
                                } label: {
                                    Label("Paste", systemImage: "doc.on.clipboard")
                                }
                            }

                        Group {
                            if let exactName {
                                Text(exactName)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                            } else if !number.isEmpty {
                                Button("Add Number") { addingNumber = true }
                                    .font(.subheadline.weight(.medium))
                                    .disabled(!model.linkState.isConnected)
                                    .accessibilityIdentifier("keypad.addNumber")
                            } else {
                                Text(" ").font(.subheadline)
                            }
                        }
                        .frame(minHeight: 22)

                        if !matches.isEmpty && !(matches.count == 1 && exactName == matches[0].name) {
                            VStack(spacing: 2) {
                                ForEach(matches) { match in
                                    Button {
                                        number = (match.number.contains("*") || match.number.contains("#"))
                                            ? match.number
                                            : PhoneNumber.digits(match.number)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Text(match.name)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            Text(model.formatted(match.number))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .environment(\.layoutDirection, .leftToRight)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 5)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("keypad.match.\(match.contactId)")
                                }
                            }
                            .padding(.horizontal, 20)
                            .transition(Motion.matchTransition(reduceMotion: reduceMotion))
                        }

                        SimPicker(sub: $sub)
                            .padding(.top, 2)
                    }
                    .animation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion), value: matches)

                    Spacer(minLength: 8)

                    // 3×4 keypad grid + bottom Call / Delete row
                    GlassGroup(spacing: gap) {
                        VStack(spacing: gap) {
                            ForEach(rows.indices, id: \.self) { r in
                                HStack(spacing: gap) {
                                    ForEach(rows[r]) { key in
                                        Button {
                                            if key.digit == "0" && longPressedZero {
                                                longPressedZero = false
                                            } else {
                                                longPressedZero = false
                                                number.append(key.digit)
                                            }
                                        } label: {
                                            VStack(spacing: 0) {
                                                Text(key.digit)
                                                    .font(.system(size: 36, weight: .regular))
                                                    .foregroundStyle(.primary)
                                                if key.digit == "0" {
                                                    Text("+")
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundStyle(.secondary)
                                                } else if !key.latin.isEmpty {
                                                    Text(key.latin)
                                                        .font(.system(size: 10, weight: .bold))
                                                        .tracking(1.6)
                                                        .foregroundStyle(.secondary)
                                                    if showPersianLetters && !key.persian.isEmpty {
                                                        Text(key.persian)
                                                            .font(.system(size: 9, weight: .medium))
                                                            .foregroundStyle(.secondary)
                                                    }
                                                } else {
                                                    Text(" ")
                                                        .font(.system(size: 10, weight: .bold))
                                                }
                                            }
                                        }
                                        .buttonStyle(KeypadKeyStyle(diameter: diameter) {
                                            KeypadTone.play(key.digit, inCall: inCall)
                                            haptic.impactOccurred()
                                            haptic.prepare()
                                        })
                                        .accessibilityIdentifier("key.\(key.digit)")
                                        // Hold 0 for "+" (the tap that ends the hold must not add a 0 as well).
                                        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                                            if key.digit == "0" {
                                                number.append("+")
                                                longPressedZero = true
                                                haptic.impactOccurred()
                                            }
                                        })
                                    }
                                }
                            }

                            HStack(spacing: gap) {
                                Color.clear.frame(width: diameter, height: diameter)

                                // Green call button: empty number fills the last dialled number; carrier code opens USSD sheet.
                                Button {
                                    if number.isEmpty {
                                        if let last = model.redialNumber { number = last }
                                    } else if UssdCode.isValid(number) {
                                        model.startUssd(number, sub: sub)
                                    } else {
                                        model.dial(number, sub: sub)
                                    }
                                } label: {
                                    Image(systemName: "phone.fill")
                                        .font(.system(size: 32, weight: .medium))
                                        .foregroundStyle(.white)
                                        .frame(width: diameter, height: diameter)
                                        .glassCircle(tint: .green)
                                }
                                .buttonStyle(.plain)
                                .disabled(!canPressCall)
                                .opacity(canPressCall ? 1 : 0.45)
                                .accessibilityLabel(Text("Call"))
                                .accessibilityIdentifier("keypad.call")

                                Button {
                                    if !number.isEmpty { number.removeLast() }
                                } label: {
                                    Image(systemName: "delete.left.fill")
                                        .font(.system(size: 22))
                                        .foregroundStyle(.primary)
                                        .frame(width: diameter, height: diameter)
                                        .glassCircle()
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                                    number = ""
                                    haptic.impactOccurred()
                                })
                                .accessibilityLabel(Text("Delete"))
                                .accessibilityIdentifier("keypad.delete")
                                .accessibilityAction(named: Text("Clear")) { number = "" }
                                .opacity(number.isEmpty ? 0 : 1)
                                .allowsHitTesting(!number.isEmpty)
                                .accessibilityHidden(number.isEmpty)
                                .animation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion), value: number.isEmpty)
                            }
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)

                    Spacer(minLength: 10)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    LinkGearButton()
                }
            }
            .floatingCapsules(tab: .keypad)
            .sheet(isPresented: $addingNumber) {
                AddContactView(initialPhone: number)
                    .environment(\.appModel, AppModel.shared)
                    .appTheme()
            }
            .onAppear {
                haptic.prepare()
                if sub == nil { sub = model.keypadSim }
                #if DEBUG
                // -TetherDemoKeypad <digits>: a typed number, to check the as-you-type grouping.
                let args = ProcessInfo.processInfo.arguments
                if number.isEmpty, let i = args.firstIndex(of: "-TetherDemoKeypad"), i + 1 < args.count { number = args[i + 1] }
                #endif
                takeRouted()
                scheduleMatchSearch(for: number)
            }
            .onDisappear { matchTask?.cancel() }
            .onChangeCompat(of: router.keypadNumber) { _ in takeRouted() }
            .onChangeCompat(of: number) { q in scheduleMatchSearch(for: q) }
            .onChangeCompat(of: model.contactsRevision) { _ in scheduleMatchSearch(for: number) }
        }
    }

    /// Runs T9/number matching off the main thread so 5,000 contacts never block typing.
    private func scheduleMatchSearch(for query: String) {
        matchTask?.cancel()
        guard !query.isEmpty else {
            matches = []
            return
        }
        let index = model.t9Index
        matchTask = Task.detached(priority: .userInitiated) {
            let found = index.search(query, limit: 3)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                matches = found
            }
        }
    }

    /// A number from a link the owner did not call yet (cancelled, or the Android phone was not connected).
    private func takeRouted() {
        guard let n = router.keypadNumber else { return }
        number = n
        router.keypadNumber = nil
    }
}
